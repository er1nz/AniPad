import Foundation

enum WatchSocket {
    static let serverKey = "watchParty.server"
    static let defaultServer = "wss://anipad-watch.onrender.com/ws"

    static func serverAddress(in defaults: UserDefaults = .standard) -> String {
        guard let saved = defaults.string(forKey: serverKey), !saved.isEmpty else { return defaultServer }
        return saved
    }

    static func endpoint(_ text: String) -> URL? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: value),
              ["https", "wss"].contains(parts.scheme?.lowercased() ?? ""),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil, (1...65535).contains(parts.port ?? 443),
              let url = parts.url else { return nil }
        parts.scheme = "wss"
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        parts.path = path.isEmpty ? "/ws" : "/" + path + (url.lastPathComponent == "ws" ? "" : "/ws")
        return parts.url
    }

    static func message(_ fields: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self)
    }
}

struct WatchRoom: Codable {
    let code: String
    let url: URL
    let position: Double
    let playing: Bool
    let revision: Int

    static func episode(_ url: URL?) -> URL? {
        guard let url = url, let clean = Domains.rewrite(url, to: "animelib.org"),
              var parts = URLComponents(url: clean, resolvingAgainstBaseURL: false),
              parts.percentEncodedPath.range(of: #"^/ru/anime/[A-Za-z0-9_-]+/watch$"#, options: .regularExpression) != nil
        else { return nil }
        let items = (parts.queryItems ?? []).filter { ["episode", "team", "translation_type"].contains($0.name) }
        guard items.contains(where: { $0.name == "episode" }), Set(items.map(\.name)).count == items.count else { return nil }
        parts.queryItems = items.sorted { $0.name < $1.name }
        return parts.url
    }

    static func sameEpisode(_ a: URL, _ b: URL) -> Bool {
        // Canonical links always put episode first. Players may choose a different dubbing.
        a.path == b.path && a.query?.split(separator: "&").first == b.query?.split(separator: "&").first
    }

    static func validCode(_ code: String) -> Bool {
        code.utf8.count == 10 && code.utf8.allSatisfy { (65...90).contains($0) || (48...57).contains($0) }
    }

    var valid: Bool {
        Self.validCode(code) && revision > 0 && (0...604800).contains(position) && Self.episode(url) == url
    }
}

struct WatchSync {
    struct Sample {
        let position: Double
        let playing: Bool
    }
    enum Action: Equatable {
        case open(URL), send(URL, Double, Bool), apply(Double?, Bool?), synced, waiting, leave
    }
    private var revision = 0
    private var previous: Sample?
    private var sampledAt = 0.0
    private var opening: URL?
    private var deadline = 0.0

    private(set) var snapshot: WatchRoom?
    private(set) var receivedAt = 0.0
    private(set) var pendingSince: Double?

    mutating func receive(_ state: WatchRoom, now: Double) -> Bool {
        guard state.valid else { return false }
        if let room = snapshot {
            guard state.code == room.code, state.url.path == room.url.path,
                  state.revision >= room.revision else { return false }
            if state.revision == room.revision {
                guard state.url == room.url, state.playing == room.playing else { return false }
            } else {
                // A second local pause or seek can arrive before the first command is acknowledged.
                if let sent = pendingSince, let last = previous, state.url == room.url,
                   state.playing == last.playing, state.revision - room.revision == 1,
                   abs(state.position - last.position) <= 0.35 {
                    revision = state.revision
                    sampledAt = sent
                }
                pendingSince = nil
            }
        }
        snapshot = state
        receivedAt = now
        return true
    }

    mutating func action(page: URL?, sample: Sample?, now: Double) -> Action? {
        guard let state = snapshot, pendingSince == nil else { return nil }
        let elapsed = state.playing ? max(0, now - receivedAt) : 0
        let room = WatchRoom(code: state.code, url: state.url, position: state.position + elapsed,
                             playing: state.playing, revision: state.revision)
        let result = step(room, page: page, sample: sample, now: now)
        if case .send = result { pendingSince = now }
        return result
    }

    mutating func step(_ room: WatchRoom, page: URL?, sample: Sample?, now: Double) -> Action {
        let changed = room.revision != revision
        let first = revision == 0
        revision = room.revision
        if let page = page, WatchRoom.sameEpisode(page, room.url) {
            opening = nil
        } else {
            previous = nil
            if let opening = opening, WatchRoom.sameEpisode(opening, room.url) {
                return now < deadline ? .waiting : .leave
            }
            if !first && opening == nil && page?.path != room.url.path { return .leave }
            if !changed, let page = page {
                return .send(page, 0, sample?.playing ?? room.playing)
            }
            opening = room.url
            deadline = now + 30
            return .open(room.url)
        }
        guard let sample = sample else {
            previous = nil
            return .waiting
        }
        // Only publish changes observed since a confirmed local sample. Never echo a remote seek.
        if !changed, let last = previous {
            let expected = last.position + (last.playing ? now - sampledAt : 0)
            if sample.playing != last.playing || abs(sample.position - expected) > 1.25 {
                previous = sample
                sampledAt = now
                return .send(room.url, sample.position, sample.playing)
            }
        }
        let seek = abs(room.position - sample.position) > (room.playing ? 1.25 : 0.35)
        let toggle = room.playing != sample.playing
        if seek || toggle {
            previous = nil
            return .apply(seek ? room.position : nil, toggle ? room.playing : nil)
        }
        previous = sample
        sampledAt = now
        return .synced
    }
}
