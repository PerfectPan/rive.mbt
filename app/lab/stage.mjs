import { connect } from "./input-events.mjs";
import { replay } from "../../packages/lab/session.mjs";
import { byId as $ } from "./elements.mjs";
import { titles } from "./documents.mjs";

export async function stage(engine, trace, until, board, send) {
  // Why: draw the new scene offscreen before releasing the active canvas.
  const figure = $("stageTemplate").content.firstElementChild.cloneNode(true);
  const canvas = figure.querySelector("canvas");
  const scale = Math.min(2, 1440 / Math.max(1, board.width, board.height));
  canvas.width = Math.max(1, Math.round(board.width * scale));
  canvas.height = Math.max(1, Math.round(board.height * scale));
  const caption = figure.querySelector("figcaption");
  const values = caption.querySelector("span");
  const emptyNote = figure.querySelector("p");
  caption.querySelector("b").textContent = titles[engine.runtime];
  canvas.setAttribute("aria-label", titles[engine.runtime] + " · " + board.name);
  const session = await replay(engine, trace, { until, canvas });
  const { driver } = session;
  connect(canvas, driver, send, () => $("hover").checked);
  return {
    ...session, figure, caption, engine,
    render() {
      const draws = driver.draw();
      emptyNote.hidden = !(engine.runtime === "moonbit" && draws === 0);
      const snapshot = driver.read();
      values.textContent = Object.values(snapshot.values).map(String).join(" / ") ||
        snapshot.inputs.filter(v => v !== null).join(" / ") || snapshot.events.join(", ");
      return snapshot;
    },
  };
}
