import Foundation

@main struct MirrorTests {
    static func main() {
        assert(Domains.isSite(URL(string: "https://animelib.org/ru")!))
        assert(Domains.isSite(URL(string: "https://v3.animelib.org/ru")!))
        for raw in ["http://animelib.org", "https://animelib.org.evil.test", "https://evil.animelib.org", "https://user@animelib.org", "https://animelib.org:444", "https://anilib.me"] {
            assert(!Domains.isSite(URL(string: raw)!))
        }
        assert(Domains.isInternal(URL(string: "https://accounts.google.com/o/oauth2")!))
        assert(!Domains.isInternal(URL(string: "https://accounts.google.com.evil.test")!))
        let source = URL(string: "https://animelib.org/ru/anime/123?token=secret#code")!
        assert(Domains.rewrite(source, to: "v3.animelib.org")!.absoluteString == "https://v3.animelib.org/ru/anime/123")
        assert(Domains.rewrite(URL(string: "https://evil.test/ru")!, to: "animelib.org") == nil)
        assert(Domains.rewrite(source, to: "evil.test") == nil)
        let login = URL(string: "https://animelib.org/ru/auth/callback/opaque?code=private")!
        assert(Domains.rewrite(login, to: "v3.animelib.org")?.absoluteString == "https://v3.animelib.org/ru")
        let old = UserDefaults.standard.object(forKey: "network.mirror")
        defer { UserDefaults.standard.set(old, forKey: "network.mirror") }
        Domains.selectedHost = "v3.animelib.org"
        assert(Domains.selectedHost == "v3.animelib.org")
        Domains.selectedHost = "evil.test"
        assert(Domains.selectedHost == "v3.animelib.org")
        print("Mirror URL and settings checks passed")
    }
}
