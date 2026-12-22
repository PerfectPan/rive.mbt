# Interaction records and CLI

English | [简体中文](interaction-records.zh-CN.md)

Run `npm ci --ignore-scripts` and `npm run build` at the repository root first. Commands read local files and upload nothing. Built-in samples work directly in the terminal. Use synthetic input only because records can contain full text, property paths and bound values, including masked fields.

## Record an operation replayable across runtimes

```sh
printf '%s\n' '{"op":"act","target":{"label":"Night","role":12}}' \
  '{"op":"advance","seconds":0}' \
  '{"op":"expect","kind":"value","path":"mode","equals":"Night"}' \
  | node tools/lab.mjs session @sky --save _build/night.json
node tools/lab.mjs replay @sky _build/night.json --runtime official
node tools/lab.mjs replay @sky _build/night.json --runtime aot
node tools/lab.mjs compare @sky _build/night.json
```

All three runs select Night and the default comparison reports `equal: true`. `--every-step` also checks the intermediate difference: the official runtime applies actions on the next evaluation while MoonBit and matching AOT components update immediately. `--save` only creates a new file.

## Search two assets for differences

```sh
node tools/lab.mjs diff @gate @gate-next --runtime official \
  --save _build/gate-old.json --save-peer _build/gate-new.json
echo $?   # 1
node tools/lab.mjs replay @gate _build/gate-old.json --runtime official
node tools/lab.mjs replay @gate-next _build/gate-new.json --runtime official
node tools/lab.mjs diff @gate @gate --depth 0
```

`@gate` and `@gate-next` differ in `progress` (0.75 and 0.90). The first command exits 1 with `status: "different"`, `first.field: "events"` and values `[Success]` and `[]`. Both sides share `--runtime` unless `--against` changes the right side. Saved records bind asset digests, so wrong-asset replay exits 2. `--depth 0` checks only the given range and exits 0 as `no-difference`.

| Search option | Range or default |
| --- | --- |
| `--depth` | 0..8, default 2 |
| `--budget` | 1..512, default 64 |
| `--grid` | 0..16, default 0 |
| `--number index:value` | Repeatable, up to 256 |
| `--wait ms` | 1..60000, repeatable up to 32 |

Candidates include semantic actions, clicks, numeric thresholds, blend positions, input endpoints and 0/1. Incompatible artboard sizes or input names, kinds or order exit 2. `--pixels` compares exact 160×100 RGBA hashes and reports changed `bounds` only for a confirmed frame difference.

## Reach goals and sampling coverage

```sh
node tools/lab.mjs reach @sky \
  --goal '{"kind":"selected","target":{"label":"Night"},"equals":true}' \
  --save _build/night-reach.json
```

```sh
node tools/lab.mjs coverage @radio --number 0:93 --depth 1
```

`--goal` requires an `expect` step and is excluded from the saved record. `reach` exits 0 as `reached`, 1 as `not-found` or 2 as `inconclusive`. The Night path for `@sky` includes `advance 0` and replays on all backends, but validate saved paths on the target backend. `coverage` exits 0 as `sampled` and reports only budgeted observations.

`diff`, `reach` and `coverage` accept an optional v1 prefix with selection, `watch`, start steps and a matching `sha256`, plus the search flags above and `--hit-edges`.

## Hit-edge sampling

The following compares candidates on a pinned asset. Run `npm ci --ignore-scripts`, `npm run fixtures` and `npm run build` first, then run in a POSIX shell:

```sh
asset=$(node --input-type=module -e 'import {checkout} from "./test/upstream/snapshot.mjs"; console.log(checkout + "/tests/unit_tests/assets/click_event.riv")')
node tools/lab.mjs diff "$asset" "$asset" --runtime moonbit --against official --depth 1 --grid 16 --budget 512
node tools/lab.mjs diff "$asset" "$asset" --runtime moonbit --against official --depth 1 --hit-edges --budget 512 \
  --save _build/click-edge.json --save-peer _build/click-edge-peer.json
echo $?   # 1
node tools/lab.mjs replay "$asset" _build/click-edge.json --runtime moonbit
node tools/lab.mjs replay "$asset" _build/click-edge-peer.json --runtime official
```

`--hit-edges` adds clicks outside both sides of closed vector edges at the selected artboard or mode initial pose. It is off by default and does not change records or grid defaults. Candidates use artboard units offset 0.5 and sampled at 1/4 and 3/4 per edge, with bounds approximated from projected vertices and control points. Hints ignore animations and prefixes, while replay still executes prefixes.

Out-of-board and duplicate points drop silently. Masked, non-geometric, open or degenerate drawings are classified in `edges.skipped`. Each asset reads at most 256 drawings, 512 contours and 4,096 points, keeping at most 256 merged candidates.

