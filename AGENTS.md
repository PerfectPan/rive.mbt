# rive.mbt — guide for coding agents

This is the `PerfectPan/rive` MoonBit module and its offline Canvas 2D preview.
Work from the repository root. The [README](README.md) is the runnable quick
start. Use the [runtime reference](docs/reference/runtime.md) for caller-visible
behavior and the [architecture overview](docs/architecture/overview.md) for
ownership, step order and failure boundaries.

## Working rules

- Keep each change scoped to the request and nearby code, and prefer existing
  project patterns over new abstractions. Add a shared abstraction only when it
  removes real duplication, clarifies a boundary or matches an existing pattern.
- When a file mixes responsibilities or layers, split it by responsibility
  rather than by arbitrary size.

## Choose the change boundary

| Symptom | Start here | Guard against |
| --- | --- | --- |
| A file fails to decode or a track samples incorrectly | [decoder](decoder.mbt), [animation](animation.mbt) | Mixing record offsets, component slots and file-level IDs |
| An animated value uses the wrong model or lags by one frame | [keyframe bindings](player/keyframe_bind.mbt), [joystick sampling](player/joystick.mbt), [nested remaps](player/nested_remap.mbt) | Reconstructing key order after parsing, mutating a shared track or advancing a clock when replaying a pose |
| A board loads but selection, timing, events or binding are wrong | [import](player/board.mbt), [playback](player/playback.mbt), [nested instances](player/nested.mbt) | Shared clocks or mutable state leaking between players |
| A formula ignores parameter edits or a bound value jumps to its target | [converter evaluation](player/binding.mbt), [numeric formulas](player/formula.mbt), [interpolation](player/interpolator.mbt) | Losing a parameter dependency, advancing twice in one frame or sharing progress across instances |
| A component value has the wrong type or a color changes late | [defaults](player/values.mbt), [conditions](player/binding.mbt), [playback](player/playback.mbt) | Treating an absent enum as option zero or checking a writeback only on the next frame |
| Only one listener runs or repeated model writes arrive out of order | [property writes](player/viewmodel.mbt), [listener dispatch](player/binding.mbt), [host order](test/viewmodel.test.mjs) | Consuming a change before each subscriber sees it or retaining an old instance’s pending notifications |
| A trigger or event a state fires reaches its own listeners in the same frame, or a nested event reaches its host late | [held events](player/events.mbt), [state reports](player/viewmodel.mbt), [timing case](test/upstream/global-bindings.mjs) | Releasing a report within the frame it fired in, holding what an input settled between frames reports, or delaying the event a nested artboard bubbles to its host |
| A component trigger repeats or disappears after rebinding | [trigger counts](player/component_trigger.mbt), [layer search](player/machine.mbt), [callbacks](player/events.mbt) | Sharing one layer’s observation with another or echoing a trigger back to the sender |
| A named binding reads from the wrong scope or a child loses inherited values | [manifest](player/manifest.mbt), [nested overrides](player/nested_vm.mbt), [binding fixtures](test/upstream/global-bindings.mjs) | Treating a name reference as a property index or filling absent overrides with default values |
| A nested edit arrives late or vanishes on seek | [binding directions](player/binding.mbt), [nested state](player/nested_vm.mbt), [multi-level input](test/nested-writeback.test.mjs) | Counting a rebuilt pose as an edit or treating an initial value as a permanent subscription |
| A bound artboard disappears or inherits a stale click | [slot replacement](player/nested_swap.mbt), [model lifetime](test/artboard-swap.test.mjs), [input isolation](player/nested_swap_wbtest.mbt) | Replacing a valid child on lookup failure or reusing keys after a source change |
| Reordering rows moves focus or hover to a replacement | [model list](player/viewmodel_list.mbt), [row mapping](player/component_list.mbt), [instance reuse](player/component_list_sync.mbt) | Using a list index or a shared model instance as the identity of a row |
| A shape length or a bound text width lags a frame | [measurement](player/shape_length.mbt), [binding order](player/binding.mbt), [host cases](test/shape-length.test.mjs) | Measuring before path inputs settle, including strokes or treating a deferred path as empty |
| A list shape is empty or changes its handles on reorder | [list vertices](player/list_path.mbt), [contours](player/geometry.mbt), [editing tests](test/list-path.test.mjs) | Confusing an item with its model instance or discarding a handle the new row leaves untouched |
| A row has the wrong size, angle or scroll destination | [size overrides](player/list_override.mbt), [path constraints](player/list_follow_path.mbt), [focus reveal](player/focus_reveal.mbt) | Looking up size rules before board mapping or applying the drawing rotation to a hit test |
| A bound image stays visible after clearing or shows the wrong file asset | [model state](player/viewmodel.mbt), [binding directions](player/binding.mbt), [image selection](test/image-selection.test.mjs) | Renumbering filtered assets, confusing a cleared selection with slot zero or replacing pixels shared by other nodes |
| A layout changes the size or origin of an image | [image fit](player/participant.mbt), [placement](player/layout.mbt), [fit tests](test/upstream/image-fit.mjs) | Applying the user scale twice or treating a directly sized image as a layout participant |
| A sliced image loses a corner or responds inside a hole | [mesh plans](player/images.mbt), [slice geometry](player/image_slice.mbt), [image sampling](web/images.mjs) | Applying a reflection twice or painting a rectangle over an empty mesh |
| A deformed child responds in a hidden patch or scrolls by the wrong amount | [nested mesh](player/nested_mesh.mbt), [pointer dispatch](player/events.mbt), [wheel routing](player/scroll_input.mbt), [Canvas](web/canvas.mjs) | Reusing the original rectangle for an empty mesh or mapping the two ends of a delta through different tiles |
| A sliced shape stretches the wrong edge or leaves a stale clip | [node space](player/node_slice.mbt), [contours](player/display.mbt), [path measurement](player/follow_path.mbt) | Scaling all points uniformly, omitting cubic handles or measuring the pre-slice path |
| A soft edge moves twice, leaks through a mask or clips shifted text | [paint projection](player/feather.mbt), [Canvas filters](web/feather.mjs), [feather tests](test/feather.test.mjs) | Adding translation to an offset vector, using an unclipped inner fill or sizing the glyph layer before modifiers |
| A stroke scales unevenly or its dashes wander | [paint paths](player/display.mbt), [input geometry](player/events.mbt), [stroke tests](test/stroke-space.test.mjs) | Measuring dashes before a non-scaling stroke reaches artboard space or applying the shape transform twice |
| A shape moves but its hit area does not | [layout](player/layout.mbt), [constraints](player/constraints.mbt), [pointer dispatch](player/events.mbt) | Fixing only the Canvas output while the MoonBit geometry stays wrong |
| A picture wraps before its callback or a number drifts by one digit | [clip clock](player/clip_clock.mbt), [track values](player/keyframe_bind.mbt), [loop boundary](test/clip-clock.test.mjs) | Using total travel as a local position, discarding subframe time or rounding a seek like a playback step |
| Layout jumps or the next animation starts a frame late | [layout interpolation](player/layout_interpolation.mbt), [layer evaluation](player/blend.mbt), [clock tests](test/transition-clock.test.mjs) | Comparing only the final box, advancing on a read or losing the remainder of a time step |
| A drag fires a child click or drops an event on release | [listener groups](player/pointer_groups.mbt), [gesture fixtures](test/upstream/drag.mjs), [event order](test/drag.test.mjs) | Deduplicating listeners by target or losing the result of a drag phase |
| A drag clicks a hidden row or settles at a different offset | [scroll input](player/scroll_input.mbt), [scroll geometry](player/scroll_layout.mbt), [physics](player/scroll_physics.mbt) | Using wall time for a deterministic comparison or advancing on a frame read |
| A virtual row never mounts, steals focus or misses an exit | [visible ranges](player/scroll_virtual.mbt), [mount and recycle](player/scroll_virtual_sync.mbt), [traversal](player/focus_traversal.mbt) | Confusing a buffered row with a visible one or resuming a pending focus request by index |
| A key or semantic action reaches the wrong instance | [focus tree](player/focus_tree.mbt), [keyboard dispatch](player/keyboard.mbt), [semantic actions](player/semantic_action.mbt) | Reusing a local component ID across nested instances or sending a second pointer click |
| Text wraps early or the next row jumps | [font tables](player/font_metrics.mbt), [intrinsic measurement](player/text_measure.mbt), [Canvas layout](web/text.mjs) | Changing the glyph baseline without checking the container and its siblings |
| A variable-width word looks right until it wraps or its text changes | [font defaults](player/font_metrics.mbt), [text groups](player/text_modifier.mbt), [host fitting](web/text.mjs) | Reading the font minimum as its default or using line ranges from a previous size |
| Letters drift off a curve or leave a decoration behind | [path samples](player/text_follow_path.mbt), [text layout](web/text.mjs), [glyph placement](web/text-path.mjs) | Sampling at the left edge, counting wrapped lines as new paragraphs or rotating a background about the canvas origin |
| A field edits twice or the caret lands outside its viewport | [text dispatch](player/text_input.mbt), [editor](player/text_input_state.mbt), [field geometry](player/text_input_draw.mbt) | Inferring committed text from key codes or equating a listener's return value with a binding change |
| Tab traps the user, a paste disappears or the sidebar activates the wrong target | [browser input](web/preview-input.mjs), [semantic panel](web/semantic-panel.mjs), [host fixtures](test/upstream/preview-input.mjs) | Clearing the incoming scene's focus or keeping action keys from the previous selection |
| A replay, semantic selector or reduced trace changes its meaning | [session](lab/session.mjs), [comparison](lab/compare.mjs), [replay tests](test/lab-replay.test.mjs) | Merging clock steps, reusing a removed node ID or comparing only the final frame |
| Two assets differ, a reach or coverage search gives the wrong result or bound, or recordings miss a numeric threshold change | [search](lab/search.mjs), [edge hints](lab/edges.mjs), [mutation trials](lab/mutations.mjs), [pixels](tools/pixels.mjs), [numeric samples](lab/numbers.mjs), [probes](inspection/probes.mbt), [CLI behavior tests](test/lab-cli-behavior.test.mjs), [hit-edge tests](test/lab-hit-edges.test.mjs), [sensitivity tests](test/lab-cli-sensitivity.test.mjs) | Treating a bounded sample as equality, treating geometry hints as runtime observations, putting a goal assertion into a saved trace, editing source bytes or confusing a changed frame area with its cause |
| Terminal cells, clicks, recording or runtime switching are wrong | [grid](tui/grid.mbt), [binding](lab/terminal.mjs), [TUI adapter](tools/lab/terminal.mjs), [terminal tests](test/lab-terminal.test.mjs) | Owning terminal I/O in the binding or losing the old session on a failed switch |
| A standalone module accepts an unsupported record or differs from the original scene | [lowering](aot/lower.mbt), [validation](aot/plan.mjs), [emission](aot/emit.mjs), [AOT comparisons](test/aot.test.mjs) | Discarding non-visible geometry or accepting an unvalidated event, binding or animation |
| A compiled click fires on the wrong shape, misses a release or drops events | [click targets](aot/plan.mjs), [click emission](aot/emit.mjs), [AOT click tests](test/aot-click.test.mjs) | Treating a group as one rectangle, firing on press, sharing press capture between instances or bypassing target validation |
| A JS call or the offline page behaves differently | [bridge](bridge/bridge.mbt), [shared exports](bridge/exports.mbt), [JS bytes](bridge/exports_js.mbt), [Wasm-GC handles](bridge/exports_wasm.mbt), [host](web/runtime.mjs), [preview](web/app.mjs) | Running tests against an old release build of the bridge |

