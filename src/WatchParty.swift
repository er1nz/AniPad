import Foundation

private final class WatchRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class WatchParty: NSObject {
    static let didChange = Notification.Name("AniPadWatchPartyChanged")
    private weak var site: Site?
    private var task: Task<Void, Never>?
    private var socket: URLSessionWebSocketTask?
    private var sync = WatchSync()
    private var corrections = 0
    private var lastCorrection = 0.0
    private(set) var code: String?
    private(set) var status = "Нет подключения"
    var connecting: Bool { task != nil && code == nil }
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(site: Site) { self.site = site }

    static func serverURL(_ text: String) -> URL? {
        #if WATCH_PARTY_TEST && os(macOS)
        if text == "ws://127.0.0.1:18765/ws" { return URL(string: text) }
        #endif
        return WatchSocket.endpoint(text)
    }

    private func report(_ message: String) {
        guard message != status else { return }
        status = message
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    private func closeSocket() {
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        sync = WatchSync()
        corrections = 0
        lastCorrection = 0
    }

    func leave(_ message: String = "Нет подключения") {
        task?.cancel()
        task = nil
        closeSocket()
        code = nil
        report(message)
    }

    func suspend() {
        guard task != nil else { return }
        closeSocket()
        report("Синхронизация приостановлена")
    }

    func connect(server: URL, code: String?) {
        guard task == nil, let site = site, !site.isPrivate,
              let endpoint = Self.serverURL(server.absoluteString) else { return }
        if let code = code {
            guard WatchRoom.validCode(code) else { return }
        } else if WatchRoom.episode(site.sessionURL) == nil || site.partySample == nil {
            report("Откройте серию AnimeLib с параметром episode и запустите видео.")
            return
        }
        task = Task { await run(endpoint, invitation: code) }
        report("Подключение…")
    }

    private enum Failure: String, Error {
        case missing = "Комната не найдена или срок её действия истёк."
        case invalid = "Сервер вернул некорректные данные. Проверьте адрес и версию сервера."
        case limited = "Слишком много запросов. Повторите попытку позже."
        case full = "Комната или сервер заполнены. Попробуйте позже."
        case page = "Просмотр завершён. Откройте серию и подключитесь снова."
        case player = "Плеер не ответил. Запустите видео на скорости 1× и войдите снова."
        case offline = "Не удалось подключиться. Проверьте сеть и адрес сервера."
    }

    private func run(_ endpoint: URL, invitation: String?) async {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 90
        let session = URLSession(configuration: config, delegate: WatchRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var retries = 0
        var anime: String?
        while !Task.isCancelled {
            guard let site = site, !site.isPrivate else { leave(); return }
            if !site.partyActive {
                try? await Task.sleep(nanoseconds: 500_000_000)
                continue
            }
            if let anime = anime, site.sessionURL?.path != anime { leave(Failure.page.rawValue); return }
            let ws = session.webSocketTask(with: endpoint)
            ws.maximumMessageSize = 8192
            socket = ws
            ws.resume()
            let monitor = Task { [weak self] in
                let start = ProcessInfo.processInfo.systemUptime
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                    guard let self = self, self.socket === ws else { return }
                    let expired = self.sync.snapshot == nil ? self.now - start > 90 : self.now - self.sync.receivedAt > 35
                    if expired || self.now - (self.sync.pendingSince ?? self.now) > 10 {
                        ws.cancel()
                        return
                    }
                    self.playbackChanged()
                }
            }
            defer { monitor.cancel() }
            do {
                let key = code ?? invitation
                let page = WatchRoom.episode(site.sessionURL)
                if let key = key {
                    try await ws.send(.string(WatchSocket.message(["type": "join", "code": key])))
                } else {
                    guard let page = page, let sample = site.partySample else { throw Failure.page }
                    try await ws.send(.string(WatchSocket.message(["type": "create", "url": page.absoluteString,
                        "position": sample.position, "playing": sample.playing])))
                }
                while socket === ws {
                    let message = try await ws.receive()
                    guard socket === ws, !Task.isCancelled else { break }
                    guard case .string(let text) = message else { throw Failure.invalid }
                    let room = try Self.decode(text)
                    if let key = key, key != room.code { throw Failure.invalid }
                    if let anime = anime, anime != room.url.path { throw Failure.invalid }
                    if key == nil && code == nil {
                        guard room.url == page else { throw Failure.invalid }
                        guard WatchRoom.episode(site.sessionURL) == page else { throw Failure.page }
                    }
                    guard sync.receive(room, now: now) else { throw Failure.invalid }
                    if code == nil {
                        code = room.code
                        anime = room.url.path
                        report("Подключено")
                    }
                    retries = 0
                    playbackChanged()
                }
            } catch {
                guard !Task.isCancelled else { return }
                guard socket === ws else { continue }
                closeSocket()
                if let failure = error as? Failure { leave(failure.rawValue); return }
                guard retries < 6 else { leave(Failure.offline.rawValue); return }
                report("Восстанавливаем соединение…")
                let delay = (1 << retries) * 1_000_000_000 + Int.random(in: 0...500_000_000)
                retries += 1
                try? await Task.sleep(nanoseconds: UInt64(delay))
            }
        }
    }

    private static func decode(_ text: String) throws -> WatchRoom {
        let data = Data(text.utf8)
        if let room = try? JSONDecoder().decode(WatchRoom.self, from: data) { return room }
        let response = try? JSONDecoder().decode([String: String].self, from: data)
        switch response?["error"] {
        case "missing": throw Failure.missing
        case "limited": throw Failure.limited
        case "full": throw Failure.full
        default: throw Failure.invalid
        }
    }

    func playbackChanged() {
        guard let ws = socket, let room = sync.snapshot, let site = site, site.partyActive,
              let action = sync.action(page: WatchRoom.episode(site.sessionURL), sample: site.partySample, now: now)
        else { return }
        switch action {
        case .open(let url):
            guard let link = Domains.savedLink(url) else { leave(Failure.invalid.rawValue); return }
            report("Открываем серию…")
            site.openLink(link)
        case .send(let url, let position, let playing):
            Task {
                guard socket === ws else { return }
                do {
                    try await ws.send(.string(WatchSocket.message(["type": "update", "revision": room.revision,
                        "url": url.absoluteString, "position": position, "playing": playing])))
                } catch { ws.cancel() }
            }
        case .apply(let position, let playing):
            guard now - lastCorrection > 0.75 else { return }
            lastCorrection = now
            corrections += 1
            guard corrections <= 12 else { leave(Failure.player.rawValue); return }
            report("Синхронизация…")
            site.applyPartyPlayback(position: position, playing: playing)
        case .waiting:
            report("Ожидание плеера. При необходимости нажмите ▶︎.")
        case .synced:
            corrections = 0
            report("В комнате · " + (room.playing ? "Воспроизведение" : "Пауза"))
        case .leave:
            leave(Failure.page.rawValue)
        }
    }
}
