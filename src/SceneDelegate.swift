import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var browser: Site? { window?.rootViewController as? Site }
    private var cover: UIView?
    func sceneWillResignActive(_ scene: UIScene) {
        guard let window = window, cover == nil,
              browser?.isPrivate == true || (browser?.presentedViewController as? UINavigationController)?.topViewController is PrivateBookmarksController else { return }
        let shield = UIView(frame: window.bounds)
        shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        shield.backgroundColor = .systemBackground
        window.addSubview(shield)
        cover = shield
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let win = UIWindow(windowScene: scene)
        let site = Site()
        let action = options.shortcutItem.flatMap { QuickAction(rawValue: $0.type) }
        let shared = action == nil ? takeSharedLink() : nil
        let id = session.persistentIdentifier
        let open = UIApplication.shared.openSessions.map { $0.persistentIdentifier }
        SessionPages.prune(openWindows: Set(open + [id]))
        site.launchURL = shared ?? SessionPages.restored(window: id)
        switch action {
        case .catalog: site.launchURL = QuickAction.catalogURL()
        case .resume:
            if let url = SessionPages.lastWatch { site.launchURL = url }
            else { site.pendingAction = .resume }
        default: site.pendingAction = action
        }
        win.overrideUserInterfaceStyle = AppearancePreferences.interfaceStyle
        win.rootViewController = site
        window = win
        win.makeKeyAndVisible()
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        guard let action = QuickAction(rawValue: shortcutItem.type), let site = browser else {
            completionHandler(false)
            return
        }
        site.performQuickAction(action)
        completionHandler(true)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        cover?.removeFromSuperview()
        cover = nil
        browser?.active(true)
        if let url = takeSharedLink() { browser?.openSharedLink(url) }
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        // The URL only wakes the app. The destination comes from the shared container.
        guard contexts.contains(where: { $0.url.absoluteString == "anipad://open" }),
              let url = takeSharedLink() else { return }
        browser?.openSharedLink(url)
    }

    func sceneDidEnterBackground(_ scene: UIScene) { browser?.active(false) }
    func saveSessionPage() { browser?.saveSessionPage() }
    func sceneDidDisconnect(_ scene: UIScene) {
        browser?.disconnect()
        window = nil
    }

    // Atomically claim the file so two activating windows can't open the same link.
    private func takeSharedLink() -> URL? {
        let files = FileManager.default
        guard let dir = files.containerURL(forSecurityApplicationGroupIdentifier: "group.com.er1nz.Anipad.runtime") else { return nil }
        let pending = dir.appendingPathComponent("shared.pendingLink")
        let claimed = dir.appendingPathComponent(UUID().uuidString)
        do {
            try files.moveItem(at: pending, to: claimed)
            defer { try? files.removeItem(at: claimed) }
            guard let url = URL(string: try String(contentsOf: claimed, encoding: .utf8)) else { return nil }
            return LinkPolicy.clean(url)
        } catch { return nil }
    }
}

extension Site {
    func openSharedLink(_ url: URL) {
        if presentedViewController != nil {
            dismiss(animated: true) { [weak self] in self?.openLink(url) }
        } else { openLink(url) }
    }

    func performQuickAction(_ action: QuickAction) {
        guard viewIfLoaded?.window != nil else { pendingAction = action; return }
        if presentedViewController != nil {
            dismiss(animated: true) { [weak self] in self?.performQuickAction(action) }
            return
        }
        switch action {
        case .bookmarks: showSettings(bookmarks: true)
        case .catalog: openLink(QuickAction.catalogURL())
        case .search: searchCatalog()
        case .resume:
            if let url = SessionPages.lastWatch {
                resumeWatch(url)
            } else {
                let alert = UIAlertController(title: "Пока нечего продолжать",
                    message: "После первого просмотра здесь можно будет открыть последнюю серию.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Закрыть", style: .default))
                present(alert, animated: true)
            }
        }
    }

    @objc func searchCatalog() {
        let alert = UIAlertController(title: "Поиск в " + HomeSite.selected.title, message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "Название"
            field.returnKeyType = .search
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        let search = UIAlertAction(title: "Найти", style: .default) { [weak self, weak alert] _ in
            guard let query = alert?.textFields?.first?.text else { return }
            self?.openLink(QuickAction.catalogURL(query: query))
        }
        alert.addAction(search)
        alert.preferredAction = search
        present(alert, animated: true)
    }

    @objc func newWindow() {
        UIApplication.shared.requestSceneSessionActivation(nil, userActivity: nil, options: nil) { [weak self] _ in
            let alert = UIAlertController(title: "Не удалось открыть окно",
                message: "Проверьте настройки многозадачности iPad.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Закрыть", style: .default))
            self?.present(alert, animated: true)
        }
    }

    @objc func showSaved() { performQuickAction(.bookmarks) }
    @objc func copyCurrentLink() { copyPageLink(presenting: self) }
    func copyPageLink(presenting presenter: UIViewController) {
        guard let url = sessionURL.flatMap(LinkPolicy.clean) else { return }
        var options: [UIPasteboard.OptionsKey: Any] = [:]
        if isPrivate {
            options[.localOnly] = true
            options[.expirationDate] = Date().addingTimeInterval(120)
        }
        UIPasteboard.general.setItems([["public.utf8-plain-text": url.absoluteString, "public.url": url as NSURL]], options: options)
        let alert = UIAlertController(title: "Ссылка скопирована",
            message: isPrivate ? "Она доступна только на этом iPad и исчезнет из буфера через 2 минуты." : nil,
            preferredStyle: .alert)
        presenter.present(alert, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak alert] in alert?.dismiss(animated: true) }
    }
    @objc func changeBookmark() {
        guard !isPrivate, sessionURL != nil else { showSaved(); return }
        guard toggleBookmark(presenting: self) else { return }
        let alert = UIAlertController(title: isSaved ? "Добавлено в закладки" : "Закладка удалена",
                                      message: nil, preferredStyle: .alert)
        present(alert, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak alert] in alert?.dismiss(animated: true) }
    }

    var browserCommands: [UIKeyCommand] {
        func key(_ title: String, _ input: String, _ action: Selector, shift: Bool = false) -> UIKeyCommand {
            let command = UIKeyCommand(input: input, modifierFlags: shift ? [.command, .shift] : .command, action: action)
            command.discoverabilityTitle = title
            return command
        }
        var commands = [
            key("Поиск по названию", "k", #selector(searchCatalog)),
            key("Обновить", "r", #selector(refresh)),
            key("Назад", "[", #selector(previous)),
            key("Вперёд", "]", #selector(forward)),
            key("Закладки", "b", #selector(showSaved), shift: true),
            key("Изменить закладку", "d", #selector(changeBookmark)),
            key("Скопировать ссылку", "c", #selector(copyCurrentLink), shift: true),
            key("Настройки", ",", #selector(settings))
        ]
        if UIApplication.shared.supportsMultipleScenes { commands.append(key("Новое окно", "n", #selector(newWindow))) }
        return commands
    }
}
