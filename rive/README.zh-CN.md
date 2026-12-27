# PerfectPan/rive

[English](README.md) | 简体中文

用 MoonBit 读取 Rive 7.x 文件。可以检查原始记录，也可以推进状态机，把绘制指令交给自己的渲染器。核心仅依赖 MoonBit 标准库，支持 JS、Wasm-GC 和 Native。

## 引入模块

**使用源码或 ZIP**　把模块放在 `rive.mbt/rive/` 下，让 `rive.mbt/` 与 `app/` 同级。在上层 `moon.work` 设置 `members = ["./app", "./rive.mbt/rive"]`。把下面的依赖加入 `app/moon.mod`，版本号与[模块清单](moon.mod)保持一致。

```text
import {
  "PerfectPan/rive@0.1.0",
}
```

**使用 Mooncakes**　当[注册表](https://mooncakes.io/user/PerfectPan)已列出该模块时，也可直接在应用目录运行 `moon add PerfectPan/rive` 安装。

在使用这些包的 `moon.pkg` 中按需导入。

```text
import {
  "PerfectPan/rive",
  "PerfectPan/rive/player",
}
```

## 检查文件或播放场景

第一个函数只读原始记录。第二个函数要求所选画板上有可播放的状态机。两个索引都从 0 开始。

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

连续播放时请复用同一个播放器。把经过的秒数传给 `advance`，在下一步之前读取事件，再按顺序绘制 `picture().draws`。播放器不执行嵌入脚本。解码成功的文件仍可能无法播放。

详见[解码接口](pkg.generated.mbti)、[播放接口](player/pkg.generated.mbti)和[使用指南](https://github.com/PerfectPan/rive.mbt/tree/main/docs)。命令行、浏览器预览和比较工具随 Git 仓库提供。[MIT 许可证](LICENSE)。
