# Kazehaya（風早）

**Unofficial native macOS GUI & menu-bar client for [`tsubasa`](https://github.com/AFK-in-RL/tsubasa) and [`yamabiko`](https://github.com/AFK-in-RL/yamabiko).**

[![Platform](https://img.shields.io/badge/platform-macOS%2014%2B-blue)](https://github.com/luka515/Kazehaya)
[![Swift](https://img.shields.io/badge/Swift-5.9%2B%20%7C%20SwiftUI-orange)](https://swift.org)
[![Protocol](https://img.shields.io/badge/tsubasa-Gen%20300%20(v301.01)-teal)](https://github.com/AFK-in-RL/tsubasa/releases)
[![GUI License](https://img.shields.io/badge/GUI%20License-MIT-green)](LICENSE)

**Kazehaya** 是专为 macOS 打造的原生活动菜单栏（Menu Bar）客户端，面向 [`AFK-in-RL/tsubasa`](https://github.com/AFK-in-RL/tsubasa) 弱网抗丢包 UDP 隧道与 [`AFK-in-RL/yamabiko`](https://github.com/AFK-in-RL/yamabiko) 分流引擎。无需手写 TOML 配置文件，即可在 Mac 上可视化管理前向纠错（FEC）、多路径双向择优、包长黑洞规避与 TCP 流化加速（`-streams`）。

---

## 核心特性 (Features)

- **原生 Swift + SwiftUI 菜单栏体验**：无 WebView 内存开销，常驻状态栏，一键展开实时弱网遥测卡片与主控制台。
- **三档工作模式无缝切换**：
  1. **系统代理模式（免管理员密码）**：拉起用户态 `yamabiko` 本地 SOCKS5 / HTTP-CONNECT 代理并自动接管 macOS 网络设置，退出或异常崩溃后自动还原。
  2. **TUN 全局网卡模式（`utun`）**：接管全机所有应用 IP 流量，支持单次管理员授权或安装 `root:wheel` 隔离的 `LaunchDaemon` 免重复输密码服务。
  3. **UDP 隧道映射模式**：基于 `tsubasa-client` 将单个本地 UDP 端口通过多路径 + FEC 映射至远端（适合作为 WireGuard、游戏或 QUIC 服务的前置抗丢包加速层）。
- **`tsubasa` 专属弱网仪表盘**：直观展示**链路原始丢包率 → FEC 修复后残余丢包率**、并发活跃路径数、以及自动探测规避的**特定包长丢弃区间**。
- **安全与防呆设计**：
  - 节点密码与多跳中继密码（`via`）独立加密保存在 **macOS 钥匙串（Keychain）**，不落盘明文列表。
  - 支持端口段（如 `15300-15307`）与 IPv6 的 `tsubasa://` 链接解析、分享与远程订阅更新。
  - 内置**官方内核一键下载器（自动校验 `SHA256SUMS`）**与**一键修复系统网络**急救开关。
  - 自动规避上游 Generation `300` 中实验性 `-cc` 调速器在稀疏流量下的假死已知问题。

---

## 安装与首次打开必读 (macOS Gatekeeper 说明)

由于本项目为个人非商业免费项目，未购买 $99/年 Apple Developer 证书进行苹果公证（Notarization），安装包采用 macOS 原生 **Ad-hoc 本地签名**构建。

从 [GitHub Releases](https://github.com/luka515/Kazehaya/releases) 下载 `.dmg` 或 `.zip` 并将 **`Kazehaya.app`** 拖入 `/Applications`（应用程序）文件夹后，首次启动若系统拦截提示**“无法验证开发者”**或**“Kazehaya 已损坏，无法打开”**，请打开「终端 (Terminal)」执行以下一行命令移除浏览器下载附加的隔离属性：

```bash
xattr -dr com.apple.quarantine "/Applications/Kazehaya.app"
```

执行后即可正常打开。首次进入「主控制台 → 内核与系统」，点击 **「一键下载官方最新内核（自动校验 SHA-256）」** 即可自动完成环境配置（若你下载的是已内置内核的 Release 包则可直接使用）。

---

## 协议代际兼容性与服务端快速启动

当前版本适配上游线缆协议代际：**Generation `300`**（兼容服务端 `tsubasa` `v301.01`、`v300.04`–`v300.07` 及 `v1.0.0-rc.3`）。

在你的远端 Linux 服务器上（以 `root` 运行 `tsubasa-tun` 作为服务端出口）：

```bash
TSUBASA_PASSWORD='your-long-random-secret' \
  tsubasa-tun -mode server \
  -listen :15300-15307 \
  -tun-addr 10.9.0.1/24 \
  -gateway -fec -obfs -streams
```

随后在 Mac 端 **Kazehaya** 中新建节点，填入服务器地址、端口段 `15300-15307` 与相同密码，打开顶部开关即可连接。

---

## 从源码构建 (Build from Source)

环境要求：**macOS 14.0+**，**Xcode 15.4+** 或 Swift 5.9+ Command Line Tools（无需付费 Apple 开发者账号）。

```bash
# 1. 克隆仓库
git clone https://github.com/luka515/Kazehaya.git
cd Kazehaya

# 2. 运行单元测试
swift test

# 3. （可选）预下载并校验上游 yamabiko / tsubasa 官方 darwin 内核以供内置打包
chmod +x scripts/download-cores.sh scripts/package-macos.sh
./scripts/download-cores.sh

# 4. 编译 Release 版并生成完成 Ad-hoc 签名的 Kazehaya.app、ZIP 与 DMG（输出至 dist/ 目录）
./scripts/package-macos.sh --version 0.1.0
```

如果你希望使用 Xcode 进行界面预览与断点调试，直接在仓库根目录运行：

```bash
open Package.swift
```

---

## 仓库目录结构

```text
Kazehaya/
├── .github/workflows/       # GitHub Actions 自动测试 (ci.yml) 与自动发版打包 (release.yml)
├── Resources/               # Info.plist (LSUIElement 菜单栏配置) 与签名配置
├── Sources/Kazehaya/
│   ├── App/                 # 应用入口、MenuBarExtra 与退出自动清理代理生命周期
│   ├── Models/              # 节点配置、tsubasa:// 端口段解析器、分流模型与遥测指标
│   ├── Services/            # Keychain 钥匙串、TOML 生成器、进程/提权管理、控制 API 与内核下载校验
│   ├── ViewModels/          # 全局状态协调器与崩溃代理自愈逻辑
│   └── Views/               # 菜单栏快捷弹窗、弱网遥测卡片与五大主控制台页面
├── Tests/KazehayaTests/     # URI 解析、TOML 转义与日志遥测提取单元测试
└── scripts/                 # 官方内核 SHA-256 校验下载脚本与 Ad-hoc 签名打包脚本
```

---

## 安全边界与许可证声明 (Security & License)

1. **密码学审计提示**：同步上游 [`tsubasa`](https://github.com/AFK-in-RL/tsubasa) 声明——底层虽使用 Go 标准库及 `golang.org/x/crypto` 的 `Argon2id`、`X25519`、`ML-KEM-768` 与 `AES-256-GCM`，但其握手协议尚未经过外部第三方独立密码学审计。
2. **许可证说明**：
   - 本仓库内的 **Kazehaya 纯 Swift/SwiftUI 界面源码与构建脚本** 采用 [MIT License](LICENSE) 授权。
   - 上游核心程序 **[`tsubasa`](https://github.com/AFK-in-RL/tsubasa)** 与 **[`yamabiko`](https://github.com/AFK-in-RL/yamabiko)** 采用 **[PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0/)** 授权——**仅供个人学习、科研、实验及非商业用途免费使用**；任何捆绑上游核心的分发包均受该非商用条款约束（详见 [`NOTICE`](NOTICE)）。
