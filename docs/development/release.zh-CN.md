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

## 发布 Pages 演示

浏览器演示与 Mooncakes 和 GitHub Release 分开发布。在仓库目录运行 `gh workflow run ci.yml --ref main -f deploy_pages=true`。只有在 `main` 上手动选择该开关并通过全套测试后才会部署，普通 CI 和 PR 均不会部署。
