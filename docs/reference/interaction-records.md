# Interaction records and CLI

English | [简体中文](interaction-records.zh-CN.md)

For a first comparison use [Compare two assets](../guides/compare-assets.md). Run `node tools/lab.mjs --help` to list commands, or `node tools/lab.mjs diff --help` for one command’s options and limits. Commands use local assets. Use synthetic inputs because recordings can contain raw text and binding values.

## Record a check

This session selects Night, applies pending changes and checks the bound value. Replay the same steps in the official SDK and a compiled module, then compare MoonBit with the official SDK.

```sh
printf '%s\n' '{"op":"act","target":{"label":"Night","role":12}}' \
  '{"op":"advance","seconds":0}' \
  '{"op":"expect","kind":"value","path":"mode","equals":"Night"}' \
  | node tools/lab.mjs session @sky --save _build/night.json
node tools/lab.mjs replay @sky _build/night.json --runtime official
node tools/lab.mjs replay @sky _build/night.json --runtime aot
node tools/lab.mjs compare @sky _build/night.json
```

Use `diff` to test two assets and `compare` to test two runtimes on one asset. `--runtime official` uses the local SDK after [preflight](../../packages/lab/guard.mjs). `--runtime aot` only accepts [compilable controls](compiled-modules.md).

## Read the result

| Exit | Meaning |
| --- | --- |
| 0 | The operation succeeded. A search only covers the reported selections and sampled actions. |
| 1 | A comparison found a difference, `reach` missed its goal, or `mutate` found a change the recordings missed. |
| 2 | Read the diagnostic. The command failed, an assertion failed, or the evidence was insufficient. |

Normal commands write a JSON object to stdout. `session` replies once per JSON line and [`tui`](../guides/terminal-binding.md) writes a terminal view. Keep stderr separate. Check `limitedBy`, failures and skipped cases before interpreting a clean comparison.

For `diff --all`, an incomplete batch takes precedence over a difference. Read [the per-selection report](../guides/compare-assets.md#check-multiple-artboards). The shared `--total-budget` includes initial checks, failed opens, attempts to shorten steps and verification replays. `--budget` separately limits generated histories per selection.

## File format

The [v1 schema](../../packages/lab/trace.mjs) defines operations, fields and limits. A saved record binds the steps and selection to the source file digest. Replaying it on another file fails. When saving both sides of a difference, use distinct new paths for `--save` and `--save-peer`.

- Keep each `advance` in order, including zero seconds. Use `observe` to read without advancing. Events can disappear on the next step.
- Use the target’s label, role and ancestor path to disambiguate repeated controls. A live node key cannot identify a target after a reload.
- Monitor bound properties with `--watch path:kind`. Repeated flags replace the saved list. `expect` checks a requirement. A successful dispatch alone does not check the outcome.

### Record a color change

Use `kind: "color"` with a lowercase CSS color in `#rrggbbaa` format. All eight digits are required. The last two set the alpha channel, so `00` is transparent and `ff` is opaque. For a model with a color property named `ink`, this record sets a translucent blue and checks all four channels.

```json
{
  "version": 1,
  "watch": [{ "path": "ink", "kind": "color" }],
  "steps": [
    { "op": "set", "path": "ink", "kind": "color", "value": "#66ccff80" },
    { "op": "advance", "seconds": 0 },
    { "op": "expect", "kind": "value", "path": "ink", "equals": "#66ccff80" }
  ]
}
```

Use `--watch ink:color` to watch the same value from the CLI. The [generated player](compiled-modules.md#color-and-solo-index-bindings) takes the corresponding unsigned ARGB number `0x8066ccff`.

## Search and coverage

Use `reach` to find a path to a goal, `coverage` to inspect sampled inputs and events, and `mutate` to test whether a recording detects a numeric transition threshold change. No eligible threshold gives `no-sites`, exit 2.

```sh
node tools/lab.mjs reach @gate --runtime official --goal '{"kind":"event","name":"Success"}' --assert-goal --save _build/success.json
node tools/lab.mjs replay @gate _build/success.json --runtime official
node tools/lab.mjs coverage @radio --number 0:93 --depth 1
```

By default, `reach --save` records only the path. Add `--assert-goal` to make the saved test fail if `Success` is missing on replay. Only a reached goal produces a recording.

To check whether a test catches a threshold change, try a deliberately coarse recording. The first `mutate` exits 1. Its `--discover` option saves a more sensitive example, and the second run exits 0. Changes stay in memory.

```sh
printf '%s\n' \
  '{"op":"input","index":0,"value":1}' \
  '{"op":"input","index":1,"value":1}' \
  '{"op":"advance","seconds":0}' |
  node tools/lab.mjs session @gate --runtime official --save _build/gate-coarse.json
node tools/lab.mjs mutate @gate _build/gate-coarse.json --discover --save _build/gate-witness.json --runtime official
node tools/lab.mjs mutate @gate _build/gate-coarse.json _build/gate-witness.json --runtime official
```

## Comparison scope

Default checks align at observable steps. Some inputs apply only on the next advance. For intermediate states use `compare --every-step`. Shrinking preserves a specific difference under replay. `minimal` means no remaining single step could be dropped within the reduction rules.

`diff --pixels` compares exact RGBA at 160 × 100. For pointer misses, `--hit-edges` adds samples near vector outlines from the initial pose. Animation, masks or thin strokes may require an explicit pointer trace. A difference still needs review against the intended behavior.
