import SwiftUI

/// Tab 3: "Sức khỏe" — Activity Rings, live Heart Rate graph, SpO2, Steps, Battery & Apple HealthKit sync.
struct HealthDashboardView: View {
    @EnvironmentObject var manager: WatchBridgeManager

    private var snap: HealthSnapshotPayload { manager.healthSnapshot }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    activityRingsCard
                    heartRateChartCard
                    metricsGrid
                    healthKitSyncCard
                }
                .padding(16)
            }
            .background(WatchTheme.oledBlack.ignoresSafeArea())
            .navigationTitle("Sức khỏe & Pin")
        }
        .navigationViewStyle(.stack)
    }

    private var activityRingsCard: some View {
        HStack(spacing: 20) {
            ActivityRingsCanvas(
                moveProgress: min(1.0, Double(snap.activeCalories) / 500.0),
                exerciseProgress: min(1.0, Double(snap.exerciseMinutes) / 30.0),
                standProgress: min(1.0, Double(snap.standHours) / 12.0)
            )
            .frame(width: 118, height: 118)

            VStack(alignment: .leading, spacing: 10) {
                ringStatRow(title: "Di chuyển", value: "\(snap.activeCalories)/500 KCAL", color: WatchTheme.heartRed)
                ringStatRow(title: "Thể dục", value: "\(snap.exerciseMinutes)/30 PHÚT", color: WatchTheme.healthGreen)
                ringStatRow(title: "Đứng", value: "\(snap.standHours)/12 GIỜ", color: WatchTheme.cyanRing)
            }
            Spacer()
        }
        .watchCard()
    }

    private func ringStatRow(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption)
                .foregroundColor(.gray)
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundColor(color)
        }
    }

    private var heartRateChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Nhịp tim trực tiếp", systemImage: "heart.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(WatchTheme.heartRed)
                Spacer()
                Text("\(snap.heartRateBPM) BPM")
                    .font(.title2.weight(.heavy).monospacedDigit())
                    .foregroundColor(.white)
            }

            HeartRateSparkline(values: manager.heartRateHistory)
                .frame(height: 86)

            HStack {
                Text("Thấp nhất: \(manager.heartRateHistory.min() ?? 62) BPM")
                Spacer()
                Text("Cao nhất: \(manager.heartRateHistory.max() ?? 92) BPM")
            }
            .font(.caption2)
            .foregroundColor(.gray)
        }
        .watchCard()
    }

    private var metricsGrid: some View {
        HStack(spacing: 12) {
            metricBox(
                icon: "lungs.fill",
                color: WatchTheme.cyanRing,
                title: "Oxy máu SpO2",
                value: "\(snap.spO2Percent)%",
                subtitle: "Bình thường"
            )
            metricBox(
                icon: "figure.walk",
                color: WatchTheme.watchOrange,
                title: "Bước chân",
                value: "\(snap.stepsToday)",
                subtitle: "Hôm nay"
            )
            metricBox(
                icon: snap.isCharging ? "battery.100.bolt" : "battery.75",
                color: WatchTheme.healthGreen,
                title: "Pin Watch",
                value: "\(snap.watchBatteryPercent)%",
                subtitle: snap.isCharging ? "Đang sạc" : "Ổn định"
            )
        }
    }

    private func metricBox(icon: String, color: Color, title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundColor(color)
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundColor(.white)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.85))
            Text(subtitle)
                .font(.caption2)
                .foregroundColor(.gray)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .watchCard(cornerRadius: 16)
    }

    private var healthKitSyncCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "heart.text.square.fill")
                    .font(.title2)
                    .foregroundColor(WatchTheme.heartRed)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple HealthKit (iOS 15.8)")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(.white)
                    Text(manager.healthService.statusMessage)
                        .font(.caption)
                        .foregroundColor(.gray)
                }
                Spacer()
            }

            HStack(spacing: 10) {
                Button(action: { manager.healthService.requestAuthorization() }) {
                    Text(manager.healthService.isAuthorized ? "Đã cấp quyền Health" : "Kết nối Apple Health")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(manager.healthService.isAuthorized ? WatchTheme.healthGreen.opacity(0.22) : WatchTheme.heartRed)
                        .foregroundColor(manager.healthService.isAuthorized ? WatchTheme.healthGreen : .white)
                        .cornerRadius(10)
                }

                Button(action: { manager.healthService.syncSnapshot(snap) }) {
                    Text("Đồng bộ ngay")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(WatchTheme.cardElevated)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }
            }
        }
        .watchCard()
    }
}

private struct ActivityRingsCanvas: View {
    let moveProgress: Double
    let exerciseProgress: Double
    let standProgress: Double

    var body: some View {
        ZStack {
            ringLayer(progress: moveProgress, color: WatchTheme.heartRed, inset: 0)
            ringLayer(progress: exerciseProgress, color: WatchTheme.healthGreen, inset: 15)
            ringLayer(progress: standProgress, color: WatchTheme.cyanRing, inset: 30)
        }
    }

    private func ringLayer(progress: Double, color: Color, inset: CGFloat) -> some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.22), lineWidth: 11)
            Circle()
                .trim(from: 0, to: CGFloat(max(0.05, min(1.0, progress))))
                .stroke(color, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(inset)
    }
}

private struct HeartRateSparkline: View {
    let values: [Int]

    var body: some View {
        GeometryReader { geo in
            let minV = Double(max(45, (values.min() ?? 60) - 8))
            let maxV = Double(min(180, (values.max() ?? 100) + 8))
            let range = max(10.0, maxV - minV)

            Path { path in
                guard values.count >= 2 else { return }
                let stepX = geo.size.width / CGFloat(values.count - 1)
                for (index, val) in values.enumerated() {
                    let x = CGFloat(index) * stepX
                    let norm = (Double(val) - minV) / range
                    let y = geo.size.height * (1.0 - CGFloat(norm))
                    if index == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(
                LinearGradient(colors: [WatchTheme.heartRed, WatchTheme.watchOrange], startPoint: .leading, endPoint: .trailing),
                style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
            )
        }
    }
}
