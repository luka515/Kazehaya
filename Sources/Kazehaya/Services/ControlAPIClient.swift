import Foundation

/// Communicates with `yamabiko`'s local-only HTTP control & metrics endpoints (`127.0.0.1:9301`).
/// Sends direct loopback requests without browser `Origin` headers so `yamabiko`'s anti-CSRF host check passes.
public final class ControlAPIClient: Sendable {
    private let session: URLSession

    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2.0
        config.timeoutIntervalForResource = 4.0
        self.session = URLSession(configuration: config)
    }

    public func isReachable(port: Int) async -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/status") else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        do {
            let (_, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse {
                return (200..<500).contains(http.statusCode)
            }
            return false
        } catch {
            return false
        }
    }

    public func fetchStatusSnapshot(
        controlPort: Int,
        metricsPort: Int,
        previousTotalUp: UInt64,
        previousTotalDown: UInt64,
        elapsedSeconds: Double,
        existing: RuntimeMetrics
    ) async -> RuntimeMetrics? {
        var updated = existing

        if let statusDict = await fetchJSONDictionary(urlString: "http://127.0.0.1:\(controlPort)/status") {
            applyDictionary(statusDict, to: &updated)
        } else if let metricsDict = await fetchJSONDictionary(urlString: "http://127.0.0.1:\(metricsPort)/") {
            applyDictionary(metricsDict, to: &updated)
        } else {
            return nil
        }

        if let metricsDict = await fetchJSONDictionary(urlString: "http://127.0.0.1:\(metricsPort)/metrics.json") ??
                              await fetchJSONDictionary(urlString: "http://127.0.0.1:\(metricsPort)/") {
            applyDictionary(metricsDict, to: &updated)
        }

        if elapsedSeconds > 0.2 {
            if updated.totalUploadBytes >= previousTotalUp && previousTotalUp > 0 {
                updated.uploadBytesPerSec = Double(updated.totalUploadBytes - previousTotalUp) / elapsedSeconds
            }
            if updated.totalDownloadBytes >= previousTotalDown && previousTotalDown > 0 {
                updated.downloadBytesPerSec = Double(updated.totalDownloadBytes - previousTotalDown) / elapsedSeconds
            }
        }

        return updated
    }

    public func fetchConnections(controlPort: Int) async -> [ActiveConnectionItem] {
        guard let url = URL(string: "http://127.0.0.1:\(controlPort)/connections") else { return [] }
        do {
            let (data, _) = try await session.data(from: url)
            let json = try JSONSerialization.jsonObject(with: data)
            let rawItems: [[String: Any]]
            if let arr = json as? [[String: Any]] {
                rawItems = arr
            } else if let dict = json as? [String: Any],
                      let arr = (dict["connections"] ?? dict["items"]) as? [[String: Any]] {
                rawItems = arr
            } else {
                return []
            }

            return rawItems.enumerated().map { idx, item in
                let id = (item["id"] as? String) ?? "\(idx)-\(item["dst"] ?? item["target"] ?? "")"
                let proto = (item["proto"] ?? item["network"] ?? item["protocol"] ?? "tcp") as? String ?? "tcp"
                let src = (item["src"] ?? item["source"] ?? item["client"] ?? "local") as? String ?? "local"
                let dst = (item["dst"] ?? item["target"] ?? item["destination"] ?? item["host"] ?? "-") as? String ?? "-"
                let rule = (item["rule"] ?? item["matched"] ?? "-") as? String ?? "-"
                let action = (item["outbound"] ?? item["action"] ?? item["exit"] ?? "proxy") as? String ?? "proxy"
                return ActiveConnectionItem(
                    id: id,
                    networkProtocol: proto.uppercased(),
                    source: src,
                    destination: dst,
                    matchedRule: rule,
                    outboundAction: action
                )
            }
        } catch {
            return []
        }
    }

    public func requestGracefulQuit(controlPort: Int) async -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(controlPort)/quit") else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        do {
            let (_, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse {
                return (200..<300).contains(http.statusCode)
            }
            return false
        } catch {
            return false
        }
    }

    private func fetchJSONDictionary(urlString: String) async -> [String: Any]? {
        guard let url = URL(string: urlString) else { return nil }
        do {
            let (data, resp) = try await session.data(from: url)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            return try JSONSerialization.jsonObject(with: data) as? [String: Any]
        } catch {
            return nil
        }
    }

    private func applyDictionary(_ dict: [String: Any], to metrics: inout RuntimeMetrics) {
        if let rawLoss = numberValue(in: dict, keys: ["loss", "wire_loss", "raw_loss", "path_loss_pct", "loss_pct"]) {
            metrics.rawLossPercent = rawLoss <= 1.0 && rawLoss > 0 ? rawLoss * 100.0 : rawLoss
        }
        if let effLoss = numberValue(in: dict, keys: ["residual_loss", "delivered_loss", "effective_loss", "post_fec_loss"]) {
            metrics.effectiveLossPercent = effLoss <= 1.0 && effLoss > 0 ? effLoss * 100.0 : effLoss
        }
        if let paths = numberValue(in: dict, keys: ["paths", "active_paths", "flows"]) {
            metrics.activePaths = Int(paths)
        }
        if let rtt = numberValue(in: dict, keys: ["rtt_ms", "rtt", "ping_ms"]) {
            metrics.rttMilliseconds = rtt
        }
        if let mtu = numberValue(in: dict, keys: ["mtu", "path_mtu"]) {
            metrics.detectedMTU = Int(mtu)
        }
        if let streams = numberValue(in: dict, keys: ["streams", "active_streams"]) {
            metrics.activeStreamsCount = Int(streams)
        }
        if let tx = uint64Value(in: dict, keys: ["tx_bytes", "bytes_sent", "sent_bytes", "up_bytes"]) {
            metrics.totalUploadBytes = tx
        }
        if let rx = uint64Value(in: dict, keys: ["rx_bytes", "bytes_recv", "recv_bytes", "down_bytes"]) {
            metrics.totalDownloadBytes = rx
        }
        if let txRate = numberValue(in: dict, keys: ["tx_bps", "up_bps", "upload_rate"]) {
            metrics.uploadBytesPerSec = txRate
        }
        if let rxRate = numberValue(in: dict, keys: ["rx_bps", "down_bps", "download_rate"]) {
            metrics.downloadBytesPerSec = rxRate
        }
        if let dropRange = (dict["dropped_sizes"] ?? dict["avoided_sizes"] ?? dict["sizing_hole"]) as? String,
           !dropRange.isEmpty {
            metrics.avoidedSizeRange = dropRange
        }
    }

    private func numberValue(in dict: [String: Any], keys: [String]) -> Double? {
        for k in keys {
            if let d = dict[k] as? Double { return d }
            if let i = dict[k] as? Int { return Double(i) }
            if let n = dict[k] as? NSNumber { return n.doubleValue }
        }
        return nil
    }

    private func uint64Value(in dict: [String: Any], keys: [String]) -> UInt64? {
        for k in keys {
            if let u = dict[k] as? UInt64 { return u }
            if let i = dict[k] as? Int, i >= 0 { return UInt64(i) }
            if let n = dict[k] as? NSNumber { return n.uint64Value }
        }
        return nil
    }
}
