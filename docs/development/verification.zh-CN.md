# 兼容性验证

[English](verification.md) | 简体中文

在 Git 检出根目录使用[开发环境](../../CONTRIBUTING.md#development-setup)中的工具链运行检查：MoonBit `1.0.0-rc2+ca74ebe6d`、用于开发检查的 Node.js 26、C 编译器，以及用于 schema 检查和 POSIX PTY 脚本的 Python 3.9 或更高版本。CI 在 [ci.yml](../../.github/workflows/ci.yml) 中固定 Linux 编译器与核心库。交付前运行 `npm run verify`。

## 检查矩阵

| 目标 | 命令 | 检查内容 |
| --- | --- | --- |
| 离线核心 | `npm run verify:core` | 格式、JS 检查与测试、生成的接口是否已同步、公开文档注释，以及 Wasm-GC 与 Native 测试，无需 npm 依赖或上游检出 |
| 宿主测试 | `npm test` | 准备固定素材、运行 JS 核心测试，并在构建后的宿主套件上运行两个桥接后端 |
| 上游对照 | `npm run test:upstream` | 在相同输入和时刻下与官方运行时比较 Canvas 像素、几何、事件与文字 |
| 语料 | `npm run test:corpus` | 固定素材的导入、元数据、可用状态机与取帧异常 |
| 独立调用方 | `npm run test:consumer` | 临时外部模块编译 README 与宿主输入示例，并在三个目标上调用公开 API |
| 上游 C++ 测试 | `npm run test:upstream-cpp` | 固定参考实现是否健康，以及本仓库引用的上游断言是否成立 |
| 工作台与 AOT | `npm run fixtures && npm run lab && node --test test/lab-*.test.mjs test/aot*.test.mjs` | 回放、焦点、输入、跨引擎差异、独立产物、拒绝路径和可访问操作 |
| 终端与 PTY | `node --test test/lab-terminal.test.mjs test/lab-cli-behavior.test.mjs` 和 `python3 test/terminal_pty.py` | 终端网格、绑定、切换、`--once` 和 POSIX 交互清理 |
| 导入计时 | `node tools/measure-import.mjs` | 在独立进程并释放句柄的条件下比较 Wasm-GC 与 JS 的导入耗时 |

在工作区根目录使用 `moon check`、`moon info` 和 `moon test`。用 `moon -C rive doc` 生成 API 文档，用 `moon build rive/bridge rive/inspection rive/aot rive/tui --target js --release` 重新构建 JS 工具。产物保持在 `_build` 下。

`moon info` 会写入各包的 `pkg.generated.mbti`。[接口检查](../../tools/check-interfaces.mjs)以 Git 暂存区为基准，因此先查看 `git diff -- '*.mbti'`，再把预期变化随源码一起暂存。`moon doc` 检查公开类型、错误、函数和方法是否缺少 `///` 注释，注释需要说明单位、坐标系、空结果或状态变化。

## 上游版本与素材

固定版本为 Rive 运行时提交 [`8f65f9129ea55002c5021a4c631a1642368de7c2`](https://github.com/rive-app/rive-runtime/tree/8f65f9129ea55002c5021a4c631a1642368de7c2)。[快照加载器](../../test/upstream/snapshot.mjs)优先使用 `RIVE_RUNTIME_DIR`，其次是已初始化的 `vendor/rive-runtime` 子模块，最后是按提交号隔离的用户缓存。[准备脚本](../../tools/prepare-upstream.mjs)只创建新的缓存目录，不重置现有检出。

```sh
git submodule update --init --depth 1 vendor/rive-runtime
```

测试校验提交号、`tests` 目录树和每个输入 blob。下载文件保留在独立检出中。更新固定版本时，同时更新子模块指针、快照中的提交号与目录树、[对照文件摘要](../../test/upstream-hashes.json)、[原生导入基准](#重新生成基准)和[第三方声明](../../THIRD_PARTY_NOTICES.md)。

`npm run fixtures -- --check-schema` 从同一份固定头文件重新计算[属性字典](../../rive/schema.mbt)，逐字节比较且不写回。若提交号与已暂存的子模块指针不一致，或生成头文件有本地修改，生成器会停止。

```sh
python3 tools/generate_schema.py /work/rive-runtime
git diff -- rive/schema.mbt
npm run fixtures -- --check-schema
```

## 原生导入基准

[原生目录读取器](../../test/upstream/catalog.cpp)调用固定版本的 `rive::File::import` 和 `NoOpFactory`，记录每个导入结果。有效文件按原序保留画板名称、单精度尺寸、时间线名称和状态机名称。官方加载器会为静态画板补一个 `Auto Generated State Machine`，MoonBit 保留声明的列表并单独处理这个差异。

[基准文件](../../test/upstream/native-catalog.json)保存提交号、应拒绝的文件名和每组的 SHA-256。上游 [file_test.cpp](https://github.com/rive-app/rive-runtime/blob/8f65f9129ea55002c5021a4c631a1642368de7c2/tests/unit_tests/runtime/file_test.cpp) 要求含非法混合模式的 `solar-system.riv` 判定为损坏。

| 上游目录 | 有效 | 无效 | 画板 | 时间线 | 显式状态机 | 自动生成 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `tests/unit_tests/assets` | 549 | 1 | 1,990 | 2,547 | 1,092 | 865 |
| `tests/web_scripting` | 97 | 0 | 97 | 1 | 97 | 0 |

### 重新生成基准

常规检查只读取已审核的基准。重新生成需要完整的固定版本检出，以及包含 `unit_tests.make`、已编译库和 `no_op_factory.o` 的原生单测构建目录。[辅助 Makefile](../../test/upstream/catalog.mk)复用上游参数，不链接单测可执行文件。

```sh
npm run fixtures
node tools/record-catalog.mjs "$RIVE_RUNTIME_DIR/tests/unit_tests/out/debug"
diff -u test/upstream/native-catalog.json _build/reports/native-catalog.json
```

更新审核基准前，逐项查看 `_build/reports/native-unit_tests.json` 和 `_build/reports/native-web_scripting.json`。生成器不会覆盖已审核的基准。读取器不渲染帧，也不校验脚本执行结果。

准备构建目录时，在 `tests/unit_tests` 中用 `test.sh` 的参数运行上游 `build_rive.sh debug`，再从 `unit_tests.make` 构建 `obj/default/unit_tests/no_op_factory.o`，不链接可执行文件。若 premake 引导时使用了 CommandLineTools，把预编译 premake 放到脚本标签对应的目录，并将 `SDKROOT` 设为 `xcrun --sdk macosx --show-sdk-path` 的输出。

## 上游单元测试

[检查脚本](../../tools/check-upstream-cpp.mjs)编译并运行固定参考实现自己的 C++ 单元测试。它验证参考版本和本仓库引用的断言，不是播放器的验收门槛，`npm run verify` 不包含它。

```sh
npm run test:upstream-cpp
npm run test:upstream-cpp -- --keep
```

公开检出缺少内部 `texture_compressor` 和 `rive_native`，上游 `unit_tests` 因此无法链接。脚本不修改上游文件，只移除 [subset.mk](../../test/upstream/subset.mk) 中列出的三个编译单元。[预期清单](../../test/upstream/cpp-test-expectations.json)记录跳过的单元和各平台允许失败的用例。清单之外的新失败会使检查失败，允许失败的用例开始通过时脚本会提示更新。

每次运行都会在 `_build/reports/` 写入 JSON 与 XML 报告，除非传入 `--keep`，否则删除构建目录。Metal 测试依赖显卡驱动，Linux 运行尚未验证。

## 状态机覆盖

[尚不支持的清单](../../test/upstream/unsupported-machines.json)按目录、文件、画板索引和状态机索引逐条记录已知缺口及原因，索引从 0 开始。每项都必须在选择时返回错误，新增缺口、原因变化或条目过期都会使检查失败。补齐支持时，先用原文件验证输入与画面变化，再删除对应条目。

## 验收范围

[语料扫描](../../tools/check-corpus.mjs)在每个有效画板上选择默认模式、每条时间线和每个可用状态机，读取初始画面，推进零秒再推进 0.123 秒，并检查语义节点、焦点框、文字段和事件稳定性。结果写入 `_build/reports/corpus.json`，记录每个文件的状态与警告。

[像素对照](../../tools/check-upstream.mjs)检查 RGBA 平均绝对误差，以及通道差超过 8 的像素比例。[参考画面](../../test/reference.mjs)必须包含可见像素，`files` 包含只比较元数据的文件，`comparedFiles` 只统计实际比较过像素的文件。

[官方用例运行器](../../test/official.test.mjs)单独报告几何、事件、文字和局部像素断言。内嵌字体文字需要传入 `embeddedFonts: true`，测试结束后会释放注册的字体。Canvas 字形边缘仍可能与官方轮廓不同。

| 领域 | 可执行检查 | 保护的行为 |
| --- | --- | --- |
| 状态、时钟与绑定 | `npm run verify:core && npm run test:host`，结合[播放器测试](../../test/player.test.mjs)、[视图模型测试](../../test/viewmodel.test.mjs)、[片段时钟测试](../../test/clip-clock.test.mjs)、[过渡测试](../../test/transition-clock.test.mjs)、[混合测试](../../test/blend-bindings.test.mjs) | 监听器顺序与重绑队列、触发与报告时机、循环边界、时长绑定与反向切换、换序进度、公式依赖、字符串 `Once` 作用域和图形长度写回 |
| 布局、几何与输入 | `npm test`，结合[布局测试](../../test/layout.test.mjs)、[约束测试](../../test/constraints.test.mjs)、[列表测试](../../test/list-path.test.mjs)、[拖动测试](../../test/drag.test.mjs)、[输入测试](../../test/text-input.test.mjs)、[语义测试](../../test/semantic.test.mjs) | 目标布局与显示布局、网格与滚动约束、列表项与实例身份、绘制与命中共用坐标、捕获顺序、焦点与语义目标复查 |
| 图片、文字与效果 | `npm test`，结合[图片测试](../../test/images.test.mjs)、[矢量切片测试](../../test/node-slice.test.mjs)、[嵌套网格测试](../../test/nested-mesh.test.mjs)、[羽化测试](../../test/feather.test.mjs)、[文字测试](../../test/text-modifier.test.mjs) | 可见区域与事件区域、切片与网格几何、图片绑定与适配、字体度量与候选字号范围、遮罩与羽化裁剪，以及需手动核对的 WebGL 2 边界 |
| 工作台与 AOT | 先运行 `npm run lab`，再运行 `node --test test/lab-*.test.mjs test/aot*.test.mjs` | 记录语义、即时事件、同坐标观察、受限搜索、内存副本变异、编译结果一致性与拒绝路径 |
| 独立调用方 | `npm run test:consumer` | README 与宿主输入示例在独立工作区中编译运行，只使用公开符号 |
| 终端 | `node --test test/lab-terminal.test.mjs test/lab-cli-behavior.test.mjs` 和 `python3 test/terminal_pty.py` | 网格转换、绑定不接触终端 I/O、切换失败保留原会话和 POSIX 原始模式清理 |

[上游 C++ 断言](../../test/upstream/catalog.cpp)和[本地悬停与边界用例](../../test/upstream/nested-mesh.mjs)不在自动检查范围内，只作手动参考。文字输入、浏览器焦点、文件下载、输入法组合和 HiDPI 渲染需要真实浏览器检查。

## 两个宿主后端

[运行时](../../packages/host/runtime.mjs)在 Node 中读取 `RIVE_BACKEND=js|wasm-gc|auto`，在页面中读取 `?backend=`。自动模式尝试 Wasm-GC，编译或实例化失败时回退到 JS。显式指定 `wasm-gc` 而引擎不支持时会给出说明原因的错误，模块导出实际选中的后端供测试断言。

[宿主测试运行器](../../tools/test-host.mjs)使用[能力探针](../../tools/host-capabilities.mjs)检查 GC 类型、字符串内置函数和导入的字符串常量。它总是运行 JS 套件，能力具备时运行两个后端并核对测试数量，缺少能力时报告跳过原因。

[后端对照测试](../../test/backends.test.mjs)检查选择、回退、显式错误、内联 Wasm-GC 字节、句柄安全，以及所有固定对照：字符串和字节必须完全相同，数值允许 `1e-9` 相对误差以容纳数学函数末位差异。在两种后端上运行语料：

```sh
RIVE_BACKEND=js node tools/check-corpus.mjs
RIVE_BACKEND=wasm-gc node tools/check-corpus.mjs
```

两次都应报告 647 份文件、646 份载入，并且画板、时间线、状态机和取帧数量相同（`unit_tests` 550 份，`web_scripting` 97 份）。

离线包保留 JS 构建作为回退。判断 Wasm-GC 支持应依据能力探针和实际页面行为，而不是浏览器版本表。在手动 Safari 检查清单通过前继续保留回退。

### 浏览器与 Safari 检查清单

自动化 DOM 与输入测试不能替代浏览器检查。打开新构建的 `index.html`，只把测试标签页设为离线。分别以自动后端和 `?backend=js` 各运行一遍清单。报告浏览器、操作和未覆盖平台，不要粘贴特定宿主的原始转储。

1. 播放五个示例（`koi.riv`、`radio.riv`、`airship.riv`、`orbit.riv`、`signal.riv`），包括 koi 的骨骼叠层，然后暂停、拖动进度条并编辑绑定。拖入有效的 `.riv` 文件确认能够载入，再拖入损坏的 `solar-system.riv`，确认提示出现且原画面继续播放。
2. 用 `text_input_tray.riv` 检查进入和离开、粘贴、组合文字与退格。暂停时用 Tab 进入输入框，确认空格插入文字。切到普通表单后确认输入不会送到画板。
3. 用 `semantic/tabtest.riv` 选择 Parent 和 Child，检查选中项、按钮焦点和 `enumProperty`，再切换画板或文件，确认旧操作消失。
4. 用 `feather_render_test.riv` 检查按钮收缩与展开并往返切换画板。检查 `text_background_feather_test.riv` 的三行效果，再确认缺少 Canvas 滤镜时的提示会在不含羽化的示例中消失。

手动 Safari 页面检查清单与结果由 [#1](https://github.com/PerfectPan/rive.mbt/issues/1) 跟踪。在这些检查通过前，Safari 页面行为仍属未验证。

### 帧数据测量

在五个示例和[上游摘要文件](../../test/upstream-hashes.json)列出的 23 份输入上测量两个桥接。每份输入使用画板 0，优先选择第一个可用状态机，否则第一条时间线，再否则静态画板。预热 12 步，推进 120 步、每步 1/60 秒，每个文件运行 3 遍并取逐文件结果的中位数。记录 `frameRive` 耗时（毫秒）、宿主 `JSON.parse` 耗时（毫秒）和 JSON 大小（字节）。`frameRive` 同时包含计算和 JSON 编码。

测量方法和决策记录在 [#2](https://github.com/PerfectPan/rive.mbt/issues/2)。当绘制指令数量增加、目标帧率提高，或组合中位耗时接近 60 Hz 下 16.7 ms 的帧预算时，按同一流程重测。只有达到该阈值时才重新考虑二进制帧传输，且不要据此推断速度提升。

## 交互工作台与独立模块

`npm run build` 生成离线预览，`npm run lab` 还会构建工作台。两者的依赖边界不同。[预览测试](../../test/backends.test.mjs)要求自带模块且不含第三方脚本。[工作台构建](../../tools/build-lab.mjs)内嵌官方 Web SDK，并按用户选择初始化。浏览器与 CLI 生成的记录共用[记录 schema](../../packages/lab/trace.mjs)，构建不会打包上游素材。

回放测试覆盖分支、改名目标、被移除的节点键、重复数值转换和即时事件。探索测试在相同坐标与时间步下比较指针和语义路径。控件与复现页测试覆盖禁用状态、复用、时间预算、键盘处理和记录。CLI 测试在子进程中检查 JSONL、文件输出、退出码、分支与重放。

[灵敏度测试](../../test/lab-cli-sensitivity.test.mjs)检查阈值变异只落在内存副本、报告限制和哈希不同后的像素区域。手动检查工作台时切换 Dawn、Day 和 Night，使用点击、Tab 与 Enter，确认切到官方与 AOT 后保持选中项，回退后恢复原分支，导入 CLI 记录，重新打开保存的复现页，下载独立模块，并确认不支持的文件在 AOT 下保留原画面和操作记录。

### 终端绑定与 PTY 检查

测试覆盖三层。[网格测试](../../rive/tui/grid_test.mbt)在 JS、Wasm-GC 和 Native 上用 `moon test` 运行。[终端绑定测试](../../test/lab-terminal.test.mjs)检查终端网格单元、点击坐标、留白、限制、切换失败和 `--once`。[CLI 行为测试](../../test/lab-cli-behavior.test.mjs)检查搜索选项、保存、退出码、像素哈希和非 TTY 报错。

[POSIX 冒烟脚本](../../test/terminal_pty.py)在伪终端中启动 TUI，检查原始模式、备用屏幕和光标隐藏，切换运行时，并确认退出后终端恢复。窗口调整、标签清洗和窄终端只在 macOS 上手动检查过，Windows 未验证。

### 覆盖范围与体积检查

[矢量测试](../../test/aot.test.mjs)尝试编译全部 647 份固定素材。只有受支持子集可编译，其余文件被明确拒绝，成功的文件需要有渲染用例。这份语料包含大量特殊字体、脚本、嵌套与布局文件，比例不代表用户项目，播放器仍可能打开编译被拒绝的文件。

[选项卡测试](../../test/aot-tabs.test.mjs)与[具名点击测试](../../test/aot-click.test.mjs)覆盖语义动作、指针与绑定行为、独立产物加载、事件保留、拒绝路径和只按轮廓命中。编译帧与播放器用 `equalFrame` 逐像素比较，与官方 Canvas 比较则使用项目像素阈值。

[AOT 测量工具](../../tools/measure-aot.mjs)报告独立模块和可选 `--lite` SDK 包的 gzip 体积与初始化耗时，不计应用宿主、备用 Wasm 或调试工作台。需要数据时重新运行工具，不要引用历史字节数或据此宣称普遍更快。测量不含下载、导入与释放时间，也没有定义移动设备冷启动指标。

## 回归与回滚

先在固定版本上复现失败，保留文件名、画板、输入顺序和时间步。确认两侧使用相同的绑定实例与时钟。初始画面空白可能是正常结果，运动中的图形也可能被前景遮挡。

修复后用相同输入重跑，并检查相邻的错误引用、边界值与可见状态。不要为单个样本修改像素容差。回退已交付的行为时使用单独的回退提交，并在干净检出中重新运行 `npm run verify`。源码目录调整的回退要把相关导入、构建路径和文档一起还原，使仓库保持一致。
