# Runtime interface and support scope

English | [简体中文](runtime.zh-CN.md)

`PerfectPan/rive` reads Rive 7.x binary data and samples animations. `PerfectPan/rive/player` drives playback and interaction. Both packages depend only on the MoonBit standard library and work on JS, Wasm-GC, and Native. `bridge` only adapts the runtime for JS hosts.

Full type and function signatures are in the [root package](../../rive/pkg.generated.mbti), [player](../../rive/player/pkg.generated.mbti), and [JS interface](../../rive/bridge/pkg.generated.mbti). The [downstream consumer](../../test/consumer_test.mbt) demonstrates loading bytes from an external module, selecting an artboard, sending pointer input, and reading a frame.

## Reading files

| Goal | Entry point | Result |
| --- | --- | --- |
| Inspect the header and raw records | `@rive.decode(bytes)` | `RivFile` contains the version, file ID, property type table, and ordered object records. Decode failures raise `DecodeError`. |
| Access timelines | `@rive.animations(file)` | Each `Clip` records its artboard, and its start and end frames define the work area. |
| Inspect callback keyframes | `@rive.callbacks(file)` | Callback tracks are separated by artboard, timeline, and target. |
| Sample a property | `@rive.sample(track, frame)` | Frames are the unit. Inputs outside the start and end frames take the adjacent endpoint. Empty tracks or NaN return `None`. |
| Trace keyframe sources | `@rive.animations_with_key_sources(file)` | Returns `(clips, sources)`. `sources[c][t][k]` is the zero-based index in `file.objects` of `clips[c].tracks[t].keys[k]`. |
| Replace sample endpoints | `@rive.sample_with(track, frame, resolve)` | Passes the key index within the track and the original value to `resolve`, then applies the track's interpolation rule to the return value. Original keyframes are unchanged. |
| Locate raw properties | `@rive.decode_with_offsets(bytes, kind=409)` | Returns the file and a property-position table for the selected object kind. Keys are the zero-based file object ordinal and property number. Values are the byte offset where value encoding starts. A duplicate property uses the last value, and another file must be read again. |
| Prepare playback | `@player.load(bytes)` | Validates artboards, animations, and resource references, then returns a `Movie`. |

The raw decoder preserves known property types and tries the file's type table for fields absent from the [property dictionary](../../rive/schema.mbt). When strings and byte strings share one type number, content that is not valid UTF-8 is kept as `Blob`. Fields explicitly declared as strings must be valid UTF-8.

Decoding success does not guarantee playback. The inspector can read object records from a file the player rejects for an illegal blend mode. Missing nested artboards or reference cycles are isolated, with remaining content kept and warnings reported.

Timeline keyframes reference interpolators in the current artboard. A keyframe without a reference holds its previous value when it is a hold keyframe, and other numeric tracks use linear interpolation. If an explicit reference names a missing interpolator, the player skips every property track of that animation object and keeps other objects on the same timeline. Raw records remain inspectable. State machine transitions behave differently: an unresolved ordinary curve falls back to a linear blend.

`Movie::vector_geometry(board=0)` extracts the unplayed root vector outlines with artboard, node, and shape opacity temporarily treated as 1. It uses independent state and excludes images, text, and nested surfaces. It supplies geometry input for [compilation per file](compiled-modules.md).

## Selecting and playing

| Rule | Behavior |
| --- | --- |
| Artboard info | `movie.info.boards` lists artboards, timelines, state machines, text, and events. Indices start at 0. A `default_machine` of −1 means no default state machine is specified. |
| Creating players | `movie.play(board=0, machine=0)` creates a state machine instance. `movie.play(board=0, clip=0)` plays one timeline. The arguments are mutually exclusive. With both omitted, the first timeline is preferred, otherwise the artboard's static or nested content remains. |
| Static pose | `movie.play_static(board=0)` or JS `movie.selectStatic(0)` selects the root artboard's static pose explicitly. Playback does not start automatically even with a timeline. Nested content and bindings still update with time steps. |
| Advancing and seeking | `player.advance(dt)` advances in seconds. Zero duration still processes state changes. `player.seek(seconds)` keeps inputs, positions time, and clears earlier events for timeline scrubbing. Both accept finite values from 0 to 86,400. |
| Clip transitions | A state machine switches when a played clip ends and advances the next clip with the remaining seconds. Callbacks queue in occurrence order across clips. Time waiting for input after a clip does not accumulate into the next clip. |
| Loop exits | A looping clip can specify an exit time per round. If the current transition disallows early exit, a missed exit interval waits for the next round. For a clip looping every 250 ms that exits only at the end, a blend finishing at 400 ms next exits at 500 ms. |
| Step precision | Timelines advance by single-precision seconds per step. Near a critical frame, 60 calls to `advance(1.0 / 60.0)` and one `seek(1.0)` can land on opposite sides of a loop boundary. Replay with the same step sequence. Whole-frame quantization changes only the sampling position and retains the subframe remainder. |
| Multiple turns | When a looping animation wraps through multiple turns in one step, callbacks report leaving the current turn and entering the last turn. If every turn's events matter, use a step shorter than one turn and take events after each step. |
| Reading frames | `player.picture()` only reads the current frame. Repeated reads do not advance animation, fire callbacks, or accumulate bone transforms. Players from one `Movie` each own their clock, inputs, and nested instances. |
| Nested mapped time | A property binding can control nested animation mapped time. Full-weight remaps during state machine playback usually display in the same step. Partial weight, a following animation, or a nested state machine applies the new bound time on the next advance. Static playback also applies new time on the next advance. Parent timeline writes sample in the same step. |
| Timeline and state modes | Independent timelines support once, loop, ping-pong, reverse, work area, and whole-frame quantization. State machines support direct blending, numeric pose blending, and cubic or elastic transitions. Switching from the current blended pose happens only when the in-progress transition allows early exit. |
| Bound transition duration | Transition duration can bind to a current view model number. Ordinary durations round to milliseconds and treat negative values as zero. Percentage durations use the leaving animation's length. Mid-change edits keep the completed ratio, and zero shows the target immediately. A child inheriting the parent model directly uses the new duration in the same step. A local model write takes effect next step. Replacing only the parent keeps child local duration interpolation. |

## Input, events, and data binding

