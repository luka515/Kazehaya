import Foundation
import Security

public enum KeychainError: LocalizedError {
    case unexpectedStatus(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            if let message = SecCopyErrorMessageString(status, nil) as String? {
                return "钥匙串访问失败 (\(status)): \(message)"
            }
            return "钥匙串访问失败，错误码: \(status)"
        }
    }
}

/// Stores server & relay passwords inside macOS Keychain instead of plaintext JSON files.
public final class KeychainService: Sendable {
    public static let shared = KeychainService()
    private let serviceName = "com.luka515.kazehaya"

    public init() {}

    public func saveNodePassword(_ password: String, for nodeID: UUID) throws {
        try saveSecret(password, account: "node.\(nodeID.uuidString)")
    }

    public func readNodePassword(for nodeID: UUID) -> String {
        readSecret(account: "node.\(nodeID.uuidString)") ?? ""
    }

    public func saveRelayPassword(_ password: String, for nodeID: UUID) throws {
        if password.isEmpty {
            deleteSecret(account: "relay.\(nodeID.uuidString)")
        } else {
            try saveSecret(password, account: "relay.\(nodeID.uuidString)")
        }
    }

    public func readRelayPassword(for nodeID: UUID) -> String {
        readSecret(account: "relay.\(nodeID.uuidString)") ?? ""
    }

    public func deleteSecrets(for nodeID: UUID) {
        deleteSecret(account: "node.\(nodeID.uuidString)")
        deleteSecret(account: "relay.\(nodeID.uuidString)")
    }

    private func saveSecret(_ value: String, account: String) throws {
        let data = Data(value.utf8)
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account
        ]

        let status = SecItemCopyMatching(baseQuery as CFDictionary, nil)
        if status == errSecSuccess {
            let attributesToUpdate: [String: Any] = [
                kSecValueData as String: data
            ]
            let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributesToUpdate as CFDictionary)
            guard updateStatus == errSecSuccess else {
                throw KeychainError.unexpectedStatus(updateStatus)
            }
        } else if status == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainError.unexpectedStatus(addStatus)
            }
        } else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    private func readSecret(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private func deleteSecret(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
