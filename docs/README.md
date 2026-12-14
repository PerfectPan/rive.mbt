# 文档索引

[文档规范](AGENTS.md)说明知识放在哪里、如何编写以及何时退役计划。[贡献指南](../CONTRIBUTING.md#change-design-gate)说明哪些改动需要先写计划。

## Index

| 要解决的问题 | 文档 |
| --- | --- |
| 怎样在缩放和留白的画布中处理指针与滚轮？ | [把宿主输入送到画板](guides/host-input.md) |
| 怎样载入文件、播放动画、处理输入和绘制一帧？ | [运行时接口与支持范围](reference/runtime.md) |
| 文件编号、播放器状态、绘制和命中测试如何关联？ | [从文件到交互画面](architecture/overview.md) |
| 怎样复现兼容性问题、对照官方结果和更新固定版本？ | [兼容性验证](development/verification.md) |
| 如何验证文字样式、排版与绑定？ | [文字渲染计划](plans/0003-text-rendering.md) |
| 怎样验证绑定值的计算和过渡时机？ | [绑定和过渡计划](plans/0004-bound-transitions.md) |
| 哪些设计仍在实施？ | [进行中的计划与模板](plans/) |

## 仓库中的其他入口

- [根 README](../README.md)提供离线预览和可运行的 MoonBit 示例。[独立调用方](../tools/check-consumer.mjs)直接编译其中的示例。
- [根包](../pkg.generated.mbti)、[播放器](../player/pkg.generated.mbti)和 [JS 桥接层](../bridge/pkg.generated.mbti)的公开签名由 MoonBit 生成。运行 `moon doc --serve` 可在本地查阅带注释的 API 文档。
- [贡献指南](../CONTRIBUTING.md)管理协作和交付流程。[仓库指令](../AGENTS.md)说明如何定位改动并选择测试。
