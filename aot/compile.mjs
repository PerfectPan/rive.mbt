import { fileURLToPath } from "node:url";
import { build } from "esbuild";
import { generate } from "./source.mjs";

export { CompileError } from "./source.mjs";

export async function compile(bytes, options) {
  const { contents, info } = generate(bytes, options);
  const { outputFiles } = await build({
    stdin: { contents, resolveDir: fileURLToPath(new URL("./", import.meta.url)) },
    bundle: true, write: false, minify: true, platform: "neutral",
    target: "es2020", format: "esm", legalComments: "none", logLevel: "silent",
  });
  return { code: outputFiles[0].text, info };
}
