import Foundation
#if canImport(UIKit)
import UIKit
#endif
#if canImport(GeckoView)
import GeckoView
#endif

enum HomeSite: String, CaseIterable {
    case anime = "AnimeLib", manga = "MangaLib", slash = "SlashLib", ranobe = "RanobeLib", hentai = "HentaiLib"

    var title: String { self == .slash ? "SlashLib (YaoiLib)" : rawValue }
    var host: String {
        switch self {
        case .anime: return Domains.selectedHost
        case .manga: return LinkPolicy.manga
        case .slash: return LinkPolicy.slash
        case .ranobe: return LinkPolicy.ranobe
        case .hentai: return LinkPolicy.hentai
        }
    }

    static var selected: HomeSite {
        get { HomeSite(rawValue: UserDefaults.standard.string(forKey: "homeSite") ?? "") ?? .anime }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "homeSite") }
    }
}

// Official mirror announcement: https://t.me/s/mangalib_social/170
// Additional official announcement: https://t.me/s/mangalib_social?before=153
// Keep this list explicit so an unrelated subdomain cannot become a mirror.
enum Domains {
    static var hosts: [String] { LinkPolicy.animeHosts }
    static var selectedHost: String {
        get {
            let saved = UserDefaults.standard.string(forKey: "network.mirror") ?? hosts[0]
            return hosts.contains(saved) ? saved : hosts[0]
        }
        set { if hosts.contains(newValue) { UserDefaults.standard.set(newValue, forKey: "network.mirror") } }
    }
    static var home: String { "https://\(HomeSite.selected.host)/ru" }
    static func isAnimeLib(_ url: URL) -> Bool {
        hosts.contains(LinkPolicy.secureHost(url) ?? "")
    }
    static func isSite(_ url: URL) -> Bool {
        LinkPolicy.sites.contains(LinkPolicy.secureHost(url) ?? "")
    }
    static func isInternal(_ url: URL) -> Bool {
        guard let host = LinkPolicy.secureHost(url) else { return false }
        if isSite(url) { return true }
        return ["anilib.me", "lib.social", "auth.hentaicdn.org", "accounts.google.com", "id.vk.com",
                "oauth.vk.com", "oauth.yandex.ru", "passport.yandex.ru"].contains {
            host == $0 || host.hasSuffix("." + $0)
        }
    }
    static func savedLink(_ url: URL) -> URL? {
        guard isSite(url) else { return nil }
        return isAnimeLib(url) ? rewrite(url, to: selectedHost) : url
    }
    static func rewrite(_ url: URL, to host: String) -> URL? {
        guard isAnimeLib(url), hosts.contains(host), var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let sensitive = ["auth", "oauth", "oauth2", "callback", "login", "reset-password", "verify", "token"]
        if url.host?.lowercased() != host && url.pathComponents.contains(where: { sensitive.contains($0.lowercased()) }) {
            return URL(string: "https://\(host)/ru")
        }
        parts.host = host
        return parts.url.flatMap(LinkPolicy.clean)
    }
    static func markWorking(_ url: URL) {
        if isAnimeLib(url), let host = url.host?.lowercased() {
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
    static func contentMatches(_ html: String, host: String) -> Bool {
        let markers: [String]
        switch host {
        case let value where LinkPolicy.validMirrorHost(value): markers = ["animelib"]
        case LinkPolicy.manga: markers = ["mangalib"]
        case LinkPolicy.slash, "v2.shlib.life": markers = ["slashlib", "yaoilib"]
        case LinkPolicy.ranobe: markers = ["ranobelib"]
        case LinkPolicy.hentai: markers = ["hentailib"]
        default: return false
        }
        let text = html.lowercased()
        return text.contains("<html") && markers.contains(where: { text.contains($0) })
    }
}

#if canImport(GeckoView)
@MainActor final class GeckoSiteProbe {
    private var completion: CheckedContinuation<MirrorProbe, Never>?
    private var timeout: Task<Void, Never>?
    private var stream: InputStream?
    private var host = ""
    private var path = "/ru"
    enum Purpose { case site, video, announcements }
    private var mode = Purpose.site
    private var proof: String?
    private(set) var proxyConfirmed = false
    var html = ""

    func checkProxy(_ profile: NetworkProfile, site: String) async -> MirrorProbe {
        let token = UUID().uuidString
        let path = "/ru?anipad_check=" + UUID().uuidString
        proof = token
        GeckoRuntime.dispatchEvent(type: "AniPad:ProxyCheck", message: [
            "proof": token, "url": "https://" + site + path, "kind": profile.kind,
            "host": profile.host.lowercased(), "port": profile.port
        ])
        defer { GeckoRuntime.dispatchEvent(type: "AniPad:ProxyCheck", message: ["proof": token]) }
        return await run(site, path: path)
    }

    func run(_ host: String, path: String = "/ru", mode: Purpose = .site) async -> MirrorProbe {
        self.path = path
        self.mode = mode
        self.host = host
        return await withTaskCancellationHandler(operation: {
            await withCheckedContinuation { continuation in
                completion = continuation
                guard !Task.isCancelled else { finish(error: "Проверка отменена"); return }
                timeout = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 15_000_000_000)
                    guard !Task.isCancelled else { return }
                    self?.finish(error: "Сайт не ответил за 15 секунд")
                }
                Task { await fetch() }
            }
        }, onCancel: { Task { @MainActor in self.finish(error: "Проверка отменена") } })
    }

