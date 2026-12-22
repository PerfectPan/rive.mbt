# 编译独立矢量模块

[English](compiled-modules.md) | 简体中文

把一个画板和一种播放模式编译为可直接导入的 ES 模块，其中包含自己的几何、时钟、状态切换和绘制代码。部署时只交付生成的 `.mjs` 和画布逻辑。更换素材或模式需要重新编译。

## 生成与使用

在仓库根目录构建一次。`_build` 由构建创建，命令只写新文件。

```sh
npm ci --ignore-scripts
npm run build
node tools/compile.mjs examples/signal.riv --machine 0 -o _build/switch.mjs
node tools/compile.mjs examples/signal.riv --html -o _build/switch.html
```

`--html` 生成可直接打开的单文件页面，含模块、画布、控件和暂停按钮，不需要 `.riv`、脚本服务器或 Rive SDK。`--board N` 默认 0。从 `--machine N`、`--clip N` 和 `--static` 中选一项，省略时依次尝试默认状态机、首个状态机、首条时间线和静态画面。编号从 0 开始，枚举选项卡仍须选择对应状态机。

导出被拒绝时保留原文件并改用完整运行时，错误会指出有问题的记录、属性或上限。

把模块和以下 HTML 放在同一目录，用支持 ES 模块的服务器访问。示例使用固定 960 × 600 坐标。缩放或留白的画布按[宿主输入指南](../guides/host-input.zh-CN.md)换算。

```html
<canvas width="960" height="600"></canvas>
<script type="module">
  import { createPlayer } from "./switch.mjs"
  const p = createPlayer()
  const canvas = document.querySelector("canvas")
  const ctx = canvas.getContext("2d")
  canvas.onpointerdown = e => p.pointerDown(e.offsetX, e.offsetY)
  canvas.onpointerup = e => p.pointerUp(e.offsetX, e.offsetY)
  canvas.onpointercancel = () => p.pointerExit(-1, -1)
  let previous = performance.now()
  function frame(now) {
    p.advance(Math.max(0, now - previous) / 1000)
    previous = now
    p.draw(ctx)
    requestAnimationFrame(frame)
  }
  requestAnimationFrame(frame)
</script>
```

卸载前取消动画帧和指针回调并调用 `p.dispose()`。每次 `createPlayer()` 都有独立时钟、输入和选中项。

## 接口

构建时用 [`compile(bytes, options)`](../../packages/aot/compile.mjs) 接收 `Uint8Array` 和上述选项，返回含 `code` 与 `info` 的 Promise，不支持的输入抛出 `CompileError`，编译器不执行产物。

| 导出或方法 | 效果 |
| --- | --- |
| `info` | 画板名称、尺寸和编号，所选模式编号，输入和 `pointer`。枚举选项卡另有 `enum` |
| `advance(seconds)` | 相对推进 0..86400。0 也会求值并先清空上一次事件 |
| `current()` | 独立快照，含活动时间线、帧、速率、输入和混合权重。含事件的计划另有 `events` |
| `draw(ctx)` | 在 Canvas 2D 上居中等比绘制，不走时 |
| `input(index, value)` | 有限数值，布尔用 0/1，触发器用 1，写入后立即求值 |
| `pointerDown/Move/Up/Exit(x, y)` | 画板坐标，返回是否被处理并触发零秒求值。主按钮（`button=0`）按下、松开和点击按事件规则处理，退出取消待触发点击 |
| `semanticNodes()`、`semanticAction(key, "tap")` | 仅枚举选项卡，使用当前实例返回的键 |
| `vmGet(path)`、`vmSetEnum(path, name)` | 仅枚举选项卡，立即读回，推进一次才更新绘制 |

## 适用范围

编译器检查整份文件，上限 1 MiB 和 8,192 条记录，几何和状态机另有预算，见[编译前端](../../rive/aot/lower.mbt)和[计划检查](../../packages/aot/plan.mjs)。

