import Foundation

enum QuickAction: String {
    case resume = "com.er1nz.Anipad.resume"
    case search = "com.er1nz.Anipad.search"
    case catalog = "com.er1nz.Anipad.catalog"
    case bookmarks = "com.er1nz.Anipad.bookmarks"

    static func catalogURL(query: String? = nil) -> URL {
        var parts = URLComponents(string: Domains.home + "/catalog")!
        if let text = query?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            parts.queryItems = [URLQueryItem(name: "q", value: text)]
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        return parts.url!
    }
}

enum HistoryPolicy {
    static var hideHentai: Bool {
        get { UserDefaults.standard.bool(forKey: "history.hideHentai") }
        set { UserDefaults.standard.set(newValue, forKey: "history.hideHentai") }
    }
    static var hideSlash: Bool {
        get { UserDefaults.standard.bool(forKey: "history.hideSlash") }
        set { UserDefaults.standard.set(newValue, forKey: "history.hideSlash") }
    }
    static func allows(_ url: URL, privateWindow: Bool = false) -> Bool {
        guard !privateWindow, let host = LinkPolicy.secureHost(url) else { return false }
        switch host {
        case LinkPolicy.hentai: return !hideHentai
        case LinkPolicy.slash, "v2.shlib.life": return !hideSlash
        default: return LinkPolicy.sites.contains(host)
        }
    }
}

enum SessionPages {
    private static let store = UserDefaults.standard
    private static let pagesKey = "session.pages"
    private static let watchKey = "session.watch"
    static var enabled: Bool {
        get { store.bool(forKey: "session.restore") }
        set {
            store.set(newValue, forKey: "session.restore")
            if !newValue { store.removeObject(forKey: pagesKey) }
        }
    }

    static func save(_ url: URL, window: String) {
        guard enabled, HistoryPolicy.allows(url), let link = LinkPolicy.clean(url) else { return }
        var pages = store.dictionary(forKey: pagesKey) as? [String: String] ?? [:]
        pages[window] = link.absoluteString
        store.set(pages, forKey: pagesKey)
    }

    static func restored(window: String) -> URL? {
        guard enabled, let raw = store.dictionary(forKey: pagesKey)?[window] as? String,
              let url = URL(string: raw), HistoryPolicy.allows(url) else { return nil }
        return LinkPolicy.clean(url)
    }

    static func prune(openWindows: Set<String>) {
        guard let pages = store.dictionary(forKey: pagesKey) as? [String: String] else { return }
        store.set(pages.filter { openWindows.contains($0.key) }, forKey: pagesKey)
    }

    static func rememberPlayback(_ url: URL) {
        guard let link = LinkPolicy.clean(url), isWatchPage(link) else { return }
        store.set(link.absoluteString, forKey: watchKey)
    }

    static func isWatchPage(_ url: URL) -> Bool {
        Domains.isAnimeLib(url) && url.path.contains("/anime/") && url.lastPathComponent == "watch"
    }

    static var lastWatch: URL? {
        let history = store.stringArray(forKey: "history") ?? []
        let candidates = [store.string(forKey: watchKey)].compactMap { $0 } + history
        for raw in candidates {
            if let url = URL(string: raw), let link = LinkPolicy.clean(url), isWatchPage(link) { return Domains.savedLink(link) }
        }
        return nil
    }

    static func clear() {
        store.removeObject(forKey: pagesKey)
        store.removeObject(forKey: watchKey)
        store.removeObject(forKey: PlaybackProgress.storageKey)
    }
}

struct PlaybackProgress {
    static let storageKey = "session.progress"
    let key: String
    private var checked = false
    private var awaitingSeek = false

    init?(_ url: URL?, number: String?) {
        guard let url = url.flatMap(LinkPolicy.clean), SessionPages.isWatchPage(url) else { return nil }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        if let id = query?.first(where: { $0.name == "episode" })?.value {
            key = url.path + "?episode=" + id
        } else if let number = number, !number.isEmpty {
            key = url.path + "#" + number
        } else { return nil }
    }

    private var records: [String: [Double]] {
        UserDefaults.standard.dictionary(forKey: Self.storageKey) as? [String: [Double]] ?? [:]
    }

    mutating func target(position: Double, duration: Double) -> Double? {
        guard position.isFinite, position >= 0, (30...86400).contains(duration) else { return nil }
        if position > 3 { awaitingSeek = false }
        guard !checked else { return nil }
        checked = true
        guard position <= 3, let record = records[key], record.count == 3,
              abs(record[1] - duration) <= 3, record[0] >= 10, record[0] < duration - 10 else { return nil }
        awaitingSeek = true
        return record[0]
    }

    func save(position: Double, duration: Double) {
        guard checked, !awaitingSeek, (30...86400).contains(duration),
              position.isFinite, position >= 10, position <= duration else { return }
        var saved = records
        if position >= duration - 10 {
            guard saved.removeValue(forKey: key) != nil else { return }
        } else {
            saved[key] = [position, duration, Date().timeIntervalSince1970]
            if saved.count > 100, let oldest = saved.min(by: { ($0.value.last ?? 0) < ($1.value.last ?? 0) }) {
                saved.removeValue(forKey: oldest.key)
            }
        }
        UserDefaults.standard.set(saved, forKey: Self.storageKey)
    }
}
