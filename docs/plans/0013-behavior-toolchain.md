# Behavior search and terminal binding

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-20
- Issue: [PerfectPan/rive.mbt #3](https://github.com/PerfectPan/rive.mbt/issues/3)
- Delivery: P0 and P1 both due 2026-12-29 (UTC+8), in parallel

## 1. Background and goals
Lab compares one asset and optional SHA-256. `compare` uses two runtimes on one
file. `explore` merges equal observations and skips numeric inputs. Official
uses local SDK and assets. AOT accepts a subset. Workbench and runtimes stay
unchanged.
**P0 acceptance**
- `diff <old> <new> [trace]` compares two assets on one backend by default.
  Bounded discovery covers actions, numeric conditions and blends from both
  binaries, explicit value and time samples, and optional exact pixel hashes.
- Differences repeat on fresh instances. Separate v1 witnesses bind each
  asset digest. Wrong digests and overwrites fail. Reduction keeps the first
  differing operation and observation. Minimality is local, not global.
- `reach <asset> [prefix.json] --goal JSON` takes a separate v1 expect
  assertion as goal and reports a replayable v1 path from the prefix. A
  budget-limited miss differs from an exhaustive declared finite search,
  without a global unreachability proof.
- `coverage <asset> [prefix.json]` runs bounded action trials from a prefix
  and reports exercised inputs, observed states and actions, outputs, limits
  and missing evidence. No internal branch claim or per-gap advice.
**P1 acceptance**
- Pure MoonBit renderer wraps already sized RGBA8 into RGB cells and truecolor
  ANSI. It rejects malformed input and does no fit, text or downsampling.
  Tested on JS, Wasm-GC and Native.
- Non-terminal JS binding owns trace input, host-surface drawing, resize,
  disposal and backend switch. Failed switches keep prior session, trace,
  position and frame.
- Opt-in `tui` adapter gives keyboard controls, `--once` for pipes and cleanup
  on exit, errors and catchable signals. CLI owns keys and label sanitation.
  Official needs preflight and local assets only. AOT keeps its subset.
Non-goals: no workbench, playback, runtime or native dependency change, no
trace v2 or new goal language, no network, upload, live data or script/shader
execution.
## 2. Outline
- Paired v1 witnesses keep old replay. Same backend separates file and runtime
  changes. Fresh trials keep repeated states. Exact hashes avoid tolerance.
  Pure layers stay reusable. Backend switch is transactional.

Boundaries: decoder owns authored numbers. Lab session, trace and compare own
dispatch, observation and reduction. New search and coverage own candidates,
bounds and reports. CLI owns options, JSON, keys and terminal modes.

## 3. Detailed design
`diff` checks selection, watches, input signature and digests. Candidates:
decoded thresholds and blend positions from both files, adjacent Float32
values, actions, shared pointer grid, explicit writes and times. Fresh pairs.
Failed probes may fail the command and never count as difference or witness.
Existing reducer rechecks twice. Reports give operation, field, values,
attempts, limits. Bounds reached are not equality.

`reach` replays prefix, inserts bounded steps and checks the separate expect
assertion. Reached results report a replayable v1 trace for prefix plus steps.
`coverage` accounts for inputs written, visible states and actions, watched
outputs. Internal states are unobservable.

Renderer emits truecolor SGR on color changes plus reset, without cursor or
input sequences. Binding replays v1 steps, draws via the runtime path, resizes
without reset, disposes idempotently, preflights official loading and keeps
old state on failed switch. JS and Wasm-GC target stays process-selected.

TUI needs a TTY or exits 2. Keys map to v1 steps for selection, action,
backend cycle, replay, quit. Resize redraws. Catchable exits restore raw mode,
cursor, screen and listeners. `--once` writes one frame without terminal modes
or keyboard. CLI sanitizes labels and status. Failed backend change keeps old
frame and session.

Invalid traces, signatures, digests, refusals, unstable results and failed
rechecks exit 2 without saved artifacts. Witnesses are never partial. Save
paths create new files and remove partial pairs on failure. Reports, traces,
grids and outputs are bounded. Tests use synthetic assets. No network or
un-preflighted official load.
## 4. Verification and rollout
- Synthetic pairs with matching signatures and different authored conditions
  or blends cover discovery, same-file control, repeatability, reduction,
  witness replay, digest rejection, pixels, reach and coverage limits and
  missing evidence.
- Failures cover bad trace, selection, step, signature or digest, refusals,
  failed probes, unstable differences, save conflicts and partial-pair
  cleanup.
- P1 covers renderer on JS, Wasm-GC and Native, consumer import, binding
  operations, `--once` pipe, non-TTY failure and PTY keys, resize, signal
  cleanup and label injection. Skips need an explicit blocker.
- Gates: existing lab and AOT tests, `npm run verify:core`, `npm run build`,
  `npm test`, `npm run test:consumer`, `gh repo-checks repository` and
  `npm run verify`.

Additive and parallel under #3, no default change. Rollback removes the
smallest batch's modules, subcommand and build wiring. Witnesses remain v1
traces readable by older checkouts. Revert on trace v1, lab, preflight or
cleanup regression. Current docs and plan retirement follow behavior.
