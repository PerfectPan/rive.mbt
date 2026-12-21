# 终端网格与 TUI 绑定

[English](terminal-binding.md) | 简体中文

`PerfectPan/rive/tui` 是纯 MoonBit 转换包，不依赖 Node.js。JS 绑定负责播放和读取宿主 Canvas 帧，不处理终端输入输出，命令行 TUI 适配器负责键盘和终端界面。

运行 Node 示例前，先在根目录执行 `npm ci --ignore-scripts` 和 `npm run build`。示例使用已有的 `@napi-rs/canvas`，官方后端还需要本机安装的 `@rive-app/canvas-advanced`，AOT 只接受编译子集。

## 在 MoonBit 中读取宿主 RGBA

在 `moon.pkg` 中导入：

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

`Grid::new(pixels, columns, rows, background=...)` 接收紧凑、非预乘的 RGBA8，长度必须恰好为 `8 * columns * rows` 字节。一个单元使用源图两行，所以高度为 `rows * 2`，宽度为 `columns`。范围是 `columns` 1..512、`rows` 1..256 和 `background` 0xRRGGBB。透明通道按直通 alpha 与背景混合，背景也填充无内容区域。

`grid.cell(column, row)` 返回两像素的 RGB 整数，供宿主绘制光标或状态栏。`grid.lines()` 返回以 `ESC[0m` 结尾的 truecolor ANSI 行，不含换行或光标控制，由 `@tui.ansi_frame(...)` 用换行连接。上下像素相同时输出带背景色的空格，否则输出 `▀`，上像素为前景，下像素为背景。

## 嵌入 JS 宿主

`createTerminal` 负责重放和记录 v1 步骤、读取宿主画布 RGBA、转换终端行、调整单元、把单元点击映射为画板坐标、记录指针步骤和切换后端。它不读写标准输入输出，也不修改终端模式。把以下脚本保存为根目录的 `embed.mjs` 后运行 `node embed.mjs`：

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

| 接口 | 行为 |
| --- | --- |
| `lines()` | 在宿主画布重绘当前帧并返回新的 truecolor 行 |
| `dispatch(step)` | 校验并记录一个 v1 步骤 |
| `click(column, row, { hold })` | 在单元中心记录指针点击，`hold` 为按下毫秒数（默认 0），返回是否落在画板内 |
| `cellToBoard(column, row)` | 无效或非整数单元返回 `null`，否则返回 `x`、`y` 和 `inside`，等比留白中 `inside` 为 `false` |
| `resize(columns, rows)` | 改变单元尺寸并保留会话和记录 |
| `trace()` | 返回带文件 `sha256` 的 v1 记录 |
| `reset()` | 重放初始记录 |
| `switchBackend(name)` | 用当前记录建立新后端，失败时保留原会话、记录、位置和画面并返回错误 |
| `dispose()` | 可重复清理 |

## 命令行 TUI

```sh
node tools/lab.mjs tui @sky
node tools/lab.mjs tui @sky --once --cols 64 --rows 20
node tools/lab.mjs tui @sky --runtime official --save _build/tui-trace.json
```

交互模式要求输入输出都是 TTY，否则退出 2。`--once` 不需要 TTY，只写一帧和换行，不进入备用屏幕、不隐藏光标、不切换原始模式也不读键盘，适合管道。`--cols` 为 1..512（默认 80），`--rows` 为 1..256（默认 20），终端小于 24x8 时提示放大。`--save` 只创建新文件。

其余限制见 `node tools/lab.mjs --help`：素材上限 16 MiB（AOT 为 1 MiB），记录 1 MiB 且最多 2048 步，普通命令 30 秒，交互 `tui` 不受包装超时限制。

| 按键 | 作用 |
| --- | --- |
| `Space` | 暂停或继续播放并记录 |
| `Tab`、`Shift+Tab` | 选择下一个或上一个输入 |
| `Enter`、`Left`、`Right` | 调整当前输入。触发器触发，布尔切换，数值按范围步进 |
| `S` | 选择下一个语义动作 |
| `A` | 执行当前语义动作 |
| `R` | 回到初始记录 |
| `B` | 依次切换 `moonbit`、`official`、`aot`。失败后保留当前内容并移到下一个候选 |
| `Q`、`Esc`、`Ctrl+C`、`Ctrl+D` | 退出并恢复终端 |

交互中标签、状态和错误先替换控制字符再显示。正常退出、按键退出、错误以及捕获的 SIGINT、SIGTERM 或 SIGHUP 都会恢复原来的终端模式、光标、备用屏幕和监听器。`--once` 退出 0，回放失败、无效请求或交互模式缺少 TTY 退出 2。

验证范围见[兼容性验证](../development/verification.zh-CN.md)。
