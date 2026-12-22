import Foundation

public enum CoreManagerError: LocalizedError {
    case binaryNotFound(String)
    case adminAuthorizationCancelled
    case launchFailed(String)

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound(let name):
            return "未找到内核可执行文件 \(name)。请在「主面板 → 内核与系统」中一键下载或手动指定路径。"
        case .adminAuthorizationCancelled:
            return "已取消管理员密码授权，TUN 虚拟网卡未启动。"
        case .launchFailed(let detail):
            return "内核启动失败：\(detail)"
        }
    }
}

/// Parses verbose log lines emitted by `tsubasa` / `yamabiko` to extract sizing blackhole ranges, MTU, and FEC telemetry.
public enum TelemetryLogParser {
    public static func enrich(metrics: inout RuntimeMetrics, fromLogLine line: String) {
        let lower = line.lowercased()

        // Example patterns from tsubasa sizing / MTU probes: "mtu 1420", "drop range 1180..1240" / "1180-1240"
        if lower.contains("mtu") {
            let tokens = lower.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }
            for tok in tokens {
                if let val = Int(tok), (576...9000).contains(val) {
                    metrics.detectedMTU = val
                    break
                }
            }
        }

        if lower.contains("drop") && (lower.contains("size") || lower.contains("range") || lower.contains("..")) {
            if let matchRange = line.range(of: #"\b\d{3,4}\s*(?:-|\.{2}|to)\s*\d{3,4}\b"#, options: .regularExpression) {
                metrics.avoidedSizeRange = "\(line[matchRange]) B"
            }
        }

        if lower.contains("loss") {
            let pctMatches = matches(for: #"(\d+(?:\.\d+)?)\s*%"#, in: line)
            if pctMatches.count >= 2 {
                metrics.rawLossPercent = pctMatches[0]
                metrics.effectiveLossPercent = pctMatches[1]
            } else if pctMatches.count == 1 {
                metrics.rawLossPercent = pctMatches[0]
            }
        }
    }

    private static func matches(for pattern: String, in text: String) -> [Double] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: nsRange).compactMap { result in
            guard result.numberOfRanges > 1,
                  let r = Range(result.range(at: 1), in: text) else { return nil }
            return Double(text[r])
        }
    }
}

/// Manages lifecycle of rootless (`Process`) and elevated (`osascript` / `LaunchDaemon`) core processes.
@MainActor
public final class CoreProcessManager {
    public static let launchDaemonLabel = "com.luka515.kazehaya.yamabiko"
    public static let launchDaemonPlistPath = "/Library/LaunchDaemons/com.luka515.kazehaya.yamabiko.plist"
    public static let privilegedHelperDir = "/Library/PrivilegedHelperTools/Kazehaya"
    public static let privilegedConfigDir = "/Library/Application Support/Kazehaya"

    private let appSupportDir: URL
    private var childProcess: Process?
    private var elevatedPIDFile: URL
    private var elevatedLogFile: URL
    private var logTailTimer: Timer?
    private var lastElevatedLogOffset: UInt64 = 0

    public var onLogLine: ((LogLevel, String) -> Void)?
    public var onUnexpectedExit: ((Int32) -> Void)?

    public init(appSupportDirectory: URL) {
        self.appSupportDir = appSupportDirectory
        let runtimeDir = appSupportDirectory.appendingPathComponent("runtime", isDirectory: true)
        try? FileManager.default.createDirectory(at: runtimeDir, withIntermediateDirectories: true)
        self.elevatedPIDFile = runtimeDir.appendingPathComponent("elevated-core.pid")
        self.elevatedLogFile = runtimeDir.appendingPathComponent("elevated-core.log")
    }

