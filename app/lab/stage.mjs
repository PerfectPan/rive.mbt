import { connect } from "./input-events.mjs";
import { replay } from "../../packages/lab/session.mjs";
import { byId as $, tag } from "./elements.mjs";
import { titles } from "./documents.mjs";

export async function stage(engine, trace, until, board, send) {
  const figure = tag("figure"), canvas = tag("canvas");
  const scale = Math.min(2, 1440 / Math.max(1, board.width, board.height));
  canvas.width = Math.max(1, Math.round(board.width * scale));
  canvas.height = Math.max(1, Math.round(board.height * scale));
  const caption = tag("figcaption");
  const values = tag("span");
  const emptyNote = tag("p", "当前帧没有可绘制的图形", "empty-note");
  emptyNote.hidden = true;
  emptyNote.setAttribute("role", "status");
  caption.append(tag("b", titles[engine.runtime]), values);
  canvas.setAttribute("aria-label", titles[engine.runtime] + " · " + board.name);
  figure.append(caption, canvas, emptyNote);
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