| 范围 | 支持行为 | 限制和拒绝 |
| --- | --- | --- |
| 矢量与关键帧 | 静态轮廓、变换、透明度、纯色和渐变色标、部分单段直线修剪、保持、线性、CubicEase/CubicValue 与 Elastic 数值或颜色关键帧（含时间曲线反解）、部分状态切换和一维混合。接受根布局样式的单位字段（默认或 points）和编辑器 x/y，但不参与绘制 | 范围外的插值、监听器和动态路径会失败。这里不支持由布局驱动几何 |
| 嵌套画板 | 宿主画板（92）复用变换和透明度，可键控并按绘制顺序插入。简单嵌套动画（96）使用固定动画编号、速度和播放标志。子板共享几何和动画片段定义；每个实例各自保存姿态和嵌套时钟，画板的裁切和原点在该实例的变换下应用 | 不支持嵌套混合比例。没有嵌套动画时不启动子板时间线，根画板显式静态只停住根动画。最多 8 层、128 个嵌套实例、4,096 次绘制和姿态槽、32,768 个顶点 |
| 骨骼蒙皮 | 支持线性 RootBone/Bone 链、Skin、Tendon 和 PointsPath 三次蒙皮，每个顶点、出入控制点可用四路字节权重，含高位字节时按无符号 32 位读取。构建时折叠逆绑定矩阵和非动画骨骼，运行时更新骨骼旋转、根骨 Y 和受影响顶点。开放描边、填充、渐变、重复绘制引用和嵌套复用共用一次构建 | 只有根骨 Y 可键控。每块画板最多 128 根骨骼，每条链 16 根，每个 Skin 最多 64 个 Tendon。每个骨骼至多一个骨骼子级。IK、Mesh、分支或多父级、非有限或奇异绑定、越界索引或通道、额外遮罩、圆角和未列出的蒙皮都会失败 |
| 事件 | 选中根画板和状态机报告状态进入与点击事件。状态进入在进入普通状态（61）时由触发记录（169）触发，属性 393 必须为 0，例如 `@gate` 和 `@gate-next` 的 `Success`。事件对象（128）只包含非空且不超过 4096 字符的名称（属性 4）和省略或为 0 的父级（属性 5） | 每实例数组按报告顺序保存，每次求值最多 256 个名称。含任一类事件的计划通过 `current().events` 暴露副本，读取和 `draw()` 保留，`advance()` 清空，`input()` 替换，创建时的零秒求值会写入初始事件。不提供回调或队列。状态进入拒绝退出触发，过渡、监听器、Entry、Any、Exit 或混合上的触发，未选中或嵌套事件，枚举事件，无效或空引用，非根父级，额外属性，音频（407）、Open URL（131）及其他脚本或资源事件 |
| 枚举选项卡与不支持内容 | [枚举选项卡](../../packages/aot/tabs.mjs)支持一个根模型和一个枚举属性、2..16 个具名选择、静态命中区域、立即切换、显式点击和语义写入，并行独立动画，每个节点带静态的 `value`、`hint` 和 `headingLevel` | 不支持复杂布局和任意绑定图。绑定或用关键帧驱动 `value`、`hint` 和 `headingLevel` 会被拒绝。文本、图片、布局组件、驱动布局的样式、脚本以及未列出的插值、监听器或动态路径会被拒绝 |

### 点击触发的具名事件

- 只支持选中根画板和状态机上的主按钮（`button=0`）点击监听。监听器记录（114）的类型（属性 225）必须为 6，目标（属性 224）是同一画板内的简单填充图形（3）或分组（2）。只能由事件动作（168）触发，属性 389 必须引用该画板内的事件对象。混入输入或属性写入（115、117、118）会被拒绝。
- 图形目标需要一个宽度为 0 的填充画笔，画笔不指定单独路径，没有遮罩或蒙皮，路径至少两个段且几何不退化。分组只能包含分组和这些图形，最多 8 层且至少一个图形。所有目标合计最多 256 个图形，每组最多 1024 个路径段。命中按变换后的填充轮廓并集判断，不按描边或包围盒判断。
- 主按钮在并集内按下会记录按压状态。按下后在并集内松开触发一次并报告引用的事件名。按下和松开可落在相同、不同或重叠子项上，只触发一次。外部按下或松开、`pointerExit`、非主按钮以及按下和松开按键不一致都不触发。成功松开返回 true 并零秒求值。其他指针调用不改变事件列表。监听器状态和实例事件互不共享。
- 未选中画板或状态机上的事件、嵌套定义或枚举选项卡中的事件、非事件引用、非 6 类型监听器、混合动作、缺失、遮罩或仅描边目标、退化几何、超限以及未列出的事件或作用域会在生成前被拒绝，失败不产生部分模块。

嵌套只接受宿主画板和简单嵌套动画。嵌套状态机、重映射、布局叶片、非默认混合、混合比例不为 1、非有限速度、未绑定或越界引用、环以及不支持的关键帧都会使整份文件失败。未选中画板上的错误同样会被检查。

[完整播放器](runtime.zh-CN.md)能播的文件仍可能编译失败，不要通过忽略未知记录缩小包体。播放时仍能接受新输入，也不依赖预录帧。

## 如何判断有收益

用 `node tools/measure-aot.mjs` 测量原创控件。把全部模块总量与下载一次 SDK 后的原素材总量对比，SDK 已缓存时新增成本可能只剩源素材。适用范围见[兼容性验证](../development/verification.zh-CN.md)。浏览器导出包含固定辅助函数，追求最小体积时用命令行构建让 esbuild 移除未使用函数并压缩。
