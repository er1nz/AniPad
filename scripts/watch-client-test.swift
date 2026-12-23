import Foundation

// Real URLSession transport with a controllable stand-in for Gecko's media callbacks.
@MainActor final class Site {
    let isPrivate = false
    var partyActive = true
    var sessionURL: URL?
    var partySample: WatchSync.Sample?
    lazy var party = WatchParty(site: self)
    func openLink(_ url: URL) {
        sessionURL = url
        partySample = .init(position: 0, playing: false)
    }
    func applyPartyPlayback(position: Double?, playing: Bool?) {
        guard let sample = partySample else { return }
        partySample = .init(position: position ?? sample.position, playing: playing ?? sample.playing)
    }
}

@main @MainActor struct WatchClientTest {
    static func wait(_ site: Site, for condition: () -> Bool) async throws {
        for _ in 0..<120 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        fatalError("Room timeout: \(site.party.status)")
    }

    static func main() async throws {
        let endpoint = URL(string: "ws://127.0.0.1:18765/ws")!
        let a = Site(), b = Site()
        defer { a.party.leave(); b.party.leave() }
        a.sessionURL = URL(string: "https://animelib.org/ru/anime/15--a/watch?episode=42")
        a.partySample = .init(position: 24, playing: false)
        a.party.connect(server: endpoint, code: nil)
        try await wait(a) { a.party.code != nil }
        b.party.connect(server: endpoint, code: a.party.code)
        try await wait(b) { b.partySample?.position == 24 }
        b.party.playbackChanged()
        b.partySample = .init(position: 90, playing: true)
        b.party.playbackChanged()
        try await wait(a) { a.partySample?.playing == true && (a.partySample?.position ?? 0) >= 90 }
        a.party.playbackChanged()
        a.partySample = .init(position: 92, playing: false)
        a.party.playbackChanged()
        try await wait(b) { b.partySample?.playing == false && b.partySample?.position == 92 }
        b.partyActive = false
        b.party.suspend()
        a.sessionURL = URL(string: "https://animelib.org/ru/anime/15--a/watch?episode=43")
        a.partySample = .init(position: 0, playing: false)
        a.party.playbackChanged()
        try await Task.sleep(nanoseconds: 300_000_000)
        b.partyActive = true
        try await wait(b) { b.sessionURL?.query == "episode=43" }
        assert(b.party.code == a.party.code && a.party.code != nil)
        print("Two Swift WebSocket clients: join, play, seek, pause, reconnect and episode change passed")
    }
}
