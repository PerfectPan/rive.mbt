import { build } from "esbuild";
import { readFile, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
const base = new URL("../", import.meta.url);
const [source, css, notices, bundled] = await Promise.all([
  readFile(new URL("web/index.html", base), "utf8"),
  readFile(new URL("web/style.css", base), "utf8"),
  readFile(new URL("THIRD_PARTY_NOTICES.md", base), "utf8"),
  build({
    absWorkingDir: fileURLToPath(base),
    entryPoints: ["web/app.mjs"],
    bundle: true,
    format: "iife",
    write: false,
    minify: true,
    target: "es2022",
    loader: { ".riv": "binary" },
    metafile: true,
  }),
]);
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
    throw Error(`Expected exactly one correctly placed ${marker} in web/index.html`);
  }
}
const js = bundled.outputFiles[0].text.replace(/<\/script/gi, "<\\/script");
const output = source.replace(/\/\* (STYLE|BUNDLE) \*\/|<\/body>/g, (marker, name) => {
  if (name === "STYLE") return css;
  if (name === "BUNDLE") return js;
  return `<!--\n${notices}-->\n${marker}`;
});
await writeFile(new URL("index.html", base), output);
console.log("Offline preview built at index.html");
