# 兼容性验证

在仓库根目录执行 `npm ci --ignore-scripts` 和 `npm run verify`。需要 Git、Node.js、MoonBit 和本地 C 编译器。首次运行会获取[上游项目](https://github.com/rive-app/rive-runtime)，后续使用同一份检出。构建离线页面仅需 `npm run build`，不需要下载测试文件。

## 上游版本与素材

[快照加载器](../../test/upstream/snapshot.mjs)优先使用 `RIVE_RUNTIME_DIR`，其次是已初始化的 `vendor/rive-runtime` 子模块，最后是按提交号隔离的用户缓存。[获取脚本](../../tools/prepare-upstream.mjs)只创建新的缓存目录，不重置现有检出。要启用子模块，运行

```sh
git submodule update --init --depth 1 vendor/rive-runtime
```

测试验证 Git 提交、`tests` 目录树和每个输入的 Git blob。升级上游时，同步更新子模块指针、快照版本、[类型字典生成器](../../tools/generate_schema.py)和参考结果。不要把下载的文件加入父仓库。

## 原生导入基准

[原生读取器](../../test/upstream/catalog.cpp)调用固定版本的 `rive::File::import` 和 `NoOpFactory`，记录所有输入的导入结果。有效文件按原序保留画板名称、单精度宽高、时间线名称和状态机名称。静态画板缺省时，官方会补一个 `Auto Generated State Machine`。MoonBit 对外保留文件中实际声明的列表，比较时单独处理这个差异。

[基准文件](../../test/upstream/native-catalog.json)仅包含上游提交、应当被拒绝的文件名和每组记录的 SHA-256。官方 [file_test.cpp](https://github.com/rive-app/rive-runtime/blob/d3a30b84d72cb40da768504f835a9514f287bc18/tests/unit_tests/runtime/file_test.cpp)要求把含非法混合模式的 `solar-system.riv` 判定为损坏。

| 上游目录 | 有效文件 | 损坏文件 | 画板 | 时间线 | 显式状态机 | 自动生成 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `tests/unit_tests/assets` | 546 | 1 | 1,980 | 2,535 | 1,082 | 865 |
| `tests/web_scripting` | 94 | 0 | 94 | 1 | 94 | 0 |

### 重新生成基准

常规验证只读取已审核的基准。更换参考版本时，使用上游完整检出的原生单测构建目录。该目录应有 `unit_tests.make`、已编译的库和 `no_op_factory.o`。[辅助 Makefile](../../test/upstream/catalog.mk)复用上游构建参数，不依赖单测可执行文件。示例假设在仓库根目录运行，且 `RIVE_RUNTIME_DIR` 已设置为相同修订的完整检出。

```sh
npm run fixtures
node tools/record-catalog.mjs "$RIVE_RUNTIME_DIR/tests/unit_tests/out/debug"
diff -u test/upstream/native-catalog.json _build/reports/native-catalog.json
```

如有差异，逐项查看 `_build/reports/native-unit_tests.json` 和 `_build/reports/native-web_scripting.json`，确认版本、编译选项和预期变化。生成器不会覆盖已审核的基准。原生读取器不渲染帧，也不验证脚本执行结果。

## 状态机覆盖

[尚不支持的状态机](../../test/upstream/unsupported-machines.json)按目录、文件、画板索引、状态机索引及原因逐条记录，索引从 0 开始。这份清单仅描述本实现的已知缺口。每项都要验证选择时返回错误。新增缺口、原因变化或清单过期都会导致检查失败。补齐一种交互时，先用原文件验证输入和画面变化，再删除对应条目。

## 验收范围

- `npm test` 检查固定输入和参考端，运行 JS 目标的 MoonBit 测试、离线构建和 Node 集成测试。[行为用例](../../test/official.test.mjs)按上游断言检查时钟、骨骼、事件、绘制、布局和数据绑定。修改行为时先复现失败，再验证修复及相邻的无效输入。
- `npm run test:corpus` 逐个核对导入结果，比较整个目录的元数据摘要。它为每个有效画板测试默认选择、每条时间线和每个可用状态机，分别检查初始读取、推进 0 秒与推进 0.123 秒。画板有时间线时，默认选择和显式选第一条时间线可能得到同一画面。帧数统计取帧次数。暂不支持的状态机会单独计数，并验证选择它们会返回错误。文件中的脚本不执行。
- `npm run test:upstream` 对照[官方 Canvas 和测试场景](../../tools/check-upstream.mjs)。检查每个样本帧的 RGBA 通道平均绝对误差，以及任一通道差值超过 8 的像素比例。测试要求参考画面有可见像素。几何、事件或文本断言通过不能代替图像对照。
- `npm run test:consumer` 在临时目录创建一个独立的 MoonBit 模块，使用 `moon.work` 引用当前检出。它在三种后端通过公开接口运行[调用方测试](../../test/consumer_test.mbt)，覆盖真实指针坐标、嵌套布局、混合权重、IK 端点及损坏文件。外部输入只注入临时目录，退出时删除。
- `npm run verify` 组合上述检查并增加格式、Wasm-GC 和 Native 测试。浏览器交互仍需在构建后的 `index.html` 中验证。

`_build/reports/corpus.json` 记录每份文件的状态和警告。没有首帧绘制命令可能源于空白画板、非视觉测试或功能缺失。排查元数据差异时，对比同目录下的 `native-*.json` 与 `moonbit-*.json`。

## 处理回归

先在固定版本上复现失败，保留原文件名、画板、输入顺序和时间步。对照失败时先确认两侧使用相同的绑定实例和时钟。初始画板空白可能是正常结果，测试运动中的图形时还需确认它没有被前景遮挡。

修复后用相同输入重跑，检查相邻的错误引用、边界值和可见状态。不要为单个样例修改像素容差。若已推送的变更必须回退，使用单独的回退提交，在干净检出中重新运行 `npm run verify`。
