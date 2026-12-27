# rive.mbt — guide for coding agents

This repository contains the `PerfectPan/rive` MoonBit module under `rive/` in a MoonBit workspace (`moon.work` with one member, `./rive`) and one root npm project with scripts and `package-lock.json` for the preview, host, lab and build tooling. There is no npm workspaces field. Downstream workspaces point at `./rive.mbt/rive` while module names and imports stay `PerfectPan/rive/...`.

Start from the [README](README.md) for the quick start, the [runtime reference](docs/reference/runtime.md) for caller-visible behavior, the [architecture overview](docs/architecture/overview.md) for layer ownership and data flow, and [compatibility verification](docs/development/verification.md) for checks and supported scope.

## Working rules

- Keep changes scoped to the request and nearby code. Prefer existing patterns, and add an abstraction only when it removes real duplication or clarifies a boundary.
- Split a file by responsibility when it mixes layers. Keep dependencies one-way: MoonBit playback, layout and geometry stay portable across JS, Wasm-GC and Native, while Canvas, DOM, image decoding and font registration belong to the host.
- Keep the official runtime in tests and opt-in tools. The offline preview must stay self-contained without third-party JavaScript, and [the SDK preflight](packages/lab/guard.mjs) runs before loading user-supplied files into an SDK.
- Preserve public commands, `index.html`, `_build/lab` and example locations. Do not add broad aliases, duplicate sources, a nested package manager or wrapper workspaces.

## Change map

Use the owning layer to pick an entry point, then protect its hard invariant.

| Responsibility | Start here | Hard invariants |
| --- | --- | --- |
| File records and numbering | [decoder](rive/decoder.mbt), [schema](rive/schema.mbt), [timeline](rive/animation.mbt), [playback import](rive/player/board.mbt) | Separate resource indices, interpolator slots, per-artboard IDs and nested references. Reading a file, creating a player and drawing are three independent gates |
| Playback, models and time | [playback](rive/player/playback.mbt), [binding](rive/player/binding.mbt), [machine](rive/player/machine.mbt), [events](rive/player/events.mbt), [clip clock](rive/player/clip_clock.mbt), [nested state](rive/player/nested_vm.mbt), [slot replacement](rive/player/nested_swap.mbt) | Each player owns pose, inputs, clocks, event queue and nested state. Read, advance and seek keep distinct semantics. Machine-held events release next advance while store reports dispatch next frame. Rebind clears remembered IDs, listeners and progress |
| Lists, layout and shared coordinates | [list store](rive/player/viewmodel_list.mbt), [row sync](rive/player/component_list_sync.mbt), [layout](rive/player/layout.mbt), [constraints](rive/player/constraints.mbt), [display](rive/player/display.mbt), [pointer dispatch](rive/player/events.mbt), [feather](rive/player/feather.mbt), [node slice](rive/player/node_slice.mbt), [images](rive/player/images.mbt), [nested mesh](rive/player/nested_mesh.mbt) | Identity is item and instance, never a recycled index. Drawing and hit testing share layout, clipping, transforms, stroke space and derived geometry. Frame reads do not advance clocks, focus or events |
| Host and preview | [host runtime](packages/host/runtime.mjs), [Canvas](packages/host/canvas.mjs), [preview page](app/preview/app.mjs), [input proxy](app/preview/preview-input.mjs), [semantic panel](app/preview/semantic-panel.mjs) | The host adapts Canvas, DOM, images, fonts and backend selection and never owns playback state. A file replacement finishes loading and drawing before old resources are released |
| Replay, search, AOT and terminal | [session](packages/lab/session.mjs), [search](packages/lab/search.mjs), [compare](packages/lab/compare.mjs), [AOT lower](rive/aot/lower.mbt), [emitter](packages/aot/emit.mjs), [terminal grid](rive/tui/grid.mbt), [terminal binding](packages/lab/terminal.mjs), [lab CLI](tools/lab.mjs), [compile CLI](tools/compile.mjs), [upgrade CLI](tools/upgrade.mjs) | Runtime switching rebuilds a view from the trace prefix. Search compares runtime observations, not geometry hints. Compiled modules reject unsupported structures and leave fallback to the caller. Terminal binding avoids terminal I/O and the grid stays pure |
| Tests and diagnostics | [host tests](test/), [MoonBit tests](rive/), [official runner](test/official.test.mjs), [unsupported inventory](test/upstream/unsupported-machines.json) | Keep unsupported diagnostics and inventory entries tied to a positive interaction test. Use the smallest test that observes the failure |

## Make a behavior change

