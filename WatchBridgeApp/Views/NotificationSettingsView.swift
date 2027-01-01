import SwiftUI

/// Deep notification & Zalo forwarding configuration screen.
struct NotificationSettingsView: View {
    @EnvironmentObject var manager: WatchBridgeManager
    @State private var newReplyText: String = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Zalo Priority Card
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .foregroundColor(WatchTheme.zaloBlue)
                        Text("Tối ưu riêng cho Zalo (Việt Nam)")
                            .font(.headline)
                            .foregroundColor(.white)
                    }

                    Toggle("Ưu tiên đẩy thông báo Zalo (vn.com.vng.zingalo)", isOn: $manager.zaloPriorityEnabled)
                        .tint(WatchTheme.zaloBlue)

                    Toggle("Báo rung & hiện tên người gọi Zalo Call", isOn: $manager.zaloCallBridgeEnabled)
                        .tint(WatchTheme.zaloBlue)

                    Button(action: { manager.sendTestZaloNotification() }) {
                        Label("Gửi thử thông báo Zalo sang Watch ngay", systemImage: "paperplane.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(WatchTheme.zaloBlue)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                    }
                }
                .watchCard()

                // Per-App Rules
                VStack(alignment: .leading, spacing: 12) {
                    Text("Ứng dụng được phép chuyển sang Watch")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.gray)

                    ForEach($manager.appRules) { $rule in
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(WatchTheme.color(fromHex: rule.tintHex))
                                    .frame(width: 32, height: 32)
                                Image(systemName: rule.symbolName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.white)
                                Text(rule.id)
                                    .font(.caption2.monospaced())
                                    .foregroundColor(.gray)
                            }
                            Spacer()
                            Toggle("", isOn: $rule.enabled)
                                .labelsHidden()
                                .tint(WatchTheme.watchOrange)
                        }
                        if rule.id != manager.appRules.last?.id {
                            Divider().background(WatchTheme.hairline)
                        }
                    }
                }
                .watchCard()

                // Quick Replies Editor
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Mẫu trả lời nhanh (Zalo / SMS)")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.white)
                        Spacer()
                        Button("Đồng bộ Watch") {
                            manager.syncQuickRepliesToWatch()
                        }
                        .font(.caption.weight(.bold))
                        .foregroundColor(WatchTheme.watchOrange)
                    }

                    HStack(spacing: 8) {
                        TextField("Thêm câu trả lời nhanh...", text: $newReplyText)
                            .textFieldStyle(.plain)
                            .padding(10)
                            .background(WatchTheme.cardElevated)
                            .cornerRadius(10)
                            .foregroundColor(.white)

                        Button(action: addQuickReply) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title2)
                                .foregroundColor(WatchTheme.healthGreen)
                        }
                    }

                    ForEach(Array(manager.quickReplies.enumerated()), id: \.offset) { index, reply in
                        HStack {
                            Text(reply)
                                .font(.subheadline)
                                .foregroundColor(.white)
                            Spacer()
                            Button(action: {
                                manager.quickReplies.remove(at: index)
                                manager.syncQuickRepliesToWatch()
                            }) {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundColor(WatchTheme.heartRed)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .watchCard()

                // Recent Forwarded History
                if !manager.recentNotifications.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Lịch sử thông báo vừa đẩy")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.gray)

                        ForEach(manager.recentNotifications.prefix(12)) { item in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(item.appName)
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(item.isZalo ? WatchTheme.zaloBlue : WatchTheme.watchOrange)
                                    Text("• \(item.title)")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.white)
                                    Spacer()
                                    Text(Date(timeIntervalSince1970: item.timestamp), style: .time)
                                        .font(.caption2)
                                        .foregroundColor(.gray)
                                }
                                Text(item.body)
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.8))
                            }
                            .padding(10)
                            .background(WatchTheme.cardElevated)
                            .cornerRadius(10)
                        }
                    }
                    .watchCard()
                }
            }
            .padding(16)
        }
        .background(WatchTheme.oledBlack.ignoresSafeArea())
        .navigationTitle("Thông báo & Zalo")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func addQuickReply() {
        let trimmed = newReplyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        manager.quickReplies.insert(trimmed, at: 0)
        newReplyText = ""
        manager.syncQuickRepliesToWatch()
    }
}
