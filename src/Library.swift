import Foundation
#if canImport(UIKit)
import UIKit
#endif

enum Library {
    struct Metadata: Codable, Equatable {
        var title: String
        var cover: String?
    }
    private static let key = "library.metadata"
    static func identity(_ url: URL) -> String? {
        guard let clean = LinkPolicy.clean(url), let host = clean.host else { return nil }
        let number = URLComponents(url: clean, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "episode" })?.value
        let episode = clean.lastPathComponent == "watch" ? number.map { "?episode=" + $0 } ?? "" : ""
        return LinkPolicy.canonicalHost(host) + clean.path + episode
    }
    static var history: [URL] {
        BookmarkStore.uniqueLinks(UserDefaults.standard.stringArray(forKey: "history") ?? [])
    }
    static func addHistory(_ url: URL) {
        guard let clean = LinkPolicy.clean(url), let id = BookmarkStore.identity(clean) else { return }
        let entries = UserDefaults.standard.stringArray(forKey: "history") ?? []
        guard entries.first != clean.absoluteString else { return }
        let older = entries.filter { URL(string: $0).flatMap(BookmarkStore.identity) != id }
        UserDefaults.standard.set([clean.absoluteString] + older.prefix(99), forKey: "history")
    }
    private static var all: [String: Metadata] = {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Metadata].self, from: data)) ?? [:]
    }() {
        didSet {
            if let data = try? JSONEncoder().encode(all) { UserDefaults.standard.set(data, forKey: key) }
        }
    }
    private static var retainedIDs: Set<String> {
        let retained = ["saved", "history"].flatMap { UserDefaults.standard.stringArray(forKey: $0) ?? [] }
        return Set(retained.compactMap { URL(string: $0).flatMap(identity) })
    }
    static func record(_ url: URL, title: String? = nil, cover: String? = nil) {
        guard let id = identity(url) else { return }
        var item = all[id] ?? Metadata(title: "")
        if let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            item.title = String(title.prefix(300))
        }
        if let cover = cover, let image = URL(string: cover), validCover(image) { item.cover = image.absoluteString }
        guard item != all[id], !item.title.isEmpty || item.cover != nil else { return }
        let ids = retainedIDs
        guard ids.contains(id) else { return }
        var items = all
        items[id] = item
        all = items.filter { ids.contains($0.key) }
    }
    static func metadata(_ url: URL) -> Metadata? { identity(url).flatMap { all[$0] } }
    static func title(_ url: URL) -> String {
        if let title = metadata(url)?.title, !title.isEmpty { return title }
        let part = url.pathComponents.last(where: { $0 != "watch" && $0 != "ru" && $0 != "/" }) ?? "Главная"
        return part.removingPercentEncoding?.replacingOccurrences(of: "-", with: " ") ?? part
    }
    static func validCover(_ url: URL) -> Bool {
        guard let host = LinkPolicy.secureHost(url) else { return false }
        return host == "cover.hentaicdn.org" && url.path.hasPrefix("/uploads/") && url.query == nil && url.fragment == nil
    }
    static func prune() {
        let ids = retainedIDs
        all = all.filter { ids.contains($0.key) }
    }
}

