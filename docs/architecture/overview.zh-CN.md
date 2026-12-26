# 从文件到交互画面

[English](overview.md) | 简体中文

一帧画面从文件字节沿这些层变为可交互的 Canvas 画面。公开接口与限制见[运行时参考](../reference/runtime.zh-CN.md)，检查方式与阈值见[兼容性验证](../development/verification.zh-CN.md)。

```text
.riv bytes -> RivFile -> Movie -> Player -> Picture -> Canvas 2D
```

## 包与分层

MoonBit 模块 `PerfectPan/rive` 位于 `rive/`，保留 `PerfectPan/rive/player` 等子包路径。

| 分层 | 所属代码 | 约束 |
| --- | --- | --- |
| 文件模型 | [解码器](../../rive/decoder.mbt)、[属性字典](../../rive/schema.mbt)、[时间线](../../rive/animation.mbt) | 只处理记录与键控轨道，不做播放校验或保存运行状态 |
| 播放器 | [播放推进](../../rive/player/playback.mbt) | 保存可移植的状态、时钟、布局与绘制指令，不依赖 Canvas、DOM 或字体引擎 |
| 桥接层 | [桥接层](../../rive/bridge/bridge.mbt) | 在单个播放器上适配句柄语义，不包含宿主策略 |
| 宿主 | [宿主运行时](../../packages/host/runtime.mjs) | 负责 Canvas、DOM、图片与字体适配，不持有播放状态 |
| 工作台与工具 | [会话](../../packages/lab/session.mjs)、[检查工具](../../rive/inspection/check.mbt)、[AOT 编译前端](../../rive/aot/lower.mbt)、[代码生成](../../packages/aot/emit.mjs)、[终端网格](../../rive/tui/grid.mbt) | 负责回放、校验、代码生成与终端网格，并明确拒绝不支持的输入 |
| 应用 | [预览页](../../app/preview/app.mjs)、[工作台页面](../../app/lab/app.mjs) | 只包含入口界面与面向用户的选择策略 |

播放、布局和几何在 JS、Wasm-GC 与 Native 上保持同一行为。宿主不会改动共享的解析定义。

## 文件记录与画板编号

解码器按二进制属性类型读取有序记录。检查工具保留可读原始数据，[播放导入](../../rive/player/board.mbt)则单独校验关系、预算与模式，因此读取文件、创建播放器和正确绘制是三个独立判断。

| 引用 | 作用域 | 混用的后果 |
| --- | --- | --- |
| 图片与字体资源 | [文件资源表](../../rive/player/assets.mbt)共用过滤后的顺序并保留原索引 | 插入图片会使后续字体索引错位 |
| 转换器缓动 | [视图模型目录](../../rive/player/viewmodel.mbt)按文件顺序编号插值器，保留脚本槽位并单独解析画板曲线 | 后续数值绑定读取错误曲线 |
| 组件、目标与曲线 | [时间线](../../rive/animation.mbt)和[状态机](../../rive/player/machine.mbt)在所属画板内解析，绑定附在目标上 | 一个画板套用另一个画板的曲线 |
| 嵌套画板 | [嵌套引用](../../rive/player/nested.mbt)指向文件中的画板，组件编号只在父画板内有效 | 空槽位被当作画板 0 |

损坏的父子关系破坏树遍历，导入时直接拒绝。缺失的嵌套引用与环内边先隔离，再估算展开成本。深度与实例总量分别受到限制。

## 谁持有播放状态

`Movie` 保存共享的只读定义。导入时为每个画板建立[组件索引](../../rive/player/values.mbt)，记录父节点关系、布局样式、布局参与者和 Solo 选项。绑定仍从当前姿态读取属性值。每个 `Player` 独立持有当前选择、视图模型存储、焦点和事件队列。重新绑定时先创建新存储，再替换旧存储。

| 关注点 | 所属代码 | 不变量与约束 |
| --- | --- | --- |
| 已挂载的画板 | [场景](../../rive/player/scene.mbt)、[挂载](../../rive/player/nested.mbt) | 每个画板实例独立拥有一个场景。列表重排时，每行保留自己的姿态、状态机、文本样式和输入状态。直属子画板、动态替换的画板和列表行共用播放器的实例限额 |
| 状态机执行 | [状态机](../../rive/player/machine.mbt)、[交互](../../rive/player/interaction.mbt) | 每个 `MachineInstance` 独立持有输入、各层游标和暂存事件。`InputScope` 使用当前挂载实例的来源路径和模型上下文派发输入 |
| 模型与重绑 | [视图模型存储](../../rive/player/viewmodel.mbt)、[动态画板替换](../../rive/player/nested_swap.mbt)、[嵌套上下文](../../rive/player/nested_vm.mbt) | 重绑清除绑定记录，保留播放时间、输入和排队事件。只有继续使用的局部模型会恢复已绑定的转场时长状态。查找区分属性缺失与显式空值 |
| 触发器与报告 | [组件触发器](../../rive/player/component_trigger.mbt)、[事件](../../rive/player/events.mbt)、[视图模型存储](../../rive/player/viewmodel.mbt) | `EventPass` 立即把事件传给父画板。状态机自己暂存的事件在下一次推进时释放。存储报告在下一帧用新序号派发。各画板实例独立计数 |
| 时钟与插值 | [片段时钟](../../rive/player/clip_clock.mbt)、[状态机](../../rive/player/machine.mbt)、[插值器](../../rive/player/interpolator.mbt)、[嵌套重映射](../../rive/player/nested_remap.mbt) | 每个使用位置只消耗一次经过时间。权重读推进前的值，条件读推进后的值。循环退出使用累计行程 |
| 列表与虚拟布局 | [列表存储](../../rive/player/viewmodel_list.mbt)、[行同步](../../rive/player/component_list_sync.mbt)、[虚拟窗口](../../rive/player/scroll_virtual_sync.mbt) | 按列表项和实例的身份匹配行。先回收离开窗口的行，再按屏幕顺序挂载新行。读取画面时保持窗口不变 |
| 几何 | [显示列表](../../rive/player/nested.mbt)、[指针派发](../../rive/player/events.mbt)、[布局](../../rive/player/layout.mbt) | 绘制与命中共用折叠分支、约束、嵌套尺寸、原点、裁剪与变换，绘制按显示顺序，命中按相反顺序 |

