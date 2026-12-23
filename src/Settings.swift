import UIKit
import GeckoView
import AVKit
import AVFoundation

enum AppInfo {
    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

class SettingsTable: UITableViewController {
    struct Row {
        let title: String
        let icon: String
        let detail: String?
        let action: (() -> Void)?
        var toggle: (isOn: Bool, change: (Bool) -> Void)?
        init(_ title: String, _ icon: String, _ detail: String? = nil, action: (() -> Void)? = nil) {
            self.title = title
            self.icon = icon
            self.detail = detail
            self.action = action
        }
        init(_ title: String, _ icon: String, _ detail: String, isOn: Bool, change: @escaping (Bool) -> Void) {
            self.init(title, icon, detail)
            toggle = (isOn, change)
        }
    }
    var sections: [(String, [Row])] = [] {
        didSet { if isViewLoaded { tableView.reloadData() } }
    }
    init(_ title: String) {
        super.init(style: .insetGrouped)
        self.title = title
    }
    required init?(coder: NSCoder) { fatalError() }
    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].1.count
    }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].0
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = sections[indexPath.section].1[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "setting") ?? UITableViewCell(style: .default, reuseIdentifier: "setting")
        var content = UIListContentConfiguration.subtitleCell()
        content.text = row.title
        content.secondaryText = row.detail
        content.textProperties.numberOfLines = 0
        content.secondaryTextProperties.numberOfLines = 0
        content.secondaryTextProperties.color = .secondaryLabel
        content.image = UIImage(systemName: row.icon)
        cell.contentConfiguration = content
        cell.accessoryType = row.action == nil ? .none : .disclosureIndicator
        cell.selectionStyle = row.action == nil ? .none : .default
        cell.accessoryView = nil
        if let toggle = row.toggle {
            let control = UISwitch()
            control.isOn = toggle.isOn
            control.accessibilityLabel = row.title
            control.addAction(UIAction { [weak control, weak self] _ in
                guard let control = control else { return }
                toggle.change(control.isOn)
                self?.sections[indexPath.section].1[indexPath.row].toggle?.isOn = control.isOn
            }, for: .valueChanged)
            cell.accessoryView = control
        }
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        sections[indexPath.section].1[indexPath.row].action?()
    }
    func showMessage(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Закрыть", style: .default))
        present(alert, animated: true)
    }
    func push(_ screen: UIViewController) {
        navigationController?.pushViewController(screen, animated: true)
    }
}

private final class HomeSiteController: UITableViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Главный сайт"
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        HomeSite.allCases.count
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "Этот сайт откроется при запуске AniPad и по кнопке «На главную»."
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let site = HomeSite.allCases[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "site") ?? UITableViewCell(style: .default, reuseIdentifier: "site")
        var content = cell.defaultContentConfiguration()
        content.text = site.title
        content.textProperties.numberOfLines = 0
        cell.contentConfiguration = content
        cell.accessoryType = site == HomeSite.selected ? .checkmark : .none
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        HomeSite.selected = HomeSite.allCases[indexPath.row]
        navigationController?.popViewController(animated: true)
    }
}

private final class PrivacyController: SettingsTable {
    init() {
        super.init("История по сайтам")
        sections = [("Сохранять историю", [
            Row("HentaiLib", "book", "Записывать посещения HentaiLib.", isOn: !HistoryPolicy.hideHentai) {
                HistoryPolicy.hideHentai = !$0
            },
            Row("SlashLib (YaoiLib)", "book", "Включая зеркало v2.shlib.life.", isOn: !HistoryPolicy.hideSlash) {
                HistoryPolicy.hideSlash = !$0
            }
        ])]
    }
    required init?(coder: NSCoder) { fatalError() }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "Если выключить запись, AniPad перестанет сохранять новые посещения и восстанавливать страницы этого сайта. Старые записи останутся в истории."
    }
}

