# 编译独立矢量模块

当应用只需要几个固定控件，并且还没有加载 Rive 运行时，可以把一个画板和一种播放模式提前编译为可直接导入的 ES 模块。每个模块包含自己的几何、时钟、状态切换和绘制代码。部署时只交付生成的 `.mjs` 和应用自己的画布逻辑。更换素材或播放模式需要重新编译。

## 生成与使用

在仓库根目录构建一次。下例的 `_build` 目录由构建创建。命令只写新文件，重复执行要换一个输出名。

```sh
npm ci --ignore-scripts
npm run build
node tools/compile.mjs examples/signal.riv --machine 0 -o _build/switch.mjs
node tools/compile.mjs examples/signal.riv --html -o _build/switch.html
```

加 `--html` 会生成可以直接打开的单文件页面，内含编译模块、画布、输入控件和暂停按钮。交付页面不需要额外的 `.riv`、脚本服务器或 Rive SDK。

指定 `--board N` 选择画板，默认 0。播放模式可指定 `--machine N`、`--clip N` 或 `--static` 之一。静态模式保留画板初始图形，枚举选项卡仍须选择对应状态机。省略模式时，依次尝试画板的默认状态机、首个状态机、首条时间线，最后才取静态画面。索引从 0 开始。导出失败时检查错误指出的记录、属性或上限，保留原始文件并改用完整运行时。

把生成的文件和以下 HTML 放在同一目录，用支持 ES 模块的开发服务器访问。此例用固定的 960 × 600 画布坐标。画布缩放或留白时按[宿主输入指南](../guides/host-input.md)换算。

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

在组件中使用时，卸载前取消动画帧和指针回调，调用 `p.dispose()`。每次 `createPlayer()` 均有独立时钟、输入和选中项。

## 接口

通过 [`compile(bytes, options)`](../../aot/compile.mjs) 在构建流程中生成模块。输入是 `Uint8Array`，选项为上面的 `board`、`machine`、`clip` 或 `static: true`。返回的 Promise 提供 `code` 与 `info`。对不支持的输入抛出 `CompileError`。编译器不执行产物。

| 模块导出或实例方法 | 用法 |
| --- | --- |
| `info` | 画板名称、宽高、画板编号、所选模式编号、输入列表及 `pointer`。枚举选项卡另有 `enum`。 |
| `advance(seconds)` | 相对推进一次，范围 0 至 86400 秒。0 也会求值。 |
| `current()` | 读取独立快照，包括活动时间线、帧、速率、输入和混合权重。 |
| `draw(ctx)` | 在 Canvas 2D 画布上居中等比绘制当前状态，不走时。 |
| `input(index, value)` | 有限数值。布尔输入接受 0 或 1，触发器传 1。写入后在原时间点求值。 |
| `pointerDown/Move/Up/Exit(x, y)` | 使用画板坐标。支持主键按下、松开和点击，退出可取消待触发的点击。 |
| `semanticNodes()`、`semanticAction(key, "tap")` | 仅枚举选项卡。用当前实例返回的键操作。 |
| `vmGet(path)`、`vmSetEnum(path, name)` | 仅枚举选项卡。设置枚举名后可立即读回，推进一次才更新画面和选中标记。 |

## 适用范围

- 编译器检查整份文件。输入上限 1 MiB、8,192 条记录，几何和状态机另有预算。详细限制见 [编译前端](../../aot/lower.mbt)和[计划检查](../../aot/plan.mjs)。

**普通矢量与关键帧**

- 支持静态轮廓、变换、透明度、纯色和渐变色标、部分单段直线修剪，以及保持、线性、CubicEase/CubicValue 与 Elastic 关键帧（数值和颜色插值，含时间曲线反解）。
- 支持部分状态切换和一维混合。普通画板可带本板的根布局样式（仅父级和边距、内边距、间隙的单位字段，取默认或 points 值）及编辑器定位 x/y；这些字段不参与绘制。

**嵌套画板**

- 宿主画板（92）复用普通变换与透明度，可按普通属性做关键帧，并按绘制顺序插入父板；简单嵌套动画（96）以固定的动画编号、速度和播放标志驱动子板时间线，暂不支持混合比例。
- 子板复用同一份几何与剪裁定义，每个实例各自拥有姿态、变换、背景、原点、画板裁切和时钟。没有嵌套动画时不启动子板的局部时间线；根画板选择显式静态只会停住根动画。
- 同一份文件最多展开 8 层、128 个嵌套实例、4,096 次绘制和 4,096 个姿态槽、32,768 个顶点。

**骨骼蒙皮**

- 支持线性骨骼链（RootBone / Bone）、Skin、Tendon 和 PointsPath 上的三次顶点蒙皮。每个顶点、入控制点和出控制点都可使用四路字节权重，包含高位字节时按完整无符号 32 位值读取。
- 构建时解析依赖并折叠逆绑定矩阵与未参与动画的骨骼；运行时只更新骨骼旋转、根骨纵坐标 Y 的关键帧和受这些骨骼影响的顶点。可键控的位置属性只有根骨 Y。形状自身的变换按原播放器语义抵消。
- 开放描边、闭合填充、渐变、同一图形的多次绘制引用和嵌套复用共用同一套构建结果。每块画板最多 128 根骨骼，单条链最长 16 根骨骼，每个 Skin 最多 64 个 Tendon。
- 每个骨骼至多有一个骨骼子级。普通权重记录、IK、Mesh、骨骼分支或多父级、非有限或奇异绑定、越界权重索引或通道类型、额外遮罩组合、圆角及未列出的蒙皮类型都会使编译失败。

**枚举选项卡与拒绝范围**

- [枚举选项卡](../../aot/tabs.mjs)限一个根模型和一个枚举属性、2 至 16 个具名选择、静态命中区域、立即切换和明确的点击与语义写入。可以并行播放独立动画。复杂布局和任意绑定图不在范围内。
- 文本、图片、布局组件和驱动布局的样式、脚本及范围外的插值、监听器或动态路径会被拒绝。
- 嵌套只接受宿主画板和简单嵌套动画；嵌套状态机、重映射、布局叶片、非默认混合或混合比例不等于 1、非有限速度、未绑定或越界的画板/动画引用、环，以及不在支持范围内的属性关键帧都会使整份文件失败。
- 未选中画板上的错误引用、环、越界和同类骨骼/蒙皮问题同样会被检查。即使[完整播放器](runtime.md)能播放，编译也可能失败；不要通过忽略未知记录来缩小包体。播放时仍能接受新的输入，没有预录帧依赖。

## 如何判断有收益

用 `node tools/measure-aot.mjs` 检查原创控件的下载量和画面。多个文件要比较全部模块的总量与共享一次 SDK 后的原始素材总量。若 SDK 已在浏览器缓存中，新增成本可能只有原文件。比较方法与适用范围见[兼容性验证](../development/verification.md)。浏览器内导出的模块包含一套固定辅助函数；追求最小传输量时，用上面的命令行构建让 esbuild 移除未使用的函数并压缩。
