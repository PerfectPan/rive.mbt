# 交互记录与命令行

[English](interaction-records.md) | 简体中文

先在仓库根目录运行 `npm ci --ignore-scripts` 和 `npm run build`。命令只读取本地文件，不上传素材。内置样本可直接在终端使用。记录可能含完整文字、属性路径和绑定值，包括遮蔽字段，因此只使用合成输入。

## 记录一段可以跨运行时重放的操作

```sh
printf '%s\n' '{"op":"act","target":{"label":"Night","role":12}}' \
  '{"op":"advance","seconds":0}' \
  '{"op":"expect","kind":"value","path":"mode","equals":"Night"}' \
  | node tools/lab.mjs session @sky --save _build/night.json
node tools/lab.mjs replay @sky _build/night.json --runtime official
node tools/lab.mjs replay @sky _build/night.json --runtime aot
node tools/lab.mjs compare @sky _build/night.json
```

三次运行都会选中 Night，默认比较报告 `equal: true`。`--every-step` 还可检查中间差异：官方运行时在下一次求值时处理动作，MoonBit 和对应 AOT 组件则立即更新。`--save` 只创建新文件。

## 搜索两个素材的差异

```sh
node tools/lab.mjs diff @gate @gate-next --runtime official \
  --save _build/gate-old.json --save-peer _build/gate-new.json
echo $?   # 1
node tools/lab.mjs replay @gate _build/gate-old.json --runtime official
node tools/lab.mjs replay @gate-next _build/gate-new.json --runtime official
node tools/lab.mjs diff @gate @gate --depth 0
```

`@gate` 与 `@gate-next` 的 `progress` 分别为 0.75 和 0.90。第一条命令退出 1，报告 `status: "different"`、`first.field: "events"` 以及 `[Success]` 和 `[]`。两边共享 `--runtime`，只有 `--against` 改变右侧。记录绑定素材摘要，用错素材回放会退出 2。`--depth 0` 只检查给定范围，以 `no-difference` 退出 0。

| 搜索选项 | 范围或默认值 |
| --- | --- |
| `--depth` | 0..8，默认 2 |
| `--budget` | 1..512，默认 64 |
| `--grid` | 0..16，默认 0 |
| `--number index:value` | 可重复，最多 256 个 |
| `--wait ms` | 1..60000，可重复最多 32 个 |

候选项包括语义动作、点击、数值阈值、混合位置、输入端点和 0/1。画板尺寸或输入名称、种类、顺序不兼容时退出 2。`--pixels` 比较精确的 160×100 RGBA 哈希，只在确认帧差异时报告变化 `bounds`。

## 目标前缀与采样覆盖

```sh
node tools/lab.mjs reach @sky \
  --goal '{"kind":"selected","target":{"label":"Night"},"equals":true}' \
  --save _build/night-reach.json
```

```sh
node tools/lab.mjs coverage @radio --number 0:93 --depth 1
```

`--goal` 必填，是 `expect` 步骤，且不保存到记录。`reach` 以 `reached` 退出 0、`not-found` 退出 1、`inconclusive` 退出 2。`@sky` 的 Night 路径含 `advance 0`，可在三个后端重放，但保存的路径仍应针对目标后端验证。`coverage` 以 `sampled` 退出 0，只报告预算内的观察。

`diff`、`reach` 和 `coverage` 接受可选 v1 前缀，提供选择、`watch`、起始步骤和需要匹配的 `sha256`，并接受上表搜索选项和 `--hit-edges`。

## 命中边缘采样

下例在固定素材上比较候选。先运行 `npm ci --ignore-scripts`、`npm run fixtures` 和 `npm run build`，再在 POSIX shell 中执行：

