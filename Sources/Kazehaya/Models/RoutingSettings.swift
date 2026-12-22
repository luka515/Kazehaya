import Foundation

public enum DomesticCountry: String, Codable, CaseIterable, Identifiable, Sendable {
    case cn = "cn"
    case jp = "jp"
    case kr = "kr"
    case sg = "sg"
    case us = "us"
    case de = "de"
    case none = "none"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cn: return "中国大陆直连 (CN)"
        case .jp: return "日本本土直连 (JP)"
        case .kr: return "韩国本土直连 (KR)"
        case .sg: return "新加坡本土直连 (SG)"
        case .us: return "美国本土直连 (US)"
        case .de: return "德国本土直连 (DE)"
        case .none: return "全局走隧道 (不按国家绕行)"
        }
    }
}

public enum RuleType: String, Codable, CaseIterable, Identifiable, Sendable {
    case suffix = "suffix"
    case domain = "domain"
    case keyword = "keyword"
    case cidr = "cidr"
    case list = "list"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .suffix: return "域名后缀 (suffix)"
        case .domain: return "完整域名 (domain)"
        case .keyword: return "域名关键字 (keyword)"
        case .cidr: return "IP 网段 (cidr)"
        case .list: return "规则列表文件/URL (list)"
        }
    }

    public var placeholder: String {
        switch self {
        case .suffix: return "例如 apple.com"
        case .domain: return "例如 api.github.com"
        case .keyword: return "例如 tracker"
        case .cidr: return "例如 192.168.10.0/24"
        case .list: return "例如 https://lists.example.org/ads.txt"
        }
    }
}

public enum RuleAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case direct = "direct"
    case proxy = "proxy"
    case block = "block"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .direct: return "直连 (Direct)"
        case .proxy: return "走隧道 (Proxy)"
        case .block: return "拦截 (Block)"
        }
    }
}

public struct RouteRule: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var type: RuleType
    public var pattern: String
    public var action: RuleAction
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        type: RuleType = .suffix,
        pattern: String,
        action: RuleAction = .direct,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.type = type
        self.pattern = pattern
        self.action = action
        self.isEnabled = isEnabled
    }

    public var tomlRuleString: String {
        "\(type.rawValue),\(pattern.trimmingCharacters(in: .whitespacesAndNewlines)),\(action.rawValue)"
    }
}

public struct RoutingSettings: Codable, Equatable, Sendable {
    public var domesticCountry: DomesticCountry
    public var ipv6ThroughTunnel: Bool
    public var domesticDoHResolver: String
    public var rules: [RouteRule]

    public init(
        domesticCountry: DomesticCountry = .cn,
        ipv6ThroughTunnel: Bool = false,
        domesticDoHResolver: String = "https://223.5.5.5/dns-query",
        rules: [RouteRule] = [
            RouteRule(type: .suffix, pattern: "local", action: .direct),
            RouteRule(type: .suffix, pattern: "cn", action: .direct),
            RouteRule(type: .keyword, pattern: "telemetry", action: .block)
        ]
    ) {
        self.domesticCountry = domesticCountry
        self.ipv6ThroughTunnel = ipv6ThroughTunnel
        self.domesticDoHResolver = domesticDoHResolver
        self.rules = rules
    }
}

public struct SubscriptionSource: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var urlString: String
    public var lastUpdated: Date?
    public var lastNodeCount: Int

    public init(
        id: UUID = UUID(),
        name: String,
        urlString: String,
        lastUpdated: Date? = nil,
        lastNodeCount: Int = 0
    ) {
        self.id = id
        self.name = name
        self.urlString = urlString
        self.lastUpdated = lastUpdated
        self.lastNodeCount = lastNodeCount
    }
}
