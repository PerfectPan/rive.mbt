# PerfectPan/rive

English | [简体中文](README.zh-CN.md)

**PerfectPan/rive** is a MoonBit library for reading and playing interactive Rive animations (`.riv`). It handles animation timing, state machines and user input. Your renderer draws the resulting frames.

The library runs on JS, Wasm-GC and Native and depends only on the MoonBit standard library. For the browser workbench and command-line comparison tools, [download the full toolkit](https://github.com/PerfectPan/rive.mbt/releases/download/v0.1.1/rive.mbt-0.1.1.zip).

## Install

Run this in your application module to install from [Mooncakes](https://mooncakes.io/docs/PerfectPan/rive).

```sh
moon add PerfectPan/rive
```

In `moon.pkg`, import the packages used in the example.

```text
import {
  "PerfectPan/rive",
  "PerfectPan/rive/player",
}
```

## Inspect a file or get the first frame

Pass the bytes of a Rive 7.x file to `describe_riv` for its version and object count. To get a frame, choose an artboard and state machine by index. Both indices start at zero.

```mbt check
///|
fn describe_riv(data : Bytes) -> String raise {
  @rive.decode(data).summary()
}

///|
fn first_frame(data : Bytes, board : Int32, machine : Int32) -> @player.Picture raise {
  let movie = @player.load(data)
  let player = movie.play(board~, machine~)
  player.advance(0.0)
  player.picture()
}
```

For playback, keep the player between frames. Pass elapsed seconds to `advance`, read events before the next step, and draw `picture().draws` in order. Some files can be decoded but cannot play. Embedded scripts do not run.

## Use a local copy

Place `rive.mbt/` alongside your `app/` directory, with the module in `rive.mbt/rive/`. Set `members = ["./app", "./rive.mbt/rive"]` in the parent `moon.work`. Declare the dependency in `app/moon.mod` using the version in the [module manifest](moon.mod).

```text
import {
  "PerfectPan/rive@0.1.1",
}
```

[Decoder API](https://mooncakes.io/docs/PerfectPan/rive) · [Player API](https://mooncakes.io/docs/PerfectPan/rive/player) · [Terminal API](https://mooncakes.io/docs/PerfectPan/rive/tui) · [Guides](https://github.com/PerfectPan/rive.mbt/tree/main/docs) · [MIT license](LICENSE)
