import SwiftUI

/// Tab 2: "Bộ mặt" — Apple Watch Face Gallery & live complication customizer.
struct FaceGalleryView: View {
    @EnvironmentObject var manager: WatchBridgeManager
    @State private var draftConfig: WatchFaceConfig = .default
    @State private var syncedBanner: Bool = false

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 18) {
                    // Active Live Preview
                    VStack(spacing: 14) {
                        WatchFacePreviewRenderer(
                            config: draftConfig,
                            health: manager.healthSnapshot,
                            zaloUnreadCount: manager.recentNotifications.filter { $0.isZalo }.count,
                            size: CGSize(width: 158, height: 194)
                        )

                        VStack(spacing: 4) {
                            Text(draftConfig.style.displayName)
                                .font(.title3.weight(.bold))
                                .foregroundColor(.white)
                            Text(draftConfig.style.subtitle)
                                .font(.caption)
                                .foregroundColor(.gray)
                                .multilineTextAlignment(.center)
                        }

                        // Accent Color Picker
                        HStack(spacing: 12) {
                            ForEach(WatchFaceAccent.allCases) { accent in
                                Button(action: { draftConfig.accent = accent }) {
                                    Circle()
                                        .fill(accent.color)
                                        .frame(width: 28, height: 28)
                                        .overlay(
                                            Circle()
                                                .stroke(Color.white, lineWidth: draftConfig.accent == accent ? 2.5 : 0)
                                                .padding(-3)
                                        )
                                }
                            }
                        }

                        // Complication Pickers
                        VStack(spacing: 8) {
                            complicationRow(label: "Góc trên trái", selection: $draftConfig.topLeft)
                            complicationRow(label: "Góc trên phải", selection: $draftConfig.topRight)
                            complicationRow(label: "Góc dưới trái", selection: $draftConfig.bottomLeft)
                            complicationRow(label: "Góc dưới phải", selection: $draftConfig.bottomRight)
                        }

                        Button(action: applyDraftToWatch) {
                            HStack {
                                Image(systemName: syncedBanner ? "checkmark.circle.fill" : "applewatch.radiowaves.left.and.right")
                                Text(syncedBanner ? "Đã đẩy sang Apple Watch!" : "Đặt làm Mặt đồng hồ hiện tại")
                            }
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(syncedBanner ? WatchTheme.healthGreen : WatchTheme.watchOrange)
                            .foregroundColor(.black)
                            .cornerRadius(12)
                        }
                    }
                    .watchCard()

                    // Face Style Grid
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Bộ sưu tập mặt (watchOS 26.5)")
                            .font(.headline)
                            .foregroundColor(.white)

                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(WatchFaceStyle.allCases) { style in
                                let sample = WatchFaceConfig(
                                    style: style,
                                    accent: draftConfig.accent,
                                    topLeft: draftConfig.topLeft,
                                    topRight: draftConfig.topRight,
                                    bottomLeft: draftConfig.bottomLeft,
                                    bottomRight: draftConfig.bottomRight
                                )
                                Button(action: { draftConfig.style = style }) {
                                    VStack(spacing: 10) {
                                        WatchFacePreviewRenderer(
                                            config: sample,
                                            health: manager.healthSnapshot,
                                            zaloUnreadCount: 2,
                                            size: CGSize(width: 108, height: 132)
                                        )
                                        Text(style.displayName)
                                            .font(.caption.weight(.bold))
                                            .foregroundColor(.white)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .fill(WatchTheme.cardSurface)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                    .stroke(draftConfig.style == style ? WatchTheme.watchOrange : WatchTheme.hairline, lineWidth: draftConfig.style == style ? 2 : 1)
                                            )
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(WatchTheme.oledBlack.ignoresSafeArea())
            .navigationTitle("Bộ sưu tập mặt")
            .onAppear {
                draftConfig = manager.faceConfig
            }
        }
        .navigationViewStyle(.stack)
    }

    private func complicationRow(label: String, selection: Binding<WatchComplicationSlot>) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundColor(.gray)
            Spacer()
            Picker(label, selection: selection) {
                ForEach(WatchComplicationSlot.allCases) { slot in
                    Text(slot.rawValue).tag(slot)
                }
            }
            .pickerStyle(.menu)
            .accentColor(WatchTheme.watchOrange)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(WatchTheme.cardElevated)
        .cornerRadius(10)
    }

    private func applyDraftToWatch() {
        manager.applyWatchFace(draftConfig)
        withAnimation { syncedBanner = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation { syncedBanner = false }
        }
    }
}
