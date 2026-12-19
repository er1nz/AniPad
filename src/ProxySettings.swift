import Foundation
#if canImport(Network)
import Network
#endif
#if canImport(GeckoView)
import GeckoView
#endif

struct NetworkProfile: Codable, Equatable {
    var id = UUID().uuidString
    var name: String
    var kind: String
    var host: String
    var port: Int
    var dnsMode: Int
    var dnsProvider: String
    var dnsURL: String
    // Absent in profiles made before proxy authentication was available.
    var requiresLogin: Bool? = nil

    var valid: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.count <= 80, ["direct", "system", "http", "socks5"].contains(kind),
              DNSMode(rawValue: dnsMode) != nil, DNSProvider(rawValue: dnsProvider) != nil,
              dnsURL.utf8.count <= 4096 else { return false }
        if dnsProvider == "custom", dnsMode != 5, DNSSettings.validatedURL(dnsURL) == nil { return false }
        if kind == "direct" || kind == "system" { return requiresLogin != true }
        guard (1...65535).contains(port), !host.isEmpty, host.count <= 253,
              !host.contains(where: { $0.isWhitespace }),
              host.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                  (97...122).contains($0) || [45, 46, 58].contains($0) }) else { return false }
        if host.contains(":") {
            #if canImport(Network)
            guard IPv6Address(host) != nil else { return false }
            #else
            return false
            #endif
        } else {
            guard host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({
                !$0.isEmpty && $0.count <= 63 && $0.first != "-" && $0.last != "-"
            }) else { return false }
        }
        let literal = host.contains(":") ? "[" + host + "]" : host
        guard let url = URLComponents(string: "http://" + literal + ":" + String(port)),
              url.host != nil, url.user == nil, url.password == nil, url.path.isEmpty else { return false }
        return true
    }
    var preferences: [String: Any] {
        var prefs: [String: Any] = [
            "network.proxy.type": kind == "system" ? 5 : (kind == "direct" ? 0 : 1),
            "network.proxy.http": "", "network.proxy.http_port": 0,
            "network.proxy.ssl": "", "network.proxy.ssl_port": 0,
            "network.proxy.socks": "", "network.proxy.socks_port": 0,
            "network.proxy.socks_version": 5, "network.proxy.socks_remote_dns": true,
            "network.proxy.socks5_remote_dns": true,
            "network.proxy.no_proxies_on": "", "network.proxy.failover_direct": false,
            "network.proxy.share_proxy_settings": false]
        if kind == "http" {
            for key in ["http", "ssl"] {
                prefs["network.proxy." + key] = host
                prefs["network.proxy." + key + "_port"] = port
            }
        } else if kind == "socks5" {
            prefs["network.proxy.socks"] = host
            prefs["network.proxy.socks_port"] = port
        }
        return prefs
    }
}

