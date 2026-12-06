import Foundation
import Security

/// The Tuya cloud project setup signs in with, remembered so setup only asks once.
/// The region and Access ID go to cloud.json next to the plug list; the Access Secret goes to the Keychain.
public struct CloudAccount: Codable, Sendable {
    public var region: String
    public var clientID: String

    public init(region: String, clientID: String) {
        self.region = region
        self.clientID = clientID
    }
}

public enum Credentials {
    public static let url = Store.url.deletingLastPathComponent().appendingPathComponent("cloud.json")
    static let service = "Plugboard Tuya cloud"

    public static func load() -> (account: CloudAccount, secret: String)? {
        guard let data = try? Data(contentsOf: url),
              let account = try? JSONDecoder().decode(CloudAccount.self, from: data) else { return nil }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account.clientID,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let secretData = item as? Data, let secret = String(data: secretData, encoding: .utf8) else { return nil }
        return (account, secret)
    }

    public static func save(_ account: CloudAccount, secret: String) throws {
        forgetSecret()
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account.clientID,
            kSecAttrLabel as String: "Plugboard: Tuya Access Secret",
            kSecValueData as String: Data(secret.utf8),
        ]
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw TuyaError.protocolError("Couldn't save the secret to the Keychain (\(status))")
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(account).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public static func forget() {
        forgetSecret()
        try? FileManager.default.removeItem(at: url)
    }

    private static func forgetSecret() {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(query as CFDictionary)
    }
}
