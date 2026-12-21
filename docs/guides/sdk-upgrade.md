# Check assets before upgrading the official SDK

English | [简体中文](sdk-upgrade.zh-CN.md)

Projects can keep the official player. These two experiments compare one file across two official Web SDKs. Pointer checks show where input yields different values. Layout checks show which property change affects a visual difference.

Run `npm ci --ignore-scripts` and `npm run build`. Pass two trusted unpacked `@rive-app/canvas-advanced` directories to `--base` and `--candidate`. The following uses fixed releases as an example and prepares them in a temporary directory. The network step only fetches the named npm packages.

```sh
sdk_dir=$(mktemp -d)
for version in 2.25.2 2.25.3 2.39.2 2.40.0
do
  mkdir "$sdk_dir/$version"
  (
    cd "$sdk_dir/$version" &&
    archive=$(npm pack --silent --ignore-scripts "@rive-app/canvas-advanced@$version") &&
    tar -xzf "$archive"
  )
done
```

Tools run the selected SDK's JavaScript and Wasm only from trusted local directories. Omitting `--candidate` uses the version installed in the repository. Each test runs in a subprocess with CDN disabled and input limited to 16 MiB. The local decoder must fully read the asset, and script or shader records are not passed to the SDK. Never fetch executables from untrusted sources.

## Find broken hit regions

Replace `app.riv` with the local file. Defaults use artboard 0 and state machine 0, advance once by 1 second, then try the same 16-column × 8-row grid on base and candidate.

```sh
node tools/upgrade.mjs pointer app.riv \
  --base "$sdk_dir/2.25.2/package" --candidate "$sdk_dir/2.25.3/package" \
  --save _build/pointer.json
```

Each point uses its own artboard and state machine, advancing 16 milliseconds after move, press and release. A matching no-pointer control sequence runs alongside it. `baseActive` and `candidateActive` count sampled points whose inputs or event queues differ from that control, not the full hit area.

On a difference, `points` lists coordinates and first observed changes. `--save` creates a new file only after a repeatable difference and never overwrites. Replay the shrunk record separately:

```sh
node tools/upgrade.mjs pointer app.riv \
  --base "$sdk_dir/2.25.2/package" --candidate "$sdk_dir/2.25.3/package" \
  --replay _build/pointer.json
```

Change `--board`, `--machine`, `--columns`, `--rows` or `--steps` to search again. Grids have at most 512 points. Replay uses the record's selection, times and source digest, comparing only inputs and events both sides can read. It does not verify DOM coordinate conversion, browser listeners, pixels, hidden-layer state or touch feel.

As a fixed-release example from the [rive-wasm #404](https://github.com/rive-app/rive-wasm/issues/404) attachment `01-producthub.riv`, the default grid finds 12 responsive positions on 2.25.2 and 0 on 2.25.3. The first repeatable change advances 1 second and moves the pointer to `(300, 1012.5)`. `gum_button_over` is 1 on one side and 0 on the other, swaps when reversed, and matches for same-version replay. This validates a low-level state machine input change only. The first pointer example can report a no-WebGL warning in `warnings`, and its assertion is based on inputs only.

## Find which layout property changes the difference

```sh
node tools/upgrade.mjs layout app.riv \
  --base "$sdk_dir/2.39.2/package" --candidate "$sdk_dir/2.40.0/package" \
  --board 0 --steps 0
```

Compare the final frame with Canvas 2D. By default the first state machine is used, or the static artboard without one. `--machine none` forces the static artboard. `--steps` takes comma-separated seconds, at most 60 steps totalling 10 seconds. Both sides keep matching board, mode, bindings, size and times. Missing resources, blank controls, binding capability mismatches and unstable repeats need separate handling.

`original` reports differing pixels, bounding box and RGBA digests. [MoonBit record locations](../../rive/inspection/layout.mbt) list nonzero `LayoutComponent.x` and `y` fields. Each trial zeros one field in fresh original bytes, redraws both sides, then reloads the source to verify stability.

- `trials` reports object index, name, original value, byte offset and result. `eliminated` means zeroing removed the observed difference. `reduced` means fewer differing pixels, though equal counts may cover different areas.
- Candidates follow file order, including unselected boards. Pages hold at most 16 entries, and `--offset` takes the previous `nextOffset` until it is null. Each candidate's `offset` is its byte position, not a page index.
- Tools never edit the asset. Changing one field may affect output while still being valid content on the new version. Confirm intent in an editor, especially with several interacting properties.

As a fixed-release example from the [rive-runtime #119](https://github.com/rive-app/rive-runtime/issues/119) attachment, `minimal_repro.riv` has 27,423 differing pixels between 2.39.2 and 2.40.0. Zeroing object 14 x from 94.5 makes both outputs match. Separately, the pinned upstream fixture `tests/unit_tests/assets/quiet_hosting_rows.riv` has 512 and 400 differing pixels on its first two boards and none on the last two. Zeroing Tag Strip x from 60 removes the first two differences. Both cases are layout translation.

## Use in CI

Run `node tools/upgrade.mjs --help` for options. Each run has a 30-second limit and writes one JSON object to standard output. Exit 0 means `equal`, 1 means `different` and 2 means `inconclusive` or `error`. Route differences and insufficient evidence separately, and never treat an unobserved response as a successful upgrade.
