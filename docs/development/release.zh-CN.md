# 发布 MoonBit 模块

[English](release.md) | 简体中文

[PerfectPan/rive](../../rive/README.zh-CN.md) 是发布到 Mooncakes 的模块。[私有 npm 项目](../../package.json)负责构建命令行和网页工具。安装模块后得到的是 MoonBit 源码，浏览器和 Node.js 应用需单独获取。

## 检查候选包

1. 在 [rive/moon.mod](../../rive/moon.mod) 设置模块版本。同步更新[包内 README](../../rive/README.zh-CN.md) 的依赖示例和[消费方检查](../../tools/check-consumer.mjs)中的版本，审阅生成的接口差异。发布主版本时说明不兼容变化和迁移方法。
2. 运行[必需检查](../../CONTRIBUTING.md#required-checks)。在发布提交的干净检出中，从模块目录检查打包内容。

```sh
moon -C rive package --list
moon -C rive package
```

以命令打印的 ZIP 路径为准。包内应有模块清单、中英文 README、许可证和第三方声明。解压到新工作区，在独立应用中运行[模块示例](../../rive/README.zh-CN.md)。不要打入生成的预览、本机配置或上游素材。

## 向 Mooncakes 预检

确认当前账号并核对[已公开的模块](https://mooncakes.io/user/PerfectPan)。需要登录时按 [MoonBit 账号说明](https://docs.moonbitlang.com/en/stable/toolchain/moon/package-manage-tour.html)操作。注册表预检会联系服务器，不会创建发布版本。

```sh
moon whoami
moon -C rive publish --dry-run
```

本地打包可能成功，但注册表仍会拒绝特定主版本号。预检被拒时停止发布。可以另行确认受支持的版本并重新打包验证，或把已验证的 ZIP 和本地工作区说明附到 GitHub Release。GitHub 下载包不能通过 `moon add` 安装。

## 发布与复核

获准发布且预检成功后，在同一提交运行 `moon -C rive publish`。如果未收到响应，先查注册表再决定是否重试。核对发布版本，并在源码工作区以外的新项目中验证安装。

```sh
moon view PerfectPan/rive --versions
moon add PerfectPan/rive
```

在[发布说明](https://github.com/PerfectPan/rive.mbt/releases)中列出已验证的提交和各产物版本。如需离线演示，运行 `npm run lab`，把 `index.html` 和 `_build/lab/` 连同许可声明单独分发。上传前离线验证页面。

## 发布 Pages 站点

站点与 Mooncakes 和 GitHub Release 分开发布。构建输出在 `_build/site`。站点在 `/rive.mbt/` 提供展示主页，在 `/rive.mbt/lab/` 提供未改动的 Rive Lab 构建副本，在 `/rive.mbt/preview/` 提供离线预览页。构建只把获准的 Lab 产物复制到 `_build/site`。CI 会在上传前加入 MoonBit 核心许可证。

### 本地构建与预览

完成[开发环境配置](../../CONTRIBUTING.md#development-setup)后，在仓库根目录运行：

```sh
npm run site
npm run check:site
python3 -m http.server 8000 --bind 127.0.0.1 --directory _build/site
```

`npm run site` 构建原始预览页、Rive Lab、MoonBit 展示场景和站点输出。`npm run check:site` 检查构建目录。请通过 HTTP 打开 `http://127.0.0.1:8000/`，直接从磁盘打开 `_build/site/index.html` 时 ES 模块不会加载。本地路由为 `/`、`/lab/` 和 `/preview/`。在 GitHub Pages 上，相同的相对地址会落在 `/rive.mbt/` 下。

### 发布内容

`_build/site` 包含：

- `index.html`，展示主页，以及带哈希的 `showcase/app-<hash>.js` 入口和按需加载的 `showcase/chunks/` 分块。
- `lab/`，只包含获准的构建产物：`index.html`、`pulse-replay.html`、`pulse.json`、`pulse.riv`、`sky.html`、`sky.mjs` 和 `sky.riv`。
- `preview/index.html`，来自根目录 `index.html` 的未改动离线预览页。
- `aot/sky.mjs` 和 `aot/sky.html`，编译后的独立控件。
- `data/evidence.json`，页面内嵌的对照、回放和 AOT 证据。
- `licenses/LICENSE` 和 `licenses/THIRD_PARTY_NOTICES.md`。CI 会在上传前加入 `licenses/moonbitlang-core/`。

### Rive 状态与三维舞台

实时窗口用 rive.mbt 运行时播放 `sky.riv` 示例。页面读取运行时返回的 `mode` 枚举值，并用它驱动独立的纸雕山湖舞台。该舞台由 MoonBit 场景计算，用 WebGL2 渲染，并提供 Canvas2D 纸雕降级和内置 SVG 海报。它不是 Rive 原生 3D。`.riv` 只提供动画和状态，几何、镜头、光照与过渡来自 `rive/internal/showcase` 和场景宿主。开启减少动效时，自动镜头和水体运动会停止，状态切换仍会更新舞台。离线预览页、Lab 文件和工具包下载仍是独立产物；展示页不会内嵌或改写它们。

### 站点冒烟检查

启动上面的本地服务，并分别检查电脑浏览器和手机宽度浏览器或设备：

1. 打开 `http://127.0.0.1:8000/`，确认纸雕山湖舞台、`sky.riv` 窗口、导航链接和安装区可见且互不遮挡。
2. 在 Rive 状态按钮中选择「夜」（`Night`）。`sky.riv` 窗口切换状态，状态文字显示「夜」，独立山湖舞台随之变化。
3. 打开 `http://127.0.0.1:8000/?scene=canvas`。页面提示正在使用二维纸雕渲染，切换「夜」仍会更新舞台。
4. 滚动到收音机示例，把频率滑杆从 `93.0 MHz` 移到其他值。读数、指针和旋钮随之变化，不播放音频。
5. 在手机宽度视图中打开 `/lab/` 中的 Rive Lab，检查精选样本、播放控件和工具区。展开**更多样本**，选择**山湖天色**并点击 **Night**。切换到 **AOT** 后，确认夜景和操作记录都保留。
6. 打开 `/preview/` 中的离线预览页，展开**经典示例**并选择**调频电台**。若要在此检查夜景，点击**打开 .riv**，选择工具包中的 `_build/lab/sky.riv`，再在语义操作中选择 **Night**。

在 GitHub Pages 上，从仓库目录运行 `gh workflow run ci.yml --ref main -f deploy_pages=true`。只有在 `main` 上手动选择该开关并通过全套测试后才会部署，普通 CI 和 PR 均不会部署。
