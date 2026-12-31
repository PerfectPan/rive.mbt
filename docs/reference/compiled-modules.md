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

Compilation checks the **whole file** for structural errors and resource limits. The selected artboard and the boards it uses must fit the supported rendering subset. Files over 1 MiB, scripts, images, general data binding and dynamic layout remain unsupported. On rejection, keep the source and try the [full player](runtime.md).

See the [record checks](../../rive/aot/lower.mbt) and [compiler checks](../../packages/aot/plan.mjs) for precise eligibility. A successful build still needs interaction tests. On rejection, the CLI or Lab reports the reason and produces no partial module. Lab keeps the current view, runtime, selectors and recording. See [verification](../development/verification.md#aot-compatibility-report) for measured coverage.

### Select one artboard

Use the zero-based board index from the original file. From the extracted [toolkit](../../README.md#browser-tools-and-cli) with the CLI dependencies installed, export the two independent controls in `before.riv` separately.

```sh
node tools/compile.mjs before.riv --board 0 --machine 0 -o _build/overview.mjs
node tools/compile.mjs before.riv --board 1 --machine 0 --html -o _build/checkout.html
```

Open `checkout.html`, set `progress` to `0.75` and click the control. The indicator moves to the right and the button turns green. Repeat with `after.riv` and a new output name. At the same progress the Checkout control stays closed. Overview behaves identically in both files.

An independent control can have its own inputs, events and click listeners. Its names and actions stay out of the selected module. Shared nested definitions appear once, and each instance keeps its own clock. A dependency error such as `artboard 0 -> 2 -> 1: unsupported record 134 Text` means that board 0 uses board 2, which in turn needs text on board 1.

You can also select a child without exporting the parent that drives it. For example, exporting the child of a joystick-controlled timeline gives it an independent playback clock. The compiler [checks the parent references](../../rive/aot/parents.mbt), including joystick axes, remapped timelines and nested state machines selected by a Solo. Exporting the parent itself still requires support for those behaviors.

The compiler can omit a separate, validated static text label with a local style and solid fill. It cannot render text. Unknown records, invalid references, cycles, unsafe content and excess resources can still block the entire file. See the [selection tests](../../test/aot-artboards.test.mjs) and [download measurements](../development/verification.md#aot-compatibility-report).

### Animated outlines and older vector files

A scaling stroke can animate its thickness. Its initial width must be positive and defaults to 1. A nonpositive animated width hides just that stroke. Other strokes and fills keep drawing.

Some vector files contain a `BindableProperty` record (type 9) with only a reference to its parent shape. The compiler [checks each record](../../rive/aot/bindable.mbt) and preserves its position so later animation targets keep the same IDs. A child, a second such record on the same shape or a track targeting the record prevents export. See the [stroke and record tests](../../test/aot-strokes.test.mjs).

### Animated path vertices

On a single artboard, a `PointsPath` can animate straight and cubic vertices. Keyframes can move an anchor, change the angle or length of its control handles, or do both. Detached, asymmetric and mirrored handles follow their authored relationships. A rounded corner responds to changes in the adjacent handles even when its own radius is constant.

Choose the timeline or state machine that moves the path. A static export keeps the authored outline. Lab [includes the additional drawing code](../../tools/build-lab.mjs) only when the chosen playback mode uses animated vertices. Other paths in the same shape can stay fixed.

Use unskinned vector artwork. Animated point paths cannot act as clipping sources or interaction targets. Rigging, nested artboards, layout boxes and trim effects on the moving shape are outside this subset. See the [point animation tests](../../test/aot-points.test.mjs).

### Fixed vector masks

On a single artboard, a fixed shape can clip another shape or a group. A group passes its mask to the shapes inside it. When a draw has several masks, only the area inside all of them remains visible. A hidden fill on a clipping source keeps its outline available without painting it.

Use this for vector artwork with fixed clipping geometry. A source can have a static transform. Animating the source or one of its ancestors, clipping a pointer target or combining ordinary masks with layout, rigging or nested artboards falls outside this subset. An empty model and its instance are allowed after reference checks. This does not enable property bindings. See the [mask checks](../../rive/aot/masks.mbt) for the geometry and projection limits.

### Fixed vector constraints

On a single artboard, the compiler can resolve one translation, rotation, scale, transform, distance or follow-path constraint on a shape. The module keeps the resulting transform and the selected playback clock. The file can contain empty timelines and a state machine. Any keyed track, even on another timeline, rules out this optimization.

A follow-path target can be a `PointsPath` or a shape with one direct `PointsPath`. The path and its ancestors must use unit scale. A transparent target still guides the shape. See the [constraint checks](../../rive/aot/constraints.mbt) and [rejection tests](../../test/aot-constraints.test.mjs).

### Fixed layout

The compiler resolves supported flex, stack and grid layouts at the artboard's authored size. This includes nested boxes, clipping, explicit grid placement and independent artboards made up of fixed layouts. Resizing the canvas scales the whole composition. It does not recalculate line breaks or track sizes.

Read `info.layouts` for the resolved boxes, in the same order as `Movie.picture().layouts`. Each entry has a component `id`, a `name` that may be empty, and `x`, `y`, `width` and `height` in artboard units. These are layout coordinates before artwork transforms. The array and entries are frozen in the exported module. A layout with no paint still reports its boxes and draws a transparent frame.

A shape with a `LayoutParticipant` can take a fixed size, fill its slot or use its content size. Look up its box by the shape’s component ID. Static groups can contain these shapes. Hidden participants and inactive Solo options stay out of the layout. The compiler resolves the initial size of the supported unbounded containers once.

Open a standalone HTML control and use **查看布局** to outline all boxes or one component. The overlay leaves the actual canvas untouched. When there are boxes but no drawing commands, the module reports `info.layoutOnly` as true. The page opens with the outlines visible. Select **隐藏布局框** to hide them. See [the Atlas example](../../tools/artboards/atlas.mjs) and [page checks](../../test/aot-layout-page.test.mjs).

Keep the drawables in each nested box together in the file. Interleaving siblings' children can change the clipping order. The compiler rejects disjoint subtrees, mixed layout and plain boards, animated layout tracks, scrolling, nested artboards, rigging and constraints in this subset. See the [layout checks](../../rive/aot/layout.mbt) and [layout tests](../../test/aot-layout.test.mjs).

### Fixed and animated Solo selections

A Solo shows one of its direct children. The compiler supports fixed selections in a nested tree and one animated Solo with a single track of child IDs. Each option is a rectangle or ellipse with a solid fill. The animation switches options at keyframes. Static export keeps the authored selection, which can differ from the first key.

For a Solo with shape children, use one artboard and at most one simple state machine that starts the timeline directly. Blended transitions, extra layers and pointer listeners are outside this subset. See the [option checks](../../rive/aot/solo.mbt) and [playback comparisons](../../test/aot.test.mjs).

A second supported arrangement puts the Solo **inside one shape**. Its 2 to 64 rectangular or elliptical paths share a solid fill. The ID timeline switches the entire path, including the part that accepts pointer input. A second machine layer can use a Boolean to select and blend two colors. The listener can be on the shape or its group when that is the group's only drawable.

Use the [Florist example](../../tools/artboards/florist.mjs) to see the difference. Holding the pointer still lets the path change without generating a new pointer event. The next move checks the current path. When comparing a timed color change with the Web SDK, send the same input to both players and call `advance(0)` on both before advancing time.

### Reversing a transition into a blend

Use a Boolean input to switch between an animation and a one-dimensional blend with pose reset enabled. A number input selects the blend position between ordered thresholds. Both transitions use a fixed positive duration, allow early exit and test opposite values of the same Boolean. The return can use elastic easing.

When a reset blend starts, it restores the first source's first keys. To avoid a jump on the first moving frame, match these values to the starting pose. If you reverse partway through, the return starts from the pose being displayed. Read `current().contributions` for each source's weight and frame.

The supported machine has one layer, a direct entry into the animation, and a single numeric key per track. Extra actions, listeners and timeline events are outside this subset. See the [reversal examples](../../test/aot-reversals.test.mjs).

### Boolean properties

A standalone control can expose a single Boolean on the root view model. In a reversible switch, two animations test opposite values of that property. The [Boolean examples](../../test/aot-boolean.test.mjs) also cover a property that the host reads and writes without a visual transition.

Use `info.boolean.path` and `info.boolean.initial` to discover the property. Call `player.vmSetBoolean(path, true)` or `player.vmSetBoolean(path, false)`. A read through `player.vmGet(path)` immediately reflects the write. The displayed pose and active animation stay at the last evaluated frame until the next advance. Use `player.advance(0)` to evaluate the new direction without moving the clock.

In Lab's AOT view, **语义与输入** shows a switch for the watched property. Switching records the value and a zero-time advance as separate steps. Select **操作后播放过渡** to play the transition after a change, or advance one frame at a time. With reduced motion enabled, playback stays manual.

In Lab recordings, use `"kind": "boolean"` for both the watch and the set operation. Each player has its own value. The compiler rejects unsupported paths, comparators and extra model definitions.

### Color and Solo index bindings

To recolor a control, compile its state machine and read `info.color.path`. The root color can drive several solid paints. Both `info.color.initial` and `player.vmGet(path)` use unsigned 32-bit ARGB, with alpha in the high byte. For example, `0x8066ccff` is a translucent blue.

```js
player.vmSetColor(info.color.path, 0x8066ccff);
if (info.number?.options) player.vmSetNumber(info.number.path, 1);
player.advance(0);
player.draw(ctx);
```

With a numeric Solo binding, `info.number.options` counts the available shapes. The first shape is 0. Names are optional. An index beyond the last shape updates the stored number and leaves the selection unchanged. Only integers from 0 to 2147483647 are valid. A rejected write leaves the value intact.

The setters update the value you can read immediately. A direct binding changes the picture on the next advance. Use a single artboard, a single root model and one simple state machine. See the [binding examples](../../test/aot-scalar.test.mjs) for accepted files and refusal cases.

### Interpolating a position and a color

A single default time converter can bind a root number to a shape’s horizontal position and a root color to one solid paint. The number accepts finite values representable as a Float32, including negative and fractional positions. `info.number` has no `options` field in this mode.

A write during startup can snap to the new value. To see an animation from the initial pose, start the player with two advances of positive duration. Repeated reads and zero-time advances do not count toward startup.

```js
player.advance(1 / 60);
player.advance(1 / 60);
player.vmSetNumber(info.number.path, 150.5);
player.vmSetColor(info.color.path, 0xff00aacc);
player.advance(0);
player.advance(0.25);
player.draw(ctx);
```

The zero-time advance picks up both targets. The last advance shows the first quarter of the one-second transition. If you change a target in motion, the old transition continues to influence its starting point. Calling `vmGet` returns the requested value, even while the shape is moving. Custom curves, other durations and chains of converters are outside this subset.

### String-bound Solo controls

A string property on the root view model selects one of 2 to 64 named, static Node children of a Solo. The file must contain one artboard and one state machine. A single listener writes a literal string on a click or semantic tap. Its target is a filled rounded rectangle outside the Solo with one `SemanticData` child. See [binding validation](../../rive/aot/control.mbt) and [geometry checks](../../packages/aot/string-control.mjs) for the supported records.

`info.string` exposes the property path and initial value as `path` and `initial`. The host can call `vmSetString(path, value)` with up to 4096 UTF-16 code units. `vmGet(path)` returns the new value immediately. The next advance, including `advance(0)`, selects the child with that name. A name miss preserves the previous selection. Each [player](../../packages/aot/player.mjs) owns its value, selection and semantic keys. See the [host tests](../../test/aot-pulse-control.test.mjs).

A primary pointer press and release must both fall inside the current filled outline. Cancellation and secondary buttons leave the property unchanged. When both scale axes of the [Pulse button](../../test/lab-pulse.test.mjs) reach zero, its semantic bounds have zero width and height. A pointer click misses, but `semanticAction(key, "tap")` still works.

### Fixed-area input controls

For controls with a fixed hit area, pointer click and semantic tap can share one number or trigger input write. Use `semanticNodes()` and `semanticAction(key, "tap")` on the same player. These methods can be available without an enum binding. See the [input control examples](../../test/aot-tabs.test.mjs).

### Timeline events

On a single artboard, export a forward timeline that plays once or loops. You can also export a single-layer state machine that enters the timeline directly and stays there. An event key reports its name when playback crosses the key. An unnamed timeline event reports an empty string.

Read `player.current().events` after each advance. Reading, drawing or changing an input preserves the timeline events in that batch. Click reports append to it. The next advance, including `advance(0)`, replaces it. Each player keeps up to 256 names per batch. If one step crosses multiple loops, the player reports the initial pass and the final partial pass. Advance in smaller steps to observe every pass. See the [timing and playback tests](../../test/aot-timeline-events.test.mjs).

### Named events fired by clicks

For supported group clicks, press and release the primary button inside the union of filled outlines. Crossing children still fires once. Releasing outside or cancelling does not fire. Check `current().events` immediately, before another input or advance replaces the batch. See the [event examples](../../test/aot-click.test.mjs).

### Pointer entry, movement and exit

If `info.hover` is true, send `player.pointerMove(x, y)` in artboard coordinates and `player.pointerExit(-1, -1)` when the pointer leaves the canvas or the gesture is cancelled. The [standalone page](../../test/aot-hover-page.test.mjs) does this for the primary pointer. A press or release can enter a target even without a preceding move. Moving within the same target does not fire another entry. Read `player.current().inputs` for the resulting Boolean values. Advance time to play a transition.

A supported listener sets, clears or toggles one Boolean input. Ordinary targets are fixed filled shapes directly under the artboard. For a Solo inside a shape the selected path supplies the hit area. Distinct targets must have disjoint transformed bounds. Other colors and group opacity can animate when they leave the targets unchanged. For an opaque pointer target, the entire drawing must be static and the target must be isolated from other drawn shapes. The compiler rejects ambiguous overlaps, unsupported flags and mixed click actions.

The MoonBit and compiled players test a point against the filled outline. The official runtime [also checks a small area around the point](https://github.com/rive-app/rive-runtime/blob/8f65f9129ea55002c5021a4c631a1642368de7c2/src/shapes/shape.cpp#L198-L215). Close to curved or diagonal edges it can report a hit where both players report a miss. Check boundary positions separately when sizing a target.

### Mouse buttons on filled shapes

For a machine with button-specific listeners, pass the Rive button number as the third argument to `pointerDown(x, y, button)` and `pointerUp(x, y, button)`. Omitting it selects the primary button. The standalone page and Lab's AOT view translate browser buttons for you. In a recording, store the Rive number.

| Button | Rive | Browser `MouseEvent.button` |
| --- | ---: | ---: |
| Primary | 0 | 0 |
| Secondary | 1 | 2 |
| Middle | 2 | 1 |

When the control uses a secondary or middle button, `info.buttonMask` identifies the buttons it listens for. Test bit `1 << button` using the Rive number. For older primary-only controls, check `info.pointer`.

Down, up and click listeners can set or toggle Boolean inputs. A click requires a matching press and release inside the same filled shape. It can also report a named event. Multiple such clicks before an advance append to the same batch. Calling `input()` keeps those reports. In Lab, inspect the `pointerUp` step to see the event before the following zero-time advance clears it. See the [button and event examples](../../test/aot-buttons.test.mjs).

## When it pays off

Run `node tools/measure-aot.mjs`. Compare the sum of generated modules with the assets plus **one** shared SDK download. With a cached SDK, compare against the assets alone.