enum ProxySettings {
    static let didChange = Notification.Name("AniPad.proxyProfileChanged")
    static var store = UserDefaults.standard
    static var profiles: [NetworkProfile] {
        get {
            guard let data = store.data(forKey: "network.profiles"),
                  let items = try? JSONDecoder().decode([NetworkProfile].self, from: data) else { return [] }
            return items.filter { $0.valid }
        }
        set { if let data = try? JSONEncoder().encode(newValue.filter { $0.valid }) { store.set(data, forKey: "network.profiles") } }
    }
    static var selected: NetworkProfile? {
        profiles.first { $0.id == store.string(forKey: "network.profile") }
    }
    private(set) static var loginUnavailable = false
    static var summary: String {
        let name = selected?.name ?? "Системное подключение"
        return loginUnavailable ? name + " · Задайте логин и пароль заново" : name
    }
    static var usesCustomProxy: Bool { selected.map { $0.kind == "http" || $0.kind == "socks5" } ?? false }
    @discardableResult static func activate(_ profile: NetworkProfile) -> Bool {
        guard profile.valid else { return false }
        let login = profile.requiresLogin == true ? ProxyLogin.read(profile) : nil
        guard profile.requiresLogin != true || login != nil else { return false }
        var items = profiles
        if let index = items.firstIndex(where: { $0.id == profile.id }) { items[index] = profile }
        else { items.append(profile) }
        profiles = items
        store.set(profile.id, forKey: "network.profile")
        DNSSettings.mode = DNSMode(rawValue: profile.dnsMode)!
        DNSSettings.provider = DNSProvider(rawValue: profile.dnsProvider)!
        DNSSettings.customURL = profile.dnsURL
        configure(profile, login: login)
        DNSSettings.apply()
        NotificationCenter.default.post(name: didChange, object: nil)
        return true
    }
    static func saveAndActivate(_ input: NetworkProfile, login: ProxyLogin?) -> Bool {
        var profile = input
        var credentials = login
        if credentials == nil, profile.requiresLogin == true {
            guard let source = selected, source.requiresLogin == true, profile.id != source.id,
                  profile.kind == source.kind, profile.host == source.host, profile.port == source.port,
                  let saved = ProxyLogin.read(source) else { return false }
            credentials = saved
        }
        profile.requiresLogin = credentials != nil
        guard profile.valid else { return false }
        if let credentials = credentials {
            guard credentials.save(profile) else { return false }
        } else if profiles.contains(where: { $0.id == profile.id && $0.requiresLogin == true }) {
            guard ProxyLogin.remove(profile) else { return false }
        }
        return activate(profile)
    }
    static func delete(_ profile: NetworkProfile) -> Bool {
        guard profile.id != selected?.id,
              profile.requiresLogin != true || ProxyLogin.remove(profile) else { return false }
        profiles = profiles.filter { $0.id != profile.id }
        return true
    }
    static func make(name: String, kind: String, host: String = "", port: Int = 0) -> NetworkProfile {
        NetworkProfile(name: name, kind: kind, host: host, port: port, dnsMode: DNSSettings.mode.rawValue,
                       dnsProvider: DNSSettings.provider.rawValue, dnsURL: DNSSettings.customURL)
    }
    static func parseLine(_ text: String, kind: String) -> (host: String, port: Int, login: ProxyLogin?)? {
        guard text.utf8.count <= 4096 else { return nil }
        let line = text.trimmingCharacters(in: .newlines)
        let parts = line.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
        guard kind == "http" || kind == "socks5", parts.count == 2 || parts.count == 4,
              parts[1].utf8.allSatisfy({ (48...57).contains($0) }),
              let port = Int(parts[1]) else { return nil }
        let host = String(parts[0])
        #if canImport(Network)
        guard IPv4Address(host) != nil else { return nil }
        #endif
        let profile = make(name: host, kind: kind, host: host, port: port)
        guard profile.valid else { return nil }
        if parts.count == 2 { return (host, port, nil) }
        let login = ProxyLogin(username: String(parts[2]), password: String(parts[3]))
        guard login.isValid(for: profile) else { return nil }
        return (host, port, login)
    }
    static func snapshot(name: String) -> NetworkProfile {
        let current = selected
        var copy = make(name: name, kind: current?.kind ?? "system", host: current?.host ?? "", port: current?.port ?? 0)
        copy.requiresLogin = current?.requiresLogin
        return copy
    }
    static func apply() {
        let profile = selected ?? make(name: "Системное подключение", kind: "system")
        let login = profile.requiresLogin == true ? ProxyLogin.read(profile) : nil
        configure(profile, login: login)
    }
    private static func configure(_ profile: NetworkProfile, login: ProxyLogin?) {
        loginUnavailable = profile.requiresLogin == true && login == nil
        #if canImport(GeckoView)
        var message: [String: Any?] = [:]
        if let login = login {
            message = ["kind": profile.kind, "host": profile.host.lowercased(), "port": profile.port,
                       "username": login.username, "password": login.password, "id": profile.id]
        }
        GeckoRuntime.dispatchEvent(type: "AniPad:ProxyLogin", message: message)
        // Keep the selected proxy in place even if Keychain is temporarily unavailable.
        GeckoRuntime.setDefaultPrefs(profile.preferences)
        #endif
    }
    @discardableResult static func reset(removeLogins: () -> Bool = ProxyLogin.removeAll) -> Bool {
        guard removeLogins() else { return false }
        store.removeObject(forKey: "network.profile")
        store.removeObject(forKey: "network.profiles")
        apply()
        NotificationCenter.default.post(name: didChange, object: nil)
        return true
    }
}