```sh
asset=$(node --input-type=module -e 'import {checkout} from "./test/upstream/snapshot.mjs"; console.log(checkout + "/tests/unit_tests/assets/click_event.riv")')
node tools/lab.mjs diff "$asset" "$asset" --runtime moonbit --against official --depth 1 --grid 16 --budget 512
node tools/lab.mjs diff "$asset" "$asset" --runtime moonbit --against official --depth 1 --hit-edges --budget 512 \
  --save _build/click-edge.json --save-peer _build/click-edge-peer.json
echo $?   # 1
node tools/lab.mjs replay "$asset" _build/click-edge.json --runtime moonbit
node tools/lab.mjs replay "$asset" _build/click-edge-peer.json --runtime official
```

`--hit-edges` 在所选画板或模式初始姿态的闭合矢量边缘两侧外侧加入点击。它默认关闭，不改变记录或网格默认值。候选按画板单位两侧偏移 0.5，并在每条边的 1/4 和 3/4 处采样，包围范围由投影顶点和控制点近似。提示忽略动画和前缀，重放仍会执行前缀。

越界和重复点静默丢弃。遮罩、非几何、开放或退化绘制计入 `edges.skipped`。每个素材最多读取 256 个绘制项、512 条轮廓和 4,096 个点，合并后最多保留 256 个候选。

深度为 0 时跳过几何和 `edges`。缺少指针操作时按 `capabilities` 截断并跳过边缘候选。预算、候选上限和几何截断出现在 `limitedBy`。没有可用候选会加入 `edges` 限制和 `coverage.uncovered` 的 `"edges"` 原因，使无差异的 `diff` 报告 `inconclusive` 并退出 2。

这里 16×16 网格尝试 256 个点并报告 `no-difference`。边缘候选在 12 次尝试后发现可重复事件差异，退出 1，并缩减为 `pointerDown` 和 `pointerUp`。保存的两份 v1 记录都绑定原素材摘要，在 MoonBit 和官方运行时都重现差异。

缩减后的松开使用 `(150, 300.5)`，MoonBit 的 `events` 为 `["ev"]`，官方为 `[]`。这是描边与轮廓命中测试的已知区别，不是已确认的缺陷。这些数字只描述本次观察。

## 检查记录能否测出阈值改动

```sh
printf '%s\n' \
  '{"op":"input","index":0,"value":1}' \
  '{"op":"input","index":1,"value":1}' \
  '{"op":"advance","seconds":0}' |
  node tools/lab.mjs session @gate --runtime official --save _build/gate-coarse.json
node tools/lab.mjs mutate @gate _build/gate-coarse.json --discover --save _build/gate-witness.json --runtime official
node tools/lab.mjs mutate @gate _build/gate-coarse.json _build/gate-witness.json --runtime official
```

`mutate` 在内存副本中把一个显式编码的阈值（属性 `157`）改为相邻有限 Float32 值，优先向上，然后检查记录能否观察到。两边共享 `--runtime`，只有请求保存时才写出最小复现记录。

最多接受 8 条记录，各记录的 `board`、`machine` 和 `clip` 字段必须一致。这只是字段匹配，不代表同时播放状态机和片段，`mutate` 不接受 `--clip`。显式参数覆盖选择，`sha256` 必须匹配素材。载入、预检、重放或断言失败记为 `inconclusive`。`--pixels` 比较整帧哈希，不定位像素。

`--discover` 复用 `--depth` 和 `--budget`，按顺序测试 `missed` 位置，保存第一条可重复且不重复的最小复现记录。预算受限的发现保持 `missed`，并标记该情况为 `limited`。`sites` 包含 `object`、`input`、`from`、`to` 和 `status`。报告在 `counts`、`omitted` 和 `limits` 中汇总省略的候选，在 `failures` 中保留失败。

| `status` | 含义 | 退出码 |
| --- | --- | ---: |
| `detected` | 每个被测试的改动都至少被一条记录观察到，不同改动可由不同记录观察到 | 0 |
| `missed` | 至少一个阈值改动未被观察到 | 1 |
| `inconclusive` | 截断或比较失败，优先于其他结果 | 2 |
| `no-sites` | 没有可改的显式阈值，不代表通过 | 2 |

