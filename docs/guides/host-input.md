# Send input to an artboard

English | [简体中文](host-input.zh-CN.md)

Keep one [player](../../README.md#use-in-moonbit) per interactive view. Use the same transform for drawing and hit testing. This example centers the artboard without cropping it.

## Convert positions and deltas

Subtract the canvas origin from the pointer position. Use the same units for that position, canvas size and wheel deltas. Convert line or page scrolling to pixels first. The wheel moves content in the opposite direction.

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

A 500 × 500 artboard centered on a 1,200 × 1,000 canvas leaves 100 pixels on each side. Scrolling down 100 pixels at the center sends `(250, 250)` and `(0, -50)`. Suppress page scrolling only when the player accepts the gesture.

After a press, send the matching release or cancellation even outside the artboard. See the [browser pointer adapter](../../packages/host/preview-logic.mjs).

## Keep focus and text in sync

- If focus navigation returns `false`, hand control back to the page. A virtual row may need more frames before its bounds appear. Clear focus when leaving the artboard.
- Forward key events in order. Send only committed text, once per edit. Keep unfinished composition in the host and handle duplicate browser notifications as in the [input proxy](../../app/preview/preview-input.mjs).
- While paused, read `picture()` to redraw. During playback, use real frame intervals for inertia and snapping. [Drain events](../reference/runtime.md#time-and-events) before the next step.