#if canImport(UIKit)
import UIKit

final class ProxyController: SettingsTable {
    private var checking: Task<Void, Never>?
    private var result: (text: String, icon: String)?
    init() { super.init("Сетевые профили") }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(clearCheck), name: ProxySettings.didChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(clearCheck), name: UIApplication.didEnterBackgroundNotification, object: nil)
    }
    override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); render() }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        checking?.cancel()
        checking = nil
    }
    @objc private func clearCheck() {
        checking?.cancel()
        checking = nil
        result = nil
        render()
    }
    private func checkProxy() {
        if checking != nil { clearCheck(); return }
        guard let profile = ProxySettings.selected, ProxySettings.usesCustomProxy else { return }
        if ProxySettings.loginUnavailable {
            showMessage("Нет данных для входа", "Смахните профиль вправо и задайте логин и пароль заново.")
            return
        }
        result = nil
        let host = Domains.selectedHost
        checking = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let probe = GeckoSiteProbe()
            let response = await probe.checkProxy(profile, site: host)
            guard !Task.isCancelled, let self = self else { return }
            self.checking = nil
            if probe.proxyConfirmed, let ms = response.milliseconds {
                let detail = response.error.map { " Сайт вернул " + $0 + "." } ?? ""
                self.result = ("HTTPS через прокси подтверждён. Ответ \(host) за \(ms) мс." + detail,
                               response.available ? "checkmark.circle.fill" : "exclamationmark.triangle")
            } else {
                self.result = (response.error ?? "Проверка не удалась.", "exclamationmark.triangle")
            }
            self.render()
        }
        render()
    }
    private var checkRow: Row {
        guard let profile = ProxySettings.selected, ProxySettings.usesCustomProxy else {
            return Row("Проверить прокси", "network", "Выберите профиль HTTP или SOCKS5.")
        }
        let title = checking != nil ? "Отменить проверку" : (result == nil ? "Проверить прокси" : "Проверить снова")
        let detail = result?.text ?? (checking != nil ? "Подключаемся к " + Domains.selectedHost + "…" : "Проверка HTTPS через Gecko, до 15 секунд.")
        return Row(title, result?.icon ?? "network", profile.name + "\n" + detail) { [weak self] in self?.checkProxy() }
    }
    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        indexPath.section == 1
    }
    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete, indexPath.section == 1 else { return }
        let profiles = ProxySettings.profiles
        guard profiles.indices.contains(indexPath.row) else { return }
        let removed = profiles[indexPath.row]
        if removed.id == ProxySettings.selected?.id {
            showMessage("Профиль используется", "Сначала переключитесь на другое подключение.")
            return
        }
        guard ProxySettings.delete(removed) else {
            showMessage("Не удалось удалить", "Не удалось удалить учётные данные из связки ключей.")
            return
        }
        render()
    }
    override func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.section == 1, ProxySettings.profiles.indices.contains(indexPath.row) else { return nil }
        let profile = ProxySettings.profiles[indexPath.row]
        guard profile.kind == "http" || profile.kind == "socks5" else { return nil }
        let action = UIContextualAction(style: .normal, title: "Логин и пароль") { [weak self] _, _, done in
            done(true)
            self?.editLogin(profile)
        }
        action.image = UIImage(systemName: "key")
        let configuration = UISwipeActionsConfiguration(actions: [action])
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }
    private func activate(_ profile: NetworkProfile) {
        guard ProxySettings.activate(profile) else {
            showMessage("Не удалось включить", "Проверьте доступ к связке ключей. При необходимости задайте логин и пароль заново.")
            return
        }
    }
    private func render() {
        let selectedID = ProxySettings.selected?.id
        sections = [
            ("Подключение", [
                checkRow,
                Row("Системное подключение", "network", "Использовать настройки сети iPad.") { [weak self] in
                    var profile = ProxySettings.make(name: "Системное подключение", kind: "system")
                    profile.id = "builtin.system"
                    self?.activate(profile)
                },
                Row("Без прокси", "globe", "Прямое подключение внутри Gecko.") { [weak self] in
                    var profile = ProxySettings.make(name: "Без прокси", kind: "direct")
                    profile.id = "builtin.direct"
                    self?.activate(profile)
                },
                Row("Добавить HTTP-прокси", "plus") { [weak self] in self?.push(ProxyEditor("http")) },
                Row("Добавить SOCKS5-прокси", "plus") { [weak self] in self?.push(ProxyEditor("socks5")) },
                Row("Сохранить текущее подключение и DNS", "square.and.arrow.down") { [weak self] in self?.saveSnapshot() }
            ]),
            ("Сохранённые профили", ProxySettings.profiles.map { profile in
                Row(profile.name, profile.id == selectedID ? "checkmark.circle.fill" : "network",
                    profile.kind == "http" || profile.kind == "socks5" ? "\(profile.host):\(profile.port)" + (profile.requiresLogin == true ? " · С авторизацией" : "") : nil) { [weak self] in
                    self?.activate(profile)
                }
            }),
            ("", [Row("Как это работает", "info.circle", "Профиль сохраняет прокси и текущие настройки DNS. Изменения действуют в Gecko для всех окон. Загрузки обновлений используют системную сеть. Логин и пароль хранятся в связке ключей iPad. Смахните профиль вправо, чтобы изменить их. HTTP и SOCKS5 не шифруют обмен с прокси, включая авторизацию.")])
        ]
    }
    private func saveSnapshot() {
        let alert = UIAlertController(title: "Новый профиль", message: "Сохранить текущее подключение и настройки DNS.", preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "Название" }
        alert.addAction(UIAlertAction(title: "Сохранить и включить", style: .default) { [weak self, weak alert] _ in
            guard let name = alert?.textFields?.first?.text else { return }
            let profile = ProxySettings.snapshot(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
            guard profile.valid else {
                self?.showMessage("Не удалось сохранить", "Проверьте название и настройки DNS.")
                return
            }
            guard ProxySettings.saveAndActivate(profile, login: nil) else {
                self?.showMessage("Не удалось сохранить", "Не удалось сохранить учётные данные в связке ключей. Разблокируйте iPad и повторите.")
                return
            }
        })
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        present(alert, animated: true)
    }
    private func addLoginFields(to alert: UIAlertController) {
        alert.addTextField {
            $0.placeholder = "Логин (необязательно)"
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
            $0.textContentType = .username
        }
        alert.addTextField {
            $0.placeholder = "Пароль"
            $0.isSecureTextEntry = true
            $0.textContentType = .password
        }
    }
    private func credentials(in fields: [UITextField]) -> ProxyLogin? {
        let username = fields.first?.text ?? ""
        let password = fields.last?.text ?? ""
        return username.isEmpty && password.isEmpty ? nil : ProxyLogin(username: username, password: password)
    }
    private func editLogin(_ profile: NetworkProfile) {
        let alert = UIAlertController(title: "Логин и пароль прокси",
            message: "Введите новые данные. Оставьте оба поля пустыми, чтобы отключить авторизацию. HTTP и SOCKS5 не шифруют обмен с прокси.", preferredStyle: .alert)
        addLoginFields(to: alert)
        alert.addAction(UIAlertAction(title: "Сохранить и включить", style: .default) { [weak self, weak alert] _ in
            guard let self = self, let fields = alert?.textFields else { return }
            let login = self.credentials(in: fields)
            var updated = profile
            updated.requiresLogin = login != nil
            guard login?.isValid(for: updated) ?? true else {
                self.showMessage("Проверьте данные", "Логин или пароль не подходит для выбранного типа прокси.")
                return
            }
            guard ProxySettings.saveAndActivate(updated, login: login) else {
                self.showMessage("Не удалось сохранить", "Не удалось обновить учётные данные в связке ключей.")
                return
            }
        })
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        present(alert, animated: true)
    }
}

