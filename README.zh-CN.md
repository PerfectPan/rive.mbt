# rive.mbt

[English](README.md) | 简体中文

一个用于测试和编译 Rive 7.x `.riv` 素材的 MoonBit 工具链。同一批输入可在官方 Web SDK、MoonBit 播放器和受支持的 AOT 模块之间重放，核心可在 JS、Wasm-GC 和 Native 上运行。

## 快速开始

安装 [MoonBit](https://www.moonbitlang.com/download/)（已验证 `1.0.0-rc2+ca74ebe6d`）以及用于预览和宿主代码的 Node.js 20 或更高版本。所有开发检查请使用 Node.js 26。在仓库根目录运行：

```sh
npm ci --ignore-scripts
npm run build
```

## 比较和搜索交互

运行 `npm run lab` 构建本地 Rive Lab 页面，用于跨后端重放和并排比较。用内置样本运行第一条命令行比较：

```sh
node tools/lab.mjs diff @gate @gate-next --runtime official
```

`diff` 发现真实可观察差异时退出 1：`@gate` 和 `@gate-next` 是在官方后端比较同一控件的两个版本，`events` 左侧为 `["Success"]`、右侧为 `[]`。`reach` 查找达到目标的步骤，`mutate` 检查保存的记录能否测出阈值改动。保存与回放记录、其他搜索和记录格式见[交互记录与命令行](docs/reference/interaction-records.zh-CN.md)。

## AOT 与终端输出

```sh
node tools/lab.mjs tui @sky --once --cols 64 --rows 20
node tools/compile.mjs examples/signal.riv -o _build/signal.mjs
node tools/compile.mjs examples/koi.riv --machine 0 -o _build/koi.html --html
```

`tui` 加 `--once` 打印一帧终端画面，无需 TTY。`compile.mjs` 把受支持的固定控件转换成无需运行时的独立 ES 模块或自包含 HTML 文件。不支持的脚本、任意数据绑定和矢量范围外的记录会被明确拒绝。

## 离线预览

![MoonBit 播放器绘制锦鲤画面并叠加骨骼](docs/reference/koi.webp)

直接打开生成的 `index.html`。页面、播放器和五个原创示例都在一个文件里，无需启动服务器。可拖入不超过 16 MiB 的本地 `.riv` 文件。页面不会上传文件，也不会自动下载字体或图片。打开坏文件时保留此前能播放的画面。

页面在支持 Wasm-GC 和 JavaScript 字符串内置函数时使用 Wasm-GC 桥接，否则回退到 JS 桥接。地址后加 `?backend=js` 或 `?backend=wasm-gc` 可以指定后端。显式指定不可用的后端会报错。

## 在 MoonBit 中使用

仓库模块名为 `PerfectPan/rive`，源码和清单位于 `rive/`。根目录的 `moon.work` 列出 `./rive`。若其他项目把本检出挂载为 `./rive.mbt`，在该项目的 `moon.work` 中加入 `./rive.mbt/rive`，在 `moon.mod` 声明 `"PerfectPan/rive@0.1.0"`，并在 `moon.pkg` 导入 `"PerfectPan/rive/player"`。可从仓库根目录运行 `moon -C rive doc` 生成本地 API 文档。

以下示例接收构建生成的 `examples/radio.riv` 字节，把频率设置为 93 MHz，然后推进一帧。`npm run test:consumer` 会在独立的下游模块中编译这段代码，检查两个相邻姿态的权重是否各为 50%。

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

`picture.draws` 是有序绘制指令，`picture.bones` 给出关节和骨骼端点，`picture.contributions` 记录混合权重。坐标换算和完整接口见下方的宿主输入与运行时文档。

## 指南与参考

| 任务 | 文档 |
| --- | --- |
| 把指针、滚轮、按键和文字输入送到画板 | [宿主输入](docs/guides/host-input.zh-CN.md) |
| 在 Rive Lab 中重放和比较操作 | [Rive Lab 工作台](docs/guides/runtime-lab.zh-CN.md) |
| 升级官方 SDK 前检查热区和布局 | [SDK 升级检查](docs/guides/sdk-upgrade.zh-CN.md) |
| 把宿主像素转换成终端单元并嵌入交互终端 | [终端绑定与 TUI](docs/guides/terminal-binding.zh-CN.md) |
| 载入、播放、绑定输入并读取一帧 | [运行时接口与支持范围](docs/reference/runtime.zh-CN.md) |
| 把固定控件编译成独立模块并了解支持范围 | [矢量模块编译](docs/reference/compiled-modules.zh-CN.md) |
| 通过命令行记录、回放、比较、搜索、变异和检查 | [交互记录与命令行](docs/reference/interaction-records.zh-CN.md) |

## 验证

```sh
npm run verify
```

完整验证需要 Git 检出、本地 C 编译器和 Python 3.9 或更高版本。首次运行会在仓库外单独获取固定版本的 [Rive 参考实现](https://github.com/rive-app/rive-runtime/tree/8f65f9129ea55002c5021a4c631a1642368de7c2)。只想离线检查 MoonBit 核心时可运行 `npm run verify:core`，无需下载上游样本或安装 npm 依赖。自动化与手动检查范围见[兼容性验证](docs/development/verification.zh-CN.md)。

从[文档索引](docs/README.md)、[运行时架构](docs/architecture/overview.zh-CN.md)和[打包 README](rive/README.zh-CN.md)开始查阅。项目采用 [MIT 许可证](LICENSE)，上游材料见[第三方声明](THIRD_PARTY_NOTICES.md)。
