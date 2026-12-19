import Foundation

@main struct LibraryTests {
    static func main() {
        let store = UserDefaults.standard
        let keys = ["saved", "history", "library.metadata", "bookmarks.options", "bookmarks.folders"]
        let previous = keys.map { store.object(forKey: $0) }
        defer { for (key, value) in zip(keys, previous) { store.set(value, forKey: key) } }
        keys.forEach { store.removeObject(forKey: $0) }
        let page = URL(string: "https://animelib.org/ru/anime/123-example")!
        let mirror = URL(string: "https://v3.animelib.org/ru/anime/123-example?episode=7")!
        store.set([page.absoluteString], forKey: "saved")
        Library.record(page, title: "Настоящее название")
        Library.record(mirror, cover: "https://cover.hentaicdn.org/uploads/anime/123/cover/test.jpg")
        assert(Library.title(mirror) == "Настоящее название")
        assert(Library.metadata(page)?.cover?.hasSuffix("test.jpg") == true)
        Library.record(page, cover: "https://example.com/tracking.jpg")
        assert(Library.metadata(page)?.cover?.hasSuffix("test.jpg") == true)
        assert(!Library.validCover(URL(string: "https://cover.hentaicdn.org/uploads/a?token=secret")!))
        assert(!Library.validCover(URL(string: "http://cover.hentaicdn.org/uploads/a")!))
        Library.record(URL(string: "https://animelib.org/login")!, title: "Private")
        assert(Library.metadata(URL(string: "https://animelib.org/login")!) == nil)
        let first = URL(string: "https://animelib.org/ru/anime/123-example/watch?episode=1")!
        let second = URL(string: "https://v3.animelib.org/ru/anime/123-example/watch?episode=2")!
        store.set([first.absoluteString, second.absoluteString], forKey: "history")
        Library.record(first, title: "Серия 1")
        Library.record(second, title: "Серия 2")
        assert(Library.title(first) == "Серия 1" && Library.title(second) == "Серия 2")
        Library.record(URL(string: "https://animelib.org/catalog")!, title: "Каталог")
        assert(Library.metadata(URL(string: "https://animelib.org/catalog")!) == nil)
        Library.prune()
        assert(Library.metadata(page) != nil)
        store.removeObject(forKey: "saved")
        Library.prune()
        assert(Library.metadata(page) == nil)
        let alternate = URL(string: "https://v3.animelib.org/ru/anime/123-example/watch?episode=1")!
        store.set([first.absoluteString, second.absoluteString, alternate.absoluteString], forKey: "saved")
        assert(BookmarkStore.links == [first, second])
        assert(BookmarkStore.contains(alternate))
        BookmarkStore.edit(first) { $0.favorite = true; $0.folder = "Просмотрено"; $0.pinned = true }
        assert(!BookmarkStore.value(second).favorite && BookmarkStore.value(alternate).folder == "Просмотрено")
        BookmarkStore.folders = ["Просмотрено", "Просмотрено", ""]
        assert(BookmarkStore.folders == ["Просмотрено"])
        let other = URL(string: "https://mangalib.me/ru/manga/222-other")!
        store.set([first.absoluteString, other.absoluteString], forKey: "saved")
        BookmarkStore.opened(other)
        assert(BookmarkStore.sorted([other, first], byRecent: true).first == first)
        BookmarkStore.edit(first) { $0.pinned = false }
        assert(BookmarkStore.sorted([first, other], byRecent: true).first == other)
        BookmarkStore.clearRecents()
        assert(BookmarkStore.value(other).opened == 0)
        BookmarkStore.removeFolder("Просмотрено")
        assert(BookmarkStore.value(first).folder.isEmpty && BookmarkStore.value(first).favorite)
        BookmarkStore.toggle(alternate)
        assert(!BookmarkStore.contains(first) && BookmarkStore.contains(other))
        let full = (1...500).map { "https://mangalib.me/ru/manga/\($0)" }
        store.set(full, forKey: "saved")
        assert(!BookmarkStore.toggle(first))
        assert(store.stringArray(forKey: "saved") == full)
        assert(BookmarkStore.toggle(URL(string: full[0])!) && BookmarkStore.toggle(first))
        assert(store.stringArray(forKey: "saved")?.count == 500)
        store.set([first.absoluteString, alternate.absoluteString], forKey: "history")
        assert(Library.history == [first])
        Library.addHistory(second)
        Library.addHistory(alternate)
        assert(store.stringArray(forKey: "history") == [alternate.absoluteString, second.absoluteString])
        let slash = URL(string: "https://slashlib.me/ru/manga/8")!
        let alias = URL(string: "https://v2.shlib.life/ru/manga/8")!
        store.set([slash.absoluteString], forKey: "saved")
        assert(BookmarkStore.contains(alias))
        Library.record(alias, title: "SlashLib")
        assert(Library.title(slash) == "SlashLib", "Missing metadata from SlashLib mirror")
        var privateLinks = [String]()
        BookmarkStore.updatePrivate(&privateLinks, url: first, remove: false)
        let firstWindow = privateLinks
        BookmarkStore.updatePrivate(&privateLinks, url: second, remove: false)
        assert(privateLinks == [second.absoluteString, first.absoluteString])
        BookmarkStore.updatePrivate(&privateLinks, url: URL(string: firstWindow[0])!, remove: true)
        assert(privateLinks == [second.absoluteString])
        print("Library tests passed")
    }
}