private final class ProxyEditor: SettingsTable {
    private let kind: String
    private let fields = ["Название", "Сервер без схемы", "Порт", "Логин (необязательно)", "Пароль"].map { title in
        let field = UITextField()
        field.placeholder = title
        field.accessibilityLabel = title
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.clearButtonMode = .whileEditing
        return field
    }
    private var probe: ProxyProbe?
    private var result: String?

    override init(_ kind: String) {
        self.kind = kind
        super.init(kind == "http" ? "HTTP-прокси" : "SOCKS5-прокси")
        fields[2].keyboardType = .numberPad
        fields[3].textContentType = .username
        fields[4].isSecureTextEntry = true
        fields[4].textContentType = .password
        for field in fields.dropFirst() {
            field.addTarget(self, action: #selector(clearResult), for: .editingChanged)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(clearResult), name: UIApplication.didEnterBackgroundNotification, object: nil)
        let paste = Row("Вставить из буфера", "doc.on.clipboard", "IP:порт или IP:порт:логин:пароль") { [weak self] in
            self?.pasteProxy()
        }
        sections = [("Профиль", fields.map { Row($0.placeholder ?? "", "") } + [paste]),
                    ("", [Row("Проверить", "network") { [weak self] in self?.submit(save: false) },
                          Row("Сохранить и включить", "checkmark.circle") { [weak self] in self?.submit(save: true) }])]
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        clearResult()
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 && fields.indices.contains(indexPath.row) {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.selectionStyle = .none
            let field = fields[indexPath.row]
            field.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(field)
            let margins = cell.contentView.layoutMarginsGuide
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
                field.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
                field.topAnchor.constraint(equalTo: margins.topAnchor),
                field.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
                field.heightAnchor.constraint(greaterThanOrEqualToConstant: 24)
            ])
            return cell
        }
        let cell = super.tableView(tableView, cellForRowAt: indexPath)
        if indexPath.section == 1 && indexPath.row == 0 {
            var content = UIListContentConfiguration.subtitleCell()
            content.text = probe == nil ? "Проверить прокси" : "Отменить проверку"
            content.secondaryText = result ?? "Проверка займёт до 15 секунд. Профиль не сохранится."
            content.secondaryTextProperties.numberOfLines = 0
            content.image = UIImage(systemName: probe == nil ? "network" : "stop.circle")
            cell.contentConfiguration = content
        }
        return cell
    }
    private func updateCheck() {
        tableView.reloadRows(at: [IndexPath(row: 0, section: 1)], with: .none)
    }
    @objc private func clearResult() {
        guard result != nil || probe != nil else { return }
        probe?.cancel()
        probe = nil
        result = nil
        updateCheck()
    }
    private func pasteProxy() {
        guard let text = UIPasteboard.general.string,
              let proxy = ProxySettings.parseLine(text, kind: kind) else {
            showMessage("Не удалось вставить прокси", "Скопируйте одну строку в формате IPv4:порт или IPv4:порт:логин:пароль.")
            return
        }
        view.endEditing(true)
        clearResult()
        if (fields[0].text ?? "").isEmpty || fields[0].text == fields[1].text {
            fields[0].text = proxy.host
        }
        fields[1].text = proxy.host
        fields[2].text = String(proxy.port)
        fields[3].text = proxy.login?.username
        fields[4].text = proxy.login?.password
    }
    private func submit(save: Bool) {
        view.endEditing(true)
        if probe != nil && !save { clearResult(); return }
        let values = fields.map { $0.text ?? "" }
        let name = values[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let host = values[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = ProxySettings.make(name: name.isEmpty && !save ? host : name, kind: kind,
            host: host, port: Int(values[2].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0)
        let login = values[3].isEmpty && values[4].isEmpty ? nil : ProxyLogin(username: values[3], password: values[4])
        guard profile.valid, login?.isValid(for: profile) ?? true else {
            showMessage("Проверьте данные", save && name.isEmpty ? "Введите название профиля." : "Проверьте адрес и порт. Для авторизации заполните оба поля.")
            return
        }
        clearResult()
        if save {
            guard ProxySettings.saveAndActivate(profile, login: login) else {
                showMessage("Не удалось сохранить", "Проверьте доступ к связке ключей iPad.")
                return
            }
            navigationController?.popViewController(animated: true)
            return
        }
        let test = ProxyProbe(profile: profile)
        probe = test
        result = "Проверяем соединение…"
        updateCheck()
        test.run(kind: kind, login: login, site: Domains.selectedHost) { [weak self] message in
            self?.probe = nil
            self?.result = message
            self?.updateCheck()
        }
    }
}
#endif
