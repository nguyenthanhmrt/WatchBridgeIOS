import SwiftUI

@main
struct WatchBridgeApp: App {
    @StateObject private var manager = WatchBridgeManager()

    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(red: 0.06, green: 0.06, blue: 0.07, alpha: 0.96)
        UITabBar.appearance().standardAppearance = appearance
        if #available(iOS 15.0, *) {
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
    }

    var body: some Scene {
        WindowGroup {
            MainTabRootView()
                .environmentObject(manager)
                .preferredColorScheme(.dark)
                .accentColor(WatchTheme.watchOrange)
                .onOpenURL { url in
                    manager.handleIncomingURL(url)
                }
        }
    }
}

struct MainTabRootView: View {
    @EnvironmentObject var manager: WatchBridgeManager
    @State private var selectedTab: Int = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            MyWatchView()
                .tabItem {
                    Label("Đồng hồ", systemImage: "applewatch")
                }
                .tag(0)

            VideoWatchHubView()
                .tabItem {
                    Label("Video", systemImage: "play.rectangle.fill")
                }
                .tag(1)

            FaceGalleryView()
                .tabItem {
                    Label("Bộ mặt", systemImage: "square.grid.2x2.fill")
                }
                .tag(2)

            HealthDashboardView()
                .tabItem {
                    Label("Sức khỏe", systemImage: "heart.fill")
                }
                .tag(3)

            BridgeCenterView()
                .tabItem {
                    Label("Cầu nối", systemImage: "dot.radiowaves.left.and.right")
                }
                .tag(4)
        }
        .sheet(isPresented: $manager.isShowingCameraRemoteSheet) {
            CameraRemoteView()
                .environmentObject(manager)
        }
    }
}
