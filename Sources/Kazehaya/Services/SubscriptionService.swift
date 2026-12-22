import Foundation

public enum SubscriptionError: LocalizedError {
    case invalidURL
    case noNodesFound

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "订阅链接 URL 格式无效"
        case .noNodesFound:
            return "订阅响应中未解析到任何有效的 tsubasa:// 节点"
        }
    }
}

/// Fetches remote subscription lists containing plain-text or Base64-encoded `tsubasa://` links.
public final class SubscriptionService: Sendable {
    public init() {}

    public func fetchNodes(from urlString: String, subscriptionID: UUID) async throws -> [ParsedTsubasaLink] {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            throw SubscriptionError.invalidURL
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("Kazehaya/0.1 (tsubasa-macos)", forHTTPHeaderField: "User-Agent")

        let (data, _) = try await URLSession.shared.data(for: req)
        let rawText = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let decodedText: String
        if rawText.contains("tsubasa://") {
            decodedText = rawText
        } else if let b64Data = Data(base64Encoded: rawText, options: .ignoreUnknownCharacters),
                  let str = String(data: b64Data, encoding: .utf8) {
            decodedText = str
        } else {
            decodedText = rawText
        }

        let parsed = decodedText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.lowercased().hasPrefix("tsubasa://") }
            .compactMap { try? TsubasaURIParser.parse($0, subscriptionID: subscriptionID) }

        guard !parsed.isEmpty else {
            throw SubscriptionError.noNodesFound
        }
        return parsed
    }
}
