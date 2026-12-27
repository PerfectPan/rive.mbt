# rive.mbt

[English](README.md) | 简体中文

**rive.mbt** 是一套 Rive 动画播放和调试工具。

在浏览器里用 Rive Lab 打开 `.riv` 文件，录下点击和拖动。让 MoonBit 播放器和 Rive 官方 Web SDK 并排重放同一段操作，就能看到差异出现在哪一步。

[下载完整工具包（ZIP）](https://github.com/PerfectPan/rive.mbt/releases/download/v0.1.2/rive.mbt-0.1.2.zip) · [MoonBit 模块](https://mooncakes.io/docs/PerfectPan/rive) · [全部指南](docs/README.md)

## 在浏览器里试一试

解压工具包，直接打开 `_build/lab/index.html`。在「山湖天色」里勾选「并排对照」，再点击月亮图标。两边的湖景都会从清晨切换到夜晚。

![Rive Lab 中的山湖动画、点击记录和清晨、白天、夜晚之间的切换路径](docs/reference/lab.webp)

## 拿到一个 Rive 文件，可以做什么？

| 想做什么 | 怎么做 |
| --- | --- |
| 预览动画 | 打开 `index.html`，拖入文件即可查看时间轴和骨骼。文件留在本机。 |
| 分享复现步骤 | 用 [Rive Lab](docs/guides/runtime-lab.zh-CN.md) 把动画和操作记录存成一个 HTML 文件，同事打开就能重放。 |
| 比较两版素材 | 按钮改版后不再触发事件？[自动找出能复现差异的操作](docs/guides/compare-assets.zh-CN.md)。 |
| 检查 SDK 升级的影响 | [用两个版本的 SDK 播放同一个文件](docs/guides/sdk-upgrade.zh-CN.md)，定位点击区域或布局的变化。 |
| 把控件嵌入网页 | 将[支持的矢量控件](docs/reference/compiled-modules.zh-CN.md)编译成独立的 JavaScript 模块或 HTML 页面，运行时无需 Rive SDK。 |
| 自动检查交互 | [把预期结果存进操作记录](docs/reference/interaction-records.zh-CN.md)，每次重放时自动核对。 |
| 在 MoonBit 中读取动画 | [查看动画数据](rive/README.zh-CN.md)、驱动状态机，或[在终端显示画面](docs/guides/terminal-binding.zh-CN.md)。 |

## 从源码构建

安装 [MoonBit](https://www.moonbitlang.com/download/)（`moonc` 1.0.0-rc3 或更高版本）和 Node.js 20 或更高版本，然后在仓库根目录构建预览页和 Rive Lab。

```sh
moon version --all
npm ci --ignore-scripts
npm run lab
```

只安装了 MoonBit 也可以用 `moon test --target wasm-gc` 检查核心功能。要运行[完整测试](docs/development/verification.zh-CN.md)，请按[开发环境说明](CONTRIBUTING.md#development-setup)配置环境，再用 Node.js 26 运行 `npm run verify`。

### 改版后，提交按钮还管用吗？

`@gate` 和 `@gate-next` 是同一个提交按钮的两个版本。外观没变，允许提交的最低进度从 75% 提高到了 90%。

```sh
node tools/lab.mjs diff @gate @gate-next --runtime official
```

进度为 **75%** 时提交，旧版触发 `Success` 事件，新版没有发出事件。退出码 `1` 表示发现差异。输出中的 `reduced.trace.steps` 给出了复现差异的三步操作。加上 `--all` 可以检查所有画板。

## 在 MoonBit 中使用

运行 `moon add PerfectPan/rive`，然后在 `moon.pkg` 中导入 `"PerfectPan/rive/player"`。下面的例子把 `examples/radio.riv` 中的电台调到 93 MHz，然后推进一帧。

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

[参与贡献](CONTRIBUTING.md) · [MIT 许可证](LICENSE) · [第三方声明](THIRD_PARTY_NOTICES.md)
