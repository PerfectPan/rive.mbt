import { build } from "esbuild";
import { readFile, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { featuredSamples } from "./artboards/featured.mjs";

const base = new URL("../", import.meta.url);
const wasm = await readFile(
  new URL("_build/wasm-gc/release/build/bridge/bridge.wasm", base),
);
// Node tests and the offline page both import this module. The page gets it
// inlined by esbuild; the host decodes it once when it starts the backend.
await writeFile(
  new URL("_build/wasm-gc/bridge.wasm.js", base),
  `export default ${JSON.stringify(wasm.toString("base64"))};\n`,
);

const featured = featuredSamples();
if (
  !Array.isArray(featured) ||
  featured.map((sample) => sample.id).join(",") !== "aurora,reef,foundry"
) {
  throw Error("Featured preview samples must be aurora, reef, foundry in that order.");
}
const previewFeatured = featured.map(({ id, name, topic, bytes }) => {
  if (!(bytes instanceof Uint8Array) || bytes.length === 0 || bytes.length > 1024 * 1024) {
    throw Error(`Invalid featured sample bytes for ${id}.`);
  }
  return { id, name, topic, data: Buffer.from(bytes).toString("base64") };
});

const [source, css, pickerCss, license, notices, bundled] = await Promise.all([
  readFile(new URL("app/preview/index.html", base), "utf8"),
  readFile(new URL("app/preview/style.css", base), "utf8"),
  readFile(new URL("app/shared/picker.css", base), "utf8"),
  readFile(new URL("LICENSE", base), "utf8"),
  readFile(new URL("THIRD_PARTY_NOTICES.md", base), "utf8"),
  build({
    absWorkingDir: fileURLToPath(base),
    entryPoints: ["app/preview/app.mjs"],
    bundle: true,
    format: "esm",
    write: false,
    minify: true,
    target: "es2022",
    loader: { ".riv": "binary" },
    metafile: true,
    define: { PREVIEW_FEATURED: JSON.stringify(previewFeatured) },
  }),
]);
if (
  !pickerCss.includes(".rv-picker-trigger") ||
  !pickerCss.includes(".rv-picker-menu")
) {
  throw Error("The shared custom picker stylesheet is missing required rules.");
}
if (Object.keys(bundled.metafile.inputs).some((p) => p.includes("node_modules/"))) {
  throw Error("The local player must not bundle the reference runtime or third-party JS.");
}
// Why: a missing insertion point otherwise produces a successful build of a
// blank page. Check the template before inserting any JS, CSS or license text.
for (const [marker, location] of [
  ["/* STYLE */", /<style\b[^>]*>\s*\/\* STYLE \*\/\s*<\/style>/],
  ["/* BUNDLE */", /<script\b[^>]*>\s*\/\* BUNDLE \*\/\s*<\/script>/],
  ["</body>", /<\/body>/],
]) {
  if (!location.test(source) || source.indexOf(marker) !== source.lastIndexOf(marker)) {
    throw Error(`Expected exactly one correctly placed ${marker} in app/preview/index.html`);
  }
}
const js = bundled.outputFiles[0].text.replace(/<\/script/gi, "<\\/script");
const styles = `${css}\n${pickerCss}`;
const output = source.replace(/\/\* (STYLE|BUNDLE) \*\/|<\/body>/g, (marker, name) => {
  if (name === "STYLE") return styles;
  if (name === "BUNDLE") return js;
  return `<!--\n${license}\n${notices}-->\n${marker}`;
});
await writeFile(new URL("index.html", base), output);
console.log("Offline preview built at index.html");
