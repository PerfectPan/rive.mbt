# 在终端播放

[English](terminal-binding.md) | 简体中文

[构建完成](../../README.zh-CN.md#试一次交互回归检查)后，可以输出单帧，也可以进入交互模式。

```sh
node tools/lab.mjs tui @sky --once --cols 64 --rows 20
node tools/lab.mjs tui @sky --runtime official --save _build/sky.json
```

管道中使用 `--once`。交互模式要求标准输入和输出都连接终端。按 `Tab` 选择输入，按 `Enter` 或左右键调整。用 `S` 选择语义动作，`A` 执行，`B` 切换运行时，`Q` 退出。每次保存记录请使用新路径。

## 在 MoonBit 中转换 RGBA

在 `moon.pkg` 中导入 `"PerfectPan/rive/tui"`。每个字符格合并上下两个像素。`columns × rows` 个字符格需要 `columns × (2 × rows)` 个像素，格式为紧密排列、未预乘透明度的 RGBA8。

```mbt check
///|
fn host_rows(rgba : Bytes, columns : Int32, rows : Int32) -> Array[String] {
  guard @tui.Grid::new(rgba, columns, rows, background=0x101822) is Some(grid) else {
    return []
  }
  grid.lines()
}
```

[网格](../../rive/tui/grid.mbt)每行末尾会重置 ANSI 颜色，不带换行。由宿主控制光标和终端模式。

## 嵌入终端视图

将下面的代码存为仓库根目录的 `embed.mjs`，执行 `node embed.mjs`。[JS 绑定](../../packages/lab/terminal.mjs)负责可重放的会话，标准输入输出由调用方处理。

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

要保留操作，请在释放前调用 `terminal.trace()`。如果提供了 `openBackend`，切换失败时会保留原画面和记录。
