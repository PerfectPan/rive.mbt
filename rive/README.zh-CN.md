# PerfectPan/rive

[English](README.md) | 简体中文

**PerfectPan/rive** 是一个用于读取和播放 Rive 动画（`.riv`）的 MoonBit 库。它根据时间和用户输入更新动画状态，把每一帧的绘制指令交给你的渲染器。

这个库支持 JS、Wasm-GC 和 Native，仅依赖 MoonBit 标准库。需要浏览器工作台或命令行对照工具时，请[下载完整工具包](https://github.com/PerfectPan/rive.mbt/releases/download/v0.1.2/rive.mbt-0.1.2.zip)。

## 安装

### 从 Mooncakes 安装

在应用模块目录中运行以下命令，从 [Mooncakes](https://mooncakes.io/docs/PerfectPan/rive) 安装。

```sh
moon add PerfectPan/rive
```

### 使用本地源码

让 `rive.mbt/` 与 `app/` 同级，模块放在 `rive.mbt/rive/` 下。在上层 `moon.work` 设置 `members = ["./app", "./rive.mbt/rive"]`。在 `app/moon.mod` 中声明依赖，版本与[模块清单](moon.mod)一致。

```text
import {
  "PerfectPan/rive@0.1.2",
}
```

## 快速开始

在 `moon.pkg` 中导入示例用到的两个包。

```text
import {
  "PerfectPan/rive",
  "PerfectPan/rive/player",
}
```

把 Rive 7.x 文件的字节传给 `describe_riv`，可以得到文件版本和对象数量。要获取第一帧，请指定画板和状态机的索引，两者都从 0 开始。

```mbt check
///|
fn describe_riv(data : Bytes) -> String raise {
  @rive.decode(data).summary()
}

///|
fn first_frame(data : Bytes, board : Int32, machine : Int32) -> @player.Picture raise {
  let movie = @player.load(data)
  let player = movie.play(board~, machine~)
  player.advance(0.0)
  player.picture()
}
```

连续播放时请复用同一个播放器。把经过的秒数传给 `advance`，在下一步之前读取事件，再按顺序绘制 `picture().draws`。有些文件能解码但无法播放。播放器不执行嵌入脚本。

公开接口见[解码接口](https://mooncakes.io/docs/PerfectPan/rive)、[播放器接口](https://mooncakes.io/docs/PerfectPan/rive/player)和[终端接口](https://mooncakes.io/docs/PerfectPan/rive/tui)，更多用法见[使用指南](https://github.com/PerfectPan/rive.mbt/tree/main/docs)。

## 参与贡献

开发环境、提交前检查和贡献流程见[贡献指南](https://github.com/PerfectPan/rive.mbt/blob/main/CONTRIBUTING.md)。

## 许可证

PerfectPan/rive 采用 [MIT 许可证](LICENSE)。随包分发的第三方组件及其许可证见[第三方声明](THIRD_PARTY_NOTICES.md)。
