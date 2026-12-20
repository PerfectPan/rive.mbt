# rive.mbt

用 MoonBit 读取 Rive 7.x 文件，驱动动画与状态机，输出可交给不同渲染器的帧数据。播放器核心只依赖 MoonBit 标准库。

**Rive Lab** 可以把一次操作交给 MoonBit、官方 Web 运行时或独立编译模块，重放到第一处差异。应用可以保留官方 SDK，直接用现有素材检查升级影响。对支持的固定控件，还可以导出无需安装运行时的 JS 或 HTML。

![Rive Lab 用三个语义按钮切换山湖天色，并自动验证九种选择路径](docs/reference/lab.webp)

## 先试一条交互

安装 [MoonBit](https://www.moonbitlang.com/download/) 和 Node.js 20 或更高版本。推荐用 Node 26 覆盖两种宿主后端。已验证的 MoonBit 编译器版本为 `1.0.0-rc2+ca74ebe6d`。

```sh
npm ci --ignore-scripts
npm run lab
```

| 直接打开本地文件 | 可以做什么 |
| --- | --- |
| `_build/lab/index.html` | 在山湖画面点击月亮，切换运行时。选择「探索路径」查看语义和指针操作是否选中同一标签。 |
| `_build/lab/pulse-replay.html` | 查看构建时实测的按钮点击，选择「定位分歧」尝试缩减操作，再用「像素差异」检查当前帧。 |
| `_build/lab/sky.html` | 单独运行三档天空控件，试试键盘和点击。旁边的 `sky.mjs` 可独立集成。 |
| `index.html` | 用完整 MoonBit 播放器看动画、骨骼、布局、数据绑定和事件。 |

[工作台操作与复现页](docs/guides/runtime-lab.md) · [Agent、命令行与记录格式](docs/reference/interaction-records.md) · [比较两版官方 SDK](docs/guides/sdk-upgrade.md) · [AOT 编译范围](docs/reference/compiled-modules.md) · [终端绑定与 TUI](docs/guides/terminal-binding.md)

```sh
node tools/lab.mjs explore @sky --runtime official
node tools/lab.mjs replay @pulse _build/lab/pulse.json
node tools/compile.mjs examples/signal.riv -o _build/switch.mjs
node tools/compile.mjs examples/koi.riv --machine 0 -o _build/koi.html --html
```

完整播放器能打开的文件中，只有受支持的矢量子集能编译。要对照锦鲤画面，在 Rive Lab 选择「锦鲤游弋」，切到 AOT 并勾选「并排对照」，即可同时观察官方与本模块中三条鱼的嵌套时钟和蒙皮变形；也可以运行上面的命令行生成可独立打开的 `_build/koi.html`。脚本、任意数据绑定等仍超出范围的记录会被明确拒绝。运行时观测一致也不代表每个像素相同。对比口径见[验证说明](docs/development/verification.md#交互工作台与独立模块)。

## 搜索差异与终端视图

运行 `npm ci --ignore-scripts && npm run build` 后，可从仓库根目录查看差异或终端帧。完整参数、限制、回放、同文件对照、目标搜索和采样覆盖示例见[记录格式与命令行](docs/reference/interaction-records.md)，终端宿主和按键见[终端绑定与 TUI](docs/guides/terminal-binding.md)。

```sh
node tools/lab.mjs diff @gate @gate-next --runtime official \
  --save _build/gate-old.json --save-peer _build/gate-new.json
node tools/lab.mjs tui @sky --once --cols 64 --rows 20
```

`diff` 报告差异时退出 1，并创建两条步骤相同、各自绑定对应文件摘要的 v1 记录。差异搜索还可加 `--pixels` 比较固定 160×100 的精确 RGBA 哈希，`--hit-edges` 补充形状边缘候选，用法见[命中边缘采样](docs/reference/interaction-records.md#命中边缘采样)。

`mutate` 用现有记录检查数值过渡阈值的一步改动能否被发现，详见[检查记录能否测出阈值改动](docs/reference/interaction-records.md#检查记录能否测出阈值改动)。

## 打开离线预览

只需要原有播放器时，安装依赖后运行 `npm run build` 即可。普通预览不内置官方 SDK。

![同一帧的锦鲤，左侧为原画，右侧叠加了 18 节骨骼](docs/reference/koi.webp)

双击生成的 `index.html`。页面、播放器和五个原创示例在一个文件里，无需启动服务器。拖入本地 `.riv` 即可打开，文件上限为 16 MiB。页面不上传文件，也不会自动下载字体或图片。遇到坏文件时保留此前能播放的画面。

页面在支持 Wasm-GC 和 JavaScript 字符串内置函数的浏览器中使用 Wasm-GC 桥接，否则自动回退到 JS 桥接。地址后加 `?backend=js` 或 `?backend=wasm-gc` 可以指定后端；显式指定不可用的后端会报错。

如果画板定义了可交互滚动区域，把指针放在区域内滚动滚轮，或按住主键拖动内容。只有画板接收滚轮输入时，预览页才会阻止浏览器滚动。按住 Ctrl 滚动仍交给浏览器缩放。

单击画布或按 Tab 进入画板。用 Tab 和 Shift+Tab 在可聚焦的控件之间移动。选中输入框后可以输入和粘贴文字，暂停时也能编辑。即使画面上只显示圆点，「数据绑定」仍可能显示原文，请勿输入真实密码。

打开带有[图片属性](docs/reference/runtime.md#图片属性)的文件后，在「数据绑定」里选择文件中的另一张图片，或选择「无图片」清空。点击「复原」会一起重置当前模型的其他修改。

画板提供可用操作时，侧栏会显示「语义操作」。可以按名称触发点击、增加或减少，查看选中或展开状态。没有场景控件持有焦点时，空格切换播放，左右方向键逐帧查看。

| 示例 | 可以试的操作 |
| --- | --- |
| [锦鲤游弋](tools/artboards/koi.mjs) | 打开「显示骨骼」，观察三条鱼的独立时钟、关节和尾鳍。切换到子画板可单独查看一条鱼。 |
| [调频电台](tools/artboards/radio.mjs) | 拖动频率到 93 MHz。88 和 98 MHz 两个姿态各占 50%，指针随权重变化。 |
| [飞艇巡航](tools/artboards/airship.mjs) | 点击飞艇，观察昼夜切换时飞行层的时钟仍在推进。 |
| [环星轨道](tools/artboards/orbit.mjs) | 暂停后拖动时间轴，或用左右方向键逐帧检查轨道。 |
| [脉冲开关](tools/artboards/signal.mjs) | 关闭自动触发，单击开关并观察过渡。 |

## 在 MoonBit 中使用

仓库名为 `rive.mbt`，本地模块名为 `PerfectPan/rive`。开发时将本检出和调用项目放在同一个 `moon.work` 中，在调用项目的 `moon.mod` 声明 `"PerfectPan/rive@0.1.0"`，在 `moon.pkg` 导入 `"PerfectPan/rive/player"`。可直接参考[独立调用方测试](test/consumer_test.mbt)及其[工作区配置](tools/check-consumer.mjs)。

以下示例接收构建生成的 `examples/radio.riv` 字节，把频率设置为 93 MHz，然后推进一帧。`npm run test:consumer` 会在独立模块中编译这段代码，检查两个相邻姿态的权重是否各为 50%。

```mbt check
///|
fn tune(data : Bytes) -> @player.Picture raise {
  let movie = @player.load(data)
  let player = movie.play(board=0, machine=0)
  player.input(0, 93.0)
  player.advance(1.0 / 60.0)
  player.picture()
}
```

`picture.draws` 是有序绘制指令，`picture.bones` 给出关节和骨骼端点，`picture.contributions` 记录混合权重。接入交互时可参考[宿主输入指南](docs/guides/host-input.md)中的坐标换算示例。完整接口见[运行时说明](docs/reference/runtime.md)。

## 验证兼容性

```sh
npm run verify
```

完整验证需要 Git 检出、本地 C 编译器和 Python 3.9 或更高版本。首次运行会在仓库外获取固定版本的 [Rive 参考实现](https://github.com/rive-app/rive-runtime/tree/8f65f9129ea55002c5021a4c631a1642368de7c2)。也可以[复用本地检出](docs/development/verification.md#上游版本与素材)。只想检查 MoonBit 核心时可运行 `npm run verify:core`，无需下载上游样本或安装 npm 依赖。

- **导入测试**按官方 C++ 的结果核对 647 份文件，其中 646 份应载入，1 份应拒绝。还会比较画板名称、尺寸以及时间线和状态机名单。
- **行为测试**在 JS、Wasm-GC 和 Native 上验证核心和独立调用方。宿主测试在 JS 和 Wasm-GC 桥接上各跑一遍，遍历每个有效画板、每条时间线和每个已支持的状态机，单列仍不支持的功能。
- **像素测试**使用官方 Web 运行时作对照，检查 18 份上游文件中的 180 个采样帧。其他场景分别验证几何、事件、数据或像素。官方运行时用于测试和单独构建的工具。

[画笔羽化](docs/reference/runtime.md#画笔羽化)使用 Canvas 2D 滤镜。浏览器缺少相关能力时，预览会提示并显示普通填充和描边。

文件能载入并不保证每项特效都能还原。当前不执行文件内脚本，部分列表、滚动、交互与文字特效仍有限制。浏览器的字体回退和排版也可能影响结果。详见[验证方法与范围](docs/development/verification.md)。

开发和排查问题时，可从[文档索引](docs/README.md)、[运行时架构](docs/architecture/overview.md)和[贡献指南](CONTRIBUTING.md)开始。项目采用 [MIT 许可证](LICENSE)，上游材料见[第三方声明](THIRD_PARTY_NOTICES.md)。
