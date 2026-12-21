# rive.mbt

[English](README.md) | 简体中文

用 MoonBit 解码和播放 Rive 7.x 文件。可以读取 7.x 的 `.riv` 字节，检查动画，
对轨道采样，或驱动播放器为自定义渲染器提供帧数据。核心只依赖 MoonBit 标准库。

## 作为模块使用

将本模块加入工作区或依赖集，在 `moon.pkg` 中导入 `"PerfectPan/rive"`，然后调用
公开的解码接口。输入无效时，示例会抛出 `@rive.DecodeError`。

```mbt
///|
fn describe_riv(data : Bytes) -> String raise {
  let file = @rive.decode(data)
  file.summary()
}
```

根包提供 `@rive.decode`、片段和轨道采样以及属性查询；`PerfectPan/rive/player`
包进一步提供播放、状态机、输入和帧快照。

完整公开接口见[项目文档](https://github.com/PerfectPan/rive.mbt)。本项目采用
MIT 许可证。
