import { readFile, stat, writeFile } from "node:fs/promises";
import { parseArgs } from "node:util";
import { compile } from "../packages/aot/compile.mjs";
import { standalonePage } from "../packages/aot/page.mjs";

const usage = "Usage: node tools/compile.mjs input.riv -o player.mjs [--html] [--board N] [--machine N | --clip N | --static]";

async function main() {
  const { values, positionals } = parseArgs({
    allowPositionals: true,
    options: {
      static: { type: "boolean" },
      out: { type: "string", short: "o" },
      board: { type: "string" }, machine: { type: "string" }, clip: { type: "string" },
      help: { type: "boolean", short: "h" }, html: { type: "boolean" },
    },
  });
  if (values.help) return console.log(usage);
  const [input] = positionals;
  if (positionals.length !== 1 || !values.out) throw Error(usage);
  const options = { static: Boolean(values.static) };
  for (const key of ["board", "machine", "clip"]) {
    if (values[key] === undefined) continue;
    if (!/^\d+$/.test(values[key])) throw Error(`invalid ${key} index`);
    options[key] = Number(values[key]);
  }
  const file = await stat(input);
  if (!file.isFile() || file.size > 1024 * 1024) throw Error("expected a regular file of at most 1 MiB");
  const { code, info } = await compile(await readFile(input), options);
  const output = values.html ? standalonePage(Buffer.from(code), info) : code;
  await writeFile(values.out, output, { flag: "wx" });
  console.log(`Wrote ${values.out} (${Buffer.byteLength(output)} bytes)`);
}

main().catch(error => {
  console.error(error.code === "EEXIST" ? "Output already exists" : error.message);
  process.exitCode = 1;
});
