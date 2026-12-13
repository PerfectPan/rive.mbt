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
