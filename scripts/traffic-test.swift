import Foundation

@main struct TrafficTests {
    static func main() {
        let name = "AniPad.Traffic.Tests." + UUID().uuidString
        TrafficSettings.store = UserDefaults(suiteName: name)!
        defer { TrafficSettings.store.removePersistentDomain(forName: name) }
        assert(!TrafficSettings.enabled)
        assert(TrafficSettings.allowsPreconnect && TrafficSettings.allowsAutomaticUpdateCheck)
        assert(TrafficSettings.preferences["network.prefetch-next"] as? Bool == true)
        assert(TrafficSettings.preferences["network.http.speculative-parallel-limit"] as? Int == 20)
        TrafficSettings.enabled = true
        assert(TrafficSettings.store.bool(forKey: "network.saveTraffic"))
        assert(!TrafficSettings.allowsPreconnect && !TrafficSettings.allowsAutomaticUpdateCheck)
        assert(TrafficSettings.preferences["network.prefetch-next"] as? Bool == false)
        assert(TrafficSettings.preferences["network.dns.disablePrefetch"] as? Bool == true)
        assert(TrafficSettings.preferences["network.http.speculative-parallel-limit"] as? Int == 0)
        for side in ["top", "right", "bottom", "left"] {
            assert(TrafficSettings.preferences["dom.lazy-loading.margin." + side] as? String == "0")
        }
        TrafficSettings.enabled = false
        assert(TrafficSettings.preferences["network.dns.disablePrefetch"] as? Bool == false)
        for side in ["top", "right", "bottom", "left"] {
            assert(TrafficSettings.preferences["dom.lazy-loading.margin." + side] as? String == "600")
        }
        print("Traffic preferences, persistence and restore passed")
    }
}
