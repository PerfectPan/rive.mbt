# Sending host input to the artboard

English | [简体中文](host-input.zh-CN.md)

First import the player as shown in the [MoonBit example](../../README.md#use-in-moonbit). This guide assumes the host centers the whole artboard, preserves its aspect ratio, and leaves margins around it. The goal is for wheel and pointer input to act on the positions the user sees.

## Choose an interactive instance

After loading the file, find the target artboard in `movie.info.boards` and check that the state machine to play has an empty `unsupported` list. Create a player with `movie.play(board=i, machine=j)` and keep that instance for later input. When one file has several preview windows, call `play` once per window.

## Convert positions and deltas

Subtract the canvas top-left position from the event position to get canvas-local coordinates. Use one pixel unit for canvas size, coordinates, and wheel deltas. In browsers, CSS pixels work. When a wheel event uses lines or pages, convert it first using the host's line height or page size.

```mbt check
///|
fn scroll_canvas(
  player : @player.Player,
  board : @player.BoardInfo,
  canvas : (Double, Double),
  point : (Double, Double),
  delta : (Double, Double),
) -> Bool {
  guard board.width > 0 && board.height > 0 else { return false }
  let scale = (canvas.0 / board.width).min(canvas.1 / board.height)
  guard scale.is_finite() && scale > 0 else { return false }
  let x = (point.0 - canvas.0 / 2) / scale + board.width / 2
  let y = (point.1 - canvas.1 / 2) / scale + board.height / 2
  guard x >= 0 && y >= 0 && x <= board.width && y <= board.height else {
    return false
  }
  player.scroll(x, y, -delta.0 / scale, -delta.1 / scale)
}
```

For example, a 500 × 500 artboard on a 1,200 × 1,000 canvas scales by 2 with 100 pixels of margin on each side. Scrolling 100 pixels downward at the canvas center sends position `(250, 250)` and content displacement `(0, -50)` to the artboard. Return `true` to prevent the page's default scroll, and return `false` to hand the event back to the host.

Pointer down, move, and up also use the `x` and `y` computed above. After a drag starts, keep delivering the matching up or cancel event even when the pointer leaves the artboard. On release, the player decides whether it was a drag or a click. The complete browser flow is in [pointer and wheel handling](../../packages/host/preview-logic.mjs).

## Send keys and text

| Topic | Rule |
| --- | --- |
| Focus navigation | After the user enters the artboard, navigate with `focus_next()` or `focus_previous()`. Return `false` means hand navigation back to the page. Call `clear_focus()` when the user leaves the artboard. |
| Virtual list focus | In a [virtual list](../reference/runtime.md#virtual-lists), the target may still be outside the viewport. Keep advancing frame by frame instead of repeatedly sending Tab while waiting for focus bounds. When the user leaves, clear focus even without focus bounds so a later refocus does not inherit it. |
| Event order and text | Forward events in received order. Use `key_input` for press, repeat, and release, and `text_input` for committed text. Send each character once and leave text still being composed by the input method in the host. Pressing A may trigger a shortcut or enter differently cased text, so do not infer text from the key code. See [text input](../reference/runtime.md#text-input) for return values and platform differences. |
| Composition and paste | Browsers may report the same text again after `compositionend`. Merge duplicate notifications only within one commit. When `beforeinput` does not provide pasted content, let the browser write into the input first, then read and clear it in `input`. See [offline preview event handling](../../app/preview/preview-input.mjs). |

## Show results

1. Call `picture()` to redraw immediately. This also shows a new scroll position while paused.
2. Read `take_events()` and hand events that need to be preserved to the host. The next advance clears the previous event batch.
3. While playing, call `advance(dt)` with the actual frame interval, then read the picture. Drag speed, bounce, and snapping depend on these intervals in seconds.

Keyboard events dispatch along the focus path. For semantic actions, take the node key from the current instance and pass it directly to `semantic_action`. Deliver each action once. Other coordinates, key values, and return values are in the [runtime interface](../reference/runtime.md).
