import SwiftUI

enum ConsoleSection: String, CaseIterable, Identifiable {
    case nodes = "节点管理"
    case subscriptions = "订阅源"
    case routing = "分流与 DNS"
    case diagnostics = "连接与日志"
    case system = "内核与系统"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .nodes: return "server.rack"
        case .subscriptions: return "link.icloud"
        case .routing: return "arrow.triangle.branch"
        case .diagnostics: return "waveform.and.magnifyingglass"
        case .system: return "gearshape.2"
        }
    }
}

struct MainWindowView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var selectedSection: ConsoleSection = .nodes

    var body: some View {
        NavigationSplitView {
            List(ConsoleSection.allCases, selection: $selectedSection) { section in
                Label(section.rawValue, systemImage: section.icon)
                    .tag(section)
            }
            .navigationSplitViewColumnWidth(min: 175, ideal: 195, max: 230)
            .safeAreaInset(edge: .bottom) {
                sidebarStatusFooter
            }
        } detail: {
            Group {
                switch selectedSection {
                case .nodes:
                    NodesView()
                case .subscriptions:
                    SubscriptionsView()
                case .routing:
                    RoutingView()
                case .diagnostics:
                    DiagnosticsView()
                case .system:
                    SettingsGeneralView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var sidebarStatusFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack(spacing: 6) {
                Circle()
                    .fill(viewModel.connectionState == .connected ? Color.green : Color.secondary)
                    .frame(width: 8, height: 8)
                Text(viewModel.connectionState.statusText)
                    .font(.caption)
                    .lineLimit(1)
            }
            Button {
                viewModel.toggleConnection()
            } label: {
                Text(viewModel.connectionState.isActive ? "断开隧道" : "立即连接")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
            .tint(viewModel.connectionState.isActive ? .red : .accentColor)
        }
        .padding(12)
        .background(.ultraThinMaterial)
    }
}
