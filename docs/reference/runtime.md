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

时间线关键帧引用当前画板内的插值器。如果未指定引用，保持型关键帧保留前一个值，其他数值轨道使用线性插值。如果显式引用了缺失的插值器，播放器跳过该动画对象的全部属性轨道，保留同一时间线上的其他对象。原始记录仍然可以检查。状态机过渡的处理方式不同，无法解析普通曲线时会使用线性混合。

## 选择和播放

- `movie.info.boards` 给出画板、时间线、状态机、文本和事件信息。索引从 0 开始。`default_machine` 为 −1 表示文件没有指定默认状态机。
- `movie.play(board=0, machine=0)` 创建状态机实例。`movie.play(board=0, clip=0)` 播放单条时间线。两种参数互斥。都省略时优先使用第一条时间线，若不存在则保留画板自身的静态或嵌套内容。
- `player.advance(dt)` 按秒推进。零时长仍会处理状态变化。`player.seek(seconds)` 保留输入、定位时间并清空先前事件，适用于拖动时间轴。两个接口接受 0 至 86,400 的有限值。
- `player.picture()` 只读取当前画面。反复读取不会再次推进动画、触发回调或累积骨骼变换。同一 `Movie` 创建的播放器分别持有时钟、输入和嵌套实例。
- 独立时间线支持单次、循环、往返、反向播放、工作区和整帧量化。状态机可以使用直接混合、按数值插值的姿态混合，以及带三次曲线或弹性曲线的过渡。切换发生在过渡中途时，从当前混合姿态继续。

## 输入、事件与数据绑定

`input(index, value)` 接受有限数值。布尔值和触发器用 0 或 1。触发器在各层读取后清除。嵌套输入使用 `nested_input`、`set_nested_input` 和 `fire_nested_trigger`，路径从当前画板开始。

把指针位置换算为根画板坐标后，调用 `pointer_move`、`pointer_down`、`pointer_up` 和 `pointer_exit`。`pointer_up` 已处理按下和抬起位置匹配的点击。若宿主自行命中测试，可直接传入组件 ID 和事件编号调用 `pointer`。同一次点击只使用其中一种分发方式。

场景使用 `ListenerAlignTarget` 跟随指针时，请发送带位置的事件。直接跟随会把目标移到指针处。开启 `preserveOffset` 时，首次进入只记录起点，此后按位移移动。直接按下也可以确立起点。指针移出后重新进入时，先前的位置不再参与计算。目标缺失或父级变换不可逆时跳过移动。

`events()` 读取最近的事件，`take_events()` 读取后清空。要保留事件，应在下次 `advance` 前取走它们。预览页把链接和音频事件作为文本展示，宿主决定是否执行后续操作。

### 滚动

`player.scroll(x, y, dx, dy)` 与 JS 的 `movie.scroll(x, y, dx, dy)` 都使用根画板坐标。`x`、`y` 是指针位置，`dx`、`dy` 是内容位移。要查看下方内容，传入负的 `dy`。宿主应在换算坐标时一并换算增量。返回 `true` 时本次滚动由画板接收。

同一手势后续的滚轮事件会发往已接收的滚动区域。空闲时间随 `advance(dt)` 推进。调用 `picture()` 可以立即读到位移，重复读取不会让内容继续移动。指针拖动越过场景设置的阈值后，松开时不再触发这次点击。绑定了惯性、回弹或吸附的内容在后续推进时继续运动。滚动条可拖动，也可以点击轨道跳转。

焦点移到视口外的布局项后，未绑定滚动物理对象时立即滚动，弹性滚动随 `advance(dt)` 逐帧接近目标。使用 `ClampedScrollPhysics` 时，切换焦点不会自动改变位移。宿主可以在滚动过程中读取焦点框和语义节点的当前位置。手动滚动会打断自动滚动。

### 焦点和按键

| MoonBit | JS | 行为 |
| --- | --- | --- |
| `has_focus_nodes()`、`has_focus()` | `hasFocusNodes()`、`hasFocus()` | 分别判断场景中有没有焦点节点、是否已有节点持有焦点。 |
| `focus_next()`、`focus_previous()` | `focusNext()`、`focusPrevious()` | 按焦点树顺序前进或后退。返回 `false` 时宿主可以继续处理导航。到达边界时是否清空、循环或停留取决于场景设置。 |
| `focus_target(id, path="")` | `focusTarget(id, path = "")` | 指定拥有焦点数据的组件 ID。嵌套路径按组件名称用斜线分隔。不可聚焦、已隐藏或不存在的目标不会接收焦点。 |
| `clear_focus()` | `clearFocus()` | 清除焦点并处理失焦监听器。 |
| `focus_bounds()` | `focusBounds()` | 返回根画板上的 `[minX, minY, maxX, maxY]`。没有焦点或焦点目标没有布局框时，MoonBit 返回空数组，JS 返回 `null`。 |
| `key_input(key, modifiers=0, is_down=true, repeat=false, system_modifier=8)` | `keyInput(key, modifiers = 0, isDown = true, repeat = false)` | 返回按键是否被场景接收。重复按键传入按下状态和 `repeat=true`。抬起时传入 `false` 作为按下状态。 |

