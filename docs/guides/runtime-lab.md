# Replay interactions in Rive Lab

English | [简体中文](runtime-lab.zh-CN.md)

Build once at the repository root with the MoonBit and Node.js requirements from [README](../../README.md).

```sh
npm ci --ignore-scripts
npm run lab
```

Open `_build/lab/index.html` directly. The workbench includes built-in examples, the MoonBit player, optional official Web SDK and local compiler, and works offline after building. The root `index.html` remains the MoonBit-only offline preview. The Lab interface is Chinese, so quoted labels below are the visible controls.

## Verify one path across three runtimes

1. Open sample `山湖天色` (mountain-lake sky) and click the Dawn, Day or Night icon, or Tab to Dawn, Day and Night and press Enter or Space. Watch `mode` and the operation record.
2. Choose `官方` (Official) or `AOT`. The workbench creates a new instance and replays to the current step. Check `并排对照` (compare side by side) to send later operations to both sides. AOT and MoonBit compare against `官方`, while `官方` compares against MoonBit.
3. Click `探索路径` (Explore paths). From the start it dispatches semantic actions and pointer clicks. Three starts and three targets give nine combinations with two paths each. A check means both paths end on the target. Click a cell to replay its pointer path. If the start already selected the target, final selection alone cannot prove a click occurred.
4. Click `像素差异` (Pixel diff) to inspect the current frame. Orange marks pixels where any RGBA channel differs by more than 8 at the current canvas resolution. Antialiasing, fonts and environment may cause small differences.

![The workbench playing the sky example with one standalone module and exploration results for three starts to three targets](../reference/lab.webp)

Runtime and compile target are independent. `MoonBit` uses the existing JS or Wasm-GC bridge, `官方` uses local `@rive-app/canvas-advanced`, and `AOT` generates a standalone module for the current file and mode. Failed compilation keeps the current frame and record usable. Inputs, text and semantic actions may apply at different times. By default state aligns at explicit advances and reads. To see intermediate differences, check `定位时也比较输入后的瞬时状态` (also compare immediate state after inputs when locating).

## Find a one-frame problem

Choose sample `脉冲信标` (pulse beacon) and click `扫描时序` (Scan timing). At each time the workbench creates two fresh instances, derives artboard coordinates from one semantic target and sends the same pair to both sides. Use `指针点击` (pointer click), `按住 16 ms` (hold 16 ms) or `语义点击` (semantic click) to compare hit areas and timing. Set `起点 ms`, `终点 ms` and `间隔 ms`, then click `重新扫描` (rescan).

Click an orange time or `重放首差` (Replay first difference, labeled with its time) to load its record. `定位分歧` (Locate divergence) shows the first differing field, and `载入缩减记录` (Load shrunk record) shows which steps are required. The tool preserves observable differences without deciding which runtime is correct. If it finds none, check the scan range, interval and watched fields.

You can open the generated `_build/lab/pulse-replay.html`, which already contains one scan record. The same input is saved in `_build/lab/pulse.json`, and the CLI check below exits 1 on a difference:

```sh
node tools/lab.mjs compare @pulse _build/lab/pulse.json --shrink
```

## Step back and try another input

Select a history step or drag the timeline to replay from the start to that point. Play consumes later actions using recorded logical time, and at the end adds new time steps. Editing an input after stepping back creates a branch, and `切回原分支` (Switch to original branch) restores the previous record. Export saves only the current prefix.

The canvas records primary pointer down, drag, release and wheel. Checking `记录悬停和移出` (Record hover and leave) also adds ordinary mouse moves. Clicking the canvas records key down and release, and Tab moves between page controls. `键盘与输入` (Keyboard and input) contains `上一焦点` (previous focus), `下一焦点` (next focus) and `取消焦点` (clear focus) for artboard focus, plus test text entry. Semantic controls prefixed `聚焦` (Focus) request focus when supported, and focus still steps without semantic nodes. `操作后播放过渡` (Play transition after action) adds a short following span of time steps.

## Choose what to take away

| Goal | Action | Contents |
| --- | --- | --- |
| Rerun in CI or another tool | `导出 JSON` (Export JSON) | File digest, selection, watched fields, operation order and time steps. Requires the same asset |
| Hand a problem to a reviewer | `保存复现页` (Save repro page) | One HTML with workbench, asset, record and runtime. Opens at the same point and supports further locating or branching |
| Embed in a web page | `AOT` → `下载 .mjs` (Download .mjs) | Subset-checked standalone module with drawing and interaction code, without an SDK |
| Try on a device without a dev setup | `AOT` → `导出控件页` (Export control page) | Small HTML with controls, inputs and playback, starting from the initial state |

Repro pages and control pages contain executable code, so open only trusted HTML. Records and repro pages may contain raw input text, bound values or original design files. Never use real passwords. Built-in assets are `_build/lab/sky.riv` and `pulse.riv`. See [interaction records](../reference/interaction-records.md), [standalone modules](../reference/compiled-modules.md) and [upgrade checks](sdk-upgrade.md) for formats and limits.
