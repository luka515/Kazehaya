import AppKit
import SwiftUI

struct MenuBarPopoverView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection
            modePickerSection
            nodeQuickPickerSection
            TelemetryCardView(
                metrics: viewModel.metrics,
                node: viewModel.selectedNode,
                isConnected: viewModel.connectionState == .connected
            )

            if !viewModel.coreStatus.hasPrimaryEngine && viewModel.tunnelMode != .udpPortForward {
                missingCoreBanner
            }

            Divider()
            footerActionsSection
        }
        .padding(14)
        .frame(width: 350)
    }

    private var headerSection: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(statusColor)
                .frame(width: 10, height: 10)
                .shadow(color: statusColor.opacity(0.5), radius: 4)

            VStack(alignment: .leading, spacing: 2) {
                Text("Kazehaya 風早")
                    .font(.headline)
                Text(viewModel.connectionState.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { viewModel.connectionState.isActive },
                set: { _ in viewModel.toggleConnection() }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .disabled(viewModel.connectionState == .disconnecting)
        }
    }

    private var modePickerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("运行模式", selection: $viewModel.tunnelMode) {
                ForEach(TunnelMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: viewModel.tunnelMode) { _, _ in
                viewModel.savePersistedState()
                if viewModel.connectionState.isActive {
                    Task {
                        await viewModel.disconnect()
                        await viewModel.connect()
                    }
                }
            }

            Text(viewModel.tunnelMode.subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private var nodeQuickPickerSection: some View {
        HStack {
            Label("当前节点", systemImage: "server.rack")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Spacer()
            if viewModel.nodes.isEmpty {
                Button("添加节点…") {
                    openMainConsole()
                }
                .buttonStyle(.link)
                .font(.caption)
            } else {
                Menu {
                    ForEach(viewModel.nodes) { node in
                        Button {
                            viewModel.switchActiveNode(to: node)
                        } label: {
                            HStack {
                                Text(node.name)
                                if node.id == viewModel.selectedNode?.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(viewModel.selectedNode?.name ?? "选择节点")
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var missingCoreBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(.orange)
            Text("尚未安装 yamabiko 内核")
                .font(.caption)
            Spacer()
            Button("一键获取") {
                openMainConsole()
                viewModel.downloadOfficialCores()
            }
            .controlSize(.small)
        }
        .padding(8)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
    }

    private var footerActionsSection: some View {
        HStack {
            Button {
                openMainConsole()
            } label: {
                Label("主控制台…", systemImage: "macwindow")
            }
            .buttonStyle(.plain)
            .font(.callout)

            Spacer()

            Button {
                let port = viewModel.settings.socksListenPort
                let cmd = "export https_proxy=http://127.0.0.1:\(port) http_proxy=http://127.0.0.1:\(port) all_proxy=socks5://127.0.0.1:\(port)"
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(cmd, forType: .string)
                viewModel.appendLog(.info, "已复制终端代理环境变量命令到剪贴板")
            } label: {
                Image(systemName: "terminal")
            }
            .buttonStyle(.plain)
            .help("复制终端代理环境变量命令")

            Button(role: .destructive) {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("退出", systemImage: "power")
            }
            .buttonStyle(.plain)
            .font(.callout)
            .padding(.leading, 8)
        }
    }

    private var statusColor: Color {
        switch viewModel.connectionState {
        case .connected: return .green
        case .connecting, .disconnecting: return .orange
        case .error: return .red
        case .disconnected: return .gray
        }
    }

    private func openMainConsole() {
        openWindow(id: "main-window")
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}
