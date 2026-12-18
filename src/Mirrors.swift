import Foundation
#if canImport(UIKit)
import UIKit
#endif

// Official mirror announcement: https://t.me/s/mangalib_social/170
// Additional official announcement: https://t.me/s/mangalib_social?before=153
// Keep this list explicit so an unrelated subdomain cannot become a mirror.
enum Domains {
    static let hosts = ["animelib.org", "v3.animelib.org", "v5.animelib.org"]
    static var selectedHost: String {
        get {
            let saved = UserDefaults.standard.string(forKey: "network.mirror") ?? hosts[0]
            return hosts.contains(saved) ? saved : hosts[0]
        }
        set { if hosts.contains(newValue) { UserDefaults.standard.set(newValue, forKey: "network.mirror") } }
    }
    static var home: String { "https://\(selectedHost)/ru" }
    static func isSite(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.user == nil && url.password == nil &&
            (url.port == nil || url.port == 443) && hosts.contains(url.host?.lowercased() ?? "")
    }
    static func isInternal(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        if isSite(url) { return true }
        return ["anilib.me", "lib.social", "auth.hentaicdn.org", "accounts.google.com", "id.vk.com",
                "oauth.vk.com", "oauth.yandex.ru", "passport.yandex.ru"].contains {
            host == $0 || host.hasSuffix("." + $0)
        }
    }
    static func rewrite(_ url: URL, to host: String) -> URL? {
        guard isSite(url), hosts.contains(host), var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let sensitive = ["auth", "oauth", "oauth2", "callback", "login", "reset-password", "verify", "token"]
        if url.host?.lowercased() != host && url.pathComponents.contains(where: { sensitive.contains($0.lowercased()) }) {
            return URL(string: "https://\(host)/ru")
        }
        parts.host = host
        // Login codes and authorization fragments must stay on their original origin.
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }
    static func markWorking(_ url: URL) {
        if isSite(url), let host = url.host?.lowercased() {
            UserDefaults.standard.set(host, forKey: "network.lastWorkingMirror")
        }
    }
    static func reset() {
        UserDefaults.standard.removeObject(forKey: "network.mirror")
        UserDefaults.standard.removeObject(forKey: "network.lastWorkingMirror")
        UserDefaults.standard.removeObject(forKey: "network.autoMirror")
    }
}

struct MirrorProbe {
    let host: String
    let milliseconds: Int?
    let error: String?
    var available: Bool { error == nil && milliseconds != nil }
    var summary: String { error ?? "Доступен, \(milliseconds ?? 0) мс" }
}

private final class MirrorRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.map(Domains.isSite) == true ? request : nil)
    }
}

