import UIKit
import GeckoView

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
        init(_ title: String, _ icon: String, _ detail: String? = nil, action: (() -> Void)? = nil) {
            self.title = title
            self.icon = icon
            self.detail = detail
            self.action = action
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

final class SettingsController: SettingsTable {
    private weak var site: Site?
    init(site: Site) {
        self.site = site
        super.init("Настройки")
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func close() { dismiss(animated: true) }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        populate()
    }
    private func populate() {
        guard let site = site else { return }
        sections = [
            ("Быстрые действия", [
                Row("На главную", "house") { [weak self, weak site] in
                    self?.dismiss(animated: true) { if let url = URL(string: Domains.home) { site?.openLink(url) } }
                },
                Row(site.isSaved ? "Удалить из закладок" : "Добавить в закладки", site.isSaved ? "bookmark.fill" : "bookmark") { [weak self] in
                    self?.site?.toggleBookmark()
                    self?.populate()
                }
            ]),
            ("Подключение", [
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
                Row("uBlock Origin", "shield") { [weak self, weak site] in self?.dismiss(animated: true) { site?.manageBlocker(filters: false) } },
                Row("Списки фильтров", "line.3.horizontal.decrease.circle") { [weak self, weak site] in self?.dismiss(animated: true) { site?.manageBlocker(filters: true) } },
                Row("Диагностика видео", "play.rectangle") { [weak self, weak site] in self?.showMessage("Диагностика видео", site?.videoStatus ?? "Нет данных") }
            ]),
            ("Данные", [
                Row("Закладки", "book") { [weak self] in self?.links("saved", "Закладки") },
                Row("История", "clock") { [weak self] in self?.links("history", "История") },
                Row("Хранилище", "internaldrive") { [weak self] in self?.push(StorageController()) }
            ]),
            ("Приложение", [
                Row("Обновления", "arrow.down.circle", UpdatesViewController.summary) { [weak self] in self?.push(UpdatesViewController()) },
                Row("О приложении", "info.circle") { [weak self] in
                    self?.showMessage("AniPad " + AppInfo.version, "Connectivity\nНеофициальное приложение для AnimeLib на iPad.\nReynard 0.25.1 · Gecko " + GeckoRuntime.version)
                },
                Row("Лицензии", "doc.text") { [weak self] in self?.licenses() },
                Row("GitHub", "arrow.up.right.square", "er1nz/AniPad") {
                    UIApplication.shared.open(URL(string: "https://github.com/er1nz/AniPad")!)
                }
            ])
        ]
    }
    private func links(_ key: String, _ title: String) {
        let screen = SettingsTable(title)
        let urls = (UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap { URL(string: $0) }.filter(Domains.isSite)
        let rows = urls.map { url in
            Row(url.path.removingPercentEncoding ?? url.path, "link") { [weak self] in
                guard let target = Domains.rewrite(url, to: Domains.selectedHost) else { return }
                let site = self?.site
                self?.dismiss(animated: true) { site?.openLink(target) }
            }
        }
        screen.sections = [("", rows.isEmpty ? [Row("Пока пусто", "tray")] : rows)]
        push(screen)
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
