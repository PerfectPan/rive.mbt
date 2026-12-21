# 升级官方 SDK 前检查素材

[English](sdk-upgrade.md) | 简体中文

项目可以继续使用官方播放器。这两个实验直接比较同一份文件在两个官方 Web SDK 上的结果。指针检查找出操作得到不同值的位置，布局检查找出哪个属性变化会影响画面差异。

先运行 `npm ci --ignore-scripts` 和 `npm run build`。把两份可信的 `@rive-app/canvas-advanced` 解包目录传给 `--base` 和 `--candidate`。下面用固定发布版本作为例子，在临时目录准备它们，联网步骤只用于获取指定 npm 包。

```sh
sdk_dir=$(mktemp -d)
for version in 2.25.2 2.25.3 2.39.2 2.40.0
do
  mkdir "$sdk_dir/$version"
  (
    cd "$sdk_dir/$version" &&
    archive=$(npm pack --silent --ignore-scripts "@rive-app/canvas-advanced@$version") &&
    tar -xzf "$archive"
  )
done
```

工具只从可信本地目录运行所选 SDK 的 JavaScript 和 Wasm。省略 `--candidate` 时使用仓库已安装版本。测试在子进程中禁用 CDN，输入上限 16 MiB。本地解码器必须能完整读取素材，脚本和着色器记录不会交给 SDK。不要从不明来源获取可执行文件。

## 找出失效的热区

把 `app.riv` 换成实际文件。默认使用画板 0、状态机 0，先推进 1 秒，再在旧版和候选版上尝试相同的 16 列 × 8 行网格。

```sh
node tools/upgrade.mjs pointer app.riv \
  --base "$sdk_dir/2.25.2/package" --candidate "$sdk_dir/2.25.3/package" \
  --save _build/pointer.json
```

每个点使用独立实例，在移动、按下和松开后分别推进 16 毫秒，同时运行一条无指针的对照序列。`baseActive` 和 `candidateActive` 是输入值或事件队列相对对照发生变化的采样点数，不代表完整命中区域。

发现差异时，`points` 列出坐标和首个观测变化。`--save` 只在找到可重复差异后创建新文件，不覆盖已有文件。可单独回放缩减记录：

```sh
node tools/upgrade.mjs pointer app.riv \
  --base "$sdk_dir/2.25.2/package" --candidate "$sdk_dir/2.25.3/package" \
  --replay _build/pointer.json
```

更换 `--board`、`--machine`、`--columns`、`--rows` 或 `--steps` 可重新搜索。网格最多 512 个点。回放使用记录中的选择、时间和源摘要，只比较两边都能读取的输入与事件，不验证 DOM 坐标换算、浏览器监听、像素、隐藏层状态或触摸手感。

以 [rive-wasm #404](https://github.com/rive-app/rive-wasm/issues/404) 附件 `01-producthub.riv` 的固定版本为例，默认网格在 2.25.2 找到 12 个响应位置，在 2.25.3 找到 0 个。首个可重复变化推进 1 秒并把指针移到 `(300, 1012.5)`，两侧 `gum_button_over` 分别为 1 和 0，反向比较互换，同版本回放一致。这里只验证低层状态机输入变化。第一个指针示例可能在 `warnings` 中提示没有 WebGL，其断言只基于输入。

## 判断哪个布局属性会改变差异

```sh
node tools/upgrade.mjs layout app.riv \
  --base "$sdk_dir/2.39.2/package" --candidate "$sdk_dir/2.40.0/package" \
  --board 0 --steps 0
```

用 Canvas 2D 比较最后一帧。默认选择首个状态机，没有时使用静态画板，`--machine none` 强制使用静态画板。`--steps` 接受逗号分隔的秒数，最多 60 步且合计不超过 10 秒。两边保持相同的画板、模式、绑定、尺寸和时间步。缺失资源、空白对照、绑定能力不匹配和重复不稳定需单独处理。

`original` 报告差异像素数、外接矩形和 RGBA 摘要。[MoonBit 记录位置](../../rive/inspection/layout.mbt)列出非零的 `LayoutComponent.x` 和 `y`。每轮只在原始字节的新副本中把一处置零，重绘两侧，再重新加载源文件核对稳定性。

- `trials` 给出对象序号、名称、原值、字节偏移和结果。`eliminated` 表示归零消除了观测差异，`reduced` 表示差异像素减少，但相同数量也可能位于不同区域。
- 候选按文件顺序排列，包含未选中的画板。每页最多 16 项，`--offset` 传入上一页的 `nextOffset`，直到为 null。候选的 `offset` 是字节位置，不是翻页编号。
- 工具不会自动修改素材。改变某个字段可能影响结果，同时也可能是新版行为下的有效内容。请在编辑器中确认预期，尤其是多个属性共同作用时。

以 [rive-runtime #119](https://github.com/rive-app/rive-runtime/issues/119) 附件的固定版本为例，`minimal_repro.riv` 在 2.39.2 和 2.40.0 之间有 27,423 个差异像素，把对象 14 的 x 从 94.5 归零后两版输出一致。另一份是独立来源的固定上游样本 `tests/unit_tests/assets/quiet_hosting_rows.riv`，其前两个画板分别有 512 和 400 个差异像素，后两个无变化，把 Tag Strip 的 x 从 60 归零后前两个差异也消失。两份文件都属于布局平移。

## 在 CI 中使用

运行 `node tools/upgrade.mjs --help` 查看选项。每次运行限 30 秒，标准输出是单个 JSON 对象。退出 0 为 `equal`，1 为 `different`，2 为 `inconclusive` 或 `error`。请分别处理差异和证据不足，不要把未观察到响应当作升级成功。
