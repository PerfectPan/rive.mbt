# 检查 SDK 升级

[English](sdk-upgrade.md) | 简体中文

固定素材、画板、播放模式和时间步。两边都使用官方 Web SDK。要比较两个文件，请看[素材对照指南](compare-assets.zh-CN.md)。

## 先做同版对照

[构建完成](../../README.zh-CN.md#试一次交互回归检查)后，先让已安装的 SDK 与自身比较。省略 `--candidate` 时默认使用已安装版本。这个例子的末帧对照应返回 `equal`。

```sh
node tools/upgrade.mjs layout examples/signal.riv --base node_modules/@rive-app/canvas-advanced
```

## 比较两个版本

准备两份可信且已解压的 `@rive-app/canvas-advanced` 包目录。工具会在本地运行其中的 JavaScript 和 Wasm，禁用 CDN 下载。含脚本、着色器或不支持记录的文件会在进入 SDK 前被[预检](../../packages/lab/guard.mjs)拦截。

把下面的路径换成实际路径，旧版放在左侧。

```sh
node tools/upgrade.mjs pointer app.riv --base ./old/package --candidate ./new/package --save _build/pointer.json
node tools/upgrade.mjs layout app.riv --base ./old/package --candidate ./new/package --board 0 --steps 0
```

- **指针检查**在每个采样点分别与无指针操作的序列比较输入和事件。两边都没有响应时无法下结论。要重放已保存的差异，把 `--save` 换成 `--replay`，使用同一份素材。
- **布局检查**比较 Canvas 末帧，再逐项把内存副本中的非零偏移量归零。差异变小能帮助定位可疑属性，正确位置仍需人工确认。把 `nextOffset` 传给 `--offset` 可继续检查。

退出码 0 表示采样范围内相同，1 表示发现差异，2 表示检查失败或证据不足。决定是否升级前先看 `status` 和 `reason`。检查上限见 `node tools/upgrade.mjs --help`。
