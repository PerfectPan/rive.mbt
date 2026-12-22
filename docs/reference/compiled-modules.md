# Compile standalone vector modules

English | [简体中文](compiled-modules.zh-CN.md)

Compile one artboard and one playback mode into an importable ES module that carries its own geometry, clocks, state transitions and drawing code. Deploy only the generated `.mjs` and your canvas logic. Changing the asset or mode requires recompiling.

## Generate and use

Build once at the repository root. `_build` is created by the build, and commands only write new files.

```sh
npm ci --ignore-scripts
npm run build
node tools/compile.mjs examples/signal.riv --machine 0 -o _build/switch.mjs
node tools/compile.mjs examples/signal.riv --html -o _build/switch.html
```

`--html` creates a directly openable page with the module, canvas, controls and pause button, needing no `.riv`, script server or Rive SDK. `--board N` defaults to 0. Choose `--machine N`, `--clip N` or `--static`, or omit it to try the default machine, first machine, first timeline then static. Indices start at 0, and enum tabs still need a matching state machine.

On rejection, keep the source and use the full runtime. The error names the offending record, property or limit.

Serve the module beside this HTML over ES modules. The example uses fixed 960 × 600 coordinates. Convert scaled or letterboxed canvases through the [host input guide](../guides/host-input.md).

```html
<canvas width="960" height="600"></canvas>
<script type="module">
  import { createPlayer } from "./switch.mjs"
  const p = createPlayer()
  const canvas = document.querySelector("canvas")
  const ctx = canvas.getContext("2d")
  canvas.onpointerdown = e => p.pointerDown(e.offsetX, e.offsetY)
  canvas.onpointerup = e => p.pointerUp(e.offsetX, e.offsetY)
  canvas.onpointercancel = () => p.pointerExit(-1, -1)
  let previous = performance.now()
  function frame(now) {
    p.advance(Math.max(0, now - previous) / 1000)
    previous = now
    p.draw(ctx)
    requestAnimationFrame(frame)
  }
  requestAnimationFrame(frame)
</script>
```

Cancel the animation frame and pointer callbacks and call `p.dispose()` before unmounting. Each `createPlayer()` has independent clocks, inputs and selection.

## Interface

Build-time generation uses [`compile(bytes, options)`](../../packages/aot/compile.mjs) with a `Uint8Array` and the options above. It returns a Promise with `code` and `info`, throws `CompileError` on unsupported input and never executes output.

| Export or method | Effect |
| --- | --- |
| `info` | Artboard name, size and index, selected mode index, inputs and `pointer`. Enum tabs add `enum` |
| `advance(seconds)` | Relative 0..86400 advance. Even 0 evaluates and clears prior events first |
| `current()` | Independent snapshot of timeline, frame, rate, inputs and blend weights. Event-bearing plans add `events` |
| `draw(ctx)` | Draw centered and proportional on Canvas 2D without advancing time |
| `input(index, value)` | Finite value, 0/1 for booleans, 1 for triggers. Evaluates at the same time |
| `pointerDown/Move/Up/Exit(x, y)` | Artboard coordinates, returns whether handled and triggers zero-time evaluation. Primary-button (`button=0`) press, release and click follow event rules. Exit cancels pending clicks |
| `semanticNodes()`, `semanticAction(key, "tap")` | Enum tabs only, using keys from the current instance |
| `vmGet(path)`, `vmSetEnum(path, name)` | Enum tabs only. Reads back immediately, drawing updates on next advance |

## Supported scope

The compiler checks the whole file: at most 1 MiB and 8,192 records, with separate geometry and state-machine budgets in the [compiler frontend](../../rive/aot/lower.mbt) and [plan checks](../../packages/aot/plan.mjs).

