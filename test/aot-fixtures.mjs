import assert from "node:assert/strict";
import { compile } from "../packages/aot/compile.mjs";

export async function moduleFor(bytes, options) {
  const { code, info } = await compile(bytes, options);
  const esm = await import("data:text/javascript;base64," + Buffer.from(code).toString("base64"));
  assert.deepEqual(esm.info, info);
  return esm;
}

export const rejectsBoard = (board, matcher, options) =>
  assert.rejects(compile(board.bytes(), options), matcher);
