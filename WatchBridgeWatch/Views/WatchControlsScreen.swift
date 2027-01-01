import SwiftUI

/// Media Remote, Camera Remote live shutter & Find My iPhone Ping on Apple Watch.
struct WatchControlsScreen: View {
    @EnvironmentObject var client: WatchClientManager
    @State private var isCameraOpen: Bool = false

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                // Media Remote Card
                VStack(spacing: 6) {
                    Text(client.mediaState.title)
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                    Text(client.mediaState.artist)
                        .font(.caption2)
                        .foregroundColor(.gray)
                        .lineLimit(1)

                    HStack(spacing: 14) {
                        Button(action: { client.sendMediaCommand(.previousTrack) }) {
                            Image(systemName: "backward.fill")
                        }
                        Button(action: { client.sendMediaCommand(.playPause) }) {
                            Image(systemName: client.mediaState.isPlaying ? "pause.fill" : "play.fill")
                                .foregroundColor(.orange)
                        }
                        Button(action: { client.sendMediaCommand(.nextTrack) }) {
                            Image(systemName: "forward.fill")
                        }
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 20) {
                        Button(action: { client.sendMediaCommand(.volumeDown) }) {
                            Image(systemName: "speaker.wave.1.fill").font(.caption)
                        }
                        Button(action: { client.sendMediaCommand(.volumeUp) }) {
                            Image(systemName: "speaker.wave.3.fill").font(.caption)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .watchGlassCard()

                // Camera Remote Card
                VStack(spacing: 6) {
                    if let preview = client.cameraPreviewImage {
                        Image(uiImage: preview)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 82)
                            .clipped()
                            .cornerRadius(10)
                    }

                    HStack(spacing: 6) {
                        Button(isCameraOpen ? "Tắt Cam" : "Mở Cam") {
                            isCameraOpen.toggle()
                            client.sendCameraCommand(isCameraOpen ? .openPreview : .closePreview)
                        }
                        .font(.caption2.weight(.bold))
                        .tint(isCameraOpen ? .red : .green)

                        Button("Chụp 3s") {
                            client.sendCameraCommand(.captureTimer3s)
                        }
                        .font(.caption2.weight(.bold))
                        .tint(.orange)
                    }

                    if isCameraOpen {
                        HStack(spacing: 8) {
                            Button("Chụp ngay") {
                                client.sendCameraCommand(.captureNow)
                            }
                            .font(.caption2)

                            Button("Đổi Cam") {
                                client.sendCameraCommand(.flipCamera)
                            }
                            .font(.caption2)
                        }
                    }
                }
                .watchGlassCard()

                Button(action: { client.pingPhone() }) {
                    Label("Ping tìm iPhone", systemImage: "iphone.radiowaves.left.and.right")
                        .font(.caption.weight(.bold))
                }
                .tint(.orange)
            }
            .padding(.horizontal, 4)
        }
    }
}
