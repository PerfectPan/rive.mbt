# 交互记录与命令行

先在仓库根目录运行 `npm ci --ignore-scripts` 和 `npm run build`。以下命令在本机读文件，不上传素材。内置的山湖和信标样本可以直接从终端操作。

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

## 命令

`node tools/lab.mjs <命令> <文件或样本> [记录.json] [选项]`。运行 `node tools/lab.mjs --help` 或 `node tools/lab.mjs sweep --help` 查看当前上限、选项和示例。内置名为 `@sky`、`@pulse`、`@signal`、`@airship`、`@radio`、`@orbit` 和 `@koi`。前两个由代码生成，其余样本由构建生成。

| 命令 | 用途和主要结果 |
| --- | --- |
| `inspect` | 读取画板、时间线、状态机名称、输入、运行时能力和当前快照。未列出语义动作时 `actions` 为 null。 |
| `session` | 一行请求对应一行响应。发送任意操作或下文的会话命令。结束时可保存 JSON。 |
| `replay` | 从新实例执行全部操作，`--until N` 只执行前 N 步。输出最终快照和每步返回值，可保存前缀。 |
| `compare` | 重放到第一处可比差异。`--against` 指定另一方，`--shrink` 在新实例上尝试删减，`--save` 保存缩减记录或首次不同的前缀。 |
| `explore` | 从指定前缀广度优先尝试语义动作、中心点击、布尔或触发器输入。`--grid N` 另试 N × N 个位置。输出观察到的状态和边，可保存首条有变化的路径。 |
| `sweep` | 在全新实例上一次推进到每个采样时刻，再用左侧的目标中心坐标点击两边。传 `--via semantic` 可改走语义操作。`--label` 指定标签。输出每个时刻的值、差异和操作，可保存首个分歧。 |

`--runtime` 可选 `moonbit`、`official` 或 `aot`。默认比较 MoonBit 和官方；扫描时默认从官方取坐标，再与 MoonBit 比较。`RIVE_BACKEND=js` 或 `wasm-gc` 只影响 MoonBit 的编译目标。官方工具用安装在本地的 Web SDK，无画布时跳过图片、音频，保留内嵌字体。AOT 在本地从输入文件编译，支持范围见[独立模块](compiled-modules.md)。

输出为 JSON，诊断写入标准错误。退出 0 表示命令成功，1 表示比较或时序扫描发现差异，2 表示请求或执行失败。扫描如果没有差异但部分时点缺少指定目标，结果为 `equal: null`，退出 2。对外部调用请检查退出码和报告内容。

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

保存时还会写入原始文件的 `sha256`。重放时若带摘要，文件内容必须一致。手写记录允许省略摘要，适合在不同文件上分别执行同一组断言。画板、输入、状态机和时间线编号均从 0 开始。没有记录和显式选择时，命令行依次选择首个状态机、首条时间线、静态画板。手写记录默认画板 0 和状态机 0；指定时间线时省略状态机，两者都传 −1 时表示静态。显式参数覆盖记录中的选择。

`watch` 是要读取的属性，类型可为 `boolean`、`number`、`string`、`enum`。命令行可重复传 `--watch path:kind`，整体替换列表。属性路径从默认绑定实例开始，可包含 `/`。使用[格式定义](../../lab/trace.mjs)检查支持的字段。未知字段、重复监视路径、非有限数、相互冲突的播放模式和超限记录会被拒绝。

| `op` | 其余字段和效果 |
| --- | --- |
| `advance` | `seconds` 在 0 至 86400 之间。恰好一次调用，禁止将多个小步合并成总时长。 |
| `observe` | 仅读取，保留待处理事件。与 `advance(0)` 不同。 |
| `act` | `target` 指定语义节点。`action` 为 `tap`、`increase` 或 `decrease`，默认 `tap`。 |
| `pointerMove`、`pointerDown`、`pointerUp`、`pointerExit` | `x`、`y` 是画板坐标。按下和松开可指定 `button`，0 为主键。 |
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
- 只比较共同可观察的信息。数值按 Float32 精度对齐，其他原始值严格比较。语义边界仅在传入 `--bounds` 时按画板单位的绝对容差比较。触发器当前值不可读时为 null。标签、画面、文字排版以及内部状态机路径没有一一对应关系。命令行行为比较不验证像素。
- 官方焦点状态没有稳定的控件编号。空语义树中两个输入框可能都报告有焦点。可分别监视它们的绑定值并输入测试文字来确认焦点实际落点。
- `--shrink` 保留首差的操作类型、观测字段、差异双方和可识别的节点路径。候选必须在全新实例通过重放。无法执行的删减不作为成功。只有在预算内验证过剩余每一步不能单独删除时，`minimal` 才为 true。它不保证全局最短。
- 探索按观察值合并状态，并用相同步长的无操作实例检查自动播放的影响。不会穷举所有时间、数值输入、遮挡、动画历史或隐藏状态。结合 `limitedBy`、缺失目标和执行错误判断覆盖范围。
