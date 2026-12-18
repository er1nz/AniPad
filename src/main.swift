// AniPad Gecko. GPL-3.0. Uses the public Swift API of Reynard GeckoView 0.25.1.
import UIKit
import GeckoView
import AVFoundation

private var home: String { Domains.home }
let blocker = "uBlock0@raymondhill.net"
// Keep built-in Gecko pages and extension settings out of site history.
final class GeckoPanel: UIViewController, NavigationDelegate, ContentDelegate, ProgressDelegate {
    private let url:String
    private let session = GeckoSession(settings:GeckoSessionSettings(websiteMode:.mobile,
        pageZoom:.default,language:LanguageSetting(codes:["ru","en"])))
    private let surface = GeckoView(frame:.zero)
    init(url: String, title: String) {
        self.url = url
        super.init(nibName:nil,bundle:nil)
        self.title = title
    }
    required init?(coder:NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem:.done,target:self,action:#selector(done))
        view.addSubview(surface)
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        surface.frame = view.safeAreaLayoutGuide.layoutFrame
    }
    override func viewDidAppear(_ animated:Bool) {
        super.viewDidAppear(animated)
        guard !session.isOpen() else { return }
        session.navigationDelegate = self
        session.contentDelegate = self
        session.progressDelegate = self
        session.open()
        surface.session = session
        session.setActive(true)
        session.setFocused(true)
        session.load(url)
    }
    func onLoadError(session: GeckoSession, error: WebRequestError) -> String? {
        let alert = UIAlertController(title: "Не удалось открыть страницу", message: ConnectionIssue.message(error.kind.rawValue), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Закрыть", style: .default) { [weak self] _ in self?.dismiss(animated: true) })
        present(alert, animated: true)
        return nil
    }
    func onLoadRequest(session:GeckoSession, request:LoadRequest) async -> AllowOrDeny {
        return request.uri == url || request.uri == "about:blank" ? .allow : .deny
    }
    @objc private func done() { dismiss(animated:true) }
    override func viewDidDisappear(_ animated:Bool) {
        super.viewDidDisappear(animated)
        surface.session = nil
        session.close()
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private lazy var browser = Site()
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let win = UIWindow(windowScene: scene)
        win.rootViewController = browser
        window = win
        win.makeKeyAndVisible()
    }
    func sceneDidBecomeActive(_ scene: UIScene) { browser.active(true) }
    func sceneDidEnterBackground(_ scene: UIScene) { browser.active(false) }
}

final class Site: UIViewController, NavigationDelegate, ContentDelegate, ProgressDelegate, MediaSessionDelegate, AddonEmbedderDelegate {
    private let surface = GeckoView(frame: .zero)
    private static func makePage() -> GeckoSession {
        // AnimeLib selects the Safari-only fullscreen API on an iPad UA.
        let version = (GeckoRuntime.version.split(separator:".").first.map(String.init) ?? "162") + ".0"
        let agent = "Mozilla/5.0 (Android 15; Tablet; rv:" + version + ") Gecko/" + version + " Firefox/" + version
        let tablet = WebsiteModeSetting(userAgentOverride:agent, platformOverride:"Linux armv81",
            appVersionOverride:"5.0 (Android 15)", oscpuOverride:"Linux armv81",
            buildIDOverride:nil, userAgentMode:0, viewportMode:0)
        return GeckoSession(settings:GeckoSessionSettings(websiteMode:tablet,
            pageZoom:.default, language:LanguageSetting(codes:["ru","en"])))
    }
    private let page = Site.makePage()
    private let spinner = UIActivityIndicatorView(style:.large)
    private var requested = false
    private var isActive = false
    private var arrived = false
    private var began = false
    private var painted = false
    private var orientation = UIInterfaceOrientation.unknown

