# 用视图模型切换文件内图片

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-18

## 1. 范围

在 `data_binding_images_test.riv` 的 `main` 画板绑定默认模型时，`main_im` 指向资源 8，根图片却一直使用资源 0。嵌套模型的图片选择同样没有生效。目标是让图像节点、布局、命中和离线预览响应图片属性的默认值、改写、清空和复原。

图片来源限定为当前文件的图片资源槽。宿主仍可通过现有的 `setImage` 提供槽内像素。运行时不在视图模型中保存二进制数据，不下载外部资源，不执行素材内的脚本。字体、音频、二进制资产和作为画笔的图片保留各自的支持边界。

## 2. 接口与求值

图片属性（585）与实例值（587）使用文件资源索引（824）。属性类型为 `image`，快照中的 `image : Int32?` 记录选择。没有选择时 MoonBit 返回 `None`，JS 省略该字段。其他类型的快照保持原有格式。

MoonBit 调用 `player.vm_set_image(path, Some(index))` 或传 `None` 清空。JS 调用 `movie.vmSetImage(path, index)` 或传 `null`。路径错误、越界、错误资源类型和非整数输入不改变原值。清空后不画这张图，复原模型重新读取文件初值。图片资源表和解码缓存按文件管理，选择按播放实例管理。预览只列出图像资源，选项值保留文件索引。

在通用绑定流程中传递有类型的图片引用，区分无绑定和绑定为空。复用已有图像布局与绘制逻辑，验证嵌套实例、监听器、条件和读帧时机。重绑和切换画板后旧的控件和图片选择不能影响新实例。

## 3. 验收

对照[固定上游](../development/verification.md#上游版本与素材)的 `data_binding_images_test.cpp` 和官方 Canvas 渲染，核对根图、子画板和静态图的资源索引与像素。覆盖 `viewmodel_image_reset.riv`、`image_binding_with_listener.riv`、`stateful_component_image_test.riv`、尺寸变化和混合资源表。比较纯读取与推进零秒、独立播放器、失效索引和复原。仅在有行为断言时移除诊断。

## 4. 交付与回退

核心与预览分别在隔离工作树实施。主工作树检查接口、回退后的失败用例、离线构建和[全量门禁](../../CONTRIBUTING.md#required-checks)。保留上游版本、基准和既有容差。持久说明进入运行时、架构与验证文档，按[文档规范](../AGENTS.md#4-retiring-a-plan)退役本计划。回退先撤预览入口，再撤依赖的播放器与桥接接口，无持久化数据迁移。
