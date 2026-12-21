import { checkOfficial, layoutProperties } from "../../_build/js/release/build/inspection/inspection.js";
import { copyAsset } from "../host/asset.mjs";

export function checkedBytes(bytes) {
  const copy = copyAsset(bytes);
  const reason = checkOfficial(copy);
  if (reason) throw new Error(`Cannot open this file in the official runtime: ${reason}`);
  return copy;
}

export function layoutFields(bytes) {
  const value = JSON.parse(layoutProperties(bytes));
  if (value.error) throw new Error(value.error);
  return value;
}
