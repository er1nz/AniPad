import Foundation
#if canImport(GeckoView)
import GeckoView
#endif

enum TrafficSettings {
    static var store = UserDefaults.standard
    static var enabled: Bool {
        get { store.bool(forKey: "network.saveTraffic") }
        set {
            store.set(newValue, forKey: "network.saveTraffic")
            apply()
        }
    }

    static var allowsPreconnect: Bool { !enabled }
    static var allowsAutomaticUpdateCheck: Bool { !enabled }

    // Defaults verified against Firefox e1faf9f52600559fe0ac1366c4f05c58cf746cd7.
    static var preferences: [String: Any] {
        var prefs: [String: Any] = [
            "network.prefetch-next": !enabled,
            "network.dns.disablePrefetch": enabled,
            "network.http.speculative-parallel-limit": enabled ? 0 : 20
        ]
        for side in ["top", "right", "bottom", "left"] {
            // Gecko stores float preferences as strings.
            prefs["dom.lazy-loading.margin." + side] = enabled ? "0" : "600"
        }
        return prefs
    }

    static func apply() {
        #if canImport(GeckoView)
        GeckoRuntime.setDefaultPrefs(preferences)
        #endif
    }
}
