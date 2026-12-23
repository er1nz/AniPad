import Foundation

@main struct WatchPartyTests {
    static func main() throws {
        let endpoint = URL(string: "wss://example.org/ws")!
        let suite = "WatchPartyTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let builtIn = URL(string: "wss://anipad-watch.onrender.com/ws")!
        assert(WatchSocket.endpoint(WatchSocket.serverAddress(in: defaults)) == builtIn)
        defaults.set(endpoint.absoluteString, forKey: "watchParty.server")
        assert(WatchSocket.endpoint(WatchSocket.serverAddress(in: defaults)) == endpoint)
        defaults.removeObject(forKey: WatchSocket.serverKey)
        assert(WatchSocket.endpoint(WatchSocket.serverAddress(in: defaults)) == builtIn)
        assert(WatchSocket.endpoint(" https://example.org/ ") == endpoint)
        assert(WatchSocket.endpoint(endpoint.absoluteString) == endpoint)
        assert(WatchSocket.endpoint("wss://example.org/party/")?.path == "/party/ws")
        for bad in ["http://example.org", "ws://example.org", "https://x@y.org", "wss://x.org?token=y", "wss://x.org/#code"] {
            assert(WatchSocket.endpoint(bad) == nil)
        }
        let page = URL(string: "https://animelib.org/ru/anime/15--a/watch?episode=42&team=3")!
        let next = URL(string: "https://animelib.org/ru/anime/15--a/watch?episode=43")!
        let other = URL(string: "https://animelib.org/ru/anime/999/watch?episode=42")!
        let mirror = URL(string: "https://v3.animelib.org/ru/anime/15--a/watch?team=3&token=secret&episode=42#x")!
        assert(WatchRoom.episode(mirror) == page)
        assert(WatchRoom.episode(URL(string: "https://animelib.org/ru/anime/15/watch")) == nil)
        assert(WatchRoom.episode(URL(string: "https://evil.example/ru/anime/15/watch?episode=42")) == nil)
        assert(WatchRoom.episode(URL(string: page.absoluteString + "&episode=43")) == nil)
        assert(!WatchRoom.validCode("ABCDEFGHI?"))
        let data = Data(#"{"code":"A123456789","url":"https://animelib.org/ru/anime/15--a/watch?episode=42&team=3","revision":1,"playing":true,"position":20}"#.utf8)
        let room = try JSONDecoder().decode(WatchRoom.self, from: data)
        assert(room.valid)
        let paused = WatchRoom(code: room.code, url: page, position: 21, playing: false, revision: 2)
        let switched = WatchRoom(code: room.code, url: next, position: 0, playing: true, revision: 3)
        let play = WatchSync.Sample(position: 20, playing: true)
        let pause = WatchSync.Sample(position: 21, playing: false)
        var stream = WatchSync()
        assert(stream.receive(room, now: 0))
        assert(stream.action(page: page, sample: play, now: 0) == .synced)
        assert(stream.action(page: page, sample: .init(position: 31, playing: true), now: 11) == .synced)
        assert(stream.action(page: page, sample: pause, now: 11.1) == .send(page, 21, false))
        assert(stream.action(page: page, sample: pause, now: 11.2) == nil)
        var rapid = stream
        assert(rapid.receive(paused, now: 11.3))
        assert(rapid.action(page: page, sample: .init(position: 21, playing: true), now: 11.4) == .send(page, 21, true))
        assert(stream.receive(paused, now: 11.3))
        assert(stream.action(page: page, sample: pause, now: 11.4) == .synced)
        assert(!stream.receive(room, now: 12))
        assert(!stream.receive(WatchRoom(code: room.code, url: other, position: 0, playing: true, revision: 3), now: 13))
        var host = WatchSync(), guest = WatchSync()
        assert(host.step(room, page: page, sample: play, now: 0) == .synced)
        assert(guest.step(room, page: nil, sample: nil, now: 0) == .open(page))
        assert(guest.step(room, page: other, sample: nil, now: 0.5) == .waiting)
        assert(guest.step(room, page: page, sample: play, now: 0.7) == .synced)
        assert(host.step(room, page: page, sample: pause, now: 1) == .send(page, 21, false))
        assert(guest.step(paused, page: page, sample: play, now: 1) == .apply(21, false))
        assert(guest.step(paused, page: page, sample: pause, now: 2) == .synced)
        assert(guest.step(paused, page: page, sample: .init(position: 90, playing: false), now: 3) == .send(page, 90, false))
        assert(host.step(paused, page: page, sample: pause, now: 2) == .synced)
        assert(host.step(paused, page: next, sample: nil, now: 3) == .send(next, 0, false))
        assert(guest.step(switched, page: page, sample: pause, now: 4) == .open(next))
        assert(guest.step(switched, page: page, sample: pause, now: 5) == .waiting)
        assert(guest.step(switched, page: next, sample: nil, now: 6) == .waiting)
        assert(guest.step(switched, page: next, sample: pause, now: 7) == .apply(0, true))
        assert(guest.step(switched, page: other, sample: play, now: 8) == .leave)
        print("Watch party URL, playback, conflict and episode checks passed")
    }
}