| Area | Rule |
| --- | --- |
| Numeric and nested inputs | `input(index, value)` accepts finite numbers. Booleans and triggers use 0 or 1. Triggers clear after each layer reads them. Nested inputs use `nested_input`, `set_nested_input`, and `fire_nested_trigger` with paths starting at the current artboard. |
| Pointer dispatch | Convert positions to root artboard coordinates before `pointer_move`, `pointer_down`, `pointer_up`, and `pointer_exit`. `pointer_up` handles clicks when press and release positions match. Hosts that hit test themselves call `pointer` with the component ID and event number. Use one dispatch path per click. |
| Pointer buttons | `button` uses Rive numbering: primary `0`, secondary `1`, middle `2`. Press and release must use the same number. The player tracks one pointer, and the offline preview forwards only the primary pointer's primary button. |
| Dragging | A target with a drag listener starts dragging on the first move after press, even with unchanged coordinates. `preserveOffset` drag actions start from that move. Releasing after dragging a parent artboard does not click a child underneath. Call `pointer_exit` when the pointer cancels. |
| Capture phase | Use `pointer_down` with coordinates for capture-phase press notifications. Capture listeners run from outer to target before ordinary listeners. Press observation is supported. Listeners requesting stopped propagation still report a `Listener` warning. |
| Align target | `ListenerAlignTarget` needs positioned events. Direct following moves the target to the pointer. `preserveOffset` records the start on first entry and then applies displacement. A direct press can establish the start. Re-entering after exit ignores the previous position. Missing targets or non-invertible parent transforms skip movement. |
| Events | `events()` reads recent events, and `take_events()` reads and clears them. Take events before the next `advance` to keep them. The preview displays link and audio events as text, and the host decides follow-up actions. |

### Component properties

| Item | Behavior |
| --- | --- |
| Reading values | `component_value(name, property, path="")` reads current or nested artboard properties. JS uses `componentProp(name, property, path = "")`. The current pose value wins, then the file value. An unwritten custom color (836) defaults to `0xFF1D1D1D`, and an empty custom enum option (872) is `0xFFFFFFFF`. MoonBit uses `Color` and `Uint`. An empty name matches only unnamed components that own the property or declare its value type. |
| Shape length | A shape's `length` (781) is read-only and returns `Float32` in MoonBit. It sums path lengths in current artboard coordinates including closing edges. Stroke width, path trimming, and clipping do not change it. A transparent shape can keep its last visible local outline, while a shape used as a clip source still updates. |
| Bound values | Bound numbers can drive properties such as text width. Bidirectional direction still cannot let the model change shape length. After separate model overwrites, writeback waits until path length actually changes. |
| Timeline writeback | If a timeline writes a component property back to the view model, other layers of the same state machine can respond in the same advance. |
| Component triggers | MoonBit `fire_component_trigger("Press")` and JS `fireComponentTrigger("Press")` trigger the same-name component on the current artboard. `path` searches nested artboard names separated by `/`. A missing artboard or trigger raises an error and leaves state unchanged. |
| Trigger count | Read the `Uint` count of property 870 immediately after triggering. `advance(0.0)` or JS `picture(0)` lets the state machine respond. Reading the picture alone does not process triggers. Each layer judges independently, so later conditions do not re-consume an old trigger. Rebinding preserves the count, and the new model observes from the bind-time count. |

### Scrolling

| Topic | Behavior |
| --- | --- |
| Coordinates and result | `player.scroll(x, y, dx, dy)` and JS `movie.scroll(x, y, dx, dy)` use root artboard coordinates. `x` and `y` are the pointer position, and `dx` and `dy` are content displacement. Pass negative `dy` to see content below. Convert displacement with coordinates. `true` means the artboard accepted the scroll. |
| Gesture continuation | Later wheel events of one gesture go to the accepting scroll region. Idle time advances with `advance(dt)`. `picture()` reads displacement immediately, and repeated reads do not move content. After a pointer drag crosses the scene threshold, release no longer triggers that click. Bound inertia, bounce, or snapping continues on later advances. Scrollbars drag, and tracks click to jump. |
| Nested regions | A nested scrollable region handles wheel input under the pointer first. Once the inner region reaches its edge, a new wheel gesture can go to the outer region. Snap points for looping lists can cross the start and end boundary. |
| Focus scrolling | For an offscreen layout item, focus scrolls immediately when no scroll physics is bound. Elastic scrolling approaches frame by frame with `advance(dt)`. `ClampedScrollPhysics` does not change displacement on focus change automatically. Hosts can read focus bounds and semantic node positions during scrolling. Manual scrolling interrupts automatic scrolling. |

### Focus and keys

| MoonBit | JS | Behavior |
| --- | --- | --- |
| `focus_next()`, `focus_previous()` | `focusNext()`, `focusPrevious()` | Move forward or backward in focus tree order. Returning `false` lets the host continue navigation. Whether reaching a boundary clears, loops, or stays depends on scene settings. |
| `focus_target(id, path="")` | `focusTarget(id, path = "")` | Selects a component ID that owns focus data. Nested paths use `/` between component names. Unfocusable, hidden, or missing targets do not receive focus. |
| `focus_semantic(key)` | `focusSemantic(key)` | Focuses the corresponding component in the same instance using the key of a currently visible semantic node. Invisible, unfocusable, or removed targets return `false`. Triggering a click first is not required. |
| `clear_focus()` | `clearFocus()` | Clears focus, runs blur listeners, and cancels pending focus requests waiting for rows to mount. |
| `focus_bounds()` | `focusBounds()` | Returns `[minX, minY, maxX, maxY]` on the root artboard. With no focus or no layout box on the focused target, MoonBit returns an empty array and JS returns `null`. |
| `key_input(key, modifiers=0, is_down=true, repeat=false, system_modifier=8)` | `keyInput(key, modifiers = 0, isDown = true, repeat = false)` | Returns whether the scene accepted the key. Repeated keys pass the down state and `repeat=true`. Release passes `false` as the down state. |

