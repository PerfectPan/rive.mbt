# From File to Interactive Picture

English | [简体中文](overview.zh-CN.md)

A frame becomes an interactive Canvas picture as it flows through these layers from file bytes. Public calls and limits are in the [runtime reference](../reference/runtime.md), and checks and thresholds are in [compatibility verification](../development/verification.md).

```text
.riv bytes -> RivFile -> Movie -> Player -> Picture -> Canvas 2D
```

## Packages and layering

The MoonBit module `PerfectPan/rive` lives under `rive/` and keeps its package paths such as `PerfectPan/rive/player`.

| Layer | Owning code | Hard boundary |
| --- | --- | --- |
| File model | [Decoder](../../rive/decoder.mbt), [schema](../../rive/schema.mbt), [timeline](../../rive/animation.mbt) | Records and keyed tracks only, with no playback validation or runtime state |
| Player | [Playback](../../rive/player/playback.mbt) | Portable state, clocks, layout and draw commands, with no Canvas, DOM or font engine |
| Bridge | [Bridge](../../rive/bridge/bridge.mbt) | Handle semantics over one player, with no host policy |
| Host | [Runtime](../../packages/host/runtime.mjs) | Canvas, DOM, image and font adaptation, never playback state |
| Lab and tooling | [Session](../../packages/lab/session.mjs), [inspection](../../rive/inspection/check.mbt), [AOT lower](../../rive/aot/lower.mbt), [emitter](../../packages/aot/emit.mjs), [terminal grid](../../rive/tui/grid.mbt) | Replay, validation, emission and the terminal grid, with explicit refusal of unsupported input |
| Applications | [Preview page](../../app/preview/app.mjs), [lab page](../../app/lab/app.mjs) | Entry UI and user-facing selection policy only |

Playback, layout and geometry behave the same on JS, Wasm-GC and Native. The host never mutates shared parsed definitions.

## File records and artboard numbering

The decoder reads ordered records by binary property type. Inspection keeps readable raw data, and [playback import](../../rive/player/board.mbt) separately validates relationships, budgets and modes, so reading, creating a player and drawing are independent decisions.

| Reference | Scope | If scopes are mixed |
| --- | --- | --- |
| Image and font resources | [File resource table](../../rive/player/assets.mbt) keeps one filtered order and original indices | Inserting an image shifts later font indices |
| Converter easing | [Viewmodel catalog](../../rive/player/viewmodel.mbt) numbers file interpolators, keeps script slots and resolves artboard curves separately | A later numeric binding reads the wrong curve |
| Components, targets and curves | [Timeline](../../rive/animation.mbt) and [state machine](../../rive/player/machine.mbt) resolve inside one artboard, and bindings attach to targets | One artboard applies another artboard's curve |
| Nested artboards | [Nested references](../../rive/player/nested.mbt) point to file artboards, while component numbers stay parent-local | An empty slot becomes artboard zero |

Corrupt parent-child links reject the file because they break tree traversal. Missing nested references and cyclic edges are isolated before estimating expansion cost. Depth and total instance count have separate limits.

## Who owns playback state

`Movie` shares immutable definitions. [Component indices](../../rive/player/values.mbt) resolve parent links, layout styles, participants and Solo options once per artboard. Bindings still read values from the current pose. Each `Player` owns the active selection, view model store, focus and event queue. Rebinding builds the replacement store before switching to it.

| Concern | Owning code | Invariant and hard boundary |
| --- | --- | --- |
| Mounted artboards | [Scenes](../../rive/player/scene.mbt), [mounts](../../rive/player/nested.mbt) | Each live artboard owns a scene. A row keeps its pose, machines, text styles and input state when it moves. Direct children, replacement boards and rows share one instance limit per player |
| Machine execution | [State machine](../../rive/player/machine.mbt), [interaction](../../rive/player/interaction.mbt) | Each `MachineInstance` owns its inputs, layer cursors and held events. An `InputScope` routes a delivery to the current mount with its source path and model context |
| Models and rebinding | [Viewmodel store](../../rive/player/viewmodel.mbt), [nested swap](../../rive/player/nested_swap.mbt), [nested context](../../rive/player/nested_vm.mbt) | A replacement clears binding history and keeps playback time, inputs and queued events. Only surviving local models recover their bound duration state. Lookup distinguishes a missing property from an explicit empty value |
| Triggers and reports | [Component triggers](../../rive/player/component_trigger.mbt), [events](../../rive/player/events.mbt), [viewmodel store](../../rive/player/viewmodel.mbt) | An `EventPass` delivers reports to the parent immediately. Machine-held events release on the next advance. Store reports dispatch next frame with a fresh sequence. Each board instance owns its counters |
| Clocks and interpolation | [Clip clock](../../rive/player/clip_clock.mbt), [machine](../../rive/player/machine.mbt), [interpolator](../../rive/player/interpolator.mbt), [remapping](../../rive/player/nested_remap.mbt) | Each use site consumes elapsed time once. Weights use pre-step values while conditions read post-step values. Loop exits use accumulated travel |
| Lists and virtualization | [List store](../../rive/player/viewmodel_list.mbt), [row sync](../../rive/player/component_list_sync.mbt), [virtual windows](../../rive/player/scroll_virtual_sync.mbt) | Match a row by item and instance identity. Recycle departing rows before mounting arrivals in screen order. A frame read leaves the window unchanged |
| Geometry | [Display list](../../rive/player/nested.mbt), [pointer dispatch](../../rive/player/events.mbt), [layout](../../rive/player/layout.mbt) | Draw and hit share collapsed branches, constraints, nested size, origin, clip and transforms. Draw walks in display order and hit testing in reverse |