1. Check the [Change Design Gate](CONTRIBUTING.md#change-design-gate). When it requires a [Plan](docs/plans/), follow the [plan lifecycle](CONTRIBUTING.md#plan-lifecycle-and-retirement). An unresolved Plan may be drafted as blocked, but implementation waits. For a localized fix, reproduce the failure first and record the file or constructed input, board, mode, input sequence and time steps.
2. Choose the smallest observing test. Use adjacent `*_test.mbt` for public behavior, `*_wbtest.mbt` for private algorithms, `test/*.test.mjs` for the built bridge and host, and [adding a conformance case](CONTRIBUTING.md#adding-a-conformance-case) for upstream behavior. Do not delete or weaken unsupported diagnostics without verifying the positive case.
3. Preserve the differences between reading a frame, advancing by zero and seeking, and check independent players for shared state. For geometry, compare positions or visible pixels and exercise affected pointer targets. Keep explicit refusal and fallback behavior when a feature is unsupported.
4. Keep new symbols private unless a caller needs them. Use `///|` between declarations and document public items. Review generated `rive/**/pkg.generated.mbti` changes from `moon info` before staging. Regenerate [schema.mbt](rive/schema.mbt) only through the [pinned header workflow](docs/development/verification.md#upstream-pin-and-assets).

## Run the relevant checks

Follow [setup](CONTRIBUTING.md#development-setup) for tool versions, install the local Git hooks, and run `npm ci --ignore-scripts` before building or testing the host. Use Node 26 for checks as in CI. The package keeps its Node 20 runtime floor.

| Goal | Command |
| --- | --- |
| Iterate on MoonBit across JS, Wasm-GC and Native without npm packages or an upstream checkout | `npm run verify:core` |
| Check bilingual documentation pairs | `npm run check:docs` |
| Rebuild the bridges, compiler, preview and original examples | `npm run build` |
| Build the comparison workbench, standalone control and replay | `npm run lab` |
| Check interaction or AOT behavior after building and preparing fixtures | `node --test test/lab-*.test.mjs test/aot*.test.mjs` |
| Run JS core and host tests with verified fixtures | `npm test` |
| Run one upstream group after a source edit | `npm run fixtures && npm run build && node --test --test-name-pattern='view models' test/official.test.mjs` |
| Check a downstream caller, including the README | `npm run test:consumer` |
| Check selected pixels or all import and playback modes | `npm run test:upstream` or `npm run test:corpus` |
| Run the pinned runtime's own C++ unit tests | `npm run test:upstream-cpp` |
| Measure the bridge backends' import time | `node tools/measure-import.mjs` |
| Run the same full suite as Linux CI | `npm run verify` |

Run `moon check`, `moon info` and `moon test` from the workspace root. Generate API docs with `moon -C rive doc`, inspect the standalone module package with `moon -C rive package --list`, and rebuild JS components directly with `moon build rive/bridge rive/inspection rive/aot rive/tui --target js --release`. Outputs stay under `_build`. The interface check in `verify:core` also enforces generated interface drift and license and notice parity between the root and `rive/`.

Read [verification](docs/development/verification.md) before changing a reference result, the unsupported inventory, C++ expectations, a comparison threshold or the upstream pin. Host tests run JS and, when [the capability probe](tools/host-capabilities.mjs) succeeds, Wasm-GC. The consumer test compiles on JS, Wasm-GC and Native. Keep official assets in the separate checkout and keep generated `.riv` files, `index.html`, build outputs and reports out of Git.

## Documentation and delivery

- Describe `rive.mbt` as a MoonBit runtime and toolchain in project introductions. The [Mooncakes module](rive/README.md) provides the runtime. Reserve “player” for the playback component or an individual playback instance.
- Read [docs/AGENTS.md](docs/AGENTS.md) before changing documentation, choosing a document or a `Why:` comment, or retiring a Plan. Update the [index](docs/README.md#index) and affected guidance in the same change, and retire an active Plan per [`docs/AGENTS.md` §4](docs/AGENTS.md#4-retiring-a-plan).
- Follow [documentation standards](CONTRIBUTING.md#documentation-standards) for English sources, paired translations and `npm run check:docs`. Update both editions in the same change.
- Preserve other contributors' work and do not discard existing user changes unless requested. Inspect `git status --short --branch`, the staged diff and new files for secrets, private tokens, internal hostnames, private repository names, machine paths and artifacts. Run `gh repo-checks repository` and the full suite before delivery.
- Follow [Contribution Flow](CONTRIBUTING.md#contribution-flow) for focused signed commits, pushing and remote verification. For a review branch, create or update the PR with the [review checks](CONTRIBUTING.md#pull-request-expectations).
- Report exact checks and results, skipped checks and their blockers, and remaining limitations. Separate local verification from CI and manual browser checks.
