import AppKit
import Foundation
import SwiftUI

@MainActor
public final class AppViewModel: ObservableObject {
    @Published public var nodes: [NodeProfile] = []
    @Published public var selectedNodeID: UUID?
    @Published public var tunnelMode: TunnelMode = .systemProxy
    @Published public var routing: RoutingSettings = RoutingSettings()
    @Published public var subscriptions: [SubscriptionSource] = []
    @Published public var settings: AppSettings = AppSettings()

    @Published public var connectionState: ConnectionState = .disconnected
    @Published public var metrics: RuntimeMetrics = RuntimeMetrics()
    @Published public var activeConnections: [ActiveConnectionItem] = []
    @Published public var logs: [LogEntry] = []
    @Published public var coreStatus: InstalledCoreStatus = InstalledCoreStatus()
    @Published public var isDownloadingCores: Bool = false
    @Published public var coreDownloadMessage: String = ""

    public let appSupportDir: URL
    public let keychain = KeychainService.shared
    public let systemProxyManager: SystemProxyManager
    public let controlAPIClient = ControlAPIClient()
    public let processManager: CoreProcessManager
    public let coreInstaller: CoreInstallerService
    public let subscriptionService = SubscriptionService()

    private var metricsTimer: Timer?
    private var lastPollDate: Date = Date()

    public init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Kazehaya", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.appSupportDir = dir
        self.systemProxyManager = SystemProxyManager(appSupportDirectory: dir)
        self.processManager = CoreProcessManager(appSupportDirectory: dir)
        self.coreInstaller = CoreInstallerService(appSupportDirectory: dir)

        // Crash recovery: if previous session died while system proxy was active, restore user's clean network
        self.systemProxyManager.restoreSystemProxyIfNeeded()

        loadPersistedState()
        bindProcessCallbacks()
        refreshInstalledCoreStatus()
        applyDockVisibility()

