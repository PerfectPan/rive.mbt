# rive.mbt

English | [简体中文](README.zh-CN.md)

A MoonBit decoder and runtime player for Rive 7.x files. Decode a 7.x `.riv`
buffer, inspect its animations, and sample tracks or drive a player for a custom
renderer. The core uses only the MoonBit standard library.

## Use as a module

Add this module to your workspace or dependency set, import `"PerfectPan/rive"`
in `moon.pkg`, then call the public decoder. The example raises
`@rive.DecodeError` on invalid input.

```mbt
///|
fn describe_riv(data : Bytes) -> String raise {
  let file = @rive.decode(data)
  file.summary()
}
```

The root package provides `@rive.decode`, clip and track sampling, and property
lookup. The `PerfectPan/rive/player` package adds playback, state machines,
input and frame snapshots.

See the [project documentation](https://github.com/PerfectPan/rive.mbt) for the
full public API. Licensed under the MIT License.
