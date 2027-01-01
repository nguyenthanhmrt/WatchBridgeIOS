import SwiftUI
import AVKit
import PhotosUI
import UniformTypeIdentifiers
import WebKit

/// Tab 2: "Video" — Real-time synced Video, YouTube & TikTok hub casting directly to Apple Watch (watchOS 26.5).
struct VideoWatchHubView: View {
    @EnvironmentObject var manager: WatchBridgeManager
    @State private var selectedMode: Int = 0 // 0: YouTube, 1: TikTok, 2: Video iPhone
    @State private var linkOrQueryText: String = ""
    @State private var showPhotoVideoPicker: Bool = false
    @State private var showTikTokBrowser: Bool = false
    @State private var mirrorPlayer: AVPlayer?
    @State private var syncMirrorOnPhone: Bool = true

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    realtimeSyncStatusBar
                    if let active = manager.activeVideoStream {
                        nowCastingCard(active)
                    }
                    sourceModePicker
                    if selectedMode == 0 {
                        youtubeSection
                    } else if selectedMode == 1 {
                        tiktokSection
                    } else {
                        localVideoSection
                    }
                }
                .padding(16)
            }
            .background(WatchTheme.oledBlack.ignoresSafeArea())
            .navigationTitle("Video • YT • TikTok")
            .sheet(isPresented: $showPhotoVideoPicker) {
                LocalVideoPicker { fileURL in
                    showPhotoVideoPicker = false
                    if let url = fileURL {
                        manager.castLocalVideoFile(url)
                    }
                }
            }
            .sheet(isPresented: $showTikTokBrowser) {
                TikTokSnifferSheet { pageURL, directVideoURL, title in
                    showTikTokBrowser = false
                    if let direct = directVideoURL, !direct.isEmpty, !direct.hasPrefix("blob:") {
                        manager.castDirectStream(
                            platform: .tiktok,
                            title: title.isEmpty ? "TikTok trực tiếp" : title,
                            author: "TikTok",
                            streamURL: direct,
                            isVertical: true
                        )
                    } else if let page = pageURL, !page.isEmpty {
                        manager.castVideoURL(page)
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .onChange(of: manager.activeVideoStream) { newStream in
            configureMirrorPlayer(for: newStream)
        }
        .onChange(of: manager.activeVideoIsPlaying) { playing in
            if playing { mirrorPlayer?.play() } else { mirrorPlayer?.pause() }
        }
    }

    // MARK: - Live Real-time Sync Banner

    private var realtimeSyncStatusBar: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill((manager.transportMode == .disconnected ? WatchTheme.watchOrange : WatchTheme.healthGreen).opacity(0.22))
                    .frame(width: 36, height: 36)
                Image(systemName: "bolt.horizontal.fill")
                    .foregroundColor(manager.transportMode == .disconnected ? WatchTheme.watchOrange : WatchTheme.healthGreen)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Đồng bộ thời gian thực")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)
                    if manager.realtimeRTTMs > 0 {
                        Text("\(manager.realtimeRTTMs) ms")
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(WatchTheme.healthGreen.opacity(0.2))
                            .foregroundColor(WatchTheme.healthGreen)
                            .clipShape(Capsule())
                    }
                }
                Text("Relay LAN: http://\(manager.videoRelayServer.localIPAddress):\(manager.videoRelayServer.port)")
                    .font(.caption2.monospaced())
                    .foregroundColor(.gray)
            }
            Spacer()
            Toggle("", isOn: $manager.isRealtimeSyncEnabled)
                .labelsHidden()
                .tint(WatchTheme.healthGreen)
        }
        .watchCard()
    }

    // MARK: - Active Synced Video Controller

    private func nowCastingCard(_ stream: VideoStreamPayload) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(stream.platform.rawValue, systemImage: stream.platform == .tiktok ? "music.note.tv.fill" : "play.tv.fill")
                    .font(.caption.weight(.bold))
                    .foregroundColor(stream.platform == .youtube ? WatchTheme.heartRed : WatchTheme.cyanRing)
                Spacer()
                Toggle("Xem song song", isOn: $syncMirrorOnPhone)
                    .font(.caption2)
                    .labelsHidden()
                Text("Song song")
                    .font(.caption2)
                    .foregroundColor(.gray)
            }

            if syncMirrorOnPhone, let player = mirrorPlayer {
                VideoPlayer(player: player)
                    .frame(height: stream.isVertical ? 240 : 185)
                    .cornerRadius(12)
            }

            Text(stream.title)
                .font(.subheadline.weight(.bold))
                .foregroundColor(.white)
                .lineLimit(2)

            Text("\(stream.author) • Đang đồng bộ lên Apple Watch")
                .font(.caption)
                .foregroundColor(.gray)

            HStack(spacing: 14) {
                Button(action: { manager.sendVideoControl(.previousItem) }) {
                    Image(systemName: "backward.end.fill").foregroundColor(.white)
                }
                Button(action: { manager.sendVideoControl(.seekBackward10) }) {
                    Image(systemName: "gobackward.10").foregroundColor(.white)
                }
                Spacer()
                Button(action: {
                    manager.sendVideoControl(manager.activeVideoIsPlaying ? .pause : .play)
                }) {
                    Image(systemName: manager.activeVideoIsPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 38))
                        .foregroundColor(WatchTheme.watchOrange)
                }
                Spacer()
                Button(action: { manager.sendVideoControl(.seekForward10) }) {
                    Image(systemName: "goforward.10").foregroundColor(.white)
                }
                Button(action: { manager.sendVideoControl(.nextItem) }) {
                    Image(systemName: "forward.end.fill").foregroundColor(.white)
                }
                Button(action: { manager.sendVideoControl(.stop) }) {
                    Image(systemName: "xmark.circle.fill").foregroundColor(WatchTheme.heartRed)
                }
            }
            .padding(.top, 2)
        }
        .watchCard()
    }

    // MARK: - Mode Picker

    private var sourceModePicker: some View {
        Picker("Nguồn video", selection: $selectedMode) {
            Text("YouTube").tag(0)
            Text("TikTok").tag(1)
            Text("Video iPhone").tag(2)
        }
        .pickerStyle(.segmented)
    }

    // MARK: - YouTube Hub

    private var youtubeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tìm kiếm hoặc dán link YouTube / Shorts")
                .font(.subheadline.weight(.bold))
                .foregroundColor(.white)

            HStack(spacing: 8) {
                TextField("Nhập từ khóa hoặc link youtube.com...", text: $linkOrQueryText)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(WatchTheme.cardElevated)
                    .cornerRadius(10)
                    .foregroundColor(.white)

                Button(action: handleYouTubeSubmit) {
                    Image(systemName: linkOrQueryText.contains("http") ? "play.fill" : "magnifyingglass")
                        .font(.headline)
                        .padding(10)
                        .background(WatchTheme.heartRed)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }
            }

            if manager.isExtractingVideo {
                HStack(spacing: 8) {
                    ProgressView().tint(WatchTheme.watchOrange)
                    Text(manager.videoStatusMessage)
                        .font(.caption)
                        .foregroundColor(.gray)
                }
            } else {
                Text(manager.videoStatusMessage)
                    .font(.caption)
                    .foregroundColor(.gray)
            }

            // Quick Vietnamese Trending Chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    quickChip("Nhạc trẻ remix 2026")
                    quickChip("Tin tức công nghệ")
                    quickChip("YouTube Shorts hài")
                    quickChip("Lofi chill học bài")
                }
            }

            ForEach(manager.youtubeSearchResults) { item in
                Button(action: { manager.castVideoURL(item.sourceURL) }) {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(WatchTheme.cardElevated)
                                .frame(width: 68, height: 46)
                            Image(systemName: "play.rectangle.fill")
                                .foregroundColor(WatchTheme.heartRed)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .font(.caption.weight(.bold))
                                .foregroundColor(.white)
                                .lineLimit(2)
                            Text("\(item.author) • \(item.durationText)")
                                .font(.caption2)
                                .foregroundColor(.gray)
                        }
                        Spacer()
                        Image(systemName: "applewatch.radiowaves.left.and.right")
                            .foregroundColor(WatchTheme.watchOrange)
                    }
                    .padding(10)
                    .background(WatchTheme.cardElevated.opacity(0.65))
                    .cornerRadius(12)
                }
                .buttonStyle(.plain)
            }
        }
        .watchCard()
    }

    private func quickChip(_ text: String) -> some View {
        Button(action: {
            linkOrQueryText = text
            manager.searchYouTube(query: text, forwardToWatch: true)
        }) {
            Text(text)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(WatchTheme.cardElevated)
                .foregroundColor(.white)
                .clipShape(Capsule())
        }
    }

    // MARK: - TikTok Hub

    private var tiktokSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Xem TikTok trên Apple Watch (Dọc 9:16)")
                .font(.subheadline.weight(.bold))
                .foregroundColor(.white)

            Text("Dán link TikTok (vt.tiktok.com / tiktok.com) hoặc mở trình duyệt TikTok ngay trong app để tự bắt luồng video không logo chiếu thẳng sang Watch.")
                .font(.caption)
                .foregroundColor(.gray)

            HStack(spacing: 8) {
                TextField("Dán link TikTok tại đây...", text: $linkOrQueryText)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(WatchTheme.cardElevated)
                    .cornerRadius(10)
                    .foregroundColor(.white)

                Button("Chiếu") {
                    manager.castVideoURL(linkOrQueryText)
                }
                .font(.caption.weight(.bold))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(WatchTheme.cyanRing)
                .foregroundColor(.black)
                .cornerRadius(10)
            }

            Button(action: { showTikTokBrowser = true }) {
                Label("Mở TikTok & Tự bắt video chiếu lên Watch", systemImage: "safari.fill")
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        LinearGradient(colors: [WatchTheme.cyanRing, WatchTheme.heartRed], startPoint: .leading, endPoint: .trailing)
                    )
                    .foregroundColor(.white)
                    .cornerRadius(12)
            }
        }
        .watchCard()
    }

    // MARK: - Local iPhone Video Hub

    private var localVideoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Phát video từ Thư viện ảnh iPhone (HTTP 206 LAN)")
                .font(.subheadline.weight(.bold))
                .foregroundColor(.white)

            Text("iPhone tự tạo máy chủ phát luồng cục bộ (cổng \(manager.videoRelayServer.port)) để Apple Watch xem video MP4/MOV sắc nét có âm thanh và tua mượt tức thì.")
                .font(.caption)
                .foregroundColor(.gray)

            Button(action: { showPhotoVideoPicker = true }) {
                Label("Chọn Video từ Thư viện ảnh iPhone", systemImage: "photo.on.rectangle.angled")
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(WatchTheme.watchOrange)
                    .foregroundColor(.black)
                    .cornerRadius(12)
            }

            HStack(spacing: 8) {
                TextField("Hoặc dán link MP4 / HLS (.m3u8)...", text: $linkOrQueryText)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(WatchTheme.cardElevated)
                    .cornerRadius(10)
                    .foregroundColor(.white)

                Button("Phát") {
                    manager.castVideoURL(linkOrQueryText)
                }
                .font(.caption.weight(.bold))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(WatchTheme.healthGreen)
                .foregroundColor(.black)
                .cornerRadius(10)
            }
        }
        .watchCard()
    }

    private func handleYouTubeSubmit() {
        let text = linkOrQueryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if text.lowercased().contains("http") || text.lowercased().contains("youtu") {
            manager.castVideoURL(text)
        } else {
            manager.searchYouTube(query: text, forwardToWatch: true)
        }
    }

    private func configureMirrorPlayer(for stream: VideoStreamPayload?) {
        mirrorPlayer?.pause()
        guard let stream = stream, let url = URL(string: stream.streamURL) else {
            mirrorPlayer = nil
            return
        }
        let player = AVPlayer(url: url)
        player.isMuted = true // Let Apple Watch play audio without echo by default
        mirrorPlayer = player
        if stream.autoPlay {
            player.play()
        }
    }
}

