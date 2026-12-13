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
const js = bundled.outputFiles[0].text.replace(/<\/script/gi, "<\\/script");
const output = source
  .replace("/* STYLE */", () => css)
  .replace("/* BUNDLE */", () => js)
  .replace("</body>", () => "<!--\n" + notices + "-->\n</body>");
await writeFile(new URL("index.html", base), output);
console.log("Offline preview built at index.html");
