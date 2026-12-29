# From file to interactive frame

English | [简体中文](overview.zh-CN.md)

`.riv` → `RivFile` → `Movie` → `Player` → `Picture` → Canvas

The decoder can inspect files that cannot play. The [player](../../rive/player/playback.mbt) owns evaluation on JS, Wasm-GC and Native. The [host](../../packages/host/runtime.mjs) supplies fonts, images, drawing and platform input. Keep platform policy out of the portable core.

## Who owns playback state

- Share immutable definitions across players. Resource indices belong to the file. Component IDs belong to one artboard. Mixing the two can silently target a different object in a nested board.
- Each live artboard has a [scene](../../rive/player/scene.mbt). Focus, pressed keys, scroll and clocks follow the mounted instance across a reorder. Recycling a list position must never transfer them to a different item.
- Direct children, list rows and replacements share one [mount budget](../../rive/player/nested.mbt). Build a replacement before switching. A refused swap must leave the old view usable.

## Time and events

A read, an advance of zero seconds and a seek can produce different [observable results](../reference/runtime.md#time-and-events). During playback, consume elapsed time once per clock. A parent listener can observe a nested event before the emitting machine handles it again. Preserve step boundaries when shrinking or replaying a trace.

## Drawing and hit testing share coordinates

Use the same [layout](../../rive/player/layout.mbt), transforms, masks and stroke space for rendering, pointer dispatch and accessible bounds. Draw from back to front and test the frontmost hit first. A change to nested size or slicing needs both a visible check and an input check.

The [Canvas host](../../packages/host/canvas.mjs) paints resources asynchronously supplied by the [image store](../../packages/host/images.mjs). A late decode belongs to the request that started it. Do not replace a newer image or release a bitmap owned by the caller.

## Replay and compilation

The [Rabbita UI](../../app/lab/ui/) owns the Lab views in a separate MoonBit JS module. Its first build fetches dependencies from Mooncakes. The [builder](../../tools/build-lab.mjs) renders the shell and dialogs into the [document template](../../app/lab/index.html) and inlines the [Tailwind theme](../../app/lab/utilities.css). Tailwind scans the MoonBit views, so keep utility names complete there. The preview builds the [shared picker](../../app/shared/picker.css) with its own theme.

The [browser host](../../app/lab/app.mjs) owns sessions, files and Canvas. It updates each mounted view independently so playback and tool changes preserve editable fields and file selections. The [workbench](../../app/lab/workbench.mjs) checks the asset and mode before downloads. [Result previews](../../app/lab/workbench-results.mjs) draw offscreen and publish only while their request is current.

[Saved replays](../../app/lab/reproduction.mjs) use the same pristine shell and program. Copying a live page could include unrelated local files or drafts. Each exported page carries its own UI, so an update or rollback leaves existing recordings usable.

The workbench, CLI and terminal share [sessions](../../packages/lab/session.mjs). Switching engines rebuilds the recorded prefix on a fresh instance. [Search](../../packages/lab/search.mjs) can use static hints, but only an observed change on replay counts as evidence.

The offline preview stays independent of the official SDK. Explicit SDK comparisons require [preflight](../../packages/lab/guard.mjs). [Standalone compilation](../reference/compiled-modules.md) rejects unsupported files and leaves fallback to the caller. Check these boundaries with the [verification guide](../development/verification.md).
