# rive.mbt

[English](README.md) | 简体中文

**rive.mbt** 是一套以 MoonBit 为核心的 Rive 动画运行时与工具链。

运行时支持 JS、Wasm-GC 和 Native，可以解析 `.riv` 文件、播放时间轴动画并驱动状态机。借助 Rive Lab 和命令行工具，你可以重放交互、与 Rive 官方 Web SDK 对照并自动执行回归测试。编译器还能将支持的矢量控件预编译为独立的 JavaScript 模块或 HTML 页面。

[交互演示](https://perfectpan.github.io/rive.mbt/) · [Rive Lab][lab] · [下载完整工具包（ZIP）](https://github.com/PerfectPan/rive.mbt/releases/download/v0.1.2/rive.mbt-0.1.2.zip) · [MoonBit 模块](https://mooncakes.io/docs/PerfectPan/rive) · [文档](docs/README.md)

![Rive Lab 中的山湖动画、点击记录和清晨、白天、夜晚之间的切换路径](docs/reference/lab.webp)

## 功能

- **在 MoonBit 应用中集成运行时**，[读取动画数据](rive/README.zh-CN.md)、向状态机发送输入，用自己的渲染器绘制画面，或[在终端显示](docs/guides/terminal-binding.zh-CN.md)。
- **离线预览动画**，在浏览器里查看时间轴和骨骼，文件留在本机。
- **录制并重放交互**，把[操作记录](docs/guides/runtime-lab.zh-CN.md)保存为单个 HTML 文件分享给同事，或在每次重放时[检查预期事件](docs/reference/interaction-records.zh-CN.md)。
- **对比版本**，找出能复现[两版素材](docs/guides/compare-assets.zh-CN.md)或[两个 SDK 版本](docs/guides/sdk-upgrade.zh-CN.md)之间行为差异的操作。
- **导出独立控件**，将[支持的矢量控件](docs/reference/compiled-modules.zh-CN.md)编译成 JavaScript 模块或 HTML 页面，运行时无需 Rive SDK。

## 安装

### 浏览器工具和命令行

将 `.riv` 文件拖入[在线预览页](https://perfectpan.github.io/rive.mbt/preview/)即可播放。要离线使用，请解压工具包并打开 `index.html`。工作台用法见[快速开始](#快速开始)。

使用命令行需要安装 Node.js 20 或更高版本，并在解压目录运行 `npm ci --ignore-scripts`。

### MoonBit 库

要在自己的应用中集成运行时，请在 MoonBit 模块目录中运行以下命令。

```sh
moon add PerfectPan/rive
```

### 从源码构建

要自行构建浏览器工具和命令行，请安装 [MoonBit](https://www.moonbitlang.com/download/)（`moonc` 1.0.0-rc3 或更高版本）和 Node.js 20 或更高版本，在仓库根目录运行以下命令。

```sh
moon version --all
npm ci --ignore-scripts
npm run lab
```

构建后，`index.html` 是预览页，`_build/lab/index.html` 是 Rive Lab 工作台。

## 快速开始

打开[在线工作台][lab]，或使用工具包中的 `_build/lab/index.html`。在默认的「山湖天色」样本中勾选「并排对照」，再点击湖面下方的月亮图标。两个播放器都应从清晨（`Dawn`）切换到夜晚（`Night`）。

## 用法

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

## 参与贡献

只安装了 MoonBit 也可以用 `moon test --target wasm-gc` 检查核心功能。要运行[完整测试](docs/development/verification.zh-CN.md)，请按[贡献指南](CONTRIBUTING.md)配置环境，再用 Node.js 26 运行 `npm run verify`。

## 许可证

rive.mbt 采用 [MIT 许可证](LICENSE)。Rive 运行时和 Web SDK 的许可信息见[第三方声明](THIRD_PARTY_NOTICES.md)。

[lab]: https://perfectpan.github.io/rive.mbt/lab/
