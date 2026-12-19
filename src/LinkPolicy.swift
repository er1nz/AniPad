import Foundation

// Shared by the browser and the Share extension.
enum LinkPolicy {
    static let mirrorsStore = UserDefaults(suiteName: "group.com.er1nz.Anipad.runtime") ?? .standard
    static var animeHosts: [String] {
        let saved = mirrorsStore.stringArray(forKey: "network.officialMirrors") ?? []
        let extras = Set(saved.filter {
            $0 != "animelib.org" && $0 != "v3.animelib.org" && $0 != "v5.animelib.org" && validMirrorHost($0)
        })
        return ["animelib.org", "v3.animelib.org", "v5.animelib.org"] + Array(extras.sorted().prefix(12))
    }
    static func validMirrorHost(_ host: String) -> Bool {
        guard host.hasPrefix("v"), host.hasSuffix(".animelib.org") else { return host == "animelib.org" }
        let number = host.dropFirst().dropLast(".animelib.org".count)
        return (1...4).contains(number.count) && number.utf8.allSatisfy { (48...57).contains($0) }
    }
    static let manga = "mangalib.me"
    static let slash = "slashlib.me"
    static let ranobe = "ranobelib.me"
    static let hentai = "hentailib.me"
    static var sites: Set<String> { Set(animeHosts + [manga, slash, "v2.shlib.life", ranobe, hentai]) }

    static func canonicalHost(_ host: String) -> String {
        let host = host.lowercased()
        if host == "v2.shlib.life" { return slash }
        return validMirrorHost(host) ? "animelib.org" : host
    }

    static func secureHost(_ url: URL) -> String? {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443 else { return nil }
        return url.host?.lowercased()
    }

    static func clean(_ url: URL) -> URL? {
        guard let host = secureHost(url), sites.contains(host), url.absoluteString.utf8.count <= 4096,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let blocked = ["auth", "oauth", "oauth2", "callback", "login", "logout", "reset-password", "verify", "token"]
        // Foundation returns "/" as the first component of an absolute path.
        guard !url.pathComponents.dropFirst().contains(where: {
            blocked.contains($0.lowercased()) || $0 == ".." || $0.contains("/") || $0.contains("\\")
        }) else { return nil }
        parts.fragment = nil
        let keys = ["episode", "team", "translation_type", "page", "p"]
        let items = (parts.queryItems ?? []).filter { item in
            guard keys.contains(item.name), let value = item.value, (1...16).contains(value.count) else { return false }
            return value.utf8.allSatisfy { (48...57).contains($0) }
        }
        parts.queryItems = items.isEmpty ? nil : items
        return parts.url
    }
}