[Bindings](../../rive/player/binding.mbt) keep the source path, flags and converter together. [Formulas](../../rive/player/formula.mbt) compile to ordered instructions. Each binding pass shares the geometry used to write [shape lengths](../../rive/player/shape_length.mbt) after ordinary bindings.

[String templates](../../rive/player/string_template.mbt) read all bound arguments before expanding the first placeholder. Each artboard instance keeps its own `Once` values. [Manifests](../../rive/player/manifest.mbt) decode both tables before resolving references. Nested model writes flow back to the parent from the deepest child first, carrying a change sequence. Seeking rebuilds the pose while retaining binding targets and synchronization state.

## Time and events

[Clip clocks](../../rive/player/clip_clock.mbt) are separate for standalone timelines, single-animation states and nested animations. [Keyframe binding](../../rive/player/keyframe_bind.mbt) keeps a source index through track removal and sorting. [State machines](../../rive/player/machine.mbt) re-check immediate transitions within the same advance after a model write, consuming no extra time, and reverse conditions keep interpolating.

Reading returns the current picture without side effects. Advancing clears the previous event batch before applying input and time. Seeking rebuilds the pose, keeps inputs and clears old events. Input between frames may run a zero-time update without starting a new frame.

[Pointer dispatch](../../rive/player/events.mbt) and [listener groups](../../rive/player/pointer_groups.mbt) run each shared ancestor listener once per pass. Import builds a `PointerPlan` after filtering unsupported targets. Each mount tracks its own hover, pressed buttons and drag state.

[Focus](../../rive/player/focus_tree.mbt), [keyboard](../../rive/player/keyboard.mbt), [text input](../../rive/player/text_input_state.mbt), [gamepad](../../rive/player/gamepad_batch.mbt) and [semantic actions](../../rive/player/semantic_action.mbt) isolate browser state from player state. Pending focus requests and captured keys identify a component within a mounted scope. A row reorder preserves them. Removing the scope discards them. Gamepad batches validate before dispatch, and semantic actions resolve the visible target again.

## Drawing and hit testing share coordinates

Both paths use the same [layout](../../rive/player/layout.mbt), [constraints](../../rive/player/constraints.mbt), nested clipping and transforms. Resolved layout styles belong to one calculation on one board. Each [draw context](../../rive/player/display.mbt) carries the solved geometry and the source component used for clipping. [Input geometry](../../rive/player/input_geometry.mbt) maps a point through that placement. [List rows](../../rive/player/component_list.mbt) can rotate along a path when drawn while their logical hit areas follow the translation alone.

A non-scaling stroke [evaluates the paint](../../rive/player/display.mbt) in artboard units, and pointer queries convert into stroke space. Compiled named clicks use the union of the filled outlines.

[Feather offsets](../../rive/player/feather.mbt) follow paint axes. Canvas exposes no glyph outlines, so the [Canvas host](../../packages/host/feather.mjs) composes glyphs in a temporary canvas and clips the filter region.

[Text measurement](../../rive/player/text_measure.mbt) uses [embedded font metrics](../../rive/player/font_metrics.mbt), while the [host engine](../../packages/host/text.mjs) wraps and draws. Layout interpolation keeps target sizes for wrapping and the [displayed size](../../rive/player/layout_interpolation.mbt) for drawing, hits, focus and semantics.

[Global text styles](../../rive/player/text_style_global.mbt) share a plan of handles and bindings. Every mount owns its live style instances and their input state. [Text modifiers](../../rive/player/text_modifier.mbt) and [text on path](../../rive/player/text_follow_path.mbt) resolve the same runs that layout and hit testing read.

