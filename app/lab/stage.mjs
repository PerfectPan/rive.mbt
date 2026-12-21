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
  caption.append(tag("b", titles[engine.runtime]), values);
  canvas.setAttribute("aria-label", titles[engine.runtime] + " · " + board.name);
  figure.append(caption, canvas);
  const session = await replay(engine, trace, { until, canvas });
  const { driver } = session;
  connect(canvas, driver, send, () => $("hover").checked);
  return {
    ...session, figure, caption, engine,
    render() {
      driver.draw();
      const snapshot = driver.read();
      values.textContent = Object.values(snapshot.values).map(String).join(" / ") ||
        snapshot.inputs.filter(v => v !== null).join(" / ") || snapshot.events.join(", ");
      return snapshot;
    },
  };
}
