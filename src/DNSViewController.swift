import UIKit

final class DNSViewController: UITableViewController {
    private var result = "Проверка выполняется по запросу через Gecko."
    private var checking = false
    private var task: Task<Void, Never>?
    init() { super.init(style: .insetGrouped); title = "DNS-over-HTTPS" }
    required init?(coder: NSCoder) { fatalError() }
    deinit { task?.cancel() }
    override func numberOfSections(in tableView: UITableView) -> Int { 3 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? DNSMode.allCases.count : section == 1 ? DNSProvider.allCases.count : 2
    }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        ["Режим", "Провайдер", "Проверка DNS"][section]
    }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 { return "Настройки действуют внутри AniPad. В строгом режиме сайт может не открыться, если DoH недоступен. Изменения применяются к новым запросам. Кэш DNS может сохраняться." }
        if section == 1 { return DNSSettings.provider == .custom ? "Сохранён пользовательский HTTPS-адрес. Он может содержать личный идентификатор и не включается в отчёты." : nil }
        return result + "\n\nВ таблице Gecko проверьте TRR Mode и адрес сервера. TRR first допускает системный DNS, TRR only означает строгий режим. Столбец TRR показывает, какие записи получены через DoH. Не отправляйте снимок таблицы с личными адресами."
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.textLabel?.numberOfLines = 0
        cell.textLabel?.font = .preferredFont(forTextStyle: .body)
        cell.textLabel?.adjustsFontForContentSizeCategory = true
        switch indexPath.section {
        case 0:
            let mode = DNSMode.allCases[indexPath.row]
            cell.textLabel?.text = mode.title
            cell.accessoryType = mode == DNSSettings.mode ? .checkmark : .none
        case 1:
            let provider = DNSProvider.allCases[indexPath.row]
            cell.textLabel?.text = provider.title
            cell.accessoryType = provider == DNSSettings.provider ? .checkmark : .none
        default:
            cell.textLabel?.text = indexPath.row == 1 ? "Посмотреть режим и кэш DNS в Gecko" : (checking ? "Проверяем…" : "Проверить DNS в Gecko")
            cell.textLabel?.textColor = checking ? .secondaryLabel : view.tintColor
        }
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 2 && indexPath.row == 1 {
            let panel = GeckoPanel(url: "about:networking#dns", title: "DNS в Gecko")
            present(UINavigationController(rootViewController: panel), animated: true)
            return
        }
        guard !checking else { return }
        if indexPath.section == 0 {
            DNSSettings.mode = DNSMode.allCases[indexPath.row]
        } else if indexPath.section == 1 {
            let provider = DNSProvider.allCases[indexPath.row]
            if provider == .custom { editCustom(); return }
            DNSSettings.provider = provider
        } else {
            checking = true
            tableView.reloadData()
            task = Task { [weak self] in
                let result = await DNSSettings.check()
                guard !Task.isCancelled, let self else { return }
                self.result = result
                self.checking = false
                self.tableView.reloadData()
            }
            return
        }
        DNSSettings.apply()
        result = "Настройки переданы Gecko. Проверьте подключение."
        tableView.reloadData()
    }
    private func editCustom() {
        let alert = UIAlertController(title: "Свой DoH-сервер", message: "Введите полный HTTPS-адрес сервера.", preferredStyle: .alert)
        alert.addTextField { field in
            field.text = DNSSettings.customURL
            field.placeholder = "https://dns.example/dns-query"
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Сохранить", style: .default) { [weak self, weak alert] _ in
            guard let value = alert?.textFields?.first?.text, let url = DNSSettings.validatedURL(value) else {
                self?.result = "Нужен корректный HTTPS-адрес без логина, пароля и фрагмента."
                self?.tableView.reloadData()
                return
            }
            DNSSettings.customURL = url.absoluteString
            DNSSettings.provider = .custom
            DNSSettings.apply()
            self?.result = "Настройки переданы Gecko. Проверьте подключение."
            self?.tableView.reloadData()
        })
        present(alert, animated: true)
    }
}
