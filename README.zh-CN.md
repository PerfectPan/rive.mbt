# rive.mbt

[English](README.md) | 简体中文

**rive.mbt** 是一套以 MoonBit 为核心的 Rive 交互动画运行时与工具链。

## 功能

- **静态编译（AOT）** 可将[支持的矢量控件](docs/reference/compiled-modules.zh-CN.md)编译成独立的 JavaScript 模块，无需加载原始 `.riv` 文件或 Rive SDK 就能响应输入。[试试昼夜切换控件][sky]。
- **录制并重放交互**。用 [Rive Lab](docs/guides/runtime-lab.zh-CN.md) 录下点击、输入变化和时间间隔。分享[一个 HTML 文件][replay]，同事就能逐步对照 MoonBit 和 Rive 官方 Web SDK 的响应。
- **对比两版素材**，自动[找出让两个 `.riv` 文件表现不同的操作](docs/guides/compare-assets.zh-CN.md)，并缩短复现步骤。在[提交按钮示例](#比较两个版本的提交按钮)中，进度为 75% 时只有旧版会触发 `Success`。
- **把操作记录变成回归测试**。用[命令行工具](docs/reference/interaction-records.zh-CN.md)查找能触发指定事件的输入，重放时检查事件和绑定值。还可以改变转场阈值，验证哪些变化会被测试漏掉。
- **验证 SDK 升级**。用[两个版本的 Web SDK](docs/guides/sdk-upgrade.zh-CN.md) 运行同一份素材，检查点击是否失效、布局是否偏移。
- **离线预览动画**。在[预览页](https://perfectpan.github.io/rive.mbt/preview/)拖动时间轴、查看骨骼、修改绑定值，文件始终留在本机。
- **集成 MoonBit 运行时**。在 JS、Wasm-GC 或 Native 上[播放时间轴动画、驱动状态机](rive/README.zh-CN.md)。你可以用自己的渲染器绘制每一帧，也可以[在终端里操作控件](docs/guides/terminal-binding.zh-CN.md)。

## 安装

### MoonBit 库

在 MoonBit 模块目录中运行以下命令，安装 [PerfectPan/rive](https://mooncakes.io/docs/PerfectPan/rive)。

```sh
moon add PerfectPan/rive
```

### 浏览器工具和命令行

[下载 0.1.3 工具包（ZIP）](https://github.com/PerfectPan/rive.mbt/releases/download/v0.1.3/rive.mbt-0.1.3.zip)，解压后打开 `rive.mbt/index.html`，即可预览本地 `.riv` 文件。压缩包内的预览页和 Rive Lab 是较早的版本。要使用当前工作台和样本，可以按[快速开始](#快速开始)在线体验，或[从源码构建](#从源码构建)。

使用命令行工具需要安装 Node.js 20 或更高版本，并在解压后的 `rive.mbt` 目录中运行 `npm ci --ignore-scripts`。

### 从源码构建

要自行构建浏览器工具和命令行，请安装 [MoonBit](https://www.moonbitlang.com/download/)（`moonc` 1.0.0-rc3 或更高版本）和 Node.js 20 或更高版本，在仓库根目录运行以下命令。

```sh
moon version --all
npm ci --ignore-scripts
npm run lab
```

构建后，`index.html` 是预览页，`_build/lab/index.html` 是 Rive Lab 工作台。

## 快速开始

先看[交互演示](https://perfectpan.github.io/rive.mbt/)，或直接打开 [Rive Lab][lab] 编译第一个控件。从源码构建后，也可以离线打开 `_build/lab/index.html`。

1. 在默认样本「极光观测站」中选择 **静态编译 → 编译当前控件**，查看模块体积和编译耗时。
2. 点击 **下载 .html**，打开下载的文件，选择「爆发」观察极光变化。要将控件集成到应用中，回到工作台点击 **下载 .mjs**。

## 用法

### 将开关静态编译为独立模块（AOT）

在解压后的 `rive.mbt` 目录或完成构建的仓库根目录中运行以下命令，编译 `signal.riv` 的第一个状态机。编译器不会覆盖已有文件。

```sh
node tools/compile.mjs examples/signal.riv --machine 0 -o _build/switch.mjs
```

将以下代码保存为 `_build/toggle.mjs`，与生成的模块放在一起。它会触发 `Toggle` 输入，并将动画推进 320 毫秒。

```js
import { createPlayer } from "./switch.mjs";

const player = createPlayer();
try {
  const before = player.current().clips[0];
  player.input(0, 1);
  player.advance(0.32);
  console.log(before, "→", player.current().clips[0]);
} finally {
  player.dispose();
}
```

运行 `node _build/toggle.mjs`，输出 `0 → 1` 表示动画从 `Off` 切换到了 `On`。运行时无需加载原始 `.riv` 文件或 Rive SDK。

### 比较两个版本的提交按钮

内置示例 `@gate` 和 `@gate-next` 是同一个提交按钮的两个版本。外观没变，允许提交的最低进度从 75% 提高到了 90%。

```sh
node tools/lab.mjs diff @gate @gate-next --runtime official
```

进度为 **75%** 时提交，旧版触发 `Success` 事件，新版没有发出事件。退出码 `1` 表示发现差异。输出中的 `reduced.trace.steps` 给出了复现差异的三步操作。加上 `--all` 可以检查所有画板。

### 在 MoonBit 中使用

在 `moon.pkg` 中导入 `"PerfectPan/rive/player"`。把工具包里 `examples/radio.riv` 的字节传给下面的函数，就能将电台调到 93 MHz，并推进一帧。

```mbt check
///|
fn tune(data : Bytes) -> @player.Picture raise {
  let movie = @player.load(data)
  let player = movie.play(board=0, machine=0)
  player.input(0, 93.0)
  player.advance(1.0 / 60.0)
  player.picture()
}
```

由宿主按顺序绘制 `Picture.draws`。指针坐标换算见[宿主输入](docs/guides/host-input.zh-CN.md)，Rive 7.x 支持范围见[播放限制](docs/reference/runtime.zh-CN.md)。播放器不执行嵌入脚本。

## 文档

在[文档索引](docs/README.md)中查看使用指南、命令行与运行时参考，以及 AOT 支持范围。

## 参与贡献

只安装了 MoonBit 也可以用 `moon test --target wasm-gc` 检查核心功能。要运行[完整测试](docs/development/verification.zh-CN.md)，请按[贡献指南](CONTRIBUTING.md)配置环境，再用 Node.js 26 运行 `npm run verify`。

## 许可证

rive.mbt 采用 [MIT 许可证](LICENSE)。Rive 运行时和 Web SDK 的许可信息见[第三方声明](THIRD_PARTY_NOTICES.md)。

[lab]: https://perfectpan.github.io/rive.mbt/lab/
[sky]: https://perfectpan.github.io/rive.mbt/aot/sky.html
[replay]: https://perfectpan.github.io/rive.mbt/lab/pulse-replay.html