按键使用 [Rive 键码](https://github.com/rive-app/rive-runtime/blob/d3a30b84d72cb40da768504f835a9514f287bc18/include/rive/input/focusable.hpp)，例如 A 为 65、Enter 为 257。修饰键按位组合，Shift 为 1，Ctrl 为 2，Alt 为 4，Meta 为 8。接收按键只表示匹配了输入规则，文件中的脚本动作仍然不会执行。

### 文字输入

宿主用 `text_input(text)` 或 JS 的 `textInput(text)` 发送已提交的字符串。输入框接收时返回 `true`，即使已达长度上限。仅监听文字的动作可以更新绑定并返回 `false`。宿主应按返回值决定是否继续处理事件，随后读取需要显示的绑定和画面。

按键和文字分别投递。方向键、Home、End、退格、删除和选区操作使用按键接口。多行输入框可以用 Enter 换行。全选、撤销和重做使用系统修饰键。MoonBit 默认使用 Meta，Windows 宿主应指定 `system_modifier=2`。只接受 2 和 8。JS 按宿主平台选择。普通按键监听器总是看到原始修饰键。

输入框在滚动视口中时，可以点击文字末尾的空白处放置光标。用主键点击输入框外部会失焦。光标位置按估算字宽计算，尚未实现多击选词、选行或拖到边缘自动滚动。遮蔽字段的绘制输出使用圆点，绑定值仍包含原文。自定义调试面板或日志需要自行处理敏感值。

### 手柄

宿主显式提交设备事件。MoonBit 使用 `player.submit_gamepads(data)`，参数类型是 `Bytes`。JS 使用 `movie.submitGamepadsFromBuffer(data)`，参数是 `Uint8Array`。离线预览不会主动枚举或读取设备。

输入使用 [Rive v2 批次格式](https://github.com/rive-app/rive-runtime/blob/d3a30b84d72cb40da768504f835a9514f287bc18/src/input/gamepad_batch.cpp)。多字节数值按小端序写入。开头是值为 2 的 `uint32`，此后每条记录先写一个类型字节和一个 `int32` 设备 ID。

| 类型 | 设备 ID 后的字段 |
| --- | --- |
| 0 连接 | 映射、按钮数、轴数和一个填充字节各占一字节，随后依次写入各按钮和轴的 `float32` 值。映射 0 表示标准手柄。重新连接会重置该设备的快照。 |
| 1 更新 | 一个字节的变更数。每项依次为一种输入的类型字节（0 按钮、1 轴）、一个字节的索引和一个 `float32` 值。 |
| 2 断开 | 无附加字段。断开后需重新连接才能更新。 |

返回 `true` 表示批次已接收。是否触发动作还取决于焦点和监听器。格式错误、更新未连接设备、索引超限或包含非有限值时返回 `false`，整个批次都不生效。选择其他画板或重新选择当前画板时，需重新提交设备连接。

### 语义操作

`player.semantic_nodes()` 返回按阅读顺序排列的可见节点。JS 中调用 `movie.semanticNodes()`。读取不会推进播放。宿主根据节点的 `actions` 提供操作，调用 `semantic_action(key, action)` 或 JS 的 `semanticAction(key, action)`。处理成功时返回 `true`，绑定和选中状态可立即读取。目标隐藏、键无效或操作不匹配时返回 `false`，不触发指针事件。

| 字段 | 含义 |
| --- | --- |
| `key`、`parent_key` | 键只在当前选择内使用。根节点的父键是空字符串。相同标签可能属于不同实例，切换画板后要重新枚举。 |
| `label`、`role` | 可读名称和 Rive 角色编号。未命名的交互节点可以从后代文字或图片得到名称。 |
| `selected`、`expanded`、`state_flags`、`trait_flags` | 选中、展开状态及状态位和特征位。可聚焦组件的首个语义节点满足 `state_flags & 128 != 0` 时，该组件持有焦点。 |
| `x`、`y`、`width`、`height` | 根画板坐标中的外接矩形。空组可从后代取得范围。动画暂时把尺寸变为零时，节点仍可接受操作。 |
| `actions` | 当前可用的 `tap`、`increase`、`decrease`。只有指针监听器的节点不会自动获得语义操作。 |

### 视图模型

`vm_properties()` 枚举当前绑定实例的属性。`vm_get("child/title")` 按斜线分隔的路径查找属性，找不到时返回 `None`。用 `vm_set_number`、`vm_set_boolean`、`vm_set_color` 或 `vm_set_string` 写入对应类型。颜色使用 32 位 ARGB。枚举可以用 `vm_set_enum` 按从 0 开始的索引设置，或用 `vm_set_enum_name` 按名称设置。`vm_trigger` 会递增触发计数。一批修改完成后，调用 `advance(0.0)` 让绑定生效。

数值绑定可以按文件中的区间映射设置分别限制下界和上界，或在越界时循环取值。开启循环后，恰好等于上界的输入仍取上界。映射还支持反转、保持和文件级缓动曲线。双向绑定回写时交换输入和输出区间。如果输入区间宽度为零，播放器返回输出区间的起始值。

`reset_view_model()` 恢复默认实例，`reset_view_model(blank=true)` 使用空白实例。也可以按名称选择实例。例如在 `shared_viewmodel_instance.riv` 的 `child` 画板上调用 `reset_view_model(name="vmi2")`，属性 `label` 的值为 `label-vmi-2`。

重绑保留播放位置、状态机输入和待取事件。名称不存在时，原实例及其修改仍然有效。切换成功后，嵌套画板在下次求值时读取新实例。若要立即刷新嵌套内容，先取走需要保留的事件，再调用 `advance(0.0)`。

列表路径在属性名后接从 0 开始的十进制索引。例如 `vm_properties(path="menu/0")` 列出第一项的属性，`vm_get("menu/0/label")` 读取其名称。交换位置后，同一个路径会指向新位置上的项。其他属性仍可引用移出列表的实例。

| MoonBit | JS | 行为 |
| --- | --- | --- |
| `vm_list_length(path)` | `vmListLength(path)` | 返回当前项数。路径不存在或属性不是列表时，分别返回 `None` 和 `null`。 |
| `vm_list_insert(path, index, model, instance="")` | `vmListInsert(path, index, model, instance = "")` | 按文件中的模型名创建一项。未指定实例名称时，优先用默认模板，没有模板时使用空白实例。索引等于长度时追加。 |
| `vm_list_remove(path, index)` | `vmListRemove(path, index)` | 移除指定行并更新后续行的索引。 |
| `vm_list_swap(path, first, second)` | `vmListSwap(path, first, second)` | 交换两行。按上游规则，两个索引相同且有效时也会通知绑定。 |

编辑成功返回 `true`，索引越界返回 `false`。路径或模型不合法、实例名称不存在、插入后将超过容量或深度限制时抛出错误。JS 索引必须是有符号 32 位整数。一批修改后用 `advance(0.0)` 更新画面，列表变更条件只消费一次这批修改。

`set_text_run` 和 `set_text_run_by_id` 用于覆盖已有文字。直接设置的文字优先于帧内的属性值。如果需要动画或数据绑定持续控制该字段，请更新对应的绑定属性。

## 绘制一帧

| 字段 | 使用方式 |
| --- | --- |
| `draws` | 按数组顺序绘制。先应用画板空间的蒙版，再应用当前图形的变换。文字和图片与矢量图形共用绘制顺序。 |
| `draws[i].paints` | 画笔的 `paths` 为 `None` 时使用图形轮廓，为 `Some([])` 时没有可见路径。弧长裁剪和虚线可产生独立的描边路径。 |
| `bones` | 每节可见骨骼在根画板上的关节和末端位置，已包含父级变换、IK 和嵌套画板变换。骨骼叠层独立绘制。 |
| `layouts` | 布局框在根画板上的位置、名称和尺寸，可用于观察行列、换行、层叠布局和嵌套内容。 |
| `clips`、`frames`、`rates` | 按层对齐，依次是代表时间线的索引、当前帧和带符号的播放倍率。 |
| `contributions` | 混合源的层、时间线、帧和权重。直接混合按文件顺序应用，权重之和可以不等于 1。 |

层叠布局（Stack）中的普通子项共享容器的内容区。填充子项可以铺满背景，固定尺寸的子项按容器对齐方式或自身的水平对齐设置定位。自动外边距优先分配剩余空间。相对偏移同时作用于绘制和点击区域。嵌套画板可以重叠显示。

网格布局（Grid）支持固定值、百分比、分数单位（`fr`）、自动轨道和 `minmax`。行列从 1 开始，0 表示自动放置，−1 表示最后一条显式轨道。用数值绑定修改位置或跨度后，调用 `advance(0.0)` 再读取布局框。缺少轨道或轨道配置超出支持范围时检查 `LayoutGrid` 警告。

带有 `LayoutParticipant` 的图形、文字和图片可以在弹性、网格和层叠布局中单独占位。`layouts` 给出分配给宿主组件的布局框。旋转、局部偏移、图片适配和文字原点都会使实际绘制边界与布局框不同。缺少外部资源时仍可能有布局框。判断能否显示图片还需要检查资源内容。

布局组件启用裁剪时，直接附着的填充和描边都受自身轮廓裁剪。独立前景层（`ForegroundLayoutDrawable`）使用同一轮廓和变换，可以画到该组件边界之外，仍受外层容器裁剪。

[Canvas 适配器](../../web/canvas.mjs)按绘制指令渲染。[图片模块](../../web/images.mjs)处理 PNG、JPEG、WebP 以及网格变形。[文字模块](../../web/text.mjs)负责浏览器字体加载和测量。字体与图片共用文件级资源编号，二进制内容通过 `font_bytes` 和 `asset_bytes` 单独获取。

[JS 宿主](../../web/runtime.mjs)使用 `new Movie(bytes)` 和 `select(board, clip, machine)`，未指定的索引传 −1。`picture()` 读取，`picture(dt)` 推进，`picture(seconds, true)` 定位。图片准备完成时 `ready()` 返回的 Promise 会结束，`imageIssues()` 提供缺失或解码失败的资源。可通过 `setImage` 提供缺失的图片。替换文件时调用 `dispose()` 释放图片资源，另行释放宿主持有的字体注册。

## 边界

| 检查位置 | 限制 |
| --- | --- |
| [解码](../../decoder.mbt) | 最多 65,536 条类型表记录、200,000 个对象和 1,000,000 条属性。无符号整数字段检查位宽，长度前缀不能越过剩余输入。 |
| [播放导入](../../player/board.mbt) | 16 MiB，最多 512 个画板，单画板 20,000 个组件，全文件合计 100,000 个组件。零尺寸的库画板仍可携带动画或状态机。 |
| [网格](../../player/grid_tracks.mbt) | 每个方向最多解算 256 条轨道，包含隐式轨道。行列编号限制在 −256 到 256，每项在一个方向最多跨 64 条轨道。超限的动态数值会受限，导入警告只检查文件中的静态配置。 |
| [语义树](../../player/semantic.mbt) | 每次查询最多收集 4,096 个节点，计入嵌套边界。遍历深度上限为 64，派生名称最多 4,096 个 UTF-16 码元。超出范围的节点可能不出现在结果中。 |
| [手柄输入](../../player/gamepad_batch.mbt) | 每批最多 65,536 字节、1,024 条记录。每个播放器最多连接 64 台设备，每台最多 32 个按钮和 16 根轴。 |
| [文字编辑](../../player/text_input_state.mbt) | 每个输入框最多 65,536 个 Unicode 标量值，文件还可以指定更小的字符或行数上限。撤销和重做共用最多 128 个快照，合计最多 262,144 个 UTF-16 码元。光标按标量值移动，组合字形可能需要多次退格。 |
| [嵌套](../../player/nested.mbt) | 深度最多 16。实例数上限按可达引用数计算，最低 256，最高 4,096，限制小文件的成倍展开。 |
| [视图模型](../../player/viewmodel.mbt) | 每个播放器当前的绑定最多展开 512 个实例，嵌套深度最多 16。重绑次数不占用新实例的额度。 |
| [视图模型列表](../../player/viewmodel_list.mbt) | 每个列表最多 1,024 项，多个位置可以引用同一个实例。文件内预设列表超限时只保留前 1,024 项并报告 `ViewModelListLimit`。运行中插入失败时不会留下部分行。 |
| [浏览器图片解码](../../web/images.mjs) | 压缩数据最多 8 MiB，单边最多 8,192 像素，总计最多 16,777,216 像素。 |

导入成功后应检查 `BoardInfo.warnings` 和每个 `MachineInfo.unsupported`。后者非空时拒绝选择该状态机，其他时间线仍可用。播放器不执行文件内脚本。动态组件列表、虚拟化与无限滚动、部分转换器和文字特效仍有限制。滚轮接口不接收平台提供的精细触控板阶段或动量事件。文字命中按布局边界估算，系统字体回退可能改变换行和字形。验证数字的口径见[兼容性验证](../development/verification.md)。