Keep decoding and playback portable across JS, Wasm-GC and Native. The two
bridge targets adapt the same public player. Canvas drawing, DOM events, image decoding and
font registration belong to the host. Keep the official runtime in tests and
opt-in tools. Do not import it into the default offline preview. Validate
user-supplied files with [the SDK preflight](lab/guard.mjs) before SDK loading.

## Make a behavior change

1. Check the [Change Design Gate](CONTRIBUTING.md#change-design-gate). When it
   requires a [Plan](docs/plans/), follow the
   [plan lifecycle](CONTRIBUTING.md#plan-lifecycle-and-retirement): an
   unresolved Plan may be drafted as blocked, but implementation waits. For a
   localized fix, reproduce the failure first. Record the file or constructed
   input, board, playback mode, input sequence and time steps that matter.
2. Pick the smallest test that observes the failure. Use adjacent
   `*_test.mbt` for public behavior and `*_wbtest.mbt` for private algorithms.
   Use `test/*.test.mjs` for the built bridge and host. For upstream behavior,
   follow [adding a conformance case](CONTRIBUTING.md#adding-a-conformance-case).
3. Preserve the distinction between reading a frame, advancing by zero and
   seeking. Check repeated reads and independent players when changing state.
   For geometry, compare positions or visible pixels and exercise affected
   pointer targets. Import success alone gives no rendering guarantee.
4. Keep new symbols private unless a caller needs them. Use `///|` between
   MoonBit declarations and document public items. Review any changes from
   `moon info` before staging `*.mbti`. Regenerate [schema.mbt](schema.mbt)
   only through the [pinned header workflow](docs/development/verification.md#上游版本与素材).

## Run the relevant checks

Follow [setup](CONTRIBUTING.md#development-setup) for tool versions, install the
local Git hooks for the checkout, and run `npm ci --ignore-scripts` before
building or testing the host.

| Goal | Command |
| --- | --- |
| Iterate on MoonBit without downloading fixtures | `npm run verify:core` |
| Rebuild the bridges, compiler, preview and original examples | `npm run build` |
| Build the separate comparison workbench, standalone control and replay | `npm run lab` |
| Check interaction or AOT behavior after building and preparing fixtures | `node --test test/lab-*.test.mjs test/aot*.test.mjs` |
| Run the JS core and host tests with verified fixtures | `npm test` |
| Run one upstream test group after a source edit | `npm run fixtures && npm run build && node --test --test-name-pattern='view models' test/official.test.mjs` |
| Check a downstream caller, including the README | `npm run test:consumer` |
| Check selected pixels or all import and playback modes | `npm run test:upstream` or `npm run test:corpus` |
| Run the pinned runtime's own C++ unit tests, about eight minutes | `npm run test:upstream-cpp` |
| Measure the two bridge backends' import time | `node tools/measure-import.mjs` |
| Run the same full suite as Linux CI | `npm run verify` |

Read [verification](docs/development/verification.md) before changing a
reference result, the unsupported-machine inventory, the C++ test
expectations, a comparison threshold or the upstream pin. Host tests run JS and, when the
[feature probe](tools/host-capabilities.mjs) succeeds, Wasm-GC. Keep official
assets in the separate checkout. Keep generated `.riv` files, `index.html`,
build outputs and reports out of Git.

## Documentation and delivery

- Read [docs/AGENTS.md](docs/AGENTS.md) before changing documentation, deciding
  between a document and a `Why:` comment, or retiring a Plan. Update the
  [index](docs/README.md#index) and affected guidance in the same change, and
  retire an active Plan when its code scope completes per
  [`docs/AGENTS.md` §4](docs/AGENTS.md#4-retiring-a-plan).
- Preserve other contributors' work and do not rewrite or discard existing user
  changes unless explicitly requested. Inspect `git status --short --branch`,
  the staged diff and any new files for secrets, private tokens, internal
  hostnames, private repository names, machine paths and artifacts. Run
  `gh repo-checks repository` and the full suite before delivery.
- Follow [Contribution Flow](CONTRIBUTING.md#contribution-flow) for focused
  signed commits, pushing and remote verification. For a review branch,
  create or update the PR using the [review checks](CONTRIBUTING.md#pull-request-expectations).
- Report exact checks and results, skipped checks and their blockers, and any
  remaining limitations. Distinguish local verification from CI and manual
  browser checks.
