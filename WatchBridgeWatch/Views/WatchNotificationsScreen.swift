import SwiftUI

/// Notification inbox on Apple Watch with dedicated Zalo styling & one-tap Quick Reply back to iOS 15.8.
struct WatchNotificationsScreen: View {
    @EnvironmentObject var client: WatchClientManager
    @State private var selectedNotification: BridgeNotificationPayload?

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 8) {
                    if client.notifications.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "bell.badge")
                                .font(.title2)
                                .foregroundColor(.orange)
                            Text("Chưa có thông báo")
                                .font(.footnote.weight(.semibold))
                            Text("Tin nhắn Zalo & App từ iPhone iOS 15.8 sẽ hiện tại đây.")
                                .font(.caption2)
                                .foregroundColor(.gray)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 24)
                    } else {
                        ForEach(client.notifications) { item in
                            Button(action: { selectedNotification = item }) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(item.appName)
                                            .font(.caption2.weight(.bold))
                                            .foregroundColor(item.isZalo ? Color(red: 0.0, green: 0.41, blue: 1.0) : .orange)
                                        Spacer()
                                        Text(Date(timeIntervalSince1970: item.timestamp), style: .time)
                                            .font(.system(size: 9))
                                            .foregroundColor(.gray)
                                    }
                                    Text(item.title)
                                        .font(.footnote.weight(.bold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text(item.body)
                                        .font(.caption2)
                                        .foregroundColor(.white.opacity(0.85))
                                        .lineLimit(3)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .watchGlassCard(cornerRadius: 12)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
            .navigationTitle("Thông báo")
            .sheet(item: $selectedNotification) { notif in
                WatchQuickReplySheet(notification: notif) {
                    selectedNotification = nil
                }
                .environmentObject(client)
            }
        }
    }
}

private struct WatchQuickReplySheet: View {
    @EnvironmentObject var client: WatchClientManager
    let notification: BridgeNotificationPayload
    let onDismiss: () -> Void
    @State private var customText: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(notification.appName)
                        .font(.caption.weight(.bold))
                        .foregroundColor(notification.isZalo ? Color(red: 0.0, green: 0.41, blue: 1.0) : .orange)
                    Spacer()
                }
                Text(notification.title)
                    .font(.headline)
                Text(notification.body)
                    .font(.footnote)
                    .foregroundColor(.white.opacity(0.9))

                Divider()

                Text("Trả lời nhanh")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.gray)

                TextField("Nói / Viết trả lời...", text: $customText)
                    .onSubmit {
                        let trimmed = customText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        client.sendQuickReply(for: notification, text: trimmed)
                        onDismiss()
                    }

                ForEach(client.quickReplies, id: \.self) { reply in
                    Button(action: {
                        client.sendQuickReply(for: notification, text: reply)
                        onDismiss()
                    }) {
                        Text(reply)
                            .font(.caption2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .tint(notification.isZalo ? Color(red: 0.0, green: 0.41, blue: 1.0) : .orange)
                }
            }
            .padding(6)
        }
    }
}

struct WatchIncomingCallOverlay: View {
    @EnvironmentObject var client: WatchClientManager
    let call: IncomingCallPayload

    var body: some View {
        ZStack {
            Color.black.opacity(0.96).ignoresSafeArea()
            VStack(spacing: 10) {
                Text(call.sourceApp)
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.green)

                Text(call.callerName)
                    .font(.headline)
                    .multilineTextAlignment(.center)

                if !call.callerHandle.isEmpty {
                    Text(call.callerHandle)
                        .font(.caption2)
                        .foregroundColor(.gray)
                }

                HStack(spacing: 18) {
                    Button(action: { client.sendCallAction(.decline) }) {
                        Image(systemName: "phone.down.fill")
                            .font(.title3)
                            .frame(width: 48, height: 48)
                            .background(Color.red)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button(action: { client.sendCallAction(.accept) }) {
                        Image(systemName: "phone.fill")
                            .font(.title3)
                            .frame(width: 48, height: 48)
                            .background(Color.green)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }

                Button("Bận, gọi lại sau") {
                    client.sendCallAction(.busyReply, busyMessage: "Đang bận, lát mình gọi lại nhé!")
                }
                .font(.caption2)
                .tint(.orange)
            }
            .padding()
        }
    }
}
