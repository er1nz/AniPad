import Foundation
import MediaPlayer
import AVFoundation
import GeckoView
#if canImport(UIKit)
import UIKit
import ImageIO
#endif

// One Gecko session owns playback. Publish only after a real playing event.
// Media commands follow Reynard's SystemMediaSession (GPL-3.0).
final class NowPlaying {
    // iPadOS has one command center for all the app's windows.
    private static weak var owner: NowPlaying?
    private weak var session: GeckoSession?
    private let center = MPNowPlayingInfoCenter.default()
    private let remote = MPRemoteCommandCenter.shared()
    private let audio = AVAudioSession.sharedInstance()
    private var targets: [(MPRemoteCommand, Any)] = []
    private var interrupted: NSObjectProtocol?
    private var playing = false
    func resumeIfPaused() {
        guard Self.owner === self, !playing else { return }
        _ = handle(true)
    }
    private var mediaTitle = ""
    private var pageTitle = ""
    private var animePage: URL?
    private var episode: (title: String, number: String)?
    private var artist = ""
    private var album = ""
    private var features = MediaSessionFeatures()
    private let skipInterval: Double = 15
    private var sleepTimer: Timer?
    private var sleepDeadline: Date?
    var sleepTimerDetail: String {
        guard let deadline = sleepDeadline else { return "Выключен" }
        let minutes = max(0, Int(ceil(deadline.timeIntervalSinceNow / 60)))
        return "Осталось: \(minutes) мин"
    }
    #if canImport(UIKit)
    var onPoster: ((URL) -> Void)?
    private var artworkURL: URL?
    private var mediaArtwork: String?
    private var artworkTask: Task<Void, Never>?
    private var artwork: MPMediaItemArtwork?
    #endif
    private var elapsed = 0.0
    private var duration = 0.0
    private var speed = 1.0
    private var sampled = ProcessInfo.processInfo.systemUptime
    private var uptime: Double { ProcessInfo.processInfo.systemUptime }

