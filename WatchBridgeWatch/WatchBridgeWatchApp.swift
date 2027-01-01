import SwiftUI

@main
struct WatchBridgeWatchApp: App {
    @StateObject private var client = WatchClientManager()

    var body: some Scene {
        WindowGroup {
            WatchRootContainer()
                .environmentObject(client)
        }
    }
}

/// Applies watchOS 26.5 Liquid Glass when built with Xcode 26+, falling back cleanly on earlier SDKs.
struct WatchGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 14

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(watchOS 26.0, *) {
            content
                .padding(8)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .padding(8)
            .background(Color.white.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

extension View {
    func watchGlassCard(cornerRadius: CGFloat = 14) -> some View {
        modifier(WatchGlassCardModifier(cornerRadius: cornerRadius))
    }
}

struct WatchRootContainer: View {
    @EnvironmentObject var client: WatchClientManager
    @State private var pageIndex: Int = 0

    var body: some View {
        ZStack {
            TabView(selection: $pageIndex) {
                WatchFaceScreen()
                    .tag(0)
                WatchNotificationsScreen()
                    .tag(1)
                WatchVideoScreen()
                    .tag(2)
                WatchHealthScreen()
                    .tag(3)
                WatchControlsScreen()
                    .tag(4)
                WatchSettingsScreen()
                    .tag(5)
            }
            .tabViewStyle(.page)
            .onChange(of: client.activeVideoStream) { newVideo in
                if newVideo != nil {
                    pageIndex = 2
                }
            }

            // Full-screen Watch Flashlight Overlay
            if client.quickToggles.flashlightOn {
                Color.white
                    .ignoresSafeArea()
                    .overlay(
                        VStack {
                            Spacer()
                            Button("Tắt đèn pin") {
                                client.quickToggles.flashlightOn = false
                                client.pushQuickToggles()
                            }
                            .tint(.black)
                            .padding(.bottom, 12)
                        }
                    )
            }

            // Live Zalo / Notification Toast Banner
            if let banner = client.latestBannerNotification {
                VStack {
                    Button(action: {
                        client.latestBannerNotification = nil
                        pageIndex = 1
                    }) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(banner.isZalo ? Color(red: 0.0, green: 0.41, blue: 1.0) : Color.orange)
                                    .frame(width: 8, height: 8)
                                Text("\(banner.appName) • \(banner.title)")
                                    .font(.caption2.weight(.bold))
                                    .lineLimit(1)
                            }
                            Text(banner.body)
                                .font(.caption2)
                                .lineLimit(2)
                                .foregroundColor(.white.opacity(0.9))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(Color.black.opacity(0.92))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(banner.isZalo ? Color(red: 0.0, green: 0.41, blue: 1.0) : Color.orange, lineWidth: 1.5)
                        )
                        .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                .padding(4)
                .transition(.move(edge: .top))
            }

            // Incoming Call Full-Screen Overlay
            if let call = client.activeCall {
                WatchIncomingCallOverlay(call: call)
            }
        }
    }
}
