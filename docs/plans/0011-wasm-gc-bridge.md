# 离线预览改用 Wasm-GC 桥接

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-19
- Issue / PR: none

## 1. 背景和目标

### 1.1 现状和约束

[桥接层](../../bridge/exports.mbt)本身没有 JS 专有代码，只是[包配置](../../bridge/moon.pkg)写死了 `supported_targets: "js"`，离线页面因此只打包 JS 构建。同一份源码的三种构建导入 647 份固定样本（172 MiB，Node 26，中位数）：JS 809 ms，Wasm-GC 143 ms，官方 `rive.wasm` 276 ms。发布的是最慢的一个。

在固定编译器 `1.0.0-rc2+ca74ebe6d` 上实测，Wasm-GC 的导出边界有四条约束。

- `String`、`Bytes` 和结构体可以编进导出函数，但从 JS 调用会报 `type incompatibility when transforming from/to JS`。`Int32`、`UInt32`、`Double` 可以直接传，`Bool` 结果到 JS 是 `0` 或 `1`。
- 链接选项 `use-js-builtin-string` 让 `String` 成为 JS 字符串。宿主必须用异步的 `WebAssembly.compile(bytes, { builtins: ["js-string"], importedStringConstants: "_" })`；同步的 `new WebAssembly.Module` 不接收编译选项，实例化时要求宿主提供 `_` 模块。桥接层用到其中 6 个内置函数：`charCodeAt`、`concat`、`equals`、`fromCharCodeArray`、`fromCodePoint`、`length`。
- 链接选项 `export-memory-name` 导出模块的线性内存。10 MiB 经内存进出是 0.2 + 6.0 ms 和 12.7 + 2.6 ms；编成 latin1 字符串是 46.6 + 30.9 ms；按字逐个调用导出函数是 7.6 ms，且没有批量读出的办法。
- 现有桥接层不改动即可编出 1,010,346 字节的模块。JS 构建 3,969,036 字节，当前 `index.html` 1,424,880 字节。

用 JS 补丁代替引擎内置函数可以同步启动，但生成 20,000 个对象的 JSON 字符串要 5.52 ms，引擎内置函数是 0.77 ms。

### 1.2 问题

核心已经能在三个后端运行，但 Web 上只交付 JS 构建，解析速度的优势没有落到产品上。Wasm-GC 后端缺少一份能从 JS 调用的桥接接口。

### 1.3 目标和验收

1. 浏览器支持 Wasm-GC 和 JS 字符串内置函数时，离线页面运行 Wasm-GC 构建；不支持时回退到 JS 桥接。选择自动进行，也可以指定。
2. 两个后端的宿主行为一致：全部宿主测试在两个后端上通过且数量相同，语料对照在两个后端上结果相同，固定对照文件上的描述、帧、事件和资源字节逐项相等。
3. 在 Node 中，Wasm-GC 后端导入全部样本的时间不超过 JS 后端的三分之一，数字记入验证文档。`index.html` 增加不超过 1.4 MB。
4. 内核的三后端测试不变。JS 后端的导出签名和宿主调用方式不变。

### 1.4 非目标

- 用二进制帧格式取代每帧的 JSON 往返。先量出帧路径的耗时，需要时另写计划。
- 改动播放器或解码器，改动 GPU 渲染和脚本执行。
- 从内核测试或离线包里移除 JS 构建。

## 2. 概要

### 2.1 设计原则

- 内核不感知目标。桥接层保留一份实现，两个后端各有一层薄的接口文件。
- 每种值走实测最便宜的通道：字符串交给引擎，字节走导出的内存，句柄用编号。
- JS 后端的行为、签名和测试方式保持原样。

### 2.2 边界和职责

| 位置 | 职责 |
| --- | --- |
| `bridge/bridge.mbt` | 现有桥接逻辑，函数接收 `Handle`，不含导出属性 |
| `bridge/exports_js.mbt` | JS 接口，即现有的 55 个导出，签名不变 |
| `bridge/exports_wasm.mbt` | Wasm-GC 接口：句柄编号、中转内存、字符串 |
| `web/wasm-bridge.mjs` | 把 Wasm-GC 接口包装成 JS 接口同名的函数 |
| `web/runtime.mjs` | 异步启动，选择后端 |
| `tools/build.mjs` | 生成内联模块，按 ESM 打包 |