[绑定](../../rive/player/binding.mbt)将来源路径、标志和转换器保存在一起。[公式](../../rive/player/formula.mbt)编译为有序指令。每轮绑定先处理常规属性，再用这一轮共用的几何结果写回[图形长度](../../rive/player/shape_length.mbt)。

[字符串模板](../../rive/player/string_template.mbt)在展开首个占位符前读取全部已绑定参数。每个画板实例各自保存 `Once` 的值。[Manifest](../../rive/player/manifest.mbt)先解码两张表再关联名称。局部模型从最深层子画板向父画板写回变更，携带变更序号。定位时间时重建姿态，保留绑定目标和同步记录。

## 时间与事件

[片段时钟](../../rive/player/clip_clock.mbt)分别属于独立时间线、单动画状态与嵌套动画。[关键帧绑定](../../rive/player/keyframe_bind.mbt)在丢弃轨道和排序后保持源索引。[状态机](../../rive/player/machine.mbt)在模型写入后于同一次推进内复查即时过渡，不再消耗时间，反向条件继续插值。

读取操作返回当前画面，没有副作用。推进时先清空上一批事件，再应用输入和时间。定位时重建姿态、保留输入并清空旧事件。帧间输入可以触发零秒更新，不开启新帧。

[指针派发](../../rive/player/events.mbt)与[监听器组](../../rive/player/pointer_groups.mbt)每轮只执行一次共享祖先监听器。导入时先过滤不支持的目标，再建立监听器索引 `PointerPlan`。悬停、按下的按键和拖动状态由各挂载实例分别记录。

[焦点](../../rive/player/focus_tree.mbt)、[按键](../../rive/player/keyboard.mbt)、[文字输入](../../rive/player/text_input_state.mbt)、[手柄](../../rive/player/gamepad_batch.mbt)与[语义动作](../../rive/player/semantic_action.mbt)把浏览器状态与播放器状态分开。待处理的焦点请求和已捕获的按键按挂载实例和组件定位目标。列表重排时保留它们，实例卸载时丢弃它们。手柄批次在派发前完整校验，语义动作重新查找可见目标。

## 绘制与命中共用坐标

两条路径使用相同的[布局](../../rive/player/layout.mbt)、[约束](../../rive/player/constraints.mbt)、嵌套裁剪与变换。解析后的布局样式仅在同一画板的一次计算中复用。[绘制上下文](../../rive/player/display.mbt)保存求解后的几何信息和裁剪所用的来源组件。[输入几何](../../rive/player/input_geometry.mbt)按当前画板的位置和变换映射指针坐标。[列表行](../../rive/player/component_list.mbt)沿路径绘制时可以旋转，逻辑命中区域只跟随平移。

关闭宽度缩放的描边在画板单位中[求值](../../rive/player/display.mbt)，指针查询转换到描边空间。编译模块的具名点击按填充轮廓并集命中。

[羽化偏移](../../rive/player/feather.mbt)沿画笔坐标轴。Canvas 不提供字形轮廓，[Canvas 宿主](../../packages/host/feather.mjs)在临时画布中合并字形并裁剪滤镜区域。

[文字测量](../../rive/player/text_measure.mbt)使用[内嵌字体度量](../../rive/player/font_metrics.mbt)，[宿主引擎](../../packages/host/text.mjs)负责换行与绘制。布局插值为换行保留目标尺寸，绘制、命中、焦点与语义查询使用[当前显示位置](../../rive/player/layout_interpolation.mbt)。

[全局文本样式](../../rive/player/text_style_global.mbt)共用句柄和绑定的索引。每次挂载都有独立的样式实例和输入状态。[文字修改器](../../rive/player/text_modifier.mbt)和[沿路径文字](../../rive/player/text_follow_path.mbt)解析出的文本段，与布局和命中测试读取的是同一批。

