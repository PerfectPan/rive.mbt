# Terminal grid and TUI binding

English | [简体中文](terminal-binding.zh-CN.md)

`PerfectPan/rive/tui` is pure MoonBit conversion with no Node.js dependency. The JS binding plays and reads host Canvas frames without terminal IO, while the command-line TUI adapter owns keyboard and terminal UI.

Run `npm ci --ignore-scripts` and `npm run build` at the root before Node examples. Examples use the existing `@napi-rs/canvas`, the official backend also needs a locally installed `@rive-app/canvas-advanced`, and AOT accepts only the compiled subset.

## Read host RGBA in MoonBit

Import the package in `moon.pkg`:

```text
import {
  "PerfectPan/rive/tui",
}
```

```mbt check
///|
fn host_rows(rgba : Bytes, columns : Int32, rows : Int32) -> Array[String] {
  guard @tui.Grid::new(rgba, columns, rows, background=0x101822) is Some(grid) else {
    return []
  }
  grid.lines()
}
```

`Grid::new(pixels, columns, rows, background=...)` takes compact non-premultiplied RGBA8 of exactly `8 * columns * rows` bytes. One cell uses two source rows, so height is `rows * 2` and width is `columns`. Ranges are `columns` 1..512, `rows` 1..256 and `background` 0xRRGGBB. Alpha blends straight onto the background, which also fills empty areas.

`grid.cell(column, row)` returns the two pixels' RGB integers for host cursors or status bars. `grid.lines()` returns truecolor ANSI rows ending in `ESC[0m` without newlines or cursor controls, joined by `@tui.ansi_frame(...)`. Equal pixels yield a background-colored space, otherwise `▀` uses the upper pixel as foreground and the lower as background.

## Embed the JS host

`createTerminal` replays and records v1 steps, reads host canvas RGBA, converts rows, resizes cells, maps cell clicks to artboard coordinates, records pointer steps and switches backends. It does not read or write stdio or change terminal modes. Save this as `embed.mjs` at the repository root and run `node embed.mjs`:

```js
import { createCanvas } from "@napi-rs/canvas";
import { createTerminal } from "./packages/lab/terminal.mjs";
import { installNodeCanvas } from "./tools/lab/node-canvas.mjs";
import { backend } from "./tools/lab/backend.mjs";
import { skyBytes } from "./tools/artboards/sky.mjs";

installNodeCanvas({ blobOnly: true });
const bytes = skyBytes();
const base = {
  version: 1,
  board: 0,
  machine: 0,
  clip: -1,
  watch: [{ path: "mode", kind: "enum" }],
  steps: [],
};
const open = runtime => backend(runtime, bytes, base);
const terminal = await createTerminal({
  backend: await open("moonbit"),
  trace: base,
  createCanvas,
  cols: 48,
  rows: 14,
  background: 0x101822,
  openBackend: open,
});

try {
  terminal.dispatch({ op: "act", target: { label: "Night", role: 12 } });
  terminal.dispatch({ op: "advance", seconds: 0 });
  const hit = terminal.click(4, 6, { hold: 16 });
  terminal.resize(64, 18);
  await terminal.switchBackend("official");
  const officialRows = terminal.lines();
  await terminal.switchBackend("aot");
  const aotRows = terminal.lines();
  const recording = terminal.trace();
  process.stdout.write(aotRows.join("\n") + "\n");
  console.error(
    `click=${hit} steps=${recording.steps.length} ` +
    `official=${officialRows.length} aot=${aotRows.length} sha256=${recording.sha256}`,
  );
} finally {
  terminal.dispose();
}
```

| API | Behavior |
| --- | --- |
| `lines()` | Redraw the current frame on the host canvas and return new truecolor rows |
| `dispatch(step)` | Validate and record one v1 step |
| `click(column, row, { hold })` | Record a pointer click at cell center with press duration `hold` in milliseconds (default 0), returning whether it lands in the artboard |
| `cellToBoard(column, row)` | Return `null` for invalid or non-integer cells, otherwise `x`, `y` and `inside`, which is `false` in scaled letterboxing |
| `resize(columns, rows)` | Change cell size while preserving the session and record |
| `trace()` | Return a v1 record carrying the file `sha256` |
| `reset()` | Replay the initial record |
| `switchBackend(name)` | Build a new backend from the current record. Failure keeps the previous session, record, position and frame and returns the error |
| `dispose()` | Idempotent cleanup |

## Command-line TUI

```sh
node tools/lab.mjs tui @sky
node tools/lab.mjs tui @sky --once --cols 64 --rows 20
node tools/lab.mjs tui @sky --runtime official --save _build/tui-trace.json
```

Interactive mode requires TTY input and output or exits 2. `--once` needs no TTY and writes one frame plus newline without alternate screen, hidden cursor, raw mode or keyboard reads, suiting pipes. `--cols` is 1..512 (default 80) and `--rows` is 1..256 (default 20), with an enlarge prompt under 24x8. `--save` only creates new files.

Limits in `node tools/lab.mjs --help`: assets up to 16 MiB (AOT 1 MiB), records up to 1 MiB and 2048 steps, normal commands 30 seconds, and interactive `tui` exempt from the wrapper timeout.

| Key | Action |
| --- | --- |
| `Space` | Pause or resume playback and record it |
| `Tab`, `Shift+Tab` | Select the next or previous input |
| `Enter`, `Left`, `Right` | Adjust the current input. Triggers fire, booleans toggle and numbers step by range |
| `S` | Select the next semantic action |
| `A` | Run the current semantic action |
| `R` | Reset to the initial record |
| `B` | Cycle `moonbit`, `official`, `aot`. Failure keeps the current content and moves to the next candidate |
| `Q`, `Esc`, `Ctrl+C`, `Ctrl+D` | Exit and restore the terminal |

Interaction replaces control characters in labels, status and errors before display. Normal or key exits, errors and caught SIGINT, SIGTERM or SIGHUP restore the original terminal mode, cursor, alternate screen and listeners. `--once` exits 0, while replay failure, invalid requests or interactive mode without a TTY exits 2.

See [compatibility verification](../development/verification.md) for verification scope.
