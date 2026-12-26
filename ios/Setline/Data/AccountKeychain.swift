import Foundation
import Security

/// Keeps the signed-in session between launches.
protocol AccountVault: Sendable {
    /// Nil when nothing is stored. Throws when the store cannot be read right now.
    func load() throws -> AccountSession?
    func save(_ session: AccountSession) throws
    func clear() throws
}

/// The iOS Keychain, limited to this device and excluded from iCloud Keychain and device transfers.
struct AccountKeychain: AccountVault {
    struct Failure: Error { let status: OSStatus }
    /// One entry per project, so changing projects never reuses a session.
    let account: String
    private let service = "com.setline.account"

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false, kSecUseDataProtectionKeychain as String: true]
    }

    func load() throws -> AccountSession? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 } as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw Failure(status: status) }
        return try? JSONDecoder().decode(AccountSession.self, from: data)
    }

    func save(_ session: AccountSession) throws {
        let values: [String: Any] = [kSecValueData as String: try JSONEncoder().encode(session),
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query.merging(values) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
