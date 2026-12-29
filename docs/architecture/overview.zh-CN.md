# 从文件到交互画面

[English](overview.md) | 简体中文

`.riv` → `RivFile` → `Movie` → `Player` → `Picture` → Canvas

解码器可以检查无法播放的文件。[播放器](../../rive/player/playback.mbt)负责在 JS、Wasm-GC 和 Native 上求值。[宿主](../../packages/host/runtime.mjs)提供字体、图片、绘制和平台输入。平台策略留在宿主中。

## 播放状态归属

- 播放器之间共享只读定义。资源索引属于文件，组件编号属于单个画板。混用两者可能误改嵌套画板中同编号的另一个对象。
- 每块正在使用的画板都有自己的[场景](../../rive/player/scene.mbt)。重排列表时，焦点、按键、滚动和时钟跟随挂载实例。复用列表位置时不能把这些状态交给另一个项目。
- 直接子画板、列表行和替换画板共用[挂载限额](../../rive/player/nested.mbt)。替换内容构建成功后再切换。替换失败时原视图仍须可用。

## 时间与事件

读取、推进零秒和定位可能产生不同的[可观察结果](../reference/runtime.zh-CN.md#时间与事件)。播放时每个时钟只消费一次经过的时间。父级监听器可能先于发出事件的状态机观察到嵌套事件。缩减或重放记录时须保留每一步的边界。

## 绘制和命中测试共享坐标

渲染、指针派发和无障碍边界使用相同的[布局](../../rive/player/layout.mbt)、变换、遮罩和描边坐标。绘制从后向前，命中优先检查最前方。修改嵌套尺寸或切片时要同时验证画面和输入。

[Canvas 宿主](../../packages/host/canvas.mjs)绘制[图片存储](../../packages/host/images.mjs)异步提供的资源。延迟完成的解码结果归原请求所有，不能覆盖后续图片或释放调用方持有的位图。

## 重放与编译

Lab 的视图由独立的 MoonBit JS 模块 [Rabbita 界面](../../app/lab/ui/)提供，首次构建时从 Mooncakes 获取依赖。[构建脚本](../../tools/build-lab.mjs)将页面结构和对话框渲染到[文档模板](../../app/lab/index.html)，并内联 [Tailwind 主题](../../app/lab/utilities.css)。Tailwind 扫描 MoonBit 视图，工具类名需要在视图中完整写出。预览页用自己的主题编译[共享下拉菜单](../../app/shared/picker.css)。

[浏览器宿主](../../app/lab/app.mjs)管理会话、文件和画布。各个视图独立更新，播放和切换工具时可以保留输入草稿和已选文件。[工作台](../../app/lab/workbench.mjs)在下载前核对素材和模式。[结果预览](../../app/lab/workbench-results.mjs)先绘制到离屏画布，确认请求仍然有效后才显示。

[保存复现页](../../app/lab/reproduction.mjs)时使用同一份初始页面结构和程序。直接复制当前页面可能带入无关的本地文件或草稿。每个复现页自带界面，更新或回退 Lab 版本后仍可打开已有记录。

工作台、命令行和终端共用[会话](../../packages/lab/session.mjs)。切换引擎时在新实例上重放记录前缀。[搜索](../../packages/lab/search.mjs)可以借助静态线索，只有重放时观察到的变化才能作为证据。

离线预览不依赖官方 SDK。显式比较 SDK 时必须先做[预检](../../packages/lab/guard.mjs)。[独立编译](../reference/compiled-modules.zh-CN.md)会拒绝不支持的文件，回退策略由调用方决定。这些边界的检查方法见[验证指南](../development/verification.zh-CN.md)。
