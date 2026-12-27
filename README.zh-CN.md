# rive.mbt

[English](README.md) | 简体中文

测试 Rive 7.x `.riv` 文件在交互时的表现。可以用同一个 Web SDK 比较两版素材，保存复现差异的操作，也可以用 [MoonBit 模块](rive/README.zh-CN.md)驱动自己的渲染器。

## 试一次交互回归检查

从源码运行需要 [MoonBit](https://www.moonbitlang.com/download/) 和 Node.js 20 或更高版本。[项目验证](CONTRIBUTING.md#development-setup)使用 Node.js 26。在仓库根目录执行以下命令。

```sh
npm ci --ignore-scripts
npm run build
node tools/lab.mjs diff @gate @gate-next --runtime official
```

**预期退出码为 1。** 两版控件都能加载。进度为 75% 时提交，旧版触发 `Success`，新版没有事件。输出 JSON 中的 `reduced.trace.steps` 给出了复现差异的三步操作。

改用自己的文件时，请按[比较两版素材](docs/guides/compare-assets.zh-CN.md)操作。加上 `--all` 可检查其他画板。没有发现差异的结论只适用于测过的画板、模式和输入。

## 本地预览

如果下载包已包含网页，可以跳过构建。打开 `index.html`，拖入不超过 16 MiB 的本地文件。预览页可离线使用，跳过嵌入脚本，也不会下载缺失的字体或图片。需要并排播放或分享复现记录时，运行 `npm run lab`，打开 `_build/lab/index.html` 进入 [Rive Lab](docs/guides/runtime-lab.zh-CN.md)。

![锦鲤示例及骨骼叠加效果](docs/reference/koi.webp)

## 在 MoonBit 中使用

按[模块说明](rive/README.zh-CN.md)导入 `"PerfectPan/rive/player"`。传入 `examples/radio.riv` 的字节，下面的函数会把电台调到 93 MHz 并推进一帧。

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

由宿主按顺序绘制 `Picture.draws`。坐标换算见[宿主输入](docs/guides/host-input.zh-CN.md)，播放限制见[运行时指南](docs/reference/runtime.zh-CN.md)。

## 更多用法

[命令行和操作记录](docs/reference/interaction-records.zh-CN.md) · [SDK 升级检查](docs/guides/sdk-upgrade.zh-CN.md) · [独立控件](docs/reference/compiled-modules.zh-CN.md) · [终端](docs/guides/terminal-binding.zh-CN.md)

[文档索引](docs/README.md) · [参与贡献](CONTRIBUTING.md) · [MIT 许可证](LICENSE) · [第三方声明](THIRD_PARTY_NOTICES.md)
