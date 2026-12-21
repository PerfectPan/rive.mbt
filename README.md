# rive.mbt

English | [简体中文](README.zh-CN.md)

A MoonBit toolchain for testing and compiling Rive 7.x `.riv` assets. Replay the same inputs across the official Web SDK, the MoonBit player, and supported AOT modules, while the core runs on JS, Wasm-GC, and Native.

## Quick start

Install [MoonBit](https://www.moonbitlang.com/download/) (`1.0.0-rc2+ca74ebe6d` verified) and Node.js 20 or later for the preview and host code. Use Node.js 26 for all development checks. From the repository root run:

```sh
npm ci --ignore-scripts
npm run build
```

## Compare and search interactions

Run `npm run lab` to build the local Rive Lab pages for cross-backend replay and side-by-side comparisons. For a first CLI comparison with the built-in samples:

```sh
node tools/lab.mjs diff @gate @gate-next --runtime official
```

`diff` exits 1 when it finds a real observed difference: `@gate` and `@gate-next` are two versions of a control compared on the official backend, with `events` left as `["Success"]` and right as `[]`. `reach` finds steps to a goal, and `mutate` checks whether a saved recording detects a threshold change. See [interaction records and CLI](docs/reference/interaction-records.md) for saving and replaying records, other searches, and the record format.

## AOT and terminal outputs

```sh
node tools/lab.mjs tui @sky --once --cols 64 --rows 20
node tools/compile.mjs examples/signal.riv -o _build/signal.mjs
node tools/compile.mjs examples/koi.riv --machine 0 -o _build/koi.html --html
```

`tui` prints one terminal frame with `--once` and needs no TTY. `compile.mjs` turns supported fixed controls into a standalone ES module or self-contained HTML file with no runtime dependency. Unsupported scripts, arbitrary data bindings, and records outside the vector subset fail explicitly.

## Offline preview

![MoonBit player rendering the koi scene with a bone overlay](docs/reference/koi.webp)

Open the generated `index.html` directly. The page, player, and five original examples live in one file with no server required. Drop in a local `.riv` file up to 16 MiB. The page uploads nothing, does not fetch fonts or images, and keeps the last playable frame when a bad file is opened.

The page uses the Wasm-GC bridge when Wasm-GC and JavaScript string builtins are available, and otherwise falls back to JS. Add `?backend=js` or `?backend=wasm-gc` to select a backend. An explicitly requested unavailable backend fails.

## Use in MoonBit

The repository module is `PerfectPan/rive`, and its source and manifest live in `rive/`. The root `moon.work` lists `./rive`. When another project mounts this checkout as `./rive.mbt`, add `./rive.mbt/rive` to its `moon.work` members, declare `"PerfectPan/rive@0.1.0"` in `moon.mod`, and import `"PerfectPan/rive/player"` in `moon.pkg`. Generate local API documentation with `moon -C rive doc`.

The example below receives bytes from the built `examples/radio.riv`, sets the frequency to 93 MHz, and advances one frame. `npm run test:consumer` compiles this code in a separate downstream module and checks that two adjacent poses have weights of 50% each.

```mbt check
///|
fn tune(data : Bytes) -> @player.Picture raise {
  let movie = @player.load(data)
  let player = movie.play(board=0, machine=0)
  player.input(0, 93.0)
  player.advance(1.0 / 60.0)
  player.picture()
}
```

`picture.draws` holds ordered draw commands, `picture.bones` gives joints and bone endpoints, and `picture.contributions` records blend weights. Continue with the host input and runtime references below for coordinate conversion and the full interface.

## Guides and reference

| Task | Document |
| --- | --- |
| Send pointer, wheel, key, and text input to an artboard | [Host input](docs/guides/host-input.md) |
| Replay and compare operations in Rive Lab | [Rive Lab workbench](docs/guides/runtime-lab.md) |
| Check hot spots and layout before an official SDK upgrade | [SDK upgrade checks](docs/guides/sdk-upgrade.md) |
| Render host pixels as terminal cells and embed interactive terminals | [Terminal binding and TUI](docs/guides/terminal-binding.md) |
| Load, play, bind inputs, and read a frame | [Runtime interface and support scope](docs/reference/runtime.md) |
| Compile fixed controls into standalone modules and know the subset | [Compiled vector modules](docs/reference/compiled-modules.md) |
| Record, replay, diff, reach, mutate, and inspect through the CLI | [Interaction records and CLI](docs/reference/interaction-records.md) |

## Verification

```sh
npm run verify
```

Full verification needs a Git checkout, a local C compiler, and Python 3.9 or later. Its first run obtains the pinned [Rive reference implementation](https://github.com/rive-app/rive-runtime/tree/8f65f9129ea55002c5021a4c631a1642368de7c2) in a separate checkout outside the repository. Use `npm run verify:core` for offline MoonBit core checks without downloading upstream samples or installing npm packages. See [compatibility verification](docs/development/verification.md) for the automated and manual scope.

Start from the [documentation index](docs/README.md), the [architecture overview](docs/architecture/overview.md), and the [packaged README](rive/README.md). The project uses the [MIT license](LICENSE), with upstream material in [third-party notices](THIRD_PARTY_NOTICES.md).
