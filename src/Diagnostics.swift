import UIKit
import Network
import GeckoView

final class DiagnosticsController: SettingsTable {
    private weak var site: Site?
    private var task: Task<Void, Never>?
    private var monitor: NWPathMonitor?
    private var offline = false
    private var network = "Проверка ещё не запускалась"
    private var dns = "Нет результата"
    private var addon = "Нет данных"
    private var probes = [MirrorProbe]()
    private var videoProbes = [MirrorProbe]()
    private var checked = false
    private var currentHost: String {
        guard let raw = site?.current, let url = URL(string: raw),
              Domains.isSite(url), let host = url.host else { return HomeSite.selected.host }
        return host
    }
    private var checkedHosts: [String] {
        var hosts = [currentHost]
        for host in Domains.hosts + HomeSite.allCases.map({ $0.host }) where !hosts.contains(host) { hosts.append(host) }
        return hosts
    }
    init(site: Site) {
        self.site = site
        super.init("Диагностика соединения")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        render()
        NotificationCenter.default.addObserver(self, selector: #selector(stop), name: UIApplication.didEnterBackgroundNotification, object: nil)
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stop()
    }
    @objc private func stop() {
        monitor?.cancel()
        monitor = nil
        task?.cancel()
        if task != nil {
            task = nil
            network = "Проверка прервана"
            dns = "Нет результата"
            render()
        }
    }
    private func check() {
        guard task == nil else { return }
        checked = true
        offline = false
        network = "Проверяем…"
        dns = "Проверяем…"
        probes = []
        videoProbes = []
        let path = NWPathMonitor()
        monitor = path
        path.pathUpdateHandler = { [weak self, weak path] state in
            DispatchQueue.main.async {
                guard let self = self, let path = path, self.monitor === path else { return }
                path.cancel()
                self.offline = state.status == .unsatisfied
                self.network = state.status == .satisfied ? "Сеть доступна. Проверяем выход в интернет…" : "Нет активного подключения к сети"
                self.render()
            }
        }
        path.start(queue: DispatchQueue.global(qos: .utility))
        let host = currentHost
        let hosts = checkedHosts
        task = Task { [weak self] in
            async let dnsCheck = DNSSettings.check(host: host)
            async let mirrors = MirrorManager.shared.checkAll(hosts: hosts)
            async let video = MirrorManager.shared.checkVideoServices()
            let status: String
            do {
                let item = try await AddonRuntime.shared.list().first { $0.id == blocker }
                status = item.map { $0.metaData.enabled ? "Включён" : "Отключён" } ?? "Не установлен"
            } catch { status = "Не удалось получить состояние расширения" }
            let (answer, results, videoResults) = await (dnsCheck, mirrors, video)
            guard !Task.isCancelled, let self = self else { return }
            self.monitor?.cancel()
            self.monitor = nil
            self.dns = answer
            self.addon = status
            self.probes = results
            self.videoProbes = videoResults
            if results.first(where: { $0.host == host })?.available == true {
                self.network = "Есть доступ к \(host) по HTTPS через Gecko"
            } else if !self.offline {
                self.network = "Доступ к \(host) не подтверждён. Подробности в результатах HTTPS."
            }
            self.task = nil
            self.render()
        }
        render()
    }
    private func render() {
        let host = currentHost
        let results = checkedHosts.map { domain -> Row in
            let probe = probes.first { $0.host == domain }
            let symbol = probe.map { $0.available ? "checkmark.circle" : "exclamationmark.triangle" } ?? "circle"
            return Row(domain, symbol, probe?.summary ?? (task == nil ? "Нет результата" : "Проверяем…"))
        }
        sections = [
            ("", [
                Row(task != nil ? "Проверяем…" : (checked ? "Повторить" : "Проверить подключение"), "arrow.clockwise") { [weak self] in self?.check() },
                Row("Скопировать отчёт", "doc.on.doc") { [weak self] in self?.copyReport() }
            ]),
            ("Подключение", [
                Row("Интернет", "wifi", network),
                Row("Текущий домен", "globe", host),
                Row("DNS в Gecko", "lock.shield", DNSSettings.summary + "\n" + dns),
                Row("Последняя ошибка страницы", "safari", site?.lastIssue ?? "Нет зарегистрированных ошибок")
            ]),
            ("Сайты Lib и зеркала через HTTPS Gecko", results),
            ("Видеосервисы по HTTPS", MirrorManager.videoHosts.map { domain in
                let result = videoProbes.first { $0.host == domain }
                return Row(domain, "play.rectangle", result?.summary ?? "Нет результата")
            } + [Row("Что проверяется", "info.circle", "HTTPS-доступ к домену сервиса. Конкретная серия и CDN могут быть недоступны даже при успешной проверке. Перенаправления показаны как HTTP 3xx.")]),
            ("Приложение", [
                Row("AniPad", "info.circle", AppInfo.version),
                Row("Gecko", "globe", GeckoRuntime.version),
                Row("iPadOS", "ipad", UIDevice.current.systemVersion),
                Row("Helper и JIT", "cpu", AniPadJITStatus() + "\nФлаг проверяется при запуске вкладки. Время работы JIT неизвестно."),
                Row("uBlock Origin", "shield", addon),
                Row("Проверка воспроизведения", "play.rectangle", "Доступность конкретной серии проверяется в плеере.")
            ])
        ]
    }
    private func copyReport() {
        let lines = sections.dropFirst().flatMap { section in
            [section.0] + section.1.map { $0.title + " — " + ($0.detail ?? "Нет данных") }
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        showMessage("Отчёт скопирован", "Его можно вставить в сообщение.")
    }
}
