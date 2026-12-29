import { connect } from "./input-events.mjs";
import { replay } from "../../packages/lab/session.mjs";
import { byId as $, tag } from "./elements.mjs";
import { titles } from "./documents.mjs";

export async function stage(engine, trace, until, board, send) {
  const figure = tag("figure", undefined, "grid h-full min-h-0 min-w-0 grid-rows-[auto_minmax(0,1fr)_auto] gap-[7px]");
  const canvas = tag("canvas", undefined, "h-full cursor-crosshair outline-offset-[3px]");
  const scale = Math.min(2, 1440 / Math.max(1, board.width, board.height));
  canvas.width = Math.max(1, Math.round(board.width * scale));
  canvas.height = Math.max(1, Math.round(board.height * scale));
  const caption = tag("figcaption", undefined, "flex w-full flex-wrap justify-between gap-1.5 text-caption text-[#415574]");
  const values = tag("span", undefined, "max-w-full truncate text-fine");
  const emptyNote = tag("p", "当前帧没有可绘制的图形", "text-caption text-muted");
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
