import SwiftUI

/// Tab 4: "Cầu nối" — Dual BLE/Wi-Fi pairing PIN, BulletinBoard Tweak / TrollStore diagnostics & live logs.
struct BridgeCenterView: View {
    @EnvironmentObject var manager: WatchBridgeManager
    @State private var copiedShortcut = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    pairingPinCard
                    transportStatusCard
                    tweakAndTrollStoreCard
                    liveLogsCard
                }
                .padding(16)
            }
            .background(WatchTheme.oledBlack.ignoresSafeArea())
            .navigationTitle("Cầu nối iOS 15.8")
        }
        .navigationViewStyle(.stack)
    }

    private var pairingPinCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mã ghép đôi bảo mật (HMAC-SHA256)")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)
                    Text("Nhập mã này trên app WatchBridge ở Apple Watch (watchOS 26.5)")
                        .font(.caption)
                        .foregroundColor(.gray)
                }
                Spacer()
                Button(action: { manager.regeneratePairingPin() }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.headline)
                        .foregroundColor(WatchTheme.watchOrange)
                }
            }

            HStack {
                Spacer()
                Text(manager.pairingPin.map(String.init).joined(separator: "  "))
                    .font(.system(size: 32, weight: .heavy, design: .monospaced))
                    .foregroundColor(WatchTheme.watchOrange)
                Spacer()
            }
            .padding(.vertical, 12)
            .background(WatchTheme.cardElevated)
            .cornerRadius(12)
        }
        .watchCard()
    }

    private var transportStatusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Trạng thái kênh truyền (Không cần NanoRegistry)")
                .font(.subheadline.weight(.bold))
                .foregroundColor(.white)

            statusRow(
                icon: "antenna.radiowaves.left.and.right",
                color: WatchTheme.zaloBlue,
                title: "CoreBluetooth BLE GATT",
                status: manager.bleEngine.subscribedCentralCount > 0
                    ? "Đã kết nối (MTU \(manager.bleEngine.negotiatedMTU)B)"
                    : (manager.bleEngine.isAdvertising ? "Đang phát sóng BLE..." : "Chờ Bluetooth")
            )

            Divider().background(WatchTheme.hairline)

            statusRow(
                icon: "wifi",
                color: WatchTheme.healthGreen,
                title: "Wi-Fi LAN Bonjour (_watchbridge._tcp)",
                status: manager.lanServer.connectedPeerCount > 0
                    ? "Đang đồng bộ tốc độ cao"
                    : (manager.lanServer.isListening ? "Đang chờ cổng \(manager.lanServer.listeningPort)" : "Đang khởi tạo")
            )

            Divider().background(WatchTheme.hairline)

            statusRow(
                icon: "bolt.shield.fill",
                color: WatchTheme.watchOrange,
                title: "BulletinBoard Tweak (Zalo / Call / Media)",
                status: manager.bulletinBridge.isTweakConnected
                    ? "Đã móc SpringBoard (127.0.0.1:49265)"
                    : (manager.bulletinBridge.isTrollStoreSandboxFree ? "TrollStore No-Sandbox (Chưa bật Tweak)" : "Chế độ Sideload chuẩn")
            )
        }
        .watchCard()
    }

    private func statusRow(icon: String, color: Color, title: String, status: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundColor(color)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                Text(status)
                    .font(.caption)
                    .foregroundColor(.gray)
            }
            Spacer()
        }
    }

    private var tweakAndTrollStoreCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Cài đặt cầu nối sâu cho iOS 15.8")
                .font(.subheadline.weight(.bold))
                .foregroundColor(.white)

            Text("• Không cần cài app lên Watch (Khuyên dùng): Tải miễn phí µBrowser ngay trên App Store của Apple Watch → nhập \(manager.videoRelayServer.webWatchWiFiURL) (khi chung Wi-Fi) hoặc \(manager.videoRelayServer.webWatchHotspotURL) (khi bật Điểm phát sóng iPhone) rồi lưu Bookmark.\n• Có Jailbreak (Dopamine / palera1n): Cài gói `com.watchbridge.bulletin_1.0.0_iphoneos-arm64.deb` qua Sileo để tự động bắt 100% thông báo Zalo, cuộc gọi, MediaRemote và Trả lời nhanh từ Watch.")
                .font(.caption)
                .foregroundColor(.white.opacity(0.82))
                .fixedSize(horizontal: false, vertical: true)

            Toggle("Yêu cầu nhập mã PIN trên Web Watch", isOn: $manager.requireWebWatchPin)
                .font(.caption)
                .tint(WatchTheme.watchOrange)

            Button(action: {
                UIPasteboard.general.string = "watchbridge://notify?app=zalo&title=Zalo&body=Tin+nhắn+mới"
                copiedShortcut = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copiedShortcut = false }
            }) {
                Label(copiedShortcut ? "Đã sao chép URL Scheme!" : "Sao chép URL Scheme cho Shortcuts", systemImage: "doc.on.doc")
                    .font(.caption.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(WatchTheme.cardElevated)
                    .foregroundColor(WatchTheme.watchOrange)
                    .cornerRadius(10)
            }
        }
        .watchCard()
    }

    private var liveLogsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Nhật ký gói tin thời gian thực")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.white)
                Spacer()
                Text("\(manager.logs.count) mục")
                    .font(.caption2)
                    .foregroundColor(.gray)
            }

            ForEach(manager.logs.prefix(20)) { entry in
                HStack(alignment: .top, spacing: 8) {
                    Text(entry.timestamp, style: .time)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.gray)
                    Text(entry.message)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(entry.isImportant ? WatchTheme.watchOrange : .white.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .watchCard()
    }
}