[Node slicing](../../rive/player/node_slice.mbt) transforms vertices into slice space so drawing, masks, [path following](../../rive/player/follow_path.mbt) and hit testing see one path. [Image fit](../../rive/player/participant.mbt) keeps the placement matrix and image scale separate.

[Image meshes](../../rive/player/images.mbt) and [nested meshes](../../rive/player/nested_mesh.mbt) share one geometry for draw, hit and semantics. Shared tiled edges keep drag coordinates while refusing a new press. [Scroll](../../rive/player/scroll.mbt), [focus reveal](../../rive/player/focus_reveal.mbt) and [pointer following](../../rive/player/align_target.mbt) keep displayed transforms and hit targets aligned.

## Host, preview, and runtime selection

[Common exports](../../rive/bridge/exports.mbt) resolve handles through target aliases and call the player. [Handle selection](../../rive/bridge/bridge.mbt) replaces the active player only after the new selection succeeds. [JS](../../rive/bridge/exports_js.mbt) passes handles and bytes, [Wasm-GC](../../rive/bridge/exports_wasm.mbt) uses indexed handles and linear memory, and [the host adapter](../../packages/host/wasm-bridge.mjs) keeps function names identical. Environment variables or page parameters can request a backend explicitly. Automatic selection tries Wasm-GC first and falls back to JS. An explicit request for an unavailable backend reports an error.

[The preview page](../../app/preview/app.mjs) chooses an initial mode and refreshes after edits, because listeners can write bindings while paused. [The input proxy](../../app/preview/preview-input.mjs) keeps focus and composition until commit, and [the semantic panel](../../app/preview/semantic-panel.mjs) binds buttons to node key and selection id.

An [image request](../../packages/host/images.mjs) can update only its own cache entry. A stale decode releases any bitmap the store created. Only pure vector frames with identical draw commands and feathering are reused. A replacement loads and draws before old resources are released, and [the build](../../tools/build.mjs) rejects third-party JavaScript and external resource access.

## Replay, search, and terminal

[The workbench](../guides/runtime-lab.md) and [CLI](../../tools/lab.mjs) share [trace reading](../../packages/lab/trace.mjs) and [replay](../../packages/lab/session.mjs). Each view owns its runtime state, and a runtime switch replays the prefix into a new instance before replacing the old view.

[The official adapter](../../packages/lab/runtime/official.mjs) preflights bytes with [inspection](../../rive/inspection/check.mbt) before loading an SDK. [The compiled adapter](../../packages/lab/runtime/compiled.mjs) accepts only artifacts matching the file digest and mode.

[Search](../../packages/lab/search.mjs) reuses traces, dispatch and [reduction](../../packages/lab/compare.mjs), with numeric candidates from [probes](../../rive/inspection/probes.mbt) and [samples](../../packages/lab/numbers.mjs).

[Threshold mutation](../../packages/lab/mutations.mjs) edits one encoded threshold in a memory copy and compares common observations. `--pixels` uses [pixels](../../tools/pixels.mjs) only after frame hashes differ, and `--hit-edges` supplies [contour candidates](../../packages/lab/edges.mjs) before runtime replay. Exact commands are in [interaction records](../reference/interaction-records.md).

[The terminal grid](../../rive/tui/grid.mbt) converts host RGBA8 into truecolor terminal cells. [Terminal binding](../../packages/lab/terminal.mjs) owns replay, recording, host reads and backend switching. [The TUI adapter](../../tools/lab/terminal.mjs) owns keyboard, terminal modes, signals and cleanup. Usage is in [terminal binding and TUI](../guides/terminal-binding.md).

## Compiler and standalone modules

[AOT lowering](../../rive/aot/lower.mbt) reads records and geometry and validates the whole file and budgets. [Planning](../../packages/aot/plan.mjs) resolves dependencies, then [emission](../../packages/aot/emit.mjs) writes evaluation, transitions and drawing.

Instances keep their last evaluation state so events and `button=0` clicks expose names through `current().events`. Unsupported structures are rejected and the caller chooses any fallback. [The CLI](../../tools/compile.mjs) produces artifacts and [the measurement tool](../../tools/measure-aot.mjs) reports size and initialization cost. Integration is in [compiled modules](../reference/compiled-modules.md).

## Failure boundaries

- Decode, playback validation and drawing are separate gates. Corrupt parent links reject the file, while missing and cyclic references are isolated and charged against budgets.
- [Unsupported state machines](../../test/upstream/unsupported-machines.json) fail selection with a recorded reason. File scripts are not executed, and offline previews fetch no external resources and open no event links.
- Replacing a file keeps the previous playable picture on failure. Pixel agreement follows the thresholds in [compatibility verification](../development/verification.md), not browser or font engine identity.