    private func fetch() async {
        guard completion != nil else { return }
        let start = ProcessInfo.processInfo.systemUptime
        do {
            var request = WebRequest(uri: "https://\(host)\(path)")
            request.cacheMode = .noStore
            request.header("Cache-Control", "no-cache, no-store")
            let response = try await GeckoWebExecutor.fetch(request, flags: [.anonymous, .noRedirects])
            guard completion != nil else { response.body?.close(); return }
            if proof != nil && response.statusCode == 407 {
                response.body?.close()
                finish(error: "Прокси запросил авторизацию. Проверьте логин и пароль.")
                return
            }
            guard let url = URL(string: response.uri), LinkPolicy.secureHost(url) == host,
                  response.isSecure, !response.redirected else {
                response.body?.close()
                finish(error: "Безопасный конечный домен не подтверждён")
                return
            }
            if let proof = proof {
                response.body?.close()
                guard response.uri == request.uri, response.header("X-AniPad-Proxy-Route") == proof else {
                    finish(error: "Сайт ответил, но Gecko не подтвердил подключение через выбранный прокси.")
                    return
                }
                proxyConfirmed = true
                let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
                finish(milliseconds: elapsed, error: (200...299).contains(response.statusCode) ? nil : "HTTP \(response.statusCode)")
                return
            }
            guard (200...299).contains(response.statusCode) else {
                response.body?.close()
                let prefix = mode == .video ? "Сервер ответил по HTTPS, " : ""
                finish(error: prefix + "HTTP \(response.statusCode)")
                return
            }
            if mode == .video {
                response.body?.close()
                finish(milliseconds: Int((ProcessInfo.processInfo.systemUptime - start) * 1000))
                return
            }
            guard response.header("Content-Type")?.lowercased().hasPrefix("text/html") == true,
                  let body = response.body else {
                response.body?.close()
                finish(error: "Содержимое сайта не подтверждено")
                return
            }
            response.setReadTimeout(8)
            stream = body
            let readingFeed = mode == .announcements
            let html = await Task.detached { () -> String in
                body.open()
                defer { body.close() }
                var data = Data()
                var buffer = [UInt8](repeating: 0, count: 8192)
                while data.count < 524288 {
                    let count = body.read(&buffer, maxLength: min(buffer.count, 524288 - data.count))
                    if count <= 0 { break }
                    data.append(contentsOf: buffer.prefix(count))
                    if !readingFeed && String(decoding: data.suffix(count + 7), as: UTF8.self).lowercased().contains("</head>") { break }
                }
                return String(decoding: data, as: UTF8.self).lowercased()
            }.value
            stream = nil
            self.html = html
            if mode == .announcements {
                finish(milliseconds: Int((ProcessInfo.processInfo.systemUptime - start) * 1000))
                return
            }
            guard MirrorProbe.contentMatches(html, host: host) else {
                finish(error: "Содержимое сайта Lib не подтверждено")
                return
            }
            finish(milliseconds: Int((ProcessInfo.processInfo.systemUptime - start) * 1000))
        } catch {
            let kind = (error as? WebRequestError)?.kind.rawValue ?? "unknown"
            finish(error: proof == nil ? ConnectionIssue.message(kind) : ConnectionIssue.proxyMessage(kind))
        }
    }

    private func finish(milliseconds: Int? = nil, error: String? = nil) {
        timeout?.cancel()
        timeout = nil
        stream?.close()
        stream = nil
        completion?.resume(returning: MirrorProbe(host: host, milliseconds: milliseconds, error: error))
        completion = nil
    }
}
#endif

