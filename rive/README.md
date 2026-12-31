# PerfectPan/rive

English | [简体中文](README.zh-CN.md)

**PerfectPan/rive** is the MoonBit runtime in the [rive.mbt toolchain](https://github.com/PerfectPan/rive.mbt). It decodes Rive 7.x files (`.riv`), plays timelines and runs state machines. You supply elapsed time and user input, and the runtime returns drawing commands for each frame.

The runtime supports JS, Wasm-GC and Native and depends only on the MoonBit standard library. [Download the full toolchain](https://github.com/PerfectPan/rive.mbt/releases/download/v0.1.12/rive.mbt-0.1.12.zip) for Rive Lab, the CLI and the compiler for standalone controls.

## Installation

### From Mooncakes

Run this in your application module to install from [Mooncakes](https://mooncakes.io/docs/PerfectPan/rive).

```sh
moon add PerfectPan/rive
```

### Use a local copy

Place `rive.mbt/` alongside your `app/` directory, with the module in `rive.mbt/rive/`. Set `members = ["./app", "./rive.mbt/rive"]` in the parent `moon.work`. Declare the dependency in `app/moon.mod` using the version in the [module manifest](moon.mod).

```text
import {
  "PerfectPan/rive@0.1.12",
}
```

## Quick start

In `moon.pkg`, import the packages used in the example.

```text
import {
  "PerfectPan/rive",
  "PerfectPan/rive/player",
}
```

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

Public interfaces are documented in the [decoder API](https://mooncakes.io/docs/PerfectPan/rive), [player API](https://mooncakes.io/docs/PerfectPan/rive/player) and [terminal API](https://mooncakes.io/docs/PerfectPan/rive/tui). More workflows are in the [guides](https://github.com/PerfectPan/rive.mbt/tree/main/docs).

## Contributing

See [CONTRIBUTING.md](https://github.com/PerfectPan/rive.mbt/blob/main/CONTRIBUTING.md) for development setup, required checks and how to submit a change.

## License

PerfectPan/rive is licensed under the [MIT License](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md) for the licenses of included third-party components.
