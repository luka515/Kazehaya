import Foundation

public enum ConnectionState: Equatable, Sendable {
    case disconnected
    case connecting
    case connected
    case disconnecting
    case error(String)

    public var isActive: Bool {
        switch self {
        case .connected, .connecting:
            return true
        default:
            return false
        }
    }

    public var statusText: String {
        switch self {
        case .disconnected:
            return "未连接"
        case .connecting:
            return "正在握手与探测路径…"
        case .connected:
            return "隧道运行中"
        case .disconnecting:
            return "正在清理路由并断开…"
        case .error(let msg):
            return "异常：\(msg)"
        }
    }
}

public struct RuntimeMetrics: Equatable, Sendable {
    public var connectedSince: Date?
    /// Measured wire loss percentage before FEC recovery.
    public var rawLossPercent: Double?
    /// Residual delivered packet loss percentage after FEC + HARQ repairs.
    public var effectiveLossPercent: Double?
    /// Number of active parallel UDP flows currently carrying session traffic.
    public var activePaths: Int
    /// Trial flow count when server offers a port range.
    public var trialPaths: Int
    public var rttMilliseconds: Double?
    /// Byte range automatically avoided by tsubasa's sizing probe (e.g. "1180–1242 B").
    public var avoidedSizeRange: String?
    public var detectedMTU: Int?
    public var uploadBytesPerSec: Double
    public var downloadBytesPerSec: Double
    public var totalUploadBytes: UInt64
    public var totalDownloadBytes: UInt64
    public var activeStreamsCount: Int

    public init(
        connectedSince: Date? = nil,
        rawLossPercent: Double? = nil,
        effectiveLossPercent: Double? = nil,
        activePaths: Int = 0,
        trialPaths: Int = 0,
        rttMilliseconds: Double? = nil,
        avoidedSizeRange: String? = nil,
        detectedMTU: Int? = nil,
        uploadBytesPerSec: Double = 0,
        downloadBytesPerSec: Double = 0,
        totalUploadBytes: UInt64 = 0,
        totalDownloadBytes: UInt64 = 0,
        activeStreamsCount: Int = 0
    ) {
        self.connectedSince = connectedSince
        self.rawLossPercent = rawLossPercent
        self.effectiveLossPercent = effectiveLossPercent
        self.activePaths = activePaths
        self.trialPaths = trialPaths
        self.rttMilliseconds = rttMilliseconds
        self.avoidedSizeRange = avoidedSizeRange
        self.detectedMTU = detectedMTU
        self.uploadBytesPerSec = uploadBytesPerSec
        self.downloadBytesPerSec = downloadBytesPerSec
        self.totalUploadBytes = totalUploadBytes
        self.totalDownloadBytes = totalDownloadBytes
        self.activeStreamsCount = activeStreamsCount
    }

    public static func formatByteRate(_ bytesPerSec: Double) -> String {
        if bytesPerSec < 1024 {
            return String(format: "%.0f B/s", max(0, bytesPerSec))
        } else if bytesPerSec < 1024 * 1024 {
            return String(format: "%.1f KB/s", bytesPerSec / 1024)
        } else {
            return String(format: "%.2f MB/s", bytesPerSec / (1024 * 1024))
        }
    }

    public static func formatTotalBytes(_ bytes: UInt64) -> String {
        let b = Double(bytes)
        if b < 1024 * 1024 {
            return String(format: "%.1f KB", b / 1024)
        } else if b < 1024 * 1024 * 1024 {
            return String(format: "%.2f MB", b / (1024 * 1024))
        } else {
            return String(format: "%.2f GB", b / (1024 * 1024 * 1024))
        }
    }
}

public struct ActiveConnectionItem: Identifiable, Equatable, Sendable {
    public var id: String
    public var networkProtocol: String
    public var source: String
    public var destination: String
    public var matchedRule: String
    public var outboundAction: String

    public init(
        id: String = UUID().uuidString,
        networkProtocol: String,
        source: String,
        destination: String,
        matchedRule: String,
        outboundAction: String
    ) {
        self.id = id
        self.networkProtocol = networkProtocol
        self.source = source
        self.destination = destination
        self.matchedRule = matchedRule
        self.outboundAction = outboundAction
    }
}

public enum LogLevel: String, Codable, CaseIterable, Sendable {
    case info = "INFO"
    case warn = "WARN"
    case error = "ERROR"
    case core = "CORE"
}

public struct LogEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let level: LogLevel
    public let message: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        level: LogLevel = .info,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.message = message
    }
}
