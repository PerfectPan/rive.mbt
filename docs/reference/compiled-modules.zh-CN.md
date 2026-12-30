# 编译独立控件

[English](compiled-modules.md) | 简体中文

固定的矢量控件可以用预编译（AOT）方式交付。产物播放一个画板的一种模式，运行时无需 Rive SDK 或原文件。素材或模式变化后需要重新编译。

## 生成和使用

完成[构建](../../README.zh-CN.md#从源码构建)后，按需选择输出格式。编译器只创建新文件。

```sh
node tools/compile.mjs examples/signal.riv --machine 0 -o _build/switch.mjs
node tools/compile.mjs examples/signal.riv --html -o _build/switch.html
```

演示时直接打开 `switch.html`。要嵌入自己的页面，请把下面的 HTML 和 `switch.mjs` 放在同一目录，通过 HTTP 访问。示例绘制一帧。

```html
<canvas width="960" height="600"></canvas>
<script type="module">
  import { createPlayer } from "./switch.mjs";
  const player = createPlayer();
  try {
    player.advance(1 / 60);
    player.draw(document.querySelector("canvas").getContext("2d"));
  } finally {
    player.dispose();
  }
</script>
```

连续播放时保留播放器，每帧把经过的秒数传给 `advance`，重绘时调用 `draw`。按画板坐标传入[指针位置](../guides/host-input.zh-CN.md)。释放播放器前先取消回调。详见[播放器接口](../../packages/aot/player.mjs)和[交互页面](../../packages/aot/page.mjs)。

## 支持范围

编译器对**整个文件**检查结构和资源用量。选中的画板及其依赖的画板都必须在渲染支持范围内。超过 1 MiB 的文件、脚本、图片、通用数据绑定和动态布局仍不受支持。遇到拒绝时请保留原件，改用[完整播放器](runtime.zh-CN.md)验证。

具体限制见[记录检查](../../rive/aot/lower.mbt)和[编译检查](../../packages/aot/plan.mjs)。编译成功后仍需验证交互。编译器拒绝文件时，命令行或 Lab 会说明原因，不会生成残缺的模块。Lab 会保留当前画面、运行时、选择器和操作记录。实测覆盖情况见[验证指南](../development/verification.zh-CN.md#aot-兼容性报告)。

### 单独导出一个画板

使用原文件里从 0 开始的画板编号。解压[工具包](../../README.zh-CN.md#浏览器工具和命令行)并安装命令行依赖后，在解压目录里分别导出 `before.riv` 中的两个独立控件。

```sh
node tools/compile.mjs before.riv --board 0 --machine 0 -o _build/overview.mjs
node tools/compile.mjs before.riv --board 1 --machine 0 --html -o _build/checkout.html
```

打开 `checkout.html`，将 `progress` 设为 `0.75` 并点击控件，指示点会向右移动，按钮变绿。换用 `after.riv` 和新的输出文件名重复操作，在相同进度下，Checkout 仍保持关闭。两份文件的 Overview 表现一致。

各独立控件可以有各自的输入、事件和点击监听器。未被引用的控件名称和动作不会写入导出模块。多个实例共用一份嵌套画板定义，各自保留独立时钟。报错 `artboard 0 -> 2 -> 1: unsupported record 134 Text` 表示画板 0 引用了画板 2，而画板 2 又依赖画板 1 上的文字。

也可以只导出子画板，省去控制它的父画板。例如，原本由父画板上的摇杆控制的子动画，单独导出后按自身时钟播放。编译器会[检查父画板中的引用](../../rive/aot/parents.mbt)，包括摇杆轴、重映射时间线和由 Solo 切换的嵌套状态机。要导出父画板本身，编译器仍须支持这些行为。

如果单独的静态文字画板只使用本地样式和纯色填充，编译器可以在检查后略过它。编译器仍不能渲染文字。未知记录、无效引用、循环依赖、不安全内容或资源超限仍可能阻止整个文件导出。详见[画板选择测试](../../test/aot-artboards.test.mjs)和[下载体积测量](../development/verification.zh-CN.md#aot-兼容性报告)。

### 动态描边与旧版矢量文件

随形状缩放的描边可以通过关键帧改变线宽。初始线宽必须为正，默认值为 1。动画中的线宽小于或等于零时，只隐藏这一层描边，其他描边和填充仍会绘制。

部分矢量文件含有只引用父形状的 `BindableProperty` 记录（类型 9）。编译器会[逐条检查](../../rive/aot/bindable.mbt)并保留它们的位置，确保后续动画目标的编号不变。如果记录有子项、同一形状上有多条这类记录，或轨道直接指向记录，编译器会拒绝导出。详见[描边与记录测试](../../test/aot-strokes.test.mjs)。

### 路径顶点动画

在单画板文件中，`PointsPath` 可以为直线和三次贝塞尔曲线的顶点设置动画。关键帧可以移动锚点，改变控制柄的角度或长度，也可以同时改变两者。独立、非对称和镜像控制柄会保留各自的联动方式。即使圆角半径固定，相邻控制柄移动时圆角也会随之变化。

选择驱动路径的时间线或状态机。静态导出保留原始轮廓。只有选定的播放模式用到顶点动画时，Lab 才会[加入额外的绘制代码](../../tools/build-lab.mjs)。同一形状中的其他路径可以保持静止。

请使用未绑定骨骼的矢量图。带顶点动画的路径不能作为裁剪源或交互目标。暂不支持组合骨骼变形、嵌套画板、布局框，也不支持在运动形状上使用路径修剪效果。示例见[顶点动画测试](../../test/aot-points.test.mjs)。

### 固定矢量遮罩

在单画板文件里，可以用固定形状裁剪另一个形状或整个组。组内的形状会继承组的遮罩。多个遮罩同时生效时，只有它们的交集可见。隐藏裁剪源的填充后，其轮廓仍能参与裁剪，填充本身不会显示。

这项功能适用于裁剪轮廓固定的矢量图。裁剪源可以带有静态变换。暂不支持让裁剪源或其祖先节点随动画变化、裁剪指针交互目标，或把普通遮罩与布局、骨骼变形或嵌套画板组合。空模型及其实例通过引用检查后可以保留，仍不支持属性绑定。几何规模和重复投影的上限见[遮罩检查](../../rive/aot/masks.mbt)。

### 固定的矢量约束

对于单画板文件，编译器可以预先计算一个作用于形状的平移、旋转、缩放、变换、距离或沿路径约束。导出模块保留计算出的变换和所选模式的播放时钟。文件可以包含空时间线和状态机。只要有轨道包含关键帧，即使在未选中的时间线上，也不能使用这项优化。

沿路径约束的目标可以是 `PointsPath`，也可以是直接包含一条 `PointsPath` 的形状。路径及其祖先节点的缩放比例必须为 1。目标完全透明时，形状仍会沿路径定位。详见[约束检查](../../rive/aot/constraints.mbt)和[拒绝用例](../../test/aot-constraints.test.mjs)。

### 固定布局

在单画板文件里，编译器可以预先排布画板直属的固定尺寸布局框。每个框有独立样式，内部包含带填充或描边的矢量形状。画板根样式可以设置排列方向、水平间距、换行和对齐方式。改变画布大小时，整个画面会等比缩放。

这类布局框不能与关键帧轨道、嵌套画板、骨骼绑定或约束组合使用。详见[布局检查](../../rive/aot/layout.mbt)和[布局测试](../../test/aot-layout.test.mjs)。

### 固定选择与按帧切换的 Solo

Solo 每次显示一个直接子项。编译器支持在嵌套结构中保持固定选择，也支持用一条记录子项 ID 的轨道控制一个 Solo。每个选项是单色填充的矩形或椭圆。播放时在关键帧切换选项。静态导出保留文件中指定的初始选项，它可能与第一帧的选项不同。

文件只能有一个画板，最多包含一台直接启动时间线的简单状态机。这类 Solo 不支持混合过渡、多层状态机和指针监听器。详见[选项检查](../../rive/aot/solo.mbt)和[播放对照测试](../../test/aot.test.mjs)。

### 字符串绑定的 Solo 控件

根视图模型的一个字符串属性按名称选择 Solo 的子项。Solo 有 2 到 64 个具名的静态 Node 子项。文件须包含一个画板和一台状态机。唯一的监听器在指针点击或语义点按时写入指定的字符串。点击目标位于 Solo 外部，是一个带有单个 `SemanticData` 子节点的填充圆角矩形。支持的记录见[绑定校验](../../rive/aot/control.mbt)和[几何检查](../../packages/aot/string-control.mjs)。

`info.string` 中的 `path` 和 `initial` 分别表示属性路径和初始值。宿主通过 `vmSetString(path, value)` 写入的字符串最长为 4096 个 UTF-16 码元。`vmGet(path)` 可以立即读到新值。下一次推进时，包括调用 `advance(0)` 时，Solo 会选中同名子项。如果找不到同名子项，就保留原来的选择。每个[播放器](../../packages/aot/player.mjs)实例独立保存属性值、选择状态和语义键。示例见[宿主测试](../../test/aot-pulse-control.test.mjs)。

指针主键的按下和松开都要落在当时的填充轮廓内。取消操作或点击其他按键不会改写属性。当[脉冲信标按钮](../../test/lab-pulse.test.mjs)的两个缩放轴同时归零时，语义边界的宽高都为零。此时指针点击会落空，`semanticAction(key, "tap")` 仍然有效。

### 固定区域输入控件

对于点击区域固定的控件，指针点击和语义点按可以共用一次数值输入或触发器写入。在同一播放器上调用 `semanticNodes()` 和 `semanticAction(key, "tap")`。即使没有枚举绑定，控件也可能提供这两个方法。详见[输入控件示例](../../test/aot-tabs.test.mjs)。

### 点击触发的命名事件

对于支持组点击的控件，主键按下和松开都要落在子形状填充区域的并集内。跨子形状也只触发一次。移到外部松开或取消时不会触发。请在下一次输入或推进替换事件批次前读取 `current().events`。详见[事件示例](../../test/aot-click.test.mjs)。

## 如何评估体积收益

运行 `node tools/measure-aot.mjs`。把全部生成模块的体积与原素材加**一次**共享 SDK 下载的体积比较。如果客户端已有 SDK 缓存，只需与原素材比较。
