# Check a replacement asset

English | [简体中文](compare-assets.zh-CN.md)

After [building from source](../../README.md#build-from-source) or running `npm ci --ignore-scripts` in the full download, run the examples from the project root. Keep the SDK fixed so that a difference points to the file change. To change SDK versions instead, use [SDK upgrade checks](sdk-upgrade.md).

## Choose what to check

Use the built-in checkout control or replace `@gate` and `@gate-next` with the old and new `.riv` paths. Check the board and input names before comparing. Indices start at zero.

```sh
node tools/lab.mjs inspect @gate --runtime official
node tools/lab.mjs diff @gate @gate-next --runtime official --board 0 --machine 0 --save _build/checkout.json
```

The command exits 1 when it reproduces a change. `reduced.first` identifies the first difference in the **saved** sequence. Here, setting `progress` to `0.75`, triggering `submit` and advancing by zero seconds yields `["Success"]` on the left and `[]` on the right. Confirm with the designer whether the change was intended.

[Rive Lab](runtime-lab.md) exposes the same included pair in **工具 → 版本对照** and optionally compares two local `.riv` files in the browser. The result identifies the built-in example or local pair, draws both outcomes, and never replaces the loaded scene. Use the CLI when you need saved evidence, `--all` or every machine on a board.

## Check multiple artboards

Use the two-board example files in the full download or substitute your own paths. Keep the original on the left.

```sh
node tools/lab.mjs diff before.riv after.riv --runtime official --all
```

In this example, the default comparison sees only the first board, `Overview`, which matches. With `--all`, the second entry in `cases` shows that `Checkout` lost its `Success` event.

The search checks every state machine on a board. Where there is none, it checks each timeline, or the static pose if there are no timelines. Add `--pixels` for visual changes. The default comparison checks behavior.

- **Different** — inspect `reduced.first`. To replay, save that case’s `reduced.trace` and `peerTrace` as separate JSON files for the original and candidate respectively.
- **Incomparable** — read `mismatch` for the position and both observed values. Check board names and input order before assuming a rename.
- **Untested or inconclusive** — check `limitedBy` and `budget`. A run with incomplete cases exits 2 even if it also found differences. Narrow the selection or increase the relevant budget.

## Recheck the same steps

Keep the original file on the left. Run the saved steps against the original first, then the candidate. `--depth 0` prevents the search from adding more actions.

```sh
node tools/lab.mjs diff @gate @gate _build/checkout.json --depth 0 --runtime official
node tools/lab.mjs diff @gate @gate-next _build/checkout.json --depth 0 --runtime official
```

The control exits 0 and the changed pair exits 1. A single-file `replay` can finish successfully on a recording with no assertions even when an event is missing. Use `diff` to compare results, or add an [explicit expectation](../reference/interaction-records.md) to test a requirement.

The official SDK reports this sample’s event on the zero-second step. MoonBit can report it during input. Use the steps from the same backend when comparing versions.

## Keep the evidence

Save the JSON output alongside the original file version and the SDK version. `--save` creates a new file only when a recording is available. Choose a fresh path on the next run. Review typed text and binding values before sharing a trace. [Rive Lab](runtime-lab.md) can export an offline replay page.
