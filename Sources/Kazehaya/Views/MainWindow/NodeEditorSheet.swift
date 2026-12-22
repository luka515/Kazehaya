import SwiftUI

struct NodeEditorSheet: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    let existingNode: NodeProfile?

    @State private var draft: NodeProfile
    @State private var password: String = ""
    @State private var relayChainPassword: String = ""

    init(existingNode: NodeProfile?) {
        self.existingNode = existingNode
        _draft = State(initialValue: existingNode ?? NodeProfile())
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(existingNode == nil ? "新建 tsubasa 节点" : "编辑节点：\(draft.name)")
                    .font(.headline)
                Spacer()
            }
            .padding(16)

            Divider()

            Form {
                Section("服务器与认证") {
                    TextField("节点名称", text: $draft.name, prompt: Text("例如 东京主出口"))
                    TextField("服务器地址 (IP / 域名)", text: $draft.serverHost, prompt: Text("例如 far.example.net"))
                    TextField("端口或端口段", text: $draft.serverPortSpec, prompt: Text("15300 或 15300-15307 (开启自动双向择优)"))
                    SecureField("会话密码 (TSUBASA_PASSWORD)", text: $password, prompt: Text("存入 macOS Keychain"))
                }

                Section("弱网纠错与多路径加速") {
                    Stepper("并发路径数 (-paths): \(draft.paths)", value: $draft.paths, in: 1...16)
                    Toggle("自适应前向纠错 (-fec)", isOn: $draft.fecEnabled)
                    Toggle("TCP 流化加速 (-streams，消除 TCP-over-TCP 双重重传)", isOn: $draft.streamsEnabled)
                    Toggle("乱序重排缓冲 (-reorder，保护内层协议)", isOn: $draft.reorderEnabled)
                    TextField("上行速率上限 (max-rate，可选)", text: $draft.maxUploadRate, prompt: Text("例如 30M 或 100M，留空不限速"))
                }

                Section("传输封装与抗检测伪装") {
                    Picker("传输协议", selection: $draft.transport) {
                        ForEach(TransportKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    Picker("线缆外观", selection: $draft.appearance) {
                        ForEach(WireAppearance.allCases) { look in
                            Text(look.displayName).tag(look)
                        }
                    }
                    if draft.appearance == .quic || draft.appearance == .tls {
                        TextField("伪装目标域名 (SNI / look-name)", text: $draft.lookSNI, prompt: Text("需与服务端 -look-site 一致"))
                    }
                }

                Section("高级选项（多跳中继 / TUN / 端口转发）") {
                    TextField("TUN 内网地址", text: $draft.tunCIDR, prompt: Text("10.9.0.2/24 或 10.9.0.2/24,fd09::2/64"))
                    TextField("本地 UDP 监听 (仅 UDP 隧道模式)", text: $draft.localUDPListen, prompt: Text("127.0.0.1:15301"))
                    SecureField("多跳中继链密码 (via，仅经由 tsubasa-middle 时填写)", text: $relayChainPassword)
                    TextField("附加命令行参数", text: $draft.extraArgs, prompt: Text("注：已自动屏蔽 Gen 300 存在假死 Bug 的 -cc 参数"))
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Button("取消", role: .cancel) {
                    dismiss()
                }
                Spacer()
                Button("保存节点") {
                    viewModel.saveNode(draft, password: password, relayPassword: relayChainPassword)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(draft.serverHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(16)
        }
        .frame(width: 560, height: 610)
        .onAppear {
            if let existing = existingNode {
                password = viewModel.keychain.readNodePassword(for: existing.id)
                relayChainPassword = viewModel.keychain.readRelayPassword(for: existing.id)
            }
        }
    }
}
