import Foundation
#if canImport(UIKit)
import UIKit
import GeckoView
#endif

enum StorageFiles {
    static func removeTemporary(in directory: URL, before cutoff: Date) throws -> Int {
        let files = FileManager.default
        let entries = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey])
        var count = 0
        for url in entries where url.lastPathComponent.hasPrefix("CFNetworkDownload_") && url.pathExtension == "tmp" {
            let info = try url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true, let date = info.contentModificationDate, date < cutoff else { continue }
            try files.removeItem(at: url)
            count += 1
        }
        return count
    }
}

#if canImport(UIKit)
final class StorageController: SettingsTable {
    init() {
        super.init("Хранилище")
        let flags = GeckoStorageClearFlags.self
        sections = [
            ("Кэш Gecko", [
                Row("Очистить кэш", "trash", "Сетевой кэш и изображения. Вход на сайты, закладки, история и настройки сохранятся.") { [weak self] in self?.clear(flags.allCaches) },
                Row("Очистить сетевой кэш", "network") { [weak self] in self?.clear(flags.networkCache) },
                Row("Очистить кэш изображений", "photo") { [weak self] in self?.clear(flags.imageCache) }
            ]),
            ("Файлы AniPad", [
                Row("Очистить временные файлы", "clock", "Остатки загрузок старше суток") { [weak self] in self?.temporary() },
                Row("Удалить скачанные обновления", "arrow.down.doc") { [weak self] in
                    do {
                        try UpdatesViewController.clearDownloads()
                        self?.showMessage("Готово", "В AniPad нет скачанных обновлений.")
                    } catch { self?.showMessage("Не удалось удалить обновления", "Проверьте, завершилась ли загрузка.") }
                }
            ]),
            ("Данные и настройки", [
                Row("Очистить историю", "clock.arrow.circlepath") { [weak self] in
                    self?.confirm("Удалить историю посещений?", "Закладки сохранятся.") { [weak self] in self?.clear(flags.history) }
                },
                Row("Удалить cookies и данные сайтов", "person.crop.circle.badge.minus") { [weak self] in
                    self?.confirm("Выйти из аккаунтов на сайтах?", "Cookies, локальные данные и сеансы входа будут удалены. Потребуется войти заново.") { [weak self] in
                        self?.clear(flags.cookies | flags.domStorages | flags.authSessions)
                    }
                },
                Row("Сбросить сетевые настройки", "arrow.counterclockwise") { [weak self] in
                    self?.confirm("Сбросить настройки сети?", "Сетевые профили будут удалены. AniPad вернётся к системным настройкам подключения и основному домену AnimeLib. Автоподбор зеркал отключится.") { [weak self] in
                        guard ProxySettings.reset() else {
                            self?.showMessage("Сброс не выполнен", "Не удалось удалить данные прокси из связки ключей.")
                            return
                        }
                        Domains.reset()
                        MirrorManager.shared.resetFailover()
                        DNSSettings.reset()
                        self?.showMessage("Настройки сброшены", "Главный сайт не изменился.")
                    }
                }
            ])
        ]
    }
    required init?(coder: NSCoder) { fatalError() }
    private func confirm(_ title: String, _ detail: String, action: @escaping () -> Void) {
        let alert = UIAlertController(title: title, message: detail, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Продолжить", style: .destructive) { _ in action() })
        present(alert, animated: true)
    }
    private func clear(_ flags: Int64) {
        tableView.isUserInteractionEnabled = false
        Task { [weak self] in
            defer { self?.tableView.isUserInteractionEnabled = true }
            do {
                try await GeckoStorageController.clearData(flags: flags)
                if flags == GeckoStorageClearFlags.history {
                    UserDefaults.standard.removeObject(forKey: "history")
                    SessionPages.clear()
                    BookmarkStore.clearRecents()
                    Library.prune()
                }
                self?.showMessage("Готово", "Выбранные данные очищены.")
            } catch { self?.showMessage("Ошибка очистки", "Gecko не подтвердил удаление данных. Повторите попытку.") }
        }
    }
    private func temporary() {
        Task { [weak self] in
            do {
                try UpdatesViewController.requireIdleDownload()
                let count = try await Task.detached(priority: .utility) {
                    try StorageFiles.removeTemporary(in: FileManager.default.temporaryDirectory, before: Date().addingTimeInterval(-86400))
                }.value
                self?.showMessage("Готово", count == 0 ? "Старых временных файлов нет." : "Удалено файлов — \(count).")
            } catch { self?.showMessage("Ошибка очистки", "Завершите загрузку и повторите попытку.") }
        }
    }
}
#endif
