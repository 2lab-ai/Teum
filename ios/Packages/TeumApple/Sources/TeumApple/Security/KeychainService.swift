import Foundation
import Security

/// Service for managing keychain operations
public final class KeychainService: KeychainServiceProtocol {
    public static let shared = KeychainService()

    private let serviceName = "com.mono.widget"

    private init() {}

    public func save(_ value: String, forKey key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key,
        ]
        let fields: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        // Preserve the old item if the device locks or an update fails.
        var status = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(fields) { _, new in new } as CFDictionary, nil)
        }
        if status != errSecSuccess {
            MonoLogger.app.error("Keychain save failed for key: \(key), status: \(status)")
        }
    }

    public func load(forKey key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let string = String(data: data, encoding: .utf8)
        else {
            if status != errSecItemNotFound {
                MonoLogger.app.error("Keychain load failed for key: \(key), status: \(status)")
            }
            return nil
        }

        return string
    }

    public func delete(forKey key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: key,
        ]

        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess, status != errSecItemNotFound {
            MonoLogger.app.error("Keychain delete failed for key: \(key), status: \(status)")
        }
    }

    /// Batch save multiple items efficiently
    public func saveBatch(_ items: [String: String]) {
        for (key, value) in items {
            save(value, forKey: key)
        }
    }

    /// Batch load multiple items efficiently
    public func loadBatch(keys: [String]) -> [String: String] {
        var results: [String: String] = [:]
        for key in keys {
            if let value = load(forKey: key) {
                results[key] = value
            }
        }
        return results
    }

    /// Clear all items for the service
    public func clearAll() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
        ]

        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Keychain Keys

public extension KeychainService {
    enum Keys {
        // Use BackupConfig for centralized key definitions
        static let githubToken = BackupConfig.KeychainKeys.githubToken
        static let githubSyncSeed = BackupConfig.KeychainKeys.githubSyncSeed
        static let githubUsername = BackupConfig.KeychainKeys.githubUsername
    }
}
