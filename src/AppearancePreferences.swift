import Foundation

enum AppearancePreferences {
    static let christmas = true

    enum Theme: String, CaseIterable {
        case system, light, dark
        var title: String {
            switch self {
            case .system: return "Системная"
            case .light: return "Светлая"
            case .dark: return "Тёмная"
            }
        }
    }

    enum Panel: String, CaseIterable {
        case graphite, system, purple, blue
        var title: String {
            switch self {
            case .graphite: return christmas ? "Хвойный" : "Графитовый"
            case .system: return "Системный"
            case .purple: return "Фиолетовый"
            case .blue: return "Синий"
            }
        }
    }

    static var theme: Theme {
        get { Theme(rawValue: UserDefaults.standard.string(forKey: "appearance.theme") ?? "") ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "appearance.theme") }
    }
    static var panel: Panel {
        get { Panel(rawValue: UserDefaults.standard.string(forKey: "appearance.panel") ?? "") ?? .graphite }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "appearance.panel") }
    }
    static let zoomLevels = [75, 85, 100, 115, 125, 150]
    static var zoom: Int {
        get {
            let value = UserDefaults.standard.integer(forKey: "appearance.zoom")
            return zoomLevels.contains(value) ? value : 100
        }
        set {
            guard zoomLevels.contains(newValue) else { return }
            UserDefaults.standard.set(newValue, forKey: "appearance.zoom")
        }
    }
    static var hidesPanel: Bool {
        get { UserDefaults.standard.bool(forKey: "appearance.hidesPanel") }
        set { UserDefaults.standard.set(newValue, forKey: "appearance.hidesPanel") }
    }
}

struct ToolbarScrollState {
    private var previousY = 0
    private var distance = 0
    private(set) var hidden = false

    mutating func reset() {
        previousY = 0
        distance = 0
        hidden = false
    }

    mutating func update(y: Int, enabled: Bool, fullscreen: Bool) -> Bool {
        guard enabled, !fullscreen else {
            reset()
            return false
        }
        let next = max(0, y)
        let delta = next - previousY
        previousY = next
        if next <= 10 {
            hidden = false
            distance = 0
        } else {
            if (delta > 0 && distance < 0) || (delta < 0 && distance > 0) { distance = 0 }
            distance = max(-80, min(80, distance + delta))
            if distance >= 60 { hidden = true }
            if distance <= -30 { hidden = false }
        }
        return hidden
    }
}
