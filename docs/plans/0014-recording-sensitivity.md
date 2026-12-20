# Recording sensitivity, pixel localization and state-entry events

- Status: active
- Owner: unconfirmed
- Last updated: 2026-12-21
- Issue / PR: [#4](https://github.com/PerfectPan/rive.mbt/issues/4)

## 1. Goals and acceptance criteria

- Extend the Lab CLI with `node tools/lab.mjs mutate <asset> [recording.json ...] [--discover] [--pixels] [--runtime ...]`. Reuse the decoder, replay session, numeric boundary probe, bounded search and trace reduction.
- For each eligible numeric transition condition threshold on one selected board and machine, trial one change to explicit encoded property 157 in an in-memory copy.
  - Use one neighboring finite Float32 toward positive infinity unless already at max, then one step down, and compare the same steps under one runtime on fresh instances with bounded sites and trials.
- Establish every supplied recording on the original bytes first. A load, decode, preflight, runtime or replay failure is `inconclusive` and never counts as a detected or missed change. Never write source assets or variant bytes.
- Report `{status, sites, witness?}` with per-site `{object, input, from, to, status}`.
  - Top-level status is `detected` only when every eligible change is caught, `missed` when at least one escapes, `inconclusive` when any comparison fails or enumeration is limited (priority over `missed`), and `no-sites` when nothing is eligible.
  - Exits are 0 for `detected`, 1 for `missed`, and 2 for `inconclusive` or `no-sites`.
- Distinguish detected, missed, untestable and limited sites explicitly.
  - Capped sites, skipped recordings and failures stay labelled. Limit remaining sites to counts of omitted sites, never an unbounded list of untested entries.
  - A missed change means the supplied suite observed no difference, not that the change is correct or equivalent.
- With no recording argument, use the normal selected empty trace and measure observations at the initial state.
- Optional `--discover` reuses existing bounded search and reduction to propose a reduced source-bound v1 witness for a missed change.
  - The witness must repeat on fresh instances, preserve step order and advance timing, and be one generated action sequence, not a supplied recording. Report bounded attempts separately and keep `missed` as the top-level status.
- Add pixel localization only to confirmed `diff --pixels` frame differences: report changed pixel count, maximum channel delta and an integer bounding rectangle on fixed 160x100 RGBA captures.
  - Keep the existing hash report. `mutate --pixels` compares exact frame hashes to detect changes and does not localize pixels.
- In the standalone compiler, support the selected root machine's named general state-entry events, making `@gate` and `@gate-next` compile. Cover ordering, per-instance lifetime and instance isolation, and reject unsupported event scope.

## 2. Boundaries and tradeoffs

- This is an additive Lab command, a diff-report detail and a small AOT subset extension.
  - Do not add a new player, workbench, file converter, network exposure or changes to old user files. The offline preview remains unchanged.
- Keep recording v1, source SHA binding, explicit runtime selection, no-clobber writes and SDK preflight.
  - Validate supplied traces against the original bytes first. Only in-memory paired variants get their own digest after that validation. Callers' traces and saved witnesses remain source-bound, with no weakened SHA checks.
- Mutate operates on one selected board/machine and numeric transition condition thresholds only, not blend thresholds, arbitrary properties or cross-site combinations.
  - Non-numeric, unobservable or unsupported sites are untestable and reported, not silently skipped.
- A single runtime is used for both baseline and variant replay.
  - Only the explicitly requested backend changes observations. Pixel differences show a visible difference, not proof of cause or correctness.
- Discovery is advisory.
  - Search budget exhaustion is not proof that a change is equivalent. A proposed witness is not promoted to the source record or persisted as a mutation.
  - `--save` only writes the first new witness bound to the original asset.
- AOT accepts only named events fired on state entry of the selected root machine with an unambiguous target.
  - Reject audio, URL or script events, payloads, transition-attached or other unsupported firing rules, and ambiguous or unselected targets. The compiled module never executes scripts or assets.
- Existing recordings remain readable and replayable. Rollback is reverting the feature commits, with no persisted data migration and no asset rewrite.

## 3. Design, failures and recovery

- Put mutation planning, baseline checks, trials, totals and discovery coordination in `lab/mutations.mjs` as `mutate(bytes, traces, {openBackend, discover=false, limit=8, depth=2, budget=64, signal})`.
- `traces` is a nonempty array of parsed v1 traces with the same board, machine and clip, up to 8.
  - The first trace supplies discovery selection and watch settings.
  - `openBackend(bytes, trace)` builds the chosen runtime from the exact candidate bytes and may use `withFrames` for `--pixels`.
  - The first site list comes from the existing numeric boundary enumeration on the selected board and machine.
- Wire only the agreed CLI options: `--runtime`, `--board`, `--machine`, `--watch`, `--discover`, `--depth`, `--budget`, `--limit`, `--pixels` and `--save`.
  - `--limit` accepts 1..32, discovery uses depth 0..8 and budget 1..512, and `--save` requires `--discover`.
  - Invalid user requests can fail exit 2 with an error.
- For each site, build the variant by changing only explicit encoded property 157 to the single neighboring finite Float32 above in a copy of the original bytes.
  - Replay baseline and variant traces independently on fresh instances and compare observations with existing checkpoint rules.
  - Any step failure makes that comparison inconclusive, not missed.
  - A successful baseline with no observable difference is missed, while an observable difference is detected.
- Retain explicit counts and limits for sites, trials, given traces and discovery attempts.
  - Cap site count and report omitted sites as counts with a limited reason, not individual untested entries, so truncation cannot read as `detected`.
- Pixel localization belongs beside the fixed 160x100 RGBA frame capture in `tools/lab/backend.mjs` and `lab/compare.mjs`, used only for confirmed frame hash differences in `diff --pixels`.
  - Diff both RGBA buffers, count pixels with any channel difference, record the largest channel delta and compute inclusive integer bounds.
  - Keep the hash values and do not localize failed or unreached frame comparisons.
  - Do not localize `mutate --pixels`, which compares exact frame hashes only.
- For AOT, thread selected-root state-entry named events through `aot/lower.mbt`, `aot/plan.mjs`, `aot/motion.mjs`, `aot/emit.mjs`, `aot/player.mjs` and `lab/runtime/compiled.mjs`.
  - Each player instance owns its event queue. Entering a state records the named event at that step, repeated entries report again, and events never leak between instances, replays or disposed players.
  - `current()` exposes the instance's events so the Lab snapshot can observe them.
  - Only the selected machine is compiled for this feature, and unsupported event features fail before emission with a clear compile error.
- Switch the real PTY failed-switch proof in `test/terminal_pty.py` from `@gate` to `@pulse`.
  - Leave tests that use fake failures alone.
  - Keep proving that a failed switch preserves the old runtime, position, recording and input path while the terminal exits cleanly.

## 4. Checks and rollout

- Unit and CLI checks cover detected, missed, inconclusive, no-sites and limited results, one-change trials, baseline failure handling, unchanged source bytes, malformed traces and no-clobber `--save`.
  - Exercise the old `@gate` threshold pair on MoonBit, official Web and supported AOT paths.
  - Verify intentionally insufficient traces remain verifiable.
- Pixel checks use a controlled change to an external example plus an unchanged control.
  - Assert changed count, maximum channel delta, bounds and retained hashes for `diff --pixels`.
  - Assert hash-only behavior for `mutate --pixels`, cover per-backend replay, and check terminal recovery.
- Run repository formatting and lint, `npm run verify`, and the complete local and Linux suites.
  - No package publication is required.
- The documentation phase follows implementation.
  - Update guides and reference examples, limitations, outcomes and the distinction between test sensitivity, sampled coverage and full correctness.
  - Retire this plan per `docs/AGENTS.md` §4 when the code scope completes.