## 命令

`node tools/lab.mjs <命令> <文件或样本> ... [选项]`。`diff` 需要第二个素材，`mutate` 接受多个记录，其他命令接受一个可选的 `<记录.json>`。当前上限、选项和示例见 `node tools/lab.mjs --help` 或 `node tools/lab.mjs sweep --help`。

内置样本为 `@sky`、`@pulse`、`@gate`、`@gate-next`、`@signal`、`@airship`、`@radio`、`@orbit` 和 `@koi`。前四个由代码生成，其余由构建生成。

| 命令 | 用途和结果 |
| --- | --- |
| `diff` | 搜索两个素材的差异并缩减步骤，两边共用 `--runtime`，只有 `--against` 改变右侧 |
| `mutate` | 用记录检验一次阈值改动，必要时查找并保存最小复现记录 |
| `reach` | 从可选前缀寻找满足 `--goal` 断言的路径 |
| `coverage` | 在预算内采样动作，报告观察值、事件和限制 |
| `tui` | 交互终端视图，或用 `--once` 输出一帧而无需 TTY |
| `inspect` | 读取名称、输入、能力和快照。没有语义动作时 `actions` 为 null |
| `session` | 每行一个 JSON 请求对应一行响应，支持下文的会话命令 |
| `replay` | 在全新实例重放全部步骤，或用 `--until N` 只执行前 N 步 |
| `compare` | 在一个素材上比较两个运行时，可用 `--shrink` 缩减 |
| `explore` | 广度优先搜索语义动作、中心点击和布尔或触发器输入，可用 `--grid N` |
| `sweep` | 每个时刻采样一次，在两边点击目标，可用 `--via semantic` |

`--runtime` 为 `moonbit`、`official` 或 `aot`。`compare` 默认 MoonBit 对官方，`sweep` 先从官方取坐标再比较 MoonBit。`RIVE_BACKEND=js` 或 `wasm-gc` 只改变 MoonBit 编译目标。

官方工具使用本地的包和素材。[SDK 预检](../../packages/lab/guard.mjs) 会拒绝脚本、着色器、未知属性、非有限值和无画板输入。没有画布时跳过图片和音频，但保留内嵌字体。AOT 在本地编译，适用[独立模块](compiled-modules.zh-CN.md)，拒绝超过 1 MiB 或子集外的输入。

除 `tui` 输出终端帧、`session` 输出 JSONL 外，命令输出一个 JSON 对象，诊断写入标准错误。

| 退出码 | 含义 |
| --- | --- |
| 0 | 成功，包括 `diff` 的 `no-difference`、`reach` 的 `reached`、`coverage` 的 `sampled` 和 `mutate` 的 `detected` |
| 1 | 发现差异、`reach` 返回 `not-found` 或 `mutate` 返回 `missed` |
| 2 | 请求或执行失败、截断或 `inconclusive`、`mutate` 返回 `no-sites`，或 `sweep` 缺少目标（`equal: null`） |

## 文件格式

```json
{
  "version": 1,
  "board": 0,
  "machine": 0,
  "clip": -1,
  "watch": [{"path":"mode","kind":"enum"}],
  "steps": [
    {"op":"act","target":{"role":12,"label":"Night"},"action":"tap"},
    {"op":"advance","seconds":0},
    {"op":"expect","kind":"selected","target":{"label":"Night"},"equals":true}
  ]
}
```

保存会写入源文件的 `sha256`，重放时若存在必须匹配，手写记录可省略。编号从 0 开始。没有记录或选择时，命令行依次选择首个状态机、首条时间线和静态画面。手写记录默认画板 0 和状态机 0，指定时间线时省略状态机，两个值同为 `-1` 表示静态。显式参数覆盖记录。