#if canImport(UIKit)
final class LibraryController: UITableViewController, UISearchResultsUpdating {
    private let key: String
    private let open: (URL) -> Void
    private let openPrivate: (URL) -> Void
    private let currentURL: URL?
    private var filter = "Все"
    private var recent = true
    private var groups: [(String, [URL])] = []
    private let search = UISearchController(searchResultsController: nil)
    private let images = NSCache<NSURL, UIImage>()
    private var tasks: [IndexPath: Task<Void, Never>] = [:]
    init(key: String, title: String, currentURL: URL? = nil, openPrivate: @escaping (URL) -> Void, open: @escaping (URL) -> Void) {
        self.openPrivate = openPrivate
        self.currentURL = currentURL
        self.key = key
        self.open = open
        super.init(style: .insetGrouped)
        self.title = title
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = "Поиск по названию или сайту"
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        if key == "saved" {
            navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "line.3.horizontal.decrease.circle"), style: .plain, target: self, action: #selector(options))
        }
        images.countLimit = 40
        NotificationCenter.default.addObserver(self, selector: #selector(cancelThumbnails),
            name: ProxySettings.didChange, object: nil)
        updateSearchResults(for: search)
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        cancelThumbnails()
    }
    @objc private func cancelThumbnails() {
        tasks.values.forEach { $0.cancel() }
        tasks.removeAll()
    }
    func updateSearchResults(for searchController: UISearchController) {
        cancelThumbnails()
        let query = search.searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let source = key == "saved" ? BookmarkStore.links : Library.history
        var urls = source
            .compactMap(Domains.savedLink).filter { query.isEmpty || Library.title($0).localizedCaseInsensitiveContains(query) || ($0.host ?? "").localizedCaseInsensitiveContains(query) }
        if key == "saved" {
            urls = urls.filter { url in
                let value = BookmarkStore.value(url)
                return filter == "Все" || (filter == "Избранное" ? value.favorite : value.folder == filter)
            }
            urls = BookmarkStore.sorted(urls, byRecent: recent)
        }
        if key == "saved" {
            groups = urls.isEmpty ? [] : [(filter + (recent ? " · По последнему открытию" : " · По дате добавления"), urls)]
        } else {
            let grouped = Dictionary(grouping: urls) { url in
                HomeSite.allCases.first(where: { $0.host == url.host || ($0 == .anime && Domains.isAnimeLib(url)) })?.title ?? url.host ?? "Сайты"
            }
            groups = grouped.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        }
        let label = UILabel()
        label.text = query.isEmpty ? "Пока пусто" : "Ничего не найдено"
        label.textAlignment = .center
        label.textColor = .secondaryLabel
        tableView.backgroundView = urls.isEmpty ? label : nil
        tableView.reloadData()
    }
    override func numberOfSections(in tableView: UITableView) -> Int { groups.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { groups[section].1.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { groups[section].0 }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let url = groups[indexPath.section].1[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "library") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "library")
        var content = UIListContentConfiguration.subtitleCell()
        content.text = Library.title(url)
        content.textProperties.numberOfLines = 2
        let options = BookmarkStore.value(url)
        content.secondaryText = key == "saved" ? [options.pinned ? "Закреплено" : nil, options.favorite ? "Избранное" : nil, options.folder.isEmpty ? nil : options.folder, url.host].compactMap { $0 }.joined(separator: " · ") : url.host
        content.secondaryTextProperties.color = .secondaryLabel
        content.image = UIImage(systemName: key == "saved" ? "bookmark" : "clock")
        content.imageProperties.maximumSize = CGSize(width: 48, height: 64)
        content.imageProperties.cornerRadius = 4
        content.imageProperties.reservedLayoutSize = CGSize(width: 48, height: 64)
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        if let raw = Library.metadata(url)?.cover, let cover = URL(string: raw), Library.validCover(cover) {
            if let image = images.object(forKey: cover as NSURL) {
                content.image = image
                cell.contentConfiguration = content
            } else if !TrafficSettings.enabled && !ProxySettings.usesCustomProxy {
                tasks[indexPath]?.cancel()
                tasks[indexPath] = Task { @MainActor [weak self, weak cell] in
                    guard let thumbnail = await NowPlaying.loadArtwork(cover, page: url, size: 160),
                          !Task.isCancelled else { return }
                    let image = UIImage(cgImage: thumbnail)
                    self?.images.setObject(image, forKey: cover as NSURL)
                    guard let cell = cell, self?.tableView.indexPath(for: cell) == indexPath else { return }
                    var updated = cell.contentConfiguration as? UIListContentConfiguration
                    updated?.image = image
                    cell.contentConfiguration = updated
                }
            }
        }
        return cell
    }
    override func tableView(_ tableView: UITableView, didEndDisplaying cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        tasks.removeValue(forKey: indexPath)?.cancel()
    }
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let url = groups[indexPath.section].1[indexPath.row]
        open(url)
    }
    private func sheet(_ alert: UIAlertController) {
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        alert.popoverPresentationController?.sourceView = view
        alert.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        present(alert, animated: true)
    }
    @objc private func options() {
        let menu = UIAlertController(title: "Закладки", message: nil, preferredStyle: .actionSheet)
        for name in ["Все", "Избранное"] + BookmarkStore.folders {
            menu.addAction(UIAlertAction(title: name, style: .default) { [weak self] _ in
                self?.filter = name
                if let self = self { self.updateSearchResults(for: self.search) }
            })
        }
        menu.addAction(UIAlertAction(title: recent ? "По дате добавления" : "По последнему открытию", style: .default) { [weak self] _ in
            guard let self = self else { return }; self.recent.toggle(); self.updateSearchResults(for: self.search)
        })
        menu.addAction(UIAlertAction(title: "Создать папку", style: .default) { [weak self] _ in
            let alert = UIAlertController(title: "Новая папка", message: nil, preferredStyle: .alert)
            alert.addTextField()
            alert.addAction(UIAlertAction(title: "Создать", style: .default) { [weak alert] _ in
                guard let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty, !["Все", "Избранное"].contains(name) else { return }
                BookmarkStore.folders += [String(name.prefix(80))]
            })
            self?.sheet(alert)
        })
        if BookmarkStore.folders.contains(filter) {
            menu.addAction(UIAlertAction(title: "Удалить папку «" + filter + "»", style: .destructive) { [weak self] _ in
                guard let self = self else { return }
                BookmarkStore.removeFolder(self.filter)
                self.filter = "Все"
                self.updateSearchResults(for: self.search)
            })
        }
        menu.addAction(UIAlertAction(title: "Приватные закладки", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.navigationController?.pushViewController(PrivateBookmarksController(currentURL: self.currentURL, open: self.openPrivate), animated: true)
        })
        sheet(menu)
    }
    override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard key == "saved" else { return nil }
        let url = groups[indexPath.section].1[indexPath.row]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            let options = BookmarkStore.value(url)
            func action(_ title: String, _ change: @escaping (inout BookmarkStore.Options) -> Void) -> UIAction {
                UIAction(title: title) { _ in
                    BookmarkStore.edit(url, change)
                    if let self = self { self.updateSearchResults(for: self.search) }
                }
            }
            var actions: [UIMenuElement] = [action(options.favorite ? "Убрать из избранного" : "В избранное") { $0.favorite.toggle() }, action(options.pinned ? "Открепить" : "Закрепить") { $0.pinned.toggle() }]
            let folders = ([""] + BookmarkStore.folders).map { name in action(name.isEmpty ? "Без папки" : name) { $0.folder = name } }
            actions.append(UIMenu(title: "Переместить в папку", children: folders))
            actions.append(UIAction(title: "Удалить закладку", attributes: .destructive) { _ in
                if BookmarkStore.contains(url) { BookmarkStore.toggle(url) }
                Library.prune()
                if let self = self { self.updateSearchResults(for: self.search) }
            })
            return UIMenu(children: actions)
        }
    }

}
#endif
