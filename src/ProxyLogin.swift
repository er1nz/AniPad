import Foundation
import Security

struct ProxyLogin: Codable, Equatable {
    let username: String
    let password: String

    func isValid(for profile: NetworkProfile) -> Bool {
        guard profile.kind == "socks5" || profile.kind == "http" else { return false }
        if profile.kind == "http" && username.contains(":") { return false }
        let limit = profile.kind == "socks5" ? 255 : 1024
        return [username, password].allSatisfy {
            (1...limit).contains($0.utf8.count) && $0.rangeOfCharacter(from: .controlCharacters) == nil
        }
    }

    private static let service: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.er1nz.Anipad.proxy"
    ]
    private static func query(_ profile: NetworkProfile) -> [String: Any] {
        var query = service
        // Binding to the endpoint prevents a changed profile from reusing a different server's login.
        query[kSecAttrAccount as String] = "\(profile.id)|\(profile.kind)|\(profile.host.lowercased())|\(profile.port)"
        return query
    }

    func save(_ profile: NetworkProfile) -> Bool {
        guard isValid(for: profile), let data = try? JSONEncoder().encode(self) else { return false }
        var query = Self.query(profile)
        let values = [kSecValueData as String: data]
        let result = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        guard result == errSecItemNotFound else { return result == errSecSuccess }
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        query[kSecValueData as String] = data
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }
    static func read(_ profile: NetworkProfile) -> Self? {
        var request = query(profile)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let value = try? JSONDecoder().decode(Self.self, from: data),
              value.isValid(for: profile) else { return nil }
        return value
    }
    private static func delete(_ request: [String: Any]) -> Bool {
        let status = SecItemDelete(request as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
    static func remove(_ profile: NetworkProfile) -> Bool { delete(query(profile)) }
    static func removeAll() -> Bool { delete(service) }
}
