import Foundation
import MediaPlayer
import AVFoundation

/// Controls system-wide media playback on iOS 15.8.
/// Uses MediaRemote private framework via dlopen when running under TrollStore/Jailbreak,
/// falling back cleanly to MPMusicPlayerController.systemMusicPlayer.
final class MediaRemoteBridge: ObservableObject {
    @Published private(set) var currentMedia: MediaStatePayload = .idle

    var onMediaStateChanged: ((MediaStatePayload) -> Void)?

    private typealias MRSendCommandFn = @convention(c) (UInt32, CFDictionary?) -> Bool
    private var mrHandle: UnsafeMutableRawPointer?
    private var mrSendCommand: MRSendCommandFn?
    private var refreshTimer: Timer?

    // Standard MediaRemote command enum values on iOS 15
    private enum MRCommand: UInt32 {
        case togglePlayPause = 2
        case nextTrack = 4
        case previousTrack = 5
    }

    init() {
        loadPrivateMediaRemoteIfAvailable()
    }

    deinit {
        refreshTimer?.invalidate()
        if let handle = mrHandle {
            dlclose(handle)
        }
    }

    func startObserving() {
        refreshSystemMusicState()
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.refreshSystemMusicState()
        }
    }

    func stopObserving() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    func updateFromTweak(_ media: MediaStatePayload) {
        DispatchQueue.main.async {
            if self.currentMedia != media {
                self.currentMedia = media
                self.onMediaStateChanged?(media)
            }
        }
    }

    func execute(_ command: MediaCommandKind, forwardToTweak: ((MediaCommandKind) -> Bool)? = nil) {
        // 1. Prefer SpringBoard Tweak if connected (controls Spotify, YouTube, Zing MP3 globally)
        if let forwardToTweak = forwardToTweak, forwardToTweak(command) {
            return
        }

        // 2. Try MediaRemote private symbol (works directly under TrollStore entitlements)
        if let sendFn = mrSendCommand {
            switch command {
            case .playPause:
                _ = sendFn(MRCommand.togglePlayPause.rawValue, nil)
                return
            case .nextTrack:
                _ = sendFn(MRCommand.nextTrack.rawValue, nil)
                return
            case .previousTrack:
                _ = sendFn(MRCommand.previousTrack.rawValue, nil)
                return
            case .volumeUp:
                adjustVolume(delta: 0.1)
                return
            case .volumeDown:
                adjustVolume(delta: -0.1)
                return
            }
        }

        // 3. Fallback to Apple Music system player
        let player = MPMusicPlayerController.systemMusicPlayer
        switch command {
        case .playPause:
            if player.playbackState == .playing {
                player.pause()
            } else {
                player.play()
            }
        case .nextTrack:
            player.skipToNextItem()
        case .previousTrack:
            player.skipToPreviousItem()
        case .volumeUp:
            adjustVolume(delta: 0.1)
        case .volumeDown:
            adjustVolume(delta: -0.1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.refreshSystemMusicState()
        }
    }

    private func refreshSystemMusicState() {
        let player = MPMusicPlayerController.systemMusicPlayer
        let volume = AVAudioSession.sharedInstance().outputVolume
        guard let item = player.nowPlayingItem else { return }

        let state = MediaStatePayload(
            title: item.title ?? "Đang phát",
            artist: item.artist ?? "iPhone",
            album: item.albumTitle ?? "",
            isPlaying: player.playbackState == .playing,
            volume: volume,
            sourceApp: "Apple Music"
        )
        DispatchQueue.main.async {
            if self.currentMedia != state {
                self.currentMedia = state
                self.onMediaStateChanged?(state)
            }
        }
    }

    private func adjustVolume(delta: Float) {
        let volumeView = MPVolumeView()
        if let slider = volumeView.subviews.first(where: { $0 is UISlider }) as? UISlider {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                let target = max(0.0, min(1.0, slider.value + delta))
                slider.value = target
            }
        }
    }

    private func loadPrivateMediaRemoteIfAvailable() {
        let path = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
        guard let handle = dlopen(path, RTLD_LAZY) else { return }
        mrHandle = handle
        if let sym = dlsym(handle, "MRMediaRemoteSendCommand") {
            mrSendCommand = unsafeBitCast(sym, to: MRSendCommandFn.self)
        }
    }
}
