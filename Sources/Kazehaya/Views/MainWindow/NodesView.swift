import AppKit
import SwiftUI

struct NodesView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var editingNode: NodeProfile?
    @State private var showingNewNodeSheet = false
    @State private var showingImportAlert = false
    @State private var importURIString = ""
    @State private var importErrorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            toolbarHeader
            Divider()

            if viewModel.nodes.isEmpty {
                ContentUnavailableView {
                    Label("暂无 tsubasa 节点", systemImage: "server.rack")
                } description: {
                    Text("支持手动填写服务器与端口段（如 15300-15307），或直接粘贴 tsubasa:// 链接导入。")
                } actions: {
                    HStack(spacing: 12) {
                        Button("新建节点") {
                            showingNewNodeSheet = true
                        }
                        .buttonStyle(.borderedProminent)

                        Button("从剪贴板导入 tsubasa://") {
                            importFromPasteboard()
                        }
                    }
                }
            } else {
                List {
                    ForEach(viewModel.nodes) { node in
                        nodeRow(node)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
        .sheet(isPresented: $showingNewNodeSheet) {
            NodeEditorSheet(existingNode: nil)
                .environmentObject(viewModel)
        }
        .sheet(item: $editingNode) { node in
            NodeEditorSheet(existingNode: node)
                .environmentObject(viewModel)
        }
        .alert("导入 tsubasa:// 链接", isPresented: $showingImportAlert) {
            TextField("tsubasa://password@server.example:15300#Home", text: $importURIString)
            Button("导入") {
                do {
                    try viewModel.importTsubasaURI(importURIString)
                    importURIString = ""
                } catch {
                    importErrorMessage = error.localizedDescription
                }
            }
            Button("取消", role: .cancel) {
                importURIString = ""
            }
        }
        .alert("导入失败", isPresented: Binding(
            get: { importErrorMessage != nil },
            set: { if !$0 { importErrorMessage = nil } }
        )) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(importErrorMessage ?? "")
        }
    }

    private var toolbarHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("服务器节点")
                    .font(.title3.weight(.semibold))
                Text("密码独立加密存储于 macOS 钥匙串 (Keychain)，不会写入明文节点列表文件。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                showingImportAlert = true
            } label: {
                Label("粘贴链接", systemImage: "doc.on.clipboard")
            }
            Button {
                showingNewNodeSheet = true
            } label: {
                Label("新建节点", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
    }

    private func nodeRow(_ node: NodeProfile) -> some View {
        let isSelected = (viewModel.selectedNode?.id == node.id)
        return HStack(spacing: 12) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                .font(.title3)
                .onTapGesture {
                    viewModel.switchActiveNode(to: node)
                }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(node.name)
                        .font(.headline)
                    if node.fecEnabled {
                        badge("FEC", color: .blue)
                    }
                    if node.streamsEnabled {
                        badge("Streams", color: .purple)
                    }
                    badge("×\(node.paths) 路径", color: .teal)
                    if node.appearance != .standard {
                        badge(node.appearance.rawValue.uppercased(), color: .orange)
                    }
                }
                Text(node.formattedEndpoint)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("复制链接") {
                let pw = viewModel.keychain.readNodePassword(for: node.id)
                let relayPw = viewModel.keychain.readRelayPassword(for: node.id)
                let uri = TsubasaURIParser.serialize(
                    profile: node,
                    password: pw,
                    relayChainPassword: relayPw.isEmpty ? nil : relayPw
                )
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(uri, forType: .string)
            }
            .controlSize(.small)

            Button("编辑") {
                editingNode = node
            }
            .controlSize(.small)

            Button(role: .destructive) {
                viewModel.deleteNode(node)
            } label: {
                Image(systemName: "trash")
            }
            .controlSize(.small)
        }
        .padding(.vertical, 6)
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private func importFromPasteboard() {
        if let str = NSPasteboard.general.string(forType: .string),
           str.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("tsubasa://") {
            do {
                try viewModel.importTsubasaURI(str)
            } catch {
                importErrorMessage = error.localizedDescription
            }
        } else {
            showingImportAlert = true
        }
    }
}
