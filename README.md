# rive.mbt

English | [简体中文](README.zh-CN.md)

Test how a Rive 7.x `.riv` file responds to input. Compare two versions on the same Web SDK, save the steps that expose a change, or use the [MoonBit module](rive/README.md) to drive your own renderer.

## Try a regression check

To build from source, install [MoonBit](https://www.moonbitlang.com/download/) and Node.js 20 or later. The [project checks](CONTRIBUTING.md#development-setup) use Node.js 26. Run these commands from the repository root.

```sh
npm ci --ignore-scripts
npm run build
node tools/lab.mjs diff @gate @gate-next --runtime official
```

**Expect exit code 1.** Both controls load. At 75% progress, submitting fires `Success` in the first version and no event in the second. Look at `reduced.trace.steps` in the JSON for the three operations that reproduce it.

To check your own files, follow [Compare two assets](docs/guides/compare-assets.md). Add `--all` to include other artboards. A clean result only applies to the selections and inputs tested.

## Preview locally

If your download includes the pages, skip the build. Open `index.html` and drop in a local file up to 16 MiB. The preview works offline, skips embedded scripts and never downloads missing fonts or images. For side-by-side playback and shareable recordings, run `npm run lab` and open [Rive Lab](docs/guides/runtime-lab.md) at `_build/lab/index.html`.

![Koi with the bone overlay enabled](docs/reference/koi.webp)

## Use in MoonBit

[Set up the module](rive/README.md) and import `"PerfectPan/rive/player"`. Given the bytes of `examples/radio.riv`, this sets the frequency to 93 MHz and advances one frame.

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

Your renderer draws `Picture.draws` in order. See [host input](docs/guides/host-input.md) for coordinate conversion and the [runtime guide](docs/reference/runtime.md) for playback limits.

## More tasks

[CLI and recordings](docs/reference/interaction-records.md) · [SDK upgrades](docs/guides/sdk-upgrade.md) · [Standalone controls](docs/reference/compiled-modules.md) · [Terminal](docs/guides/terminal-binding.md)

[Documentation](docs/README.md) · [Contributing](CONTRIBUTING.md) · [MIT license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
