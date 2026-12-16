import Foundation
import MediaPlayer
import AVFoundation
import GeckoView

// One Gecko session owns playback. Publish only after a real playing event.
final class NowPlaying {
    private weak var session: GeckoSession?
    private let center = MPNowPlayingInfoCenter.default()
    private let remote = MPRemoteCommandCenter.shared()
    private let audio = AVAudioSession.sharedInstance()
    private var targets: [(MPRemoteCommand, Any)] = []
    private var interrupted: NSObjectProtocol?
    private var playing = false
    private var mediaTitle = ""
    private var pageTitle = ""
    private var artist = ""
    private var elapsed = 0.0
    private var duration = 0.0
    private var speed = 1.0
    private var sampled = ProcessInfo.processInfo.systemUptime
    private var uptime: Double { ProcessInfo.processInfo.systemUptime }

    init() {
        bind(remote.playCommand, true)
        bind(remote.pauseCommand, false)
        bind(remote.togglePlayPauseCommand, nil)
        interrupted = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: audio, queue: .main
        ) { [weak self] notification in
            guard let self = self, self.playing,
                  let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  raw == AVAudioSession.InterruptionType.began.rawValue else { return }
            self.session?.mediaSession.pause()
        }
    }

    private func bind(_ command: MPRemoteCommand, _ desired: Bool?) {
        command.isEnabled = false
        let target = command.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            if Thread.isMainThread { return self.handle(desired) }
            DispatchQueue.main.async { self.handle(desired) }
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

    private func time() -> Double {
        let value = elapsed + (playing ? (uptime - sampled) * speed : 0)
        return duration > 0 ? min(value, duration) : value
    }

    func updatePage(_ title: String) {
        pageTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        publish()
    }

    func updateMedia(_ metadata: MediaSessionMetadata) {
        mediaTitle = metadata.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        artist = metadata.artist ?? ""
        publish()
    }

    func progress(_ state: MediaSessionPositionState) {
        elapsed = state.position.isFinite ? max(0, state.position) : 0
        duration = state.duration.isFinite ? max(0, state.duration) : 0
        if state.playbackRate.isFinite && state.playbackRate > 0 { speed = state.playbackRate }
        sampled = uptime
        publish()
    }

    func play(_ source: GeckoSession) {
        if !playing || session !== source {
            do {
                try audio.setCategory(.playback, mode: .moviePlayback)
                try audio.setActive(true)
            } catch { NSLog("AniPad audio activation error %ld", (error as NSError).code) }
            sampled = uptime
        }
        session = source
        playing = true
        publish()
    }

    func pause() {
        guard session != nil else { return }
        elapsed = time()
        playing = false
        publish()
    }

    func clear() {
        if session != nil {
            center.nowPlayingInfo = nil
            targets.forEach { $0.0.isEnabled = false }
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
        }
        session = nil
        playing = false
        elapsed = 0
        duration = 0
        speed = 1
        mediaTitle = ""
        artist = ""
    }

    private func publish() {
        guard session != nil else { return }
        let title = mediaTitle.isEmpty ? pageTitle : mediaTitle
        var info: [String:Any] = [
            MPMediaItemPropertyTitle: title.isEmpty ? "AniPad Gecko" : title,
            MPMediaItemPropertyArtist: artist.isEmpty ? "AnimeLib" : artist,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? speed : 0.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time(),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        remote.playCommand.isEnabled = !playing
        remote.pauseCommand.isEnabled = playing
        remote.togglePlayPauseCommand.isEnabled = true
        center.nowPlayingInfo = info
    }

    deinit {
        if let token = interrupted { NotificationCenter.default.removeObserver(token) }
        for (command, target) in targets { command.removeTarget(target) }
        clear()
    }
}
