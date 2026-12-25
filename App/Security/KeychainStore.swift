import Foundation
import Security

enum KeychainError: LocalizedError {
    case unexpectedStatus(OSStatus)
    case invalidStoredKey

    var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return "Errore Keychain (codice \(status))."
        case .invalidStoredKey:
            return "La Auth Key salvata nel Keychain non ha lunghezza valida (16 byte)."
        }
    }
}

/// Archivio esclusivo della Auth Key nel Keychain iOS.
/// Non usa `kSecAttrAccessGroup` personalizzati cosi' funziona anche con Apple ID gratuito (sideloading).
struct KeychainStore {
    private let service = "com.personal.band11face.authkey"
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

        // Elimina eventuale voce precedente prima di inserire la nuova.
        SecItemDelete(baseQuery as CFDictionary)

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = key
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    func loadAuthKey() throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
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

    func deleteAuthKey() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    func hasAuthKey() -> Bool {
        (try? loadAuthKey()) != nil
    }
}
