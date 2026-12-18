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
    private var checked = false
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
        task = Task { [weak self] in
            async let dnsCheck = DNSSettings.check()
            async let mirrors = MirrorManager.shared.checkAll()
            let status: String
            do {
                let item = try await AddonRuntime.shared.list().first { $0.id == blocker }
                status = item.map { $0.metaData.enabled ? "Включён" : "Отключён" } ?? "Не установлен"
            } catch { status = "Не удалось получить состояние расширения" }
            let (answer, results) = await (dnsCheck, mirrors)
            guard !Task.isCancelled, let self = self else { return }
            self.monitor?.cancel()
            self.monitor = nil
            self.dns = answer
            self.addon = status
            self.probes = results
            if results.contains(where: { $0.available }) {
                self.network = "Есть доступ к AnimeLib по HTTPS"
            } else if !self.offline {
                self.network = "Доступ к AnimeLib не подтверждён. Причина может быть на стороне сайта."
            }
            self.task = nil
            self.render()
        }
        render()
    }
    private func render() {
        let host = site.flatMap { URL(string: $0.current)?.host } ?? Domains.selectedHost
        let results = Domains.hosts.map { domain -> Row in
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
            ("HTTPS через сеть iPadOS", results),
            ("Приложение", [
                Row("AniPad", "info.circle", AppInfo.version),
                Row("Gecko", "globe", GeckoRuntime.version),
                Row("iPadOS", "ipad", UIDevice.current.systemVersion),
                Row("Helper и JIT", "cpu", AniPadJITStatus() + "\nФлаг проверяется при запуске вкладки. Время работы JIT неизвестно."),
                Row("uBlock Origin", "shield", addon),
                Row("Видеосервисы", "play.rectangle", "Gecko не сообщает адрес активного видеосервиса. Проверьте воспроизведение в плеере.")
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
