import Foundation

public enum TransportKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case udp = "udp"
    case tcp = "tcp"
    case auto = "auto"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .udp:
            return "UDP (原生多路径)"
        case .tcp:
            return "TCP (TLS 流回退)"
        case .auto:
            return "Auto (UDP 阻断时自动切 TCP)"
        }
    }
}

public enum WireAppearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard = "none"
    case obfs = "obfs"
    case quic = "quic"
    case tls = "tls"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .standard:
            return "标准加密 (无额外伪装)"
        case .obfs:
            return "全随机无特征混淆 (-obfs)"
        case .quic:
            return "Chrome HTTP/3 伪装 (-look quic)"
        case .tls:
            return "Chrome TLS 伪装 (-look tls)"
        }
    }
}

public struct NodeProfile: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var serverHost: String
    /// Single port ("15300") or server port range ("15300-15307") for automatic bidirectional path drawing.
    public var serverPortSpec: String
    public var paths: Int
    public var fecEnabled: Bool
    public var streamsEnabled: Bool
    public var reorderEnabled: Bool
    public var transport: TransportKind
    public var appearance: WireAppearance
    /// SNI domain used when `appearance` is `.quic` or `.tls`.
    public var lookSNI: String
    /// Optional upload bandwidth cap such as "30M" or "100M" so streams never exceed line rate.
    public var maxUploadRate: String
    /// Optional first relay address (`host:port`) when chaining through `tsubasa-middle` (`-via`).
    public var viaRelayAddress: String
    /// Client TUN CIDR used in TUN mode, e.g. "10.9.0.2/24" or dual-stack "10.9.0.2/24,fd09::2/64".
    public var tunCIDR: String
    /// Local UDP listen address used in `.udpPortForward` mode, e.g. "127.0.0.1:15301".
    public var localUDPListen: String
    public var extraArgs: String
    public var subscriptionID: UUID?

    public init(
        id: UUID = UUID(),
        name: String = "默认节点",
        serverHost: String = "",
        serverPortSpec: String = "15300",
        paths: Int = 4,
        fecEnabled: Bool = true,
        streamsEnabled: Bool = true,
        reorderEnabled: Bool = true,
        transport: TransportKind = .udp,
        appearance: WireAppearance = .obfs,
        lookSNI: String = "",
        maxUploadRate: String = "",
        viaRelayAddress: String = "",
        tunCIDR: String = "10.9.0.2/24",
        localUDPListen: String = "127.0.0.1:15301",
        extraArgs: String = "",
        subscriptionID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.serverHost = serverHost
        self.serverPortSpec = serverPortSpec
        self.paths = min(max(paths, 1), 16)
        self.fecEnabled = fecEnabled
        self.streamsEnabled = streamsEnabled
        self.reorderEnabled = reorderEnabled
        self.transport = transport
        self.appearance = appearance
        self.lookSNI = lookSNI
        self.maxUploadRate = maxUploadRate
        self.viaRelayAddress = viaRelayAddress
        self.tunCIDR = tunCIDR
        self.localUDPListen = localUDPListen
        self.extraArgs = extraArgs
        self.subscriptionID = subscriptionID
    }

    public var formattedEndpoint: String {
        let trimmedHost = serverHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPort = serverPortSpec.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedHost.contains(":") && !trimmedHost.hasPrefix("[") {
            return "[\(trimmedHost)]:\(trimmedPort)"
        }
        return "\(trimmedHost):\(trimmedPort)"
    }

    public var isUsingPortRange: Bool {
        serverPortSpec.contains("-")
    }
}

public struct ParsedTsubasaLink: Equatable, Sendable {
    public var profile: NodeProfile
    public var password: String
    public var relayChainPassword: String?
}

public enum TsubasaURIError: LocalizedError {
    case invalidScheme
    case missingHostOrPort
    case malformedAuthority

    public var errorDescription: String? {
        switch self {
        case .invalidScheme:
            return "链接必须以 tsubasa:// 开头"
        case .missingHostOrPort:
            return "链接缺少服务器地址或端口（例如 server.example:15300）"
        case .malformedAuthority:
            return "无法解析 tsubasa:// 链接中的主机与认证信息"
        }
    }
}

/// Custom parser & serializer for `tsubasa://` links that supports port ranges (`:15300-15307`) and IPv6 literals.
public enum TsubasaURIParser {
    public static func parse(_ rawURI: String, subscriptionID: UUID? = nil) throws -> ParsedTsubasaLink {
        let trimmed = rawURI.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("tsubasa://") else {
            throw TsubasaURIError.invalidScheme
        }

        var remainder = String(trimmed.dropFirst("tsubasa://".count))

        // 1. Extract fragment (#NodeName)
        var nodeName = ""
        if let hashIndex = remainder.firstIndex(of: "#") {
            let rawFragment = String(remainder[remainder.index(after: hashIndex)...])
            nodeName = rawFragment.removingPercentEncoding ?? rawFragment
            remainder = String(remainder[..<hashIndex])
        }

        // 2. Extract query (?look=quic&sni=...)
        var queryItems: [String: String] = [:]
        if let qIndex = remainder.firstIndex(of: "?") {
            let queryString = String(remainder[remainder.index(after: qIndex)...])
            remainder = String(remainder[..<qIndex])
            for pair in queryString.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
                let key = (kv[0].removingPercentEncoding ?? kv[0]).lowercased()
                let val = kv.count > 1 ? (kv[1].removingPercentEncoding ?? kv[1]) : "true"
                queryItems[key] = val
            }
        }

