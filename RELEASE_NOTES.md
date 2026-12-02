# Mini Bujo 1.4.3

- 修复 macOS 内置「安装 / 更新到 iPhone」在 `Resolve Package Graph` 阶段因联网拉取仅 macOS 使用的 Sparkle 依赖而长时间卡住的问题；iOS 临时编译源码现在会跳过 Sparkle 远程依赖，解析依赖图无需联网。
- 修复点击「取消」后后台 `xcodebuild` 子进程未真正终止、可能残留并锁死 DerivedData 缓存的问题。

## 下载与更新

已安装 1.1 ~ 1.4.2 的用户可以在菜单栏「Mini Bujo → 检查更新…」中安装本次更新。

首次安装请下载 `MiniBujo-1.4.3-macOS.zip`，解压后移到「应用程序」。同一安装包支持 Apple 芯片和 Intel，要求 macOS 14 或更新版本。

本项目没有付费 Apple 开发者账号，下载版使用 ad-hoc 本地签名，未经 Apple 公证。如被 macOS 拦截，请确认来源后按 README 的「隐私与安全性 → 仍要打开」说明操作。更新包另有 Sparkle 的 Ed25519 签名。