@MainActor final class MirrorManager {
    static let shared = MirrorManager()
    private var attempted = Set<String>()
    private var switching = false
    var autoSwitch: Bool {
        get { UserDefaults.standard.bool(forKey: "network.autoMirror") }
        set { UserDefaults.standard.set(newValue, forKey: "network.autoMirror") }
    }
    func resetFailover() { attempted.removeAll() }
    func probe(_ host: String) async -> MirrorProbe {
        guard Domains.hosts.contains(host), let url = URL(string: "https://\(host)/ru") else {
            return MirrorProbe(host: host, milliseconds: nil, error: "Неизвестный домен")
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 15
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: MirrorRedirectGuard(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let started = ProcessInfo.processInfo.systemUptime
        do {
            let (data, response) = try await session.data(from: url)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, let finalURL = http.url, Domains.isSite(finalURL) else {
                return MirrorProbe(host: host, milliseconds: nil, error: "Перенаправление за пределы AnimeLib")
            }
            guard finalURL.host?.lowercased() == host else {
                return MirrorProbe(host: host, milliseconds: nil, error: "Сайт перенаправляет на другой домен AnimeLib")
            }
            guard (200...299).contains(http.statusCode) else {
                return MirrorProbe(host: host, milliseconds: nil, error: "HTTP \(http.statusCode)")
            }
            let html = String(decoding: data.prefix(524288), as: UTF8.self).lowercased()
            guard http.mimeType?.lowercased() == "text/html", html.contains("animelib"), html.contains("<html") else {
                return MirrorProbe(host: host, milliseconds: nil, error: "Содержимое AnimeLib не подтверждено")
            }
            return MirrorProbe(host: host, milliseconds: Int((ProcessInfo.processInfo.systemUptime - started) * 1000), error: nil)
        } catch {
            let code = (error as NSError).code
            let message: String
            switch code {
            case NSURLErrorCancelled: message = "Проверка отменена"
            case NSURLErrorTimedOut: message = "Сервер не ответил вовремя"
            case NSURLErrorNotConnectedToInternet: message = "Нет подключения к интернету"
            case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: message = "Не удалось определить адрес сервера (DNS)"
            case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted,
                 NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateHasUnknownRoot:
                message = "Не удалось проверить защищённое соединение (TLS)"
            default: message = "Ошибка подключения, код \(code)"
            }
            return MirrorProbe(host: host, milliseconds: nil, error: message)
        }
    }
    func checkAll() async -> [MirrorProbe] {
        await withTaskGroup(of: MirrorProbe.self) { group in
            for host in Domains.hosts {
                group.addTask { await self.probe(host) }
            }
            var results = [MirrorProbe]()
            for await result in group { results.append(result) }
            return Domains.hosts.compactMap { host in results.first { $0.host == host } }
        }
    }
    func fallback(from url: URL, playing: Bool) async -> URL? {
        guard autoSwitch, !playing, !switching, Domains.isSite(url), let current = url.host?.lowercased() else { return nil }
        switching = true
        defer { switching = false }
        attempted.insert(current)
        let last = UserDefaults.standard.string(forKey: "network.lastWorkingMirror")
        let candidates = Domains.hosts.sorted { $0 == last && $1 != last }
        for host in candidates where !attempted.contains(host) {
            attempted.insert(host)
            let result = await probe(host)
            guard !Task.isCancelled else { return nil }
            if result.available {
                return Domains.rewrite(url, to: host)
            }
        }
        return nil
    }
}

#if canImport(UIKit)
@MainActor final class MirrorViewController: UITableViewController {
    private let currentURL: URL?
    private let onSwitch: (URL) -> Void
    private let canSwitch: () -> Bool
    private var results = [String: MirrorProbe]()
    private var checking: Task<Void, Never>?
    init(currentURL: URL?, canSwitch: @escaping () -> Bool = { true }, onSwitch: @escaping (URL) -> Void) {
        self.currentURL = currentURL
        self.canSwitch = canSwitch
        self.onSwitch = onSwitch
        super.init(style: .insetGrouped)
        title = "Зеркала AnimeLib"
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Проверить", style: .plain, target: self, action: #selector(check))
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        checking?.cancel()
        checking = nil
        navigationItem.rightBarButtonItem?.isEnabled = true
    }
    override func numberOfSections(in tableView: UITableView) -> Int { 2 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? Domains.hosts.count : 1 }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "Основной домен и зеркала" : "При сетевой ошибке"
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 ? "Путь страницы сохраняется. На другом домене может понадобиться повторный вход. Проверка выполняется через системное соединение iPadOS." : "Автоподбор включается только при ошибке загрузки и приостановлен во время воспроизведения видео."
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0
        cell.textLabel?.font = .preferredFont(forTextStyle: .body)
        cell.detailTextLabel?.font = .preferredFont(forTextStyle: .footnote)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.numberOfLines = 0
        if indexPath.section == 0 {
            let host = Domains.hosts[indexPath.row]
            cell.textLabel?.text = host
            cell.detailTextLabel?.text = results[host]?.summary ?? (indexPath.row == 0 ? "Основной домен" : "Официальное зеркало команды Lib")
            cell.accessoryType = Domains.selectedHost == host ? .checkmark : .none
            cell.imageView?.image = UIImage(systemName: "globe")
        } else {
            cell.textLabel?.text = "Подбирать доступное зеркало"
            let toggle = UISwitch()
            toggle.isOn = MirrorManager.shared.autoSwitch
            toggle.addTarget(self, action: #selector(changed(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            cell.selectionStyle = .none
        }
        return cell
    }
    @objc private func changed(_ sender: UISwitch) { MirrorManager.shared.autoSwitch = sender.isOn }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 0 else { return }
        guard canSwitch() else {
            let alert = UIAlertController(title: "Идёт воспроизведение", message: "Приостановите видео перед сменой зеркала.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Понятно", style: .default))
            present(alert, animated: true)
            return
        }
        let host = Domains.hosts[indexPath.row]
        MirrorManager.shared.resetFailover()
        let destination = currentURL.flatMap { Domains.rewrite($0, to: host) } ?? URL(string: "https://\(host)/ru")!
        onSwitch(destination)
        tableView.reloadData()
    }
    @objc private func check() {
        checking?.cancel()
        navigationItem.rightBarButtonItem?.isEnabled = false
        navigationItem.rightBarButtonItem?.title = "Проверяем…"
        checking = Task { [weak self] in
            let values = await MirrorManager.shared.checkAll()
            guard !Task.isCancelled, let self = self else { return }
            self.results = Dictionary(uniqueKeysWithValues: values.map { ($0.host, $0) })
            self.navigationItem.rightBarButtonItem?.isEnabled = true
            self.navigationItem.rightBarButtonItem?.title = "Проверить"
            self.tableView.reloadData()
        }
    }
}
#endif
