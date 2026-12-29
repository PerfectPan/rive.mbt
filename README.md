# rive.mbt

English | [简体中文](README.zh-CN.md)

**rive.mbt** is a MoonBit runtime and toolchain for interactive Rive animations.

[Interactive demo](https://perfectpan.github.io/rive.mbt/) · [Rive Lab][lab] · [Download the 0.1.3 toolkit (ZIP)](https://github.com/PerfectPan/rive.mbt/releases/download/v0.1.3/rive.mbt-0.1.3.zip) · [MoonBit package](https://mooncakes.io/docs/PerfectPan/rive) · [Documentation](docs/README.md)

## Features

- **Compile controls ahead of time (AOT).** Turn a [supported vector control](docs/reference/compiled-modules.md) into a standalone JavaScript module that responds to input without the original `.riv` file or the Rive SDK. [Try the day/night switch][sky].
- **Record and replay interactions.** Capture clicks, input changes and timing in [Rive Lab](docs/guides/runtime-lab.md). Share a [single HTML file][replay] to compare MoonBit and the official Rive Web SDK side by side, step by step.
- **Compare two versions of an asset.** [Find a short sequence of inputs](docs/guides/compare-assets.md) that makes two `.riv` files behave differently. In the [submit button example](#compare-two-versions-of-a-submit-button), only the old button fires `Success` at 75% progress.
- **Turn recordings into regression tests.** Use the [CLI](docs/reference/interaction-records.md) to find inputs that trigger an event and check events and bound values on replay. Vary transition thresholds to see which changes your tests miss.
- **Check an SDK upgrade.** Run the same asset with [two versions of the Web SDK](docs/guides/sdk-upgrade.md) to spot missed clicks and layout shifts.
- **Inspect animations offline.** Scrub timelines, inspect bones and edit bound values in the [preview](https://perfectpan.github.io/rive.mbt/preview/). Your files stay on your machine.
- **Embed the MoonBit runtime.** [Play timelines and drive state machines](rive/README.md) on JS, Wasm-GC or Native. Draw frames with your own renderer or [interact with a control in the terminal](docs/guides/terminal-binding.md).

## Installation

### Browser tools and CLI

Drop a `.riv` file into the [online preview](https://perfectpan.github.io/rive.mbt/preview/). The 0.1.3 ZIP contains the earlier Lab and preview; build from source below for the current workbench, featured samples and offline tools. See [Quick start](#quick-start) for Rive Lab.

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

Open [Rive Lab online][lab], or build from source and open `_build/lab/index.html`. With the default `极光观测站` sample, choose **静态编译 → 编译当前控件** to see the module size and compile time. Download **.mjs** for your app or open the downloaded **.html** and select `爆发`.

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
[sky]: https://perfectpan.github.io/rive.mbt/aot/sky.html
[replay]: https://perfectpan.github.io/rive.mbt/lab/pulse-replay.html
