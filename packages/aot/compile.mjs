import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { build } from "esbuild";
import { generate } from "./source.mjs";

export { CompileError } from "./source.mjs";

const license = readFileSync(new URL("../../LICENSE", import.meta.url), "utf8").trim();

export async function compile(bytes, options) {
  const { contents, info } = generate(bytes, options);
  const { outputFiles } = await build({
    stdin: { contents, resolveDir: fileURLToPath(new URL("./", import.meta.url)) },
    banner: { js: "/*!\n" + license + "\n*/" },
    bundle: true, write: false, minify: true, platform: "neutral",
    target: "es2020", format: "esm", legalComments: "none", logLevel: "silent",
  });
  return { code: outputFiles[0].text, info };
}
