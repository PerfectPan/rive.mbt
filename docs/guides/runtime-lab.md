# Replay interactions in Rive Lab

English | [简体中文](runtime-lab.zh-CN.md)

Open `_build/lab/index.html` after unzipping the toolkit or [building from source](../../README.md#build-from-source). This page bundles the official SDK for offline comparison. The simpler `index.html` in the repository root uses only the MoonBit player.

When a local file's default state machine relies on embedded scripts, Lab selects another supported machine, the first timeline or the static board and keeps a notice showing the board, machine, reason and current mode. The scripted machine stays in the mode selector as disabled; choose another supported mode directly. Imported recordings, replay pages and explicit mode choices keep their exact board, machine and clip and never substitute another mode; a failed switch leaves the previous view, selectors and recording intact. Valid timelines or the static board may contain no drawable shapes (0 draws), so an opened mode is not a guarantee of visible content. When the MoonBit view draws zero commands, Lab shows “当前帧没有可绘制的图形” below the canvas until a frame has drawable content.

## Compare the same click

1. Choose `山湖天色` and click Night. Check that `mode` changes and the timeline records your input.
2. Enable `并排对照` to compare against the official player. Changing runtimes replays the steps to your current position in a fresh instance.
3. Choose `探索路径` to compare a semantic action with a pointer click. If the target was already selected, the final value alone cannot confirm that the click worked.

![Sky selection and explored paths](../reference/lab.webp)

## Isolate a timing difference

Open `脉冲信标` and choose `扫描时序`. Select an orange sample, then `定位分歧` and `载入缩减记录`. Compare a press lasting 16 ms with a semantic tap. An input may apply immediately in one runtime and on the next advance in another.

To reproduce the bundled example, open `_build/lab/pulse-replay.html` or run this command. Exit 1 means the sampled behavior differs.

```sh
node tools/lab.mjs compare @pulse _build/lab/pulse.json --shrink
```

## Share a reproduction

Move back to the last useful step before exporting. Editing earlier input creates a branch. `切回原分支` restores the previous recording.

| Export | Recipient needs | Includes |
| --- | --- | --- |
| `导出 JSON` | Matching asset and [CLI](../reference/interaction-records.md) or Lab | File digest and recorded steps through the selected step |
| `保存复现页` | Browser | Executable HTML with the asset, runtimes and recording |
| [AOT](../reference/compiled-modules.md) | Browser or JS host | A standalone control starting at its initial state |

Only open HTML you trust. Recordings can contain text and binding values, even from masked fields. Use synthetic input and check redistribution rights before sharing the asset.
