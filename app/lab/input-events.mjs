import { createPointerBridge, wheelToBoardScroll } from "../../packages/host/preview-logic.mjs";
import { domEventToRiveKey, domEventToRiveModifiers, isBrowserShortcut } from "../../packages/host/keyboard.mjs";

const zero = { op: "advance", seconds: 0 };
// A touch only becomes a scene gesture after it is clearly intended. Vertical
// movement belongs to the page; a cancelled pan must leave the trace empty.
const TOUCH_SLOP = 6;

export function connect(canvas, driver, send, hover) {
  const allowed = op => driver.capabilities.includes(op);
  const buttonMask = driver.buttonMask ?? 1;
  if (allowed("pointerDown")) {
    let captured = false;
    let touch = null;
    const pointer = {
      pointerMove: (x, y) => send([{ op: "pointerMove", x, y }]),
      pointerDown: (x, y, button) => send([{ op: "pointerDown", x, y, button }, zero]),
      pointerUp: (x, y, button) => send([{ op: "pointerUp", x, y, button }, zero]),
      pointerExit: (x, y) => allowed("pointerExit") && send([{ op: "pointerExit", x, y }, zero]),
    };
    const bridge = createPointerBridge({
      getMovie: () => pointer, getBoard: () => driver, getRect: () => canvas.getBoundingClientRect(),
      buttonMask,
      capture(id) {
        canvas.setPointerCapture(id);
        captured = true;
      },
      release(id) {
        captured = false;
        try { canvas.releasePointerCapture(id); } catch {}
      },
    });
    const deltaOf = (from, to) => {
      const dx = Number(to.clientX) - Number(from.clientX);
      const dy = Number(to.clientY) - Number(from.clientY);
      return Number.isFinite(dx) && Number.isFinite(dy) ? { dx, dy } : null;
    };
    const isTap = (from, to) => {
      const d = deltaOf(from, to);
      return Boolean(d) && Math.hypot(d.dx, d.dy) <= TOUCH_SLOP;
    };
    const touchMove = e => {
      if (!touch || !e || e.pointerId !== touch.pointerId) return false;
      if (touch.committed) {
        bridge.move(e);
        return true;
      }
      const d = deltaOf(touch.start, e);
      if (!d) return true;
      if (Math.hypot(d.dx, d.dy) <= TOUCH_SLOP) return true;
      // Let a vertical pan stay native and unrecorded. A horizontal gesture is
      // precise interaction, so commit it starting from the original point.
      if (Math.abs(d.dx) <= Math.abs(d.dy)) {
        touch = null;
        return true;
      }
      touch.committed = true;
      bridge.down(touch.start);
      bridge.move(e);
      return true;
    };
    const touchUp = e => {
      if (!touch || !e || e.pointerId !== touch.pointerId) return false;
      const current = touch;
      touch = null;
      if (current.committed) bridge.up(e);
      else if (isTap(current.start, e)) {
        // A tap posts its real down/up pair only now; a pan never gets here
        // because pointercancel clears it without touching the trace.
        bridge.down(current.start);
        bridge.up(e);
      } else {
        // A quick pointer-up without intermediate moves still carries a real
        // displacement. Treat a horizontal one as a drag; a vertical one is
        // page panning and stays out of the trace.
        const d = deltaOf(current.start, e);
        if (d && Math.abs(d.dx) > Math.abs(d.dy)) {
          bridge.down(current.start);
          bridge.move(e);
          bridge.up(e);
        }
      }
      return true;
    };
    canvas.onpointerdown = e => {
      if (e?.pointerType === "touch") {
        if (!touch && (buttonMask & 1) && e.isPrimary !== false &&
          (e.button === 0 || e.button === undefined)) {
          touch = {
            pointerId: e.pointerId ?? 0,
            start: e,
            committed: false,
          };
        }
        return;
      }
      const button = bridge.down(e);
      if (button > 0 && typeof e?.preventDefault === "function") e.preventDefault();
    };
    canvas.onpointermove = e => {
      if (e?.pointerType === "touch") {
        touchMove(e);
        return;
      }
      if (e.isPrimary !== false && (captured || hover())) bridge.move(e);
    };
    canvas.onpointerup = e => {
      if (e?.pointerType === "touch") {
        touchUp(e);
        return;
      }
      const button = bridge.up(e);
      if (button > 0 && typeof e?.preventDefault === "function") e.preventDefault();
    };
    canvas.onpointerleave = e => {
      if (e?.pointerType === "touch") return;
      if (hover()) bridge.leave();
    };
    if (buttonMask & 2) {
      const onMenu = e => {
        if (e?.button === 2) e.preventDefault?.();
      };
      if (typeof canvas.addEventListener === "function") {
        canvas.addEventListener("contextmenu", onMenu);
      } else canvas.oncontextmenu = onMenu;
    }
    canvas.onpointercancel = canvas.onlostpointercapture = e => {
      if (e?.pointerType === "touch") {
        // Secondary fingers and late lost-capture events must never clear or
        // cancel the primary gesture. Only the owning pointer can end it.
        if (!touch || (e.pointerId !== undefined && e.pointerId !== touch.pointerId)) return;
        const committed = touch.committed;
        touch = null;
        if (committed) bridge.cancel(e);
        return;
      }
      if (captured) bridge.cancel(e);
    };
  }
  if (allowed("scroll")) {
    const onWheel = e => {
      // Ordinary wheel/trackpad scrolling belongs to the page and must never
      // add trace steps. Ctrl/Command zoom and browser gestures also stay
      // native. Only the explicit modifier gesture reaches Rive.
      if (!e || !e.altKey || e.ctrlKey || e.metaKey) return;
      const delta = wheelToBoardScroll(e, canvas.getBoundingClientRect(), driver.width, driver.height);
      if (delta && send([{ op: "scroll", ...delta }, zero])) e.preventDefault();
    };
    if (typeof canvas.addEventListener === "function") {
      canvas.addEventListener("wheel", onWheel, { passive: false });
    } else canvas.onwheel = onWheel;
  }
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
