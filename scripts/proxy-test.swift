import Foundation
@main struct ProxyTests {
    static func main() throws {
        let args = CommandLine.arguments
        if args.count == 4 {
            let draft = ProxySettings.make(name: "Draft", kind: args[1], host: "127.0.0.1", port: Int(args[2])!)
            let probe = ProxyProbe(profile: draft)
            probe.run(kind: draft.kind, login: ProxyLogin(username: "u", password: "p"), site: "animelib.org") { [probe] message in
                _ = probe
                print(message)
                exit(message.contains(args[3]) ? 0 : 1)
            }
            dispatchMain()
        }
        let suite = "AniPad.Proxy.Tests." + UUID().uuidString
        ProxySettings.store = UserDefaults(suiteName: suite)!
        DNSSettings.store = ProxySettings.store
        defer { ProxySettings.store.removePersistentDomain(forName: suite) }
        var profile = ProxySettings.make(name: "Test", kind: "socks5", host: "127.0.0.1", port: 1080)
        let legacy = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(NetworkProfile.self, from: legacy)
        assert(decoded == profile && decoded.requiresLogin == nil)
        let login = ProxyLogin(username: "proxy-test", password: "p:a")
        for kind in ["http", "socks5"] {
            let pasted = ProxySettings.parseLine("127.0.0.1:1080:proxy-test:p:a\r\n", kind: kind)
            assert(pasted?.host == "127.0.0.1" && pasted?.port == 1080 && pasted?.login == login)
            let special = ProxySettings.parseLine("192.0.2.1:80:логин: p@ss:🔑 ", kind: kind)
            assert(special?.login == ProxyLogin(username: "логин", password: " p@ss:🔑 "))
            let anonymous = ProxySettings.parseLine("192.0.2.1:8080\r\n", kind: kind)
            assert(anonymous?.host == "192.0.2.1" && anonymous?.port == 8080 && anonymous?.login == nil)
            for invalid in ["", "127.0.0.1:", "127.0.0.1:0", "127.0.0.1:65536", "999.0.0.1:80",
                            "127.0.0.1:80:user", "127.0.0.1:80::pass", "127.0.0.1:80:user:",
                            "999.0.0.1:80:u:p", "127.0.0.1:0:u:p", "127.0.0.1:65536:u:p",
                            "127.0.0.1:80:u:p\n127.0.0.2:90:u:p", "https://127.0.0.1:80:u:p"] {
                assert(ProxySettings.parseLine(invalid, kind: kind) == nil)
            }
        }
        assert(ProxySettings.profiles.isEmpty && ProxySettings.selected == nil)
        for port in [1, 65535, 65536] {
            assert(ProxySettings.make(name: "Port", kind: "http", host: "localhost", port: port).valid == (port <= 65535))
        }
        let multibyte = String(repeating: "я", count: 127)
        assert(ProxyLogin(username: multibyte + "a", password: "p").isValid(for: profile))
        assert(!ProxyLogin(username: multibyte + "я", password: "p").isValid(for: profile))
        assert(login.isValid(for: profile))
        assert(!ProxyLogin(username: "", password: "p").isValid(for: profile))
        assert(!ProxyLogin(username: "user", password: "a\nb").isValid(for: profile))
        assert(!ProxyLogin(username: "user", password: String(repeating: "я", count: 128)).isValid(for: profile))
        var protected = profile
        protected.requiresLogin = true
        assert(!ProxySettings.activate(protected) && ProxySettings.selected == nil)
        assert(!ProxySettings.saveAndActivate(protected, login: nil))
        assert(!protected.preferences.keys.contains { $0.contains("password") || $0.contains("username") })
        assert(profile.valid && profile.preferences["network.proxy.socks"] as? String == "127.0.0.1")
        assert(profile.preferences["network.proxy.failover_direct"] as? Bool == false)
        ProxySettings.activate(profile)
        assert(ProxySettings.selected == profile)
        assert(ProxySettings.usesCustomProxy)
        DNSSettings.mode = .strict
        let captured = ProxySettings.snapshot(name: "Saved DNS")
        assert(captured.kind == "socks5" && captured.host == profile.host && captured.port == profile.port)
        assert(captured.dnsMode == DNSMode.strict.rawValue && captured.id != profile.id)
        ProxySettings.activate(captured)
        let order = ProxySettings.profiles.map { $0.id }
        ProxySettings.activate(profile)
        ProxySettings.activate(profile)
        assert(ProxySettings.profiles.map { $0.id } == order)
        for kind in ["direct", "system"] {
            var builtin = ProxySettings.make(name: kind, kind: kind)
            builtin.id = "builtin." + kind
            ProxySettings.activate(builtin)
            ProxySettings.activate(builtin)
            assert(ProxySettings.profiles.filter { $0.id == builtin.id }.count == 1)
            assert(!ProxySettings.usesCustomProxy)
        }
        profile.kind = "http"
        assert(login.isValid(for: profile))
        assert(!ProxyLogin(username: "a:b", password: "c").isValid(for: profile))
        assert(profile.preferences["network.proxy.ssl_port"] as? Int == 1080)
        assert(profile.preferences["network.proxy.socks"] as? String == "")
        for host in ["user:pass@example.org", "https://example.org", "example.org/path", "example.org?token=x", "a b", "a..b", "-host", "bad:ipv6"] {
            profile.host = host
            assert(!profile.valid)
        }
        profile.host = "localhost"; profile.port = 0
        assert(!profile.valid)
        DNSSettings.mode = .strict
        let direct = ProxySettings.make(name: "Direct", kind: "direct")
        DNSSettings.mode = .system
        ProxySettings.activate(direct)
        assert(DNSSettings.mode == .strict && direct.preferences["network.proxy.type"] as? Int == 0)
        ProxySettings.store.set(Data("broken".utf8), forKey: "network.profiles")
        var removed = false
        assert(!ProxySettings.reset { false })
        assert(ProxySettings.store.data(forKey: "network.profiles") != nil)
        assert(ProxySettings.reset { removed = true; return true })
        assert(removed)
        ProxySettings.activate(direct)
        ProxySettings.reset()
        assert(ProxySettings.profiles.isEmpty && ProxySettings.selected == nil)
        print("Proxy validation, profile persistence, DNS restore and reset passed")
    }
}
