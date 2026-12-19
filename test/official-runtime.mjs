import { nodeOfficial } from "../tools/lab/official.mjs";
import { installNodeCanvas } from "../tools/lab/node-canvas.mjs";

export { flushOfficialImages } from "../tools/lab/node-canvas.mjs";

let wasm;

export function official() {
  if (!wasm) {
    installNodeCanvas();
    wasm = nodeOfficial();
  }
  return wasm;
}
