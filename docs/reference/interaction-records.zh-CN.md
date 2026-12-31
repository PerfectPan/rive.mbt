# 交互记录与命令行

[English](interaction-records.md) | 简体中文

首次比较请看[比较两版素材](../guides/compare-assets.zh-CN.md)。运行 `node tools/lab.mjs --help` 查看命令列表，或用 `node tools/lab.mjs diff --help` 查看单个命令的选项和上限。命令读取本地文件。记录可能含有输入原文和绑定值，请使用模拟数据。

## 录制一条检查

这个会话选择 Night、应用待处理的变更并检查绑定值。接着在官方 SDK 和独立模块上重放，再比较 MoonBit 与官方 SDK。

```sh
printf '%s\n' '{"op":"act","target":{"label":"Night","role":12}}' \
  '{"op":"advance","seconds":0}' \
  '{"op":"expect","kind":"value","path":"mode","equals":"Night"}' \
  | node tools/lab.mjs session @sky --save _build/night.json
node tools/lab.mjs replay @sky _build/night.json --runtime official
node tools/lab.mjs replay @sky _build/night.json --runtime aot
node tools/lab.mjs compare @sky _build/night.json
```

用 `diff` 比较两个素材，用 `compare` 比较同一素材在两个运行时的表现。`--runtime official` 通过[预检](../../packages/lab/guard.mjs)后使用本地 SDK。`--runtime aot` 只接受[可编译的控件](compiled-modules.zh-CN.md)。

## 解读结果

| 退出码 | 含义 |
| --- | --- |
| 0 | 操作成功。搜索只覆盖报告中列出的选择和采样动作。 |
| 1 | 比较发现差异、`reach` 未达到目标，或 `mutate` 发现记录漏检的变化。 |
| 2 | 请查看诊断信息。命令执行失败、断言失败或证据不足。 |

常规命令在标准输出写入一个 JSON 对象。`session` 对每行 JSON 返回一条响应，[`tui`](../guides/terminal-binding.zh-CN.md) 输出终端画面。请分开处理标准错误，并在判断结果前检查 `limitedBy`、失败和跳过的项目。

使用 `diff --all` 时，批次未完成的退出码优先于发现差异。详见[分项报告](../guides/compare-assets.zh-CN.md#检查多个画板)。共享的 `--total-budget` 包括初始检查、打开失败、缩减步骤和复核重放。`--budget` 则单独限制每组选择生成的操作序列数。

## 记录格式

[v1 格式定义](../../packages/lab/trace.mjs)列出操作、字段和限制。保存记录时会把操作和选择绑定到源文件摘要。换文件重放会失败。用 `--save` 和 `--save-peer` 同时保存差异两侧的记录时，请指定两个不同的新路径。

- 保留每一次 `advance` 的顺序，包括零秒推进。用 `observe` 只读。事件可能在下一步消失。
- 同名控件可用标签、角色和祖先路径区分。重新载入后不能继续使用上次的节点键。
- 使用 `--watch path:kind` 监视绑定属性。多次指定会以新列表替换记录中的列表。用 `expect` 校验预期，操作送达本身无法确认结果。

### 记录颜色变化

使用 `kind: "color"` 时，颜色写成小写的 CSS 色值 `#rrggbbaa`，八位都要填写。最后两位表示不透明度，`00` 为全透明，`ff` 为完全不透明。以下示例把名为 `ink` 的颜色属性设为半透明蓝色，再检查全部四个通道。

```json
{
  "version": 1,
  "watch": [{ "path": "ink", "kind": "color" }],
  "steps": [
    { "op": "set", "path": "ink", "kind": "color", "value": "#66ccff80" },
    { "op": "advance", "seconds": 0 },
    { "op": "expect", "kind": "value", "path": "ink", "equals": "#66ccff80" }
  ]
}
```

命令行用 `--watch ink:color` 观察同一个值。直接调用[编译后的播放器](compiled-modules.zh-CN.md#颜色与-solo-序号绑定)时，传入对应的无符号 ARGB 数值 `0x8066ccff`。

## 搜索与覆盖范围

用 `reach` 寻找到达目标的操作，用 `coverage` 查看采样过的输入和事件，用 `mutate` 检查记录能否发现数值转场阈值的改动。没有符合条件的阈值时返回 `no-sites`，退出 2。

```sh
node tools/lab.mjs reach @gate --runtime official --goal '{"kind":"event","name":"Success"}' --assert-goal --save _build/success.json
node tools/lab.mjs replay @gate _build/success.json --runtime official
node tools/lab.mjs coverage @radio --number 0:93 --depth 1
```

`reach --save` 默认只保存操作路径。加上 `--assert-goal` 后，重放时如果缺少 `Success` 事件，测试就会失败。只有达到目标才会保存记录。

要验证记录能否发现阈值变化，可以先录一组刻意避开边界的输入。第一次 `mutate` 退出 1，`--discover` 会保存能发现变化的示例。加入这份记录后，第二次检查退出 0。改动只发生在内存中。

```sh
printf '%s\n' \
  '{"op":"input","index":0,"value":1}' \
  '{"op":"input","index":1,"value":1}' \
  '{"op":"advance","seconds":0}' |
  node tools/lab.mjs session @gate --runtime official --save _build/gate-coarse.json
node tools/lab.mjs mutate @gate _build/gate-coarse.json --discover --save _build/gate-witness.json --runtime official
node tools/lab.mjs mutate @gate _build/gate-coarse.json _build/gate-witness.json --runtime official
```

## 比较范围

默认在可观察的步骤对齐状态。有些输入要等下一次推进才生效。用 `compare --every-step` 检查中间状态。缩减时要求重放能复现指定差异。`minimal` 表示按缩减规则已不能再单独删除一步。

`diff --pixels` 在 160 × 100 画布上精确比较 RGBA。指针采样漏检时，`--hit-edges` 可在初始姿态的矢量轮廓附近增加采样。动画、遮罩或细描边可能仍需要明确的指针记录。发现差异后还要结合设计预期判断。
