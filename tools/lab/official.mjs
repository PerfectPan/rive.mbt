import init from "@rive-app/canvas-advanced";
import { readFile } from "node:fs/promises";

export async function nodeOfficial() {
  const binary = new URL("rive.wasm", import.meta.resolve("@rive-app/canvas-advanced"));
  return init({ wasmBinary: await readFile(binary) });
}
