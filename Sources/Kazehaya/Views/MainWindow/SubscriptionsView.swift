import SwiftUI

struct SubscriptionsView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var newName = ""
    @State private var newURL = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("订阅源管理")
                    .font(.title3.weight(.semibold))
                Text("支持托管纯文本或 Base64 编码的 tsubasa:// 节点订阅地址；更新订阅不会覆盖你手动新建的节点。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    TextField("订阅名称", text: $newName)
                        .frame(width: 150)
                    TextField("https://example.com/sub/tsubasa.txt", text: $newURL)
                    Button("添加并拉取") {
                        addSubscription()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(16)

            Divider()

            if viewModel.subscriptions.isEmpty {
                ContentUnavailableView(
                    "尚未添加订阅源",
                    systemImage: "link.icloud",
                    description: Text("在上方输入订阅 URL 后点击「添加并拉取」即可自动导入节点。")
                )
            } else {
                List {
                    ForEach(viewModel.subscriptions) { sub in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(sub.name)
                                    .font(.headline)
                                Text(sub.urlString)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                if let updated = sub.lastUpdated {
                                    Text("上次更新：\(updated.formatted(date: .abbreviated, time: .shortened)) · 共 \(sub.lastNodeCount) 个节点")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("立即更新") {
                                Task { await viewModel.refreshSubscription(sub) }
                            }
                            .controlSize(.small)

                            Button(role: .destructive) {
                                deleteSubscription(sub)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .controlSize(.small)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
    }

    private func addSubscription() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "订阅源" : newName
        let sub = SubscriptionSource(name: name, urlString: newURL.trimmingCharacters(in: .whitespacesAndNewlines))
        viewModel.subscriptions.append(sub)
        viewModel.savePersistedState()
        newName = ""
        newURL = ""
        Task { await viewModel.refreshSubscription(sub) }
    }

    private func deleteSubscription(_ sub: SubscriptionSource) {
        let linked = viewModel.nodes.filter { $0.subscriptionID == sub.id }
        for node in linked {
            viewModel.keychain.deleteSecrets(for: node.id)
        }
        viewModel.nodes.removeAll { $0.subscriptionID == sub.id }
        viewModel.subscriptions.removeAll { $0.id == sub.id }
        viewModel.savePersistedState()
    }
}
