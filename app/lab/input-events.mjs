import { createPointerBridge, wheelToBoardScroll } from "../../packages/host/preview-logic.mjs";
import { domEventToRiveKey, domEventToRiveModifiers, isBrowserShortcut } from "../../packages/host/keyboard.mjs";

const zero = { op: "advance", seconds: 0 };

export function connect(canvas, driver, send, hover) {
  const allowed = op => driver.capabilities.includes(op);
  if (allowed("pointerDown")) {
    let captured = false;
    const pointer = {
      pointerMove: (x, y) => send([{ op: "pointerMove", x, y }]),
      pointerDown: (x, y, button) => send([{ op: "pointerDown", x, y, button }, zero]),
      pointerUp: (x, y, button) => send([{ op: "pointerUp", x, y, button }, zero]),
      pointerExit: (x, y) => allowed("pointerExit") && send([{ op: "pointerExit", x, y }, zero]),
    };
    const bridge = createPointerBridge({
      getMovie: () => pointer, getBoard: () => driver, getRect: () => canvas.getBoundingClientRect(),
      capture(id) { captured = true; canvas.setPointerCapture(id); },
      release(id) { captured = false; canvas.releasePointerCapture(id); },
    });
    canvas.onpointerdown = bridge.down;
    canvas.onpointermove = e => {
      if (e.isPrimary !== false && (captured || hover())) bridge.move(e);
    };
    canvas.onpointerup = bridge.up;
    canvas.onpointerleave = () => { if (hover()) bridge.leave(); };
    canvas.onpointercancel = canvas.onlostpointercapture = e => {
      if (captured) bridge.cancel(e);
    };
  }
  if (allowed("scroll")) canvas.onwheel = e => {
    const delta = wheelToBoardScroll(e, canvas.getBoundingClientRect(), driver.width, driver.height);
    if (delta && send([{ op: "scroll", ...delta }, zero])) e.preventDefault();
  };
  if (!allowed("key")) return;
  canvas.tabIndex = 0;
  canvas.onkeydown = canvas.onkeyup = e => {
    // Keep Tab for the host's native controls. The focus buttons move
    // inside the scene even on files with an empty semantic tree.
    if (e.key === "Tab" || e.isComposing || e.keyCode === 229 || isBrowserShortcut(e)) return;
    const key = domEventToRiveKey(e);
    if (!key) return;
    const down = e.type === "keydown";
    const handled = send([{ op: "key", key, modifiers: domEventToRiveModifiers(e), down, repeat: Boolean(e.repeat) }, zero]);
    if (handled) e.preventDefault();
  };
}
