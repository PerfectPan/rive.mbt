# 把输入送到画板

[English](host-input.md) | 简体中文

每个交互视图保留一个[播放器](../../README.zh-CN.md#在-moonbit-中使用)。绘制和命中测试使用同一套坐标变换。下面的例子把画板完整居中显示。

## 换算位置和位移

用指针位置减去画布左上角坐标。位置、画布尺寸和滚轮位移的单位要一致。按行或按页滚动时先换算成像素。内容的移动方向与滚轮方向相反。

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

把 500 × 500 的画板放到 1,200 × 1,000 的画布上，左右各留 100 像素。在中心向下滚动 100 像素，传入位置 `(250, 250)` 和位移 `(0, -50)`。只有播放器接收手势时才阻止页面滚动。

按下后，即使指针移出画板，也要送达对应的松开或取消事件。参考[浏览器指针处理](../../packages/host/preview-logic.mjs)。

## 同步焦点和文字

- 焦点导航返回 `false` 时把控制权交回页面。虚拟列表行可能需要再推进几帧才有焦点框。离开画板时清除焦点。
- 按顺序转发按键事件。每次编辑只提交一次已确认的文字，输入法组词过程留在宿主。浏览器重复通知的处理见[输入代理](../../app/preview/preview-input.mjs)。
- 暂停时读取 `picture()` 即可重绘。播放时按实际帧间隔推进，保证惯性和吸附的时序。在下一步前[取出事件](../reference/runtime.zh-CN.md#时间与事件)。
