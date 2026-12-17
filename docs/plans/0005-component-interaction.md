# 组件属性、嵌套画板与切片交互

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-17

## 1. 范围

[固定样本](../development/verification.md#上游版本与素材)中的按钮和图片仍有三类交互缺口。组件的颜色、枚举和触发器有导入警告，带局部状态的按钮不能可靠地随绑定切换，图片裁掉的中心区域仍能响应点击。本轮从文件记录追到状态、画面和命中结果。沿用离线宿主、三个后端和现有脚本限制。

## 2. 设计

- 组件属性按所属类型和属性编号读取。颜色保留无符号通道，枚举用实际选项，触发器记录次数。原始字段和缺省值在读取边界区分。解析、条件比较和绑定写回共用现有的 MoonBit 值类型。
- 组件触发器归具体画板实例。新增 `Player::fire_component_trigger(name, path="")` 和 JS 的 `fireComponentTrigger(name, path = "")`，按现有嵌套路径定位。目标不存在或类型不符时报错且不修改状态。触发后由下一次推进处理。各层均能观察这次触发，同一层不会反复消费。读帧、重绑和定位不会重放旧触发。
- 复用 `vm_set_artboard` 更换子画板。空引用不绘制。只有来源改变才替换实例，清理旧模型、输入与焦点。拒绝递归展开或超出预算的子树时，兄弟节点仍然可用。
- MoonBit 按当前姿态计算切片，图片沿用现有网格输出。绘制、命中和语义范围使用同一份几何规则。矢量节点在切片坐标系中变换路径。空段、翻转、无效引用、奇异变换和过多切片需要有界处理。不能实现的记录保留诊断。

## 3. 验收

| 场景 | 观察结果 |
| --- | --- |
| 组件属性 | 按上游两块画板的输入顺序推进 `component_based_conditions.riv`，检查实际姿态。用 `custom_property_enum.riv` 和颜色绑定检查值的类型、默认值、更新和图形变化。 |
| 触发器 | 在 `component_trigger_condition.riv` 交替触发 Press 和 Release 两轮。用 `custom_property_trigger.riv` 核对首帧、双向传递和重绑。独立模块调用新接口，核对错误路径及播放器实例之间的隔离。 |
| 动态画板 | 按 `stateful_artboard_swap.riv` 的顺序从空值换到 Button、StrokedButton、Button，清空后再选 Button。检查绘制、局部状态和重复切换后的资源使用。 |
| 切片 | 用 `image_listener_targets.riv` 检查六个目标、网格外部、隐藏中心和旧版文件。对照 `n_slice_triangle.riv` 的路径和画面。加入带变换的输入和退化切片。 |

## 4. 交付

按上述功能分别复现、实现、核对失败用例和相邻行为。每批按[贡献指南](../../CONTRIBUTING.md#required-checks)检查接口和完整套件。回退时连同对应测试和文档一起回退，无数据迁移。最后将调用方式、状态归属和复现步骤放到[运行时说明](../reference/runtime.md)、[架构说明](../architecture/overview.md)和[验证说明](../development/verification.md)，按[退役规则](../AGENTS.md#4-retiring-a-plan)清理计划。