    private func acquireControls() {
        guard Self.owner !== self else { return }
        if let previous = Self.owner {
            if previous.playing { previous.session?.mediaSession.pause() }
            previous.releaseControls()
        }
        Self.owner = self
        bind(remote.playCommand) { player, _ in player.handle(true) }
        bind(remote.pauseCommand) { player, _ in player.handle(false) }
        bind(remote.togglePlayPauseCommand) { player, _ in player.handle(nil) }
        remote.skipForwardCommand.preferredIntervals = [NSNumber(value: skipInterval)]
        remote.skipBackwardCommand.preferredIntervals = [NSNumber(value: skipInterval)]
        bind(remote.skipForwardCommand) { player, _ in
            player.skip(player.skipInterval)
            return .success
        }
        bind(remote.skipBackwardCommand) { player, _ in
            player.skip(-player.skipInterval)
            return .success
        }
        bind(remote.changePlaybackPositionCommand) { player, event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent,
                  event.positionTime.isFinite else { return .commandFailed }
            player.seek(to: event.positionTime)
            return .success
        }
        bind(remote.nextTrackCommand) { player, _ in
            player.session?.mediaSession.nextTrack()
            return .success
        }
        bind(remote.previousTrackCommand) { player, _ in
            player.session?.mediaSession.previousTrack()
            return .success
        }
        interrupted = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: audio, queue: .main
        ) { [weak self] notification in
            guard let self = self, self.playing,
                  let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  raw == AVAudioSession.InterruptionType.began.rawValue else { return }
            self.session?.mediaSession.pause()
        }
    }

    private func releaseControls() {
        if let token = interrupted { NotificationCenter.default.removeObserver(token) }
        interrupted = nil
        for (command, target) in targets {
            command.isEnabled = false
            command.removeTarget(target)
        }
        targets.removeAll()
        Self.owner = nil
    }

    private func bind(_ command: MPRemoteCommand, _ action: @escaping (NowPlaying, Any) -> MPRemoteCommandHandlerStatus) {
        command.isEnabled = false
        let target = command.addTarget { [weak self, weak command] event in
            let run = {
                guard let self = self, self.session != nil, command?.isEnabled == true else {
                    return MPRemoteCommandHandlerStatus.noSuchContent
                }
                return action(self, event)
            }
            if Thread.isMainThread { return run() }
            DispatchQueue.main.async { _ = run() }
            return .success
        }
        targets.append((command, target))
    }

    @discardableResult
    private func handle(_ desired: Bool?) -> MPRemoteCommandHandlerStatus {
        guard let session = session else { return .noSuchContent }
        let resume = desired ?? !playing
        guard resume != playing else { return .success }
        if resume {
            try? audio.setActive(true)
            session.mediaSession.play()
        } else {
            session.mediaSession.pause()
        }
        return .success
    }

    var episodeNumber: String? { episode?.number }
    var playbackDuration: Double { duration }
    func time() -> Double {
        let value = elapsed + (playing ? (uptime - sampled) * speed : 0)
        return duration > 0 ? min(value, duration) : value
    }

    private func seek(to position: Double) {
        session?.mediaSession.seekTo(time: min(max(0, position), duration))
    }

    private func skip(_ offset: Double) {
        if offset > 0 && features.contains(.seekForward) {
            session?.mediaSession.seekForward(offset: offset)
        } else if offset < 0 && features.contains(.seekBackward) {
            session?.mediaSession.seekBackward(offset: -offset)
        } else {
            seek(to: time() + offset)
        }
    }

    func updateLocation(_ animeURL: URL?) {
        let next = animeURL.flatMap { url -> URL? in
            let parts = url.pathComponents
            guard parts.count == 5, parts[2] == "anime", parts[4] == "watch",
                  var page = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
            page.path = "/" + parts[1...3].joined(separator: "/")
            page.query = nil
            page.fragment = nil
            return page.url
        }
        guard next != animePage else { return }
        animePage = next
        #if canImport(UIKit)
        mediaArtwork = nil
        artworkTask?.cancel()
        artworkURL = nil
        artwork = nil
        updateArtwork()
        #endif
        publish()
    }

    static func poster(in html: String, for page: URL) -> URL? {
        guard let id = page.lastPathComponent.split(separator: "-").first, UInt(id) != nil,
              let start = html.range(of: "property=\"og:image\" content=\""),
              let end = html[start.upperBound...].firstIndex(of: "\""),
              let url = URL(string: String(html[start.upperBound..<end])),
              url.scheme == "https", url.host == "cover.hentaicdn.org",
              url.user == nil, url.password == nil, url.port == nil,
              url.path.hasPrefix("/uploads/anime/\(id)/cover/") else { return nil }
        return url
    }

    func updatePage(_ title: String) {
        pageTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        episode = nil
        if pageTitle.hasPrefix("Аниме "), let marker = pageTitle.range(of: " смотреть онлайн. Серия "),
           marker.lowerBound >= pageTitle.index(pageTitle.startIndex, offsetBy: 6) {
            let name = String(pageTitle[..<marker.lowerBound].dropFirst(6))
            let number = pageTitle[marker.upperBound...].prefix { $0.isNumber || $0 == "." }
            if !name.isEmpty, !number.isEmpty { episode = (name, String(number)) }
        }
        publish()
    }

    func updateMedia(_ metadata: MediaSessionMetadata) {
        mediaTitle = metadata.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        artist = metadata.artist ?? ""
        album = metadata.album ?? ""
        #if canImport(UIKit)
        mediaArtwork = metadata.artworkUrl
        updateArtwork()
        #endif
        publish()
    }

    func updateFeatures(_ features: MediaSessionFeatures) {
        self.features = features
        publish()
    }

    #if canImport(UIKit)
    func cancelArtwork() {
        artworkTask?.cancel()
        artworkTask = nil
        artworkURL = nil
    }
    private func updateArtwork() {
        guard let session = session, !session.isPrivateMode, !ProxySettings.usesCustomProxy else { return }
        let page = animePage
        let direct = mediaArtwork.flatMap { URL(string: $0) }.flatMap { ArtworkRedirect.accepts($0) ? $0 : nil }
        let url = direct ?? page
        guard url != artworkURL else { return }
        artworkTask?.cancel()
        artworkURL = url
        artwork = nil
        guard url != nil else { return }
        artworkTask = Task { @MainActor [weak self] in
            var image: CGImage?
            if let direct = direct { image = await Self.loadArtwork(direct, page: page) }
            if image == nil, !Task.isCancelled, let page = page,
               let html = await Self.fetch(page, type: "text/html", limit: 512 * 1024),
               !Task.isCancelled, self?.artworkURL == url,
               let poster = Self.poster(in: String(decoding: html, as: UTF8.self), for: page) {
                self?.onPoster?(poster)
                image = await Self.loadArtwork(poster, page: page)
            }
            guard !Task.isCancelled, let self = self, let image = image else { return }
            self.artwork = MPMediaItemArtwork(boundsSize: CGSize(width: image.width, height: image.height)) { _ in
                UIImage(cgImage: image)
            }
            self.publish()
        }
    }

    private static func fetch(_ url: URL, type: String, limit: Int, page: URL? = nil) async -> Data? {
        guard !Task.isCancelled, !ProxySettings.usesCustomProxy else { return nil }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 10
        let session = URLSession(configuration: config, delegate: ArtworkRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            var request = URLRequest(url: url)
            if url.host == "cover.hentaicdn.org", let host = page?.host {
                request.setValue("https://\(host)/", forHTTPHeaderField: "Referer")
            }
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.mimeType?.hasPrefix(type) == true, http.expectedContentLength <= limit else { return nil }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else { return nil }
                data.append(byte)
            }
            return data
        } catch { return nil }
    }

    static func loadArtwork(_ url: URL, page: URL?, size: Int = 512) async -> CGImage? {
        guard let data = await fetch(url, type: "image/", limit: 2 * 1024 * 1024, page: page),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                           kCGImageSourceCreateThumbnailWithTransform: true,
                           kCGImageSourceThumbnailMaxPixelSize: size] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
    #endif

    func setSleepTimer(minutes: Int?) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepDeadline = nil
        guard let minutes = minutes, minutes > 0 else { return }
        let interval = TimeInterval(minutes) * 60
        sleepDeadline = Date().addingTimeInterval(interval)
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            self?.expireSleepTimer()
        }
        sleepTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func checkSleepTimer() {
        guard let deadline = sleepDeadline else { return }
        guard deadline <= Date() else { return }
        expireSleepTimer()
    }

    private func expireSleepTimer() {
        setSleepTimer(minutes: nil)
        if playing { session?.mediaSession.pause() }
    }

    func progress(_ state: MediaSessionPositionState) {
        elapsed = state.position.isFinite ? max(0, state.position) : 0
        duration = state.duration.isFinite ? max(0, state.duration) : 0
        if state.playbackRate.isFinite && state.playbackRate > 0 { speed = state.playbackRate }
        sampled = uptime
        publish()
    }

    func play(_ source: GeckoSession) {
        acquireControls()
        if !playing || session !== source {
            do {
                try audio.setCategory(.playback, mode: .moviePlayback)
                try audio.setActive(true)
            } catch { NSLog("AniPad audio activation error %ld", (error as NSError).code) }
            sampled = uptime
        }
        session = source
        #if canImport(UIKit)
        updateArtwork()
        #endif
        playing = true
        publish()
        checkSleepTimer()
    }

    func pause() {
        guard session != nil else { return }
        elapsed = time()
        playing = false
        publish()
    }

    func clear() {
        if !targets.isEmpty {
            center.nowPlayingInfo = nil
            releaseControls()
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
        }
        session = nil
        playing = false
        elapsed = 0
        duration = 0
        speed = 1
        mediaTitle = ""
        artist = ""
        album = ""
        features = []
        #if canImport(UIKit)
        cancelArtwork()
        mediaArtwork = nil
        artwork = nil
        #endif
    }

    private func publish() {
        guard session != nil, Self.owner === self else { return }
        let currentEpisode = animePage == nil ? nil : episode
        let title = currentEpisode?.title ?? (mediaTitle.isEmpty ? pageTitle : mediaTitle)
        var info: [String:Any] = [
            MPMediaItemPropertyTitle: title.isEmpty ? "AniPad Gecko" : title,
            MPMediaItemPropertyArtist: currentEpisode.map { "Серия \($0.number) · AnimeLib" } ?? (artist.isEmpty ? "AniPad" : artist),
            MPNowPlayingInfoPropertyPlaybackRate: playing ? speed : 0.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time(),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue
        ]
        let live = duration >= exp2(32)
        let canSeek = duration > 0 && !live
        if canSeek { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if live { info[MPNowPlayingInfoPropertyIsLiveStream] = true }
        if !album.isEmpty { info[MPMediaItemPropertyAlbumTitle] = album }
        #if canImport(UIKit)
        if let artwork = artwork { info[MPMediaItemPropertyArtwork] = artwork }
        #endif
        remote.playCommand.isEnabled = !playing
        remote.pauseCommand.isEnabled = playing
        remote.togglePlayPauseCommand.isEnabled = true
        // Gecko can report a finite timeline without sending supportedkeyschange.
        let absoluteSeek = canSeek && (features.contains(.seekTo) || animePage != nil)
        remote.skipForwardCommand.isEnabled = absoluteSeek || (canSeek && features.contains(.seekForward))
        remote.skipBackwardCommand.isEnabled = absoluteSeek || (canSeek && features.contains(.seekBackward))
        remote.changePlaybackPositionCommand.isEnabled = absoluteSeek
        remote.nextTrackCommand.isEnabled = features.contains(.nextTrack)
        remote.previousTrackCommand.isEnabled = features.contains(.prevTrack)
        center.nowPlayingInfo = info
    }

    deinit {
        sleepTimer?.invalidate()
        clear()
    }
}

#if canImport(UIKit)
private final class ArtworkRedirect: NSObject, URLSessionTaskDelegate {
    static func accepts(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host != nil &&
            url.user == nil && url.password == nil && (url.port == nil || url.port == 443)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        if task.originalRequest?.url?.host == "cover.hentaicdn.org" {
            completionHandler(nil)
            return
        }
        completionHandler(request.url.map(Self.accepts) == true ? request : nil)
    }
}
#endif
