# Replay interactions in Rive Lab

English | [简体中文](runtime-lab.zh-CN.md)

Open [Rive Lab online](https://perfectpan.github.io/rive.mbt/lab/). For offline use, open `_build/lab/index.html` in the [extracted toolkit](../../README.md#browser-tools-and-cli) or a [local build](../../README.md#build-from-source). This page bundles the official SDK for offline comparison. The simpler `index.html` in the repository root uses only the MoonBit player.

When a local file's default state machine relies on embedded scripts, Lab selects another supported machine, the first timeline or the static board and keeps a notice showing the board, machine, reason and current mode. The scripted machine stays in the mode selector as disabled; choose another supported mode directly. Imported recordings, replay pages and explicit mode choices keep their exact board, machine and clip and never substitute another mode; a failed switch leaves the previous view, selectors and recording intact. Valid timelines or the static board may contain no drawable shapes (0 draws), so an opened mode is not a guarantee of visible content. When the MoonBit view draws zero commands, Lab shows “当前帧没有可绘制的图形” below the canvas until a frame has drawable content.

## Start with a featured sample

Use the moon or sun button to switch between light and dark. The frame picks up color from built-in samples. Local files and side-by-side comparisons use a neutral frame. Enable reduced motion or reduced transparency in the system settings to limit these effects where the browser supports those preferences.

Select the **Rive Lab** logo in the header to return to the project showcase. If you have a recording or backup branch, cancel the prompt to export your work first. When you open Lab or a replay from disk, the link opens the online showcase in a new tab and keeps the local page open.

Lab opens on `极光观测站`. The sample shelf offers `极光观测站`, `珊瑚潮汐` and `铸造车间`. Use the playback control or the controls on the scene to start; semantic and input controls appear under `语义与输入` (on narrow screens the `交互` link jumps there). Older examples such as `山湖天色` and `脉冲信标` are in **更多样本**.

All built-in samples support **AOT** in their default mode. In a local build, choose **更多样本** → `脉冲信标` and keep **状态机 · Pulse**. The timeline mode rejects AOT. Click the coral rounded rectangle or the `Pulse` semantic button. The ring turns mint and `lastPressed` becomes `pulse`. At 1.50 s both scale axes reach zero, so pointer clicks miss while semantic tap still switches the ring. Switch **运行时** → **AOT** to replay the recorded steps at the same position, or choose **静态编译** → **编译当前控件** to generate and download the control independently.

To try a color change, open **更多样本** → **双生水母**. Keep the state machine selected and switch **运行时** to **AOT**. In **语义与输入**, set **荧光** to `#ffcc4480` and press Tab. Change **水母** from `0` to `1` and press Tab again. The pale yellow light moves from left to right. Click step 2 to bring it back to the left, then step 4 to see it on the right. Switch to MoonBit or the official SDK to replay the same steps. See [color records](../reference/interaction-records.md#record-a-color-change) for the file format.

To inspect fixed layout, open **更多样本** → **旅行图鉴**, then select **静态编译** → **编译当前控件**. Expand **布局框**. The list shows the artboard grid and six pictures. Download the HTML, open it offline and select **帆影** from **查看布局**. Its box is 240 × 210 at (240, 0). Switch back to the first option to hide the outline.

In `珊瑚潮汐`, choose `风暴`, tap `投喂` and advance a frame, then select **AOT** under **运行时** to replay. If compilation fails, the runtime panel explains why and Lab keeps the current view and recording.

When the compiled control uses [pointer entry or exit](../reference/compiled-modules.md#pointer-entry-movement-and-exit), switching to **AOT** enables **记录悬停和移出** by default. Turn it off to omit free pointer movement from the recording. Lab remembers your choice when switching runtimes or seeking in the same machine. Advance a frame or press **播放** to inspect a timed transition.

Choose **更多样本** → **深夜花店**, select **AOT** and press **播放**. The lit window moves every 1.5 seconds. Hover over it or tap it to turn the light and the center of the flower sign green. Try the previous window again after the light moves. In the toolkit, open `examples/florist.html` directly, or import `examples/florist.json` in Lab with this sample selected to replay 85 steps.

## Scroll and selectors

Ordinary mouse wheel and touch panning scroll the page and add no trace steps, even when a scene supports scrolling. Hold **Alt/Option** while wheeling over an interactive board to scroll the board when it accepts the gesture; Ctrl/Command zoom and browser shortcuts stay native. A touch pan is not recorded as a click; only a completed tap or horizontal gesture adds pointer steps.

Board and playback-mode menus are custom controls, not native popups. Enter or Space opens a menu, arrow keys and Home/End move, typing jumps by label, Enter commits and Escape cancels without changing the value. Disabled scripted modes remain visible in the list but cannot be chosen.

## Use the validation tools

Switching tools or selecting the active sample again preserves the recording. With steps or a backup branch present, you can cancel a file, board or mode change to export first. During stepwise replay, `输入后` shows the immediate state and `推进 0 ms 后` shows the state after a zero-duration update.

- **静态编译** opens by default. Choose **编译当前控件** to check [AOT compatibility](../reference/compiled-modules.md#supported-scope) without switching runtimes. For multi-artboard files, [select the control](../reference/compiled-modules.md#select-one-artboard) you want to export. The compiler checks file integrity and includes its nested dependencies. After compilation, review size and timing and download a standalone JS module or HTML control. Both use the same compilation and start at the initial state. Recompile after changing the asset or mode. If compilation fails, the panel explains the reason and keeps the active view, runtime and record.
- **版本对照** runs the included old/new `@gate` pair as a built-in example, or a local old/new pair selected on your machine. It draws both outcomes and the reduced difference; local files never leave the page.
- **覆盖检查** runs a bounded search over the current asset and mode with the MoonBit runtime and the official Rive Web SDK, reporting observed coverage, limits and any first difference.
- **记录复现** replays the current prefix on a fresh instance, and exposes branch restore, trace export and replay-page export only through explicit buttons.

## Compare the same click

1. Open **更多样本**, choose `山湖天色` and click Night. Check that `mode` changes and the timeline records your input.
2. Enable `并排对照` to compare against the official player. Changing runtimes replays the steps to your current position in a fresh instance.
3. Choose `探索路径` to compare a semantic action with a pointer click. If the target was already selected, the final value alone cannot confirm that the click worked.

## Isolate a timing difference

Open `脉冲信标` under **更多样本** and choose `扫描时序`. Select an orange sample, then `定位分歧` and `载入缩减记录`. Compare a press lasting 16 ms with a semantic tap. An input may apply immediately in one runtime and on the next advance in another.

To reproduce the bundled example, open `_build/lab/pulse-replay.html` or run this command. Exit 1 means the sampled behavior differs.

```sh
node tools/lab.mjs compare @pulse _build/lab/pulse.json --shrink
```

## Use the offline preview

The preview at root `index.html` (or `/preview/` on the site) starts with the same featured samples and keeps the classic examples under **经典示例**. It uses the same custom selectors and page-first scrolling, while remaining MoonBit-only; file drops, playback, bindings, text, bones, semantic actions and events keep working offline.

## Share a reproduction

Move back to the last useful step before exporting. Editing earlier input creates a branch. `切回原分支` restores the previous recording.

| Export | Recipient needs | Includes |
| --- | --- | --- |
| `导出 JSON` | Matching asset and [CLI](../reference/interaction-records.md) or Lab | File digest and recorded steps through the selected step |
| `保存复现页` | Browser | Executable HTML with the asset, runtimes and recording |
| [AOT](../reference/compiled-modules.md) | Browser or JS host | A standalone control starting at its initial state |

Only open HTML you trust. Recordings can contain text and binding values, even from masked fields. Use synthetic input and check redistribution rights before sharing the asset.
