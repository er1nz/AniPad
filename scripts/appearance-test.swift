import Foundation

@main struct AppearanceTests {
    static func main() {
        let defaults = UserDefaults.standard
        let keys = ["appearance.theme", "appearance.panel", "appearance.zoom", "appearance.hidesPanel"]
        let values = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, values) { defaults.set(value, forKey: key) } }
        for key in keys { defaults.removeObject(forKey: key) }
        assert(AppearancePreferences.theme == .system)
        assert(AppearancePreferences.panel == .graphite)
        assert(AppearancePreferences.panel.title == (AppearancePreferences.christmas ? "Хвойный" : "Графитовый"))
        assert(defaults.object(forKey: "appearance.panel") == nil)
        for panel in AppearancePreferences.Panel.allCases {
            defaults.set(panel.rawValue, forKey: "appearance.panel")
            assert(AppearancePreferences.panel == panel)
        }
        assert(AppearancePreferences.zoom == 100)
        assert(!AppearancePreferences.hidesPanel)
        AppearancePreferences.zoom = 125
        assert(AppearancePreferences.zoom == 125)
        AppearancePreferences.zoom = -1
        assert(AppearancePreferences.zoom == 125)
        defaults.set(999, forKey: "appearance.zoom")
        defaults.set("invalid", forKey: "appearance.theme")
        assert(AppearancePreferences.zoom == 100 && AppearancePreferences.theme == .system)
        var scroll = ToolbarScrollState()
        assert(!scroll.update(y: 20, enabled: true, fullscreen: false))
        assert(scroll.update(y: 80, enabled: true, fullscreen: false))
        assert(scroll.update(y: 70, enabled: true, fullscreen: false))
        assert(!scroll.update(y: 40, enabled: true, fullscreen: false))
        assert(scroll.update(y: 140, enabled: true, fullscreen: false))
        assert(!scroll.update(y: 0, enabled: true, fullscreen: false))
        assert(!scroll.update(y: 500, enabled: false, fullscreen: false))
        assert(!scroll.update(y: 500, enabled: true, fullscreen: true))
        print("Appearance settings and toolbar scrolling checks passed")
    }
}