Depth 0 skips geometry and `edges`. Without pointer operations, search truncates by `capabilities` and skips edge candidates. Budget, candidate caps and geometry truncation appear in `limitedBy`. No usable candidate adds an `edges` limit and `coverage.uncovered` reason `"edges"`, making difference-free `diff` report `inconclusive` with exit 2.

Here the 16×16 grid tries 256 points and reports `no-difference`. Edge candidates find a repeatable event difference after 12 attempts, exit 1 and shrink to `pointerDown` and `pointerUp`. Both saved v1 records bind the original digest and reproduce it on MoonBit and official.

The shrunk release at `(150, 300.5)` reports MoonBit `events ["ev"]` and official `[]`. This is the known stroke-versus-contour hit-testing difference, not a confirmed defect. Those counts describe this observation only.

## Check whether records detect a threshold change

```sh
printf '%s\n' \
  '{"op":"input","index":0,"value":1}' \
  '{"op":"input","index":1,"value":1}' \
  '{"op":"advance","seconds":0}' |
  node tools/lab.mjs session @gate --runtime official --save _build/gate-coarse.json
node tools/lab.mjs mutate @gate _build/gate-coarse.json --discover --save _build/gate-witness.json --runtime official
node tools/lab.mjs mutate @gate _build/gate-coarse.json _build/gate-witness.json --runtime official
```

`mutate` changes one explicitly encoded threshold (property `157`) in an in-memory copy to an adjacent finite Float32 value, preferring upward, and checks whether records observe it. Both sides share `--runtime` and only a requested witness is written.

It accepts up to 8 recordings whose `board`, `machine` and `clip` fields match across recordings. This is field matching, not simultaneous machine and clip playback, and `mutate` does not accept `--clip`. Explicit arguments override selections and `sha256` must match the asset. Load, preflight, replay or assertion failures are `inconclusive`. `--pixels` compares full-frame hashes without pixel location.

`--discover` reuses `--depth` and `--budget`, tests `missed` sites in order and saves the first repeatable, distinct witness. Budget-limited discovery stays `missed` and marks the case `limited`. `sites` holds `object`, `input`, `from`, `to` and `status`. Reports summarize omitted candidates in `counts`, `omitted` and `limits`, and failures in `failures`.

| `status` | Meaning | Exit code |
| --- | --- | ---: |
| `detected` | Every tested change is observed by at least one recording, possibly a different recording for each change | 0 |
| `missed` | At least one threshold change is unobserved | 1 |
| `inconclusive` | Truncated or failed comparison, takes priority | 2 |
| `no-sites` | No explicit threshold to change, not a pass | 2 |

## Commands

`node tools/lab.mjs <command> <file-or-sample> ... [options]`. `diff` takes a second asset, `mutate` several records, and others one optional `<record.json>`. Current limits, options and examples are in `node tools/lab.mjs --help` or `node tools/lab.mjs sweep --help`.

Built-ins are `@sky`, `@pulse`, `@gate`, `@gate-next`, `@signal`, `@airship`, `@radio`, `@orbit` and `@koi`. The first four are generated in code and the rest by the build.

| Command | Purpose and result |
| --- | --- |
| `diff` | Search two assets for differences and shrink steps, with both sides sharing `--runtime` unless `--against` changes the right side |
| `mutate` | Test records against one threshold change and optionally discover a witness |
| `reach` | Find a path from an optional prefix to a `--goal` assertion |
| `coverage` | Sample actions within budget and report observed values, events and limits |
| `tui` | Interactive terminal view, or one frame with `--once` without a TTY |
| `inspect` | Read names, inputs, capabilities and snapshot. `actions` is null when no semantic actions exist |
| `session` | One JSON request line per response line, accepting session commands below |
| `replay` | Replay all steps on a fresh instance, or the first N with `--until N` |
| `compare` | Compare two runtimes on one asset, optionally shrinking with `--shrink` |
| `explore` | Breadth-first search semantic actions, center clicks and boolean or trigger inputs, with optional `--grid N` |
| `sweep` | Sample each time once, click targets on both sides, and optionally use `--via semantic` |

`--runtime` is `moonbit`, `official` or `aot`. `compare` defaults to MoonBit against official, and `sweep` samples official coordinates before comparing MoonBit. `RIVE_BACKEND=js` or `wasm-gc` changes only MoonBit's compile target.

Official tools use local packages and assets. [SDK preflight](../../packages/lab/guard.mjs) rejects scripts, shaders, unknown properties, non-finite values and artboard-free input. Without a canvas they skip images and audio but keep embedded fonts. AOT compiles locally within [standalone modules](compiled-modules.md), rejecting files over 1 MiB or outside the subset.

