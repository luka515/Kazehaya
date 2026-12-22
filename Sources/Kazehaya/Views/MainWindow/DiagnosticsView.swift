import AppKit
import SwiftUI

struct DiagnosticsView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var tabIndex: Int = 0
    @State private var searchText: String = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("视图", selection: $tabIndex) {
                    Text("实时内核日志 (\(viewModel.logs.count))").tag(0)
                    Text("活跃连接 (\(viewModel.activeConnections.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 300)

                Spacer()

                TextField("过滤关键字…", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 190)

                if tabIndex == 0 {
                    Button("复制日志") {
                        let joined = filteredLogs.map { "[\($0.timestamp.formatted(date: .omitted, time: .standard))] [\($0.level.rawValue)] \($0.message)" }.joined(separator: "\n")
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(joined, forType: .string)
                    }
                    Button("清空") {
                        viewModel.logs.removeAll()
                    }
                }
            }
            .padding(12)

            Divider()

            if tabIndex == 0 {
                List(filteredLogs) { entry in
                    HStack(alignment: .top, spacing: 8) {
                        Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        Text(entry.level.rawValue)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(colorForLevel(entry.level))
                            .frame(width: 42, alignment: .leading)
                        Text(entry.message)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
                .listStyle(.plain)
            } else {
                Table(filteredConnections) {
                    TableColumn("协议", value: \.networkProtocol)
                        .width(55)
                    TableColumn("目标地址", value: \.destination)
                    TableColumn("匹配规则", value: \.matchedRule)
                    TableColumn("出站策略", value: \.outboundAction)
                        .width(95)
                }
            }
        }
    }

    private var filteredLogs: [LogEntry] {
        guard !searchText.isEmpty else { return viewModel.logs.reversed() }
        return viewModel.logs.reversed().filter { $0.message.localizedCaseInsensitiveContains(searchText) }
    }

    private var filteredConnections: [ActiveConnectionItem] {
        guard !searchText.isEmpty else { return viewModel.activeConnections }
        return viewModel.activeConnections.filter {
            $0.destination.localizedCaseInsensitiveContains(searchText) ||
            $0.matchedRule.localizedCaseInsensitiveContains(searchText)
        }
    }

    private func colorForLevel(_ level: LogLevel) -> Color {
        switch level {
        case .info: return .blue
        case .warn: return .orange
        case .error: return .red
        case .core: return .teal
        }
    }
}
