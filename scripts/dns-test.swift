import Foundation

@main struct DNSTests {
    static func main() {
        let name = "AniPad.DNS.Tests." + UUID().uuidString
        DNSSettings.store = UserDefaults(suiteName: name)!
        defer { DNSSettings.store.removePersistentDomain(forName: name) }
        assert(DNSSettings.mode == .system)
        assert(DNSSettings.validatedURL("http://dns.example/query") == nil)
        assert(DNSSettings.validatedURL("https://user:secret@dns.example/query") == nil)
        assert(DNSSettings.validatedURL("https://dns.example/query#token") == nil)
        assert(DNSSettings.validatedURL("https://dns.example/a b") == nil)
        assert(DNSSettings.validatedURL("https://dns.example/query?id=one") != nil)
        DNSSettings.mode = .strict
        DNSSettings.provider = .google
        assert(DNSSettings.mode == .strict)
        assert(DNSSettings.preferences["network.trr.mode"] as? Int == 3)
        assert(DNSSettings.endpoint == "https://dns.google/dns-query")
        DNSSettings.provider = .custom
        DNSSettings.customURL = "http://invalid"
        assert(DNSSettings.preferences["network.trr.mode"] as? Int == 5)
        DNSSettings.reset()
        assert(DNSSettings.mode == .system)
        assert(DNSSettings.provider == .cloudflare)
        print("DNS URL validation, preference mapping, persistence and reset passed")
    }
}
