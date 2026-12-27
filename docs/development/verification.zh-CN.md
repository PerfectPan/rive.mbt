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
