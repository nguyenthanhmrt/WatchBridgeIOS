import SwiftUI

struct WatchHealthScreen: View {
    @EnvironmentObject var client: WatchClientManager

    private var snap: HealthSnapshotPayload { client.healthSnapshot }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: "heart.fill")
                        .foregroundColor(.red)
                    Text("\(snap.heartRateBPM) BPM")
                        .font(.title3.weight(.bold).monospacedDigit())
                    Spacer()
                }
                .watchGlassCard()

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SpO2")
                            .font(.caption2)
                            .foregroundColor(.cyan)
                        Text("\(snap.spO2Percent)%")
                            .font(.headline.monospacedDigit())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .watchGlassCard()

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pin")
                            .font(.caption2)
                            .foregroundColor(.green)
                        Text("\(snap.watchBatteryPercent)%")
                            .font(.headline.monospacedDigit())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .watchGlassCard()
                }

                HStack {
                    Image(systemName: "figure.walk")
                        .foregroundColor(.orange)
                    Text("\(snap.stepsToday) bước")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                    Spacer()
                    Text("\(snap.activeCalories) kcal")
                        .font(.caption2)
                        .foregroundColor(.red)
                }
                .watchGlassCard()

                Button("Đo & Gửi về iPhone") {
                    client.healthSensor.refreshAllMetrics()
                }
                .font(.caption.weight(.bold))
                .tint(.green)
            }
            .padding(.horizontal, 4)
        }
    }
}
