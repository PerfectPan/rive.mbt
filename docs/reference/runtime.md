# 运行时接口与支持范围

`PerfectPan/rive` 负责读取 Rive 7.x 的二进制数据和采样动画。`PerfectPan/rive/player` 负责驱动播放和交互。两个包只依赖 MoonBit 标准库，可以在 JS、Wasm-GC 和 Native 上使用。`bridge` 仅为 JS 宿主提供适配。

完整类型和函数签名见[根包](../../pkg.generated.mbti)、[播放器](../../player/pkg.generated.mbti)和 [JS 接口](../../bridge/pkg.generated.mbti)。[独立调用方](../../test/consumer_test.mbt)演示如何从外部模块加载字节、选择画板、发送指针输入和读取画面。

## 读取文件

| 目标 | 入口 | 结果 |
| --- | --- | --- |
| 检查文件头和原始记录 | `@rive.decode(bytes)` | `RivFile` 包含版本、文件 ID、属性类型表和有序的对象记录。解码失败抛出 `DecodeError`。 |
| 访问时间线 | `@rive.animations(file)` | 每条 `Clip` 标记所在画板，起止帧表示工作区。 |
| 查看回调关键帧 | `@rive.callbacks(file)` | 按画板、时间线和目标区分回调轨道。 |
| 采样一个属性 | `@rive.sample(track, frame)` | 以帧为单位。越过起止帧时取相邻端点，空轨道或 NaN 返回 `None`。 |
| 准备播放 | `@player.load(bytes)` | 校验画板、动画和资源引用，返回 `Movie`。 |

原始解码器保留类型已知的属性。对未收录在[属性字典](../../schema.mbt)中的字段，解码器尝试按文件内的类型表读取。如果字符串和字节串共用同一个类型编号，无法按 UTF-8 解析的内容保留为 `Blob`。明确声明为字符串的字段必须是有效的 UTF-8。

解码成功后仍可能无法播放。例如，检查工具可以读取 `solar-system.riv` 的对象记录，播放器会拒绝其中的非法混合模式。遇到缺失的嵌套画板或循环引用时，播放器隔离相应的引用，保留其他内容并报告警告。

## 选择和播放

- `movie.info.boards` 给出画板、时间线、状态机、文本和事件信息。索引从 0 开始。`default_machine` 为 −1 表示文件没有指定默认状态机。
- `movie.play(board=0, machine=0)` 创建状态机实例。`movie.play(board=0, clip=0)` 播放单条时间线。两种参数互斥。都省略时优先使用第一条时间线，若不存在则保留画板自身的静态或嵌套内容。
- `player.advance(dt)` 按秒推进。零时长仍会处理状态变化。`player.seek(seconds)` 保留输入、定位时间并清空先前事件，适用于拖动时间轴。两个接口接受 0 至 86,400 的有限值。
- `player.picture()` 只读取当前画面。反复读取不会再次推进动画、触发回调或累积骨骼变换。同一 `Movie` 创建的播放器分别持有时钟、输入和嵌套实例。
- 独立时间线支持单次、循环、往返、反向播放、工作区和整帧量化。状态机可以使用直接混合、按数值插值的姿态混合，以及带三次曲线或弹性曲线的过渡。切换发生在过渡中途时，从当前混合姿态继续。

## 输入、事件与数据绑定

`input(index, value)` 接受有限数值。布尔值和触发器用 0 或 1。触发器在各层读取后清除。嵌套输入使用 `nested_input`、`set_nested_input` 和 `fire_nested_trigger`，路径从当前画板开始。

把指针位置换算为根画板坐标后，调用 `pointer_move`、`pointer_down`、`pointer_up` 和 `pointer_exit`。`pointer_up` 已处理按下和抬起位置匹配的点击。若宿主自行命中测试，可直接传入组件 ID 和事件编号调用 `pointer`。同一次点击只使用其中一种分发方式。

