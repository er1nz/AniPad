import Foundation

@main struct MirrorTests {
    static func main() {
        assert(LinkPolicy.validMirrorHost("v42.animelib.org"))
        for host in ["evil.animelib.org", "v.animelib.org", "v3.animelib.org.evil.test", "v3xanimelib.org"] {
            assert(!LinkPolicy.validMirrorHost(host))
        }
        let official = #"<div class="tgme_widget_message_wrap"><div data-post="mangalib_social/170"><div class="tgme_widget_message_text">New mirror <a href="https://v42.animelib.org/">link</a></div></div></div>"#
        assert(MirrorManager.announcedMirrors(official) == ["v42.animelib.org"])
        assert(MirrorManager.announcedMirrors(official.replacingOccurrences(of: "org/", with: "org/ru")) == ["v42.animelib.org"])
        assert(MirrorManager.announcedMirrors(official.replacingOccurrences(of: "mangalib_social/", with: "someone/")).isEmpty)
        assert(MirrorManager.announcedMirrors(official.replacingOccurrences(of: "New mirror", with: "tgme_widget_message_forwarded_from")).isEmpty)
        assert(MirrorManager.announcedMirrors(official.replacingOccurrences(of: "v42.animelib.org/", with: "v42.animelib.org.evil.test/")).isEmpty)
        assert(MirrorProbe.contentMatches("<html><title>AnimeLib</title>", host: "v3.animelib.org"))
        assert(MirrorProbe.contentMatches("<html><title>MangaLib</title>", host: "mangalib.me"))
        assert(!MirrorProbe.contentMatches("<html><title>MangaLib</title>", host: "animelib.org"))
        assert(!MirrorProbe.contentMatches("<html>AnimeLib", host: "evil.test"))
        assert(!MirrorProbe.contentMatches("AnimeLib", host: "animelib.org"))
        assert(Domains.isSite(URL(string: "https://animelib.org/ru")!))
        assert(Domains.isSite(URL(string: "https://v3.animelib.org/ru")!))
        for raw in ["http://animelib.org", "https://animelib.org.evil.test", "https://evil.animelib.org", "https://user@animelib.org", "https://animelib.org:444", "https://anilib.me"] {
            assert(!Domains.isSite(URL(string: raw)!))
        }
        assert(Domains.isInternal(URL(string: "https://accounts.google.com/o/oauth2")!))
        assert(!Domains.isInternal(URL(string: "https://accounts.google.com.evil.test")!))
        let source = URL(string: "https://animelib.org/ru/anime/123?token=secret#code")!
        let reader = URL(string: "https://animelib.org/ru/read?page=10&p=5&token=secret#code")!
        assert(Domains.rewrite(reader, to: "v3.animelib.org")?.query == "page=10&p=5")
        assert(Domains.rewrite(source, to: "v3.animelib.org")!.absoluteString == "https://v3.animelib.org/ru/anime/123")
        assert(Domains.rewrite(URL(string: "https://evil.test/ru")!, to: "animelib.org") == nil)
        assert(Domains.rewrite(source, to: "evil.test") == nil)
        let episode = URL(string: "https://animelib.org/ru/anime/123/watch?episode=42&team=7&translation_type=1&token=secret#code")!
        assert(Domains.rewrite(episode, to: "v5.animelib.org")?.absoluteString == "https://v5.animelib.org/ru/anime/123/watch?episode=42&team=7&translation_type=1")
        assert(Domains.rewrite(URL(string: "https://animelib.org/ru/anime/123/watch?episode=bad&team=3")!, to: "v3.animelib.org")?.query == "team=3")
        let login = URL(string: "https://animelib.org/ru/auth/callback/opaque?code=private")!
        assert(Domains.rewrite(login, to: "v3.animelib.org")?.absoluteString == "https://v3.animelib.org/ru")
        let defaults = UserDefaults.standard
        let keys = ["homeSite", "network.mirror", "network.lastWorkingMirror", "network.autoMirror",
                    "session.restore", "session.pages", "session.watch", "history"]
        let old = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, old) { defaults.set(value, forKey: key) } }
        defaults.removeObject(forKey: "homeSite")
        Domains.selectedHost = "v3.animelib.org"
        assert(Domains.selectedHost == "v3.animelib.org")
        Domains.selectedHost = "evil.test"
        assert(Domains.selectedHost == "v3.animelib.org")
        assert(HomeSite.selected == .anime && Domains.home == "https://v3.animelib.org/ru")
        assert(Domains.savedLink(source)?.absoluteString == "https://v3.animelib.org/ru/anime/123")
        let sites: [HomeSite: String] = [.manga: "mangalib.me", .slash: "slashlib.me",
                                        .ranobe: "ranobelib.me", .hentai: "hentailib.me"]
        assert(HomeSite.allCases.count == sites.count + 1)
        Domains.markWorking(source)
        for (site, host) in sites {
            HomeSite.selected = site
            assert(defaults.string(forKey: "homeSite") == site.rawValue)
            assert(Domains.home == "https://\(host)/ru")
            let url = URL(string: Domains.home)!
            assert(Domains.isInternal(url) && Domains.isSite(url) && !Domains.isAnimeLib(url))
            assert(Domains.savedLink(url) == url)
            assert(Domains.rewrite(url, to: "animelib.org") == nil)
            Domains.markWorking(url)
            assert(defaults.string(forKey: "network.lastWorkingMirror") == "animelib.org")
        }
        assert(Domains.isInternal(URL(string: "https://v2.shlib.life/")!))
        for raw in ["https://v2.shlib.life.evil.test", "https://evil.mangalib.me", "http://hentailib.me",
                    "https://user@slashlib.me", "https://ranobelib.me:8080"] {
            let url = URL(string: raw)!
            assert(!Domains.isInternal(url) && Domains.savedLink(url) == nil)
        }
        defaults.set("https://evil.test", forKey: "homeSite")
        assert(Domains.home == "https://v3.animelib.org/ru")
        HomeSite.selected = .manga
        Domains.reset()
        assert(Domains.home == "https://mangalib.me/ru")
        HomeSite.selected = .anime
        assert(Domains.home == "https://animelib.org/ru")
        for key in ["session.restore", "session.pages", "session.watch", "history"] { defaults.removeObject(forKey: key) }
        let watch = URL(string: "https://animelib.org/ru/anime/15--a/watch?episode=42&team=3&token=secret#code")!
        let safe = "https://animelib.org/ru/anime/15--a/watch?episode=42&team=3"
        assert(LinkPolicy.clean(URL(string: "https://animelib.org/")!)?.absoluteString == "https://animelib.org/")
        assert(LinkPolicy.clean(watch)?.absoluteString == safe)
        for url in [login, URL(string: "https://animelib.org.evil.test/ru")!,
                    URL(string: "https://user@animelib.org/ru")!, URL(string: "http://mangalib.me/ru")!] {
            assert(LinkPolicy.clean(url) == nil)
        }
        SessionPages.save(watch, window: "first")
        assert(!SessionPages.enabled && SessionPages.restored(window: "first") == nil)
        SessionPages.enabled = true
        SessionPages.save(watch, window: "first")
        let chapter = URL(string: "https://mangalib.me/ru/123/read/v1/c3?page=5")!
        SessionPages.save(chapter, window: "second")
        SessionPages.save(login, window: "second")
        assert(SessionPages.restored(window: "first")?.absoluteString == safe)
        assert(SessionPages.restored(window: "second") == chapter)
        SessionPages.prune(openWindows: ["second"])
        assert(SessionPages.restored(window: "first") == nil)
        SessionPages.rememberPlayback(watch)
        SessionPages.rememberPlayback(chapter)
        SessionPages.enabled = false
        SessionPages.enabled = true
        assert(SessionPages.restored(window: "second") == nil && SessionPages.lastWatch?.absoluteString == safe)
        SessionPages.clear()
        assert(SessionPages.lastWatch == nil)
        HomeSite.selected = .manga
        let query = "Тест + & #"
        let search = URLComponents(url: QuickAction.catalogURL(query: query), resolvingAgainstBaseURL: false)!
        assert(search.host == "mangalib.me" && search.path == "/ru/catalog")
        assert(search.queryItems == [URLQueryItem(name: "q", value: query)])
        print("Home site, mirror URL and settings checks passed")
    }
}
