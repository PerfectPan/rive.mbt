// Why: the surround samples a rendered built-in scene only when its controls
// change. Imports and comparisons keep a neutral matte. Never read pixels back
// or advance a player just to light the controls.
export function sceneLighting(surround) {
  const layers = Array.from(surround.children, canvas => canvas.getContext("2d"));
  if (layers.some(layer => !layer)) return () => {};
  const transparency = window.matchMedia("(prefers-reduced-transparency: reduce)");
  let last;
  let top = 1;
  return (id, pair, figure, snapshot) => {
    const key = pair || id === "local" || transparency.matches
      ? "" : JSON.stringify([id, snapshot.values, snapshot.inputs]);
    if (key === last) return;
    last = key;
    surround.hidden = !key;
    if (!key) return;
    top = 1 - top;
    const ctx = layers[top];
    const { width, height } = ctx.canvas;
    ctx.clearRect(0, 0, width, height);
    ctx.drawImage(figure.querySelector("canvas"), 0, 0, width, height);
    surround.toggleAttribute("data-upper", top === 1);
  };
}

export function trackLight(root, reduced) {
  let next, pending = 0;
  root.addEventListener("pointermove", event => {
    if (reduced.matches || event.pointerType !== "mouse") return;
    const surface = event.target.closest(".playback-rail, .primary-action, .sample");
    if (!surface) return;
    next = { surface, x: event.clientX, y: event.clientY };
    if (pending) return;
    pending = requestAnimationFrame(() => {
      pending = 0;
      const { surface, x, y } = next;
      next = undefined;
      if (!surface.isConnected) return;
      const box = surface.getBoundingClientRect();
      surface.style.setProperty("--shine-x", Math.round(x - box.left) + "px");
      surface.style.setProperty("--shine-y", Math.round(y - box.top) + "px");
    });
  }, { passive: true });
}