        if settings.autoConnectOnLaunch, selectedNode != nil {
            Task { await connect() }
        }
    }

    public var selectedNode: NodeProfile? {
        if let id = selectedNodeID, let found = nodes.first(where: { $0.id == id }) {
            return found
        }
        return nodes.first
    }

    public func refreshInstalledCoreStatus() {
        coreStatus = InstalledCoreStatus(
            yamabikoPath: processManager.resolveCoreBinary(named: "yamabiko", settings: settings)?.path,
            tsubasaClientPath: processManager.resolveCoreBinary(named: "tsubasa-client", settings: settings)?.path,
            tsubasaTunPath: processManager.resolveCoreBinary(named: "tsubasa-tun", settings: settings)?.path
        )
    }

    public func applyDockVisibility() {
        let policy: NSApplication.ActivationPolicy = settings.showDockIcon ? .regular : .accessory
        NSApplication.shared.setActivationPolicy(policy)
    }

    // MARK: - Connection Lifecycle

    public func toggleConnection() {
        Task {
            if connectionState.isActive {
                await disconnect()
            } else {
                await connect()
            }
        }
    }

    public func connect() async {
        guard !connectionState.isActive else { return }
        guard let node = selectedNode else {
            connectionState = .error("请先添加并选择一个服务器节点")
            appendLog(.warn, "未配置服务器节点，无法启动连接")
            return
        }
        guard !node.serverHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            connectionState = .error("节点服务器地址为空")
            return
        }

        connectionState = .connecting
        metrics = RuntimeMetrics(connectedSince: Date(), activePaths: node.paths)

        let password = keychain.readNodePassword(for: node.id)
        let relayPassword = keychain.readRelayPassword(for: node.id)

        do {
            switch tunnelMode {
            case .systemProxy:
                try await startYamabikoSession(node: node, password: password, relayPassword: relayPassword, mode: .systemProxy)
                try systemProxyManager.enableSystemProxy(port: settings.socksListenPort)
                appendLog(.info, "已启用 macOS 系统代理 -> 127.0.0.1:\(settings.socksListenPort)")

            case .tunGlobal:
                systemProxyManager.restoreSystemProxyIfNeeded()
                if settings.tunBackend == .yamabiko {
                    try await startYamabikoSession(node: node, password: password, relayPassword: relayPassword, mode: .tunGlobal)
                } else {
                    guard let tunBin = processManager.resolveCoreBinary(named: "tsubasa-tun", settings: settings) else {
                        throw CoreManagerError.binaryNotFound("tsubasa-tun")
                    }
                    let plan = ConfigGenerator.buildTsubasaCLIPlan(node: node, password: password, mode: .tunGlobal, settings: settings)
                    try processManager.startElevatedViaAdminPrompt(binaryURL: tunBin, arguments: plan.arguments, passwordEnv: password)
                }

            case .udpPortForward:
                systemProxyManager.restoreSystemProxyIfNeeded()
                guard let clientBin = processManager.resolveCoreBinary(named: "tsubasa-client", settings: settings) else {
                    throw CoreManagerError.binaryNotFound("tsubasa-client")
                }
                let plan = ConfigGenerator.buildTsubasaCLIPlan(node: node, password: password, mode: .udpPortForward, settings: settings)
                try processManager.startRootless(binaryURL: clientBin, arguments: plan.arguments, environment: plan.environment)
            }

            connectionState = .connected
            startMetricsPolling()
        } catch {
            systemProxyManager.restoreSystemProxyIfNeeded()
            connectionState = .error(error.localizedDescription)
            appendLog(.error, error.localizedDescription)
        }
    }

    public func disconnect() async {
        connectionState = .disconnecting
        metricsTimer?.invalidate()
        metricsTimer = nil

        systemProxyManager.restoreSystemProxyIfNeeded()
        await processManager.stopAll(controlAPIClient: controlAPIClient, controlPort: settings.controlPort)

        activeConnections = []
        metrics = RuntimeMetrics()
        connectionState = .disconnected
        appendLog(.info, "隧道已断开，系统路由与代理状态已清理")
    }

    public func switchActiveNode(to node: NodeProfile) {
        selectedNodeID = node.id
        savePersistedState()
        guard connectionState.isActive else { return }
        Task {
            appendLog(.info, "正在切换节点至 \(node.name)…")
            await disconnect()
            try? await Task.sleep(nanoseconds: 250_000_000)
            await connect()
        }
    }

    public func installTUNLaunchDaemon() throws {
        guard let yamaBin = processManager.resolveCoreBinary(named: "yamabiko", settings: settings) else {
            throw CoreManagerError.binaryNotFound("yamabiko")
        }
        guard let node = selectedNode, !node.serverHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CoreManagerError.launchFailed("请先在「节点管理」中至少创建并选中一个有效节点。")
        }
        let password = keychain.readNodePassword(for: node.id)
        let relayPassword = keychain.readRelayPassword(for: node.id)
        let toml = ConfigGenerator.generateYamabikoTOML(
            node: node,
            password: password,
            relayChainPassword: relayPassword.isEmpty ? nil : relayPassword,
            mode: .tunGlobal,
            routing: routing,
            settings: settings,
            includePasswordInFile: true
        )
        try processManager.installOrReloadLaunchDaemon(yamabikoBinaryURL: yamaBin, tomlContent: toml)
        objectWillChange.send()
    }

    public func emergencyResetNetwork() {
        Task {
            await processManager.stopAll(controlAPIClient: controlAPIClient, controlPort: settings.controlPort)
            systemProxyManager.emergencyResetAllProxies()
            connectionState = .disconnected
            metrics = RuntimeMetrics()
            appendLog(.warn, "已执行一键网络急救重置：已关闭全部网卡代理并刷新 macOS DNS 缓存")
        }
    }

    // MARK: - Node & Subscription CRUD

    public func saveNode(_ profile: NodeProfile, password: String, relayPassword: String) {
        if let idx = nodes.firstIndex(where: { $0.id == profile.id }) {
            nodes[idx] = profile
        } else {
            nodes.append(profile)
        }
        if selectedNodeID == nil {
            selectedNodeID = profile.id
        }
        try? keychain.saveNodePassword(password, for: profile.id)
        try? keychain.saveRelayPassword(relayPassword, for: profile.id)
        savePersistedState()
    }

    public func deleteNode(_ profile: NodeProfile) {
        nodes.removeAll { $0.id == profile.id }
        keychain.deleteSecrets(for: profile.id)
        if selectedNodeID == profile.id {
            selectedNodeID = nodes.first?.id
        }
        savePersistedState()
    }

    public func importTsubasaURI(_ uri: String) throws {
        let parsed = try TsubasaURIParser.parse(uri)
        saveNode(parsed.profile, password: parsed.password, relayPassword: parsed.relayChainPassword ?? "")
        appendLog(.info, "已导入节点：\(parsed.profile.name) (\(parsed.profile.formattedEndpoint))")
    }

    public func refreshSubscription(_ sub: SubscriptionSource) async {
        do {
            let fetched = try await subscriptionService.fetchNodes(from: sub.urlString, subscriptionID: sub.id)
            let oldNodes = nodes.filter { $0.subscriptionID == sub.id }
            for old in oldNodes {
                keychain.deleteSecrets(for: old.id)
            }
            nodes.removeAll { $0.subscriptionID == sub.id }

            for item in fetched {
                nodes.append(item.profile)
                try? keychain.saveNodePassword(item.password, for: item.profile.id)
                try? keychain.saveRelayPassword(item.relayChainPassword ?? "", for: item.profile.id)
            }
            if selectedNodeID == nil || !nodes.contains(where: { $0.id == selectedNodeID }) {
                selectedNodeID = nodes.first?.id
            }

            if let idx = subscriptions.firstIndex(where: { $0.id == sub.id }) {
                subscriptions[idx].lastUpdated = Date()
                subscriptions[idx].lastNodeCount = fetched.count
            }
            savePersistedState()
            appendLog(.info, "订阅「\(sub.name)」更新成功，共获取 \(fetched.count) 个节点")
        } catch {
            appendLog(.error, "订阅「\(sub.name)」更新失败：\(error.localizedDescription)")
        }
    }

    public func downloadOfficialCores() {
        guard !isDownloadingCores else { return }
        isDownloadingCores = true
        coreDownloadMessage = "准备下载…"

        Task {
            do {
                try await coreInstaller.downloadLatestOfficialCores { [weak self] msg in
                    Task { @MainActor in
                        self?.coreDownloadMessage = msg
                        self?.appendLog(.info, msg)
                    }
                }
                refreshInstalledCoreStatus()
            } catch {
                coreDownloadMessage = error.localizedDescription
                appendLog(.error, error.localizedDescription)
            }
            isDownloadingCores = false
        }
    }

    // MARK: - Persistence & Helpers

    public func savePersistedState() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        try? encoder.encode(nodes).write(to: appSupportDir.appendingPathComponent("nodes.json"), options: .atomic)
        try? encoder.encode(routing).write(to: appSupportDir.appendingPathComponent("routing.json"), options: .atomic)
        try? encoder.encode(subscriptions).write(to: appSupportDir.appendingPathComponent("subscriptions.json"), options: .atomic)
        try? encoder.encode(settings).write(to: appSupportDir.appendingPathComponent("settings.json"), options: .atomic)

        let meta: [String: String] = [
            "selectedNodeID": selectedNodeID?.uuidString ?? "",
            "tunnelMode": tunnelMode.rawValue
        ]
        try? encoder.encode(meta).write(to: appSupportDir.appendingPathComponent("session-state.json"), options: .atomic)
    }

    private func loadPersistedState() {
        let decoder = JSONDecoder()
        if let data = try? Data(contentsOf: appSupportDir.appendingPathComponent("nodes.json")),
           let decoded = try? decoder.decode([NodeProfile].self, from: data) {
            self.nodes = decoded
        }
        if let data = try? Data(contentsOf: appSupportDir.appendingPathComponent("routing.json")),
           let decoded = try? decoder.decode(RoutingSettings.self, from: data) {
            self.routing = decoded
        }
        if let data = try? Data(contentsOf: appSupportDir.appendingPathComponent("subscriptions.json")),
           let decoded = try? decoder.decode([SubscriptionSource].self, from: data) {
            self.subscriptions = decoded
        }
        if let data = try? Data(contentsOf: appSupportDir.appendingPathComponent("settings.json")),
           let decoded = try? decoder.decode(AppSettings.self, from: data) {
            self.settings = decoded
        }
        if let data = try? Data(contentsOf: appSupportDir.appendingPathComponent("session-state.json")),
           let meta = try? decoder.decode([String: String].self, from: data) {
            if let idStr = meta["selectedNodeID"], let uuid = UUID(uuidString: idStr) {
                self.selectedNodeID = uuid
            }
            if let rawMode = meta["tunnelMode"], let mode = TunnelMode(rawValue: rawMode) {
                self.tunnelMode = mode
            }
        }
        if selectedNodeID == nil {
            selectedNodeID = nodes.first?.id
        }
    }

    private func startYamabikoSession(
        node: NodeProfile,
        password: String,
        relayPassword: String,
        mode: TunnelMode
    ) async throws {
        guard let yamaBin = processManager.resolveCoreBinary(named: "yamabiko", settings: settings) else {
            throw CoreManagerError.binaryNotFound("yamabiko")
        }

        let runtimeDir = appSupportDir.appendingPathComponent("runtime", isDirectory: true)
        try FileManager.default.createDirectory(at: runtimeDir, withIntermediateDirectories: true)
        let configURL = runtimeDir.appendingPathComponent("yamabiko.runtime.toml")

        if mode == .systemProxy {
            let toml = ConfigGenerator.generateYamabikoTOML(
                node: node,
                password: password,
                relayChainPassword: relayPassword.isEmpty ? nil : relayPassword,
                mode: .systemProxy,
                routing: routing,
                settings: settings,
                includePasswordInFile: false
            )
            try Data(toml.utf8).write(to: configURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configURL.path)

            var env = ProcessInfo.processInfo.environment
            env["TSUBASA_PASSWORD"] = password
            try processManager.startRootless(binaryURL: yamaBin, arguments: ["-config", configURL.path], environment: env)
        } else {
            let toml = ConfigGenerator.generateYamabikoTOML(
                node: node,
                password: password,
                relayChainPassword: relayPassword.isEmpty ? nil : relayPassword,
                mode: .tunGlobal,
                routing: routing,
                settings: settings,
                includePasswordInFile: true
            )
            if processManager.isLaunchDaemonInstalled {
                try processManager.installOrReloadLaunchDaemon(yamabikoBinaryURL: yamaBin, tomlContent: toml)
            } else {
                try Data(toml.utf8).write(to: configURL, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configURL.path)
                try processManager.startElevatedViaAdminPrompt(
                    binaryURL: yamaBin,
                    arguments: ["-config", configURL.path],
                    passwordEnv: password
                )
            }
        }
    }

    private func bindProcessCallbacks() {
        processManager.onLogLine = { [weak self] level, line in
            guard let self else { return }
            TelemetryLogParser.enrich(metrics: &self.metrics, fromLogLine: line)
            self.appendLog(level, line)
        }

        processManager.onUnexpectedExit = { [weak self] status in
            guard let self else { return }
            if self.connectionState == .connected || self.connectionState == .connecting {
                self.systemProxyManager.restoreSystemProxyIfNeeded()
                self.connectionState = .error("内核进程已退出 (代码 \(status))")
                self.appendLog(.error, "内核进程意外退出，退出码：\(status)")
            }
        }
    }

    private func startMetricsPolling() {
        metricsTimer?.invalidate()
        lastPollDate = Date()
        metricsTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.pollControlAPI()
            }
        }
    }

    private func pollControlAPI() async {
        guard connectionState == .connected else { return }
        guard tunnelMode == .systemProxy || (tunnelMode == .tunGlobal && settings.tunBackend == .yamabiko) else {
            return
        }

        let now = Date()
        let elapsed = now.timeIntervalSince(lastPollDate)
        lastPollDate = now

        if let snap = await controlAPIClient.fetchStatusSnapshot(
            controlPort: settings.controlPort,
            metricsPort: settings.metricsPort,
            previousTotalUp: metrics.totalUploadBytes,
            previousTotalDown: metrics.totalDownloadBytes,
            elapsedSeconds: elapsed,
            existing: metrics
        ) {
            self.metrics = snap
        }

        self.activeConnections = await controlAPIClient.fetchConnections(controlPort: settings.controlPort)
    }

    public func appendLog(_ level: LogLevel, _ message: String) {
        logs.append(LogEntry(level: level, message: message))
        if logs.count > 600 {
            logs.removeFirst(logs.count - 600)
        }
    }
}
