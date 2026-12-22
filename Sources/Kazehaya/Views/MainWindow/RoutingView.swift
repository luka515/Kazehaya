import SwiftUI

struct RoutingView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @State private var newRuleType: RuleType = .suffix
    @State private var newRulePattern: String = ""
    @State private var newRuleAction: RuleAction = .direct

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section("归属地直连与 DNS 保护") {
                    Picker("本土直连国家 (route.domestic)", selection: $viewModel.routing.domesticCountry) {
                        ForEach(DomesticCountry.allCases) { country in
                            Text(country.displayName).tag(country)
                        }
                    }
                    TextField("国内直连 DoH 解析器 (names.domestic)", text: $viewModel.routing.domesticDoHResolver, prompt: Text("https://223.5.5.5/dns-query"))
                    Toggle("TUN 模式下承载 IPv6 流量 (需节点配置 IPv6 TUN 地址)", isOn: $viewModel.routing.ipv6ThroughTunnel)
                }

                Section("自定义分流规则 (按顺序优先匹配)") {
                    HStack(spacing: 8) {
                        Picker("", selection: $newRuleType) {
                            ForEach(RuleType.allCases) { t in
                                Text(t.displayName).tag(t)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 175)

                        TextField(newRuleType.placeholder, text: $newRulePattern)

                        Picker("", selection: $newRuleAction) {
                            ForEach(RuleAction.allCases) { act in
                                Text(act.displayName).tag(act)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 135)

                        Button("添加") {
                            let trimmed = newRulePattern.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            viewModel.routing.rules.append(RouteRule(type: newRuleType, pattern: trimmed, action: newRuleAction))
                            newRulePattern = ""
                            viewModel.savePersistedState()
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    ForEach($viewModel.routing.rules) { $rule in
                        HStack {
                            Toggle("", isOn: $rule.isEnabled)
                                .labelsHidden()
                            Text(rule.type.rawValue.uppercased())
                                .font(.caption2.monospaced().weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                            Text(rule.pattern)
                                .font(.callout.monospaced())
                            Spacer()
                            Text(rule.action.displayName)
                                .font(.caption)
                                .foregroundStyle(colorForAction(rule.action))
                            Button(role: .destructive) {
                                let id = rule.id
                                viewModel.routing.rules.removeAll { $0.id == id }
                                viewModel.savePersistedState()
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .onChange(of: viewModel.routing) { _, _ in
                viewModel.savePersistedState()
            }
        }
    }

    private func colorForAction(_ action: RuleAction) -> Color {
        switch action {
        case .direct: return .green
        case .proxy: return .blue
        case .block: return .red
        }
    }
}