Commands print one JSON object except `tui` terminal frames and `session` JSONL. Diagnostics go to standard error.

| Exit code | Meaning |
| --- | --- |
| 0 | Success: including `diff` `no-difference`, `reach` `reached`, `coverage` `sampled` and `mutate` `detected` |
| 1 | Difference found, `reach` `not-found` or `mutate` `missed` |
| 2 | Request or execution failure, truncation or `inconclusive`, `mutate` `no-sites`, or `sweep` missing target (`equal: null`) |

## File format

```json
{
  "version": 1,
  "board": 0,
  "machine": 0,
  "clip": -1,
  "watch": [{"path":"mode","kind":"enum"}],
  "steps": [
    {"op":"act","target":{"role":12,"label":"Night"},"action":"tap"},
    {"op":"advance","seconds":0},
    {"op":"expect","kind":"selected","target":{"label":"Night"},"equals":true}
  ]
}
```

Saving writes the source `sha256`, which replay must match when present, while handwritten records may omit it. Indices start at 0. Without a record or selection the CLI chooses the first state machine, first timeline, then static. Handwritten records default to board 0 and machine 0, a timeline selection omits the machine, and matching `-1` values select static. Explicit arguments override records.

Search records with `sha256` must match the first asset. `diff` save paths must be different new files, and `reach --save` omits the goal assertion.

`watch` takes kind `boolean`, `number`, `string` or `enum`. Repeatable `--watch path:kind` replaces the list. Paths start at the default binding instance and may contain `/`. See the [format definition](../../packages/lab/trace.mjs). Unknown fields, duplicate watched paths, non-finite numbers, conflicting modes and oversized records are rejected.

| `op` | Fields and effect |
| --- | --- |
| `advance` | `seconds` 0..86400, exactly one call, never merge small steps |
| `observe` | Read only and keeps pending events, unlike `advance(0)` |
| `act` | `target` semantic node and `action` `tap`, `increase` or `decrease` (default `tap`) |
| `pointerMove`, `pointerDown`, `pointerUp`, `pointerExit` | Artboard `x`, `y`; down and up may set `button`, 0 for primary |
| `scroll` | Artboard `x`, `y` and delta `dx`, `dy` |
| `input` | `index` and numeric `value`, 0/1 for booleans, 1 for triggers |
| `set` | `path`, `kind` and `value` as in watch, enum by name |
| `focus` | Request focus with `target`, which needs focus data but no click action |
| `focusNext`, `focusPrevious`, `clearFocus` | Focus is independent of the semantic tree and works when it is empty |
| `key`, `text` | Numeric Rive `key` with optional `modifiers`, `down`, `repeat`, or committed `text` |
| `expect` | `kind` selects `value` with path, `input` with index, `selected`/`focused`/`visible` with target, `event` with name or `focus`; `equals` gives expected value, true for events by default |

Nodes match `label` and optional numeric `role`. Duplicate names need `ancestors` from root to parent and then zero-based `occurrence`. Current snapshot `key` values are transient and never written to records.

## Agent session

`session` reads JSON lines and accepts `snapshot`, `trace`, `branch` and `dispose` operations. A branch rebuilds a prefix on a fresh instance and keeps the original on failure. Responses include `ok` and `position`, plus `error` on failure. `handled` is null without an explicit result. Confirm effects with a read, assertion or frame.

## Comparison scope

- Selected state, semantic tree, inputs, focus and watched values compare at start, advances, reads, assertions and end. Event names compare in order after each operation and may clear on the next step. Repeated events in consecutive snapshots do not mean they fired twice.
- Numbers align to Float32, other raw values compare strictly, and `--bounds` adds artboard-unit tolerance. Unreadable triggers are null. Labels, frames, text layout and internal paths have no one-to-one mapping. Default comparison ignores pixels, while `--pixels` compares fixed 160×100 RGBA hashes.
- `value`, `hint` and `headingLevel` compare exactly when both backends report them, after identity and flags and before bounds. A field missing on one side is skipped individually. Reports include that text, so use synthetic input.
- Official focus has no stable control ID, so separate bound values and test text can confirm focus. `--shrink` keeps operation type, field, both sides and recognisable paths, requires fresh-instance replay, and marks `minimal` only when no remaining step can be removed within budget.
- Exploration merges states by observed values and checks autoplay on equal-step no-operation instances. Neither exploration nor coverage reads every time, input, occlusion, history or hidden branch. Judge their bounds with `limitedBy`, missing targets and errors.
- `diff`, `reach` and `coverage` share finite candidates. Official actions often apply on the next advance while MoonBit and AOT update immediately, and event timing is backend-specific. `diff` compares two assets on one backend unless `--against` adds runtime differences. `no-difference` and `not-found` are not global equivalence or unreachability proofs.