    private func startIfReady() {
        guard !requested, view.window != nil, surface.bounds.width > 0, surface.bounds.height > 0 else { return }
        requested = true
        DNSSettings.apply()
        GeckoWebExecutor.speculativeConnect(home)
        spinner.startAnimating()
        page.open()
        surface.session = page
        page.setAddonTabActive(true)
        active(true)
        syncOrientation()
        page.load(home)
        UpdatesViewController.checkAutomatically()
    }
    private func syncOrientation() {
        guard page.isOpen(), let next = view.window?.windowScene?.interfaceOrientation,
            next != .unknown, next != orientation else { return }
        orientation = next
        page.notifyScreenOrientationChanged(to:next)
    }
    private var failover: Task<Void, Never>?
    private var loadingURL: URL?
    private(set) var lastIssue: String?
    func onPageStart(session:GeckoSession,url:String) {
        if url.hasPrefix("https://") {
            failover?.cancel()
            loadingURL = URL(string: url)
            began = true
        }
    }
    func onPageStop(session:GeckoSession,success:Bool) {
        if began || arrived || !success { spinner.stopAnimating() }
        if success, let url = loadingURL, Domains.isSite(url), url.host == URL(string: current)?.host {
            lastIssue = nil
            Domains.markWorking(url)
        }
    }
    func onLoadError(session:GeckoSession, error:WebRequestError) -> String? {
        spinner.stopAnimating()
        lastIssue = ConnectionIssue.message(error.kind.rawValue)
        guard ConnectionIssue.canRetry(error.kind.rawValue), !playing, !full,
              let url = error.uri.flatMap(URL.init(string:)), Domains.isSite(url) else { return nil }
        failover?.cancel()
        failover = Task { [weak self] in
            guard let next = await MirrorManager.shared.fallback(from: url, playing: false),
                  !Task.isCancelled, let self = self, !self.playing, !self.full,
                  MirrorManager.shared.autoSwitch else { return }
            self.openMirror(next)
        }
        return nil
    }
    func onReloadCancelled(session:GeckoSession) { spinner.stopAnimating() }
    func onFirstContentfulPaint(session:GeckoSession) {
        guard began || arrived else { return }
        painted = true
        spinner.stopAnimating()
    }
    private let controls = UIToolbar()
    private var full = false
    private var canBack = false
    private var busy = false
    private(set) var current = home
    private func openFilters(_ addon:Addon) {
        guard addon.id == blocker, addon.metaData.enabled,
              let base = URL(string:addon.metaData.baseURL), base.scheme == "moz-extension",
              base.host != nil else { return }
        let url = base.appendingPathComponent("3p-filters.html").absoluteString
        let panel = GeckoPanel(url: url, title: "Фильтры uBlock Origin")
        present(UINavigationController(rootViewController:panel),animated:true)
    }
    private let nowPlaying = NowPlaying()
    private var playing = false
    var canSwitch: Bool { !playing && !full }
    private var playback = "Нет событий"
    private var duration = 0
    private var position = 0
    private let store = UserDefaults.standard
    private lazy var back = UIBarButtonItem(image: UIImage(systemName:"chevron.backward"),
        style:.plain,target:self,action:#selector(previous))
    private lazy var more = UIBarButtonItem(image: UIImage(systemName:"ellipsis.circle"),
        style:.plain,target:self,action:#selector(settings))

    override var prefersStatusBarHidden: Bool { full }
    override var prefersHomeIndicatorAutoHidden: Bool { full }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        controls.overrideUserInterfaceStyle = .dark
        controls.tintColor = .white
        back.accessibilityLabel = "Назад"
        more.accessibilityLabel = "Настройки"
        controls.items = [back, .flexibleSpace(), UIBarButtonItem(barButtonSystemItem:.refresh,
            target:self, action:#selector(refresh)), .flexibleSpace(), more]
        view.addSubview(surface)
        view.addSubview(controls)
        AddonRuntime.shared.delegate = self
        page.contentDelegate = self
        page.navigationDelegate = self
        page.mediaSessionDelegate = self
        page.progressDelegate = self
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)
        spinner.startAnimating()
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        var rect = view.safeAreaLayoutGuide.layoutFrame
        controls.frame = CGRect(x:rect.minX,y:rect.maxY-44,width:rect.width,height:44)
        rect.size.height = max(0,rect.height-44)
        surface.frame = full ? view.bounds : rect
        spinner.center = CGPoint(x:view.bounds.midX,y:view.bounds.midY)
        startIfReady()
        syncOrientation()
    }
    override func viewDidAppear(_ animated:Bool) {
        super.viewDidAppear(animated)
        view.layoutIfNeeded()
        startIfReady()
    }
    func active(_ on:Bool) {
        if !on { failover?.cancel() }
        if on && !requested && isViewLoaded { startIfReady() }
        guard page.isOpen() else { return }
        guard on != isActive else { return }
        isActive = on
        page.setActive(on)
        page.setFocused(on)
    }
    @objc func previous() {
        if full { page.exitFullScreen() }
        else if canBack { page.goBack() }
        else if !arrived || current != home { page.load(home) }
    }
    @objc func refresh() {
        failover?.cancel()
        MirrorManager.shared.resetFailover()
        page.reload()
    }
    func openMirror(_ url: URL) {
        guard canSwitch, Domains.isSite(url), let host = url.host else { return }
        failover?.cancel()
        Domains.selectedHost = host
        page.load(url.absoluteString)
    }
    func onFullScreen(session: GeckoSession, fullScreen: Bool) {
        if fullScreen { view.endEditing(true) }
        full = fullScreen
        controls.isHidden = full
        page.setFocused(true)
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }
    func onCanGoBack(session: GeckoSession, canGoBack: Bool) { canBack = canGoBack }
    // AnimeLib opens a trailer iframe after the user's tap. The embed then
    // calls play() asynchronously, so Gecko checks the top-level site's policy.
    private var trailerOrigin = UserDefaults.standard.string(forKey:"temporaryTrailerOrigin")
    private func updateTrailerPolicy(_ location: URL?, permissions: [ContentPermission]) {
        let next: String?
        if let location = location, Domains.isSite(location), let host = location.host,
           location.pathComponents.dropLast().last == "anime", location.port == nil {
            next = "https://" + host
        } else { next = nil }
        guard next != trailerOrigin else { return }
        let key = ContentPermission.Permission.autoplay.rawValue
        if let old = trailerOrigin { PermissionDelegate.removePermission(uri: old, permissionKey: key) }
        trailerOrigin = nil
        guard let origin = next, !permissions.contains(where: { $0.permission == .autoplay && $0.value != .prompt }) else {
            store.removeObject(forKey:"temporaryTrailerOrigin")
            return
        }
        trailerOrigin = origin
        store.set(origin, forKey:"temporaryTrailerOrigin")
        PermissionDelegate.setPermission(uri: origin, permissionKey: key, rawValue: ContentPermission.Value.allow.rawValue)
    }
    func onLoadRequest(session:GeckoSession, request:LoadRequest) async -> AllowOrDeny {
        if request.uri == "about:blank" { return .allow }
        guard let url = URL(string:request.uri) else { return .deny }
        if Domains.isInternal(url) {
            if request.hasUserGesture {
                failover?.cancel()
                MirrorManager.shared.resetFailover()
            }
            return .allow
        }
        if request.hasUserGesture && url.scheme == "https" { await UIApplication.shared.open(url) }
        return .deny
    }
    func onNewSession(session: GeckoSession, uri:String, windowId:String,
                      target:LoadRequestTarget) async -> GeckoSession? {
        if let url = URL(string:uri), Domains.isInternal(url) { page.load(uri) }
        return nil
    }
    func onLocationChange(session:GeckoSession,url:String?,permissions:[ContentPermission]) {
        updateTrailerPolicy(url.flatMap { URL(string: $0) }, permissions: permissions)
        guard let raw = url, var parts = URLComponents(string:raw),
              let location = parts.url, Domains.isSite(location) else { return }
        arrived = true
        parts.query = nil
        parts.fragment = nil
        guard let path = parts.string else { return }
        current = path
        if let name = path.split(separator:"/").last, name != "ru", path.contains("/anime/") {
            add(path,to:"history")
        }
    }
    private func add(_ path:String,to key:String) {
        var entries = store.stringArray(forKey:key) ?? []
        guard entries.first != path else { return }
        entries.removeAll { $0 == path }
        entries.insert(path,at:0)
        store.set(Array(entries.prefix(key == "history" ? 100 : 500)),forKey:key)
    }
    private func show(_ title:String,_ message:String) {
        let a = UIAlertController(title:title,message:message,preferredStyle:.alert)
        a.addAction(UIAlertAction(title:"OK",style:.default))
        present(a,animated:true)
    }
    private func sheet(_ a:UIAlertController) {
        a.addAction(UIAlertAction(title:"Закрыть",style:.cancel))
        a.popoverPresentationController?.barButtonItem = more
        present(a,animated:true)
    }
    func openLink(_ url: URL) {
        failover?.cancel()
        MirrorManager.shared.resetFailover()
        page.load(url.absoluteString)
    }
    var isSaved: Bool { (store.stringArray(forKey: "saved") ?? []).contains(current) }
    func toggleBookmark() {
        if isSaved {
            store.set(store.stringArray(forKey: "saved")?.filter { $0 != current }, forKey: "saved")
        } else { add(current, to: "saved") }
    }
    var videoStatus: String {
        "Gecko " + GeckoRuntime.version + "\n" + playback + " · " + String(position) + " / " + String(duration) + " с\n" + AniPadJITStatus()
    }
    func manageBlocker(filters: Bool) {
        guard !busy else { return }
        Task { await blockerOptions(filters: filters) }
    }
    @objc private func settings() {
        let navigation = UINavigationController(rootViewController: SettingsController(site: self))
        navigation.view.tintColor = UIColor(red: 0.81, green: 0.25, blue: 0.41, alpha: 1)
        navigation.modalPresentationStyle = .formSheet
        present(navigation, animated: true)
    }
    func onTitleChange(session:GeckoSession,title:String) { nowPlaying.updatePage(title) }
    func onMetadata(session:GeckoSession,metadata:MediaSessionMetadata) { nowPlaying.updateMedia(metadata) }
    func onDeactivated(session:GeckoSession) { onPlaybackNone(session: session) }
    func onPlaybackPlaying(session:GeckoSession) { failover?.cancel(); playing = true; playback = "Воспроизведение"; nowPlaying.play(session) }
    func onPlaybackPaused(session:GeckoSession) { playing = false; playback = "Пауза"; nowPlaying.pause() }
    func onPlaybackNone(session:GeckoSession) { playing = false; playback = "Остановлено"; nowPlaying.clear(); duration = 0; position = 0 }
    func onPositionState(session:GeckoSession,state:MediaSessionPositionState) {
        func seconds(_ x:Double)->Int { x.isFinite && x >= 0 && x < 1e9 ? Int(x) : 0 }
        duration = seconds(state.duration)
        position = seconds(state.position)
        nowPlaying.progress(state)
    }
    private func blockerOptions(filters: Bool) async {
        busy = true
        defer { busy = false }
        do {
            let runtime = AddonRuntime.shared
            let addon = try await runtime.list().first { $0.id == blocker }
            let enabled = addon?.metaData.enabled == true
            if filters {
                if let addon = addon, enabled { openFilters(addon) }
                else { show("Списки фильтров", "Сначала установите и включите uBlock Origin.") }
                return
            }
            let text = addon == nil ? "Установить из Mozilla Add-ons" : (enabled ? "Отключить" : "Включить")
            let a = UIAlertController(title:"uBlock Origin",message:nil,preferredStyle:.actionSheet)
            if let active = addon, enabled, painted {
                a.addAction(UIAlertAction(title:"Списки фильтров",style:.default) { _ in
                    self.openFilters(active)
                })
            }
            a.addAction(UIAlertAction(title:text,style:.default) { _ in
                Task {
                    self.busy = true
                    defer { self.busy = false }
                    do {
                        if let addon = addon {
                            if enabled { _ = try await runtime.disable(addon) }
                            else { _ = try await runtime.enable(addon) }
                        } else {
                            _ = try await runtime.install(url:"https://addons.mozilla.org/firefox/downloads/latest/ublock-origin/latest.xpi",installMethod:.manager)
                        }
                        if !self.full && !self.playing {
                            if self.arrived { self.page.reload() } else { self.page.load(home) }
                        }
                    } catch { self.show("uBlock Origin","Не удалось выполнить действие. Проверьте подключение и повторите попытку.") }
                }
            })
            sheet(a)
        } catch { show("uBlock Origin","Не удалось выполнить действие. Проверьте подключение и повторите попытку.") }
    }
    func addonController(_ controller:AddonRuntime,promptFor prompt:AddonPermissionPrompt) async -> AddonPermissionPromptResponse {
        guard prompt.addon.id == blocker, presentedViewController == nil else { return .deny }
        return await withCheckedContinuation { result in
            let a = UIAlertController(title:"Разрешить uBlock Origin?",message:
                "Расширение сможет читать и изменять данные сайтов.\n" + (prompt.permissions + prompt.origins).joined(separator:", "),preferredStyle:.alert)
            a.addAction(UIAlertAction(title:"Отмена",style:.cancel) { _ in result.resume(returning:.deny) })
            a.addAction(UIAlertAction(title:"Разрешить",style:.default) { _ in result.resume(returning:AddonPermissionPromptResponse(allow:true)) })
            present(a,animated:true)
        }
    }
}
if CommandLine.arguments.contains("--check-bridge") {
    let config = GeckoSessionSettings(websiteMode: .mobile, pageZoom: .default, language: LanguageSetting(codes: ["ru","en"]))
    let test = GeckoSession(settings: config)
    print("Gecko bridge", GeckoRuntime.version, test.settings.language.acceptLanguages, NSStringFromClass(SceneDelegate.self))
    exit(0)
}
private func runBrowser() {
    let files = FileManager.default
    let support = files.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
    let profile = support.appendingPathComponent("com.er1nz.Anipad/Profile",isDirectory:true)
    do {
        try files.createDirectory(at:profile,withIntermediateDirectories:true)
        setenv("MOZ_APP_DATA",profile.path,1)
        setenv("MOZ_LOCAL_APP_DATA",profile.path,1)
    } catch {
    }
    ConfigureRuntime()
    GeckoRuntime.main(argc:CommandLine.argc,argv:CommandLine.unsafeArgv)
}
runBrowser()
