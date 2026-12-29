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

To reproduce the measurements, follow [development setup](../../CONTRIBUTING.md#development-setup) in clean checkouts of `2962de1` and `387b0b8`. Run `npm run fixtures && npm run build` in each. Copy `tools/check-aot-coverage.mjs` from `a0d6cae` to that same path in both checkouts, run the command above and compare the two JSON reports. Both use upstream revision `8f65f9129ea55002c5021a4c631a1642368de7c2`.

| State | Upstream files | Load failures | Generated | Rejected | Eligible alternate modes tried |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before (`2962de1`) | 647 | 1 | 14 | 632 | 1313, none compiled |
| After (`387b0b8`) | 647 | 1 | 14 | 632 | 1313, none compiled |

The reports match file by file. Of 646 loaded files, 610 had unsupported or invalid structures and 22 hit a resource limit. No unexpected compiler errors occurred. The [built-in sample tests](../../test/aot-pulse-control.test.mjs) and browser checks cover a separate set that includes Pulse. Generation there rose from 9/10 to 10/10.

The table groups rejected files by the first reported reason. Each file contributes once.

| First rejection | Files | Next work |
| --- | ---: | --- |
| FontAsset | 144 | Text and fonts |
| ScriptModuleAsset or ScriptAsset | 136 | Embedded scripts stay excluded and never run |
| ViewModel | 92 | Nested models, lists and converters |
| LayoutComponent | 33 | Dynamic layout |
| ImageAsset | 31 | Images |
| File over 1 MiB | 18 | Keep the file-size limit |
| Record limit | 4 | Keep the record limit |
| Other first rejections | 174 | Scrolling, nested machines, constraints, clipping, transitions and other vector features |

These counts measure generation rejections only. They do not predict interaction or pixel compatibility, or which feature will yield the next gains. Independent artboard selection remains in [#6](https://github.com/PerfectPan/rive.mbt/issues/6).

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
