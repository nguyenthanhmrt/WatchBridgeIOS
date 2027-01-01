import SwiftUI

/// Live watch face screen on Apple Watch (watchOS 26.5) synchronized from iPhone iOS 15.8.
struct WatchFaceScreen: View {
    @EnvironmentObject var client: WatchClientManager

    private var config: WatchFaceConfig { client.faceConfig }
    private var snap: HealthSnapshotPayload { client.healthSnapshot }
    private var zaloCount: Int { client.notifications.filter { $0.isZalo }.count }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let now = context.date.addingTimeInterval(Double(client.clockOffsetMs) / 1000.0)
            ZStack {
                Color.black.ignoresSafeArea()

                if config.style == .liquidGlass {
                    RadialGradient(
                        colors: [config.accent.color.opacity(0.45), .black],
                        center: .top,
                        startRadius: 8,
                        endRadius: 150
                    )
                    .ignoresSafeArea()
                }

                VStack(spacing: 6) {
                    HStack {
                        complicationBadge(config.topLeft, date: now)
                        Spacer()
                        HStack(spacing: 3) {
                            Circle()
                                .fill(client.transportMode == .disconnected ? Color.orange : Color.green)
                                .frame(width: 6, height: 6)
                            if client.isRealtimeLive {
                                Text("LIVE")
                                    .font(.system(size: 8, weight: .black, design: .monospaced))
                                    .foregroundColor(.green)
                            }
                        }
                        Spacer()
                        complicationBadge(config.topRight, date: now)
                    }

                    Spacer()

                    Text(formattedDate(now))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(config.accent.color)

                    Text(formattedTime(now))
                        .font(.system(size: 40, weight: config.style == .infographMinimal ? .thin : .heavy, design: .rounded))
                        .foregroundColor(.white)
                        .minimumScaleFactor(0.7)
                        .monospacedDigit()

                    if config.showSeconds {
                        Text(formattedSeconds(now))
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.gray)
                    }

                    Spacer()

                    HStack {
                        complicationBadge(config.bottomLeft, date: now)
                        Spacer()
                        complicationBadge(config.bottomRight, date: now)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
    }

    private func formattedTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = config.use24HourFormat ? "HH:mm" : "hh:mm"
        return fmt.string(from: date)
    }

    private func formattedSeconds(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "ss 'giây'"
        return fmt.string(from: date)
    }

    private func formattedDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.dateFormat = "EEEE, dd/MM"
        return fmt.string(from: date).capitalized
    }

    private func complicationBadge(_ slot: WatchComplicationSlot, date: Date) -> some View {
        let text: String
        let color: Color
        switch slot {
        case .battery:
            text = "\(snap.watchBatteryPercent)%"
            color = .green
        case .heartRate:
            text = "\(snap.heartRateBPM)"
            color = .red
        case .steps:
            text = "\(snap.stepsToday)"
            color = .orange
        case .zaloUnread:
            text = "Z:\(zaloCount)"
            color = Color(red: 0.0, green: 0.41, blue: 1.0)
        case .spO2:
            text = "\(snap.spO2Percent)%"
            color = .cyan
        case .dateVN:
            text = "N\(Calendar.current.component(.day, from: date))"
            color = config.accent.color
        }

        return HStack(spacing: 2) {
            Image(systemName: slot.symbolName)
                .font(.system(size: 9))
            Text(text)
                .font(.system(size: 10, weight: .bold, design: .rounded))
        }
        .foregroundColor(color)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(color.opacity(0.18))
        .clipShape(Capsule())
    }
}
