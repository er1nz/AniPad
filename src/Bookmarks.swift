import Foundation

enum BookmarkStore {
    struct Options: Codable {
        var folder = ""
        var favorite = false
        var pinned = false
        var opened: Double = 0
    }
    static func identity(_ url: URL) -> String? {
        guard let clean = LinkPolicy.clean(url), let host = clean.host else { return nil }
        let canonical = LinkPolicy.canonicalHost(host)
        let query = clean.query?.split(separator: "&").sorted().joined(separator: "&") ?? ""
        return canonical + clean.path + (query.isEmpty ? "" : "?" + query)
    }
    private static let optionsKey = "bookmarks.options"
    private static var options: [String: Options] = {
        guard let data = UserDefaults.standard.data(forKey: optionsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Options].self, from: data)) ?? [:]
    }() {
        didSet { if let data = try? JSONEncoder().encode(options) { UserDefaults.standard.set(data, forKey: optionsKey) } }
    }
    static var folders: [String] {
        get { UserDefaults.standard.stringArray(forKey: "bookmarks.folders") ?? [] }
        set { UserDefaults.standard.set(Array(Set(newValue.filter { !$0.isEmpty })).sorted(), forKey: "bookmarks.folders") }
    }
    static func removeFolder(_ name: String) {
        folders = folders.filter { $0 != name }
        var values = options
        for key in values.keys where values[key]?.folder == name { values[key]?.folder = "" }
        options = values
    }
    static func clearRecents() {
        var values = options
        for key in values.keys { values[key]?.opened = 0 }
        options = values
    }
    static var links: [URL] { uniqueLinks(UserDefaults.standard.stringArray(forKey: "saved") ?? []) }
    static func uniqueLinks(_ stored: [String]) -> [URL] {
        var seen = Set<String>()
        return stored.compactMap { raw -> URL? in
            guard let clean = URL(string: raw).flatMap(LinkPolicy.clean),
                  let id = identity(clean), seen.insert(id).inserted else { return nil }
            return clean
        }
    }
    static func contains(_ url: URL) -> Bool {
        guard let id = identity(url) else { return false }
        return UserDefaults.standard.stringArray(forKey: "saved")?.contains {
            URL(string: $0).flatMap(identity) == id
        } == true
    }
    @discardableResult static func toggle(_ url: URL) -> Bool {
        guard let clean = LinkPolicy.clean(url), let id = identity(clean) else { return false }
        let stored = UserDefaults.standard.stringArray(forKey: "saved") ?? []
        var urls = stored.filter { URL(string: $0).flatMap(identity) != id }
        let existed = urls.count != stored.count
        guard existed || urls.count < 500 else { return false }
        if !existed { urls.insert(clean.absoluteString, at: 0) }
        UserDefaults.standard.set(urls, forKey: "saved")
        if existed { var values = options; values.removeValue(forKey: id); options = values }
        return true
    }
    static func updatePrivate(_ links: inout [String], url: URL, remove: Bool) {
        guard let clean = LinkPolicy.clean(url), let id = identity(clean) else { return }
        links.removeAll { URL(string: $0).flatMap(identity) == id }
        if !remove { links.insert(clean.absoluteString, at: 0) }
    }
    static func value(_ url: URL) -> Options { identity(url).flatMap { options[$0] } ?? Options() }
    static func edit(_ url: URL, _ change: (inout Options) -> Void) {
        guard let id = identity(url), contains(url) else { return }
        var values = options
        var value = values[id] ?? Options()
        change(&value)
        values[id] = value
        options = values
    }
    static func opened(_ url: URL) { edit(url) { $0.opened = Date().timeIntervalSince1970 } }
    static func sorted(_ urls: [URL], byRecent: Bool) -> [URL] {
        let rows = urls.enumerated().map { (offset: $0.offset, url: $0.element, options: value($0.element)) }
        return rows.sorted { a, b in
            if a.options.pinned != b.options.pinned { return a.options.pinned }
            if byRecent && a.options.opened != b.options.opened { return a.options.opened > b.options.opened }
            return a.offset < b.offset
        }.map(\.url)
    }
}

#if canImport(UIKit)
import UIKit
import Security
import LocalAuthentication

