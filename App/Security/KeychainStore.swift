import Foundation
import Security

enum KeychainError: LocalizedError {
    case unexpectedStatus(OSStatus)
    case invalidStoredKey

    var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return String(format: String(localized: "Keychain error (code %d)."), status)
        case .invalidStoredKey:
            return String(localized: "The saved Auth Key does not have a valid length (16 bytes).")
        }
    }
}

/// Exclusive Keychain storage for the 16-byte BLE Auth Key.
/// Uses no custom `kSecAttrAccessGroup` so free Apple ID sideloading works out of the box.
struct KeychainStore {
    private let service = "io.github.energyct.dialcraft.authkey"
    private let legacyService = "com.personal.band11face.authkey"
    private let account = "band11-default"

    func saveAuthKey(_ key: Data) throws {
        guard key.count == 16 else {
            throw KeychainError.invalidStoredKey
        }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]

        SecItemDelete(baseQuery as CFDictionary)

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = key
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    func loadAuthKey() throws -> Data? {
        if let current = try loadKey(forService: service) {
            return current
        }
        // Seamless migration fallback if reading under the legacy service name on an existing install.
        return try loadKey(forService: legacyService)
    }

    func deleteAuthKey() throws {
        for svc in [service, legacyService] {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: svc,
                kSecAttrAccount as String: account,
            ]
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw KeychainError.unexpectedStatus(status)
            }
        }
    }

    func hasAuthKey() -> Bool {
        (try? loadAuthKey()) != nil
    }

    private func loadKey(forService targetService: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: targetService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
        guard let data = result as? Data, data.count == 16 else {
            throw KeychainError.invalidStoredKey
        }
        return data
    }
}