`events()` 读取最近的事件，`take_events()` 读取后清空。要保留事件，应在下次 `advance` 前取走它们。预览页把链接和音频事件作为文本展示，宿主决定是否执行后续操作。

`vm_properties()` 枚举当前绑定实例的属性。`vm_get("child/title")` 使用斜线分隔路径。使用对应的 `vm_set_number`、`vm_set_boolean`、`vm_set_color`、`vm_set_string`、`vm_set_enum_name` 或 `vm_trigger` 更新属性，再调用 `advance(0.0)` 计算画面。颜色使用 32 位 ARGB。`reset_view_model()` 可恢复默认实例。

`set_text_run` 和 `set_text_run_by_id` 用于覆盖已有文字。直接设置的文字优先于帧内的属性值。如果需要动画或数据绑定持续控制该字段，请更新对应的绑定属性。

## 绘制一帧

| 字段 | 使用方式 |
| --- | --- |
| `draws` | 按数组顺序绘制。先应用画板空间的蒙版，再应用当前图形的变换。文字和图片与矢量图形共用绘制顺序。 |
| `paints` | 画笔的 `paths` 为 `None` 时使用图形轮廓，为 `Some([])` 时没有可见路径。弧长裁剪和虚线可产生独立的描边路径。 |
| `bones` | 每节可见骨骼在根画板上的关节和末端位置，已包含父级变换、IK 和嵌套画板变换。骨骼叠层独立绘制。 |
| `layouts` | 布局框的名称、位置和尺寸。可用于观察行列布局、间距、对齐、换行和嵌套内容的实际尺寸。 |
| `clips`、`frames`、`rates` | 按层对齐，依次是代表时间线的索引、当前帧和带符号的播放倍率。 |
| `contributions` | 混合源的层、时间线、帧和权重。直接混合按文件顺序应用，权重之和可以不等于 1。 |

[Canvas 适配器](../../web/canvas.mjs)按绘制指令渲染。[图片模块](../../web/images.mjs)处理 PNG、JPEG、WebP 以及网格变形。[文字模块](../../web/text.mjs)负责浏览器字体加载和测量。字体与图片共用文件级资源编号，二进制内容通过 `font_bytes` 和 `asset_bytes` 单独获取。

[JS 宿主](../../web/runtime.mjs)使用 `new Movie(bytes)` 和 `select(board, clip, machine)`，未指定的索引传 −1。`picture()` 读取，`picture(dt)` 推进，`picture(seconds, true)` 定位。图片准备完成时 `ready()` 返回的 Promise 会结束，`imageIssues()` 提供缺失或解码失败的资源。可通过 `setImage` 提供缺失的图片。替换文件时调用 `dispose()` 释放图片资源，另行释放宿主持有的字体注册。

## 边界

| 检查位置 | 限制 |
| --- | --- |
| [解码](../../decoder.mbt) | 最多 65,536 条类型表记录、200,000 个对象和 1,000,000 条属性。无符号整数字段检查位宽，长度前缀不能越过剩余输入。 |
| [播放导入](../../player/board.mbt) | 16 MiB，最多 512 个画板，单画板 20,000 个组件，全文件合计 100,000 个组件。零尺寸的库画板仍可携带动画或状态机。 |
| [嵌套](../../player/nested.mbt) | 深度最多 16。实例数上限按可达引用数计算，最低 256，最高 4,096，限制小文件的成倍展开。 |
| [浏览器图片解码](../../web/images.mjs) | 压缩数据最多 8 MiB，单边最多 8,192 像素，总计最多 16,777,216 像素。 |

导入成功后应检查 `BoardInfo.warnings` 和每个 `MachineInfo.unsupported`。后者非空时拒绝选择该状态机，其他时间线仍可用。脚本、动态组件列表、部分布局类型、滚动、键盘和手柄交互、部分转换器与文字特效仍有限制。文字命中按布局边界估算，系统字体回退可能改变换行和字形。验证数字的口径见[兼容性验证](../development/verification.md)。
