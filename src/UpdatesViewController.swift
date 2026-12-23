import UIKit
import CryptoKit

private final class UpdateService: NSObject, URLSessionDownloadDelegate {
    static let shared = UpdateService()
    var release: UpdateRelease?
    var status = "Проверка ещё не выполнялась"
    var changed: (() -> Void)?
    var busy = false
    var progress: Float?
    var newerRelease: Bool {
        guard let release = release, let candidate = UpdateVersion(release.tag_name),
              let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let current = UpdateVersion(installed) else { return false }
        return candidate > current
    }
    var verifiedFile: URL?
    private var download: URLSessionDownloadTask?
    private var preparation: Task<Void, Never>?
    private var expectedHash = ""
    private var expectedSize: Int64 = 0
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 900
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()
    static var directory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("AniPadUpdates", isDirectory: true)
    }
    private func publish(_ message: String, finished: Bool = false) {
        DispatchQueue.main.async {
            self.status = message
            if finished { self.busy = false; self.download = nil; self.progress = nil }
            self.changed?()
        }
    }
    func check(automatic: Bool = false) {
        guard !busy else { return }
        let defaults = UserDefaults.standard
        if automatic {
            guard TrafficSettings.allowsAutomaticUpdateCheck,
                  defaults.bool(forKey: "updates.automatic"),
                  Date().timeIntervalSince1970 - defaults.double(forKey: "updates.lastCheck") >= 86400 else { return }
        }
        busy = true
        progress = nil
        defaults.set(Date().timeIntervalSince1970, forKey: "updates.lastCheck")
        status = "Проверяем GitHub…"
        changed?()
        preparation = Task {
            do {
                var request = URLRequest(url: URL(string: "https://api.github.com/repos/er1nz/AniPad/releases/latest")!)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("AniPad", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                if http.statusCode == 404 { publish("Стабильный релиз пока не опубликован", finished: true); return }
                guard http.statusCode == 200 else { publish("GitHub вернул HTTP \(http.statusCode). Попробуйте позже.", finished: true); return }
                let release = try JSONDecoder().decode(UpdateRelease.self, from: data)
                guard !release.draft, !release.prerelease, let version = UpdateVersion(release.tag_name), version.prerelease.isEmpty,
                      let current = UpdateVersion(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.2.1") else {
                    publish("Не удалось определить версию релиза", finished: true); return
                }
                await MainActor.run {
                    self.release = release
                    self.busy = false
                    if version > current {
                        self.status = UserDefaults.standard.string(forKey: "updates.skipped") == release.tag_name ? "Версия \(release.tag_name) пропущена" : "Доступна версия \(release.tag_name)"
                    } else { self.status = "Установлена актуальная или более новая тестовая версия" }
                    self.changed?()
                }
            } catch { publish(Self.errorMessage(error), finished: true) }
        }
    }
    static func errorMessage(_ error: Error) -> String {
        guard let error = error as? URLError else { return "Не удалось обработать ответ GitHub" }
        switch error.code {
        case .cancelled: return "Загрузка отменена"
        case .timedOut: return "Сервер не ответил вовремя. Повторите попытку."
        case .notConnectedToInternet, .networkConnectionLost: return "Нет подключения к интернету"
        case .cannotFindHost, .dnsLookupFailed: return "Не удалось найти сервер GitHub через DNS"
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot: return "Не удалось установить защищённое соединение с GitHub"
        default: return "Сетевая ошибка. Повторите попытку позже."
        }
    }
    func startDownload() {
        guard !busy, let release = release, let asset = release.ipa,
              let candidate = UpdateVersion(release.tag_name),
              let current = UpdateVersion(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.2.1"), candidate > current else { return }
        busy = true
        progress = 0
        verifiedFile = nil
        status = "Получаем контрольную сумму…"
        changed?()
        preparation = Task {
            do {
                let digest = asset.digest.flatMap { $0.hasPrefix("sha256:") ? UpdateAsset.sha256(String($0.dropFirst(7))) : nil }
                let hash: String
                if let digest = digest { hash = digest }
                else {
                    guard let sums = release.assets.first(where: { $0.name == "SHA256SUMS" && $0.trustedURL && $0.size <= 1048576 }) else {
                        publish("У релиза нет SHA-256. Загрузка для установки недоступна.", finished: true); return
                    }
                    let (data, response) = try await session.data(from: sums.browser_download_url)
                    guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 1048576,
                          let text = String(data: data, encoding: .utf8), let parsed = UpdateAsset.checksum(in: text, filename: asset.name) else {
                        publish("Не удалось прочитать SHA256SUMS", finished: true); return
                    }
                    hash = parsed
                }
                await MainActor.run {
                    guard !Task.isCancelled else { self.busy = false; self.changed?(); return }
                    self.expectedHash = hash
                    self.expectedSize = asset.size
                    self.status = "Загрузка IPA…"
                    let task = self.session.downloadTask(with: asset.browser_download_url)
                    self.download = task
                    task.resume()
                    self.changed?()
                }
            } catch { publish(Self.errorMessage(error), finished: true) }
        }
    }
    func cancel() {
        preparation?.cancel()
        download?.cancel()
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, url.scheme == "https", let host = url.host,
              host == "api.github.com" || host == "github.com" || host.hasSuffix(".githubusercontent.com"),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : expectedSize
        let progress = expected > 0 ? min(100, Int(Double(totalBytesWritten) / Double(expected) * 100)) : 0
        DispatchQueue.main.async {
            guard self.download === downloadTask, self.progress != Float(progress) / 100 else { return }
            self.progress = Float(progress) / 100
            self.status = "Загрузка IPA — \(progress)%"
            self.changed?()
        }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let handle = try FileHandle(forReadingFrom: location)
            defer { try? handle.close() }
            var digest = SHA256()
            var count: Int64 = 0
            while let chunk = try handle.read(upToCount: 1048576), !chunk.isEmpty {
                guard downloadTask.state != .canceling else { publish("Загрузка отменена", finished: true); return }
                digest.update(data: chunk)
                count += Int64(chunk.count)
            }
            let actual = digest.finalize().map { String(format: "%02x", $0) }.joined()
            guard actual == expectedHash, count == expectedSize else {
                publish("SHA-256 или размер IPA не совпадает. Установка заблокирована.", finished: true); return
            }
            try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
            let destination = Self.directory.appendingPathComponent("AniPad.ipa")
            if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
            try FileManager.default.moveItem(at: location, to: destination)
            DispatchQueue.main.async {
                self.verifiedFile = destination
                self.status = "IPA скачана. SHA-256 проверен."
                self.busy = false
                self.progress = nil
                self.download = nil
                self.changed?()
            }
        } catch { publish("Не удалось проверить или сохранить IPA. Проверьте свободное место.", finished: true) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error { publish(Self.errorMessage(error), finished: true) }
    }
}

final class UpdatesViewController: UITableViewController {
    private let service = UpdateService.shared
    private var document: UIDocumentInteractionController?
    static var summary: String {
        let service = UpdateService.shared
        if let release = service.release, service.newerRelease, UserDefaults.standard.string(forKey: "updates.skipped") != release.tag_name {
            return "Доступна версия " + release.tag_name
        }
        return AppInfo.version
    }
    static func checkAutomatically() { UpdateService.shared.check(automatic: true) }
    static func requireIdleDownload() throws {
        guard !UpdateService.shared.busy else { throw NSError(domain: "AniPad", code: 1, userInfo: [NSLocalizedDescriptionKey: "Дождитесь завершения загрузки или отмените её."]) }
    }
    static func clearDownloads() throws {
        try requireIdleDownload()
        if FileManager.default.fileExists(atPath: UpdateService.directory.path) { try FileManager.default.removeItem(at: UpdateService.directory) }
        UpdateService.shared.verifiedFile = nil
        UpdateService.shared.changed?()
    }
    init() { super.init(style: .insetGrouped); title = "Обновления" }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidLoad() {
        super.viewDidLoad()
        service.changed = { [weak self] in self?.tableView.reloadData() }
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent || navigationController?.isBeingDismissed == true { service.cancel() }
    }
    override func numberOfSections(in tableView: UITableView) -> Int { 4 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        [3, service.busy ? 2 : 1, service.release == nil ? 0 : (service.newerRelease ? 4 : 2), service.verifiedFile == nil ? 0 : 2][section]
    }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        ["Версия", "Проверка", "Последний стабильный релиз", "Проверенная IPA"][section]
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0
        cell.detailTextLabel?.numberOfLines = 0
        cell.textLabel?.font = .preferredFont(forTextStyle: .body)
        cell.detailTextLabel?.font = .preferredFont(forTextStyle: .footnote)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        cell.detailTextLabel?.adjustsFontForContentSizeCategory = true
        switch (indexPath.section, indexPath.row) {
        case (0, 0): cell.textLabel?.text = "Установлено \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"))"
        case (0, 1):
            cell.textLabel?.text = service.status
            if let progress = service.progress {
                let indicator = UIProgressView(progressViewStyle: .default)
                indicator.frame.size.width = 100
                indicator.progress = progress
                indicator.accessibilityLabel = "Загрузка обновления"
                cell.accessoryView = indicator
            }
        case (0, 2):
            cell.textLabel?.text = "Проверять автоматически"
            let toggle = UISwitch()
            toggle.isOn = UserDefaults.standard.bool(forKey: "updates.automatic")
            toggle.addTarget(self, action: #selector(toggleAutomatic(_:)), for: .valueChanged)
            cell.accessoryView = toggle
        case (1, 0): cell.textLabel?.text = "Проверить обновления"; cell.textLabel?.textColor = view.tintColor
        case (1, 1): cell.textLabel?.text = service.progress == nil ? "Отменить проверку" : "Отменить загрузку"; cell.textLabel?.textColor = .systemRed
        case (2, 0):
            cell.textLabel?.text = service.release?.tag_name
            let size = service.release?.ipa.map { ByteCountFormatter.string(fromByteCount: $0.size, countStyle: .file) } ?? "IPA отсутствует"
            cell.detailTextLabel?.text = size
            if let date = service.release?.published_at.flatMap({ ISO8601DateFormatter().date(from: $0) }) {
                cell.detailTextLabel?.text = DateFormatter.localizedString(from: date, dateStyle: .long, timeStyle: .none) + " · " + size
            }
        case (2, 1): cell.textLabel?.text = service.release?.body ?? "Описание отсутствует"
        case (2, 2):
            cell.textLabel?.text = "Скачать IPA"
            cell.detailTextLabel?.text = service.release?.ipa.map { ByteCountFormatter.string(fromByteCount: $0.size, countStyle: .file) } ?? "IPA отсутствует"
            cell.textLabel?.textColor = view.tintColor
        case (2, 3):
            let skipped = UserDefaults.standard.string(forKey: "updates.skipped") == service.release?.tag_name
            cell.textLabel?.text = skipped ? "Снова предлагать эту версию" : "Пропустить эту версию"
        case (3, 0): cell.textLabel?.text = "Открыть в TrollStore…"; cell.textLabel?.textColor = view.tintColor
        case (3, 1): cell.textLabel?.text = "Сохранить в «Файлы»…"; cell.textLabel?.textColor = view.tintColor
        default: break
        }
        return cell
    }
    @objc private func toggleAutomatic(_ sender: UISwitch) { UserDefaults.standard.set(sender.isOn, forKey: "updates.automatic") }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 { return "Автоматическая проверка выполняется при запуске AniPad не чаще раза в сутки." }
        if section == 3 { return "Выберите TrollStore в меню приложений и подтвердите установку. Если его нет в списке, сохраните IPA в «Файлы» и откройте её оттуда." }
        return nil
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch (indexPath.section, indexPath.row) {
        case (1, 0): service.check()
        case (1, 1): service.cancel()
        case (2, 2): service.startDownload()
        case (2, 3):
            guard let release = service.release else { return }
            let defaults = UserDefaults.standard
            if defaults.string(forKey: "updates.skipped") == release.tag_name {
                defaults.removeObject(forKey: "updates.skipped")
                service.status = "Доступна версия \(release.tag_name)"
            } else {
                defaults.set(release.tag_name, forKey: "updates.skipped")
                service.status = "Версия \(release.tag_name) пропущена"
            }
            tableView.reloadData()
        case (3, 0):
            guard let file = service.verifiedFile else { return }
            document = UIDocumentInteractionController(url: file)
            let rect = tableView.rectForRow(at: indexPath)
            if document?.presentOpenInMenu(from: rect, in: tableView, animated: true) != true { exportIPA(file) }
        case (3, 1): if let file = service.verifiedFile { exportIPA(file) }
        default: break
        }
    }
    private func exportIPA(_ file: URL) { present(UIDocumentPickerViewController(forExporting: [file], asCopy: true), animated: true) }
}