### 2.3 主路径

页面加载后，`web/runtime.mjs` 在模块顶层等待后端确定：先编译 Wasm-GC 模块，成功则使用适配层；编译或实例化失败则改用 JS 桥接。之后的调用路径与现在相同。

### 2.4 设计决定

1. **字符串用引擎内置函数，启动改为异步。** 同步补丁在字符串密集的路径上慢 7 倍。为此离线包改为 ESM 加顶层等待，`web/index.html` 的脚本标签改为 `type="module"`。
2. **字节走导出的线性内存。** 比字符串快一个数量级，宿主只需一次 `Uint8Array.set`。内存增长会换掉 `memory.buffer`，每次调用后重新建立视图。
3. **句柄用模块内的编号表。** 让结构体以 `externref` 进出需要在内联 WAT 里引用编译器内部的类型编号，随版本变化。编号从 1 开始，释放后复用空位。宿主用 `FinalizationRegistry` 在 `Movie` 被回收时调用 `releaseRive`，调用方不用管理生命周期。
4. **保留两个接口，不合并成一个。** JS 接口不动，回退路径和现有测试不受影响。Wasm-GC 接口只改变句柄和字节两类参数。

## 3. 详细设计

### 3.1 Wasm-GC 接口

| 导出 | JS 接口 | Wasm-GC 接口 |
| --- | --- | --- |
| `loadRive` | `(Bytes) -> Handle` | `reserveRive(len) -> Int` 返回中转区偏移，宿主写入后调用 `loadRive() -> Int` 得到句柄编号 |
| 句柄参数 | `Handle` | `Int` |
| `assetBytesRive`、`fontBytesRive` | `(Handle, Int32) -> Bytes` | `(Int, Int32) -> Int` 返回长度，字节已写入中转区；`stagedRive() -> Int` 返回当前中转区偏移 |
| `releaseRive` | 无，由 GC 回收 | `(Int) -> Unit` 清空表项 |
| `Bool` 结果 | `Bool` | `0` 或 `1`，适配层转回布尔值 |
| 其余字符串和数值参数 | 相同 | 相同 |

中转区是模块自身内存之后由 `memory.grow` 取得的页。`reserveRive` 在容量不足时按 `max(len, 2 × 现有容量)` 取整页增长，并记录新的起止地址；运行时若在这期间自己增长了内存，中转区整体后移，不会重叠。进出的字节共用这一块区域，宿主取出的字节必须复制。文件上限沿用 16 MiB，图片压缩数据上限沿用 8 MiB。增长失败时 `reserveRive` 返回 `-1`，适配层经 `describeRive` 报告错误，与载入失败一致。

### 3.2 宿主适配层

`web/wasm-bridge.mjs` 导出 `createWasmBridge(bytes)`，返回与 JS 接口同名的 55 个函数，外加内部使用的 `backend` 名称。`loadRive` 把编号包进一个不透明对象并登记到 `FinalizationRegistry`；每个函数从中取出编号。字节结果返回副本。引擎不支持时抛出原始错误，由选择逻辑决定回退还是上报。

### 3.3 后端选择

`web/runtime.mjs` 读取 `RIVE_BACKEND` 环境变量，页面上读取 `?backend=`，取值 `js`、`wasm-gc` 或缺省的自动。自动模式先试 Wasm-GC，失败则回退。显式指定 `wasm-gc` 而引擎不支持时抛出说明原因的错误，避免测试悄悄跑在另一个后端上。模块导出实际选中的 `backend`，测试用它断言。

### 3.4 构建和打包