Keys use [Rive key codes](https://github.com/rive-app/rive-runtime/blob/8f65f9129ea55002c5021a4c631a1642368de7c2/include/rive/input/focusable.hpp), for example A is 65 and Enter is 257. Modifiers combine by bit, with Shift 1, Ctrl 2, Alt 4, and Meta 8. Accepting a key only means it matched an input rule. Script actions in the file are still not executed.

### Text input

| Topic | Rule |
| --- | --- |
| Committed text | Hosts send committed strings with `text_input(text)` or JS `textInput(text)`. An input box returns `true` when accepting text even at the length limit. Actions that only listen for text can update bindings and return `false`. Use the return value to decide whether to continue processing, then read bindings and the picture. |
| Keys and text | Keys and text are delivered separately. Arrow keys, Home, End, Backspace, Delete, and selection use the key interface. Multiline boxes accept Enter for a new line. Select all, undo, and redo use the system modifier. MoonBit defaults to Meta, and Windows hosts should pass `system_modifier=2`. Only 2 and 8 are accepted. JS chooses by host platform. Ordinary key listeners see raw modifiers. |
| Caret and masking | In a scroll viewport, clicking trailing whitespace after text places the caret. Primary click outside blurs. Caret position uses estimated glyph width. Multi-click word or line selection and drag-edge auto-scroll are not implemented. Masked fields draw dots while the binding keeps raw text. Custom debug panels and logs must handle sensitive values themselves. |

### Artboard joystick

| Topic | Rule |
| --- | --- |
| Setting axes | A `Joystick` in an artboard samples an animation on two axes. Call `player.set_joystick(id, x, y, path="")` or JS `movie.setJoystick(id, x, y, path = "")`. Pass the joystick component ID in its artboard. A nested `path` uses host component names separated by `/`. Component IDs separate same-name joysticks. |
| Values and failures | Typical axis values are −1, 0, and 1 for timeline start, midpoint, and end. The file reverse flag can swap directions. Values must be finite and within single-precision range. An invalid component, path, or axis returns `false` and leaves both axes unchanged. Animations, bindings, or scene control points can also update axes. Use the [gamepad](#gamepad) interface for physical devices. |

### Gamepad

The host explicitly submits device events. In MoonBit use `player.submit_gamepads(data)` with `Bytes`. In JS use `movie.submitGamepadsFromBuffer(data)` with a `Uint8Array`. The offline preview does not enumerate or read devices proactively.

Input uses the [Rive v2 batch format](https://github.com/rive-app/rive-runtime/blob/8f65f9129ea55002c5021a4c631a1642368de7c2/src/input/gamepad_batch.cpp). Multi-byte numbers are little-endian. The batch starts with a `uint32` equal to 2. Each record then starts with a type byte and an `int32` device ID.

| Type | Fields after the device ID |
| --- | --- |
| 0 Connect | Mapping, button count, axis count, and one padding byte, each one byte, followed by `float32` values for every button and axis in order. Mapping 0 is the standard gamepad. Reconnecting resets that device's snapshot. |
| 1 Update | One byte change count. Each item is an input type byte (0 button, 1 axis), one byte index, and a `float32` value. |
| 2 Disconnect | No extra fields. The device must reconnect before another update. |

Returning `true` means the batch was accepted. Whether actions fire also depends on focus and listeners. A malformed format, an update for a disconnected device, an out-of-range index, or a non-finite value returns `false` and the whole batch has no effect. Selecting another artboard or reselecting the current artboard requires submitting device connections again.

### Semantic actions

`player.semantic_nodes()` returns visible nodes in reading order. JS calls `movie.semanticNodes()`. Reading does not advance playback. The host exposes operations from each node's `actions`, then calls `semantic_action(key, action)` or JS `semanticAction(key, action)`. A successful action returns `true`, and bindings and selected state can be read immediately. Hidden targets, invalid keys, or mismatched actions return `false` without firing pointer events.

| Field | Meaning |
| --- | --- |
| `key`, `parent_key` | Keys are only valid within the current selection. The root node's parent key is an empty string. The same label can belong to different instances, so re-enumerate after switching artboards. |
| `label`, `role` | Readable name and Rive role number. An unnamed interactive node can derive its name from descendant text or images. |
| `value`, `hint`, `heading_level` | Authored semantic text of the node and its heading level. Each instance reads its own values, and keyed timelines update them. Text keeps its whitespace and Unicode exactly. It is never derived from `label` or read from text buffers. Missing properties report empty strings and `0`. |
| `selected`, `expanded`, `state_flags`, `trait_flags` | Selected and expanded state plus state and trait bits. A focusable component holds focus when the first semantic node of the component satisfies `state_flags & 128 != 0`. |
| `x`, `y`, `width`, `height` | Bounding rectangle in root artboard coordinates. An empty group can take bounds from its descendants. Nodes remain actionable when animation temporarily makes their size zero. |
| `actions` | Currently available `tap`, `increase`, and `decrease`. Nodes with only pointer listeners do not automatically gain semantic actions. |

### View model

| Topic | Behavior |
| --- | --- |
| Access and writes | `vm_properties()` enumerates properties on the current binding instance. `vm_get("child/title")` uses slash-separated paths and returns `None` when missing. Typed writes use `vm_set_number`, `vm_set_boolean`, `vm_set_color`, or `vm_set_string`. Colors are 32-bit ARGB. Enums use zero-based index `vm_set_enum` or name `vm_set_enum_name`. `vm_trigger` increments the trigger count. Call `advance(0.0)` after a batch. |
| Listener notification | Multiple listeners on one property notify in file subscription order. Only value changes notify, and two consecutive `vm_trigger` calls fire twice. Listeners read the current value when they run. |
| Trigger reports | `trigger_count` increments in the current step. Listeners on the property can belong to any artboard's state machine and run on their own next advance. |
| Event reports | `events()` and `take_events()` return emitted events in the current step. Nested artboard events notify listeners on their artboard in the current step. Only listeners on the emitting state machine wait for the next advance. |
| Zero advance | Advancing zero seconds counts as an advance. Transitions caused by pointer or key inputs still run listeners in the current step. Reading a frame, seeking, and taking events do not make those listeners run earlier. |
| Artboard properties | An artboard property has `kind` `"artboard"`. Read the file artboard index from `number` in `vm_get(path)` or `movie.vmGet(path)`. Set with `vm_set_artboard(path, index)` or `movie.vmSetArtboard(path, index)`, and pass −1 to clear. Missing paths, type mismatches, or out-of-range indices raise and keep the original value. JS accepts only signed 32-bit integers. The preview dropdown offers clear and the first 64 artboards, and shows out-of-range selections. |
| Nested artboard binding | After writing an artboard property bound to a nested artboard, `advance(0.0)` or JS `movie.picture(0)` shows new content. Repeating the same source preserves inputs. Changing or clearing ends the press state, clears child focus, and invalidates old semantic keys. The new artboard's first supported state machine starts automatically. Selecting the current artboard, an ancestor, or a subtree beyond the nesting limit keeps displayed content. |
| Text style bindings | Changing a bound text style can change font size and paint. A style artboard without a matching text style keeps the last applied style, and clearing restores file style and size. An invalid direct binding on a text run returns that run to its own style. Shared style size and paint can change with input. Text run pointer hits use estimated glyph width and can differ at kerning or wrapping. Style artboards use only paint, bindings, and the default state machine, without expanding nested artboards. |
| Reset and rebinding | `reset_view_model()` restores the default instance, and `reset_view_model(blank=true)` uses a blank instance. Selecting by name is supported. A missing name leaves the original instance and edits in effect. A successful switch makes nested artboards read the new instance on next evaluation. To refresh immediately, preserve needed events and call `advance(0.0)`. Rebinding preserves playback position, state machine inputs, and pending events. |
| Global models | File-defined global view models are shared within one player, including nested artboards and list rows. Another player has its own defaults. Rebinding rebuilds the set. Host accessors such as `vm_get` still start from the main model bound to the current artboard. |
| Name paths and overrides | Name paths reference current, parent, or global properties. A child overriding some properties reads the rest from outer levels. Local overrides support numbers, booleans, strings, colors, enums, triggers, and [image properties](#image-properties). Nested overrides still limit lists, submodels, other resources, and artboard references. Missing name tables or damaged paths are not interpreted as numeric indices. |
| Bidirectional local bindings | A child local model updates the parent through reverse or bidirectional bindings, and written values are readable after pointer event processing. Seeking keeps current values for properties without animation tracks and takes target-time values for tracked properties. `SourceToTargetRunsFirst` chooses whether the initial local value comes from the parent or child. `Once` limits parent-to-child syncs, while later child edits still write back. |

List paths append a zero-based decimal index after the property name. For example, `vm_properties(path="menu/0")` lists the first item's properties, and `vm_get("menu/0/label")` reads its name. After positions are swapped, the same path points to the item in the new position. Other properties can still reference an instance moved out of the list.

| MoonBit | JS | Behavior |
| --- | --- | --- |
| `vm_list_length(path)` | `vmListLength(path)` | Returns the current item count. When the path is missing or the property is not a list, returns `None` and `null` respectively. |
| `vm_list_insert(path, index, model, instance="")` | `vmListInsert(path, index, model, instance = "")` | Creates an item by model name from the file. Without an instance name, prefers the default template, and otherwise creates a new instance. |
| `vm_list_remove(path, index)` | `vmListRemove(path, index)` | Removes the selected row and updates indices of following rows. |
| `vm_list_swap(path, first, second)` | `vmListSwap(path, first, second)` | Swaps two rows. Following upstream rules, equal valid indices still notify bindings. |

| List operation | Behavior |
| --- | --- |
| Edit results | Successful edits return `true`, and out-of-range indices return `false`. Invalid paths or models, missing instance names, or insertions exceeding capacity or depth raise errors. JS indices must be signed 32-bit integers. After edits call `advance(0.0)`, and list change conditions consume the batch once. |
| Artboard list binding | With `ArtboardComponentList`, the player prefers a valid mapping rule and otherwise the first artboard matching the item model. Items without an artboard remain in the data list. Multiple positions can reference one data item, each keeping its row artboard animation, hover, and focus. Focus follows the original row after swap. A new row inserted at the same position after removal does not receive the old press click. Re-read semantic keys after rebinding. |
| Text run overrides | `set_text_run` and `set_text_run_by_id` override existing text. Direct text takes precedence over frame property values. Update the bound property when animation or data binding must keep controlling the field. |

### Image properties

An image property has `kind` `"image"`. Read the current file asset index from `VmValue.image` returned by `vm_get(path)`. It is `None` when unselected. JS `movie.vmGet(path)` omits the `image` field when unselected. Index 0 is valid. When enumerating candidates, keep entries in `movie.info.assets` whose `image` is `true` together with their original indices. Images, fonts, and other assets share this table.

| Operation | MoonBit | JS |
| --- | --- | --- |
| Select an image in the file | `player.vm_set_image(path, Some(index))` | `movie.vmSetImage(path, index)` |
| Clear the selection | `player.vm_set_image(path, None)` | `movie.vmSetImage(path, null)` |
| Apply bindings and keep playback time | `player.advance(0.0)` | `movie.picture(0)` |

A wrong path, mismatched property type, out-of-range index, or reference to another asset kind raises an error and leaves the original value unchanged. JS accepts only a non-negative signed 32-bit integer or `null`. The property can be read back immediately after writing. Setting the same index repeatedly or clearing repeatedly takes effect once. The picture updates on the next evaluation, and after clearing, images following the property are no longer displayed. Use [`setImage`](#drawing-a-frame) to supply pixels for existing assets. Image properties store only indices and accept neither URLs nor image data. The offline preview lists the first 64 images, the current selection when out of range, and "no image".

### List-driven outlines

When a file binds a model list directly to a `ListPath`, each valid model instance provides one vertex. Vertex position, angle, and length are determined by semantic tags on numeric properties in the file, so property names can vary. Angles use degrees, and control point coordinates are offsets relative to the vertex. A missing component takes zero.

After changing a component, call `advance(0.0)` or JS `movie.picture(0)`. Drawing and pointer hit testing use the same updated curve. Fewer than two valid vertices produce no outline.

After reordering, each position updates only the properties declared by the new model. A coordinate-only model can inherit the control point direction and length at that position. `Once` fixes members and order at first bind, while numeric values on those instances can still change the shape. When a converter supplies the list, the artboard reports `ListPath`, and the binding does not generate an outline.

### Binding converters

| Topic | Rule |
| --- | --- |
| Numeric mapping | Bindings can clamp lower and upper bounds separately per file interval settings, or wrap out-of-range values. With wrap, an input exactly equal to the upper bound still returns the upper bound. Mapping supports reverse, hold, and file-level easing curves. Bidirectional writeback swaps input and output intervals. A zero-width input interval returns the output interval start. |
| Time interpolation | Numbers and colors support time interpolation. A binding takes its initial value when established, and changes after settling approach the new target. Values can be retargeted before interpolation ends, and zero duration takes the new value immediately. Repeated picture reads or seeking do not consume interpolation time. List items keep their progress after reordering, while rebinding the view model takes initial values from the new instance. |
| View model drivers | View model numbers can control one-dimensional blend position, direct blend weight, and transition conditions. With `Once` on the main input binding, editing the main input directly does not trigger an update. A bound duration can still trigger reevaluation. Setting `Once` only on duration fixes the duration while the main input still changes. Read values again after rebinding the view model. |
| Numeric conversion | Colors convert as signed 32-bit integers to single precision, and enums use the option index. Components keep raw ARGB bits. Strings parse a leading decimal number with optional sign and exponent. `1a1a` becomes 1 and `a1a1` becomes 0. Hex strings are unsupported, and unparseable values or results outside finite single-precision range return 0. |
| Formulas | A [formula](../../rive/player/formula.mbt) evaluates operators, parentheses, and functions in file order. Inputs, constants, and bound parameters use single precision. Changing a parameter updates the result even if the main input keeps its value. Reverse conversion evaluates the same expression. |
| Formula failures | An empty formula or an expression without a single result returns the input. Non-finite results are not written to numeric component or model properties. Random functions and script converters keep a `DataConverter` warning. Executable group members still process the current value. A [converter group](../../rive/player/binding.mbt) detects cycles by path and skips steps deeper than 16 levels. Branches of one evaluation share the computation limit. |
| String templates | Templates take arguments by name, zero-based position, or occurrence order. Defaults are `${player}`, `${0}`, and `${}`. Only an empty key consumes the next sequential argument. Files can specify a delimiter. For example, `{player} got {0:%d} right` with score 8.6 renders as `Ana got 9 right`. `\{` outputs a left brace. Unmatched placeholders output an empty string. |
| Formatting | Number formats support decimal, octal, hexadecimal, fixed point, and scientific notation. Width and precision are each limited to two digits, and unrecognized formats use the default representation. Arguments can have their own bindings and converters. A `Once` parameter keeps the first evaluation result and evaluates again after rebinding. Reordering a list keeps the original item's value. |
| Expansion limits | A single expansion outputs at most 65,536 UTF-16 code units, and truncation preserves complete characters. The [parser](../../rive/player/string_template.mbt) keeps raw text after more than 4,096 segments, and nested conversions share the computation limit. For unresolvable converter references, check the artboard's `DataConverter` warnings. |

### Row artboard size and position

Size overrides match the artboard after mapping. The first rule matching the artboard is preferred. When there is no exact match, the last rule that applies to all artboards is used. Animation can change row size during playback.

Rows in layout containers support fixed, percentage, fill, and hug sizing. When an override hugs only height while width is fixed or fill, height still uses the row artboard's original setting. Width and height are both measured only when both axes hug.

Normal lists can follow a path. Start, end, and offset determine each item's position along the path. With only one item, its position is start plus offset. Rows rotated along the tangent may look wider than their clickable area because hit testing and focus use positions on the path and ignore the row's own tangent rotation, matching the reference runtime.

### Virtual lists

When virtualization is enabled, the player mounts rows by viewport and buffer range. List length still counts all data items. Draw commands and layout boxes may include buffered rows, and hosts must preserve clipping. Row size overrides still apply. During virtualization, the scroll viewport determines row positions, and path constraints on the same list are suspended. Infinite scrolling requires virtualization enabled as well.

When navigating to an unmounted target, `focus_next()` or `focus_previous()` can return `true` first. `has_focus()` may still be `false`. Keep advancing the player, then read focus bounds after the target row mounts. Moving the item during the wait makes focus follow it. Removing the item prevents a new row inserted at the same position from receiving that request.

## Drawing a frame

| Field | Use |
| --- | --- |
| `draws` | Draw in array order. Apply the artboard-space mask first, then the current shape's transform. Text and images share draw order with vector shapes. |
| `draws[i].paints` | A paint's `paths` of `None` uses the shape outline, while `Some([])` has no visible path. Arc length trimming and dashes can produce separate stroked paths. |
| `paint.stroke_transform` | When a shape or layout disables stroke width scaling, draw the paint's own `paths`, gradient axis, and this matrix. The paths already contain the shape transform, so use this matrix in place of `draw.transform`. Other paints still use the draw item transform. |
| `paint.feather` | Strength, offset, and scope for [paint feathering](#paint-feathering). It is `None` without feathering, and JS omits the field. |
| `draws[i].surface` | A [nested artboard on a mesh](#nested-artboard-meshes) contains its own local draw items. In ordinary draw items it is `None`, and JS data omits the field. |
| `bones` | Joint and end positions of each visible bone on the root artboard, including parent transforms, IK, and nested artboard transforms. The bone overlay draws separately. |
| `layouts` | Position, name, and size of layout boxes on the root artboard, useful for inspecting rows, columns, wrapping, stacked layout, and nested content. |
| `clips`, `frames`, `rates` | Aligned by layer, giving the representative timeline index, current frame, and signed playback rate in turn. |
| `contributions` | Layer, timeline, frame, and weight of blend sources. Direct blending applies in file order, and weights can sum to something other than 1. |

Ordinary children in a stacked layout (Stack) share the container's content area. Fill children can cover the background, while fixed-size children position according to container alignment or their own horizontal alignment setting. Automatic margins distribute remaining space first. Relative offsets affect both drawing and hit areas. Nested artboards can overlap.

With layout animation enabled, the first frame uses the computed size directly. When position or size changes, `layouts` gives the currently displayed layout box. Layouts can inherit parent settings or use their own duration and linear, cubic, or elastic interpolation. Elastic curves may temporarily overshoot the target. Keep advancing and process hit testing and focus against the current frame.

Invalid durations or unknown interpolation types found during import report `LayoutAnimation` and immediately use target values. A file that specifies scripted interpolation reports `ScriptedInterpolator`. The player does not execute scripts and shows linear progress when no usable curve exists.

Grid layout supports fixed values, percentages, fraction units (`fr`), auto tracks, and `minmax`. Row and column indices start at 1, with 0 for auto placement and −1 for the last explicit track. After changing placement or span through a numeric binding, call `advance(0.0)` before reading layout boxes. When tracks are missing or configuration is outside support, check `LayoutGrid` warnings.

Shapes, text, and images with `LayoutParticipant` can occupy their own box in flex, grid, and stacked layouts. `layouts` gives the box assigned to the host component. Rotation, local offset, image fit, and text origin make actual drawing bounds differ from the layout box. A layout box can still exist when an external resource is missing. To decide whether an image can display, also check asset content.

When a layout component enables clipping, directly attached fills and strokes are clipped by its own outline. An independent foreground layer (`ForegroundLayoutDrawable`) uses the same outline and transform, can draw outside that component's bounds, and remains clipped by outer containers.

The [Canvas adapter](../../packages/host/canvas.mjs) renders draw commands. The [image module](../../packages/host/images.mjs) handles PNG, JPEG, WebP, and mesh deformation. The [text module](../../packages/host/text.mjs) handles browser font loading and measurement. Fonts and images share file-level asset numbers, and binary content is obtained separately through `font_bytes` and `asset_bytes`.

The [JS host](../../packages/host/runtime.mjs) uses `new Movie(bytes)` and `select(board, clip, machine)`, passing −1 for unspecified indices. `picture()` reads, `picture(dt)` advances, and `picture(seconds, true)` seeks. When only interaction results are needed, `advance(dt)` advances the same step without building a picture. `inputs()` corresponds to MoonBit `Player::input_values()` and returns a read-only copy of current inputs. When image preparation completes, the Promise returned by `ready()` resolves, and `imageIssues()` reports missing or failed assets. `setImage` can supply missing images. When replacing the file, call `dispose()` to release image resources and Wasm-GC handles, and do not use the disposed instance. Font registrations owned by the host must be released separately.

### Backend selection

The [offline preview host](../../packages/host/runtime.mjs) selects the backend when the module loads. Node reads the `RIVE_BACKEND` environment variable, and the page reads the `backend` query parameter. Values are `js`, `wasm-gc`, or `auto`, defaulting to `auto`. It tries the Wasm-GC bridge first and falls back to JS when compilation or instantiation fails. Explicitly requesting `wasm-gc` on an unsupported engine throws an error explaining why. The module exports the selected `backend`. Some Node versions can parse GC types but lack the required string builtins or imported string constants, so automatic mode uses JS there. See [compatibility verification](../development/verification.md) for checked browser and Node versions.

### Wasm-GC bridge interface

The [Wasm-GC interface](../../rive/bridge/exports_wasm.mbt) and [JS interface](../../rive/bridge/exports_js.mbt) share [most exports](../../rive/bridge/exports.mbt). The table below lists differences in passing handles and bytes.

| Item | JS interface | Wasm-GC interface |
| --- | --- | --- |
| File data | `loadRive(Bytes) -> Handle` | First call `reserveRive(len)` to obtain a staging offset (returns −1 on growth failure), write bytes into exported `memory`, then call `loadRive() -> Int` to get a handle number |
| Handle parameter | `Handle` | `Int`, where 0 means an invalid or released handle |
| `assetBytesRive`, `fontBytesRive` | Return `Bytes` | Return length with bytes at the offset given by `stagedRive()`. The host must copy before the next call. Growth failure returns −1 |
| `submitGamepadsRive` | Accepts `Bytes` | Accepts the byte length already written to the staging area |
| Other string and numeric parameters | Same | Same |
| `Bool` result | Boolean | 0 or 1 |
| Release | Collected by GC | `releaseRive(Int)` clears the table entry. Numbers start at 1 and reuse free slots |

The staging area sits after module memory and grows in whole pages. When capacity is insufficient, it takes the larger of `len` and twice the current capacity. Growth failure makes `reserveRive` return −1, and the adapter makes `describeRive` report a load error. The [JS adapter](../../packages/host/wasm-bridge.mjs) wraps handle numbers in opaque objects and releases them after collection. Pages do not need manual release, and staged bytes are overwritten on the next call.

### Paint feathering

Fills, strokes, glyphs, text backgrounds, and decorations each carry feathering parameters. They affect only the current paint. Layout, pointer hit testing, and semantic regions still use the original geometry, so pixels softened outside the outline do not expand the click area.

| `FeatherDraw` field | Meaning |
| --- | --- |
| `strength` | Softening strength in path units. The file default is 12 when omitted, and negative values are treated as zero. The Gaussian standard deviation is half the strength. |
| `offset_x`, `offset_y` | Horizontal and vertical offsets, defaulting to zero. A zero strength still processes offsets. |
| `local_offset` | When true, offsets use the paint path's local coordinates. When false, the offset vector shares artboard coordinates with the current display list's mask and already includes outer artboard rotation and scale. |
| `inner` | When true, shows only the softened edge inside the original fill. Strokes are always false. |

Outer feathering applies translation before softening. Inner feathering keeps the original outline clip, cuts the outer-area hole with the offset outline, then softens the remainder. Paints with their own path use the path after trimming or dashing.

The [offline preview](../../packages/host/feather.mjs) uses Canvas 2D Gaussian blur. Under non-uniform scaling, the maximum stretch ratio converts to pixels and both axes use the same radius, so edges in the narrower direction may be wider than native rendering. When the browser lacks filters or transform query support, the preview warns and keeps the ordinary paint.

### Image fit and slicing

Layout containers can control image size directly or assign an independent layout box to an image with `LayoutParticipant`. Files before 7.2 use the scale computed by layout. Starting with 7.2, each axis's image scale is also multiplied by layout scale. The image's own rotation and position still apply.

In `resize` mode, an image controlled directly by a container keeps its original position, while an independently placed image also aligns its origin to the layout box. Ordinary groups block direct size propagation from the container, while Solo propagates size to its active branch.

An `NSlicer` under an image divides regions with horizontal and vertical slice lines. When scaling, edges can keep their original pixel width, while other regions stretch, repeat tile, or hide as configured. Read mesh vertices, texture coordinates, and triangles from `draw.image.mesh` to draw. Use the draw item's transform, which already includes the image origin. Hidden regions have no triangles, and the mesh can be empty when the entire image is hidden.

Starting with format 7.5, pointer listeners check the image's current outline, including when the listener is attached to a parent group. Hidden image regions do not accept clicks, while visible components with zero opacity can still be hit. Images from earlier formats provide no pointer hit area. The core uses file resources and geometry to determine the region, and the host still must check whether the image decoded successfully.

For unsupported hosts, unavailable asset dimensions, or limits exceeded during slicing, check `Mesh` or `NSlicer` warnings.

### Nested artboard meshes

Ordinary nested artboard content appears directly in parent draw order. When a `NestedArtboard` draws through an explicit mesh or slice, its content is placed in `draw.surface`. Custom renderers process it in this order.

1. Create a local canvas using `surface.width` and `surface.height` with its top-left corner as origin. Draw `surface.draws` in order, with masks and transforms active in the local canvas. Fonts and images still come from the same file.
2. Use the local canvas as a texture and sample it with normalized texture coordinates and triangles from `surface.mesh`. Apply `draw.masks` in the parent first, then `draw.transform`. When compositing, apply `draw.opacity` once and `surface.blend`.
3. Calls to `pointer_down`, `pointer_move`, `pointer_up`, and `scroll` still pass root artboard coordinates. Hidden regions do not respond to presses. Leaving the mesh ends hover, while an already started drag can continue. Wheel displacement converts through the triangle under the pointer.

Draw items carrying meshes and their child items retain nested ID `-1`. Use the artboard path to read inputs on the corresponding instance. Repeated tiles can draw the same joint in multiple places, while debug `bones` and `layouts` still report root artboard coordinates before mesh deformation.

Only ordinary nested nodes can carry a mesh. `NestedArtboardLeaf` and `NestedArtboardLayout` keep their original drawing method. The browser needs offscreen canvas support. If explicit mesh texture coordinates fall outside 0 to 1, Canvas clips content outside that range. Import reports `MeshUV` for such coordinates.

### Vector slicing

`NSlicedNode` changes descendant shape paths by slice lines. Paths in the draw item's `paths` and in masks already contain the deformation, so the host only needs to apply each transform. Segmented curves still use cubic control points. When multi-level slice nodes nest, a shape uses the nearest layer. Each direction supports at most 64 slice lines, and exceeding the limit keeps the original outline and reports `NSlicedNode`.

Pointer hit testing uses deformed outlines and masks, and zero-area fills have no hit area. Compared with the official C++ shape listener, points near a diagonal edge but outside the outline, and points falling in clipped regions, may produce different results.

### Text size and baseline

`TextDraw.vertical_trim_top` and `vertical_trim_bottom` specify the top edge of the first line and bottom edge of the last line. When both are 0, the font's original ascent and descent are kept. Auto-size text boxes adjust height by the following edges, while fixed boxes keep their specified size.

| Value | Top edge | Bottom edge |
| --- | --- | --- |
| 1 | Top of capital H | Alphabetic baseline |
| 2 | Top of lowercase x | The font's natural descender |
| 3 | Highest point of actual glyphs on the first line | Lowest point of actual glyphs on the last line |

Containers sized to text prefer metrics from embedded TrueType or OpenType fonts. When no readable font tables exist, they use estimated glyph width and line height. Ligatures, complex text shaping, and variable font instance differences can make glyphs actually drawn by the host exceed the measured box.

When `overflow == 5`, Canvas tries to shrink the font size to fit the text box. Text runs, letter spacing, and line height scale by the same ratio. When the host supports variable font axes, layout and drawing both use the axis values specified by the file. Missing fonts or hosts that do not support the relevant axis may produce different glyph widths and wrap positions.

Starting with 7.3, files allow layout boxes to limit font size. Starting with 7.4, hug containers default to measuring at the scaled font size. Disabling `fitFontSizeResizesBox` reserves space at the original font size. Older files keep the behavior of their respective versions.

When `TextDraw.fit_font_scale` has a value, the host draws style font size, letter spacing, and line height at that ratio. Applying the ratio again during drawing creates a gap between a title and neighboring content. MoonBit returns `None` when no usable ratio exists, JS frames omit the key, and Canvas lays out using the original overflow setting.

`TextStyleDraw.background` stores corner radius and background paint, and `decorations` stores decoration lines. Find the style through the text run's `style` index. Draw the background and underlines (`kind == 0`) first, then glyphs, and finally strikethroughs (`kind == 1`). Even when glyphs have no fill or stroke, the background and decorations can still be visible.

`TextDraw.modifiers` contains opacity, transforms, and variable font axes applied to text. When there is no effect group, the field is `None` and JS frames omit the key. Ranges count by character, non-whitespace character, word, or line. `run` specifies Unicode scalars from start to just before end, with an empty array meaning the entire run. Whitespace omitted after automatic wrapping still participates in counting.

Per-character transforms do not change the container's layout size. Canvas processes combining characters by the host's grapheme clusters. Hosts without grapheme segmentation use code points. When the [range computation limit](../../packages/host/text-modifier.mjs) is exceeded, original layout is kept. Paints that rely on glyph outline clipping draw the complete glyph at the highest opacity, and the artboard retains a `TrimPath` warning.

A positive decoration `offset` moves downward, and a negative `thickness` uses font metrics. Without a background, MoonBit returns `None` and JS frames omit `background`. Text backgrounds and decorations support [paint feathering](#paint-feathering). Dashes and path trimming still have limits, visible in artboard warnings.

### Range-based font axes

[`TextModifierGroupDraw.variations`](../../rive/player/text_modifier.mbt) lists axis tags and target values in file order. It is `None` without variations, and JS frames omit the key. Even when `flags` is 0, a modifier can change width or weight.

Custom renderers read starting values from `TextStyleDraw.axes`. When the style does not specify a value explicitly, the player supplements axes used by the run with defaults from the [embedded font](../../rive/player/font_metrics.mbt). Interpolate between starting and target values using the range override amount. When a group specifies the same axis more than once, a later modifier continues from the previous result. For example, `wdth` from 100 to 150 uses 125 at half override.

An axis without a starting value takes the target only when the override amount equals 1 and keeps the original style at other amounts. Canvas font strings separately provide `wght`, `slnt`, and `ital`. Those three axes still start from coordinates in `axes`, and `wght` starts from the font string weight only when no coordinate exists.

Changing width affects wrapping and font size for fitting a text box. Layout boxes sized to text still follow the original style, so wider glyphs may draw outside the box. When the host lacks the font or does not support the target axis, actual glyphs may remain unchanged.

### Text on a path

A `TextFollowPathModifier` can reference a shape or a single path. When vertices change during playback, referencing the whole shape lets text follow outline updates. When referencing a single path directly, text resamples when the path's world transform changes. The `orient` field controls whether glyphs rotate along the tangent, and `radial` controls whether vertical offset follows the normal. Text outside the open interval continues along the endpoint tangent. Wrapping occurs only when the entire closed path is selected.

Custom renderers read modifiers in application order from `TextModifierGroupDraw.follow`. It is `None` without a follow path, and JS frames omit the key. Each [`TextFollowPathDraw`](../../rive/player/text_follow_path.mbt) uses text-local coordinates.

| Field | Reading |
| --- | --- |
| `length`, `from`, `to`, `wrap` | `length` is the total arc length. Start and end are length fractions after offsets and can exceed 1. `wrap` means wrapping is allowed. A zero length does not move text along the path. |
| `spans` | Each span ends at a cumulative arc length `end_distance`, with the first span starting at zero. Different contours have no connecting line. |
| `samples` | `(x, y, angle)` samples equally spaced by distance within a span. The tangent angle is in radians. Sampling positions use the midpoint of a glyph's advance width within the line. |
| `strength` | Blends between original layout and the position and direction along the path. Canvas clamps the effective value to 0 through 1. |

Shape length binding and text layout use different curve subdivision precision. To follow upstream wrap width, read 781 in [component properties](#component-properties). Canvas depends on host font metrics, so glyph edges, ligatures, and complex text layout can differ from native outlines.

## Limits

| Check point | Limit |
| --- | --- |
| [Decoding](../../rive/decoder.mbt) | At most 65,536 type table records, 200,000 objects, and 1,000,000 properties. Unsigned integer fields check bit width, and length prefixes cannot extend past remaining input. |
| [Playback import](../../rive/player/board.mbt) | 16 MiB, at most 512 artboards, 20,000 components per artboard, and 100,000 components across the file. Zero-size library artboards can still carry animations or state machines. |
| [Grid](../../rive/player/grid_tracks.mbt) | At most 256 tracks are resolved per direction, including implicit tracks. Row and column numbers range from −256 to 256, and each item spans at most 64 tracks in one direction. Dynamic values over the limit are clamped, and import warnings check only static configuration in the file. |
| [Flex layout](../../rive/player/layout.mbt) | After multiple children distribute remaining space, at most 4 levels of cross-axis sizes are remeasured along the same nesting path. Deeper nesting may reuse measurements from before distribution. Sibling layouts calculate independently. |
| [Drag listeners](../../rive/player/pointer_groups.mbt) | One pointer input dispatches at most 64 rounds of drag start notifications per artboard instance. Listeners beyond the limit still handle the drag itself. |
| [Semantic tree](../../rive/player/semantic.mbt) | Each query collects at most 4,096 nodes, including nested boundaries. Traversal depth is limited to 64, and derived names to 4,096 UTF-16 code units. Nodes outside the limits may be absent from results. |
| [Gamepad input](../../rive/player/gamepad_batch.mbt) | Each batch is at most 65,536 bytes and 1,024 records. Each player connects at most 64 devices, and each device has at most 32 buttons and 16 axes. |
| [Text editing](../../rive/player/text_input_state.mbt) | Each input box holds at most 65,536 Unicode scalar values, and the file can specify smaller character or line limits. Undo and redo share at most 128 snapshots totaling at most 262,144 UTF-16 code units. The caret moves by scalar value, and combining glyphs may need multiple backspaces. |
| [Nesting](../../rive/player/nested.mbt) | Depth is limited to 16. Static nesting expands up to a limit between 256 and 4,096 based on reachable reference count. One player holds at most 4,096 nested instances across static and dynamic rows. |
| [View model](../../rive/player/viewmodel.mbt) | Current bindings in one player expand at most 512 instances with nesting depth at most 16. Rebinding does not consume new-instance quota. |
| [Name paths](../../rive/player/manifest.mbt) | Manifests contain at most 200,000 names and 200,000 paths, totaling at most 1,000,000 resolvable path segments. A single property path contains at most 16 model levels and one property name. |
| [Model listeners](../../rive/player/binding.mbt) and [event queue](../../rive/player/events.mbt) | During one dispatch, each property processes at most the first 256 changes. The host event queue keeps at most the first 256 events, and overflow does not carry into the next step. Each state machine keeps at most the latest 256 staged events and state reports for the next step, dropping the earliest on overflow. |
| [View model lists](../../rive/player/viewmodel_list.mbt) | Each list holds at most 1,024 items, and multiple positions can reference the same instance. When a preset list in the file exceeds the limit, only the first 1,024 items are kept and `ViewModelListLimit` is reported. Failed runtime insertions leave no partial rows. |
| [List-driven outlines](../../rive/player/list_path.mbt) | Each artboard instance divides 65,536 vertices equally among directly bound paths. When a path's quota is below 1,024, `ListPathLimit` is reported. When list item count exceeds the path's quota, the whole path is not drawn and can recover after shrinking. |
| [Text on a path](../../rive/player/text_follow_path.mbt) | Each artboard instance resolves at most 256 valid modifiers, and each modifier has at most 256 samples. A shape with more than 128 paths, an invalid target, or too many modifiers reports `TextFollowPathModifier`. Affected modifiers do not move text. |
| [Cross-artboard text styles](../../rive/player/text_style_global.mbt) | Each artboard instance uses at most 256 fixed style references and can create 256 style instances on demand. A single text component generates at most 1,024 text runs from a list. |
| [Virtual lists](../../rive/player/scroll_virtual.mbt) | A single virtual layout records at most 65,536 items. Each side buffers at most 64 rows or columns. A single unmounted focus target is cancelled after waiting more than 180 frames. |
| [Image and nested artboard slicing](../../rive/player/image_slice.mbt) | At most 64 slice lines per direction and 2,048 regions per host. Rows plus tiles in one tiled region total at most 10,000. Slices of one artboard instance share 65,535 vertices. |
| [Paint feathering](../../packages/host/feather.mjs) | Canvas blur standard deviation is at most 256 device pixels. Glyph feathering reuses at most two temporary canvases per frame, each side at most 2,048 pixels, and oversized text regions reduce sampling resolution. |
| [Nested artboard offscreen drawing](../../packages/host/images.mjs) | At most 16 layers, with each canvas side at most 2,048 pixels. Oversized artboards reduce texture resolution while local coordinates stay unchanged. |
| [Browser image decoding](../../packages/host/images.mjs) | Compressed data is at most 8 MiB, each side is at most 8,192 pixels, and total pixels are at most 16,777,216. |

After successful import, check `BoardInfo.warnings` and each `MachineInfo.unsupported`. When the latter is non-empty, refuse to select that state machine, while other timelines remain usable. The player does not execute scripts inside the file. Some converters and text effects are not yet supported. The scroll interface does not accept fine trackpad phase or momentum events from platforms. Text hit testing uses layout bounds, and system font fallback can change wrapping and glyphs. See [compatibility verification](../development/verification.md) for the scope of verification numbers.
