import { argbToCss, cssToArgb } from "../trace.mjs";

// In a recording, two -1 indices mean a still frame. In the build API,
// omitting both selects the default animation.
export function compileTarget({ board, machine, clip }) {
  if (machine >= 0) return { board, machine };
  if (clip >= 0) return { board, clip };
  return { board, static: true };
}

export function openCompiled(module, { board, machine, clip, watch, canvas }) {
  const { info } = module;
  if (board !== info.board || (info.machine ?? -1) !== machine || (info.clip ?? -1) !== clip) {
    throw Error("The compiled module targets a different board or playback mode");
  }
  for (const { path, kind } of watch) {
    if (kind === "enum") {
      if (!info.enum || path !== info.enum.path) throw Error("Unknown compiled property " + path);
    } else if (kind === "string") {
      if (!info.string || path !== info.string.path) throw Error("Unknown compiled property " + path);
    } else if (kind === "boolean") {
      if (!info.boolean || path !== info.boolean.path) throw Error("Unknown compiled property " + path);
    } else if (kind === "color") {
      if (!info.color) throw Error("Unsupported compiled property kind color");
      if (path !== info.color.path) throw Error("Unknown compiled property " + path);
    } else if (kind === "number") {
      if (!info.number) throw Error("Unsupported compiled property kind number");
      if (path !== info.number.path) throw Error("Unknown compiled property " + path);
    } else {
      throw Error("Unsupported compiled property kind " + kind + " at " + path);
    }
  }
  const booleanPaths = watch.filter(w => w.kind === "boolean").map(w => w.path);
  const colorPaths = watch.filter(w => w.kind === "color").map(w => w.path);
  const numberPaths = watch.filter(w => w.kind === "number").map(w => w.path);
  const numberOptions = Object.fromEntries(watch.flatMap(({ path, kind }) =>
    kind === "number" && info.number?.path === path && info.number.options !== undefined
      ? [[path, info.number.options]] : []));
  const player = module.createPlayer();
  let closed = false;
  function checkOpen() {
    if (closed) throw Error("Compiled module instance is disposed");
  }
  const handlers = { advance: s => player.advance(s.seconds) };
  if (info.inputs.length) handlers.input = s => player.input(s.index, s.value);
  if (player.semanticAction) handlers.act = s => player.semanticAction(s.key, s.action);
  if (info.enum) {
    handlers.set = s => {
      if (s.kind !== "enum") throw Error("Compiled options require enum values");
      if (s.path !== info.enum.path) throw Error("Unknown compiled property " + s.path);
      player.vmSetEnum(s.path, s.value);
    };
  } else if (info.string) {
    handlers.set = s => {
      if (s.kind !== "string") throw Error("Compiled string property requires a string value");
      if (s.path !== info.string.path) throw Error("Unknown compiled property " + s.path);
      player.vmSetString(s.path, s.value);
    };
  } else if (info.boolean) {
    handlers.set = s => {
      if (s.kind !== "boolean" || typeof s.value !== "boolean") {
        throw Error("Compiled boolean property requires a boolean value");
      }
      if (s.path !== info.boolean.path) throw Error("Unknown compiled property " + s.path);
      player.vmSetBoolean(s.path, s.value);
    };
  } else if (info.color || info.number) {
    handlers.set = s => {
      if (s.kind === "color") {
        if (!info.color || s.path !== info.color.path) {
          throw Error("Unknown compiled property " + s.path);
        }
        player.vmSetColor(s.path, cssToArgb(s.value));
      } else if (s.kind === "number") {
        if (!info.number || s.path !== info.number.path) {
          throw Error("Unknown compiled property " + s.path);
        }
        if (typeof s.value !== "number" || !Number.isFinite(s.value) ||
          !Number.isFinite(Math.fround(s.value))) {
          throw Error("Compiled number property requires a finite numeric value");
        }
        player.vmSetNumber(s.path, s.value);
      } else {
        throw Error("Compiled scalar property requires a color or number value");
      }
    };
  }
  if (info.pointer) Object.assign(handlers, {
    pointerDown: s => player.pointerDown(s.x, s.y, s.button),
    pointerUp: s => player.pointerUp(s.x, s.y, s.button),
    pointerMove: s => player.pointerMove(s.x, s.y),
    pointerExit: s => player.pointerExit(s.x, s.y),
  });
  return {
    width: info.width, height: info.height, inputs: info.inputs, capabilities: Object.keys(handlers),
    ...(booleanPaths.length ? { booleanPaths } : {}),
    ...(colorPaths.length ? { colorPaths } : {}),
    ...(numberPaths.length ? { numberPaths } : {}),
    ...(Object.keys(numberOptions).length ? { numberOptions } : {}),
    ...(info.buttonMask ? { buttonMask: info.buttonMask } : {}),
    do(step) {
      checkOpen();
      if (!Object.hasOwn(handlers, step.op)) throw Error("Unsupported compiled operation " + step.op);
      return handlers[step.op](step) ?? null;
    },
    read() {
      checkOpen();
      const current = player.current();
      return {
        nodes: player.semanticNodes?.() ?? [], focus: false,
        events: current.events ?? [],
        values: Object.fromEntries(watch.map(w => {
          const value = player.vmGet(w.path);
          return [w.path, w.kind === "color" ? argbToCss(value) : value];
        })),
        inputs: current.inputs.map((v, i) => info.inputs[i].kind === "trigger" ? null : v),
      };
    },
    draw() {
      checkOpen();
      if (canvas) player.draw(canvas.getContext("2d"));
    },
    dispose() {
      if (closed) return;
      closed = true;
      player.dispose();
    },
  };
}