final class SettingsController: SettingsTable {
    private weak var site: Site?
    init(site: Site) {
        self.site = site
        super.init("Настройки")
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func close() { dismiss(animated: true) }
    override func viewDidLoad() {
        super.viewDidLoad()
        if AppearancePreferences.christmas {
            tableView.tableHeaderView = ChristmasHeader(frame: CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 116))
        }
        NotificationCenter.default.addObserver(self, selector: #selector(routeChanged),
            name: AVAudioSession.routeChangeNotification, object: nil)
    }
    @objc private func routeChanged() {
        DispatchQueue.main.async { [weak self] in self?.populate() }
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = super.tableView(tableView, cellForRowAt: indexPath)
        if sections[indexPath.section].1[indexPath.row].icon == "airplayaudio" {
            let picker = AVRoutePickerView(frame: CGRect(x: 0, y: 0, width: 48, height: 48))
            picker.activeTintColor = view.tintColor
            picker.prioritizesVideoDevices = true
            cell.accessoryView = picker
        }
        return cell
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        populate()
    }
    private func populate() {
        guard let site = site else { return }
        let output = AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portName }.joined(separator: ", ")
        var quick = [Row("На главную", "house", HomeSite.selected.title) { [weak self, weak site] in
            self?.dismiss(animated: true) { if let url = URL(string: Domains.home) { site?.openLink(url) } }
        }]
        if site.sessionURL != nil {
            quick.append(Row("Скопировать ссылку", "doc.on.doc") { [weak self, weak site] in
                guard let self = self else { return }
                site?.copyPageLink(presenting: self)
            })
            if !site.isPrivate {
                quick.append(Row(site.isSaved ? "Удалить из закладок" : "Добавить в закладки", site.isSaved ? "bookmark.fill" : "bookmark") { [weak self] in
                    guard let self = self, self.site?.toggleBookmark(presenting: self) == true else { return }
                    self.populate()
                })
            }
        }
        let watchParty = site.isPrivate
            ? Row("Совместный просмотр", "person.2", "Тестовая функция · Недоступен в приватном окне")
            : Row("Совместный просмотр", "person.2", "Тестовая функция · " + site.watchParty.status) { [weak self, weak site] in
                guard let site = site else { return }
                self?.push(WatchPartyController(site: site))
            }
        sections = [
            ("Быстрые действия", quick),
            ("Подключение", [
                Row("Сетевые профили и прокси", "network", ProxySettings.summary) { [weak self] in self?.push(ProxyController()) },
                Row("Экономия трафика", "leaf", "Ограничивает предзагрузку и отключает автопроверку обновлений. Перезагрузите страницу, чтобы применить все изменения.", isOn: TrafficSettings.enabled) {
                    TrafficSettings.enabled = $0
                },
                Row("DNS-over-HTTPS", "lock.shield", DNSSettings.summary) { [weak self] in self?.push(DNSViewController()) },
                Row("Зеркала AnimeLib", "globe", Domains.selectedHost) { [weak self, weak site] in
                    self?.push(MirrorViewController(currentURL: site.flatMap { URL(string: $0.current) },
                        canSwitch: { site?.canSwitch == true }) { [weak self] url in
                            self?.dismiss(animated: true) { site?.openMirror(url) }
                        })
                },
                Row("Диагностика соединения", "waveform.path.ecg") { [weak self] in
                    guard let site = self?.site else { return }
                    self?.push(DiagnosticsController(site: site))
                }
            ]),
            ("Контент", [
                Row("AirPlay", "airplayaudio", "Звук: " + (output.isEmpty ? "выход не определён" : output) + ". Для видео включите «Повтор экрана» в Пункте управления."),
                Row("uBlock Origin", "shield") { [weak self, weak site] in self?.dismiss(animated: true) { site?.manageBlocker(filters: false) } },
                Row("Списки фильтров", "line.3.horizontal.decrease.circle") { [weak self, weak site] in self?.dismiss(animated: true) { site?.manageBlocker(filters: true) } },
                Row("Диагностика видео", "play.rectangle") { [weak self, weak site] in self?.showMessage("Диагностика видео", site?.videoStatus ?? "Нет данных") },
                Row("Таймер сна", "timer", site.nowPlaying.sleepTimerDetail) { [weak self] in self?.showSleepTimer() },
                watchParty
            ]),
            ("Данные", [
                Row("Приватное окно", "lock", "При переключении откроется главная страница. В приватном окне отдельные cookies, посещения и таймкоды не сохраняются.", isOn: site.isPrivate) { [weak self, weak site] enabled in
                    self?.dismiss(animated: true) { site?.switchPrivacy(enabled) }
                },
                Row("История по сайтам", "eye.slash", "HentaiLib и SlashLib") { [weak self] in self?.push(PrivacyController()) },
                Row("Закладки", "book") { [weak self] in self?.showBookmarks() },
                Row("История", "clock") { [weak self] in self?.links("history", "История") },
                Row("Хранилище", "internaldrive") { [weak self] in self?.push(StorageController()) }
            ]),
            ("Приложение", [
                Row("Главный сайт", "house.fill", HomeSite.selected.title) { [weak self] in
                    self?.push(HomeSiteController(style: .insetGrouped))
                },
                Row("Восстановление сессии", "clock.arrow.circlepath", "Открывать последнюю страницу каждого окна при запуске.", isOn: SessionPages.enabled) { enabled in
                    SessionPages.enabled = enabled
                    if enabled {
                        for scene in UIApplication.shared.connectedScenes {
                            (scene.delegate as? SceneDelegate)?.saveSessionPage()
                        }
                    }
                },
                Row("Внешний вид", "paintpalette") { [weak self] in self?.push(AppearanceController()) },
                Row("Обновления", "arrow.down.circle", UpdatesViewController.summary) { [weak self] in self?.push(UpdatesViewController()) },
                Row("О приложении", "info.circle") { [weak self] in
                    self?.showMessage("AniPad " + AppInfo.version, "Неофициальное приложение для сайтов Lib на iPad.\nReynard 0.25.1 · Gecko " + GeckoRuntime.version)
                },
                Row("Лицензии", "doc.text") { [weak self] in self?.licenses() },
                Row("GitHub", "arrow.up.right.square", "er1nz/AniPad") {
                    UIApplication.shared.open(URL(string: "https://github.com/er1nz/AniPad")!)
                },
                Row("Telegram", "paperplane", "@anipad1") {
                    UIApplication.shared.open(URL(string: "tg://resolve?domain=anipad1")!) { opened in
                        if !opened {
                            UIApplication.shared.open(URL(string: "https://t.me/anipad1")!)
                        }
                    }
                }
            ])
        ]
        if UIApplication.shared.supportsMultipleScenes {
            sections[0].1.append(Row("Новое окно", "plus.rectangle.on.rectangle") { [weak self, weak site] in
                self?.dismiss(animated: true) { site?.newWindow() }
            })
        }
    }
    func showBookmarks() { links("saved", "Закладки") }
    private func showSleepTimer() {
        let alert = UIAlertController(title: "Таймер сна", message: "Поставить воспроизведение на паузу через…", preferredStyle: .alert)
        for minutes in [15, 30, 45, 60] {
            alert.addAction(UIAlertAction(title: "\(minutes) мин", style: .default) { [weak self] _ in
                self?.site?.nowPlaying.setSleepTimer(minutes: minutes)
                self?.populate()
            })
        }
        alert.addAction(UIAlertAction(title: "Выключить таймер", style: .default) { [weak self] _ in
            self?.site?.nowPlaying.setSleepTimer(minutes: nil)
            self?.populate()
        })
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        present(alert, animated: true)
    }
    private func links(_ key: String, _ title: String) {
        push(LibraryController(key: key, title: title, currentURL: site?.sessionURL, openPrivate: { [weak self] url in
            let site = self?.site
            self?.dismiss(animated: true) { site?.switchPrivacy(true, destination: url) }
        }) { [weak self] url in
            let site = self?.site
            self?.dismiss(animated: true) { site?.openLink(url) }
        })
    }
    private func licenses() {
        let screen = SettingsTable("Лицензии")
        let folder = Bundle.main.bundleURL.appendingPathComponent("Notices")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        screen.sections = [("", files.sorted { $0.lastPathComponent < $1.lastPathComponent }.map { file in
            Row(file.lastPathComponent, "doc.plaintext") { [weak screen] in
                let text = UITextView()
                text.isEditable = false
                text.font = .preferredFont(forTextStyle: .body)
                text.adjustsFontForContentSizeCategory = true
                let reader = UIViewController()
                reader.view = text
                reader.title = file.lastPathComponent
                screen?.push(reader)
                Task {
                    let result = await Task.detached { try? String(contentsOf: file, encoding: .utf8) }.value
                    text.text = result ?? "Не удалось открыть файл."
                }
            }
        })]
        push(screen)
    }
}
