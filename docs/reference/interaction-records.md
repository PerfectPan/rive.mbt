# 交互记录与命令行

先在仓库根目录运行 `npm ci --ignore-scripts` 和 `npm run build`。以下命令在本机读文件，不上传素材。内置的 `@sky`、`@pulse`、`@gate`、`@gate-next` 等样本可以直接从终端操作。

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

三次运行应得到选中 Night，默认比较结果为 `equal: true`。加 `--every-step` 可以检查语义操作刚派发、尚未推进时的区别。官方运行时在下一次求值时处理动作，MoonBit 和相应的 AOT 组件可立即更新。

`--save` 只创建新文件，复跑请改用其他文件名。输出记录可能含完整的文字输入、属性路径和绑定值。仅使用合成输入。分享前检查内容，尤其是带遮蔽显示的文本框。

## 搜索两个素材的差异

`diff` 比较两个素材，默认两边使用同一个 `--runtime`。只有显式传入 `--against` 才会改变右侧运行时，因此素材差异和运行时差异分开。两个保存路径必须指向尚不存在的新文件：

```sh
node tools/lab.mjs diff @gate @gate-next --runtime official \
  --save _build/gate-old.json --save-peer _build/gate-new.json
echo $?   # 1
node tools/lab.mjs replay @gate _build/gate-old.json --runtime official
node tools/lab.mjs replay @gate-next _build/gate-new.json --runtime official
node tools/lab.mjs diff @gate @gate --depth 0
```

