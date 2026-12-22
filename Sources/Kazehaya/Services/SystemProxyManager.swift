import Foundation

public struct NetworkServiceProxySnapshot: Codable, Sendable {
    public var serviceName: String
    public var socksEnabled: Bool
    public var socksServer: String
    public var socksPort: Int
    public var webEnabled: Bool
    public var webServer: String
    public var webPort: Int
    public var secureWebEnabled: Bool
    public var secureWebServer: String
    public var secureWebPort: Int
}

/// Manages macOS system SOCKS5 & HTTP/HTTPS proxy settings via `/usr/sbin/networksetup`
/// and stores a pre-connection backup so crash recovery or Emergency Reset can restore clean networking.
public final class SystemProxyManager: Sendable {
    private let networkSetupPath = "/usr/sbin/networksetup"
    private let backupFileURL: URL

    public init(appSupportDirectory: URL) {
        self.backupFileURL = appSupportDirectory.appendingPathComponent("proxy-snapshot.json")
    }

    public func listActiveNetworkServices() -> [String] {
        guard let output = runCommand(networkSetupPath, arguments: ["-listallnetworkservices"]) else {
            return []
        }
        return output
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { line in
                !line.isEmpty &&
                !line.hasPrefix("*") &&
                !line.lowercased().contains("asterisk") &&
                !line.lowercased().hasPrefix("tsubasa") &&
                !line.lowercased().hasPrefix("utun")
            }
    }

    public func enableSystemProxy(host: String = "127.0.0.1", port: Int) throws {
        let services = listActiveNetworkServices()
        var snapshots: [NetworkServiceProxySnapshot] = []

        for service in services {
            let socksInfo = parseProxyInfo(runCommand(networkSetupPath, arguments: ["-getsocksfirewallproxy", service]) ?? "")
            let webInfo = parseProxyInfo(runCommand(networkSetupPath, arguments: ["-getwebproxy", service]) ?? "")
            let secInfo = parseProxyInfo(runCommand(networkSetupPath, arguments: ["-getsecurewebproxy", service]) ?? "")

            snapshots.append(NetworkServiceProxySnapshot(
                serviceName: service,
                socksEnabled: socksInfo.enabled,
                socksServer: socksInfo.server,
                socksPort: socksInfo.port,
                webEnabled: webInfo.enabled,
                webServer: webInfo.server,
                webPort: webInfo.port,
                secureWebEnabled: secInfo.enabled,
                secureWebServer: secInfo.server,
                secureWebPort: secInfo.port
            ))

            // yamabiko's socks-listen port serves both SOCKS5 and HTTP-CONNECT
            _ = runCommand(networkSetupPath, arguments: ["-setsocksfirewallproxy", service, host, "\(port)"])
            _ = runCommand(networkSetupPath, arguments: ["-setsocksfirewallproxystate", service, "on"])
            _ = runCommand(networkSetupPath, arguments: ["-setwebproxy", service, host, "\(port)"])
            _ = runCommand(networkSetupPath, arguments: ["-setwebproxystate", service, "on"])
            _ = runCommand(networkSetupPath, arguments: ["-setsecurewebproxy", service, host, "\(port)"])
            _ = runCommand(networkSetupPath, arguments: ["-setsecurewebproxystate", service, "on"])
            _ = runCommand(networkSetupPath, arguments: [
                "-setproxybypassdomains", service,
                "127.0.0.1", "localhost", "::1", "*.local",
                "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"
            ])
        }

        if let encoded = try? JSONEncoder().encode(snapshots) {
            try? encoded.write(to: backupFileURL, options: .atomic)
        }
    }

    public func restoreSystemProxyIfNeeded() {
        guard FileManager.default.fileExists(atPath: backupFileURL.path),
              let data = try? Data(contentsOf: backupFileURL),
              let snapshots = try? JSONDecoder().decode([NetworkServiceProxySnapshot].self, from: data) else {
            return
        }

        for snap in snapshots {
            if snap.socksEnabled && !snap.socksServer.isEmpty && snap.socksPort > 0 {
                _ = runCommand(networkSetupPath, arguments: ["-setsocksfirewallproxy", snap.serviceName, snap.socksServer, "\(snap.socksPort)"])
                _ = runCommand(networkSetupPath, arguments: ["-setsocksfirewallproxystate", snap.serviceName, "on"])
            } else {
                _ = runCommand(networkSetupPath, arguments: ["-setsocksfirewallproxystate", snap.serviceName, "off"])
            }

            if snap.webEnabled && !snap.webServer.isEmpty && snap.webPort > 0 {
                _ = runCommand(networkSetupPath, arguments: ["-setwebproxy", snap.serviceName, snap.webServer, "\(snap.webPort)"])
                _ = runCommand(networkSetupPath, arguments: ["-setwebproxystate", snap.serviceName, "on"])
            } else {
                _ = runCommand(networkSetupPath, arguments: ["-setwebproxystate", snap.serviceName, "off"])
            }

            if snap.secureWebEnabled && !snap.secureWebServer.isEmpty && snap.secureWebPort > 0 {
                _ = runCommand(networkSetupPath, arguments: ["-setsecurewebproxy", snap.serviceName, snap.secureWebServer, "\(snap.secureWebPort)"])
                _ = runCommand(networkSetupPath, arguments: ["-setsecurewebproxystate", snap.serviceName, "on"])
            } else {
                _ = runCommand(networkSetupPath, arguments: ["-setsecurewebproxystate", snap.serviceName, "off"])
            }
        }

        try? FileManager.default.removeItem(at: backupFileURL)
    }

    /// One-click emergency reset: turns off SOCKS, HTTP, and HTTPS proxies on every active macOS interface and flushes DNS cache.
    public func emergencyResetAllProxies() {
        for service in listActiveNetworkServices() {
            _ = runCommand(networkSetupPath, arguments: ["-setsocksfirewallproxystate", service, "off"])
            _ = runCommand(networkSetupPath, arguments: ["-setwebproxystate", service, "off"])
            _ = runCommand(networkSetupPath, arguments: ["-setsecurewebproxystate", service, "off"])
        }
        try? FileManager.default.removeItem(at: backupFileURL)
        _ = runCommand("/usr/bin/dscacheutil", arguments: ["-flushcache"])
    }

    private func parseProxyInfo(_ text: String) -> (enabled: Bool, server: String, port: Int) {
        var enabled = false
        var server = ""
        var port = 0
        for line in text.components(separatedBy: .newlines) {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            switch parts[0].lowercased() {
            case "enabled":
                enabled = (parts[1].lowercased() == "yes")
            case "server":
                server = parts[1]
            case "port":
                port = Int(parts[1]) ?? 0
            default:
                break
            }
        }
        return (enabled, server, port)
    }

    private func runCommand(_ launchPath: String, arguments: [String]) -> String? {
        guard FileManager.default.isExecutableFile(atPath: launchPath) else { return nil }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: launchPath)
        proc.arguments = arguments
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}
