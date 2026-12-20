# 兼容性验证

在 Git 检出根目录操作。工具版本和安装步骤见[贡献指南](../../CONTRIBUTING.md#development-setup)。先按改动选一项检查，交付前运行 `npm run verify`。

| 目标 | 命令 | 能发现的问题 |
| --- | --- | --- |
| 离线检查核心 | `npm run verify:core` | 格式、JS 编译警告、生成接口漂移、公开接口缺少文档，以及 JS、Wasm-GC 和 Native 单元测试失败。无需 npm 依赖和上游检出。 |
| 验证宿主 | `npm test` | JS 核心和构建后的两个桥接后端是否一致，样本、交互与绘制断言是否通过。 |
| 比较指定画面 | `npm run test:upstream` | 与官方 Canvas 在相同输入和时刻的像素差异。 |
| 遍历所有样本 | `npm run test:corpus` | 导入、元数据、可选状态机和取帧异常。 |
| 验证公开接口 | `npm run test:consumer` | 独立模块能否在三个后端运行 README 示例和外部调用方测试。 |
| 运行上游的 C++ 单元测试 | `npm run test:upstream-cpp` | 固定版本的参考实现是否健康，本实现引用的上游断言是否成立。 |
| 验证回放和编译 | `npm run fixtures && npm run lab && node --test test/lab-*.test.mjs test/aot*.test.mjs` | 记录、焦点、输入、跨引擎差异、独立产物、拒绝路径和可访问操作。 |
| 验证终端绑定与 PTY | `node --test test/lab-terminal.test.mjs test/lab-cli-behavior.test.mjs` 和 `python3 test/terminal_pty.py` | 终端网格、绑定、切换、`--once` 以及 POSIX 交互清理。 |
| 测量两个后端的导入速度 | `node tools/measure-import.mjs` | Wasm-GC 导入是否不超过 JS 的三分之一。 |

`moon info` 会写入各包的 `pkg.generated.mbti`。[接口检查](../../tools/check-interfaces.mjs)以 Git 暂存区为基准，列出发生变化和新增的接口文件。先检查 `git diff -- '*.mbti'` 和 `git status --short`。预期的接口变化连同源码一起暂存，再重跑验证。意外导出的符号应在源码中修正。

`moon doc` 把根包、播放器、桥接层、检查工具和编译器的 API 文档生成到 `_build/doc/PerfectPan/rive/`。检查根据编译器输出定位缺少说明的公开类型、错误、函数和方法。用 `///` 注释说明调用者从签名看不出的行为，例如时间单位、坐标系、返回空值的条件或状态变化。

## 上游版本与素材

[快照加载器](../../test/upstream/snapshot.mjs)优先使用 `RIVE_RUNTIME_DIR`，其次是已初始化的 `vendor/rive-runtime` 子模块，最后是按提交号隔离的用户缓存。[获取脚本](../../tools/prepare-upstream.mjs)只创建新的缓存目录，不重置现有检出。要启用子模块，运行

```sh
git submodule update --init --depth 1 vendor/rive-runtime
```

测试验证 Git 提交、`tests` 目录树和每个输入的 Git blob。下载的文件保留在独立检出中。升级时先核对并暂存子模块指针，同步更新快照中的提交和测试目录树、[对照文件摘要](../../test/upstream-hashes.json)、[原生导入基准](#重新生成基准)和[第三方声明](../../THIRD_PARTY_NOTICES.md)。

`npm run fixtures -- --check-schema` 会从同一份检出的 C++ 头文件重新计算[属性字典](../../schema.mbt)，逐字节比较且不写回。若提交与暂存的子模块指针不一致，或生成头文件有本地修改，[生成器](../../tools/generate_schema.py)会停止。确认版本和字段变化后，用实际的上游路径替换下方示例路径。

```sh
python3 tools/generate_schema.py /work/rive-runtime
git diff -- schema.mbt
npm run fixtures -- --check-schema
```

## 原生导入基准

[原生读取器](../../test/upstream/catalog.cpp)调用固定版本的 `rive::File::import` 和 `NoOpFactory`，记录所有输入的导入结果。有效文件按原序保留画板名称、单精度宽高、时间线名称和状态机名称。静态画板缺省时，官方会补一个 `Auto Generated State Machine`。MoonBit 对外保留文件中实际声明的列表，比较时单独处理这个差异。

[基准文件](../../test/upstream/native-catalog.json)仅包含上游提交、应当被拒绝的文件名和每组记录的 SHA-256。官方 [file_test.cpp](https://github.com/rive-app/rive-runtime/blob/8f65f9129ea55002c5021a4c631a1642368de7c2/tests/unit_tests/runtime/file_test.cpp)要求把含非法混合模式的 `solar-system.riv` 判定为损坏。

| 上游目录 | 有效文件 | 损坏文件 | 画板 | 时间线 | 显式状态机 | 自动生成 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `tests/unit_tests/assets` | 549 | 1 | 1,990 | 2,547 | 1,092 | 865 |
| `tests/web_scripting` | 97 | 0 | 97 | 1 | 97 | 0 |

### 重新生成基准

常规验证只读取已审核的基准。更换参考版本时，使用上游完整检出的原生单测构建目录。该目录应有 `unit_tests.make`、已编译的库和 `no_op_factory.o`。[辅助 Makefile](../../test/upstream/catalog.mk)复用上游构建参数，不依赖单测可执行文件。示例假设在仓库根目录运行，且 `RIVE_RUNTIME_DIR` 已设置为相同修订的完整检出。

```sh
npm run fixtures
node tools/record-catalog.mjs "$RIVE_RUNTIME_DIR/tests/unit_tests/out/debug"
diff -u test/upstream/native-catalog.json _build/reports/native-catalog.json
```

如有差异，逐项查看 `_build/reports/native-unit_tests.json` 和 `_build/reports/native-web_scripting.json`，确认版本、编译选项和预期变化。生成器不会覆盖已审核的基准。原生读取器不渲染帧，也不验证脚本执行结果。

构建目录由上游脚本生成。在检出的 `tests/unit_tests` 中，用上游 `test.sh` 的参数运行 `../../build/build_rive.sh debug --with_rive_tools --with_rive_audio=external --with_rive_scripting --no_ffp_contract -- <库>`，把 `debug` 换成 `nobuild` 可以只生成 makefile。`<库>` 是 `out/debug/unit_tests.make` 中 `LDDEPS` 列出的库。随后执行 `make -C out/debug -f unit_tests.make obj/default/unit_tests/no_op_factory.o`，不必编译单测可执行文件。

上游脚本找不到 premake 时会从源码引导。默认 SDK 落到 CommandLineTools 时，引导和录制中的链接都会因 `.tbd` 里的未知架构失败。把预编译的 `premake5` 放到 `build/dependencies/premake-core/bin/<标签>_release/`，标签取脚本的 `RIVE_PREMAKE_TAG`，并在录制前把 `SDKROOT` 设为 `xcrun --sdk macosx --show-sdk-path` 的输出。

## 上游单元测试

[检查脚本](../../tools/check-upstream-cpp.mjs)在固定版本上运行上游自己的 C++ 单元测试，确认参考实现是健康的，本实现引用的断言在这个版本上成立。它检查的是参考版本，不是播放器的验收门槛，`npm run verify` 不包含它。

```sh
npm run test:upstream-cpp
npm run test:upstream-cpp -- --keep
```

公开检出缺少内部仓库里的 `texture_compressor` 和 `rive_native`，上游的 `unit_tests` 目标因此编不出来，上游自己的公开 CI 也停在这里。脚本不修改上游文件，只在链接时去掉[附加 Makefile](../../test/upstream/subset.mk)列出的三个编译单元：纹理压缩写入器、它的测试和渲染器线程同步测试。[预期清单](../../test/upstream/cpp-test-expectations.json)记录跳过的单元和各平台允许失败的用例。跳过的测试文件不再包含私有头文件，或者出现清单之外的失败时，检查失败。允许失败的用例开始通过时，脚本提示更新清单。

脚本把固定版本的检出到 `_build/upstream-cpp`，按上游 `test.sh` 的参数编译，并下载校验过的预编译 premake。运行结束后删除构建目录，`--keep` 保留它以便再次运行。编译加运行约八分钟，占用 6 GB 磁盘。汇总写入 `_build/reports/cpp-tests.json`，并单独列出本仓库引用的上游测试文件。完整的 XML 报告在 `_build/reports/cpp-tests.xml`。

渲染器的 Metal 测试与显卡驱动相关。固定在 `8f65f912` 时，清单里的两个用例在一台 Apple M1 Max 上稳定失败，换一台机器可能不同。Linux 上的运行没有验证过。上游 CI 在 Ubuntu 上先安装 `build-essential clang libclang-rt-dev g++ llvm-dev uuid-dev libx11-dev libxrandr-dev libxinerama-dev libxcursor-dev libxi-dev freeglut3-dev zlib1g-dev`。

## 状态机覆盖

[尚不支持的状态机](../../test/upstream/unsupported-machines.json)按目录、文件、画板索引、状态机索引及原因逐条记录，索引从 0 开始。这份清单仅描述本实现的已知缺口。每项都要验证选择时返回错误。新增缺口、原因变化或清单过期都会导致检查失败。补齐一种交互时，先用原文件验证输入和画面变化，再删除对应条目。

## 验收范围

[模型监听器用例](../../test/viewmodel.test.mjs)把两个监听器绑定到同一触发器，交替写入其他属性并检查事件顺序。重绑后连续触发 5,000 次，检查队列满时留下的事件和下一步收到的第一个事件。[点击用例](../../test/upstream/global-bindings.mjs)按 `view_model_change_window_test.cpp` 在 `trigger_based_listeners.riv` 上连续按下、松开三次。每次按下前都把两处文字改为 `waiting`，确认父子画板确实再次响应。

[过渡触发器用例](../../test/upstream/global-bindings.mjs)按 `data_binding_test.cpp` 的 "State machine fire triggers" 在 `state_transition_fire_trigger.riv` 的 `main` 画板上推进八步，并补上上游三张图跳过的那次推进：触发计数当步变化，宿主当步取到 `exitEvent`，四行文字晚一步才更新。前三行跟在 VM 触发器的监听器之后，第四行跟在 child3 自己监听 `exitEvent` 之后。再用一次 3.25 秒的推进走完全部过渡，推进零秒后检查前两行。[事件测试](../../test/events.test.mjs)里时间线触发的嵌套触发器要求父画板的输入当步置位，它约束另一半：冒泡到父画板的事件当步送达，等待的只有发出方自己的监听器。

[组件触发器用例](../../test/upstream/component-triggers.mjs)在 `component_trigger_condition.riv` 上交替触发 Press 和 Release。每次切换后再推进一帧，检查先前的触发不会让状态跳回去。在 `custom_property_trigger.riv` 上比较动画回调、组件和模型的计数。先触发再重绑，可区分新触发和旧计数的回放。

[组件属性用例](../../test/upstream/component-properties.mjs)在 `component_based_conditions.riv` 上分别修改数字和布尔值，检查图形变换和后续条件。对照 `custom_property_enum.riv` 时先推进 0.016 秒，再按 0.048 秒取帧。另以 60 Hz 核对枚举值和动画名称，防止刚好跳过改变颜色的那一帧。

[循环边界测试](../../test/clip-clock.test.mjs)用同一条 120 帧的双倍速动画分别驱动独立时间线、单动画状态和嵌套动画。在 60 Hz 下，第 60 步还接近末帧，下一步才回绕，结束键与起始键各触发一次。改用 0.016 秒步长后检查第 125 步和第 126 步。另用[数值转换样本](../../test/upstream/to-number.mjs)和[图片布局的 7.2 副本](../../test/upstream/image-fit.mjs)观察同一计时差异对显示文字和像素边界的影响。

验证[跨片段计时](../../test/transition-clock.test.mjs)时，同步比较当前片段、图形位置和回调顺序。保留一次推进跨过两个短片段的用例，拆成多个小步可能掩盖时间丢失。还要在上一段已经停住后再触发过渡，确认等待期间没有积累下一段的播放时间。

[循环退出用例](../../test/transition-clock.test.mjs)让混合时长超过一轮动画。分别检查父模型的直接继承、两个局部模型各自改值和中途重绑，避免把时长更新统一延后一帧。

[绑定时长用例](../../test/upstream/bound-transitions.mjs)以 0.016 秒为步长，对比嵌套画板和列表的 86 帧画面。还要检查每个图标开始显现的帧号，只看终点无法区分同时出现和逐项出现。[反向过渡用例](../../test/transition-reversal.test.mjs)让两个方向中只有一个允许提前退出，检查所选动画和画面是否同时切换。

[动态时长](../../test/transition-duration.test.mjs)还要覆盖时长绑定本身使用转换器的情况。相同输入分别经过插值、先插值后乘倍数、先求和再插值。核对中间位置和反向切换后的画面，防止重复求值改变过渡速度。

[混合动画用例](../../test/blend-bindings.test.mjs)让两个图形共用转换规则，分别改变一维混合的位置和直接混合的权重。逐帧比较两个图形的世界坐标和画面，再用[条件用例](../../test/converter-time.test.mjs)检查只绑定一次的值，区分固定输入和固定插值时长。

[插值用例](../../test/upstream/interpolator.mjs)分别检查位置、颜色、文字和过渡条件。列表换序安排在两项相向移动时，再删除并补回其中一项，才能区分进度跟随原项和复用旧索引两种行为。[重入用例](../../test/upstream/transitions.mjs)在 160 帧内同时比较四个图形的世界坐标和整幅画面。这段输入止于上游解除绑定之前。

[全量扫描](../../tools/check-corpus.mjs)对每个有效画板分别运行默认选择、每条时间线和每个可用状态机。每次选择后读取初始画面，再推进 0 秒和 0.123 秒。默认选择和显式选择第一条时间线可能得到相同画面，报告中的 `frames` 统计取帧次数。脚本样本只验证载入与宿主取帧，文件内的脚本不会执行。

`_build/reports/corpus.json` 按文件保留状态和警告。没有首帧绘制命令可能源于空白画板、非视觉测试或功能缺失。若元数据摘要有差异，可[生成原生明细](#重新生成基准)后对比同目录下的 `native-*.json` 与 `moonbit-*.json`。

选择可用状态机时，扫描还会检查语义树的键唯一、父节点先于子节点、坐标有限且尺寸非负。节点是否完整、动作能否到达目标需要用[交互样本](../../test/upstream/semantic.mjs)单独验证。对照两套运行时时，先分别从节点列表中找到同一目标，再各自派发操作。两侧的节点编号不能互用。

扫描把每帧的时间线索引、帧号和倍率与播放层数核对，把输入值与状态机声明的输入数量核对。状态机推进 0.123 秒后再读取一次当前画面，检查读取焦点与语义信息前后的画面、语义树和事件队列是否一致。这次复读不计入 `frames`。

状态机每次取帧后，扫描会检查失焦的实例是否仍然暴露焦点框，以及有效焦点框的边界是否有限、有序。[焦点用例](../../test/upstream/focus.mjs)通过按键、点击和导航验证状态切换。对混有脚本的样本，分别验证普通输入的响应与脚本属性保持不变。

[数字转换用例](../../test/upstream/to-number.mjs)同时查看颜色属性、模型中的原始颜色和画面中的数字。用 `data_converter_to_number.riv` 从初始帧起每次推进 0.016 秒，检查透明度跨过 128 时数字的符号，以及 `1a1a` 和 `a1a1` 的不同结果。

[长度回写用例](../../test/upstream/shape-length.mjs)用 `text_follow_path_shape_length.riv` 的首个状态机和默认模型，先推进 0.1 秒，再推进十次 0.016 秒。比较三个形状的长度、文字宽度和公式截取的范围。[构造用例](../../test/shape-length.test.mjs)检查几何改写、透明图形、遮罩、布局和动画。测量列表轮廓时还会用[独立调用方](../../test/consumer_test.mbt)核对公开属性。

[公式用例](../../test/upstream/formula.mjs)分别核对 `data_binding_test.riv` 的输出文字、`text_follow_path_shape_length.riv` 的可用宽度和 `data_viz_demo.riv` 各项的数值与占比。改动公式解析时还应检查[字节流和分组用例](../../test/formula.test.mjs)，包括缺失的组成员和重复引用。

[字符串模板用例](../../test/upstream/string-template.mjs)在 `string_template.riv` 上分别改动消息、姓名和分数，从组件读取展开后的值。用[列表行用例](../../test/string-template.test.mjs)区分换序和复用。两者都能让同一路径指向不同的项，只有复用需要重新读取一次性参数。

[文字编辑对照](../../test/upstream/editing.mjs)向官方 Web 运行时和本实现发送同一串按键与已提交文本。每步对比接收结果、焦点和绑定值。另行检查光标、选区与遮蔽输出。这里验证的是编辑行为，字形测量、系统输入法和各浏览器的组合事件仍需单独检查。

扫描帧时也检查文字片段是否指向本帧内的有效样式，排版尺寸、字体轴和绘制参数是否为有限值。文字样式有自己的填充和描边，顶层绘制指令的画笔列表可以为空。

[滚动用例](../../test/upstream/scroll.mjs)区分滚轮位移、拖动、松手后的速度、吸附位置和点击区域。复核拖动速度时，原生参考程序应设置 `rive::File::deterministicMode = true`，把累计推进的秒数作为 `pointerMove` 的时间戳。使用机器耗时会使相同位移产生不同的初速度。像素对照另用相同的滚轮输入比较初始、移动后和停稳的画面。

[焦点滚动用例](../../test/upstream/reveal.mjs)同时读出焦点框、布局框和语义范围，比较滚动前、动画中和手动打断后的结果。[构造样本](../../test/reveal.test.mjs)区分直属子项与普通分组里的子项，并检查按图片自然尺寸计算的滚动范围。复现物理行为时核对文件中引用的物理对象。仅写入类型字段不会创建该对象。

[描边用例](../../test/upstream/paint.mjs)按 `nested_artboard_test.cpp` 的步骤播放 `nested_needs_advance.riv`，在 node 画板的第一个状态机上推进 0.1 秒，再逐步推进 120 次 0.016 秒。椭圆按两个方向缩放，线宽保持 8 个画板单位。[构造用例](../../test/stroke-space.test.mjs)检查虚线、修剪、渐变和多层变换。参考运行时的图形监听器按轮廓判断，项目的描边测试按画笔的可见宽度分别核对核心和 Canvas 的命中。

[羽化样本](../../test/upstream/feather.mjs)检查 `feather_render_test.riv` 的 button 2 画板在变形过程中的描边与内侧填充。在 `text_background_feather_test.riv` 上推进 0.032 秒，比较外侧填充、内侧填充和描边的蓝色通道。在 `text_feather_falloff.riv` 上分别检查两个对照行和逐渐消失的第三行。官方 Canvas 渲染器缺少 WebGL 2 时会跳过部分羽化画笔，空白参考帧不能用于像素验收。

[构造用例](../../test/feather.test.mjs)按直边两侧的透明度检查高斯衰减，另检查遮罩、偏移、嵌套、字形、命中和无滤镜时的回退。[核心用例](../../player/feather_wbtest.mbt)区分错误父级与未知坐标空间，并检查共享样式和输入框。需要核对原生行为时，先比较画笔参数、路径和裁切顺序。把原生绘制指令交给 Canvas 回放只能检查同一栅格器下的差异，GPU 输出仍需单独比较。

[矢量切片样本](../../test/upstream/node-slice.mjs)对照 `serialized_rendering_test.cpp` 的 `n_slice_triangle.riv`。三角形的右下角应从横坐标 173 移至 500，顶点仍在 (86.5, 16)。[构造用例](../../test/node-slice.test.mjs)同时检查路径与图形两种跟随目标、旋转曲线、布局控制的遮罩、零宽和反射。检查输入时区分可见区域与事件派发。固定版 C++ 的 `Shape::hitTestPoint` 在包围框内用半径 2 的区域检测，本库按单点和遮罩判断。

[图片绑定用例](../../test/upstream/image-binding.mjs)按上游 `data_binding_images_test.cpp` 的顺序检查文件内资源、清空、监听器复制、条件和子画板局部覆盖。上游动态加载外部 JPEG 的步骤改选文件中已有的图片，按该图的实际宽高核对变换。对照原生绘制命令时，应将图片原点换算到左上角。[混合资源测试](../../test/image-selection.test.mjs)用一项字体隔开两张不同尺寸的图片，检查绑定方向、像素、语义边界和点击。[核心用例](../../player/image_binding_wbtest.mbt)检查子画板写回与重复赋值。验证相同索引时使用原生的 `propertyValue(index)`。Web 端传入解码后的图片还会替换像素对象，可能触发额外的更新。遮罩外的点击按[图片命中规则](../reference/runtime.md#图片适配与切片)判断。

[图片适配用例](../../test/upstream/image-fit.mjs)先在第一个状态机上求值零秒，再推进 0.1 秒和 60 次 0.016 秒。用 `image_fit_alignment.riv` 和 `image_fit_alignment_2.riv` 对照原文件与只改次版本为 2 的副本。比较同一张图片的缩放和位置，并检查切片固定段的画板宽度。用[构造的布局](../../test/participant.test.mjs)核对两种尺寸来源的原点、指针和语义范围。

[图片切片用例](../../test/upstream/image-slice.mjs)在 `image_listener_targets.riv` 的第一个状态机上，每隔 5 像素按下、抬起并推进零秒，复位输入后再检查下一点。7.5 格式中，第四张图的 (305, 5) 能命中，(350, 50) 只显示背景且不响应。把同一文件副本的次版本改为 4，六列都应没有命中。

[嵌套网格用例](../../test/upstream/nested-mesh.mjs)按 `nested_mesh_pointer_test.cpp` 核对 `nested_mesh_pointers.riv` 的首个状态机。先额外推进零秒。在 (130, 100) 按下应命中 `Card` 的左侧，(110, 140) 落在网格外，(300, 100) 落在切片空洞内。在 (137.5, 450) 传入水平位移 −40，`TiledStrip` 的滚动偏移也应为 −40。固定版本的 Rive Web Canvas 在缺少离屏支持时会绘制未变形的子画板。此时用原生坐标、监听器和可见区域的像素核验网格。

重复图块的交界要在同一次手势内验证。按下 (89, 300)，依次移到横坐标 100、119、148，保持纵坐标 300。`Tiled` 中的 `Follower.x` 应接近 50、69、48。还要检查 `Exited`，只观察近似位置会漏掉共享边界上的悬停变化。[构造用例](../../test/nested-mesh.test.mjs)另外覆盖定位、父级遮罩、相邻画板复用和嵌套深度。

Node 的 Canvas 宿主没有官方网格绘制需要的 WebGL 2 环境。测试直接对照内嵌图片和[四象限 PNG](../../test/images.test.mjs)的颜色，另用[核心测试](../../player/image_slice_wbtest.mbt)检查动画、翻转和语义边界。手动比较参考渲染时，在支持 WebGL 2 的浏览器中用相同画板尺寸与时间步检查像素，区分纹理错位和斜边的抗锯齿差异。

[布局矩阵](../../test/upstream/participants.mjs)从同一 Git 修订读取 `layout/matrix/*.expect`，只取上游标为 `C` 的断言。先检查目标是否参与布局，再比较有直接依据的尺寸和文字变换。旋转后的图形外接框不能用来反推布局尺寸。`matrix_image.riv` 没有内嵌图片数据，图片适配的像素对照使用[测试构造的 PNG](../../test/participant.test.mjs)。

[换行测试](../../test/flex-measure.test.mjs)同时检查父容器、卡片和下一项的位置。只检查卡片可能漏掉父容器高度错误。真实文件用[筛选前后的语义节点](../../test/upstream/semantic.mjs)检查嵌套卡片所在的行。比较动画中的节点时，先对齐两边的零秒求值，再按相同步长推进。

[布局动画用例](../../test/upstream/layout-animation.mjs)从状态机的初始画面开始，以 0.016 秒为一步，记录中途改目标、换行和回弹时的位置与尺寸。一次推进相同总时长可能跳过中间的目标变化。[交互用例](../../test/layout-animation.test.mjs)在缩小过程中和结束后点击同一坐标，并比较焦点框与语义范围。

[列表用例](../../test/upstream/lists.mjs)观察上游 `list_artboard` 的颜色，检查同一批插入只触发一次过渡，越界操作不触发。另用[白盒测试](../../player/viewmodel_list_wbtest.mbt)检查循环引用、不同深度的共享子树、达到容量上限时的回滚和释放后的槽位复用。

[列表轮廓用例](../../test/upstream/list-path.mjs)在 `list_to_path.riv` 的首个状态机上复现 `data_binding_test.cpp` 的 `List to path`。插入和改写顶点后，依次推进 0 和 0.016 秒。旋转阶段每次增加 6 度，依次推进 0.01 和 0 秒，比较两侧控制点。[构造用例](../../test/list-path.test.mjs)还在移动顶点前后比较同一位置的像素和按下结果，检查共享实例、嵌套路径约束及容量限制。

[跨画板绑定](../../test/upstream/global-bindings.mjs)检查全局触发器、同一属性在不同实例中的覆盖、重绑后的默认值和按名称定位的监听器。用 `relative_data_binding.riv` 的第一个状态机推进 0.1 秒，核对文字、颜色和方块位置。修改父模型后推进零秒，清空文字可单独比较图形像素。[构造的名称表](../../test/name-binding.test.mjs)把数字索引和名称路径指向不同属性，检测表损坏时的误绑定。混合文件只测试普通画板和脚本诊断。

核对 `bidirectional_stateful_property.riv` 时，在原生参考程序的每次按下和抬起后分别推进零秒。先比较父模型的数值和画面上的文字，再推进 0.1 秒。合并这两步会漏掉动画起点。[多层写回用例](../../test/nested-writeback.test.mjs)还检查定位时间和父级改值后，再次按下同一子按钮会不会把旧值写回。

[动态画板用例](../../test/upstream/artboard-swap.mjs)按 `component_test.cpp` 的顺序更换 `stateful_artboard_swap.riv` 中的按钮，对比文字、矩形宽度和点击结果。用 `stateful_source_switch.riv` 核对 73 帧文字和宽度。切到另一种模型后再改父级标签，新标签应在切回时出现。[点击用例](../../test/artboard-swap.test.mjs)只改变子模型，区分宿主保留的局部实例和重新创建的默认实例。[嵌套测试](../../player/nested_swap_wbtest.mbt)还检查未抬起的指针、语义键、重绑、递归引用和实例上限。

[行画板用例](../../test/upstream/rows.mjs)检查行布局、默认状态机、画板映射、重排、重绑及按下与抬起之间的行替换。要区分模型和行的身份，可以让两行指向同一个模型，只悬停其中一行再交换位置。另用[行输入测试](../../test/list-input.test.mjs)检查滚动、重排和替换后的焦点、手柄与文字路由。

[行尺寸和路径用例](../../test/upstream/overrides.mjs)比较动画中的行尺寸、原点、方向和指针响应。[尺寸组合](../../test/list-size.test.mjs)和无文字的路径动画还比较像素。核对原生绘制时，用 `listTransform()` 乘以 `listItemTransforms()` 中对应行的矩阵。`worldTransformForArtboard()` 会省略行的切线旋转。带文字的行使用估算字宽，位置一致仍可能出现行宽和字形差异。

[虚拟列表用例](../../test/upstream/windows.mjs)同时检查挂载范围、滚动、焦点和行回收时的离开事件。复现嵌套导航要记录每两次按键之间的推进次数和时长。连续按键与等滚动结束后再按键会经过不同的挂载状态。循环列表的行大小相同时，还要检查标签，防止只对上间距却选错行。[路径组合](../../test/virtual-path.test.mjs)分别检查普通列表和虚拟列表的定位。

[按下事件测试](../../test/events.test.mjs)让父子监听器写入同一个输入值。交换声明顺序后，捕获阶段仍应先执行父级，普通阶段的写入仍应最后生效。

[拖动测试](../../test/upstream/drag.mjs)用 `drag_event.riv` 先点击子画板，再拖动父级，最后点击移动后的子画板。检查每次抬起后的绑定值，避免只比较位移而漏掉误触的点击。验证副键时使用播放器的接口，浏览器预览只接收主键。

[手柄用例](../../test/upstream/gamepad.mjs)向官方 Web 运行时和本实现提交同一批有效记录，比较设备状态与转换后的绑定值。错误批次只验证本实现的整批拒绝行为。上游解析器可能已经投递损坏记录之前的事件。测试使用合成的协议字节，无需连接实体手柄。

[画板摇杆用例](../../test/upstream/joystick.mjs)检查反向轴、嵌套重映射和关键帧绑定。核对首帧时要让两边都先求值零秒。`select` 已经执行这一步，随后调用 `picture(0.016)` 会推进动画。跟踪错位的绑定时可先用[来源索引测试](../../animation_key_sources_test.mbt)核对排序，再用[播放器测试](../../test/keyframe-bind.test.mjs)观察端点和中间帧。

[重映射用例](../../test/upstream/remap.mjs)按上游 `nested_remap_time_lag_test.cpp` 的顺序核对 `nested_remap_time_lag.riv`。选中 `half_mix_remap` 的第一个状态机，把 `t` 设为 1，只写一次。连续推进三次，每步 1/60 秒，`leaf` 中的 `dot.x` 应依次为 0、50、75。不要在写入后额外推进零秒，那会消耗一个求值步骤。

[固定像素对照](../../tools/check-upstream.mjs)检查每帧 RGBA 通道的平均绝对误差，以及任一通道差值超过 8 的像素比例。[参考画面](../../test/reference.mjs)必须有可见像素。输出里的 `files` 包含只比较元数据的文件，`comparedFiles` 只统计实际比较过像素的文件。[行为用例](../../test/official.test.mjs)另有几何、事件、文本和局部像素断言，单独报告。

比较[填充和描边文字](../../test/upstream/text.mjs)时，给 `compare` 传入 `embeddedFonts: true`。Node 没有浏览器的字体注册表，漏掉这一步会用系统字体绘制。用例要求内嵌字体全部注册成功，并在对照结束后释放本次注册的字体。即使字体相同，Canvas 绘制的字形边缘也可能和官方轮廓不同。

[垂直裁切对照](../../test/upstream/text-trim.mjs)以 `text_vertical_trim_test.riv` 的原生布局框为准，首帧推进 0.1 秒，随后每次推进 0.16 秒。检查首行、显式换行、另一种字体和相邻框的位移，再对照官方画面。[字体表测试](../../player/font_metrics_wbtest.mbt)单独覆盖字偶间距、复合字形、损坏记录与回退。

核对 `fit_font_size_test.riv` 时，选第一个状态机并绑定默认模型。先推进 0.1 秒，此后每触发一次 `trigger` 再推进 0.1 秒。[字号对照](../../test/upstream/text.mjs)会经过文字变长、容器变矮和溢出方式改变的画面。若只有长词换行位置不符，先核对测量和绘制时光学尺寸轴 `opsz` 是否相同。

[文字范围测试](../../test/upstream/text-modifier.mjs)连续检查透明度和描边位移。像素比较之外，用同一帧去掉文字后的画面作为底图，确认完全透明时没有残影。核对 `modifier_to_run.riv` 要把折行处隐藏的空格计入字符索引。[构造用例](../../test/text-modifier.test.mjs)另查组合字符、范围叠加、变换中心和超限回退。

[可变字体用例](../../test/upstream/text-modifier.mjs)按 `text_test.cpp` 比较 `text_variation_modifier_hug.riv` 的两种字宽。只在内存副本上把 `wdth` 目标从 100 改成 200，检查文字右边缘移动而容器宽度不变。按 `text_fit_modifier_test.cpp` 把首个画板上的文字换成 `WWWW` 并关闭换行，再检查 `searched`、`lines` 和 `authored` 三个画板。逐行范围会随候选字号变化，单独核对最终字号能发现错误地复用范围的问题。[构造用例](../../test/text-variation.test.mjs)另查同一单词内切换轴时两段首尾相接、变宽后的换行与省略号、折行后的字符编号、超限后整体回到原样式，以及没有 `fontVariationSettings` 的 Canvas 借本实例的 `FontFace` 设置轴并在结束时复原。

[沿路径文字用例](../../test/upstream/text-modifier.mjs)与长度回写使用同一组 11 帧。按四个区域[双向核对白色文字的位置](../../test/text-ink.mjs)，每个方向至少 99% 的文字像素在另一帧的两像素范围内有对应点。该检查允许字体抗锯齿差异，整帧色差仍由[对照程序](../../test/reference.mjs)独立计算。[构造用例](../../test/text-follow-path.test.mjs)使用同一份内嵌字体，区分竖排、自动折行、新段落、省略号、闭合路径和动态列表。检查预览时，可在 `text_follow_path_shape_length.riv` 中调整 `start3`，观察第三条曲线上的文字范围，再复原模型。

[跨画板文字用例](../../test/upstream/global-text.mjs)同时检查两个播放器的字号、颜色、列表重排与嵌套卡片的悬停。用 `text_style_global_binding.riv` 手动复查预览时，暂停后将数据绑定中的 `style` 依次改成 Body、Plain、清空。字号应先缩小、保持不变、再恢复。最后点击复原，确认选择回到 Heading。

[标题布局对照](../../test/upstream/text-hug.mjs)用 `fit_font_size_hug_test.riv` 同时检查绘制字号、文字布局框和下方色条的位置。在内存中分别调整文件次版本、关闭随字号调整尺寸的选项、启用上下裁切，核对相同字号下容器保留的高度。将长标题换成短词再换回去，可以发现错误复用了上一次的布局尺寸。

[文字背景与装饰](../../test/upstream/text-adornment.mjs)除了比较整幅图，还分别检查每条基线上下的颜色。小字号下漏画一条线对全帧平均误差影响很小。修改背景轮廓时，用[相邻行与孔洞测试](../../test/text-adornment.test.mjs)核对合并和绕向，再把三行文字改成一行，确认原位置没有残余颜色。

[外部调用方](../../tools/check-consumer.mjs)在临时工作区建立独立模块，把[根 README](../../README.md#在-moonbit-中使用) 和[宿主输入指南](../guides/host-input.md)复制为 `.mbt.md` 文件，编译标为 `mbt check` 的代码块。[调用方测试](../../test/consumer_test.mbt)直接调用示例里的 `tune` 和 `scroll_canvas`，还会检查嵌套布局、语义动作、键盘和手柄输入、列表编辑、IK 端点和损坏文件。测试结束后删除临时模块和注入的输入。

## 两个宿主后端

[JS 宿主](../../web/runtime.mjs)默认先尝试 Wasm-GC 桥接，编译或实例化失败时回退到 JS；`RIVE_BACKEND=js|wasm-gc|auto` 和页面的 `?backend=` 可以指定。显式指定 `wasm-gc` 而引擎不支持时会报错。[宿主测试脚本](../../tools/test-host.mjs)用独立的[能力探针](../../tools/host-capabilities.mjs)检查 GC 类型、字符串内置函数和导入常量。具备这三项能力时，两种桥接分别运行全部宿主测试并核对数量。缺少能力时运行 JS 套件，单列 Wasm-GC 跳过原因。CI 使用 Node 26。

[后端对照测试](../../test/backends.test.mjs)检查选择与回退、显式后端报错、打包产物内联 Wasm-GC 模块且不含第三方 JS、句柄释放后的安全结果，并在[固定对照文件](../../test/upstream-hashes.json)上逐项比较两个接口的 `describeRive`、多个时刻的 `frameRive`、`eventsRive`、`semanticNodesRive`、资源字节和字体字节。字符串和字节必须完全相同；数值容许 1e-9 的相对误差，因为两个后端的数学函数末位可能不同。语料对照在两个后端上各运行一次：

```sh
RIVE_BACKEND=js node tools/check-corpus.mjs
RIVE_BACKEND=wasm-gc node tools/check-corpus.mjs
```

两次都得到 647 份文件、646 份载入，画板、时间线、状态机和取帧统计相同（`unit_tests` 550 份、`web_scripting` 97 份）。

[导入计时脚本](../../tools/measure-import.mjs)在独立进程中各运行五轮，每轮前执行 GC，Wasm-GC 每导入一份文件后释放句柄。Node v26.13.1，647 份文件（646 份载入，172.2 MiB）：JS 中位数 725 ms（764、736、722、725、725），Wasm-GC 中位数 202 ms（201、206、201、202、203），比值 0.278，低于三分之一的要求。打包后 `index.html` 为 2,784,228 字节，比原 JS 构建 1,424,880 字节多出 1,359,348 字节（约 1.30 MiB），Wasm-GC 模块本身 1,013,208 字节。

浏览器检查覆盖三个引擎。Google Chrome 159.0.8154.112 无头模式从 `file://` 打开 `index.html`：默认和 `?backend=wasm-gc` 都编译 Wasm-GC 模块，`?backend=js` 不编译；五个示例都能切换并绘出画面，骨骼按钮切换有效，`text_input_tray.riv` 拖入后能点击画布聚焦输入框并插入文字，无控制台错误。Mozilla Firefox 126.0.1 不支持 JavaScript 字符串内置函数：`WebAssembly.compile` 忽略选项后实例化报 `import object field '_' is not an Object`，页面自动回退到 JS；五个示例和拖入的 `text_input_tray.riv` 都能绘出画面，骨骼按钮切换有效，没有提示错误。Safari 27.2 的 JavaScriptCore 支持 Wasm-GC 与 JavaScript 字符串内置函数：直接调用 `jsc` 编译并实例化本项目的 Wasm-GC 模块成功，`reserveRive(4)` 返回 65536；Safari 的远程自动化未开启，五个示例、骨骼叠层和输入框没有在 Safari 窗口中重复检查，窗口检查跟踪见 [#1](https://github.com/PerfectPan/rive.mbt/issues/1)。因此离线包继续保留 JS 构建作为回退。

本机实测 Node 20.11.0 缺少 GC 类型，Node 22.14.0 支持 GC 类型但无法解析字符串导入。两者均自动选择 JS，显式指定 Wasm-GC 会失败。Node 24.18.0 和 26.13.1 均通过能力探针。损坏文件提示和羽化提示沿用[离线预览](#离线预览)的手动清单。

### 帧数据往返

在 Node v26.13.1 上对五个示例和 23 份固定对照文件（默认画板与首个可用模式）各用两个后端推进 120 帧：Wasm-GC 的 `frameRive` 平均 0.255 ms、宿主 `JSON.parse` 平均 0.058 ms；JS 后端为 0.310 ms 和 0.087 ms；平均每帧 JSON 15.9 KiB。最重的 `koi.riv` 有 310 条绘制指令、约 213 KiB JSON，Wasm-GC 为 `frameRive` 3.443 ms 加上解析 0.701 ms 等于 4.144 ms（解析占 16.9%），JS 为 4.169 ms 加上 1.059 ms 等于 5.228 ms（解析占 20.3%）；`radio.riv` 分别为 1.696 ms 和 1.950 ms，其余示例不超过 0.813 ms 和 0.958 ms。按 60 帧的 16.7 ms 预算，最重示例的 JSON 往返约占 25%（JS 约 31%），暂不需要另写二进制帧格式计划；若以后增加绘制项数量或提高目标帧率，再按同一口径复测。后续跟踪见 [#2](https://github.com/PerfectPan/rive.mbt/issues/2)。

## 离线预览

[离线构建](../../tools/build.mjs)会检查模板中的样式、脚本和许可声明插入位置，拒绝把第三方 JS 依赖打进预览。[宿主测试](../../test/upstream/preview-input.mjs)把按键、文字和语义操作送到真实播放器。[面板测试](../../test/semantic-panel.test.mjs)用简化的 DOM 检查按钮更新和切换后的失效行为。实际浏览器产生的事件顺序仍需手动检查。

打开新构建的 `index.html`，在浏览器中只将测试标签页设为离线。报告实际使用的浏览器、操作和未覆盖的平台。

1. 播放示例，暂停后拖动进度条，编辑绑定并核对画面。拖入损坏的 `solar-system.riv`，确认提示出现且原画面仍能继续播放。
2. 用 `text_input_tray.riv` 检查进入和离开画布、粘贴、组合文字和退格。暂停时通过 Tab 进入输入框，确认空格只插入文字。切到普通表单后，输入不能传回画板。
3. 用 `semantic/tabtest.riv` 在侧栏选择 Parent 和 Child。检查选中项、按钮焦点和 `enumProperty`，然后切换画板或文件，确认旧操作消失。
4. 用 `feather_render_test.riv` 检查按钮从收缩到展开时的边缘，切换到另一个画板再切回。用 `text_background_feather_test.riv` 检查三行背景。缺少 Canvas 滤镜支持时核对提示，换到不含羽化的示例后提示应消失。

## 处理回归

先在固定版本上复现失败，保留原文件名、画板、输入顺序和时间步。对照失败时先确认两侧使用相同的绑定实例和时钟。初始画板空白可能是正常结果，测试运动中的图形时还需确认它没有被前景遮挡。

修复后用相同输入重跑，检查相邻的错误引用、边界值和可见状态。不要为单个样例修改像素容差。若已推送的变更必须回退，使用单独的回退提交，在干净检出中重新运行 `npm run verify`。

## 交互工作台与独立模块

完整验证构建普通预览与独立的 Rive Lab。两个 HTML 的依赖边界不同。[普通预览检查](../../test/backends.test.mjs)要求自带模块、无第三方脚本。[工作台](../../tools/build-lab.mjs)内嵌官方 Web SDK，按用户选择初始化。浏览器和 CLI 生成的记录共用 [schema](../../lab/trace.mjs)。构建不会将上游样本打包进页面。

### 回放的证据

- [跨后端记录](../../test/lab-replay.test.mjs)验证中途改动、同名目标、已消失的节点键、无语义树的输入框和重复数值转换。事件在输入后立即检查，防止后续零时间步清掉证据。把一个同名节点换到另一个父级，不得保留原来的缩减结论。
- [探索与时序](../../test/lab-explore.test.mjs)分别以控件操作和指针点击访问山湖天色的三种状态。脉冲信标的每个时间点都从新实例推进，两个运行时使用同一坐标。回归测试检查指针与语义路径的区别以及同版本对照，不要求某个引擎一直存在差异。
- [可访问操作](../../test/lab-controls.test.mjs)和[复现页](../../test/lab-report.test.mjs)检查禁用状态、控件复用、时间预算、按键、坐标换算、画面差异阈值和记录封装。CLI 用[独立子进程](../../test/lab-cli.test.mjs)检查 JSONL、文件写入、错误退出、分支和保存后重放。
- [指针升级检查](../../test/upgrade-pointer.test.mjs)用故意忽略指针的对照实例校准探测器。[布局检查](../../test/layout-diff.test.mjs)使用只改变一个字段的副本，覆盖多页候选、空白帧、不稳定输出和不完整资源。复验旧版 SDK 的方法见[升级指南](../guides/sdk-upgrade.md)，不要求 CI 下载历史 SDK。
- [记录灵敏度与像素定位](../../test/lab-cli-sensitivity.test.mjs)检查阈值改动只落在内存副本、结果区分和受限计数、`--discover` 只保存绑定原素材的新记录，以及 `diff --pixels` 的变化像素数、最大通道差和包围矩形。
- [命中边缘采样](../../test/lab-hit-edges.test.mjs)检查选项仅作用于 `diff`、`reach` 和 `coverage`，变换后轮廓、两份素材候选合并、跳过计数和候选上限截断，固定 `click_event.riv` 上网格对照与边缘见证的保存、重放和摘要校验，以及深度 0、缺少指针能力或无可用轮廓时的结果。

手动验证时，从本地直接打开 `_build/lab/index.html`。切换 Dawn、Day 和 Night，比较直接点击、Tab 后按 Enter 和空格。切换到官方和 AOT 后应保持选中项。回退到一半改动，确认能恢复原分支。再试导入 CLI 保存的记录、保存复现页、关闭并重新打开该页、下载独立模块和控件页。对不支持的文件选择 AOT 后检查原画面和操作记录还在。浏览器的文件下载、真实键盘焦点、字体和高分屏显示不能只靠 Node 测试验证。

### 终端绑定与 PTY 检查

自动检查分三层。[网格测试](../../tui/grid_test.mbt)在 JS、Wasm-GC 和 Native 上用 `moon test` 运行，也可用 `npm run test:native` 或 `node tools/test-native.mjs tui` 单独跑 Native。[终端绑定与 `--once` 测试](../../test/lab-terminal.test.mjs)检查终端行、点击坐标与留白、记录上限、切换失败保留原会话和 `--once` 输出。[CLI 行为测试](../../test/lab-cli-behavior.test.mjs)检查搜索命令的帮助、保存、退出码、像素哈希、`--once` 和非 TTY 报错。`npm run test:consumer` 在独立模块的三个目标上导入 `PerfectPan/rive/tui`。

[POSIX 冒烟脚本](../../test/terminal_pty.py)由 `npm run verify` 在 `test:host` 后以 `python3` 运行，需要 Python 3.9 或更高版本。它分别以 `--runtime official` 启动 `@gate` 和 `@pulse` 的伪终端 TUI，检查原始模式、备用屏幕和光标隐藏。`@gate` 发送实际输入后按 `B` 切到 AOT，`@pulse` 按 `B` 时报告无法切换并保留官方运行时，下一次 `B` 切到 `moonbit`。两次退出后都检查终端恢复。非 POSIX 平台打印跳过信息。其他窗口调整、标签清洗和窄终端场景不在该脚本中，只在 macOS 上手动检查过，Windows 未验证。

### 覆盖范围

[矢量测试](../../test/aot.test.mjs)尝试编译全部 647 份固定资产。默认选板与模式下，只有受支持子集可编译，其余明确拒绝。成功的文件必须有对应的渲染用例。这个集合有大量专测字体、脚本、嵌套和布局的文件，比例不能代表用户项目；编译失败也不表示普通播放器无法打开文件。

像素口径：AOT 与原播放器逐像素相等（`equalFrame`），官方 Canvas 按项目误差阈值（`assertStrictPixels`）比较，不要求逐像素相等。下面区分仓库自动用例和本地补充验证；本地探针不计入仓库自动测试。

**矢量与关键帧。** 合成画板覆盖颜色和数值曲线、保持、循环、边界与插值器/根样式对象槽对齐；真实样本的取帧对齐上游 `cubic_value_test.cpp` 的 11、15 帧和 `elastic_easing_test.cpp` 的 7、14 帧，并覆盖非首个画板及静态、时间线、状态机模式。普通矢量画板接受本板、位于动画记录之前且只声明父级与边距、内边距、间隙单位（默认或 points）的根布局样式；驱动布局、孤立或引用错位的样式在整份文件的所有画板上拒绝，枚举控件的样式独立校验。`CubicInterpolatorComponent`、脚本插值器及含范围外监听或命中语义的文件仍明确拒绝。

**嵌套画板。** 仓库自动用例覆盖三份真实文件（含 koi 三块板）、合成双实例的旋转、透明度、循环模式、画板裁切、显式静态下的子时间线、同子板不同速度相位、独立播放器实例，以及环、越界引用、多动画、非法混合/属性键控、未选中画板和深度/实例/绘制/姿态槽/顶点预算（含 40 个嵌套引用共享 36 个矩形、每形状三个属性、共 4,320 姿态槽与 1,440 绘制的姿态槽回归）。本地补充验证还检查了镜像、多级嵌套、更多动态/静态组合与长跑时钟，这些探针不列为仓库自动用例。

**骨骼蒙皮。** 仓库自动用例覆盖 koi 主画板的 machine 0、clip 0、静态与两张子板的 clip 0、静态共七种选择，断言与原播放器逐像素相等并与官方 Canvas 满足项目误差阈值；同时检查独立播放器实例、孤立目录加载，以及合成独立骨链、父组变换、骨骼旋转与根骨纵坐标 Y 关键帧（可键控的位置属性只有根骨 Y）、带高位字节的四路权重、顶点与入/出控制点的不同权重、形状变换抵消、渐变与多次绘制引用、静态折叠。负例拒绝普通 Weight、IK、坏父级、分支、环、奇异皮肤/绑定矩阵、坏索引、多权重/多皮肤、未绑定顶点、不支持的蒙皮形状或子级、非键控属性、未选中画板上的坏骨骼数据，以及 128 骨、16 链长和 64 Tendon 上限。本地补充验证还检查了 19 组曲线骨架、48 组非法输入、koi 七种模式 101 帧双后端、60fps 长跑 937 帧，并独立运行 `tools/measure-aot.mjs` 验证 20 个关键像素；这些本地探针不作为仓库自动用例。

[枚举选项卡测试](../../test/aot-tabs.test.mjs)用原始文件、独立双选变体和山湖画板检验语义动作、指针、绑定、图层时钟和像素。测试还拒绝动态命中区域、错误的选中位和不完整的绑定。另在仅有产物的临时目录加载编译模块并触发点击，以防不小心引入源文件或运行时依赖。

[具名点击用例](../../test/aot-click.test.mjs)在固定 `click_event.riv` 上对照官方 Web SDK，检查分组子项、重叠和跨子项的按下与松开，外部、间隙、按键不一致、非主按钮和退出的拒绝，并在边界点区分 MoonBit 的描边命中与官方及编译模块的只按轮廓命中。还检查事件在读取和绘制后保留、推进和写入后的清空、实例隔离、异常输入和释放，以及独立事件名、变换后的分组和缺失或不合规目标、非点击监听、退化几何和路径段上限的拒绝。

### 体积与绘制对照

```sh
npm run build
node tools/measure-aot.mjs
lite_dir=$(mktemp -d)
(
  cd "$lite_dir" &&
  archive=$(npm pack --silent --ignore-scripts @rive-app/canvas-advanced-lite@2.59.0) &&
  tar -xzf "$archive"
)
node tools/measure-aot.mjs --lite "$lite_dir/package" --timings
```

[测量工具](../../tools/measure-aot.mjs)在 Node 26.13.1 上逐个资源使用 gzip 级别 9。SDK 方案只计一次官方包的 JS 和主 Wasm，再加每份原文件；独立模块分别携带各自所需的绘制、交互逻辑和许可声明。不计应用宿主、备用 Wasm 或用于调试的工作台。下表单位为字节。

| 资源 | 原始文件压缩后 | 独立模块压缩后 |
| --- | ---: | ---: |
| signal | 596 | 4,877 |
| airship | 7,538 | 15,431 |
| radio | 4,983 | 12,699 |
| orbit | 2,276 | 5,921 |
| koi | 34,686 | 57,456 |
| 五个资源合计 | 50,079 | 96,384 |

前四个模块小计 38,928 字节；koi 模块未压缩为 179,390 字节。五份原文件和共享 SDK 合计，Canvas Advanced Lite 2.59.0 为 453,838 字节，Canvas Advanced 2.59.0 为 1,117,196 字节。已缓存 SDK 时只需额外发送对应的 `.riv` 原文件；不要据此宣称普遍更快，也不要用未缓存的对照估算已加载 SDK 的页面收益。

两种 SDK 与编译模块在 960 × 600 画布上，20 个关键像素检查均满足预期。开关的四帧完全相同。其余样本的抗锯齿等差异保留在逐帧结果中。`--timings` 只测模块和 SDK 已初始化、文件已解析后，创建独立实例至首次绘制并读回一个像素的耗时。预热三轮再取十一轮中位数，不含下载、导入和释放。这里没有测量移动设备冷启动。koi 的 6 个探针按逐步推进的毫秒值依次推进，覆盖初始、非关键帧和主板循环边界。
