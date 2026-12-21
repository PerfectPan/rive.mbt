# 文档索引

[文档规范](AGENTS.md)说明知识放在哪里、如何编写以及何时退役计划。[贡献指南](../CONTRIBUTING.md#change-design-gate)说明哪些改动需要先写计划。当前实施计划：[双语文档与源码分层](plans/0016-bilingual-workspace.md)。

## Index

| 要解决的问题 | 文档 |
| --- | --- |
| 如何自动找到形状边缘的命中差异并编译点击触发的具名事件？ | [命中边缘采样](reference/interaction-records.md#命中边缘采样)及[点击触发的具名事件](reference/compiled-modules.md#点击触发的具名事件) |
| 如何在不同运行时重放、修改和导出交互？ | [Rive Lab 工作台](guides/runtime-lab.md) |
| 如何把交互写成测试，或交给 Agent 执行？ | [记录格式与命令行](reference/interaction-records.md) |
| 如何搜索两个素材的差异、到达目标并查看采样覆盖？ | [记录格式与命令行](reference/interaction-records.md) |
| 如何用宿主 RGBA 生成终端单元并嵌入交互终端？ | [终端绑定与 TUI](guides/terminal-binding.md) |
| 如何在升级官方 SDK 前定位热区和布局变化？ | [升级检查](guides/sdk-upgrade.md) |
| 如何把固定控件编译成独立的 JS 模块？ | [矢量模块编译与使用范围](reference/compiled-modules.md) |
| 如何检查现有记录能否测出阈值改动，并定位画面变化区域？ | [记录灵敏度与像素定位](reference/interaction-records.md#检查记录能否测出阈值改动) |
| 怎样在缩放和留白的画布中处理指针与滚轮？ | [把宿主输入送到画板](guides/host-input.md) |
| 怎样载入文件、播放动画、处理输入和绘制一帧？ | [运行时接口与支持范围](reference/runtime.md) |
| 文件编号、播放器状态、绘制和命中测试如何关联？ | [从文件到交互画面](architecture/overview.md) |
| 怎样复现兼容性问题、对照官方结果和更新固定版本？ | [兼容性验证](development/verification.md) |
| 如何切换或清空画板中的图片？ | [图片属性](reference/runtime.md#图片属性) |
| 图片如何适配布局，切片后哪些区域能响应点击？ | [图片适配与切片](reference/runtime.md#图片适配与切片)及[验收范围](development/verification.md#验收范围) |
| 怎样检查文字的样式、字号、裁切和装饰？ | [文字尺寸与基线](reference/runtime.md#文字尺寸与基线)及[验证用例](development/verification.md#验收范围) |
| 怎样按范围改变字宽和字重？ | [可变字体轴](reference/runtime.md#按范围调整字体轴)及[字号验证](development/verification.md#验收范围) |
| 怎样让文字沿曲线排版？ | [沿路径排版](reference/runtime.md#沿路径排版)及[字形位置对照](development/verification.md#验收范围) |
| 怎样验证绑定值的计算和过渡时机？ | [绑定转换器](reference/runtime.md#绑定转换器)、[选择和播放](reference/runtime.md#选择和播放)及[验证用例](development/verification.md#验收范围) |
| 怎样读取图形长度和观察组件状态变化？ | [组件属性](reference/runtime.md#组件属性)及[验证用例](development/verification.md#验收范围) |
| 嵌套画板怎样按名称读取属性，换绑后保留哪些局部状态？ | [视图模型](reference/runtime.md#视图模型)及[实例归属](architecture/overview.md#谁持有播放状态) |
| 如何用模型列表控制曲线和点击区域？ | [列表驱动的轮廓](reference/runtime.md#列表驱动的轮廓)及[列表用例](development/verification.md#验收范围) |
| 如何还原柔化边缘和内侧阴影？ | [画笔羽化](reference/runtime.md#画笔羽化)及[绘制与命中](architecture/overview.md#绘制与命中共用坐标) |
| 如何检查矢量切片的路径和点击区域？ | [矢量切片](reference/runtime.md#矢量切片)及[绘制与命中共用坐标](architecture/overview.md#绘制与命中共用坐标) |
| 如何绘制变形的子画板并处理指针？ | [嵌套画板网格](reference/runtime.md#嵌套画板网格)及[绘制与命中共用坐标](architecture/overview.md#绘制与命中共用坐标) |
| 怎样在固定版本上运行上游自己的 C++ 单元测试？ | [上游单元测试](development/verification.md#上游单元测试) |
| 离线预览何时使用 Wasm-GC，如何指定后端？ | [后端选择](reference/runtime.md#后端选择)及[两个宿主后端](development/verification.md#两个宿主后端) |
| 如何编写实施计划？ | [计划模板](plans/) |

## 仓库中的其他入口

- [根 README](../README.md)提供离线预览和可运行的 MoonBit 示例。[独立调用方](../tools/check-consumer.mjs)直接编译其中的示例。
- [根包](../pkg.generated.mbti)、[播放器](../player/pkg.generated.mbti)、[JS 桥接层](../bridge/pkg.generated.mbti)和[终端网格](../tui/pkg.generated.mbti)的公开签名由 MoonBit 生成。运行 `moon doc --serve` 可在本地查阅带注释的 API 文档。
- [贡献指南](../CONTRIBUTING.md)管理协作和交付流程。[仓库指令](../AGENTS.md)说明如何定位改动并选择测试。