final class PrivateBookmarksController: UITableViewController {
    private var links: [String] = []
    private var context: LAContext?
    private var currentURL: URL?
    private let open: (URL) -> Void
    private var unlocked = false
    private var generation = UUID()
    init(currentURL: URL?, open: @escaping (URL) -> Void) {
        self.currentURL = currentURL.flatMap(LinkPolicy.clean)
        self.open = open
        super.init(style: .insetGrouped)
        title = "Приватные закладки"
    }
    required init?(coder: NSCoder) { fatalError() }
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.er1nz.Anipad.private-bookmarks",
         kSecAttrAccount as String: "links"]
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(lock), name: UIApplication.didEnterBackgroundNotification, object: nil)
        let add = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addCurrent))
        add.isEnabled = false
        NotificationCenter.default.addObserver(self, selector: #selector(lock), name: UIScene.didEnterBackgroundNotification, object: nil)
        navigationItem.rightBarButtonItems = [add, UIBarButtonItem(title: "Открыть", style: .plain, target: self, action: #selector(unlock))]
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !unlocked { unlock() }
    }
    override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); lock() }
    @objc private func lock() {
        generation = UUID()
        context?.invalidate()
        context = nil
        links = []
        unlocked = false
        navigationItem.rightBarButtonItem?.isEnabled = false
        tableView.reloadData()
    }
    private func message(_ text: String) {
        let alert = UIAlertController(title: "Приватные закладки", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Понятно", style: .default))
        present(alert, animated: true)
    }
    @objc private func unlock() {
        guard context == nil else { return }
        let auth = LAContext()
        auth.localizedFallbackTitle = ""
        guard auth.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
            message("Настройте Face ID или Touch ID и код-пароль в настройках iPad. Изменение биометрии может сделать приватные закладки недоступными.")
            return
        }
        context = auth
        let token = generation
        auth.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Открыть приватные закладки AniPad") { [weak self] success, _ in
            DispatchQueue.main.async {
                guard let self = self, self.generation == token else { return }
                if success { self.accessLinks() } else { self.context = nil }
            }
        }
    }

    // All windows share one Keychain item. Serialize the entire read-modify-write.
    private static let keychain = DispatchQueue(label: "AniPad.privateBookmarks", qos: .userInitiated)
    private func accessLinks(edit: ((inout [String]) -> Void)? = nil) {
        guard let auth = context, edit == nil || unlocked else { return }
        let token = generation
        let base = query
        Self.keychain.async { [weak self] in
            var request = base
            request[kSecUseAuthenticationContext as String] = auth
            request[kSecReturnData as String] = true
            var result: CFTypeRef?
            var status = SecItemCopyMatching(request as CFDictionary, &result)
            var values = [String]()
            if status == errSecSuccess {
                if let data = result as? Data, let decoded = try? JSONDecoder().decode([String].self, from: data) {
                    values = decoded
                } else { status = errSecDecode }
            }
            if let edit = edit, status == errSecSuccess || status == errSecItemNotFound {
                edit(&values)
                request.removeValue(forKey: kSecReturnData as String)
                if let data = try? JSONEncoder().encode(values) {
                    if status == errSecSuccess {
                        status = SecItemUpdate(request as CFDictionary, [kSecValueData as String: data] as CFDictionary)
                    } else if let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil) {
                        request[kSecAttrAccessControl as String] = access
                        request[kSecValueData as String] = data
                        status = SecItemAdd(request as CFDictionary, nil)
                    } else { status = errSecParam }
                } else { status = errSecParam }
            }
            DispatchQueue.main.async { [weak self, status, values] in
                guard let self = self, self.generation == token else { return }
                guard status == errSecSuccess || (edit == nil && status == errSecItemNotFound) else {
                    self.lock()
                    self.message("Не удалось открыть или сохранить защищённые закладки. Код ошибки: \(status).")
                    return
                }
                self.links = values.filter { URL(string: $0).flatMap(LinkPolicy.clean) != nil }
                self.unlocked = true
                self.navigationItem.rightBarButtonItem?.isEnabled = self.currentURL != nil
                self.tableView.reloadData()
            }
        }
    }
    @objc private func addCurrent() {
        guard let url = currentURL else { return }
        accessLinks { BookmarkStore.updatePrivate(&$0, url: url, remove: false) }
    }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { links.count }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        unlocked ? "Плюс сохраняет текущую страницу. Эти закладки привязаны к биометрии и этому iPad. При смене Face ID или удалении код-пароля доступ может быть утрачен." : "Раздел закрыт. Нажмите «Открыть» для проверки Face ID или Touch ID."
    }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        if let url = URL(string: links[indexPath.row]) {
            var config = cell.defaultContentConfiguration()
            config.text = url.path.removingPercentEncoding ?? url.path
            config.secondaryText = url.host
            config.textProperties.numberOfLines = 2
            cell.contentConfiguration = config
        }
        return cell
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard unlocked, let url = URL(string: links[indexPath.row]) else { return }
        lock()
        open(url)
    }
    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete, links.indices.contains(indexPath.row),
              let url = URL(string: links[indexPath.row]) else { return }
        accessLinks { BookmarkStore.updatePrivate(&$0, url: url, remove: true) }
    }
}
#endif