    public func resolveCoreBinary(named name: String, settings: AppSettings) -> URL? {
        let customPath: String
        switch name {
        case "yamabiko": customPath = settings.customYamabikoPath
        case "tsubasa-client": customPath = settings.customTsubasaClientPath
        case "tsubasa-tun": customPath = settings.customTsubasaTunPath
        default: customPath = ""
        }

        var candidates: [URL] = []
        if !customPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            candidates.append(URL(fileURLWithPath: (customPath as NSString).expandingTildeInPath))
        }

        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("cores/\(name)"))
        }
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            candidates.append(execDir.appendingPathComponent(name))
        }

        candidates.append(appSupportDir.appendingPathComponent("cores/\(name)"))
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/\(name)"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/\(name)"))

        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    public var isLaunchDaemonInstalled: Bool {
        FileManager.default.fileExists(atPath: Self.launchDaemonPlistPath)
    }

    public func startRootless(
        binaryURL: URL,
        arguments: [String],
        environment: [String: String]
    ) throws {
        stopCurrentRootless()

        let process = Process()
        process.executableURL = binaryURL
        process.arguments = arguments
        process.environment = environment

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        attachPipeReader(outPipe, defaultLevel: .core)
        attachPipeReader(errPipe, defaultLevel: .core)

        process.terminationHandler = { [weak self] proc in
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            let code = proc.terminationStatus
            Task { @MainActor in
                guard let self else { return }
                if self.childProcess === proc {
                    self.childProcess = nil
                    self.onUnexpectedExit?(code)
                }
            }
        }

        do {
            try process.run()
            self.childProcess = process
            onLogLine?(.info, "已启动免提权内核 \(binaryURL.lastPathComponent) (PID: \(process.processIdentifier))")
        } catch {
            throw CoreManagerError.launchFailed(error.localizedDescription)
        }
    }

    /// Launches elevated TUN core via macOS Administrator prompt, storing config with `0600` permissions.
    public func startElevatedViaAdminPrompt(
        binaryURL: URL,
        arguments: [String],
        passwordEnv: String?
    ) throws {
        try? FileManager.default.removeItem(at: elevatedPIDFile)
        FileManager.default.createFile(atPath: elevatedLogFile.path, contents: nil, attributes: [.posixPermissions: 0o600])
        lastElevatedLogOffset = 0

        var cmdParts: [String] = []
        if let pw = passwordEnv, !pw.isEmpty {
            cmdParts.append("TSUBASA_PASSWORD=\(shellQuote(pw))")
        }
        cmdParts.append(shellQuote(binaryURL.path))
        for arg in arguments {
            cmdParts.append(shellQuote(arg))
        }

        let logQuoted = shellQuote(elevatedLogFile.path)
        let pidQuoted = shellQuote(elevatedPIDFile.path)
        let fullShell = "nohup \(cmdParts.joined(separator: " ")) > \(logQuoted) 2>&1 & echo $! > \(pidQuoted)"

        try runAppleScriptPrivileged(shellCommand: fullShell)
        startTailingElevatedLog()
        onLogLine?(.info, "已通过管理员授权启动 TUN 内核 (\(binaryURL.lastPathComponent))")
    }

    /// Installs a root-owned copy of `yamabiko` in `/Library/PrivilegedHelperTools/Kazehaya` so non-root files cannot hijack root execution.
    public func installOrReloadLaunchDaemon(yamabikoBinaryURL: URL, tomlContent: String) throws {
        let stagingTOML = appSupportDir.appendingPathComponent("runtime/staged-daemon.toml")
        try Data(tomlContent.utf8).write(to: stagingTOML, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stagingTOML.path)
        defer { try? FileManager.default.removeItem(at: stagingTOML) }

        let targetBin = "\(Self.privilegedHelperDir)/yamabiko"
        let targetConf = "\(Self.privilegedConfigDir)/yamabiko.toml"
        let targetLog = "/var/log/kazehaya-yamabiko.log"

        let plistXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(Self.launchDaemonLabel)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(targetBin)</string>
                <string>-config</string>
                <string>\(targetConf)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <false/>
            <key>StandardOutPath</key>
            <string>\(targetLog)</string>
            <key>StandardErrorPath</key>
            <string>\(targetLog)</string>
        </dict>
        </plist>
        """

        let stagingPlist = appSupportDir.appendingPathComponent("runtime/staged-daemon.plist")
        try Data(plistXML.utf8).write(to: stagingPlist, options: .atomic)
        defer { try? FileManager.default.removeItem(at: stagingPlist) }

        let script = [
            "mkdir -p \(shellQuote(Self.privilegedHelperDir)) \(shellQuote(Self.privilegedConfigDir))",
            "cp \(shellQuote(yamabikoBinaryURL.path)) \(shellQuote(targetBin))",
            "chown root:wheel \(shellQuote(targetBin))",
            "chmod 0755 \(shellQuote(targetBin))",
            "codesign --force --sign - \(shellQuote(targetBin)) >/dev/null 2>&1 || true",
            "cp \(shellQuote(stagingTOML.path)) \(shellQuote(targetConf))",
            "chown root:wheel \(shellQuote(targetConf))",
            "chmod 0600 \(shellQuote(targetConf))",
            "cp \(shellQuote(stagingPlist.path)) \(shellQuote(Self.launchDaemonPlistPath))",
            "chown root:wheel \(shellQuote(Self.launchDaemonPlistPath))",
            "chmod 0644 \(shellQuote(Self.launchDaemonPlistPath))",
            "launchctl bootout system \(shellQuote(Self.launchDaemonPlistPath)) >/dev/null 2>&1 || true",
            "launchctl bootstrap system \(shellQuote(Self.launchDaemonPlistPath))"
        ].joined(separator: " && ")

        try runAppleScriptPrivileged(shellCommand: script)
        onLogLine?(.info, "已安装并启动 LaunchDaemon 特权服务 (\(Self.launchDaemonLabel))")
    }

    public func uninstallLaunchDaemon() throws {
        let script = [
            "launchctl bootout system \(shellQuote(Self.launchDaemonPlistPath)) >/dev/null 2>&1 || true",
            "rm -f \(shellQuote(Self.launchDaemonPlistPath))",
            "rm -rf \(shellQuote(Self.privilegedHelperDir)) \(shellQuote(Self.privilegedConfigDir))"
        ].joined(separator: " && ")
        try runAppleScriptPrivileged(shellCommand: script)
        onLogLine?(.info, "已卸载 LaunchDaemon 特权服务并清理配置文件")
    }

    public func stopAll(controlAPIClient: ControlAPIClient, controlPort: Int) async {
        logTailTimer?.invalidate()
        logTailTimer = nil

        stopCurrentRootless()

        // Ask elevated yamabiko to gracefully clean up utun routes via local control endpoint first (no password prompt!)
        let quitAck = await controlAPIClient.requestGracefulQuit(controlPort: controlPort)
        if quitAck {
            try? await Task.sleep(nanoseconds: 450_000_000)
        }

        if let pidString = try? String(contentsOf: elevatedPIDFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           let pid = Int32(pidString), pid > 1 {
            if kill(pid, 0) == 0 {
                // Still alive (e.g. raw tsubasa-tun without HTTP control API) -> terminate cleanly
                _ = try? runAppleScriptPrivileged(shellCommand: "kill -TERM \(pid) >/dev/null 2>&1 || true")
            }
            try? FileManager.default.removeItem(at: elevatedPIDFile)
        }
    }

    private func stopCurrentRootless() {
        guard let proc = childProcess else { return }
        childProcess = nil
        if proc.isRunning {
            proc.terminate()
        }
    }

    private func attachPipeReader(_ pipe: Pipe, defaultLevel: LogLevel) {
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            guard let text = String(data: data, encoding: .utf8) else { return }
            let lines = text.components(separatedBy: .newlines).filter { !$0.isEmpty }
            Task { @MainActor in
                for line in lines {
                    self?.onLogLine?(defaultLevel, line)
                }
            }
        }
    }

    private func startTailingElevatedLog() {
        logTailTimer?.invalidate()
        logTailTimer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollElevatedLogFile()
            }
        }
    }

    private func pollElevatedLogFile() {
        guard let handle = try? FileHandle(forReadingFrom: elevatedLogFile) else { return }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: lastElevatedLogOffset)
            let data = try handle.readToEnd() ?? Data()
            guard !data.isEmpty else { return }
            lastElevatedLogOffset += UInt64(data.count)
            if let text = String(data: data, encoding: .utf8) {
                for line in text.components(separatedBy: .newlines) where !line.isEmpty {
                    onLogLine?(.core, line)
                }
            }
        } catch {
            return
        }
    }

    private func runAppleScriptPrivileged(shellCommand: String) throws {
        let escapedForAppleScript = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = "do shell script \"\(escapedForAppleScript)\" with administrator privileges"

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", source]
        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = Pipe()

        try proc.run()
        proc.waitUntilExit()

        if proc.terminationStatus != 0 {
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            if errText.contains("-128") || errText.lowercased().contains("canceled") || errText.lowercased().contains("cancelled") {
                throw CoreManagerError.adminAuthorizationCancelled
            }
            throw CoreManagerError.launchFailed(errText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func shellQuote(_ arg: String) -> String {
        "'" + arg.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
