# Play in a terminal

English | [简体中文](terminal-binding.zh-CN.md)

After the [build](../../README.md#try-a-regression-check), try a still frame or an interactive session.

```sh
node tools/lab.mjs tui @sky --once --cols 64 --rows 20
node tools/lab.mjs tui @sky --runtime official --save _build/sky.json
```

Use `--once` in a pipeline. Interactive mode needs a TTY on both ends. Press `Tab` to pick an input, `Enter` or the arrow keys to change it, `S` then `A` to choose and run a semantic action, `B` to switch runtimes, and `Q` to quit. Use a new path for each recording.

## Render RGBA in MoonBit

Import `"PerfectPan/rive/tui"` in `moon.pkg`. Each cell combines two vertical pixels, so a grid of `columns × rows` needs a tightly packed, straight-alpha RGBA8 buffer of `columns × (2 × rows)` pixels.

```mbt check
///|
fn host_rows(rgba : Bytes, columns : Int32, rows : Int32) -> Array[String] {
  guard @tui.Grid::new(rgba, columns, rows, background=0x101822) is Some(grid) else {
    return []
  }
  grid.lines()
}
```

Each [grid](../../rive/tui/grid.mbt) line resets ANSI color but omits the newline. The host controls cursor movement and terminal modes.

## Embed a terminal view

Run the following as `embed.mjs` at the repository root. The [JS binding](../../packages/lab/terminal.mjs) keeps a replayable session and leaves standard I/O to the caller.

```js
import { createCanvas } from "@napi-rs/canvas";
import { createTerminal } from "./packages/lab/terminal.mjs";
import { installNodeCanvas } from "./tools/lab/node-canvas.mjs";
import { backend } from "./tools/lab/backend.mjs";
import { skyBytes } from "./tools/artboards/sky.mjs";

installNodeCanvas({ blobOnly: true });
const trace = { version: 1, board: 0, machine: 0, clip: -1, watch: [], steps: [] };
const terminal = await createTerminal({
  backend: await backend("moonbit", skyBytes(), trace),
  trace, createCanvas, cols: 48, rows: 14,
});
try {
  terminal.click(4, 6);
  process.stdout.write(terminal.lines().join("\n") + "\n");
} finally {
  terminal.dispose();
}
```

Use `terminal.trace()` before disposal to keep the steps. When providing `openBackend`, a failed switch leaves the previous frame and recording intact.
