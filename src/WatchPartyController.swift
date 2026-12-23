import UIKit

final class WatchPartyController: SettingsTable {
    private weak var site: Site?
    private var joining = false
    private var message: String?

    init(site: Site) {
        self.site = site
        super.init("Совместный просмотр")
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        if let party = site?.watchParty {
            NotificationCenter.default.addObserver(self, selector: #selector(changed),
                name: WatchParty.didChange, object: party)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        populate()
    }

    @objc private func changed() {
        message = nil
        populate()
        if joining, let party = site?.watchParty, !party.connecting, party.code != nil {
            joining = false
            dismiss(animated: true)
        }
    }

    private func populate() {
        guard let site = site else { return }
        let party = site.watchParty
        var actions: [Row] = []
        if !site.isPrivate {
            if let code = party.code {
                actions = [Row("Скопировать код комнаты", "doc.on.doc", code) {
                    UIPasteboard.general.setItems([["public.utf8-plain-text": code]], options: [
                        .localOnly: true, .expirationDate: Date().addingTimeInterval(120)
                    ])
                }, Row("Выйти из комнаты", "rectangle.portrait.and.arrow.right") { [weak self] in
                    self?.joining = false
                    self?.site?.watchParty.leave()
                }]
            } else if party.connecting {
                actions = [Row("Отменить подключение", "xmark.circle") { [weak self] in
                    self?.joining = false
                    self?.site?.watchParty.leave()
                }]
            } else {
                actions = [Row("Создать комнату", "plus.circle") { [weak self] in self?.connect(code: nil) },
                    Row("Войти по коду", "person.2") { [weak self] in self?.enterCode() }]
            }
        }
        let address = Row("Адрес сервера", "server.rack", WatchSocket.serverAddress(),
            action: party.code == nil && !party.connecting ? { [weak self] in self?.editServer() } : nil)
        sections = [("Тестовая функция", [Row("Совместный просмотр", "person.2", "Одно аниме · Скорость 1×")]),
                    ("Сервер", [address]),
                    ("Комната", [Row("Состояние", "antenna.radiowaves.left.and.right",
                        site.isPrivate ? "Недоступен в приватном окне" : (message ?? party.status))] + actions)]
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section > 0 else { return nil }
        return section == 1
            ? "По умолчанию выбран сервер AniPad. После простоя подключение может занять около минуты. У всех участников должен быть один адрес. Подключение идёт по WebSocket напрямую, отдельно от прокси сайта. Сервер получает адрес серии, позицию и состояние плеера. Передавайте код только участникам просмотра — он даёт управление комнатой. Скопированный код удаляется из буфера через 2 минуты."
            : "Перед созданием комнаты откройте серию на AnimeLib по ссылке с параметром episode и запустите видео на скорости 1×. В комнате синхронизируются переключение серий одного аниме, запуск, пауза и перемотка. При входе откроется серия комнаты. Если видео не запускается автоматически, нажмите воспроизведение один раз."
    }

    private func editServer() {
        let alert = UIAlertController(title: "Сервер совместного просмотра",
            message: "Для своего сервера введите HTTPS- или WSS-адрес. Путь /ws добавится автоматически.", preferredStyle: .alert)
        alert.addTextField { field in
            field.text = WatchSocket.serverAddress()
            field.placeholder = WatchSocket.defaultServer
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.accessibilityLabel = "HTTPS- или WSS-адрес сервера"
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        if WatchSocket.serverAddress() != WatchSocket.defaultServer {
            alert.addAction(UIAlertAction(title: "Вернуть сервер AniPad", style: .default) { [weak self] _ in
                UserDefaults.standard.removeObject(forKey: WatchSocket.serverKey)
                self?.message = nil
                self?.populate()
            })
        }
        alert.addAction(UIAlertAction(title: "Сохранить", style: .default) { [weak self, weak alert] _ in
            guard let raw = alert?.textFields?.first?.text, let url = WatchParty.serverURL(raw) else {
                self?.message = "Нужен HTTPS- или WSS-адрес без логина, пароля, параметров и фрагмента."
                self?.populate()
                return
            }
            UserDefaults.standard.set(url.absoluteString, forKey: WatchSocket.serverKey)
            self?.message = nil
            self?.populate()
        })
        present(alert, animated: true)
    }

    private func enterCode() {
        let alert = UIAlertController(title: "Войти в комнату", message: "Введите код из 10 символов.", preferredStyle: .alert)
        alert.addTextField { field in
            field.autocapitalizationType = .allCharacters
            field.autocorrectionType = .no
            field.keyboardType = .asciiCapable
            field.placeholder = "Код комнаты"
            field.accessibilityLabel = "Код комнаты"
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Войти", style: .default) { [weak self, weak alert] _ in
            let code = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard WatchRoom.validCode(code) else {
                self?.message = "Код должен содержать 10 латинских букв или цифр."
                self?.populate()
                return
            }
            self?.connect(code: code)
        })
        present(alert, animated: true)
    }

    private func connect(code: String?) {
        guard let site = site, !site.isPrivate else { return }
        guard let server = WatchParty.serverURL(WatchSocket.serverAddress()) else {
            message = "Проверьте адрес сервера или верните сервер AniPad."
            populate()
            return
        }
        message = nil
        joining = code != nil
        site.watchParty.connect(server: server, code: code)
        populate()
    }
}