`@gate` 与 `@gate-next` 的 `progress` 阈值分别为 0.75 和 0.90。第一条命令返回退出码 1，报告 `status` 为 `different`，首差字段 `first.field` 为 `events`，左右值为 `[Success]` 和 `[]`。`--save` 与 `--save-peer` 创建步骤相同、各自绑定对应素材摘要的 v1 记录，保存规则见[文件格式](#文件格式)。用错素材回放会因摘要不匹配退出 2。`diff @gate @gate --depth 0` 不生成新历史，只检查给定范围，返回 `status: "no-difference"` 和退出 0。

搜索在 `--depth`（0..8，默认 2）、`--budget`（1..512，默认 64）和 `--grid`（0..16，默认 0）内生成操作历史，`depth` 为 0 时只检查给定记录。候选包括语义动作、指针点击、从两份素材解码的数值条件阈值和混合位置及其相邻 Float32 值、输入范围端点和 0/1，以及可重复的 `--number index:value`（最多 256 个）和 `--wait ms`（1..60000 毫秒，最多 32 个）。探针执行失败可能让命令以 2 结束，不会当作差异或见证。`diff` 要求两个素材的画板尺寸和输入名称、种类、顺序兼容，否则退出 2。

`--pixels` 另外把 Canvas 按固定 160×100 渲染并比较 RGBA 的精确 SHA-256，左右值为哈希。像素是首个差异时 `first.field` 为 `frame`，并在顶层加入 `pixels`：`width`、`height`、`changedPixels`、`maxChannelDelta` 和 `bounds`（`x`、`y`、`width`、`height` 组成的变化像素包围矩形）。`pixels` 只由确认的帧差异计算两侧 RGBA 得到，说明变化区域，不说明原因。首差不是帧差异、未确认或未启用 `--pixels` 时不报告 `pixels`。`mutate --pixels` 只比较整帧哈希，不添加该字段。

状态与退出码：`different` 为 1，`no-difference` 为 0，`inconclusive` 为 2。报告的 `status`、`first`、`attempts`、`attemptsByKind`、`limitedBy`、`boundaries` 和 `coverage` 都在顶层。`no-difference` 只表示在给定深度和候选范围内没有发现差异，不表示全局等价。`limitedBy` 非空或 `inconclusive` 表示搜索被预算、候选数、能力、步数、边界或执行失败截断。比较口径和时序见[能比较什么](#能比较什么)。

## 目标前缀与采样覆盖

`reach <asset> [prefix.json] --goal JSON` 从可选前缀搜索到一条可观察断言。`--goal` 必填，内容是现有的 `expect` 步骤，`op` 可省略，未知字段会被拒绝。字段与下文的 `expect` 相同，支持 `value`、`input`、`selected`、`visible`、`focused`、`event` 和 `focus` 形式。例如：

```sh
node tools/lab.mjs reach @sky \
  --goal '{"kind":"selected","target":{"label":"Night"},"equals":true}' \
  --save _build/night-reach.json
```

达到时报告 `status` 为 `reached` 并退出 0。保存的 v1 记录只包含前缀和搜索到的步骤，不包含 `--goal` 断言本身。`@sky` 选中 Night 的路径含显式 `advance 0`，可在三个后端重放，但保存的路径仍应针对目标后端验证，不要假定任意记录都能跨运行时重放。`not-found` 退出 1，表示在声明的深度和候选范围内未找到且未被截断。`inconclusive` 退出 2。

`coverage <asset> [prefix.json]` 在同样的有限预算内尝试动作并输出采样报告。例如：

```sh
node tools/lab.mjs coverage @radio --number 0:93 --depth 1
```

报告 `status` 为 `sampled`，退出 0。顶层字段 `boundaries`、`attempts`、`attemptsByKind` 和 `limitedBy` 说明边界报告、尝试记录和截断原因，输入值位于嵌套的 `coverage.inputs[].values`。它只表示预算内观察到的输入、可见状态、动作和事件，不是全部输入、时间或内部状态机分支的覆盖证明。

`diff <old> <new> [prefix.json]`、`reach` 和 `coverage` 都接受可选 v1 前缀记录，提供画板或状态机选择、`watch` 和起始步骤。记录带 `sha256` 时必须匹配读入的第一个素材。三个搜索命令都接受 `--depth`、`--budget`、`--grid`、`--number`、`--wait` 和 `--hit-edges`。

## 命中边缘采样

`diff`、`reach` 和 `coverage` 可加 `--hit-edges`，在原有候选之外加入形状边缘两侧的点击。它默认关闭，只增加候选，不改变记录格式或网格默认值。候选按所选画板或模式初始姿态的变换后闭合矢量轮廓计算，坐标是画板单位，在包围范围的边两侧各偏移 0.5，并取每条边四分之一和四分之三处。包围范围由投影后的路径顶点和控制点近似，不是曲线精确外接框。提示只取初始姿态，不播放动画，采样也不应用记录中的前缀步骤，实际重放仍会先执行前缀再观察候选操作。遮罩绘制项会计入 `masked`，文字、图片和表面会计入 `nonGeometric`，未闭合轮廓计入 `open`。绘制项 `opacity` 不为有限正数、变换或路径几何无效、路径少于两个段，或投影后的包围范围没有正宽高的图形会计入 `degenerate`。这里只检查投影包围范围的宽高，不判断一般图形的数学面积。越出画板或重复的采样点会直接丢弃，不计入 `skipped`。

几何提示用每个素材的临时 MoonBit 初始画面生成，`diff` 合并两份素材的候选。真正的差异、到达和覆盖仍由 `--runtime` 与 `--against` 选中的运行时观察，提示实例不参与比较。两个不同素材也可以使用同一个选项，候选和观察仍分别来自两份输入。候选点击依次送入 `pointerMove`、`pointerDown`、零秒推进、`pointerUp` 和零秒推进，使用主按钮（`button=0`）。

每个素材最多读取 256 个绘制项、512 条轮廓和 4,096 个路径点，合并后最多保留 256 个不重复候选。报告在 `edges` 中给出 `candidates`、`truncated`、`limits`、`skipped`（按 `masked`、`nonGeometric`、`open`、`degenerate` 计数）、`sources` 和 `attempts`。`attemptsByKind.edge` 记录边缘候选的尝试次数。`depth` 为 0 时不做几何工作，也不生成 `edges` 或边缘截断。`depth` 大于 0 但所选运行时缺少指针操作时，搜索报告 `capabilities` 截断且不运行边缘候选。`depth` 大于 0 却没有生成任何可用轮廓候选时，记录 `edges` 限制并在 `coverage.uncovered` 中给出 `reason: "edges"`，并在没有找到差异时使 `diff` 报告 `inconclusive` 并退出 2。预算用尽、候选上限或几何读取截断也会记入 `limitedBy`。采样没有发现差异不代表两个素材等价。

以下示例在固定素材上对比两种候选。先运行 `npm ci --ignore-scripts`、`npm run fixtures` 和 `npm run build`，再在 POSIX shell 中执行：

```sh
asset=$(node --input-type=module -e 'import {checkout} from "./test/upstream/snapshot.mjs"; console.log(checkout + "/tests/unit_tests/assets/click_event.riv")')
node tools/lab.mjs diff "$asset" "$asset" --runtime moonbit --against official --depth 1 --grid 16 --budget 512
node tools/lab.mjs diff "$asset" "$asset" --runtime moonbit --against official --depth 1 --hit-edges --budget 512 \
  --save _build/click-edge.json --save-peer _build/click-edge-peer.json
echo $?   # 1
node tools/lab.mjs replay "$asset" _build/click-edge.json --runtime moonbit
node tools/lab.mjs replay "$asset" _build/click-edge-peer.json --runtime official
```

在这个固定版本上，16×16 网格尝试 256 个点后报告 `no-difference`。边缘候选在 12 次尝试后发现可重复的事件差异，报告 `status: "different"` 并以 1 退出，再把操作缩减为 `pointerDown` 和 `pointerUp`。保存的两份 v1 记录都绑定原素材摘要，分别以 MoonBit 和官方运行时回放可重现事件差异。缩减后的记录在 `(150, 300.5)` 按下并松开，松开步骤中 MoonBit 的 `events` 为 `["ev"]`，官方为 `[]`。这是 MoonBit 的描边命中与官方只按轮廓命中的已知区别，不表示已确认的缺陷。具体坐标、候选数和尝试次数只是这次观察，不是接口承诺。

## 检查记录能否测出阈值改动

`mutate` 每次只在内存副本中改动一个显式编码的数值过渡条件阈值（属性 `157`），检验给定记录能否观察到差异。阈值改为一个相邻的有限 Float32 值：优先向正无穷方向，已经到最大有限值时向下。只考虑选中画板状态机中显式编码的这类阈值。隐式默认值、无效值、不可观察的输入以及缺失或越界的属性偏移计入 `omitted`。混合位置不属于这项枚举，既不参与试验，也不计入 `omitted`。源素材和变体都不会写入文件。原素材和变体使用同一个 `--runtime`，避免把运行时的事件或输入时序差异当成阈值改动的效果。

命令行最多接受 8 条记录，均须选择同一画板、状态机和片段。省略记录时使用通常选择的空记录，只检查初始观察。`--board`、`--machine` 和 `--watch` 的覆盖规则与 `--help` 一致，带 `sha256` 的记录必须匹配原素材摘要。每条记录先在原素材上完成载入、重放并满足其中的断言，再比较原素材与变体共同可观察的状态、事件、输入、焦点和监视值。验证原记录后，原素材和内存变体各自使用自己的摘要核对，调用方的记录和保存的见证仍绑定原素材，SHA 校验不放松。载入、预检、运行时或重放失败以及断言失败记为 `inconclusive`，不会当成检测到或未检测到。`mutate --pixels` 按固定 160×100 比较整帧 RGBA 的精确 SHA-256，不定位像素。

示例先保存一条较粗的操作序列，再让 `--discover` 为漏掉的改动寻找并保存一条新记录：

```sh
printf '%s\n' \
  '{"op":"input","index":0,"value":1}' \
  '{"op":"input","index":1,"value":1}' \
  '{"op":"advance","seconds":0}' |
  node tools/lab.mjs session @gate --runtime official --save _build/gate-coarse.json
node tools/lab.mjs mutate @gate _build/gate-coarse.json --discover --save _build/gate-witness.json --runtime official
node tools/lab.mjs mutate @gate _build/gate-coarse.json _build/gate-witness.json --runtime official
```

第一条 `mutate` 报告 `missed` 并退出 1，即使已找到建议也保持 `missed`。`--save` 只创建新文件，写出的 v1 记录绑定原素材摘要，不包含源记录的改动。第二条把该记录与原记录一起送入，报告 `detected` 并退出 0。

顶层状态与退出码：

| `status` | 含义 | 退出码 |
| --- | --- | ---: |
| `detected` | 每个候选阈值改动都被至少一条记录观察到 | 0 |
| `missed` | 至少一个阈值改动没有被记录观察到 | 1 |
| `inconclusive` | 因 `--limit` 或枚举上限截断候选，或比较、载入、预检、重放、断言失败，优先于其他结果 | 2 |
| `no-sites` | 没有可改的显式阈值，不代表通过 | 2 |

`sites` 每项包含 `object`、`input`、`from`、`to` 和 `status`。候选数超过 `--limit`（1..32，默认 8）或枚举被截断时，以 `counts`、`omitted` 和 `limits` 报告省略数量，不逐条展开未运行的候选。`failures` 保留失败位置和原因。

`--discover` 在 `--depth`（0..8，默认 2）和 `--budget`（1..512，默认 64）内复用差异搜索和缩减。它按 `sites` 顺序处理 `missed` 阈值，找到第一条在全新实例上重复且未与现有记录重复的生成记录后停止。`discovery` 汇总尝试和缩减次数、`found` 和 `cases`，`cases` 列出每个被尝试阈值的结果、尝试次数和 `limitedBy`。发现受预算截断时，对应位置在 `cases` 中标记 `limited`，顶层仍保持原来的 `missed`，不改为 `inconclusive`。预算耗尽只表示范围内未找到，不表示改动等价。报告还包含 `runtime`、`sha256`、`selection`，以及发现时的 `witness`、`witnessSite` 和 `saved`。

## 命令

`node tools/lab.mjs <命令> <文件或样本> ... [选项]`。`diff` 在文件后需要第二个素材，`mutate` 可在素材后接受多个记录，其他命令可选传一个 `<记录.json>`。运行 `node tools/lab.mjs --help` 或 `node tools/lab.mjs sweep --help` 查看当前上限、选项和示例。内置名为 `@sky`、`@pulse`、`@gate`、`@gate-next`、`@signal`、`@airship`、`@radio`、`@orbit` 和 `@koi`。`@gate`、`@gate-next`、`@sky` 和 `@pulse` 由代码生成，其余样本由构建生成。

| 命令 | 用途和主要结果 |
| --- | --- |
| `diff` | 搜索两个素材的差异并缩减步骤。默认两边使用同一运行时，`--against` 才更换右侧，可保存两份各自绑定摘要的见证。 |
| `mutate` | 用现有记录检验数值过渡阈值的一步改动，报告检测结果，可在有遗漏时搜索并保存新的 v1 见证。 |
| `reach` | 从可选前缀搜索满足 `--goal` expect 断言的路径，可保存前缀和找到的步骤。 |
| `coverage` | 在给定预算内尝试动作，报告输入值、观察状态、语义动作、事件和 `limitedBy`。 |
| `tui` | 交互终端视图，`--once` 打印一帧后退出，不需要 TTY。 |
| `inspect` | 读取画板、时间线、状态机名称、输入、运行时能力和当前快照。未列出语义动作时 `actions` 为 null。 |
| `session` | 一行请求对应一行响应。发送任意操作或下文的会话命令。结束时可保存 JSON。 |
| `replay` | 从新实例执行全部操作，`--until N` 只执行前 N 步。输出最终快照和每步返回值，可保存前缀。 |
| `compare` | 在一个素材上比较两个运行时（默认 MoonBit 和官方）重放给定记录，定位首处差异。不生成新操作，`--shrink` 在新实例上尝试缩减，`--save` 保存缩减记录或首次不同的前缀。 |
| `explore` | 从一个素材的指定前缀广度优先尝试语义动作、中心点击、布尔或触发器输入，寻找首个可见效果路径。不比较两个素材，跳过数值输入，`--grid N` 另试 N × N 个位置，可保存路径。 |
| `sweep` | 在全新实例上一次推进到每个采样时刻，再用左侧的目标中心坐标点击两边。传 `--via semantic` 可改走语义操作。`--label` 指定标签。输出每个时刻的值、差异和操作，可保存首个分歧。 |

`--runtime` 可选 `moonbit`、`official` 或 `aot`。`diff` 默认两边使用所选后端，`--against` 只覆盖右侧。`compare` 默认 MoonBit 对官方，`sweep` 默认从官方取坐标再与 MoonBit 比较。`RIVE_BACKEND=js` 或 `wasm-gc` 只影响 MoonBit 的编译目标。官方工具只从本机安装的包和本地素材加载，加载前经 [SDK preflight](../../lab/guard.mjs) 拒绝脚本、着色器、未知属性、非有限值和无画板输入。无画布时跳过图片和音频，保留内嵌字体。AOT 在本地从输入文件编译，支持范围见[独立模块](compiled-modules.md)，超过 1 MiB 或子集外输入会失败。

除 `tui` 输出终端帧、`session` 输出 JSONL 外，命令输出单个 JSON 对象，诊断写入标准错误。退出 0 表示成功（包括 `diff` 的 `no-difference`、`reach` 的 `reached`、`coverage` 的 `sampled`、`mutate` 的 `detected`），1 表示发现差异、`reach` 返回 `not-found` 或 `mutate` 返回 `missed`，2 表示请求或执行失败、`inconclusive` 截断、`mutate` 返回 `inconclusive` 或 `no-sites`，或扫描缺少指定目标（此时 `equal` 为 null）。对外部调用请检查退出码和报告内容。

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

保存时还会写入原始文件的 `sha256`。重放时若带摘要，文件内容必须一致。手写记录允许省略摘要，适合在不同文件上分别执行同一组断言。画板、输入、状态机和时间线编号均从 0 开始。没有记录和显式选择时，命令行依次选择首个状态机、首条时间线、静态画板。手写记录默认画板 0 和状态机 0；指定时间线时省略状态机，两者都传 −1 时表示静态。显式参数覆盖记录中的选择。搜索命令读取的记录若带 `sha256`，必须匹配读入的第一个素材。`diff` 的 `--save` 和 `--save-peer` 必须指向不同且不存在的新文件，分别保存绑定两个素材摘要的 v1 见证。`reach --save` 只写前缀和搜索到的步骤，不写 `--goal` 断言。

`watch` 是要读取的属性，类型可为 `boolean`、`number`、`string`、`enum`。命令行可重复传 `--watch path:kind`，整体替换列表。属性路径从默认绑定实例开始，可包含 `/`。使用[格式定义](../../lab/trace.mjs)检查支持的字段。未知字段、重复监视路径、非有限数、相互冲突的播放模式和超限记录会被拒绝。

| `op` | 其余字段和效果 |
| --- | --- |
| `advance` | `seconds` 在 0 至 86400 之间。恰好一次调用，禁止将多个小步合并成总时长。 |
| `observe` | 仅读取，保留待处理事件。与 `advance(0)` 不同。 |
| `act` | `target` 指定语义节点。`action` 为 `tap`、`increase` 或 `decrease`，默认 `tap`。 |
| `pointerMove`、`pointerDown`、`pointerUp`、`pointerExit` | `x`、`y` 是画板坐标。按下和松开可指定 `button`，0 表示主按钮。 |
| `scroll` | 画板位置 `x`、`y` 和位移 `dx`、`dy`。 |
| `input` | `index` 和数值 `value`。布尔用 0 或 1，触发器用 1。 |
| `set` | `path`、`kind`、`value`，使用与 watch 相同的类型。枚举值传名称。 |
| `focus` | 用 `target` 请求指定语义节点的焦点。目标需要有可用的焦点数据，不要求有点击动作。 |
| `focusNext`、`focusPrevious`、`clearFocus` | 焦点独立于语义树。空语义树也可以接收键盘输入。 |
| `key`、`text` | 按键传 Rive 数字键码 `key` 和可选的 `modifiers`、`down`、`repeat`。输入法提交的文字传 `text`。 |
| `expect` | `kind` 指定检查对象。用 `value` 加 path、`input` 加 index、`selected`、`focused` 或 `visible` 加 target、`event` 加 name、或直接用 `focus`。用 `equals` 给出期望值，事件默认 true。 |

节点按 `label` 与可选数字 `role` 匹配。重名时加从根到父节点的 `ancestors` 数组，每项有 label 和可选 role。仍有重名时显式提供从零计数的 `occurrence`。当前快照的 `key` 只在该节点的本次出现期间有效，不写入操作记录。

## Agent 会话

`session` 从标准输入逐行读取 JSON。除了表中的操作，还接受 `{"op":"snapshot"}`、`{"op":"trace"}`、`{"op":"branch","until":2}` 和 `{"op":"dispose"}`。分支从新实例重建指定前缀，未成功时保留原实例。需要保留两个分支时，先取出原记录。每个响应含 `ok` 和当前位置 `position`，失败附带 `error`。派发没有明确返回值时 `handled` 为 null。确认效果应检查下一次读取、显式断言或实际画面。

## 能比较什么

- 默认在起点、推进、读取、断言和终点比较选中状态、语义树、输入、焦点有无和监视值。事件名在每次操作后按原顺序比较。两边可能在下一步清空它们。事件队列不做去重消费，连续快照存在同一条事件不表示再次触发。
- 只比较共同可观察的信息。数值按 Float32 精度对齐，其他原始值严格比较。语义边界仅在传入 `--bounds` 时按画板单位的绝对容差比较。触发器当前值不可读时为 null。标签、画面、文字排版以及内部状态机路径没有一一对应关系。命令行行为比较默认不验证像素，`diff --pixels` 单独比较固定 160×100 的精确 RGBA 哈希。
- 官方焦点状态没有稳定的控件编号。空语义树中两个输入框可能都报告有焦点。可分别监视它们的绑定值并输入测试文字来确认焦点实际落点。
- `--shrink` 保留首差的操作类型、观测字段、差异双方和可识别的节点路径。候选必须在全新实例通过重放。无法执行的删减不作为成功。只有在预算内验证过剩余每一步不能单独删除时，`minimal` 才为 true。它不保证全局最短。
- 探索按观察值合并状态，并用相同步长的无操作实例检查自动播放的影响。不会穷举所有时间、数值输入、遮挡、动画历史或隐藏状态。结合 `limitedBy`、缺失目标和执行错误判断覆盖范围。
- `diff`、`reach` 与 `coverage` 使用相同的有限候选集合。状态与事件沿用上面的时序规则：官方动作常在下一次推进生效，MoonBit 和 AOT 可立即更新，事件何时出现取决于后端。`diff` 默认比较同一后端上的两个素材，只有 `--against` 才混入运行时差异。
- 搜索报告只覆盖配置的深度、预算和候选值。`no-difference`、`not-found` 不是全局等价或不可达证明，`coverage` 是采样，不读取内部状态机分支。
