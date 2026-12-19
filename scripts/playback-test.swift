import Foundation

@main struct PlaybackTests {
    static func main() {
        let url = URL(string: "https://animelib.org/ru/anime/15/watch?episode=42&team=3")!
        let mirror = Domains.rewrite(url, to: "v3.animelib.org")!
        let base = URL(string: "https://animelib.org/ru/anime/15/watch")!
        SessionPages.clear()
        assert(!HistoryPolicy.allows(url, privateWindow: true))
        assert(HistoryPolicy.allows(url))
        let hentai = URL(string: "https://hentailib.me/ru/manga/7")!
        let slash = URL(string: "https://slashlib.me/ru/manga/8")!
        let alias = URL(string: "https://v2.shlib.life/ru/manga/8")!
        SessionPages.enabled = true
        HistoryPolicy.hideHentai = false
        HistoryPolicy.hideSlash = false
        SessionPages.save(hentai, window: "privacy")
        assert(SessionPages.restored(window: "privacy") == hentai)
        HistoryPolicy.hideHentai = true
        assert(SessionPages.restored(window: "privacy") == nil && HistoryPolicy.allows(slash))
        HistoryPolicy.hideSlash = true
        assert(!HistoryPolicy.allows(slash) && !HistoryPolicy.allows(alias))
        SessionPages.save(alias, window: "private")
        HistoryPolicy.hideHentai = false
        HistoryPolicy.hideSlash = false
        assert(SessionPages.restored(window: "private") == nil && HistoryPolicy.allows(alias))
        SessionPages.enabled = false
        assert(PlaybackProgress(base, number: nil) == nil)
        assert(PlaybackProgress(base, number: "3")?.key != PlaybackProgress(base, number: "4")?.key)
        var first = PlaybackProgress(url, number: nil)!
        assert(first.target(position: 0, duration: 1400) == nil)
        first.save(position: 478, duration: 1400)
        first.save(position: .nan, duration: 1400)
        first.save(position: .infinity, duration: 1400)
        first.save(position: 100, duration: 0)
        first.save(position: 100, duration: .nan)
        var restored = PlaybackProgress(mirror, number: nil)!
        assert(restored.target(position: 0, duration: .infinity) == nil)
        assert(restored.target(position: 1, duration: 1401) == 478)
        restored.save(position: 15, duration: 1401)
        assert(restored.target(position: 480, duration: 1401) == nil)
        assert(restored.target(position: 0, duration: 1401) == nil)
        func resume(_ link: URL = url, at position: Double = 0, length: Double = 1400) -> Double? {
            var next = PlaybackProgress(link, number: nil)!
            return next.target(position: position, duration: length)
        }
        assert(resume() == 478 && resume(at: 120) == nil && resume(length: 900) == nil)
        assert(resume(URL(string: base.absoluteString + "?episode=43")!) == nil)
        restored.save(position: 1399, duration: 1401)
        assert(resume() == nil)
        first.save(position: 380, duration: 1400)
        SessionPages.clear()
        assert(resume() == nil)
        print("Playback progress checks passed")
    }
}