        // Strip trailing slash if present
        if remainder.hasSuffix("/") {
            remainder.removeLast()
        }

        // 3. Split password@host:portSpec (using lastIndex of '@' in case unencoded chars exist)
        var password = ""
        let hostPortPart: String
        if let atIndex = remainder.lastIndex(of: "@") {
            let rawPass = String(remainder[..<atIndex])
            password = rawPass.removingPercentEncoding ?? rawPass
            hostPortPart = String(remainder[remainder.index(after: atIndex)...])
        } else {
            hostPortPart = remainder
        }

        // 4. Parse host and port / port-range
        let host: String
        let portSpec: String
        if hostPortPart.hasPrefix("[") {
            guard let closeBracket = hostPortPart.firstIndex(of: "]") else {
                throw TsubasaURIError.malformedAuthority
            }
            host = String(hostPortPart[hostPortPart.index(after: hostPortPart.startIndex)..<closeBracket])
            let afterBracket = hostPortPart[hostPortPart.index(after: closeBracket)...]
            guard afterBracket.hasPrefix(":") else {
                throw TsubasaURIError.missingHostOrPort
            }
            portSpec = String(afterBracket.dropFirst())
        } else {
            guard let colonIndex = hostPortPart.lastIndex(of: ":") else {
                throw TsubasaURIError.missingHostOrPort
            }
            host = String(hostPortPart[..<colonIndex])
            portSpec = String(hostPortPart[hostPortPart.index(after: colonIndex)...])
        }

        guard !host.isEmpty, !portSpec.isEmpty else {
            throw TsubasaURIError.missingHostOrPort
        }

        // 5. Map query parameters
        var appearance: WireAppearance = .standard
        var lookSNI = queryItems["sni"] ?? queryItems["look-name"] ?? ""
        if let lookVal = queryItems["look"]?.lowercased() {
            if lookVal == "quic" {
                appearance = .quic
            } else if lookVal == "tls" {
                appearance = .tls
            }
        } else if let obfsVal = queryItems["obfs"]?.lowercased(), obfsVal == "1" || obfsVal == "true" {
            appearance = .obfs
        }

        let transport = TransportKind(rawValue: (queryItems["transport"] ?? "udp").lowercased()) ?? .udp
        let paths = Int(queryItems["paths"] ?? "4") ?? 4
        let fecEnabled: Bool = {
            guard let raw = queryItems["fec"]?.lowercased() else { return true }
            return raw != "0" && raw != "false"
        }()
        let streamsEnabled: Bool = {
            guard let raw = queryItems["streams"]?.lowercased() else { return true }
            return raw != "0" && raw != "false"
        }()

        // In upstream yamabiko: `tsubasa://own-password@relay.example:15300?via=chain-password#Home`
        // When `via` is present in a tsubasa:// link, the authority address is the first relay!
        let relayChainPassword = queryItems["via"]

        let resolvedName = nodeName.isEmpty ? "\(host):\(portSpec)" : nodeName
        let profile = NodeProfile(
            name: resolvedName,
            serverHost: host,
            serverPortSpec: portSpec,
            paths: paths,
            fecEnabled: fecEnabled,
            streamsEnabled: streamsEnabled,
            transport: transport,
            appearance: appearance,
            lookSNI: lookSNI,
            maxUploadRate: queryItems["max-rate"] ?? "",
            viaRelayAddress: relayChainPassword != nil ? "\(host):\(portSpec)" : "",
            subscriptionID: subscriptionID
        )

        return ParsedTsubasaLink(
            profile: profile,
            password: password,
            relayChainPassword: relayChainPassword
        )
    }

    public static func serialize(
        profile: NodeProfile,
        password: String,
        relayChainPassword: String? = nil
    ) -> String {
        var allowedUser = CharacterSet.urlUserAllowed
        allowedUser.remove(charactersIn: "@:?#/")
        let encodedPass = password.addingPercentEncoding(withAllowedCharacters: allowedUser) ?? password

        let endpoint = profile.formattedEndpoint
        var params: [(String, String)] = []

        if let viaPass = relayChainPassword, !viaPass.isEmpty {
            params.append(("via", viaPass))
        }
        if profile.transport != .udp {
            params.append(("transport", profile.transport.rawValue))
        }
        switch profile.appearance {
        case .standard:
            break
        case .obfs:
            params.append(("obfs", "1"))
        case .quic:
            params.append(("look", "quic"))
            if !profile.lookSNI.isEmpty {
                params.append(("sni", profile.lookSNI))
            }
        case .tls:
            params.append(("look", "tls"))
            if !profile.lookSNI.isEmpty {
                params.append(("sni", profile.lookSNI))
            }
        }
        if profile.paths != 4 {
            params.append(("paths", "\(profile.paths)"))
        }
        if !profile.fecEnabled {
            params.append(("fec", "0"))
        }

        let queryPart: String
        if params.isEmpty {
            queryPart = ""
        } else {
            let encodedPairs = params.map { k, v in
                let ev = v.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? v
                return "\(k)=\(ev)"
            }
            queryPart = "?" + encodedPairs.joined(separator: "&")
        }

        let encodedName = profile.name.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? profile.name
        let authPrefix = encodedPass.isEmpty ? "" : "\(encodedPass)@"
        return "tsubasa://\(authPrefix)\(endpoint)\(queryPart)#\(encodedName)"
    }
}
