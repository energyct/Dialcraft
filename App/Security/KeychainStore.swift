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
        let attributes: [String: Any] = [
            kSecValueData as String: key,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery.merge(attributes) { _, new in new }
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainError.unexpectedStatus(addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw KeychainError.unexpectedStatus(updateStatus)
        }

        // Remove any stale legacy entry once the new service entry is persisted.
        let legacyQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: legacyService,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(legacyQuery as CFDictionary)
    }

    func loadAuthKey() throws -> Data? {
        if let current = try loadKey(forService: service) {
            return current
        }
        // Seamless migration fallback if reading under the legacy service name on an existing install.
        return try loadKey(forService: legacyService)
    }

    func deleteAuthKey() throws {
        var firstError: OSStatus?
        for svc in [service, legacyService] {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: svc,
                kSecAttrAccount as String: account,
            ]
            let status = SecItemDelete(query as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound && firstError == nil {
                firstError = status
            }
        }
        if let firstError {
            throw KeychainError.unexpectedStatus(firstError)
        }
    }

    func hasAuthKey() -> Bool {
        hasKey(forService: service) || hasKey(forService: legacyService)
    }

    private func hasKey(forService targetService: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: targetService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: false,
            kSecReturnAttributes as String: false,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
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
