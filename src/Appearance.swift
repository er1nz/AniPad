import UIKit
import GeckoView

extension AppearancePreferences {
    static let didChange = Notification.Name("AniPadAppearanceChanged")

    static var interfaceStyle: UIUserInterfaceStyle {
        switch theme {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }

    static func apply(window: UIWindow?, toolbar: UIToolbar, session: GeckoSession) {
        window?.overrideUserInterfaceStyle = interfaceStyle
        toolbar.overrideUserInterfaceStyle = panel == .graphite ? .dark : interfaceStyle
        let appearance = UIToolbarAppearance()
        appearance.configureWithOpaqueBackground()
        toolbar.tintColor = panel == .system ? .label : .white
        switch panel {
        case .graphite where christmas:
            appearance.backgroundColor = Christmas.pine
            toolbar.tintColor = Christmas.gold
        case .graphite: appearance.backgroundColor = UIColor(white: 0.06, alpha: 1)
        case .system: appearance.backgroundColor = .secondarySystemBackground
        case .purple: appearance.backgroundColor = UIColor(red: 0.27, green: 0.14, blue: 0.43, alpha: 1)
        case .blue: appearance.backgroundColor = UIColor(red: 0.08, green: 0.22, blue: 0.40, alpha: 1)
        }
        if christmas {
            appearance.backgroundImage = Christmas.snowflakes
            appearance.backgroundImageContentMode = .center
        }
        toolbar.standardAppearance = appearance
        toolbar.compactAppearance = appearance
        toolbar.scrollEdgeAppearance = appearance
        toolbar.compactScrollEdgeAppearance = appearance
        if session.settings.pageZoom.level != zoom {
            let current = session.settings
            session.updateSettings(GeckoSessionSettings(websiteMode: current.websiteMode,
                pageZoom: PageZoomSetting(level: zoom), language: current.language))
        }
    }
}

final class AppearanceController: SettingsTable {
    init() { super.init("Внешний вид") }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        populate()
    }

    private func populate() {
        sections = [
            ("Тема приложения", AppearancePreferences.Theme.allCases.map { theme in
                Row(theme.title, "circle.lefthalf.filled") { [weak self] in
                    AppearancePreferences.theme = theme
                    self?.changed()
                }
            }),
            ("Цвет панели", AppearancePreferences.Panel.allCases.map { panel in
                Row(panel.title, "paintpalette") { [weak self] in
                    AppearancePreferences.panel = panel
                    self?.changed()
                }
            }),
            ("Масштаб страницы", AppearancePreferences.zoomLevels.map { level in
                Row("\(level)%", "textformat.size") { [weak self] in
                    AppearancePreferences.zoom = level
                    self?.changed()
                }
            }),
            ("Панель управления", [Row("Скрывать при прокрутке", "rectangle.bottomthird.inset.filled")])
        ]
    }

    private func changed() {
        NotificationCenter.default.post(name: AppearancePreferences.didChange, object: nil)
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = super.tableView(tableView, cellForRowAt: indexPath)
        switch indexPath.section {
        case 0:
            cell.accessoryView = nil
            cell.accessoryType = AppearancePreferences.Theme.allCases[indexPath.row] == AppearancePreferences.theme ? .checkmark : .none
        case 1:
            cell.accessoryView = nil
            cell.accessoryType = AppearancePreferences.Panel.allCases[indexPath.row] == AppearancePreferences.panel ? .checkmark : .none
        case 2:
            cell.accessoryView = nil
            cell.accessoryType = AppearancePreferences.zoomLevels[indexPath.row] == AppearancePreferences.zoom ? .checkmark : .none
        default:
            let toggle = UISwitch()
            toggle.isOn = AppearancePreferences.hidesPanel
            toggle.accessibilityLabel = "Скрывать панель при прокрутке"
            toggle.addTarget(self, action: #selector(togglePanel(_:)), for: .valueChanged)
            cell.accessoryType = .none
            cell.accessoryView = toggle
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 3 ? "Прокрутите вверх, чтобы вернуть панель. При включённом VoiceOver панель остаётся видимой." : nil
    }

    @objc private func togglePanel(_ sender: UISwitch) {
        AppearancePreferences.hidesPanel = sender.isOn
        changed()
    }
}
