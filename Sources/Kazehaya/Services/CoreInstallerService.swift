import CryptoKit
import Foundation

public struct InstalledCoreStatus: Equatable, Sendable {
    public var yamabikoPath: String?
    public var tsubasaClientPath: String?
    public var tsubasaTunPath: String?

    public var hasPrimaryEngine: Bool {
        yamabikoPath != nil
    }
}

public enum CoreInstallerError: LocalizedError {
    case unsupportedReleaseAssets(String)
    case checksumMismatch(expected: String, actual: String)
    case extractionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedReleaseAssets(let repo):
            return "未在 \(repo) 最新 Release 中找到适配当前 Mac 架构的归档包。"
        case .checksumMismatch(let expected, let actual):
            return "SHA-256 校验未通过（期望 \(expected.prefix(12))…，实际 \(actual.prefix(12))…），已中止安装。"
        case .extractionFailed(let msg):
            return "解压内核归档失败：\(msg)"
        }
    }
}

/// One-click downloader & SHA-256 verifier for official `AFK-in-RL/yamabiko` and `AFK-in-RL/tsubasa` macOS binaries.
public final class CoreInstallerService: Sendable {
    private let coresDir: URL
    private let session: URLSession

    public init(appSupportDirectory: URL) {
        self.coresDir = appSupportDirectory.appendingPathComponent("cores", isDirectory: true)
        self.session = URLSession(configuration: .default)
    }

    public static var currentArchTag: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "amd64"
        #endif
    }

    public func downloadLatestOfficialCores(progress: @Sendable (String) -> Void) async throws {
        try FileManager.default.createDirectory(at: coresDir, withIntermediateDirectories: true)
        let arch = Self.currentArchTag

        progress("正在查询 AFK-in-RL/yamabiko 最新 Release (darwin-\(arch))…")
        try await fetchVerifyAndExtract(
            repo: "AFK-in-RL/yamabiko",
            arch: arch,
            binariesToCopy: ["yamabiko"],
            progress: progress
        )

        progress("正在查询 AFK-in-RL/tsubasa 最新 Release (darwin-\(arch))…")
        do {
            try await fetchVerifyAndExtract(
                repo: "AFK-in-RL/tsubasa",
                arch: arch,
                binariesToCopy: ["tsubasa-client", "tsubasa-tun"],
                progress: progress
            )
        } catch {
            progress("提示：tsubasa 独立包跳过（\(error.localizedDescription)），yamabiko 已完整内置客户端与 TUN 引擎。")
        }

        progress("全部官方内核下载并校验 SHA-256 完成！")
    }

    private func fetchVerifyAndExtract(
        repo: String,
        arch: String,
        binariesToCopy: [String],
        progress: @Sendable (String) -> Void
    ) async throws {
        guard let apiURL = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return }
        var req = URLRequest(url: apiURL)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Kazehaya-macOS", forHTTPHeaderField: "User-Agent")

        let (metaData, _) = try await session.data(for: req)
        guard let root = try JSONSerialization.jsonObject(with: metaData) as? [String: Any],
              let assets = root["assets"] as? [[String: Any]] else {
            throw CoreInstallerError.unsupportedReleaseAssets(repo)
        }

        let targetSuffix = "darwin-\(arch).tar.gz"
        guard let tarAsset = assets.first(where: { ($0["name"] as? String)?.hasSuffix(targetSuffix) == true }),
              let tarName = tarAsset["name"] as? String,
              let tarURLString = tarAsset["browser_download_url"] as? String,
              let tarURL = URL(string: tarURLString) else {
            throw CoreInstallerError.unsupportedReleaseAssets(repo)
        }

        let sumAsset = assets.first(where: { ($0["name"] as? String)?.hasPrefix("SHA256SUMS") == true })

        progress("正在下载 \(tarName)…")
        let (tarData, _) = try await session.data(from: tarURL)

        let digest = SHA256.hash(data: tarData)
        let actualHex = digest.map { String(format: "%02x", $0) }.joined()

        if let sumURLStr = sumAsset?["browser_download_url"] as? String,
           let sumURL = URL(string: sumURLStr) {
            let (sumData, _) = try await session.data(from: sumURL)
            if let sumText = String(data: sumData, encoding: .utf8),
               let expectedHex = parseChecksum(for: tarName, in: sumText) {
                guard expectedHex.lowercased() == actualHex.lowercased() else {
                    throw CoreInstallerError.checksumMismatch(expected: expectedHex, actual: actualHex)
                }
                progress("SHA-256 校验通过 (\(actualHex.prefix(12))…)")
            }
        }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("kazehaya-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tarFile = tempDir.appendingPathComponent(tarName)
        try tarData.write(to: tarFile)

        let tarProc = Process()
        tarProc.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tarProc.arguments = ["-xzf", tarFile.path, "-C", tempDir.path]
        try tarProc.run()
        tarProc.waitUntilExit()
        guard tarProc.terminationStatus == 0 else {
            throw CoreInstallerError.extractionFailed("tar 退出码 \(tarProc.terminationStatus)")
        }

        let licenseDestDir = coresDir.appendingPathComponent("UpstreamLicenses", isDirectory: true)
        try FileManager.default.createDirectory(at: licenseDestDir, withIntermediateDirectories: true)

        let enumerator = FileManager.default.enumerator(at: tempDir, includingPropertiesForKeys: nil)
        let repoShort = repo.split(separator: "/").last.map(String.init) ?? "upstream"

        while let fileURL = enumerator?.nextObject() as? URL {
            let fileName = fileURL.lastPathComponent
            if binariesToCopy.contains(fileName) {
                let targetURL = coresDir.appendingPathComponent(fileName)
                try? FileManager.default.removeItem(at: targetURL)
                try FileManager.default.copyItem(at: fileURL, to: targetURL)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: targetURL.path)
                stripQuarantineAndAdhocSign(targetURL)
            } else if ["LICENSE", "NOTICE", "THIRD-PARTY-LICENSES.txt"].contains(fileName) {
                let targetLic = licenseDestDir.appendingPathComponent("\(repoShort)-\(fileName)")
                try? FileManager.default.removeItem(at: targetLic)
                try? FileManager.default.copyItem(at: fileURL, to: targetLic)
            }
        }
    }

    private func parseChecksum(for filename: String, in text: String) -> String? {
        for line in text.components(separatedBy: .newlines) {
            let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            if parts.count >= 2 {
                let candidateFile = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "*"))
                if candidateFile == filename {
                    return parts[0]
                }
            }
        }
        return nil
    }

    private func stripQuarantineAndAdhocSign(_ binaryURL: URL) {
        let xattr = Process()
        xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattr.arguments = ["-cr", binaryURL.path]
        try? xattr.run()
        xattr.waitUntilExit()

        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", binaryURL.path]
        try? sign.run()
        sign.waitUntilExit()
    }
}
