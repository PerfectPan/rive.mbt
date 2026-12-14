# 绑定值和状态过渡

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-14

## 1. 范围

固定版本中的三个场景会产生可见偏差。`data_converter_interpolator_reset.riv` 改值时直接跳到终点。`transition_duration_bind_list.riv` 的列表行同时出现，丢失各项设定的延迟。`state_return_reuse.riv` 在上一次混合尚未结束时提前切回原状态。另有文件把公式结果绑定到宽度、位置和文字，播放器还在直接使用输入值。

在现有播放器内解释这些记录。保留调用接口、三个后端、读取帧不推进时间的约定和脚本诊断。范围内的公式是固定的运算符和函数序列，不能执行文件提供的代码。随机序列的逐值复现不在验收范围内。

## 2. 设计

- 记录和曲线归文件，转换中的数值、颜色和时间归使用它的绑定。同一条转换规则可在多个画板、列表行、组内步骤或目标属性上使用。离开作用域时回收状态。重绑清除旧值，行重排则保留原项的进度。
- 一帧内用同一段经过时间求值，不能因重复计算姿态或读取条件多推进一次。目标改变、过渡被打断、时长变为零和重新绑定分别按上游的次序处理。损坏或不可执行的转换保留诊断，普通曲线仍可用。
- 从当前实例解析过渡时长。正在混合的过渡决定能否提前退出。不能提前退出时保留当前动画、计时和事件语义。只读查询、零秒求值与定位时间分别测试。
- 公式保留优先级、参数顺序和绑定来源。对不完整表达式、嵌套深度、循环引用和非有限结果设置明确的回退或拒绝行为。不能让不支持的组成员悄悄变成已支持的转换。

## 3. 验收

| 场景 | 观察结果 |
| --- | --- |
| 数值和颜色 | 用 `data_converter_interpolator_reset.riv` 比较两个方向和两次绑定。用 `interpolation_zero_duration.riv` 和 `time_based_interpolation.riv` 检查立即生效、恢复时长、中途换目标与停稳。 |
| 行和关键帧 | `quiet_interpolator_rows.riv` 中一行移动、变色并越过条件阈值，另一行保持原值。用 `state_return_reuse.riv` 检查关键帧绑定、提前返回和动画重入。 |
| 过渡时长 | 在 `transition_duration_bind_nested.riv` 和 `transition_duration_bind_list.riv` 按上游的 0.016 秒步长核对 86 帧。构造只有一侧允许提前退出的相反过渡。 |
| 公式 | 核对优先级、嵌套函数、绑定参数、重复求值和不完整公式。用绘制位置或尺寸验证结果，包含 `text_follow_path_shape_length.riv` 的宽度绑定。 |

## 4. 交付

每批保留能在原版上失败的行为断言，再核对相邻场景、[完整验证](../development/verification.md)与 [CI](../../CONTRIBUTING.md#ci-execution-policy)。必要时单独回退受影响的批次及其测试，无持久化迁移。最后把求值顺序和适用范围放进[架构说明](../architecture/overview.md)与[运行时说明](../reference/runtime.md)，按[退役规则](../AGENTS.md#4-retiring-a-plan)清理计划与索引。
