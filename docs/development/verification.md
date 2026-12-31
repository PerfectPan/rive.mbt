# Verify a change

English | [简体中文](verification.zh-CN.md)

Start from [development setup](../../CONTRIBUTING.md#development-setup). The [scripts](../../package.json) define the command sequences, and [CI](../../.github/workflows/ci.yml) pins the toolchain. Run checks from the repository root.

## Check matrix

| What changed | First check | What it can establish |
| --- | --- | --- |
| MoonBit core | `npm run verify:core` | Offline checks on JS, Wasm-GC and Native, including [public API docs and interface drift](../../tools/check-interfaces.mjs). |
| Public examples | `npm run test:consumer` | A [separate application](../../tools/check-consumer.mjs) uses only exported symbols. |
| Playback | `npm run test:corpus` | Import, selection and frame reads on the pinned corpus. It does not compare every rendered frame. |
| Rendering | `npm run test:upstream` | [Selected frames](../../tools/check-upstream.mjs) against the official SDK, with matching inputs, time and bindings. |
| Host, Lab or compiler | `npm run fixtures && npm run test:host` | [Host suites](../../tools/test-host.mjs), including the bridges available on this machine. |

Before delivery follow the [required checks](../../CONTRIBUTING.md#required-checks). Record any unavailable backend or manual check separately. Review interface diffs before staging them. For packaging see [Release a module](release.md).

## Upstream pin and assets

The [snapshot loader](../../test/upstream/snapshot.mjs) prefers `RIVE_RUNTIME_DIR`, then the initialized submodule, then a cache per revision. [Fixture preparation](../../tools/prepare-upstream.mjs) never resets a checkout. A mismatched checkout must be corrected or replaced separately.

Update the submodule pin, snapshot identifiers, [asset hashes](../../test/upstream-hashes.json), [native baseline](#regenerating-the-native-baseline) and [notices](../../THIRD_PARTY_NOTICES.md) together. Set `RIVE_RUNTIME_DIR` to the matching checkout before regenerating the dictionary.

```sh
python3 tools/generate_schema.py "$RIVE_RUNTIME_DIR"
git diff -- rive/schema.mbt
npm run fixtures -- --check-schema
```

### Regenerating the native baseline

The [catalog](../../test/upstream/catalog.cpp) checks native import and metadata only. The official loader may synthesize a machine on a static board. Keep that count separate from declared machines. Build upstream debug tests in `tests/unit_tests` with the flags from `test.sh`. The [catalog build](../../test/upstream/catalog.mk) needs `unit_tests.make`, its libraries and `obj/default/unit_tests/no_op_factory.o`.

```sh
node tools/record-catalog.mjs "$RIVE_RUNTIME_DIR/tests/unit_tests/out/debug"
diff -u test/upstream/native-catalog.json _build/reports/native-catalog.json
```

Review both generated group reports in `_build/reports` before replacing the baseline. The separate `npm run test:upstream-cpp` exercises the reference implementation itself. Public builds omit units that need internal dependencies. See [exclusions and expected failures](../../test/upstream/cpp-test-expectations.json).

## Unsupported state machines

Only remove an [unsupported entry](../../test/upstream/unsupported-machines.json) after a positive interaction test on the same board and machine. Preserve the exact rejection reason for the remaining entries.

## AOT compatibility report

Run the [coverage tool](../../tools/check-aot-coverage.mjs) after preparing the fixtures and building the project.

```sh
node tools/check-aot-coverage.mjs
```

The tool opens each verified file with `Movie`, selects board 0 using `fallbackMode` and passes the result through `compileTarget` to `generate`. It writes `_build/reports/aot-coverage.json`. The report separates load failures, unsupported or invalid structures, resource limits, unexpected compiler errors and successful generation. Unexpected errors produce a nonzero exit code. For each rejection, inspect the first failure and the result of trying up to 32 other eligible modes on that board. An incomplete search without a match reports `unknown`.

To reproduce each row, follow [development setup](../../CONTRIBUTING.md#development-setup) in a clean checkout of the listed commit. Run `npm run fixtures && npm run build`, then the command above. Compare the JSON reports by suite, filename and mode. All rows use upstream revision `8f65f9129ea55002c5021a4c631a1642368de7c2`.

| State | Upstream files | Load failures | Generated | Rejected | Eligible alternate modes tried |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0.1.4 (`dff5987`) | 647 | 1 | 14 | 632 | 1313, none compiled |
| Fixed constraints (`bb434ee`) | 647 | 1 | 22 | 624 | 1306, none compiled |
| Fixed layouts (`7f75c50`) | 647 | 1 | 27 | 619 | 1296, none compiled |
| Vector shapes and stroke widths (`8d2db4d`) | 647 | 1 | 32 | 614 | 1293, none compiled |
| Solo selections (`2963ccf`) | 647 | 1 | 34 | 612 | 1289, none compiled |
| 0.1.5 (`d8e2514`) | 647 | 1 | 34 | 612 | 1289, none compiled |
| Independent controls (`543dc6e`) | 647 | 1 | 34 | 612 | 1289, none compiled |
| Animated children (`46c0d50`) | 647 | 1 | 36 | 610 | 1285, none compiled |
| 0.1.6 (`3b3994a`) | 647 | 1 | 36 | 610 | 1285, none compiled |
| Fixed vector masks (`1ac99c3`) | 647 | 1 | 38 | 608 | 1282, none compiled |
| Animated path vertices (`f129d98`) | 647 | 1 | 39 | 607 | 1269, none compiled |
| Timeline events (`52371c9`) | 647 | 1 | 41 | 605 | 1265, none compiled |
| Mouse buttons (`be03c9b`) | 647 | 1 | 43 | 603 | 1263, none compiled |
| Reversible blends (`2657a15`) | 647 | 1 | 45 | 601 | 1255, none compiled |
| Boolean switches (`ef5e943`) | 647 | 1 | 47 | 599 | 1250, none compiled |
| Color and Solo bindings (`db0e71b`) | 647 | 1 | 49 | 597 | 1246, none compiled |
| Position and color interpolation (`8b370ed`) | 647 | 1 | 50 | 596 | 1244, none compiled |
| Fixed layout geometry and clips (`438b991`) | 647 | 1 | 59 | 587 | 1242, none compiled |
| Shape layout participants (`2af229c`) | 647 | 1 | 72 | 574 | 1242, none compiled |
| Boolean pointer actions (`ad88d67`) | 647 | 1 | 73 | 573 | 1240, none compiled |
| Hover on active paths (`56ac5d8`) | 647 | 1 | 74 | 572 | 1236, none compiled |

At `56ac5d8`, 74 of the 646 loaded files generated a standalone module (11.46%). All 73 successes from 0.1.14 still compiled. Each file contributes only the default mode on board 0. Of the remaining files, 550 had unsupported or invalid structures and 22 hit a resource limit. No unexpected compiler errors occurred.

[Path selection tests](../../test/aot.test.mjs) add `hit_test_solos.riv`. The rectangle that draws is also the only active hit area. Check x = 200 at y = 100, 300 and 400, first on entry, then after 1.5 seconds and a further second. An exit changes the input immediately. In two sequences without a zero-time step, the Web SDK still showed green after 40 ms while both the full and compiled MoonBit players had begun fading to red. With a zero-time step on each side, the sampled colors matched. See [Solo selections](../reference/compiled-modules.md#fixed-and-animated-solo-selections).

[Pointer tests](../../test/aot.test.mjs) add `pointer_events.riv` in machine mode. Entering the top-right rectangle by pressing, releasing or moving the pointer toggles the input even though the picture stays the same. Compare the Boolean input after every step. Across 12 extra scenes with translated, rotated or reflected rounded rectangles, ellipses and diamonds, AOT and MoonBit agreed on 8,544 pointer operations. Of 3,420 moves, 61 close to edges triggered the official runtime alone. See the [hit testing limits](../reference/compiled-modules.md#pointer-entry-movement-and-exit).

[Layout checks](../../test/aot-layout.test.mjs) added 22 files in 0.1.12. Two have visible fills. The other 20 contain layout data only. The compiler reports their boxes in `info.layouts` and marks them with `info.layoutOnly`. The [HTML viewer](../../test/aot-layout-page.test.mjs) draws removable outlines on a separate layer.

Of the 74 generated defaults, 52 produced visible pixels in a first-second check. The 20 geometry-only controls and the two reset-blend samples stayed transparent. To repeat the check, draw each new player on a 256 × 160 transparent canvas, then advance by 0, 0.1, 0.15, 0.25 and 0.5 seconds in that order, drawing after each step. Count a file once if any alpha byte is nonzero. No inputs are sent during this check.

[Color and position tests](../../test/aot-scalar.test.mjs) compare a recolored artboard, two shapes sharing one color and a moving shape with a one-second time converter. They cover deferred updates, retargeting and the fully transparent frame. [Replay checks](../../test/lab-scalar.test.mjs) compare all four color channels across the three runtimes. The file named `scripted_color.riv` contains no script records.

The two reset-blend fixtures have no paint. [Reversal tests](../../test/aot-reversals.test.mjs) check their clip positions, contribution weights and empty output directly, and compare painted versions of the same controls to both renderers. [Boolean tests](../../test/aot-boolean.test.mjs) check the visible reversal in `early_exit_reversal.riv` and the host-readable value in `scripted_boolean.riv`. The latter contains no script records.

The [renderer tests](../../test/aot.test.mjs) compare pinned fixtures with the MoonBit player and the official renderer. [Timeline tests](../../test/aot-timeline-events.test.mjs) check event timing, loop boundaries and repeated reads. [Button tests](../../test/aot-buttons.test.mjs) check input changes and click events. Lab runs [preflight](../../packages/lab/guard.mjs) before handing an external file to the official SDK. For example, AOT can compile `looping_timeline_events.riv`, but switching to the official SDK in Lab stops at property 396 on its Event record.

All 13 [built-in samples](../../test/aot-pulse-control.test.mjs) compiled in their default modes, including [Tide](../../test/lab-tide.test.mjs), [Atlas](../../test/aot-layout-page.test.mjs) and [Florist](../../test/lab-florist.test.mjs). The original sample set rose from 9/10 to 10/10 with Pulse support. For that earlier comparison, copy `tools/check-aot-coverage.mjs` from `a0d6cae` into clean checkouts of `2962de1` and `387b0b8` before running the same checks. Both upstream reports match the 0.1.4 baseline file by file.

The table groups rejections at `56ac5d8` by the first reported reason. Each file contributes once.

| First rejection | Files | Next work |
| --- | ---: | --- |
| FontAsset | 145 | Text and fonts |
| ScriptModuleAsset or ScriptAsset | 136 | Embedded scripts stay excluded and never run |
| ViewModel | 84 | Nested models, lists and converters |
| ImageAsset | 32 | Images |
| ManifestAsset | 15 | File manifests and external resources |
| File over 1 MiB | 18 | Keep the file-size limit |
| Record limit | 4 | Keep the record limit |
| Other first rejections | 138 | Scrolling, nested machines, constraints, clipping, transitions and other vector features |

These counts measure generation rejections only. They do not predict interaction or pixel compatibility, or which feature will yield the next gains.

### Download size for two independent controls

To reproduce [#6](https://github.com/PerfectPan/rive.mbt/issues/6), use the [two-board example](../reference/compiled-modules.md#select-one-artboard). In `before.riv`, the Overview and Checkout boards each use [gateBoard](../../tools/artboards/gate.mjs) with a threshold of 0.75. Compare exporting each board from that file with compiling its own `.bytes()` at board 0. Select machine 0 in all four exports. The [interaction tests](../../test/aot-artboards.test.mjs) exercise the same inputs and clicks.

| Resources delivered for both controls | Bytes | gzip bytes |
| --- | ---: | ---: |
| CLI, two ESM files from separate sources | 16,432 | 8,299 |
| CLI, two ESM files from the combined source | 16,432 | 8,300 |
| CLI, two standalone HTML pages from the combined source | 31,128 | 16,625 |
| Lab, two ESM files from the combined source | 24,042 | 11,353 |
| Lab, two standalone HTML pages from the combined source | 41,272 | 21,108 |
| Two separate source files, SDK cached | 788 | 621 |
| Combined source file, SDK cached | 778 | 328 |
| Combined source file and one cold SDK download | 2,622,695 | 1,067,445 |

Measured on Node.js 26.13.1 with gzip level 9 per resource. The [SDK measurement](../../tools/measure-aot.mjs) counts `canvas_advanced.mjs` and `rive.wasm` from `@rive-app/canvas-advanced` 2.59.0 once. The CLI bundles the helpers used by each export. The offline [Lab build](../../tools/build-lab.mjs) embeds a common set of playback helpers and includes extra helpers only when the selected mode needs them. With the SDK already cached, the combined source file has the smallest transfer for this example.

At `df54fd5`, offline Lab [selects playback helpers from the compilation plan](../../test/aot-prelude.test.mjs). Compared with 0.1.12, the Lab page itself grew by 1,118 bytes (1,200 bytes gzip). For the 72 upstream files that compile in the default mode and 12 built-in samples at that revision, select static mode, each timeline and each state machine on every artboard. Of 268 combinations, 219 exported and 49 still failed compilation. Every export was smaller. JS modules totaled 4,206,551 bytes, down from 5,726,283 (26.54% smaller raw, 31.02% smaller after gzip). Standalone HTML totaled 6,778,285 bytes, down from 8,804,577 (23.01% smaller raw, 25.9% smaller after gzip). The corresponding CLI modules were byte-for-byte identical.

## The two host backends

Use [backend selection](../reference/runtime.md#backend-selection) to compare identical input on JS and Wasm-GC. Keep binding state, viewport, fonts, time steps and event reads fixed. Inspect blank frames, resource failures and unstable controls before changing a reference. Never loosen a tolerance to accommodate one sample.

### Browser and Safari checklist

Use an actual browser window with automatic selection and `?backend=js`. Record the version and selected backend. A JavaScript engine probe cannot verify the page.

1. Exercise all five examples, bones, pause, seek and a binding edit. Drop a valid file followed by an invalid one. The previous scene should survive.
2. Check focus, composition, paste, spaces and deletion with `text_input_tray.riv`. Switch to a page input and check that the artboard stops receiving keys.
3. Check `semantic/tabtest.riv` selection, focus and model updates. Switch files and look for stale actions.
4. Check animated feathering, text backgrounds and the missing-filter fallback. In Lab, switch engines and reopen an exported reproduction offline.

### Frame measurements

Repeat the [measurement protocol](https://github.com/PerfectPan/rive.mbt/issues/2) on a fixed set of files. Report the bridge, JSON parsing and Canvas work separately. Include the target scene and screen size before drawing conclusions about frame rate.