[矢量切片](../../rive/player/node_slice.mbt)把顶点转换到切片空间，使绘制、遮罩、[路径跟随](../../rive/player/follow_path.mbt)和命中测试看到同一条路径。[图片适配](../../rive/player/participant.mbt)分别保存放置矩阵与图片缩放。

[图片网格](../../rive/player/images.mbt)与[嵌套网格](../../rive/player/nested_mesh.mbt)为绘制、命中和语义查询提供同一份几何。平铺的共享边继续传递拖动坐标但拒绝新的按压。[滚动](../../rive/player/scroll.mbt)、[焦点自动滚动](../../rive/player/focus_reveal.mbt)与[指针跟随](../../rive/player/align_target.mbt)保持显示变换和命中目标一致。

## 宿主、预览与运行时选择

[公共导出](../../rive/bridge/exports.mbt)通过目标类型别名解析句柄，再调用播放器。[句柄选择](../../rive/bridge/bridge.mbt)只在新选择成功时替换当前播放器。[JS 接口](../../rive/bridge/exports_js.mbt)传递句柄与字节，[Wasm-GC 接口](../../rive/bridge/exports_wasm.mbt)使用句柄索引和线性内存，[宿主适配器](../../packages/host/wasm-bridge.mjs)保持函数名一致。环境变量或页面参数可以显式指定后端。自动选择时优先尝试 Wasm-GC，不可用时回退到 JS。显式指定不可用的后端会报错。

[预览页](../../app/preview/app.mjs)选择初始模式并在编辑后刷新，因为暂停时监听器仍能写入绑定。[输入代理](../../app/preview/preview-input.mjs)在提交前保存焦点与组合文本，[语义面板](../../app/preview/semantic-panel.mjs)同时按节点键与选择编号绑定按钮。

[图片请求](../../packages/host/images.mjs)只能更新自己的缓存项。请求过期后，存储会释放自己解码产生的位图。只有绘制指令完全相同且包含羽化的纯矢量画面才复用帧。替换文件先加载并绘制新内容再释放旧资源，[构建脚本](../../tools/build.mjs)拒绝第三方 JavaScript 与外部资源访问。

## 回放、搜索与终端

[工作台](../guides/runtime-lab.zh-CN.md)与[命令行](../../tools/lab.mjs)共用[记录读取](../../packages/lab/trace.mjs)和[重放](../../packages/lab/session.mjs)。每个视图持有自己的运行状态，切换运行时先向新实例重放前缀，全部成功后再替换旧视图。

[官方适配器](../../packages/lab/runtime/official.mjs)加载 SDK 前先经[检查工具](../../rive/inspection/check.mbt)预检字节。[编译模块适配器](../../packages/lab/runtime/compiled.mjs)只接受与文件摘要和模式匹配的产物。

[搜索](../../packages/lab/search.mjs)复用记录、派发与[差异缩减](../../packages/lab/compare.mjs)，数值候选来自[探针](../../rive/inspection/probes.mbt)和[数值样本](../../packages/lab/numbers.mjs)。

[阈值变异](../../packages/lab/mutations.mjs)在内存副本中修改一个编码阈值并比较共同观察结果。`--pixels` 仅在帧哈希不同时使用[像素工具](../../tools/pixels.mjs)，`--hit-edges` 在运行时重放前提供[轮廓候选](../../packages/lab/edges.mjs)。完整命令见[交互记录](../reference/interaction-records.zh-CN.md)。

[终端网格](../../rive/tui/grid.mbt)把宿主 RGBA8 转换为终端字符单元并输出 truecolor。[终端绑定](../../packages/lab/terminal.mjs)负责回放、记录、宿主读取与后端切换。[TUI 适配器](../../tools/lab/terminal.mjs)负责键盘、终端模式、信号与清理。用法见[终端绑定与 TUI](../guides/terminal-binding.zh-CN.md)。

## 编译器与独立模块

[AOT 编译前端](../../rive/aot/lower.mbt)读取记录与几何并校验完整文件和预算。[依赖规划](../../packages/aot/plan.mjs)解析依赖，随后[代码生成](../../packages/aot/emit.mjs)写入求值、过渡与绘制。

实例保存上次求值状态，使事件与 `button=0` 点击通过 `current().events` 暴露名称。不支持的结构会被拒绝，回退由调用方选择。[命令行](../../tools/compile.mjs)生成独立产物，[测量工具](../../tools/measure-aot.mjs)报告体积与初始化耗时。集成方式见[编译独立矢量模块](../reference/compiled-modules.zh-CN.md)。

## 失败边界

- 解码、播放校验与绘制是三个独立阶段。损坏的父子关系拒绝文件，缺失与环内引用被隔离并计入预算。
- [尚不支持的状态机](../../test/upstream/unsupported-machines.json)在选择时带着记录的原因失败。文件脚本不执行，离线预览不获取外部资源，也不打开事件链接。
- 替换文件失败时保留此前可播放的画面。像素一致性按[兼容性验证](../development/verification.zh-CN.md)中的阈值判断，不依赖浏览器或字体引擎一致。
