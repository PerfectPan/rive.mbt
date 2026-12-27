# Check an SDK upgrade

English | [简体中文](sdk-upgrade.zh-CN.md)

Keep the asset, selection and time steps fixed. Both sides run the official Web SDK. To compare two files instead, use the [asset guide](compare-assets.md).

## Start with a control

After [building](../../README.md#try-a-regression-check), compare the installed SDK with itself. Omitting `--candidate` selects the installed copy. This example should report `equal` for the final frame.

```sh
node tools/upgrade.mjs layout examples/signal.riv --base node_modules/@rive-app/canvas-advanced
```

## Compare two releases

Use two trusted, unpacked `@rive-app/canvas-advanced` package directories. The tool runs their JavaScript and Wasm locally with CDN fetching disabled. [Preflight](../../packages/lab/guard.mjs) rejects scripts, shaders and unsupported records before the SDK sees the file.

Replace the paths below with yours. Keep the old release on the left.

```sh
node tools/upgrade.mjs pointer app.riv --base ./old/package --candidate ./new/package --save _build/pointer.json
node tools/upgrade.mjs layout app.riv --base ./old/package --candidate ./new/package --board 0 --steps 0
```

- **Pointer** compares inputs and events against a no-pointer control at each sampled point. No response on either side is inconclusive. To replay a saved difference, replace `--save` with `--replay` and use the same file.
- **Layout** compares the final Canvas frame, then resets individual nonzero offsets in memory copies. A smaller difference identifies a candidate for inspection. It cannot tell you the intended position. Use `nextOffset` to continue with `--offset`.

Exit 0 means equal within the sampled scope, 1 means a difference and 2 means the check failed or was inconclusive. Read `status` and `reason` before deciding to upgrade. See `node tools/upgrade.mjs --help` for limits.
