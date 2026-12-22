import Foundation

public enum TunnelMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case systemProxy = "system_proxy"
    case tunGlobal = "tun_global"
    case udpPortForward = "udp_port_forward"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .systemProxy:
            return "系统代理"
        case .tunGlobal:
            return "TUN 网卡"
        case .udpPortForward:
            return "UDP 隧道"
        }
    }

    public var subtitle: String {
        switch self {
        case .systemProxy:
            return "免管理员密码 · 本地 SOCKS5/HTTP 代理 + 智能分流"
        case .tunGlobal:
            return "需管理员授权 · 创建 utun 虚拟网卡接管全机所有流量"
        case .udpPortForward:
            return "免管理员密码 · 单端口多路径 FEC 映射 (WireGuard/游戏前置)"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .systemProxy:
            return "network"
        case .tunGlobal:
            return "shield.lefthalf.filled"
        case .udpPortForward:
            return "arrow.left.arrow.right.circle"
        }
    }

    public var requiresRoot: Bool {
        self == .tunGlobal
    }
}

public enum TUNBackend: String, Codable, CaseIterable, Identifiable, Sendable {
    case yamabiko = "yamabiko"
    case tsubasaTun = "tsubasa_tun"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .yamabiko:
            return "yamabiko (推荐 · 支持 TCP-as-Streams 与智能分流)"
        case .tsubasaTun:
            return "tsubasa-tun (纯三层原始 IP 包隧道)"
        }
    }
}
