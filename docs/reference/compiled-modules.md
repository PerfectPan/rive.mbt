# Compile a standalone control

English | [简体中文](compiled-modules.zh-CN.md)

Use ahead-of-time compilation (AOT) for a fixed vector control. The output plays one artboard in one mode without the Rive SDK or source file. Recompile when the asset or mode changes.

## Generate and use

After the [build](../../README.md#build-from-source), choose the output you need. The compiler only creates new files.

```sh
node tools/compile.mjs examples/signal.riv --machine 0 -o _build/switch.mjs
node tools/compile.mjs examples/signal.riv --html -o _build/switch.html
```

Open `switch.html` directly for a demo. For your own page, serve the following HTML beside `switch.mjs` over HTTP. This draws one frame.

```html
<canvas width="960" height="600"></canvas>
<script type="module">
  import { createPlayer } from "./switch.mjs";
  const player = createPlayer();
  try {
    player.advance(1 / 60);
    player.draw(document.querySelector("canvas").getContext("2d"));
  } finally {
    player.dispose();
  }
</script>
```

For live playback keep the player between frames, pass elapsed seconds to `advance` and call `draw` on each repaint. Deliver [pointer positions](../guides/host-input.md) in artboard coordinates. Cancel callbacks before disposal. See the [generated player API](../../packages/aot/player.mjs) and [interactive page](../../packages/aot/page.mjs).

## Supported scope

Compilation checks the **whole file**, including unselected artboards. Use `node tools/compile.mjs --help` for selection flags. Files over 1 MiB, text, images, scripts, general data binding and dynamic layout are outside the supported subset. On rejection, keep the source and try the [full player](runtime.md).

See the [record checks](../../rive/aot/lower.mbt) and [compiler checks](../../packages/aot/plan.mjs) for precise eligibility. A successful build still needs interaction tests. On rejection, the CLI or Lab reports the reason and produces no partial module. Lab keeps the current view, runtime, selectors and recording. See [verification](../development/verification.md#aot-compatibility-report) for measured coverage.

### Animated outlines and older vector files

A scaling stroke can animate its thickness. Its initial width must be positive and defaults to 1. A nonpositive animated width hides just that stroke. Other strokes and fills keep drawing.

Some vector files contain a `BindableProperty` record (type 9) with only a reference to its parent shape. The compiler [checks each record](../../rive/aot/bindable.mbt) and preserves its position so later animation targets keep the same IDs. A child, a second such record on the same shape or a track targeting the record prevents export. See the [stroke and record tests](../../test/aot-strokes.test.mjs).

### Fixed vector constraints

On a single artboard, the compiler can resolve one translation, rotation, scale, transform, distance or follow-path constraint on a shape. The module keeps the resulting transform and the selected playback clock. The file can contain empty timelines and a state machine. Any keyed track, even on another timeline, rules out this optimization.

A follow-path target can be a `PointsPath` or a shape with one direct `PointsPath`. The path and its ancestors must use unit scale. A transparent target still guides the shape. See the [constraint checks](../../rive/aot/constraints.mbt) and [rejection tests](../../test/aot-constraints.test.mjs).

### Fixed layout

The compiler can place fixed-size boxes directly under a single artboard. Each box has its own style and holds painted vector shapes. The root style can set direction, horizontal gap, wrapping and alignment. Resizing the canvas scales the composition as a whole.

Keyed tracks, nested artboards, rigging and constraints cannot be combined with these boxes. See the [layout checks](../../rive/aot/layout.mbt) and [layout tests](../../test/aot-layout.test.mjs).

### Fixed and animated Solo selections

A Solo shows one of its direct children. The compiler supports fixed selections in a nested tree and one animated Solo with a single track of child IDs. Each option is a rectangle or ellipse with a solid fill. The animation switches options at keyframes. Static export keeps the authored selection, which can differ from the first key.

Use a single artboard and at most one simple state machine that starts the timeline directly. Blended transitions, extra layers and pointer listeners are outside this subset. See the [option checks](../../rive/aot/solo.mbt) and [playback comparisons](../../test/aot.test.mjs).

### String-bound Solo controls

A string property on the root view model selects one of 2 to 64 named, static Node children of a Solo. The file must contain one artboard and one state machine. A single listener writes a literal string on a click or semantic tap. Its target is a filled rounded rectangle outside the Solo with one `SemanticData` child. See [binding validation](../../rive/aot/control.mbt) and [geometry checks](../../packages/aot/string-control.mjs) for the supported records.

`info.string` exposes the property path and initial value as `path` and `initial`. The host can call `vmSetString(path, value)` with up to 4096 UTF-16 code units. `vmGet(path)` returns the new value immediately. The next advance, including `advance(0)`, selects the child with that name. A name miss preserves the previous selection. Each [player](../../packages/aot/player.mjs) owns its value, selection and semantic keys. See the [host tests](../../test/aot-pulse-control.test.mjs).

A primary pointer press and release must both fall inside the current filled outline. Cancellation and secondary buttons leave the property unchanged. When both scale axes of the [Pulse button](../../test/lab-pulse.test.mjs) reach zero, its semantic bounds have zero width and height. A pointer click misses, but `semanticAction(key, "tap")` still works.

### Fixed-area input controls

For controls with a fixed hit area, pointer click and semantic tap can share one number or trigger input write. Use `semanticNodes()` and `semanticAction(key, "tap")` on the same player. These methods can be available without an enum binding. See the [input control examples](../../test/aot-tabs.test.mjs).

### Named events fired by clicks

For supported group clicks, press and release the primary button inside the union of filled outlines. Crossing children still fires once. Releasing outside or cancelling does not fire. Check `current().events` immediately, before another input or advance replaces the batch. See the [event examples](../../test/aot-click.test.mjs).

## When it pays off

Run `node tools/measure-aot.mjs`. Compare the sum of generated modules with the assets plus **one** shared SDK download. With a cached SDK, compare against the assets alone.
