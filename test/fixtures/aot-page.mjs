import { runInNewContext } from "node:vm";
import { createCanvas } from "@napi-rs/canvas";
import { parseHTML } from "linkedom";

// Why: run the page's own event handlers against its compiled player. Count
// animation requests without starting an event loop in the test runner.
export function renderControlPage(page, info, player) {
  const { document } = parseHTML(page);
  const source = document.querySelector("script").textContent;
  const context = createCanvas(info.width, info.height).getContext("2d");
  document.querySelector("canvas").getContext = () => context;
  let frames = 0;
  runInNewContext(source.replace(/^import .*$/m, ""), {
    document, info, createPlayer: () => player, requestAnimationFrame: () => ++frames,
  });
  return { document, context, frames };
}
