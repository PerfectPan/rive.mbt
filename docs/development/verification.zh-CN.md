# 验证改动

[English](verification.md) | 简体中文

请先完成[开发环境配置](../../CONTRIBUTING.md#development-setup)。[项目脚本](../../package.json)定义命令顺序，[CI](../../.github/workflows/ci.yml)固定工具链。所有检查都在仓库根目录运行。

## 检查范围

| 改动范围 | 先运行 | 能确认什么 |
| --- | --- | --- |
| MoonBit 核心 | `npm run verify:core` | 在 JS、Wasm-GC 和 Native 上离线检查，包括[公开接口文档和接口变动](../../tools/check-interfaces.mjs)。 |
| 对外示例 | `npm run test:consumer` | [独立应用](../../tools/check-consumer.mjs)只使用导出符号。 |
| 播放 | `npm run test:corpus` | 在固定语料上检查导入、选择和读帧。这个检查不会逐帧对照所有画面。 |
| 渲染 | `npm run test:upstream` | 使用相同输入、时间和绑定，对照官方 SDK 的[指定帧](../../tools/check-upstream.mjs)。 |
| 宿主、工作台或编译器 | `npm run fixtures && npm run test:host` | [宿主测试](../../tools/test-host.mjs)，包括本机可用的桥接后端。 |

交付前按[必需检查](../../CONTRIBUTING.md#required-checks)执行。单独记录不可用的后端和未完成的人工检查。暂存生成接口前先审阅差异。打包见[发布模块](release.zh-CN.md)。

## 上游版本与素材

[快照加载器](../../test/upstream/snapshot.mjs)依次查找 `RIVE_RUNTIME_DIR`、已初始化的子模块和按版本分开的缓存。[准备脚本](../../tools/prepare-upstream.mjs)不会重置现有检出。版本不匹配时请单独修正或更换检出。

更新上游时一起调整子模块版本、快照标识、[素材摘要](../../test/upstream-hashes.json)、[原生基准](#重新生成基准)和[第三方声明](../../THIRD_PARTY_NOTICES.md)。重新生成字典前，把 `RIVE_RUNTIME_DIR` 指向匹配的检出目录。

```sh
python3 tools/generate_schema.py "$RIVE_RUNTIME_DIR"
git diff -- rive/schema.mbt
npm run fixtures -- --check-schema
```

### 重新生成基准

[原生目录](../../test/upstream/catalog.cpp)只检查导入和元数据。官方加载器可能给静态画板合成状态机，统计时要与文件中声明的状态机分开。在 `tests/unit_tests` 下按 `test.sh` 的参数构建上游调试测试。[目录构建](../../test/upstream/catalog.mk)需要 `unit_tests.make`、对应库和 `obj/default/unit_tests/no_op_factory.o`。

```sh
node tools/record-catalog.mjs "$RIVE_RUNTIME_DIR/tests/unit_tests/out/debug"
diff -u test/upstream/native-catalog.json _build/reports/native-catalog.json
```

替换基准前请审阅 `_build/reports` 中两个分组的报告。独立命令 `npm run test:upstream-cpp` 检查上游参考实现自身。公开构建会排除依赖内部组件的编译单元，详见[排除项和预期失败](../../test/upstream/cpp-test-expectations.json)。

## 不支持的状态机

只有在原画板和状态机上验证交互成功后，才能删除对应的[不支持条目](../../test/upstream/unsupported-machines.json)。其他条目的拒绝原因须保持一致。

## AOT 兼容性报告

准备好素材并完成构建后，即可运行[覆盖统计工具](../../tools/check-aot-coverage.mjs)。

```sh
node tools/check-aot-coverage.mjs
```

工具用 `Movie` 打开每份已校验的文件，通过 `fallbackMode` 选择 0 号画板的播放模式，再用 `compileTarget` 把选择结果传给 `generate`。报告写入 `_build/reports/aot-coverage.json`，分别统计加载失败、不支持或无效的结构、资源超限、编译器异常和生成成功。发生编译器异常时，命令以非零状态退出。每份被拒绝的文件都会记录首个失败原因，以及同一画板上最多 32 个其他可选模式的尝试结果。如果搜索未完成且尚未找到可用模式，结果为 `unknown`。

要复现表中任意一行，检出该行对应提交的干净副本，按[开发环境说明](../../CONTRIBUTING.md#development-setup)准备环境。先运行 `npm run fixtures && npm run build`，再执行上面的命令。按测试集、文件名和播放模式逐项比较 JSON 报告。各次测量使用的上游版本均为 `8f65f9129ea55002c5021a4c631a1642368de7c2`。

| 状态 | 上游文件 | 加载失败 | 生成成功 | 拒绝 | 尝试的其他可选模式 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0.1.4（`dff5987`） | 647 | 1 | 14 | 632 | 1313，均未编译成功 |
| 固定约束（`bb434ee`） | 647 | 1 | 22 | 624 | 1306，均未编译成功 |
| 固定布局（`7f75c50`） | 647 | 1 | 27 | 619 | 1296，均未编译成功 |
| 矢量形状与描边宽度（`8d2db4d`） | 647 | 1 | 32 | 614 | 1293，均未编译成功 |
| Solo 选择（`2963ccf`） | 647 | 1 | 34 | 612 | 1289，均未编译成功 |
| 0.1.5（`d8e2514`） | 647 | 1 | 34 | 612 | 1289，均未编译成功 |
| 独立控件（`543dc6e`） | 647 | 1 | 34 | 612 | 1289，均未编译成功 |
| 动画子画板（`46c0d50`） | 647 | 1 | 36 | 610 | 1285，均未编译成功 |
| 0.1.6（`3b3994a`） | 647 | 1 | 36 | 610 | 1285，均未编译成功 |
| 固定矢量遮罩（`1ac99c3`） | 647 | 1 | 38 | 608 | 1282，均未编译成功 |
| 路径顶点动画（`f129d98`） | 647 | 1 | 39 | 607 | 1269，均未编译成功 |
| 时间线事件（`52371c9`） | 647 | 1 | 41 | 605 | 1265，均未编译成功 |
| 鼠标按键（`be03c9b`） | 647 | 1 | 43 | 603 | 1263，均未编译成功 |
| 混合动画折返（`2657a15`） | 647 | 1 | 45 | 601 | 1255，均未编译成功 |
| 布尔属性开关（`ef5e943`） | 647 | 1 | 47 | 599 | 1250，均未编译成功 |
| 颜色与 Solo 绑定（`db0e71b`） | 647 | 1 | 49 | 597 | 1246，均未编译成功 |
| 位置和颜色插值（`8b370ed`） | 647 | 1 | 50 | 596 | 1244，均未编译成功 |
| 固定布局与裁剪（`438b991`） | 647 | 1 | 59 | 587 | 1242，均未编译成功 |
| 形状参与布局（`2af229c`） | 647 | 1 | 72 | 574 | 1242，均未编译成功 |
| 布尔输入的指针操作（`ad88d67`） | 647 | 1 | 73 | 573 | 1240，均未编译成功 |
| 随路径切换的悬停区域（`56ac5d8`） | 647 | 1 | 74 | 572 | 1236，均未编译成功 |

在 `56ac5d8`，646 份成功加载的文件里有 74 份能生成独立模块（11.46%）。0.1.14 能编译的 73 份文件全部保留。每份文件只统计 0 号画板的默认模式。其余文件中，550 份含有不支持或无效的结构，22 份超过资源上限，没有出现编译器异常。

[路径切换测试](../../test/aot.test.mjs)新增 `hit_test_solos.riv`，只有当前显示的矩形能命中。固定 x = 200，在开始时、1.5 秒后和再过 1 秒时分别检查 y = 100、300 和 400。指针移出后，输入立即改变。两组操作省略零时间步时，40 毫秒后 Web SDK 仍显示绿色，MoonBit 播放器和编译后的控件已经开始向红色过渡。双方都先推进 0 毫秒后，抽测颜色一致。详见 [Solo 的选择方式](../reference/compiled-modules.zh-CN.md#固定选择与按帧切换的-solo)。

[指针测试](../../test/aot.test.mjs)新增了 `pointer_events.riv` 的状态机模式。首次在右上角矩形内按下、松开或移动指针都会触发移入，输入随之取反，画面保持不变。验证时要逐步比较布尔值。另用平移、旋转和镜像后的圆角矩形、椭圆与菱形构造了 12 个场景。8,544 次指针操作中，AOT 与 MoonBit 的结果一致。3,420 次移动中有 61 次靠近轮廓边缘，仅官方运行时判为命中。详见[命中测试的限制](../reference/compiled-modules.zh-CN.md#指针移入移动和移出)。

[布局检查](../../test/aot-layout.test.mjs)在 0.1.12 中新增了 22 份文件。2 份有可见填充，其余 20 份只有布局数据。编译器通过 `info.layouts` 提供这些布局框，并为仅含布局数据的控件设置 `info.layoutOnly`。[独立 HTML 页面](../../test/aot-layout-page.test.mjs)在单独的图层上显示可关闭的边界。

对可生成模块的 74 个默认模式抽查首秒画面，52 份出现了可见像素。20 份纯布局文件和两份带姿态重置的混合动画保持透明。复测时，为每个新建的播放器准备 256 × 160 的透明画布，先绘制一次，再依次推进 0、0.1、0.15、0.25 和 0.5 秒，每次推进后都绘制一帧。任意一帧出现非零不透明度就计入一次。检查期间不发送交互输入。

[颜色和位置测试](../../test/aot-scalar.test.mjs)对照画板换色、两个形状共用一种颜色、形状在一秒内移动并变色的结果，覆盖延后生效、中途改目标和完全透明的帧。[回放测试](../../test/lab-scalar.test.mjs)在三个运行时之间逐通道核对颜色。`scripted_color.riv` 这份文件不含脚本记录。

两份带姿态重置的混合动画样本没有绘制内容。[折返测试](../../test/aot-reversals.test.mjs)直接检查它们的片段位置、混合权重和空白输出，再用同样的动画给有填充的形状做双渲染器对照。[布尔属性测试](../../test/aot-boolean.test.mjs)检查 `early_exit_reversal.riv` 的可见折返和 `scripted_boolean.riv` 中可供宿主读写的值。后者不含脚本记录。

[渲染测试](../../test/aot.test.mjs)把固定上游文件的画面与 MoonBit 播放器和官方渲染器对照。[时间线测试](../../test/aot-timeline-events.test.mjs)检查事件触发的时刻、循环边界和重复读取。[按键测试](../../test/aot-buttons.test.mjs)检查输入变化和点击事件。Lab 在把外部文件交给官方 SDK 前仍会执行[预检](../../packages/lab/guard.mjs)。例如，`looping_timeline_events.riv` 能用 AOT 编译，但在 Lab 切换到官方 SDK 时，其 Event 对象上的属性 396 无法通过预检。

[内置样本](../../test/aot-pulse-control.test.mjs)单独统计。包括[双生水母](../../test/lab-tide.test.mjs)、[旅行图鉴](../../test/aot-layout-page.test.mjs)和[深夜花店](../../test/lab-florist.test.mjs)在内的 13 个样本，默认模式全部可编译。此前加入「脉冲信标」支持时，内置样本的生成成功数从 9 个增至 10 个。要复现此前的对照，先把 `a0d6cae` 中的 `tools/check-aot-coverage.mjs` 复制到 `2962de1` 和 `387b0b8` 的干净副本，再执行相同检查。两份上游报告与 0.1.4 基线逐文件一致。

下表按 `56ac5d8` 报告的首个拒绝原因分组，每份文件只计一次。

| 首次拒绝 | 文件数 | 下一步工作 |
| --- | ---: | --- |
| FontAsset | 145 | 文字与字体 |
| ScriptModuleAsset 或 ScriptAsset | 136 | 排除嵌入脚本，不执行脚本 |
| ViewModel | 84 | 嵌套模型、列表和转换器 |
| ImageAsset | 32 | 图片 |
| ManifestAsset | 15 | 文件清单和外部资源 |
| 超过 1 MiB 的文件 | 18 | 保留文件大小限制 |
| 记录上限 | 4 | 保留记录上限 |
| 其他首次拒绝 | 138 | 滚动、嵌套状态机、约束、裁剪、过渡及其他矢量特性 |

这些计数只表示生成阶段的拒绝，不能预测交互或像素兼容性，也不能预测哪项特性的收益最大。

### 两个独立控件的下载体积

使用 [#6](https://github.com/PerfectPan/rive.mbt/issues/6) 的[双画板示例](../reference/compiled-modules.zh-CN.md#单独导出一个画板)。`before.riv` 中的 Overview 和 Checkout 都由 [gateBoard](../../tools/artboards/gate.mjs) 生成，触发阈值为 0.75。先分别导出这两个画板，再用各自的 `.bytes()` 作为源文件，分别编译其 0 号画板。四次导出均选择 0 号状态机。[交互测试](../../test/aot-artboards.test.mjs)覆盖了相同的输入和点击操作。

| 交付两个控件所需的资源 | 原始字节数 | gzip 压缩后字节数 |
| --- | ---: | ---: |
| 命令行从两份源文件导出的两个 ESM 模块 | 16,432 | 8,299 |
| 命令行从一份双画板文件导出的两个 ESM 模块 | 16,432 | 8,300 |
| 命令行从一份双画板文件导出的两个独立 HTML 页面 | 31,128 | 16,625 |
| Lab 从一份双画板文件导出的两个 ESM 模块 | 24,042 | 11,353 |
| Lab 从一份双画板文件导出的两个独立 HTML 页面 | 41,272 | 21,108 |
| 已缓存 SDK，下载两份源文件 | 788 | 621 |
| 已缓存 SDK，下载一份双画板文件 | 778 | 328 |
| 首次下载一份双画板文件和一套 SDK | 2,622,695 | 1,067,445 |

测量使用 Node.js 26.13.1，每份资源单独按 gzip 级别 9 压缩。[SDK 体积测量](../../tools/measure-aot.mjs)只计算一次 `@rive-app/canvas-advanced` 2.59.0 的 `canvas_advanced.mjs` 和 `rive.wasm`。命令行按每个控件所需的功能打包播放代码。离线 [Lab 构建](../../tools/build-lab.mjs)会嵌入一组常用播放函数，仅在选定模式需要时加入对应的辅助代码。本例中，已缓存 SDK 时只下载双画板源文件的传输量最小。

在提交 `df54fd5` 中，离线 Lab [按编译结果选择播放函数](../../test/aot-prelude.test.mjs)。与 0.1.12 相比，工作台本身增加了 1,118 字节（gzip 后增加 1,200 字节）。对当时默认模式下能编译的 72 份上游文件和 12 个内置样本，逐个画板选择静态模式、各条时间线和各个状态机。268 种组合中，219 种可导出，49 种仍被拒绝。每份导出都更小。JS 模块合计从 5,726,283 降至 4,206,551 字节（减少 26.54%，gzip 后减少 31.02%），独立 HTML 合计从 8,804,577 降至 6,778,285 字节（减少 23.01%，gzip 后减少 25.9%）。同一组命令行模块的内容逐字节一致。

## 两个宿主后端

按[后端选择](../reference/runtime.zh-CN.md#后端选择)在 JS 和 Wasm-GC 上比较相同输入。固定绑定、视口、字体、时间步和事件读取时机。修改参考结果前先检查空帧、资源加载和同版波动。不要为单个样本放宽容差。

### 浏览器与 Safari 检查清单

分别用自动选择和 `?backend=js` 在真实浏览器窗口中测试。记录版本和所选后端。仅探测 JavaScript 引擎无法验证页面。

1. 运行五个示例，检查骨骼、暂停、定位和绑定编辑。依次拖入有效和无效文件，失败后原场景应仍可用。
2. 用 `text_input_tray.riv` 检查焦点、输入法组词、粘贴、空格和删除。切到网页输入框后确认画板不再收到按键。
3. 在 `semantic/tabtest.riv` 中检查选中状态、焦点和模型更新。切换文件后确认旧动作消失。
4. 检查动态羽化、文字背景和缺失滤镜时的回退。在工作台切换引擎，离线重新打开导出的复现页。

### 帧耗时测量

在同一组文件上复跑[测量流程](https://github.com/PerfectPan/rive.mbt/issues/2)。分别记录桥接、JSON 解析和 Canvas 绘制耗时。判断帧率前注明目标场景和屏幕尺寸。
