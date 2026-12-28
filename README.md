# rive.mbt

English | [简体中文](README.zh-CN.md)

**rive.mbt** is a MoonBit runtime and toolchain for interactive Rive animations.

The runtime decodes `.riv` files, plays timelines and runs state machines on JS, Wasm-GC and Native. Use Rive Lab and the CLI to replay interactions, compare behavior with the official Rive Web SDK and automate regression tests. The compiler turns supported vector controls into standalone JavaScript modules or HTML pages.

[Interactive demo](https://perfectpan.github.io/rive.mbt/) · [Rive Lab][lab] · [Download the toolkit (ZIP)](https://github.com/PerfectPan/rive.mbt/releases/download/v0.1.3/rive.mbt-0.1.3.zip) · [MoonBit package](https://mooncakes.io/docs/PerfectPan/rive) · [Documentation](docs/README.md)

![Rive Lab showing the lake scene, recorded clicks and paths between Dawn, Day and Night](docs/reference/lab.webp)

## Features

- **Embed the runtime** in a MoonBit application. [Inspect animation data](rive/README.md), send input to state machines and draw frames with a custom renderer or in [a terminal](docs/guides/terminal-binding.md).
- **Preview animations offline** and inspect timelines and bones in your browser. Files stay on your machine.
- **Record and replay interactions** to [share a recording](docs/guides/runtime-lab.md) as a single HTML file or [check expected events](docs/reference/interaction-records.md) on each replay.
- **Compare versions** to find inputs that expose a difference between [two assets](docs/guides/compare-assets.md) or [two SDK versions](docs/guides/sdk-upgrade.md).
- **Export standalone controls** by compiling [supported vector controls](docs/reference/compiled-modules.md) into JavaScript or HTML that runs without the Rive SDK.

## Installation

### Browser tools and CLI

Drop a `.riv` file into the [online preview](https://perfectpan.github.io/rive.mbt/preview/). To work offline, unzip the toolkit and open `index.html`. See [Quick start](#quick-start) for Rive Lab.

For the CLI, install Node.js 20 or later and run `npm ci --ignore-scripts` in the extracted folder.

### MoonBit library

To add the runtime to your application, run this in your MoonBit module.

```sh
moon add PerfectPan/rive
```

### Build from source

To build the browser tools and CLI yourself, install [MoonBit](https://www.moonbitlang.com/download/) (`moonc` 1.0.0-rc3 or later) and Node.js 20 or later. Run these commands from the repository root.

```sh
moon version --all
npm ci --ignore-scripts
npm run lab
```

The build creates `index.html` for the preview and `_build/lab/index.html` for Rive Lab.

## Quick start

Open [Rive Lab online][lab] or use `_build/lab/index.html` from the toolkit. In the default lake scene (山湖天色), enable **并排对照** (side by side) and click the moon icon below the lake. The MoonBit player and the official player should both switch from `Dawn` to `Night`.

## Usage

### Compare two versions of a submit button

The built-in `@gate` and `@gate-next` buttons look identical. The minimum progress for submitting changed from 75% to 90%.

```sh
node tools/lab.mjs diff @gate @gate-next --runtime official
```

At **75%**, the old button fires `Success` and the new one sends no event. Exit code `1` means the tool found a difference. The three steps in `reduced.trace.steps` reproduce it. Add `--all` to check every artboard.

### Use in MoonBit

Import `"PerfectPan/rive/player"` in `moon.pkg`. Pass the bytes of `examples/radio.riv` from the toolkit to tune the radio to 93 MHz and advance one frame.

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

Your renderer draws `Picture.draws` in order. See [host input](docs/guides/host-input.md) for pointer coordinates and [playback limits](docs/reference/runtime.md) for Rive 7.x support. Embedded scripts do not run.

## Contributing

Run `moon test --target wasm-gc` to check the core with just MoonBit. For the [full test suite](docs/development/verification.md), follow the [contribution guide](CONTRIBUTING.md) and run `npm run verify` with Node.js 26.

## License

rive.mbt is licensed under the [MIT License](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md) for the Rive runtime and Web SDK.

[lab]: https://perfectpan.github.io/rive.mbt/lab/
