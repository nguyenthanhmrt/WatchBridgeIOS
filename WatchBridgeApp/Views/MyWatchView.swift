import SwiftUI

/// Tab 1: "Đồng hồ của tôi" — Apple Watch companion-style dashboard tailored for iOS 15.8 <-> watchOS 26.5.
struct MyWatchView: View {
    @EnvironmentObject var manager: WatchBridgeManager

    private var zaloCount: Int {
        manager.recentNotifications.filter { $0.isZalo }.count
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    watchHeroCard
                    webWatchQuickConnectCard
                    quickControlsGrid
                    zaloSpotlightCard
                    mediaRemoteCard
                    watchSettingsMenu
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(WatchTheme.oledBlack.ignoresSafeArea())
            .navigationTitle("Đồng hồ của tôi")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { manager.pingAppleWatch() }) {
                        Image(systemName: "bell.and.waveform.fill")
                            .foregroundColor(WatchTheme.watchOrange)
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var watchHeroCard: some View {
        HStack(spacing: 16) {
            WatchFacePreviewRenderer(
                config: manager.faceConfig,
                health: manager.healthSnapshot,
                zaloUnreadCount: zaloCount,
                size: CGSize(width: 112, height: 138)
            )

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(manager.transportMode == .disconnected ? WatchTheme.watchOrange : WatchTheme.healthGreen)
                        .frame(width: 8, height: 8)
                    Text(manager.transportMode == .disconnected
                         ? manager.transportMode.rawValue
                         : "LIVE • \(manager.realtimeRTTMs > 0 ? "\(manager.realtimeRTTMs)ms" : manager.transportMode.rawValue)")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(manager.transportMode == .disconnected ? WatchTheme.watchOrange : WatchTheme.healthGreen)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.08))
                .clipShape(Capsule())

                Text(manager.pairedWatchName)
                    .font(.headline.weight(.bold))
                    .foregroundColor(.white)
                    .lineLimit(2)

                Text("watchOS \(manager.watchOSVersion) • Cầu nối iOS 15.8")
                    .font(.caption)
                    .foregroundColor(.gray)

                HStack(spacing: 12) {
                    Label("\(manager.healthSnapshot.watchBatteryPercent)%", systemImage: manager.healthSnapshot.isCharging ? "battery.100.bolt" : "battery.75")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(WatchTheme.healthGreen)

                    Label("\(manager.healthSnapshot.heartRateBPM) BPM", systemImage: "heart.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(WatchTheme.heartRed)
                }

                Text("PIN ghép đôi: \(manager.pairingPin)")
                    .font(.caption2.monospaced())
                    .foregroundColor(.white.opacity(0.65))
            }
            Spacer(minLength: 0)
        }
        .watchCard()
    }

    private var webWatchQuickConnectCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "safari.fill")
                    .foregroundColor(WatchTheme.cyanRing)
                Text("Mở trên Apple Watch (Không cần cài app Watch)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.white)
                Spacer()
                if manager.videoRelayServer.isWebWatchActive {
                    Text("ĐANG NỐI")
                        .font(.system(size: 9, weight: .black))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(WatchTheme.healthGreen.opacity(0.22))
                        .foregroundColor(WatchTheme.healthGreen)
                        .clipShape(Capsule())
                }
            }

            Text("Wi-Fi nhà: \(manager.videoRelayServer.webWatchWiFiURL)\nHotspot iPhone: \(manager.videoRelayServer.webWatchHotspotURL)")
                .font(.caption2.monospaced())
                .foregroundColor(WatchTheme.watchOrange)

            HStack(spacing: 8) {
                Button(action: {
                    UIPasteboard.general.string = manager.videoRelayServer.webWatchWiFiURL
                    manager.appendLog("Đã sao chép link Web Watch (Wi-Fi)", important: true)
                }) {
                    Label("Chép link Wi-Fi", systemImage: "doc.on.doc")
                        .font(.caption2.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(WatchTheme.cardElevated)
                        .foregroundColor(.white)
                        .cornerRadius(8)
                }

                Button(action: {
                    UIPasteboard.general.string = manager.videoRelayServer.webWatchHotspotURL
                    manager.appendLog("Đã sao chép link Web Watch (Hotspot 172.20.10.1)", important: true)
                }) {
                    Label("Chép Hotspot", systemImage: "personalhotspot")
                        .font(.caption2.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(WatchTheme.cyanRing.opacity(0.2))
                        .foregroundColor(WatchTheme.cyanRing)
                        .cornerRadius(8)
                }
            }
        }
        .watchCard()
    }

    private var quickControlsGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Điều khiển nhanh Watch")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.gray)
                .padding(.leading, 4)

            HStack(spacing: 10) {
                quickActionCircle(
                    title: "Tìm Watch",
                    icon: "iphone.radiowaves.left.and.right",
                    active: false,
                    tint: WatchTheme.watchOrange
                ) {
                    manager.pingAppleWatch()
                }

                quickActionCircle(
                    title: "DND",
                    icon: "moon.fill",
                    active: manager.quickToggles.doNotDisturb,
                    tint: WatchTheme.dndPurple
                ) {
                    var next = manager.quickToggles
                    next.doNotDisturb.toggle()
                    manager.updateQuickToggles(next)
                }

                quickActionCircle(
                    title: "Rạp hát",
                    icon: "theatermasks.fill",
                    active: manager.quickToggles.theaterMode,
                    tint: WatchTheme.watchOrange
                ) {
                    var next = manager.quickToggles
                    next.theaterMode.toggle()
                    manager.updateQuickToggles(next)
                }

                quickActionCircle(
                    title: "Đèn pin",
                    icon: "flashlight.on.fill",
                    active: manager.quickToggles.flashlightOn,
                    tint: .white
                ) {
                    var next = manager.quickToggles
                    next.flashlightOn.toggle()
                    manager.updateQuickToggles(next)
                }

                quickActionCircle(
                    title: "Camera",
                    icon: "camera.fill",
                    active: manager.isShowingCameraRemoteSheet,
                    tint: WatchTheme.healthGreen
                ) {
                    manager.isShowingCameraRemoteSheet = true
                    manager.cameraController.startSession()
                }
            }
        }
        .watchCard()
    }

    private func quickActionCircle(
        title: String,
        icon: String,
        active: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(active ? tint : WatchTheme.cardElevated)
                        .frame(width: 48, height: 48)
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(active ? (tint == .white ? .black : .white) : tint)
                }
                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private var zaloSpotlightCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(WatchTheme.zaloBlue)
                        .frame(width: 38, height: 38)
                    Text("Zalo")
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Cầu nối Thông báo Zalo & Hệ thống")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)
                    Text(manager.bulletinBridge.isTweakConnected
                         ? "BulletinBoard Tweak: Đang móc trực tiếp SpringBoard"
                         : "Chế độ TrollStore / URL Shortcut (Sẵn sàng cài .deb Tweak)")
                        .font(.caption)
                        .foregroundColor(manager.bulletinBridge.isTweakConnected ? WatchTheme.healthGreen : .gray)
                }
                Spacer()
                Toggle("", isOn: $manager.zaloPriorityEnabled)
                    .labelsHidden()
                    .tint(WatchTheme.zaloBlue)
            }

            if let latest = manager.recentNotifications.first {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(latest.appName) • \(latest.title)")
                            .font(.caption.weight(.bold))
                            .foregroundColor(latest.isZalo ? WatchTheme.zaloBlue : WatchTheme.watchOrange)
                        Spacer()
                        Text(Date(timeIntervalSince1970: latest.timestamp), style: .time)
                            .font(.caption2)
                            .foregroundColor(.gray)
                    }
                    Text(latest.body)
                        .font(.footnote)
                        .foregroundColor(.white.opacity(0.9))
                        .lineLimit(2)
                }
                .padding(10)
                .background(Color.white.opacity(0.06))
                .cornerRadius(12)
            }

            HStack(spacing: 10) {
                Button(action: { manager.sendTestZaloNotification() }) {
                    Label("Thử tin Zalo", systemImage: "paperplane.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(WatchTheme.zaloBlue)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }

                Button(action: { manager.sendTestIncomingCall() }) {
                    Label("Thử cuộc gọi", systemImage: "phone.arrow.down.left")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(WatchTheme.healthGreen.opacity(0.22))
                        .foregroundColor(WatchTheme.healthGreen)
                        .cornerRadius(10)
                }
            }
        }
        .watchCard()
    }

    private var mediaRemoteCard: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: [WatchTheme.heartRed, WatchTheme.watchOrange], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 48, height: 48)
                Image(systemName: "music.note")
                    .font(.title3.weight(.bold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(manager.mediaState.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text("\(manager.mediaState.artist) • \(manager.mediaState.sourceApp)")
                    .font(.caption)
                    .foregroundColor(.gray)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 14) {
                Button(action: { manager.sendMediaCommand(.previousTrack) }) {
                    Image(systemName: "backward.fill").foregroundColor(.white)
                }
                Button(action: { manager.sendMediaCommand(.playPause) }) {
                    Image(systemName: manager.mediaState.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .foregroundColor(WatchTheme.watchOrange)
                }
                Button(action: { manager.sendMediaCommand(.nextTrack) }) {
                    Image(systemName: "forward.fill").foregroundColor(.white)
                }
            }
        }
        .watchCard()
    }

    private var watchSettingsMenu: some View {
        VStack(spacing: 0) {
            NavigationLink(destination: NotificationSettingsView()) {
                menuRow(icon: "bell.badge.fill", color: WatchTheme.heartRed, title: "Thông báo & Ưu tiên Zalo", detail: "\(manager.appRules.filter { $0.enabled }.count) app đang bật")
            }

            Divider().background(WatchTheme.hairline).padding(.leading, 54)

            Button(action: {
                manager.isShowingCameraRemoteSheet = true
                manager.cameraController.startSession()
            }) {
                menuRow(icon: "camera.viewfinder", color: WatchTheme.healthGreen, title: "Camera từ xa (Remote Shutter)", detail: "Xem trước trực tiếp trên Watch")
            }

            Divider().background(WatchTheme.hairline).padding(.leading, 54)

            Button(action: {
                var next = manager.quickToggles
                next.silentMode.toggle()
                manager.updateQuickToggles(next)
            }) {
                menuRow(icon: "bell.slash.fill", color: WatchTheme.watchOrange, title: "Chế độ Im lặng trên Watch", detail: manager.quickToggles.silentMode ? "Đang bật" : "Đang tắt")
            }

            Divider().background(WatchTheme.hairline).padding(.leading, 54)

            Button(action: {
                var next = manager.quickToggles
                next.waterLock.toggle()
                manager.updateQuickToggles(next)
            }) {
                menuRow(icon: "drop.fill", color: WatchTheme.cyanRing, title: "Khóa nước (Water Lock)", detail: manager.quickToggles.waterLock ? "Đang khóa" : "Tắt")
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(WatchTheme.cardSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(WatchTheme.hairline, lineWidth: 1)
                )
        )
    }

    private func menuRow(icon: String, color: Color, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color)
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.gray)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundColor(.gray)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}