// MARK: - PHPicker Video Selector (iOS 15.8+)

private struct LocalVideoPicker: UIViewControllerRepresentable {
    let onPicked: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPicked: onPicked) }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var cfg = PHPickerConfiguration()
        cfg.filter = .videos
        cfg.selectionLimit = 1
        let picker = PHPickerViewController(configuration: cfg)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPicked: (URL?) -> Void
        init(onPicked: @escaping (URL?) -> Void) { self.onPicked = onPicked }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let provider = results.first?.itemProvider,
                  provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) else {
                onPicked(nil)
                return
            }
            provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, _ in
                guard let url = url else {
                    DispatchQueue.main.async { self.onPicked(nil) }
                    return
                }
                let dest = FileManager.default.temporaryDirectory
                    .appendingPathComponent("wb_cast_\(UUID().uuidString).\(url.pathExtension.isEmpty ? "mp4" : url.pathExtension)")
                try? FileManager.default.copyItem(at: url, to: dest)
                DispatchQueue.main.async { self.onPicked(dest) }
            }
        }
    }
}

// MARK: - In-App TikTok Browser with Automatic Video Stream Sniffer

private struct TikTokSnifferSheet: View {
    let onCastDetected: (_ pageURL: String?, _ directVideoURL: String?, _ title: String) -> Void
    @Environment(\.presentationMode) var presentationMode
    @State private var webViewRef = WebViewBox()
    @State private var detectedHint: String = "Đang tải TikTok..."

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                TikTokWebViewRepresentable(box: webViewRef, initialURL: URL(string: "https://m.tiktok.com/")!) { hint in
                    detectedHint = hint
                }
                HStack {
                    Text(detectedHint)
                        .font(.caption)
                        .foregroundColor(.gray)
                        .lineLimit(1)
                    Spacer()
                    Button(action: sniffAndCast) {
                        Label("Chiếu lên Watch", systemImage: "applewatch.radiowaves.left.and.right")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(WatchTheme.watchOrange)
                            .foregroundColor(.black)
                            .cornerRadius(10)
                    }
                }
                .padding(12)
                .background(WatchTheme.cardSurface)
            }
            .navigationTitle("TikTok → Apple Watch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Đóng") { presentationMode.wrappedValue.dismiss() }
                }
            }
        }
    }

    private func sniffAndCast() {
        guard let wv = webViewRef.webView else { return }
        let js = """
        (function(){
          var v = document.querySelector('video');
          var src = v ? (v.currentSrc || v.src || '') : '';
          return JSON.stringify({ page: window.location.href, src: src, title: document.title || '' });
        })();
        """
        wv.evaluateJavaScript(js) { result, _ in
            if let jsonStr = result as? String,
               let data = jsonStr.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
                onCastDetected(obj["page"], obj["src"], obj["title"] ?? "TikTok")
            } else {
                onCastDetected(wv.url?.absoluteString, nil, wv.title ?? "TikTok")
            }
        }
    }
}

private final class WebViewBox {
    weak var webView: WKWebView?
}

private struct TikTokWebViewRepresentable: UIViewRepresentable {
    let box: WebViewBox
    let initialURL: URL
    let onURLChanged: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onURLChanged: onURLChanged) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        wv.load(URLRequest(url: initialURL))
        box.webView = wv
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onURLChanged: (String) -> Void
        init(onURLChanged: @escaping (String) -> Void) { self.onURLChanged = onURLChanged }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onURLChanged(webView.url?.absoluteString ?? "TikTok sẵn sàng")
        }
    }
}