`npm run build` 增加 `moon build bridge --target wasm-gc --release`，并把模块以 base64 写成 ESM 文件 `bridge.wasm.js`，供 Node 测试和离线包共同引用。`tools/build.mjs` 改为 `format: "esm"`，页面脚本改为 `<script type="module">`。模块脚本在文档解析完后执行，与现在位于 `</body>` 前的脚本效果相同。

### 3.5 失败和恢复

| 情况 | 处理 |
| --- | --- |
| 引擎不支持 Wasm-GC 或字符串内置函数 | 自动模式回退到 JS；显式模式报错 |
| 模块编译失败或字节损坏 | 同上 |
| 中转区增长失败 | 经 `describeRive` 报告，页面保留此前能播放的画面 |
| 句柄编号已被释放 | 函数返回空结果或错误 JSON，不访问表外元素 |

### 3.6 兼容性

- JS 接口不变。`bridge/pkg.generated.mbti` 由 `moon info` 按 JS 目标生成，Wasm-GC 接口写入[运行时说明](../reference/runtime.md)。
- README 要求的 Node 20 不支持 Wasm-GC，自动回退；强制 Wasm-GC 的测试在 Node 22 之前跳过并说明原因。CI 使用 Node 26。
- 核心的 Wasm-GC 测试不带字符串内置函数选项，与交付配置不同。两个后端上的宿主测试和逐项相等检查覆盖交付配置。

## 4. 推广

1. 两个后端都可选用，缺省仍是 JS。此阶段用户看不到变化。
2. 缺省改为自动选择。Wasm-GC 优先，失败回退。
3. 是否从离线包里移除 JS 构建不在本计划内，取决于各浏览器的支持情况。

回退方式是把缺省值改回 `js`，或撤回对应提交。没有持久化数据。

## 5. 验证

- `npm run verify:core` 结果不变。`moon build bridge --target wasm-gc --release` 成功，导出名单符合 3.1。
- 宿主测试分别在 `RIVE_BACKEND=js` 和 `RIVE_BACKEND=wasm-gc` 下运行，数量相同且全部通过。
- 新增逐项相等测试：在 [23 份固定对照文件](../../test/upstream-hashes.json)上比较两个后端的 `describeRive`、多个时刻的 `frameRive`、`eventsRive`、`semanticNodesRive` 和资源字节。
- [语料对照](../../tools/check-corpus.mjs)在两个后端上都得到 647 份文件、646 份载入。
- 新增选择逻辑测试：引擎不支持时自动回退，显式指定时报错，打包产物含内联模块且不含第三方 JS。
- 新增导入计时脚本，在 Node 中比较两个后端，结果记入[兼容性验证](../development/verification.md)。
- 浏览器手动检查：从 `file://` 打开离线包，五个示例、拖入文件、骨骼叠层、输入框和 `?backend=js`。如实记录实际检查过的浏览器，未检查的写明。

## 6. 执行计划

### 6.1 前置条件

固定样本和基准已就绪，工作区通过 `npm run verify`。Node 26 或更新的版本用于本地验证 Wasm-GC 后端。

### 6.2 完成条件

| 验收项 | 由哪个任务证明 |
| --- | --- |
| 1 自动选择和回退 | 任务 4、任务 5 |
| 2 两个后端行为一致 | 任务 5 |
| 3 速度和体积 | 任务 6 |
| 4 内核和 JS 接口不变 | 任务 1、任务 5 |

### 6.3 执行顺序

#### 任务 1：拆分桥接层

- 文件：`bridge/exports.mbt` 拆为 `bridge/bridge.mbt` 和 `bridge/exports_js.mbt`，更新 `bridge/moon.pkg`。
- 改动：实现函数改为接收 `Handle` 的普通函数，导出属性和文档注释移到 `exports_js.mbt`。签名与导出名不变。
- 测试：现有 `npm run test:js` 和宿主测试不变。
- 退出条件：`bridge/pkg.generated.mbti` 除文件位置外无差异，`npm run test:host` 通过。

#### 任务 2：Wasm-GC 接口

