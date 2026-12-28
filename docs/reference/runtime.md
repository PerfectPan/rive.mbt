# Using the Rive player

English | [简体中文](runtime.zh-CN.md)

The [MoonBit module](../../rive/README.md) reads Rive 7.x files and produces draw commands. The host supplies a renderer, input events and resources. Start with the [radio example](../../README.md#use-in-moonbit).

## Reading files

| Task | Where to start | What to check |
| --- | --- | --- |
| Inspect records or sample tracks | [Decoder](../../rive/pkg.generated.mbti) | Tracks use frame numbers. A readable file can still fail playback validation. |
| Choose an artboard | [Player](../../rive/player/pkg.generated.mbti) | Check `movie.info.boards`, board warnings and each machine’s `unsupported` reason before selection. |
| Verify an interaction | [CLI](interaction-records.md) | Check the same inputs, resources and time steps on a fixed backend. |

An empty warning list does not establish pixel agreement. Test representative text, nested layouts and interactions in the target renderer. Embedded scripts never run. The host decides how to handle audio and link events.

## Selecting and playing

Reuse one loaded movie for independent views, with a separate player per view. Indices start at zero. Choose one mode per player.

- `movie.play(board=0, machine=0)` accepts interactive input. Check the selected machine’s input names, types and order before reusing a recording.
- `movie.play(board=0, clip=0)` plays one timeline. Omitting both mode arguments prefers the first timeline, even if a state machine exists.
- `movie.play_static(board=0)` keeps the root in its static pose. Nested playback and bindings can still respond to time steps.

Check `machine.unsupported` before selecting a state machine. A scripted transition condition or scripted interpolator rejects only that machine; other supported machines, timelines and the static board remain selectable. Some valid timelines or static boards draw no shapes (0 draws) and can appear empty, so a successful selection is not a guarantee of visible content. The offline preview keeps a static option on a board with an unavailable machine even when it has timelines, and choosing it uses the static root pose. Embedded scripts never run.

## Time and events

Read `picture()` to redraw without advancing. Use `advance(dt)` for elapsed seconds and `seek(seconds)` to reposition. Seeking keeps inputs and clears past events. A single seek and many smaller steps can produce different results near transitions.

**Zero seconds is a step.** It can apply pending bindings and run listeners. Collect events after the operation that produced them and before the next advance. `events()` reads the batch, `take_events()` also clears it. Nested events can appear in this queue even if the official root state machine reports none.

## Input, focus and data binding

For pointer capture, scrolling and key delivery, follow the [host input guide](../guides/host-input.md). A handled input does not tell you whether the value changed. Read the resulting state or event to confirm.

### Text input

Send key transitions and committed text separately. A field at its character limit can accept a text action without inserting characters. A listener may also change a binding without consuming the input. Caret positions are estimates. Multi-click selection and drag-edge scrolling are unsupported.

### Semantic actions

Resolve targets from the current visible nodes. Keys belong to a single selection. After switching boards or replacing a child, look up the node again. A pointer listener alone does not provide a semantic action. See [semantic dispatch](../../rive/player/semantic_action.mbt) and [focus traversal](../../rive/player/focus_traversal.mbt).

### View models and virtual lists

Bindings use slash-separated paths. `menu/0/label` follows the first position, so it can point at a different item after a reorder. Focus follows the mounted instance. A virtual item can receive a focus request before it has bounds. Advance the player while waiting for it to appear.

Use the file’s asset index for [image bindings](../../rive/player/image_binding_wbtest.mbt). Apply edits with a step. A successful rebind replaces the previous edits. Inspect [model operations](../../rive/player/viewmodel.mbt) before retaining any nested reference across a rebind.

### Gamepad

The host supplies [Rive v2 device batches](https://github.com/rive-app/rive-runtime/blob/8f65f9129ea55002c5021a4c631a1642368de7c2/src/input/gamepad_batch.cpp). A malformed batch is rejected as a whole. Device input is separate from an animated joystick inside an artboard. The offline page does not poll controllers.

## Drawing a frame

Follow the [Canvas renderer](../../packages/host/canvas.mjs) for a working implementation. These distinctions matter when writing another renderer.

- Draw in order. Apply masks in artboard space before local transforms. When a stroke supplies its own transform, applying the shape transform again displaces it.
- Missing paint paths inherit the shape outline. An explicit empty path list draws nothing. Nested mesh surfaces contain a separate, local draw list.
- Load [fonts](../../packages/host/text.mjs) and [images](../../packages/host/images.mjs) before capturing a reference frame. Redraw on late resource completion, even while paused. Text shaping, feathering and clipping depend on the host.

### Backend selection

The [JS host](../../packages/host/runtime.mjs) tries Wasm-GC and falls back to JS. Set `RIVE_BACKEND=js` or `RIVE_BACKEND=wasm-gc` before loading the module in Node. In the browser use `?backend=js` or `?backend=wasm-gc`. Forcing an unavailable backend fails explicitly.

Prefer the [Wasm adapter](../../packages/host/wasm-bridge.mjs) over retaining raw handles. Copy staged bytes before the next call and release each handle once. Slots can be reused.

## Limits

The player accepts files up to 16 MiB. Decoding, mounting nested boards and loading images have separate limits. See the [decoder](../../rive/decoder.mbt), [playback import](../../rive/player/board.mbt), [nesting checks](../../rive/player/nested.mbt) and [image loader](../../packages/host/images.mjs) for the applicable bounds. [Standalone compilation](compiled-modules.md) accepts a smaller subset.
