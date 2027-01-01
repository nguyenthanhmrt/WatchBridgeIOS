import SwiftUI
import AVKit
import AVFoundation
import CoreMedia

/// Native AVKit video player on Apple Watch (watchOS 26.5) for YouTube, TikTok (9:16) & iPhone Local Videos
/// with real-time 2-way playback sync and voice-driven YouTube search via iPhone iOS 15.8.
struct WatchVideoScreen: View {
    @EnvironmentObject var client: WatchClientManager
    @State private var player: AVPlayer?
    @State private var searchText: String = ""
    @State private var loadedStreamURL: String = ""

    var body: some View {
        Group {
            if let stream = client.activeVideoStream {
                activePlayerView(stream)
            } else {
                browseAndSearchView
            }
        }
        .onChange(of: client.activeVideoStream) { newStream in
            preparePlayer(for: newStream)
        }
        .onChange(of: client.latestVideoControlNonce) { _ in
            guard let ctrl = client.latestVideoControl else { return }
            applyRemoteControl(ctrl)
        }
        .onAppear {
            if let existing = client.activeVideoStream, loadedStreamURL != existing.streamURL {
                preparePlayer(for: existing)
            }
        }
    }

    private func activePlayerView(_ stream: VideoStreamPayload) -> some View {
        ScrollView {
            VStack(spacing: 6) {
                if let avPlayer = player {
                    VideoPlayer(player: avPlayer)
                        .frame(height: stream.isVertical ? 148 : 104)
                        .cornerRadius(12)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.white.opacity(0.1))
                            .frame(height: 104)
                        ProgressView("Đang tải...")
                            .font(.caption2)
                    }
                }

                HStack(spacing: 4) {
                    Text(stream.platform.rawValue)
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(stream.platform == .youtube ? Color.red : Color.cyan)
                        .foregroundColor(stream.platform == .youtube ? .white : .black)
                        .clipShape(Capsule())
                    Text(stream.title)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                }

                HStack(spacing: 10) {
                    Button(action: { client.sendVideoControl(.previousItem) }) {
                        Image(systemName: "backward.end.fill").font(.caption)
                    }
                    Button(action: {
                        seekBy(-10)
                        client.sendVideoControl(.seekBackward10)
                    }) {
                        Image(systemName: "gobackward.10").font(.caption)
                    }
                    Button(action: {
                        if client.videoIsPlaying {
                            player?.pause()
                            client.sendVideoControl(.pause)
                        } else {
                            player?.play()
                            client.sendVideoControl(.play)
                        }
                    }) {
                        Image(systemName: client.videoIsPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.title3)
                            .foregroundColor(.orange)
                    }
                    Button(action: {
                        seekBy(10)
                        client.sendVideoControl(.seekForward10)
                    }) {
                        Image(systemName: "goforward.10").font(.caption)
                    }
                    Button(action: { client.sendVideoControl(.nextItem) }) {
                        Image(systemName: "forward.end.fill").font(.caption)
                    }
                }
                .buttonStyle(.plain)

                Button("Đóng video") {
                    player?.pause()
                    player = nil
                    loadedStreamURL = ""
                    client.sendVideoControl(.stop)
                }
                .font(.caption2)
                .tint(.red)
            }
            .padding(.horizontal, 4)
        }
    }

    private var browseAndSearchView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "play.rectangle.fill")
                        .foregroundColor(.red)
                    Text("YouTube • TikTok")
                        .font(.footnote.weight(.bold))
                }

                TextField("Nói / tìm YouTube...", text: $searchText)
                    .onSubmit {
                        client.requestYouTubeSearch(searchText)
                    }

                HStack(spacing: 6) {
                    Button("Nhạc Remix") {
                        client.requestYouTubeSearch("Nhạc trẻ remix")
                    }
                    .font(.caption2)
                    .tint(.red)

                    Button("Tin tức") {
                        client.requestYouTubeSearch("Tin tức hôm nay")
                    }
                    .font(.caption2)
                    .tint(.orange)
                }

                if client.videoSearchResults.isEmpty {
                    Text("Tìm trực tiếp bằng giọng nói hoặc chọn Video / TikTok trên iPhone iOS 15.8 để phát ngay lên Watch.")
                        .font(.caption2)
                        .foregroundColor(.gray)
                        .watchGlassCard()
                } else {
                    ForEach(client.videoSearchResults) { item in
                        Button(action: { client.selectVideoSearchItem(item) }) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.caption2.weight(.bold))
                                    .lineLimit(2)
                                Text("\(item.author) • \(item.durationText)")
                                    .font(.system(size: 9))
                                    .foregroundColor(.gray)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .watchGlassCard(cornerRadius: 10)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func preparePlayer(for stream: VideoStreamPayload?) {
        player?.pause()
        guard let stream = stream, let url = URL(string: stream.streamURL) else {
            player = nil
            loadedStreamURL = ""
            return
        }
        loadedStreamURL = stream.streamURL
        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        if stream.startPositionSec > 1 {
            newPlayer.seek(to: CMTime(seconds: stream.startPositionSec, preferredTimescale: 600))
        }
        player = newPlayer
        if stream.autoPlay {
            newPlayer.play()
        }
    }

    private func applyRemoteControl(_ ctrl: VideoControlPayload) {
        switch ctrl.action {
        case .play:
            player?.play()
        case .pause:
            player?.pause()
        case .seekTo:
            if let sec = ctrl.positionSeconds {
                player?.seek(to: CMTime(seconds: sec, preferredTimescale: 600))
            }
        case .seekForward10:
            seekBy(10)
        case .seekBackward10:
            seekBy(-10)
        case .stop:
            player?.pause()
            player = nil
            loadedStreamURL = ""
        default:
            break
        }
    }

    private func seekBy(_ delta: Double) {
        guard let p = player else { return }
        let current = p.currentTime().seconds
        let target = max(0, (current.isFinite ? current : 0) + delta)
        p.seek(to: CMTime(seconds: target, preferredTimescale: 600))
    }
}
