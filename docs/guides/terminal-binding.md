# 终端网格与 TUI 绑定

`PerfectPan/rive/tui` 的网格是纯 MoonBit 包，不需要 Node.js。MoonBit 应用自己准备 RGBA8 并导入 `PerfectPan/rive/tui`。JS 绑定负责播放并从宿主 Canvas 读取帧，不处理终端输入输出。命令行 TUI 适配器拥有键盘和终端界面。运行仓库里的 Node 示例前，先在根目录执行 `npm ci --ignore-scripts` 和 `npm run build`。Node 示例使用仓库已有的 `@napi-rs/canvas`，官方后端还需要本机安装的 `@rive-app/canvas-advanced`，AOT 只接受编译子集。

## 在 MoonBit 中读取宿主 RGBA

`PerfectPan/rive/tui` 只做转换，不读写终端、不缩放、不添加边框或文字。`Grid::new(pixels, columns, rows, background=...)` 接收紧凑、非预乘的 RGBA8，长度必须恰好是 `8 * columns * rows` 字节。一个字符单元占用源图的上下两行像素，所以源图高度是 `rows * 2`，宽度是 `columns`。`columns` 为 1..512，`rows` 为 1..256，`background` 是 0xRRGGBB。透明通道按直通 alpha 与背景逐通道混合，背景也填在没有内容的区域。

在应用的 `moon.pkg` 中导入：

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

`grid.cell(column, row)` 单独返回该单元上下两像素的 RGB 整数，宿主可用它绘制自己的光标或状态栏。`grid.lines()` 返回每行 truecolor ANSI 字符串，行末带 `ESC[0m`，不含换行、光标移动或屏幕控制。`@tui.ansi_frame(rgba, columns, rows, background)` 用换行连接这些行。上、下像素相同时该单元输出带背景色的空格，否则输出 `▀`，上像素为前景色，下像素为背景色。

## 嵌入 JS 宿主

`createTerminal` 负责重放和记录 v1 步骤、从宿主画布读取 RGBA、转换为终端行、调整单元尺寸、把单元点击换算成画板坐标并记录指针步骤，以及切换后端。它不读写标准输入输出，也不改终端模式。以下脚本从仓库根目录保存为 `embed.mjs` 后运行 `node embed.mjs`：

```js
import { createCanvas } from "@napi-rs/canvas";
import { createTerminal } from "./lab/terminal.mjs";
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

`terminal.lines()` 每次调用都会把当前帧画到宿主画布并返回新的 truecolor 行。`terminal.dispatch` 校验并记录一个 v1 步骤。`terminal.click(column, row, { hold })` 用单元中心坐标记录一次指针点击，`hold` 是按下保持的毫秒数，默认 0，返回是否落在画板内。`terminal.cellToBoard(column, row)` 对越界或非整数单元返回 `null`，对合法单元返回含 `x`、`y` 和 `inside` 的结果，落在等比缩放留白中时 `inside` 为 `false`。`terminal.resize(columns, rows)` 只改变单元尺寸并保持当前会话和记录，`terminal.trace()` 返回带文件 `sha256` 的 v1 记录，`terminal.reset()` 从初始记录重放。`terminal.switchBackend(name)` 用当前记录在新后端建立实例，失败时保留原来的会话、记录、位置和画面并把错误交给调用方，`terminal.dispose()` 可重复调用。

## 命令行 TUI

```sh
node tools/lab.mjs tui @sky
node tools/lab.mjs tui @sky --once --cols 64 --rows 20
node tools/lab.mjs tui @sky --runtime official --save _build/tui-trace.json
```

交互模式要求标准输入和输出都是 TTY，否则以退出码 2 结束。`--once` 不需要 TTY，向标准输出写一帧和换行，不进入备用屏幕、不隐藏光标、不切换原始模式，也不读取键盘，适合管道。`--cols` 为 1..512（默认 80），`--rows` 为 1..256（默认 20），终端小于 24x8 时只显示放大提示。`--save` 只创建新文件。其余限制见 `node tools/lab.mjs --help`：素材 16 MiB（AOT 为 1 MiB），记录 1 MiB 且最多 2048 步，普通命令 30 秒，交互 `tui` 不受包装超时限制。

| 按键 | 作用 |
| --- | --- |
| `Space` | 暂停或继续播放并记录 |
| `Tab`、`Shift+Tab` | 选择下一个或上一个输入 |
| `Enter`、`Left`、`Right` | 调整当前输入，触发器触发，布尔切换，数值按范围步进 |
| `S` | 选择下一个语义动作 |
| `A` | 执行当前语义动作 |
| `R` | 回到初始记录并重置 |
| `B` | 在 `moonbit`、`official`、`aot` 之间切换，失败后保留当前内容并移到下一个候选 |
| `Q`、`Esc`、`Ctrl+C`、`Ctrl+D` | 退出并恢复终端 |

交互中标签、状态和错误先替换控制字符再显示。正常退出、按键退出、错误以及捕获到的 SIGINT、SIGTERM、SIGHUP 都会恢复原来的终端模式、光标、备用屏幕和监听器。`--once` 成功退出 0，回放失败、无效请求或交互模式缺少 TTY 退出 2。验证范围见[兼容性验证](../development/verification.md)。
