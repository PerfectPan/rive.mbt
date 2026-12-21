# Compatibility Verification

English | [简体中文](verification.zh-CN.md)

Run checks from the Git checkout root with the toolchain in [development setup](../../CONTRIBUTING.md#development-setup): MoonBit `1.0.0-rc2+ca74ebe6d`, Node.js 26 for development gates, a C compiler and Python 3.9 or later for the schema check and POSIX PTY script. CI pins the Linux compiler and core library in [ci.yml](../../.github/workflows/ci.yml). Run `npm run verify` before delivery.

## Check matrix

| Goal | Command | What it checks |
| --- | --- | --- |
| Offline core | `npm run verify:core` | Formatting, JS checks and tests, generated interface sync, public doc comments, and Wasm-GC and Native tests, without npm packages or an upstream checkout |
| Host tests | `npm test` | Fixtures, JS core tests, and both bridge backends on the built host suite |
| Upstream comparison | `npm run test:upstream` | Canvas pixels, geometry, events and text against the official runtime at matched inputs and times |
| Corpus | `npm run test:corpus` | Import, metadata, supported state machines and frame errors across fixed assets |
| Consumer | `npm run test:consumer` | A disposable external module compiling the README and host-input examples and calling the public API on three targets |
| Upstream C++ tests | `npm run test:upstream-cpp` | Health of the pinned reference implementation and the upstream assertions this repository cites |
| Lab and AOT | `npm run fixtures && npm run lab && node --test test/lab-*.test.mjs test/aot*.test.mjs` | Replay, focus, input, cross-engine differences, standalone artifacts, refusal paths and accessible actions |
| Terminal and PTY | `node --test test/lab-terminal.test.mjs test/lab-cli-behavior.test.mjs` and `python3 test/terminal_pty.py` | Terminal grid, binding, switching, `--once` and POSIX interactive cleanup |
| Import timing | `node tools/measure-import.mjs` | Wasm-GC import time against JS with isolated processes and handle release |

Use `moon check`, `moon info` and `moon test` from the workspace root. Generate API docs with `moon -C rive doc`, and rebuild JS tools with `moon build rive/bridge rive/inspection rive/aot rive/tui --target js --release`. Outputs stay under `_build`.

`moon info` writes each package's `pkg.generated.mbti`. [The interface check](../../tools/check-interfaces.mjs) compares against the Git index, so review `git diff -- '*.mbti'` and stage intentional changes with their source. `moon doc` checks public types, errors, functions and methods for missing `///` comments that explain units, coordinate spaces, empty results or state changes.

## Upstream pin and assets

The pin is Rive runtime commit [`8f65f9129ea55002c5021a4c631a1642368de7c2`](https://github.com/rive-app/rive-runtime/tree/8f65f9129ea55002c5021a4c631a1642368de7c2). [The snapshot loader](../../test/upstream/snapshot.mjs) prefers `RIVE_RUNTIME_DIR`, then an initialized `vendor/rive-runtime` submodule, then a commit-isolated user cache. [The preparation script](../../tools/prepare-upstream.mjs) creates only a new cache directory and never resets an existing checkout.

```sh
git submodule update --init --depth 1 vendor/rive-runtime
```

Tests verify the commit, the `tests` tree and every input blob. Downloaded files stay in the separate checkout. When updating the pin, update the submodule pointer, the commit and tree in the snapshot, [the comparison hashes](../../test/upstream-hashes.json), [the native baseline](#regenerating-the-native-baseline) and [third-party notices](../../THIRD_PARTY_NOTICES.md).

`npm run fixtures -- --check-schema` recomputes [the schema](../../rive/schema.mbt) from the same pinned headers and compares it byte for byte without writing. The generator stops if the commit differs from the staged submodule pointer or generated headers have local edits.

```sh
python3 tools/generate_schema.py /work/rive-runtime
git diff -- rive/schema.mbt
npm run fixtures -- --check-schema
```

## Native import baseline

[The native catalog reader](../../test/upstream/catalog.cpp) calls pinned `rive::File::import` with `NoOpFactory` and records every import result. Valid files keep artboard names in file order, float32 dimensions, timeline names and state machine names. The official loader adds an `Auto Generated State Machine` for static artboards, while MoonBit keeps the declared list and handles that difference separately.

[The baseline](../../test/upstream/native-catalog.json) stores the commit, rejected file names and per-group SHA-256 values. Upstream [file_test.cpp](https://github.com/rive-app/rive-runtime/blob/8f65f9129ea55002c5021a4c631a1642368de7c2/tests/unit_tests/runtime/file_test.cpp) requires `solar-system.riv` with its illegal mixed mode to fail.

| Upstream directory | Valid | Invalid | Artboards | Timelines | Explicit state machines | Auto generated |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `tests/unit_tests/assets` | 549 | 1 | 1,990 | 2,547 | 1,092 | 865 |
| `tests/web_scripting` | 97 | 0 | 97 | 1 | 97 | 0 |

### Regenerating the native baseline

Normal checks only read the reviewed baseline. Regeneration needs a complete pinned checkout and its native test build directory containing `unit_tests.make`, compiled libraries and `no_op_factory.o`. [The helper Makefile](../../test/upstream/catalog.mk) reuses upstream flags without linking the test executable.

```sh
npm run fixtures
node tools/record-catalog.mjs "$RIVE_RUNTIME_DIR/tests/unit_tests/out/debug"
diff -u test/upstream/native-catalog.json _build/reports/native-catalog.json
```

Inspect `_build/reports/native-unit_tests.json` and `_build/reports/native-web_scripting.json` for every difference before updating the reviewed baseline. The generator never overwrites it. The reader does not render frames or validate script execution.

To prepare the build directory, run upstream `build_rive.sh debug` inside `tests/unit_tests` with the flags from `test.sh`, then build `obj/default/unit_tests/no_op_factory.o` from `unit_tests.make` without linking the executable. If premake is bootstrapped against CommandLineTools, put prebuilt premake in the script's tagged directory and set `SDKROOT` to the output of `xcrun --sdk macosx --show-sdk-path`.

## Upstream unit tests

[The checker](../../tools/check-upstream-cpp.mjs) compiles and runs the pinned reference's own C++ unit tests. It verifies the reference revision and cited assertions, not this player's acceptance threshold, and `npm run verify` does not include it.

```sh
npm run test:upstream-cpp
npm run test:upstream-cpp -- --keep
```

Public checkouts lack internal `texture_compressor` and `rive_native`, so upstream `unit_tests` does not link. The script leaves upstream files untouched and removes three compilation units listed in [subset.mk](../../test/upstream/subset.mk). [Expected failures](../../test/upstream/cpp-test-expectations.json) records skipped units and allowed platform failures. New failures outside that list fail the check, and an allowed case that starts passing prompts an update.

A run writes JSON and XML reports under `_build/reports/` and deletes its build directory unless `--keep` is passed. Metal tests depend on the GPU and driver, and Linux runs are unverified.

## Unsupported state machines

[The unsupported inventory](../../test/upstream/unsupported-machines.json) records each known gap by directory, file, artboard index and state machine index with a reason, using zero-based indices. Every entry must fail selection with an error, and a new gap, changed reason or stale entry fails the check. To add support, verify the original file's inputs and visual changes first, then remove its entry.

## Acceptance scope

[The corpus scan](../../tools/check-corpus.mjs) selects the default, every timeline and every available state machine on each valid artboard, reads the initial picture, advances zero seconds and then 0.123 seconds, and checks semantic nodes, focus boxes, text runs and event stability. It writes `_build/reports/corpus.json` with per-file status and warnings.

[The pixel comparison](../../tools/check-upstream.mjs) checks mean absolute RGBA error and the fraction of pixels whose channel difference exceeds 8. [Reference frames](../../test/reference.mjs) must contain visible pixels, and `files` includes metadata-only comparisons while `comparedFiles` counts real pixel comparisons.

[The official case runner](../../test/official.test.mjs) reports geometry, event, text and local pixel assertions separately. Embedded-font text needs `embeddedFonts: true`, and the test releases registered fonts afterward. Canvas glyph edges may still differ from official outlines.

| Area | Executable checks | Protected behavior |
| --- | --- | --- |
| State, clocks and bindings | `npm run verify:core && npm run test:host` with [player tests](../../test/player.test.mjs), [viewmodel tests](../../test/viewmodel.test.mjs), [clip clock tests](../../test/clip-clock.test.mjs), [transition tests](../../test/transition-clock.test.mjs), [blend tests](../../test/blend-bindings.test.mjs) | Listener order and rebind queue, trigger and report timing, loop boundaries, duration binding and reversal, reorder progress, formula dependencies, string `Once` scoping and shape length writeback |
| Layout, geometry and input | `npm test` with [layout tests](../../test/layout.test.mjs), [constraint tests](../../test/constraints.test.mjs), [list tests](../../test/list-path.test.mjs), [drag tests](../../test/drag.test.mjs), [input tests](../../test/text-input.test.mjs), [semantic tests](../../test/semantic.test.mjs) | Target versus displayed layout, grid and scroll constraints, item and instance identity, shared draw and hit coordinates, capture order, focus and semantic target revalidation |
| Images, text and effects | `npm test` with [image tests](../../test/images.test.mjs), [node slice tests](../../test/node-slice.test.mjs), [nested mesh tests](../../test/nested-mesh.test.mjs), [feather tests](../../test/feather.test.mjs), [text tests](../../test/text-modifier.test.mjs) | Visible regions versus event regions, slice and mesh geometry, image binding and fit, font metrics and candidate ranges, mask and feather clipping, manual WebGL 2 boundary |
| Lab and AOT | `npm run lab` then `node --test test/lab-*.test.mjs test/aot*.test.mjs` | Trace semantics, immediate events, same-coordinate observation, bounded search, memory-copy mutation, compiled equality and rejection paths |
| Consumer | `npm run test:consumer` | README and host-input examples compile and run from a separate workspace with only public symbols |
| Terminal | `node --test test/lab-terminal.test.mjs test/lab-cli-behavior.test.mjs` and `python3 test/terminal_pty.py` | Grid conversion, binding without terminal I/O, failed switch preservation and POSIX raw mode cleanup |

[Upstream C++ assertions](../../test/upstream/catalog.cpp) and [local hover and boundary cases](../../test/upstream/nested-mesh.mjs) are manual references outside automated checks. Text input, browser focus, file downloads, IME composition and HiDPI rendering need real browser checks.

## The two host backends

[The runtime](../../packages/host/runtime.mjs) selects a backend from `RIVE_BACKEND=js|wasm-gc|auto` in Node and `?backend=` on the page. Automatic mode tries Wasm-GC and falls back to JS on compile or instantiate failure. An explicit `wasm-gc` selection fails with an explanatory error when the engine lacks support, and the module exports the selected backend for tests.

[The host test runner](../../tools/test-host.mjs) uses [the capability probe](../../tools/host-capabilities.mjs) to check GC types, string builtins and imported string constants. It always runs the JS suite, runs both backends with equal test counts when supported, and otherwise reports why Wasm-GC was skipped.

[The backend comparison](../../test/backends.test.mjs) checks selection, fallback, explicit errors, inlined Wasm-GC bytes, handle safety and every fixed comparison: strings and bytes must match exactly, while numbers allow `1e-9` relative error for math function last bits. Run the corpus on both backends:

```sh
RIVE_BACKEND=js node tools/check-corpus.mjs
RIVE_BACKEND=wasm-gc node tools/check-corpus.mjs
```

Both runs must report 647 files with 646 loaded and identical artboard, timeline, state machine and frame counts (`unit_tests` 550 files, `web_scripting` 97).

The offline package keeps the JS build as the fallback. Judge Wasm-GC support by the capability probe and actual page behavior instead of browser version tables. Keep the fallback until the manual Safari checklist passes.

### Browser and Safari checklist

Automated DOM and input tests do not replace browser checks. Open a freshly built `index.html` and set only the test tab offline. Run the checklist twice, first with the automatic backend and then with `?backend=js`. Report the browser, actions and uncovered platforms without host-specific raw dumps.

1. Play the five examples (`koi.riv`, `radio.riv`, `airship.riv`, `orbit.riv`, `signal.riv`), including the koi bones overlay, then pause, seek and edit bindings. Drop a valid `.riv` file and confirm it loads, then drop corrupt `solar-system.riv` and confirm the message appears while the previous picture continues to play.
2. Use `text_input_tray.riv` for enter and leave, paste, composition and backspace. With playback paused, Tab into the input and confirm spaces insert text. Switch to a normal form and confirm input does not reach the artboard.
3. Use `semantic/tabtest.riv` to select Parent and Child, check selection, button focus and `enumProperty`, then switch board or file and confirm old actions disappear.
4. Use `feather_render_test.riv` while a button collapses and expands, and switch boards and back. Check the three lines in `text_background_feather_test.riv`, then confirm a missing Canvas filter prompt clears on a non-feather example.

The manual Safari page checklist and results are tracked in [#1](https://github.com/PerfectPan/rive.mbt/issues/1). Treat Safari page behavior as unverified until those checks pass.

### Frame JSON measurement

Measure both bridges on the five examples and the 23 inputs listed in [the upstream hashes](../../test/upstream-hashes.json). On each input drive artboard 0 with the first available state machine, otherwise the first timeline, otherwise the static artboard. Warm up 12 steps, advance 120 steps of 1/60 s, run 3 passes per file and take the median per-file result. Record `frameRive` time in milliseconds, host `JSON.parse` time in milliseconds and JSON size in bytes. `frameRive` includes both computation and JSON encoding.

The measurement and decision are recorded in [#2](https://github.com/PerfectPan/rive.mbt/issues/2). Re-run this protocol when draw command counts increase, when the target frame rate rises, or when the combined median time approaches the 16.7 ms frame budget at 60 Hz. Reconsider binary frame transport only at that threshold, and do not infer speedups from this recipe.

## Interactive workbench and standalone modules

`npm run build` produces the offline preview and `npm run lab` also builds the workbench. Their dependency boundaries differ. [The preview test](../../test/backends.test.mjs) requires a self-contained module with no third-party script. [The workbench build](../../tools/build-lab.mjs) embeds the official Web SDK and initializes it on user selection. Browser and CLI records share [the trace schema](../../packages/lab/trace.mjs), and builds do not package upstream assets.

Replay tests cover branching, renamed targets, removed node keys, repeated numeric conversions and immediate events. Exploration tests compare pointer and semantic paths at identical coordinates and time steps. Controls and report tests cover disabled states, reuse, time budgets, keyboard handling and recording. CLI tests run in subprocesses to check JSONL, file output, exit codes, branching and replay.

[The sensitivity suite](../../test/lab-cli-sensitivity.test.mjs) verifies threshold mutations stay in memory copy, reporting limits, and pixel regions after hash differences. Manual workbench checks switch Dawn, Day and Night with click, Tab and Enter, keep selection across official and AOT runtimes, restore after rollback, import CLI records, reopen saved reproduction pages, download a standalone module and confirm an unsupported AOT file leaves the current picture and actions intact.

### Terminal binding and PTY checks

Tests cover three layers. [Grid tests](../../rive/tui/grid_test.mbt) run under `moon test` on JS, Wasm-GC and Native. [Terminal binding tests](../../test/lab-terminal.test.mjs) check terminal grid cells, click coordinates, padding, limits, switch failure and `--once`. [CLI behavior tests](../../test/lab-cli-behavior.test.mjs) check search options, saving, exit codes, pixel hashes and non-TTY errors.

[The POSIX smoke script](../../test/terminal_pty.py) starts the TUIs in pseudo terminals, checks raw mode, alternate screen and cursor hiding, switches runtime, and verifies terminal restoration on exit. Window resizing, label sanitization and narrow terminals were only manually checked on macOS, and Windows is unverified.

### Coverage and size checks

[The vector suite](../../test/aot.test.mjs) attempts to compile all 647 fixed assets. Only the supported subset compiles and every other file is explicitly rejected, while successful files need rendering cases. This corpus contains many special-purpose fonts, scripts, nested and layout files, so its ratio does not represent user projects, and the player may still open a file that compilation rejects.

[Tab tests](../../test/aot-tabs.test.mjs) and [named click tests](../../test/aot-click.test.mjs) cover semantic actions, pointer and binding behavior, isolated artifact loading, event retention, rejection paths and outline-only hit testing. Compiled frames equal the player with `equalFrame`, while official Canvas comparison uses the project pixel threshold.

[The AOT measurement tool](../../tools/measure-aot.mjs) reports gzip size and initialized timing for standalone modules and optional `--lite` SDK packages without counting host, fallback Wasm or the debug workbench. Re-run the tool instead of quoting historical bytes or claiming universal speedups. It excludes download, import and release time, and no cold mobile startup measurement is defined.

## Regression and rollback

Reproduce a failure on the pinned version first, keeping the file name, artboard, input order and time steps. Confirm both sides use the same binding instance and clock. A blank initial frame can be normal, and a moving shape may be hidden by foreground content.

After a fix, rerun the same input and check adjacent invalid references, bounds and visible states. Do not change a pixel tolerance for one sample. To roll back delivered behavior, use a separate revert commit and rerun `npm run verify` in a clean checkout. Revert a source-move batch together with its imports, build paths and documentation so the tree stays consistent.
