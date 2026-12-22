import SwiftUI

struct TelemetryCardView: View {
    let metrics: RuntimeMetrics
    let node: NodeProfile?
    let isConnected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("弱网链路遥测", systemImage: "waveform.path.ecg")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Gen 300")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15), in: Capsule())
            }

            // Speed Row
            HStack(spacing: 12) {
                speedPill(
                    title: "上行",
                    rate: RuntimeMetrics.formatByteRate(metrics.uploadBytesPerSec),
                    total: RuntimeMetrics.formatTotalBytes(metrics.totalUploadBytes),
                    icon: "arrow.up.circle.fill",
                    tint: .blue
                )
                speedPill(
                    title: "下行",
                    rate: RuntimeMetrics.formatByteRate(metrics.downloadBytesPerSec),
                    total: RuntimeMetrics.formatTotalBytes(metrics.totalDownloadBytes),
                    icon: "arrow.down.circle.fill",
                    tint: .green
                )
            }

            Divider()

            // tsubasa Signature Capabilities Telemetry
            VStack(alignment: .leading, spacing: 6) {
                telemetryRow(
                    icon: "cross.case.fill",
                    label: "FEC 丢包修复",
                    value: fecSummaryText
                )
                telemetryRow(
                    icon: "point.3.connected.trianglepath.dotted",
                    label: "多路径并发",
                    value: multipathSummaryText
                )
                telemetryRow(
                    icon: "ruler.fill",
                    label: "包长黑洞规避",
                    value: sizingSummaryText
                )
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var fecSummaryText: String {
        guard isConnected else { return "待连接" }
        if node?.fecEnabled == false {
            return "已关闭 (-fec off)"
        }
        if let raw = metrics.rawLossPercent, let eff = metrics.effectiveLossPercent {
            return String(format: "%.1f%% → %.2f%%", raw, eff)
        } else if let raw = metrics.rawLossPercent {
            return String(format: "链路丢包 %.1f%% (自动纠错中)", raw)
        }
        return "自适应纠错开启中"
    }

    private var multipathSummaryText: String {
        guard let node else { return "-" }
        let count = metrics.activePaths > 0 ? metrics.activePaths : node.paths
        if node.isUsingPortRange {
            return "\(count) 条路径 + 端口段双向择优"
        }
        return "\(count) 条并发流 (-paths \(node.paths))"
    }

    private var sizingSummaryText: String {
        guard isConnected else { return "自动探测" }
        if let hole = metrics.avoidedSizeRange {
            return "已避开 \(hole)"
        }
        if let mtu = metrics.detectedMTU {
            return "路径正常 (MTU \(mtu))"
        }
        return "未发现特定包长丢弃"
    }

    private func speedPill(title: String, rate: String, total: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .font(.title3)
            VStack(alignment: .leading, spacing: 1) {
                Text(rate)
                    .font(.system(.callout, design: .monospaced).weight(.semibold))
                Text("\(title) · \(total)")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    private func telemetryRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: 14)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.monospacedDigit().weight(.medium))
                .lineLimit(1)
        }
    }
}
