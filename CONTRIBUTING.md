# Contributing to Kazehaya

感谢你对 **Kazehaya** 的关注与贡献！

## 开发环境要求

- **操作系统**：macOS 14.0 (Sonoma) 或更高版本（推荐 macOS 15 Sequoia / macOS 26 Tahoe）
- **编译工具**：Xcode 15.4+ 或 Swift 5.9+ Command Line Tools
- **上游内核**：`yamabiko` 与 `tsubasa`（Generation `300` / `v301.01+`），可通过 `./scripts/download-cores.sh` 或应用内「内核与系统」面板一键下载

## 本地运行与调试

```bash
# 1. 克隆仓库
git clone https://github.com/luka515/Kazehaya.git
cd Kazehaya

# 2. （可选）预下载官方 darwin 内核到 Resources/cores/
./scripts/download-cores.sh

# 3. 使用 SwiftPM 运行单元测试与构建
swift test
swift build

# 4. 直接用 Xcode 打开项目进行 UI 预览和联调
open Package.swift
```

## 提交规范

- **严禁提交真实服务器 IP、端口或 `TSUBASA_PASSWORD`** 到代码、测试或截图中。
- 新增配置项需与上游 `yamabiko` / `tsubasa` 当前 Generation 线缆格式及参数保持一致。
- 涉及权限提升（如 `utun` 网卡创建、`LaunchDaemon`）的改动，请确保可执行文件与配置文件具备严格的 `root:wheel` 属主校验，避免本地提权风险。