@MainActor final class MirrorManager {
    static let shared = MirrorManager()
    private var attempted = Set<String>()
    private var switching = false
    var autoSwitch: Bool {
        get { UserDefaults.standard.bool(forKey: "network.autoMirror") }
        set { UserDefaults.standard.set(newValue, forKey: "network.autoMirror") }
    }
    func resetFailover() { attempted.removeAll() }
    nonisolated static func announcedMirrors(_ html: String) -> [String] {
        let pattern = #"href="https://((?:v[0-9]{1,4}\.)?animelib\.org)(?:/ru)?/?""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var hosts = Set<String>()
        for block in html.components(separatedBy: "tgme_widget_message_wrap")
            where block.contains("data-post=\"mangalib_social/") &&
                !block.contains("tgme_widget_message_forwarded_from") {
            guard let start = block.range(of: "tgme_widget_message_text"),
                  let end = block.range(of: "</div>", range: start.upperBound..<block.endIndex) else { continue }
            let body = String(block[start.upperBound..<end.lowerBound])
            for match in regex.matches(in: body, range: NSRange(body.startIndex..., in: body)) {
                if let range = Range(match.range(at: 1), in: body) {
                    let host = String(body[range])
                    if LinkPolicy.validMirrorHost(host) { hosts.insert(host) }
                }
            }
        }
        return hosts.sorted()
    }
    func refreshOfficial() async -> String {
        #if canImport(GeckoView)
        let source = GeckoSiteProbe()
        let result = await source.run("t.me", path: "/s/mangalib_social?q=animelib.org", mode: .announcements)
        guard result.available, !Task.isCancelled else { return result.error ?? "Не удалось получить официальный список" }
        let candidates = Self.announcedMirrors(source.html)
        guard !candidates.isEmpty else { return "Объявлений зеркал не найдено. Сохранён прежний список." }
        var added = [String]()
        for host in candidates.prefix(15) where !Domains.hosts.contains(host) {
            let probe = await GeckoSiteProbe().run(host)
            guard !Task.isCancelled else { return "Обновление отменено" }
            if probe.available { added.append(host) }
        }
        let saved = Array(Domains.hosts.dropFirst(3))
        added = Array(added.prefix(max(0, 12 - saved.count)))
        LinkPolicy.mirrorsStore.set(saved + added, forKey: "network.officialMirrors")
        return "Официальный канал проверен. Новых доступных зеркал: \(added.count)."
        #else
        return "Gecko недоступен"
        #endif
    }
    // AnimeLib /api/episodes/{id} and /api/constants?fields[]=videoServers.
    static let videoHosts = ["kodikplayer.com", "video1.cdnlibs.org", "video2.cdnlibs.org", "video1.imglib.info"]
    func checkVideoServices() async -> [MirrorProbe] {
        #if canImport(GeckoView)
        return await withTaskGroup(of: MirrorProbe.self) { group in
            for host in Self.videoHosts {
                group.addTask { await GeckoSiteProbe().run(host, path: "/", mode: .video) }
            }
            var results = [MirrorProbe]()
            for await result in group { results.append(result) }
            return results
        }
        #else
        return []
        #endif
    }
    func probe(_ host: String) async -> MirrorProbe {
        guard LinkPolicy.sites.contains(host) else {
            return MirrorProbe(host: host, milliseconds: nil, error: "Неизвестный домен")
        }
        #if canImport(GeckoView)
        return await GeckoSiteProbe().run(host)
        #else
        return MirrorProbe(host: host, milliseconds: nil, error: "Gecko недоступен")
        #endif
    }
    func checkAll(hosts: [String] = Domains.hosts) async -> [MirrorProbe] {
        await withTaskGroup(of: MirrorProbe.self) { group in
            for host in hosts {
                group.addTask { await self.probe(host) }
            }
            var results = [MirrorProbe]()
            for await result in group { results.append(result) }
            return hosts.compactMap { host in results.first { $0.host == host } }
        }
    }
    func fallback(from url: URL, playing: Bool) async -> URL? {
        guard autoSwitch, !playing, !switching, Domains.isAnimeLib(url), let current = url.host?.lowercased() else { return nil }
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
        navigationItem.leftItemsSupplementBackButton = true
        navigationItem.leftBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "arrow.triangle.2.circlepath"), style: .plain, target: self, action: #selector(refreshList))
        navigationItem.leftBarButtonItem?.accessibilityLabel = "Обновить список из канала команды Lib"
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
        section == 0 ? "Путь и выбранная серия сохраняются. На другом домене может понадобиться повторный вход. Проверка выполняется через Gecko с выбранными настройками DNS." : "Автоподбор включается только при ошибке загрузки и приостановлен во время воспроизведения видео."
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
    @objc private func refreshList() {
        checking?.cancel()
        navigationItem.rightBarButtonItem?.isEnabled = false
        navigationItem.rightBarButtonItem?.title = "Обновляем…"
        checking = Task { [weak self] in
            let message = await MirrorManager.shared.refreshOfficial()
            guard !Task.isCancelled, let self = self else { return }
            self.navigationItem.rightBarButtonItem?.isEnabled = true
            self.navigationItem.rightBarButtonItem?.title = "Проверить"
            self.tableView.reloadData()
            let alert = UIAlertController(title: "Официальные зеркала", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Готово", style: .default))
            self.present(alert, animated: true)
        }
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
