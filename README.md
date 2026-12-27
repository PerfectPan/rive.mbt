# rive.mbt

English | [简体中文](README.zh-CN.md)

**rive.mbt** is a toolkit for playing and debugging interactive Rive animations (`.riv`).

In Rive Lab, open a file in your browser and record a click or drag. Replay the same actions in the MoonBit player and the official Rive Web SDK to compare the results side by side.

[Download the toolkit (ZIP)](https://github.com/PerfectPan/rive.mbt/releases/download/v0.1.2/rive.mbt-0.1.2.zip) · [MoonBit package](https://mooncakes.io/docs/PerfectPan/rive) · [All guides](docs/README.md)

## Try it in your browser

Unzip the toolkit and open `_build/lab/index.html`. In the lake scene, turn on **并排对照** (side by side), then click the moon icon. Both scenes should switch from dawn to night.

![Rive Lab showing the lake scene, recorded clicks and the paths between Dawn, Day and Night](docs/reference/lab.webp)

## What can you do with a Rive file?

| Task | How |
| --- | --- |
| Preview an animation | Drop a file into `index.html` to scrub the timeline and inspect bones. Files stay local. |
| Share a reproduction | [Rive Lab](docs/guides/runtime-lab.md) can save the animation and your actions in a single HTML file that a teammate can open and replay. |
| Compare two versions | [Find a sequence of actions](docs/guides/compare-assets.md) that triggers an event in one version but not the other. |
| Check an SDK upgrade | Run the [same file on two SDK versions](docs/guides/sdk-upgrade.md) to locate changes in click targets or layout. |
| Embed a control on a web page | [Compile supported vector controls](docs/reference/compiled-modules.md) into a JavaScript module or an HTML page that runs without the Rive SDK. |
| Automate a check | [Record an expected result](docs/reference/interaction-records.md) and verify it on every replay. |
| Inspect a file in MoonBit | [Read the animation data](rive/README.md), drive state machines, or [render a frame in the terminal](docs/guides/terminal-binding.md). |

## Build from source

Install [MoonBit](https://www.moonbitlang.com/download/) with `moonc` 1.0.0-rc3 or newer and Node.js 20 or later, then build the preview and Rive Lab from the repository root.

```sh
moon version --all
npm ci --ignore-scripts
npm run lab
```

To check the core with just the MoonBit toolchain, run `moon test --target wasm-gc`. For the [full test suite](docs/development/verification.md), follow the [development setup](CONTRIBUTING.md#development-setup) and run `npm run verify` with Node.js 26.

### Compare two versions of a submit button

`@gate` and `@gate-next` are two versions of the same submit button. They look identical, but the minimum progress for submission changed from 75% to 90%.

```sh
node tools/lab.mjs diff @gate @gate-next --runtime official
```

At **75%**, the old button fires `Success` and the new one sends no event. Exit code `1` means the tool found a difference. The three steps in `reduced.trace.steps` reproduce it. Add `--all` to check every artboard.

## Use in MoonBit

Run `moon add PerfectPan/rive` and import `"PerfectPan/rive/player"` in `moon.pkg`. This example tunes the radio in `examples/radio.riv` to 93 MHz and advances one frame.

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

[Contributing](CONTRIBUTING.md) · [MIT license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
