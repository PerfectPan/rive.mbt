import { Movie } from "../../host/runtime.mjs";
import { drawFrame } from "../../host/canvas.mjs";
import { prepareFonts } from "../../host/text.mjs";
import { argbToCss, cssToArgb } from "../trace.mjs";

let nextKey = 0;

function property(movie, { path, kind }) {
  const prop = movie.vmGet(path);
  if (!prop || prop.kind !== kind) throw Error("Expected " + kind + " property at " + path);
  if (kind === "color") return argbToCss(prop.color);
  return prop[kind === "enum" ? "enum_value" : kind === "string" ? "text" : kind];
}

function write(movie, step) {
  property(movie, step);
  const { path, value } = step;
  switch (step.kind) {
    case "number": return movie.vmSetNumber(path, value);
    case "boolean": return movie.vmSetBoolean(path, value);
    case "color": return movie.vmSetColor(path, cssToArgb(value));
    case "enum": return movie.vmSetEnum(path, value);
    case "string": return movie.vmSetString(path, value);
    default: throw Error("Unsupported property kind " + step.kind);
  }
}

// The player's component keys survive hide/show. An action recorded before
// removal must never target the next appearance of a subtree.
function semanticTree(movie) {
  let keys = new Map(), ids = new Map(), nodes;
  function update() {
    const current = movie.semanticNodes();
    keys = new Map(current.map(n => [n.key, keys.get(n.key) ?? "mb-" + ++nextKey]));
    ids = new Map(Array.from(keys, ([id, key]) => [key, id]));
    nodes = current.map(n => ({
      key: keys.get(n.key), parentKey: keys.get(n.parent_key) ?? null,
      label: n.label, role: n.role, x: n.x, y: n.y, width: n.width, height: n.height,
      stateFlags: n.state_flags, traitFlags: n.trait_flags, actions: n.actions,
      value: n.value, hint: n.hint, headingLevel: n.heading_level,
    }));
  }
  update();
  return {
    update,
    snapshot: () => nodes.map(n => ({ ...n, actions: [...n.actions] })),
    act({ op, key, action }) {
      if (!ids.has(key)) throw Error("Unknown or stale MoonBit semantic key");
      const id = ids.get(key);
      return op === "focus" ? movie.focusSemantic(id) : movie.semanticAction(id, action);
    },
  };
}

export async function openMoonBit(bytes, { board, machine, clip, watch, canvas }) {
  const movie = new Movie(bytes);
  let fonts, closed = false;
  function dispose() {
    if (closed) return;
    closed = true;
    fonts?.dispose();
    movie.dispose();
  }
  function checkOpen() {
    if (closed) throw Error("MoonBit instance is disposed");
  }
  try {
    if (machine >= 0 && clip >= 0) throw Error("Select either a machine or a clip");
    if (machine < 0 && clip < 0) movie.selectStatic(board);
    else movie.select(board, clip, machine);
    if (canvas) {
      fonts = prepareFonts(movie);
      await Promise.all([movie.ready(), fonts.ready]);
    }
    const tree = semanticTree(movie);
    const inputs = movie.machine?.inputs ?? [];
    const handlers = { advance: s => movie.advance(s.seconds) };
    if (movie.info.view_models.length) handlers.set = s => write(movie, s);
    if (movie.machine) Object.assign(handlers, {
      input: s => movie.input(s.index, s.value),
      act: tree.act, focus: tree.act,
      pointerDown: s => movie.pointerDown(s.x, s.y, s.button),
      pointerUp: s => movie.pointerUp(s.x, s.y, s.button),
      pointerMove: s => movie.pointerMove(s.x, s.y),
      pointerExit: s => movie.pointerExit(s.x, s.y),
      scroll: s => movie.scroll(s.x, s.y, s.dx, s.dy),
      focusNext: () => movie.focusNext(),
      focusPrevious: () => movie.focusPrevious(),
      clearFocus: () => movie.clearFocus(),
      key: s => movie.keyInput(s.key, s.modifiers, s.down, s.repeat),
      text: s => movie.textInput(s.text),
    });
    for (const item of watch) property(movie, item);
    return {
      width: movie.board.width, height: movie.board.height,
      inputs, capabilities: Object.keys(handlers),
      do(step) {
        checkOpen();
        if (!Object.hasOwn(handlers, step.op)) throw Error("Unsupported MoonBit operation " + step.op);
        const result = handlers[step.op](step);
        tree.update();
        return result ?? null;
      },
      read() {
        checkOpen();
        return {
          nodes: tree.snapshot(), focus: movie.hasFocus(),
          values: Object.fromEntries(watch.map(w => [w.path, property(movie, w)])),
          events: movie.events().map(event => event.name),
          inputs: movie.inputs().map((v, i) => inputs[i]?.kind === "trigger" ? null : v),
        };
      },
      draw() {
        checkOpen();
        if (!canvas) return undefined;
        const picture = movie.picture();
        drawFrame(canvas.getContext("2d"), movie.board, picture, fonts);
        return picture.draws.length;
      },
      dispose,
    };
  } catch (error) {
    dispose();
    throw error;
  }
}
