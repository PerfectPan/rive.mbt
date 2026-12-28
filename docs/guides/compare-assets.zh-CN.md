# 比较两版素材

[English](compare-assets.md) | 简体中文

使用源码时请先[构建项目](../../README.zh-CN.md#从源码构建)。使用完整下载包时，在解压目录执行 `npm ci --ignore-scripts` 即可。固定 SDK，便于把差异定位到素材改动。要比较 SDK 版本，请看 [SDK 升级检查](sdk-upgrade.zh-CN.md)。

## 选择检查范围

可以使用内置提交控件，也可以把 `@gate` 和 `@gate-next` 换成旧版和新版 `.riv` 路径。先核对画板和输入名称，索引从 0 开始。

```sh
node tools/lab.mjs inspect @gate --runtime official
node tools/lab.mjs diff @gate @gate-next --runtime official --board 0 --machine 0 --save _build/checkout.json
```

命令复现变化后退出 1。`reduced.first` 指出**保存下来的短记录**中首次出现差异的位置。本例将 `progress` 设为 `0.75`，触发 `submit`，再推进零秒。旧版返回 `["Success"]`，新版返回 `[]`。是否符合设计预期，需要由素材作者确认。

[Rive Lab](runtime-lab.zh-CN.md) 在**工具 → 版本对照**中提供同一组内置示例，也可以在浏览器里比较两个本地 `.riv` 文件。结果会标明是内置示例还是本地文件，绘制两侧结果，并且不会替换当前载入的场景。需要保存证据、检查 `--all` 或画板上的全部状态机时，请使用命令行。

## 检查多个画板

以下命令使用完整下载包中的双画板示例，也可以替换为自己的两份素材。旧版放在左侧。

```sh
node tools/lab.mjs diff before.riv after.riv --runtime official --all
```

示例中，默认比较只检查第一块画板 `Overview`，两版相同。加上 `--all` 后，`cases` 会列出第二块画板 `Checkout` 缺失的 `Success` 事件。

工具逐个检查画板上的状态机。没有状态机时检查每条时间线，两者都没有时检查静态姿态。默认比较交互行为，需要检查画面变化时加上 `--pixels`。

- **有差异**　查看 `reduced.first`。要重放时，把这一项的 `reduced.trace` 和 `peerTrace` 分别存为 JSON 文件，前者用于旧版，后者用于新版。
- **无法比较**　查看 `mismatch` 中的位置和两侧的值。先核对画板名称和输入顺序，再判断是否发生了改名。
- **未检查或证据不足**　检查 `limitedBy` 和 `budget`。只要存在未完成的项目，即使其他项目发现差异，整批也退出 2。可缩小范围或提高对应预算。

## 复查同一组操作

把生成记录的原件放在左侧。先用原件和自己对照，再换成候选文件。`--depth 0` 表示只检查已保存的操作，不再搜索其他动作。

```sh
node tools/lab.mjs diff @gate @gate _build/checkout.json --depth 0 --runtime official
node tools/lab.mjs diff @gate @gate-next _build/checkout.json --depth 0 --runtime official
```

同版对照退出 0，两版比较退出 1。单文件 `replay` 只要能执行完没有断言的记录，就可能返回成功，即使预期事件没有发生。需要比较两版结果时使用 `diff`，需要验证业务要求时添加[明确的断言](../reference/interaction-records.zh-CN.md)。

这个样本中，官方 SDK 在推进零秒时报告事件，MoonBit 可能在输入时就报告事件。比较两版素材时，请使用同一后端生成的操作步骤。

## 保留复现依据

把 JSON 输出、原素材版本和 SDK 版本一起保留。`--save` 仅在有可保存的记录时创建新文件，重跑时请换一个路径。分享前检查录入的文字和绑定值。[Rive Lab](runtime-lab.zh-CN.md) 可以导出离线复现页。
