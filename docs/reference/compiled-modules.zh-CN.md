# 编译独立控件

[English](compiled-modules.md) | 简体中文

固定的矢量控件可以用预编译（AOT）方式交付。产物播放一个画板的一种模式，运行时无需 Rive SDK 或原文件。素材或模式变化后需要重新编译。

## 生成和使用

完成[构建](../../README.zh-CN.md#从源码构建)后，按需选择输出格式。编译器只创建新文件。

```sh
node tools/compile.mjs examples/signal.riv --machine 0 -o _build/switch.mjs
node tools/compile.mjs examples/signal.riv --html -o _build/switch.html
```

演示时直接打开 `switch.html`。要嵌入自己的页面，请把下面的 HTML 和 `switch.mjs` 放在同一目录，通过 HTTP 访问。示例绘制一帧。

```html
<canvas width="960" height="600"></canvas>
<script type="module">
  import { createPlayer } from "./switch.mjs";
  const player = createPlayer();
  try {
    player.advance(1 / 60);
    player.draw(document.querySelector("canvas").getContext("2d"));
  } finally {
    player.dispose();
  }
</script>
```

连续播放时保留播放器，每帧把经过的秒数传给 `advance`，重绘时调用 `draw`。按画板坐标传入[指针位置](../guides/host-input.zh-CN.md)。释放播放器前先取消回调。详见[播放器接口](../../packages/aot/player.mjs)和[交互页面](../../packages/aot/page.mjs)。

## 支持范围

编译器检查**整个文件**，包括未选中的画板。选择参数见 `node tools/compile.mjs --help`。超过 1 MiB 的文件、文字、图片、脚本、通用数据绑定和布局不在支持范围内。遇到拒绝时请保留原件，改用[完整播放器](runtime.zh-CN.md)验证。

具体限制见[记录检查](../../rive/aot/lower.mbt)和[编译检查](../../packages/aot/plan.mjs)。编译成功后仍需验证交互。

对于点击区域固定的控件，指针点击和语义点按可以共用一次数值输入或触发器写入。在同一播放器上调用 `semanticNodes()` 和 `semanticAction(key, "tap")`。即使没有枚举绑定，控件也可能提供这两个方法。详见[输入控件示例](../../test/aot-tabs.test.mjs)。

### 点击触发的命名事件

对于支持组点击的控件，主键按下和松开都要落在子形状填充区域的并集内。跨子形状也只触发一次。移到外部松开或取消时不会触发。请在下一次输入或推进替换事件批次前读取 `current().events`。详见[事件示例](../../test/aot-click.test.mjs)。

## 如何评估体积收益

运行 `node tools/measure-aot.mjs`。把全部生成模块的体积与原素材加**一次**共享 SDK 下载的体积比较。如果客户端已有 SDK 缓存，只需与原素材比较。