| Area | Supported behavior | Limits and rejections |
| --- | --- | --- |
| Vectors and keyframes | Static contours, transforms, opacity, solid colors and gradient stops, some single-segment line trims, hold, linear, CubicEase/CubicValue and Elastic numeric or color keyframes including backward time curves, some state switches and one-dimensional blends. Root layout style unit fields default or points and editor x/y are accepted without drawing | Out-of-scope interpolation, listeners and dynamic paths fail. Layout cannot drive geometry here |
| Nested artboards | Host artboard (92) reuses transforms and opacity, is keyable and inserts in draw order. Simple nested animation (96) uses fixed animation index, speed and playback flag. Child boards share geometry and animation-clip definitions; each instance keeps its own pose and nested clock, with the board's artboard clip and origin applied in that instance's transform | No nested blend ratio. Without nested animation child timelines do not start, and explicit root static only stops the root animation. At most 8 levels, 128 nested instances, 4,096 draws and pose slots, 32,768 vertices |
| Bone skinning | Linear RootBone/Bone chains, Skin, Tendon and cubic PointsPath skinning with four byte weights per vertex, incoming and outgoing control point, read as unsigned 32-bit when high bytes appear. Builds fold inverse bind matrices and non-animated bones. Runtime updates bone rotation, root Y and affected vertices. Open strokes, fills, gradients, repeated draw references and nested reuse share one build | Only root bone Y is keyable. At most 128 bones per board, 16 per chain and 64 tendons per Skin. One bone child only. IK, Mesh, branches or multiple parents, non-finite or singular bindings, out-of-range indices or channels, extra masks, rounded corners and unlisted skinning fail compilation |
| Events | Selected root board and state machine report state-entry and click events. State-entry fires on entering a normal state (61) through trigger record (169) with property 393 equal to 0, as with `Success` on `@gate` and `@gate-next`. Event objects (128) hold only a non-empty name up to 4096 characters (property 4) and omitted or 0 parent (property 5) | Per-instance arrays keep report order, at most 256 names per evaluation. Plans with either event expose copies through `current().events`, preserved by reads and `draw()`, cleared by `advance()`, replaced by `input()`, and seeded by creation's zero-time evaluation. No callbacks or queue. State-entry rejects exit triggers, triggers on transitions, listeners, Entry, Any, Exit or blends, unselected or nested events, enum events, invalid or empty references, non-root parents, extra properties, audio (407), Open URL (131) and other script or resource events |
| Enum tabs and unsupported content | [Enum tabs](../../packages/aot/tabs.mjs) allow one root model and enum property, 2..16 named choices, static hit areas, immediate switching, explicit click and semantic writes, parallel independent animations, and static `value`, `hint` and `headingLevel` on every node | Complex layout and arbitrary binding graphs are out of scope. Binding or animating `value`, `hint` and `headingLevel` is rejected. Text, images, layout components, layout-driving styles, scripts and unlisted interpolation, listeners or dynamic paths are rejected |

### Named events fired by clicks

- Only primary-button (`button=0`) click listeners on the selected root board and state machine are supported. Listener record (114) type (property 225) must be 6 and target (property 224) is a simple filled shape (3) or group (2) in the same artboard. Only event action (168) may fire it, and property 389 must reference an event object in that artboard. Mixing input or property writes (115, 117, 118) is rejected.
- A shape target needs one width-0 fill brush and no brush-specific path, no mask or skinning, at least two path segments and non-degenerate geometry. A group contains only groups and these shapes up to 8 levels deep with at least one shape. All targets expand to at most 256 shapes, with at most 1024 path segments per group. Hit testing uses the transformed fill-contour union, not strokes or bounding boxes.
- Pressing the primary button inside the union records pressed state. Releasing inside after a press fires once and reports the referenced event name. Press and release may land on the same, different or overlapping children, firing once. Outside press or release, `pointerExit`, other buttons or mismatched press and release do not fire. Successful release returns true and evaluates at zero time. Other pointer calls keep the event list unchanged. Listener state and instance events are unshared.
- Events on unselected boards or state machines, nested definitions or enum tabs, non-event references, listeners not of type 6, mixed actions, missing, masked or stroke-only targets, degenerate geometry, exceeded limits and unlisted events or scopes are rejected before generation. Failures produce no partial module.

Nesting allows only host artboards and simple nested animation. Nested state machines, remapping, layout leaves, non-default blending, blend ratio other than 1, non-finite speed, unbound or out-of-range references, cycles and unsupported keyframes fail the file. Errors on unselected boards are still checked.

The [full player](runtime.md) may play a file compilation rejects, so do not ignore unknown records to shrink bundles. Playback accepts new inputs and needs no recorded frames.

## When it pays off

Use `node tools/measure-aot.mjs` to measure original controls. Compare total modules against original assets after one SDK download, when a cached SDK can leave only source cost. Scope is in [compatibility verification](../development/verification.md). Browser exports include fixed helpers, so use the command-line build for esbuild tree-shaking and minification.
