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
    if (kind !== "enum" || path !== info.enum?.path) throw Error("Unknown compiled property " + path);
  }
  const player = module.createPlayer();
  const handlers = { advance: s => player.advance(s.seconds) };
  if (info.inputs.length) handlers.input = s => player.input(s.index, s.value);
  if (player.semanticAction) handlers.act = s => player.semanticAction(s.key, s.action);
  if (info.enum) {
    handlers.set = s => {
      if (s.kind !== "enum") throw Error("Compiled options require enum values");
      player.vmSetEnum(s.path, s.value);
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
    do(step) {
      if (!Object.hasOwn(handlers, step.op)) throw Error("Unsupported compiled operation " + step.op);
      return handlers[step.op](step) ?? null;
    },
    read() {
      const current = player.current();
      return {
        nodes: player.semanticNodes?.() ?? [], focus: false,
        events: current.events ?? [],
        values: Object.fromEntries(watch.map(w => [w.path, player.vmGet(w.path)])),
        inputs: current.inputs.map((v, i) => info.inputs[i].kind === "trigger" ? null : v),
      };
    },
    draw() { if (canvas) player.draw(canvas.getContext("2d")); },
    dispose() { player.dispose(); },
  };
}
