import Foundation
import Security

/// The keys the user gives for models, kept in the login keychain, one for each address.
enum KeyStore {
    private static let service = (Bundle.main.bundleIdentifier ?? "otto") + ".model-key"

    private static func query(_ address: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: address]
    }

    /// The key for `address`; empty when there is none.
    static func key(for address: String) -> String {
        var wanted = query(address)
        wanted[kSecReturnData] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(wanted as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Keeps `key` for `address`, or forgets the one there is when it is empty; whether that worked.
    @discardableResult static func keep(_ key: String, for address: String) -> Bool {
        SecItemDelete(query(address) as CFDictionary)
        guard !key.isEmpty else { return true }
        var item = query(address)
        item[kSecValueData] = Data(key.utf8)
        item[kSecAttrLabel] = "Otto: model key"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}
