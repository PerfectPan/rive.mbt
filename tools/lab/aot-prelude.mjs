import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { build } from "esbuild";
import { preludeParts } from "../../packages/aot/emit.mjs";

const defaultRoot = fileURLToPath(new URL("../../", import.meta.url));

function localName(name) {
  return "__lab" + name[0].toUpperCase() + name.slice(1);
}

// Why: Lab runs offline without esbuild. Each group is one closed IIFE that
// assigns its fixed helpers to a fresh module-local binding, then destructures
// them without esbuild's globalName export shim.
async function prebundle(modules, name, root) {
  const binding = localName(name);
  const imports = Object.entries(modules).map(([mod, symbols]) =>
    'import { ' + symbols + ' } from "./' + mod + '.mjs";').join("\n");
  const names = [...new Set(Object.values(modules)
    .flatMap(symbols => symbols.split(",").map(symbol => symbol.trim())))];
  const contents = imports + "\n" + binding + "=[" + names.join(",") + "];";
  const { outputFiles } = await build({
    stdin: { contents, resolveDir: root + "packages/aot" },
    format: "iife", platform: "neutral",
    minify: true, bundle: true, write: false, target: "es2020",
  });
  return "let " + binding + ";" + outputFiles[0].text +
    "\nconst [" + names.join(",") + "]=" + binding + ";\n";
}

export async function buildAotPrelude({
  root = defaultRoot,
  license = readFileSync(new URL("../../LICENSE", import.meta.url), "utf8").trim(),
} = {}) {
  const entries = await Promise.all(Object.entries(preludeParts).map(async ([name, modules]) => [
    name,
    await prebundle(modules, name, root.endsWith("/") ? root : root + "/"),
  ]));
  const prelude = { split: true };
  for (const [name, code] of entries) {
    prelude[name] = name === "core" ? "/*!\n" + license + "\n*/\n" + code : code;
  }
  return prelude;
}
