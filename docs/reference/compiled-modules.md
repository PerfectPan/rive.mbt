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

Compilation checks the **whole file**, including unselected artboards. Use `node tools/compile.mjs --help` for selection flags. Files over 1 MiB, text, images, scripts, general data binding and layout are outside the supported subset. On rejection, keep the source and try the [full player](runtime.md).

For precise eligibility, see the [record checks](../../rive/aot/lower.mbt) and [compiler checks](../../packages/aot/plan.mjs). A successful build still needs interaction tests.

For controls with fixed hit areas, a click and a semantic tap can share a single number or trigger input write. Use `semanticNodes()` and `semanticAction(key, "tap")` on the same player. These methods can be available without an enum binding. See the [input control examples](../../test/aot-tabs.test.mjs).

### Named events fired by clicks

For supported group clicks, press and release the primary button inside the union of filled outlines. Crossing children still fires once. Releasing outside or cancelling does not fire. Check `current().events` immediately, before another input or advance replaces the batch. See the [event examples](../../test/aot-click.test.mjs).

## When it pays off

Run `node tools/measure-aot.mjs`. Compare the sum of generated modules with the assets plus **one** shared SDK download. With a cached SDK, compare against the assets alone.
