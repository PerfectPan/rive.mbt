# 把宿主输入送到画板

[English](host-input.md) | 简体中文

先按 [MoonBit 接入示例](../../README.zh-CN.md#在-moonbit-中使用)导入播放器。这里假设宿主居中显示整个画板，保持宽高比，画板以外留白。目标是让滚轮和指针都作用在用户看到的位置。

## 选定交互实例

载入文件后，在 `movie.info.boards` 中找到目标画板，检查要播放的状态机的 `unsupported` 是否为空。用 `movie.play(board=i, machine=j)` 创建播放器，保留这个实例处理后续输入。若同一个文件有多个预览窗口，各自调用一次 `play`。

## 换算位置和位移

从事件位置中减去画布左上角的位置，得到画布内坐标。把画布尺寸、坐标和滚轮增量统一为同一种像素单位。在浏览器中可以使用 CSS 像素。若滚轮事件以行或页为单位，先按宿主的行高或页面尺寸换算。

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

例如，500 × 500 的画板放在 1,200 × 1,000 的画布中，缩放倍数是 2，左右各留 100 像素。在画布中心向下滚动 100 像素，画板收到的位置是 `(250, 250)`，内容位移是 `(0, -50)`。返回 `true` 时阻止页面的默认滚动，返回 `false` 时交回宿主。

指针按下、移动和抬起也使用上面的 `x` 和 `y`。开始拖动后，即使指针移到画板外，仍要送达对应的抬起或取消事件。松开时由播放器判断这是拖动还是点击。浏览器中的完整流程见[指针与滚轮处理](../../packages/host/preview-logic.mjs)。

## 发送按键和文字

| 主题 | 规则 |
| --- | --- |
| 焦点导航 | 用户进入画板后，用 `focus_next()` 或 `focus_previous()` 导航。返回 `false` 时，把导航交回页面。用户离开画板时调用 `clear_focus()`。 |
| 虚拟列表焦点 | 在[虚拟列表](../reference/runtime.zh-CN.md#虚拟列表)中，目标可能还在视口外。此时继续按帧推进，避免为等待焦点框重复发送 Tab。用户离开时，即便没有焦点框也要清除焦点，以免稍后重新聚焦。 |
| 事件顺序和文字 | 按收到的顺序转发事件。按下、重复和抬起用 `key_input`，已提交的文字用 `text_input`。同一个字符只发送一次，输入法仍在组合的文字留在宿主。按下 A 可能触发快捷键，也可能输入大小写不同的字符，不能直接从按键编号推断文字。具体返回值和平台差异见[文字输入](../reference/runtime.zh-CN.md#文字输入)。 |
| 组合和粘贴 | 浏览器可能在 `compositionend` 之后再次报告同一段文字。只合并同一次提交中的重复通知。粘贴时如果 `beforeinput` 没有提供内容，让浏览器先写入输入框，在 `input` 中读出文字并清空。可参考[离线预览的事件处理](../../app/preview/preview-input.mjs)。 |

## 显示处理结果

1. 调用 `picture()` 可以立即重绘。暂停时也可以这样显示新的滚动位置。
2. 读取 `take_events()`，把需要保留的事件交给宿主。下一次推进会清空上一轮事件。
3. 播放期间按实际帧间隔调用 `advance(dt)`，再读取画面。拖动速度、回弹和吸附取决于这些以秒为单位的间隔。

键盘事件按焦点路径分发。使用语义操作时，从当前实例取得节点键，直接传给 `semantic_action`。同一次操作只投递一次。其他坐标、键值和返回值见[运行时接口](../reference/runtime.zh-CN.md)。
