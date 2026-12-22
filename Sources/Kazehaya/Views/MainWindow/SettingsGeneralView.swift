import SwiftUI

struct SettingsGeneralView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var daemonStatusAlert: String?

    var body: some View {
        Form {
            Section("上游内核管理 (yamabiko / tsubasa)") {
                coreStatusRow(title: "yamabiko (主客户端与流引擎)", path: viewModel.coreStatus.yamabikoPath)
                coreStatusRow(title: "tsubasa-client (纯 UDP 端口映射)", path: viewModel.coreStatus.tsubasaClientPath)
                coreStatusRow(title: "tsubasa-tun (纯三层 IP TUN)", path: viewModel.coreStatus.tsubasaTunPath)

                HStack {
                    Button {
                        viewModel.downloadOfficialCores()
                    } label: {
                        if viewModel.isDownloadingCores {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("一键下载官方最新内核 (自动校验 SHA-256)", systemImage: "arrow.down.doc.fill")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isDownloadingCores)

                    Button("重新扫描") {
                        viewModel.refreshInstalledCoreStatus()
                    }
                }

                if !viewModel.coreDownloadMessage.isEmpty {
                    Text(viewModel.coreDownloadMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                DisclosureGroup("手动指定本地内核路径（可选）") {
                    TextField("自定义 yamabiko 路径", text: $viewModel.settings.customYamabikoPath)
                    TextField("自定义 tsubasa-client 路径", text: $viewModel.settings.customTsubasaClientPath)
                    TextField("自定义 tsubasa-tun 路径", text: $viewModel.settings.customTsubasaTunPath)
                }
            }

            Section("本地端口与 TUN 提权服务") {
                Stepper("本地 SOCKS5 / HTTP 端口: \(viewModel.settings.socksListenPort)", value: $viewModel.settings.socksListenPort, in: 1024...65535)
                Stepper("本地控制 API 端口: \(viewModel.settings.controlPort)", value: $viewModel.settings.controlPort, in: 1024...65535)

                Picker("TUN 虚拟网卡引擎", selection: $viewModel.settings.tunBackend) {
                    ForEach(TUNBackend.allCases) { backend in
                        Text(backend.displayName).tag(backend)
                    }
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TUN 免重复输密码服务 (LaunchDaemon)")
                        Text(viewModel.processManager.isLaunchDaemonInstalled ? "已安装 root:wheel 隔离服务" : "未安装（每次开启 TUN 时将弹出系统管理员密码框）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if viewModel.processManager.isLaunchDaemonInstalled {
                        Button("卸载服务", role: .destructive) {
                            do {
                                try viewModel.processManager.uninstallLaunchDaemon()
                                viewModel.objectWillChange.send()
                                daemonStatusAlert = "已成功卸载 LaunchDaemon 服务。"
                            } catch {
                                daemonStatusAlert = error.localizedDescription
                            }
                        }
                    } else {
                        Button("安装系统服务…") {
                            do {
                                try viewModel.installTUNLaunchDaemon()
                                daemonStatusAlert = "已成功安装并启动 root:wheel 隔离的 LaunchDaemon 服务。"
                            } catch {
                                daemonStatusAlert = error.localizedDescription
                            }
                        }
                    }
                }
            }

            Section("界面与网络急救") {
                Toggle("在程序坞 (Dock) 显示应用图标", isOn: $viewModel.settings.showDockIcon)
                    .onChange(of: viewModel.settings.showDockIcon) { _, _ in
                        viewModel.applyDockVisibility()
                        viewModel.savePersistedState()
                    }
                Toggle("启动应用时自动连接上次节点", isOn: $viewModel.settings.autoConnectOnLaunch)
                Toggle("输出详细链路探测日志 (-v)", isOn: $viewModel.settings.verboseCoreLogging)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("网络异常急救恢复")
                        Text("若进程被强制结束导致网页无法访问，点击此处可立即关闭所有网卡代理并刷新 DNS 缓存。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("一键修复系统网络", role: .destructive) {
                        viewModel.emergencyResetNetwork()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: viewModel.settings) { _, _ in
            viewModel.savePersistedState()
            viewModel.refreshInstalledCoreStatus()
        }
        .alert("后台服务状态", isPresented: Binding(
            get: { daemonStatusAlert != nil },
            set: { if !$0 { daemonStatusAlert = nil } }
        )) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(daemonStatusAlert ?? "")
        }
    }

    private func coreStatusRow(title: String, path: String?) -> some View {
        HStack {
            Text(title)
            Spacer()
            if let path {
                Text(path)
                    .font(.caption.monospaced())
                    .foregroundStyle(.green)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text("未检测到")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
