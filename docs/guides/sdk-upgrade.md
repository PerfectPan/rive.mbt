# 升级官方 SDK 前检查素材

项目可以继续使用官方播放器。这两个实验直接比较同一份文件在两个官方 Web SDK 上的结果。指针检查回答“用户在哪里操作会得到不同的值”，布局检查回答“逐个改变哪个属性会影响这处画面变化”。

先运行 `npm ci --ignore-scripts` 和 `npm run build`。如果已有两份可信的 `@rive-app/canvas-advanced` 解包目录，直接传给 `--base` 和 `--candidate`。下面用一次性目录准备发布过的版本。联网步骤仅用于获取指定 npm 包。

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

工具会运行所选 SDK 的 JavaScript 和 Wasm，只使用自己信任的本地目录。省略 `--candidate` 时使用仓库已安装版本。测试在子进程运行，禁用 CDN，输入限 16 MiB。素材必须能由本地解码器完整读取，脚本和着色器记录不交给 SDK。不要从不明来源获取可执行文件。

## 找出失效的热区

把本地文件名换成实际路径。默认测试画板 0、状态机 0，先推进一次 1 秒。旧版和候选版依次尝试相同的 16 列 × 8 行网格。

```sh
node tools/upgrade.mjs pointer app.riv \
  --base "$sdk_dir/2.25.2/package" --candidate "$sdk_dir/2.25.3/package" \
  --save _build/pointer.json
```

每个点使用独立的画板与状态机。在移动、按下、松开之后分别推进 16 毫秒。工具同时运行一条时钟相同、没有指针的对照序列。报告的 `baseActive` 和 `candidateActive` 是输入值或事件队列相对无操作对照发生变化的采样点数。它们不能代表全部命中区域。

如果发现差异，报告中的 `points` 会列出坐标和首个观测变化。`--save` 只在找到可重复的差异后创建新文件，不覆盖已有文件。可单独回放删减后的记录。

```sh
node tools/upgrade.mjs pointer app.riv \
  --base "$sdk_dir/2.25.2/package" --candidate "$sdk_dir/2.25.3/package" \
  --replay _build/pointer.json
```

更换 `--board`、`--machine`、`--columns`、`--rows` 或 `--steps` 重新搜索。网格最多 512 点。回放使用记录内的选择、时间和原始文件摘要。只比较两边都能读取的输入与事件。不会自动验证 DOM 坐标换算、浏览器事件监听、像素、隐藏层状态或设备触摸手感。

在 [rive-wasm #404](https://github.com/rive-app/rive-wasm/issues/404) 附件中的 `01-producthub.riv` 上，默认网格在 2.25.2 得到 12 个有响应的位置，在 2.25.3 得到 0 个。首个可复现变化只需推进 1 秒，再将指针移至画板坐标 `(300, 1012.5)`。`gum_button_over` 在两侧分别为 1 和 0。反向比较时两值互换，同版本回放一致。这里验证的是低层状态机输入变化。

## 判断哪个布局属性会改变差异

```sh
node tools/upgrade.mjs layout app.riv \
  --base "$sdk_dir/2.39.2/package" --candidate "$sdk_dir/2.40.0/package" \
  --board 0 --steps 0
```

使用 Canvas 2D 对比最后一帧。默认选择首个状态机，无状态机时使用静态画板。传 `--machine none` 强制使用静态画板。`--steps` 接受以逗号分隔的秒数，最多 60 步且合计不超过 10 秒。比较时保持画板、模式、绑定、尺寸和时间步一致。缺失必要资源、空白对照、绑定能力不匹配和重复执行不稳定都需要单独处理。

查看 `original` 的差异像素数、外接矩形与两幅 RGBA 图像的摘要。工具用 [MoonBit 记录位置](../../inspection/layout.mbt)列出文件中非零的 `LayoutComponent.x` 和 `y`。每轮只在原始字节的新副本中将一处置零，重新绘制两侧，最后重新加载原件核对稳定性。

- `trials` 给出对象序号、名称、原值、字节偏移和试验结果。`eliminated` 表示该次归零消除了观测差异，`reduced` 表示差异像素数下降。差异像素数量相同也可能是不同区域。
- 候选按整个文件的顺序排列，包含未选中的画板。每页最多 16 个，用 `--offset` 传入上一页的 `nextOffset`，直到它为 null。每个候选中的 `offset` 是原始文件的字节位置，不能拿来翻页。
- 不会自动修改资产。改变某个字段能影响结果，也可能是内容对新版本行为的合理依赖。请在编辑器中确认预期，尤其是存在多个共同作用的属性时。

在 [rive-runtime #119](https://github.com/rive-app/rive-runtime/issues/119) 的 `minimal_repro.riv` 上，2.39.2 和 2.40.0 原始帧有 27,423 个不同像素。将对象 14 的 x 从 94.5 改为 0 后，两版输出一致。另一份固定样本 `quiet_hosting_rows.riv` 的前两个画板分别有 512 和 400 个像素变化，后两个无变化。将 Tag Strip 的 x 从 60 归零后前两个画板的差异也消失。两份文件都属于布局平移这一类。

## 在 CI 中使用

`node tools/upgrade.mjs --help` 可查选项。每次运行限 30 秒。标准输出是单个 JSON 对象。退出 0 对应 `equal`，1 对应 `different`，2 对应 `inconclusive` 或 `error`。将差异和证据不足留给不同处理步骤，不要把没有观察到任何响应当成升级成功。
