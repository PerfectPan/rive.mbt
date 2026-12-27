# PerfectPan/rive

English | [简体中文](README.zh-CN.md)

Decode Rive 7.x files in MoonBit. Inspect the records, or advance a state machine and send its draw commands to your renderer. The core uses only the MoonBit standard library and runs on JS, Wasm-GC and Native.

## Add the module

**Local source or ZIP.** Put the module under `rive.mbt/rive/` next to your `app/` directory. In the parent `moon.work`, set `members = ["./app", "./rive.mbt/rive"]`. Add the dependency in `app/moon.mod`, matching the version in [the module manifest](moon.mod).

```text
import {
  "PerfectPan/rive@0.1.0",
}
```

**From Mooncakes.** When the module is [listed in the registry](https://mooncakes.io/user/PerfectPan), run `moon add PerfectPan/rive` in your application instead.

Import only the packages you need in `moon.pkg`.

```text
import {
  "PerfectPan/rive",
  "PerfectPan/rive/player",
}
```

## Inspect a file or play a scene

The first function works on raw records. The second requires a playable state machine on the selected artboard. Both indices start at zero.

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

For animation, keep the player alive. Pass elapsed seconds to `advance`, read events before the next step and draw `picture().draws` in order. Embedded scripts do not run. A successful decode alone does not guarantee playback.

See the [decoder interface](pkg.generated.mbti), [player interface](player/pkg.generated.mbti) and [project guides](https://github.com/PerfectPan/rive.mbt/tree/main/docs). The CLI, browser preview and comparison tools live in the Git repository. [MIT license](LICENSE).