- 文件：新增 `bridge/exports_wasm.mbt`，更新 `bridge/moon.pkg` 的链接选项。
- 改动：句柄表、`reserveRive`、`stagedRive`、`releaseRive` 和 3.1 表中的包装函数。内联 WAT 只在这个文件里。
- 测试：`moon build bridge --target wasm-gc --release`，检查导出名单。
- 退出条件：模块生成，大小不超过 1.2 MB。

#### 任务 3：构建和打包

- 文件：`tools/build.mjs`、`package.json`、`web/index.html`。
- 改动：生成 `bridge.wasm.js`，改用 ESM 和模块脚本，构建两个后端。
- 测试：`npm run build` 产物检查。
- 退出条件：`index.html` 含 `type="module"` 和内联模块，大小不超过 2.9 MB。

#### 任务 4：适配层和后端选择

- 文件：新增 `web/wasm-bridge.mjs`，更新 `web/runtime.mjs`。
- 改动：3.2 和 3.3 描述的内容。此任务结束时缺省值仍是 `js`。
- 测试：新增选择逻辑测试和句柄释放测试。
- 退出条件：`RIVE_BACKEND=wasm-gc node --test test/*.test.mjs` 全部通过。

#### 任务 5：一致性和缺省值

- 文件：`test/backends.test.mjs`、`package.json`、`web/runtime.mjs`。
- 改动：逐项相等测试；`test:host` 在支持的 Node 上两个后端各跑一遍；缺省改为自动。
- 测试：两个后端的宿主测试和语料对照。
- 退出条件：两个后端的测试数量相同，全部通过。

#### 任务 6：计时、文档和浏览器检查

- 文件：新增 `tools/measure-import.mjs`，更新 `README.md`、`docs/reference/runtime.md`、`docs/development/verification.md`、`docs/architecture/overview.md`、`AGENTS.md`。
- 改动：记录计时结果、体积、浏览器支持情况和手动检查结果；架构文档写明桥接层有两个接口。
- 测试：`npm run verify`，`gh repo-checks repository`。
- 退出条件：Wasm-GC 后端的导入时间不超过 JS 后端的三分之一。

### 6.4 验证台账

| 批次 | 命令或证据 | 预期结果 |
| --- | --- | --- |
| 任务 1 | `npm run verify:core`、`npm run test:host` | 与拆分前相同 |
| 任务 2 | `moon build bridge --target wasm-gc --release` | 生成模块，导出名单符合 3.1 |
| 任务 3 | `npm run build` | 产物检查通过 |
| 任务 4 | `RIVE_BACKEND=wasm-gc npm run test:host` | 全部通过 |
| 任务 5 | 两个后端的 `test:host` 和 `check-corpus` | 数量相同，全部通过 |
| 任务 6 | `npm run verify`、计时脚本、浏览器检查 | 全绿，达到 1.3 的速度条件 |

### 6.5 各批次的回退

任务 1 到 6 各自构成可单独撤回的提交，顺序不能颠倒。撤回后没有持久化数据需要处理。

## 7. 风险和未决问题

| 项目 | 类型 | 影响 | 负责人 | 下一步 |
| --- | --- | --- | --- | --- |
| Firefox 和 Safari 对 JS 字符串内置函数的支持情况 | 未决 | 这些浏览器上回退到 JS，速度优势落空 | unconfirmed | 任务 6 逐个检查并记录 |
| 每帧的 JSON 往返保留 | 风险 | 帧路径的耗时没有改善 | unconfirmed | 任务 6 顺带量出帧耗时，需要时另写计划 |
| 离线包增加约 1.35 MB | 风险 | 首次打开变慢 | unconfirmed | 记录体积，推广第 3 步再决定 |
| 交付配置与内核 Wasm-GC 测试的配置不同 | 风险 | 字符串相关的差异只在宿主测试里暴露 | unconfirmed | 逐项相等测试覆盖固定对照文件 |

## 8. 退役

按[文档规范](../AGENTS.md#4-retiring-a-plan)在最终交付的提交或 PR 中退役本计划。接口差异进入运行时说明，验证方式和计时结果进入开发指南，桥接层的分层进入架构概览。