带 `sha256` 的搜索记录必须匹配首个素材。`diff` 的保存路径必须是不同的新文件，`reach --save` 不包含目标断言。

`watch` 类型为 `boolean`、`number`、`string` 或 `enum`。可重复的 `--watch path:kind` 会替换列表。路径从默认绑定实例开始，可包含 `/`。参见[格式定义](../../packages/lab/trace.mjs)。未知字段、重复监视路径、非有限数、冲突模式和超限记录会被拒绝。

| `op` | 字段和效果 |
| --- | --- |
| `advance` | `seconds` 为 0..86400，恰好调用一次，禁止合并小步 |
| `observe` | 只读并保留待处理事件，不同于 `advance(0)` |
| `act` | `target` 为语义节点，`action` 为 `tap`、`increase` 或 `decrease`，默认 `tap` |
| `pointerMove`、`pointerDown`、`pointerUp`、`pointerExit` | 画板坐标 `x`、`y`，按下和松开可设 `button`，0 为主按钮 |
| `scroll` | 画板位置 `x`、`y` 和位移 `dx`、`dy` |
| `input` | `index` 和数值 `value`，布尔用 0/1，触发器用 1 |
| `set` | `path`、`kind` 和 `value` 同 watch，枚举传名称 |
| `focus` | 用 `target` 请求焦点，目标需要焦点数据但不要求点击动作 |
| `focusNext`、`focusPrevious`、`clearFocus` | 焦点独立于语义树，空语义树也可用 |
| `key`、`text` | Rive 数字键码 `key` 及可选 `modifiers`、`down`、`repeat`，或提交文字 `text` |
| `expect` | `kind` 选择带 path 的 `value`、带 index 的 `input`、带 target 的 `selected`/`focused`/`visible`、带 name 的 `event` 或 `focus`；`equals` 给出期望值，事件默认 true |

节点按 `label` 和可选数字 `role` 匹配。重名时需从根到父节点的 `ancestors`，再按从零计数的 `occurrence` 区分。当前快照的 `key` 只临时有效，不写入记录。

## Agent 会话

`session` 读取 JSON 行，接受 `snapshot`、`trace`、`branch` 和 `dispose` 操作。分支在全新实例重建前缀，失败时保留原实例。响应含 `ok` 和 `position`，失败另带 `error`。没有明确结果时 `handled` 为 null。用下一次读取、断言或画面确认效果。

## 能比较什么

- 选中状态、语义树、输入、焦点和监视值在起点、推进、读取、断言和终点比较。事件名在每次操作后按顺序比较，可能在下一步清空。连续快照出现同一事件不表示触发两次。
- 数值按 Float32 对齐，其他原始值严格比较，`--bounds` 增加画板单位容差。不可读触发器为 null。标签、画面、文字排版和内部路径没有一一对应。默认比较忽略像素，`--pixels` 比较固定 160×100 的 RGBA 哈希。
- 两端都提供的 `value`、`hint` 和 `headingLevel` 按原值比较，顺序在节点标识和状态标志之后、几何边界之前。只跳过一端缺失的字段。报告会包含原文，请使用模拟数据。
- 官方焦点没有稳定控件编号，可分别监视绑定值并输入测试文字确认。`--shrink` 保留操作类型、字段、双方和可识别路径，要求全新实例重放，且只有在预算内无法再删除步骤时才标记 `minimal`。
- 探索按观察值合并状态，并以相同步长的无操作实例检查自动播放。探索和覆盖都不会穷举时间、输入、遮挡、历史或隐藏分支，应结合 `limitedBy`、缺失目标和错误判断范围。
- `diff`、`reach` 和 `coverage` 共用有限候选。官方动作常在下一次推进生效，MoonBit 和 AOT 可立即更新，事件时点取决于后端。`diff` 默认在同一后端比较两个素材，只有 `--against` 加入运行时差异。`no-difference` 和 `not-found` 不是全局等价或不可达证明。
