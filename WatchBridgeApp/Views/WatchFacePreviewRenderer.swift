import SwiftUI

/// Renders a live, miniature or full Apple Watch bezel + active watch face
/// directly inside iPhone iOS 15.8 (My Watch Hero & Face Gallery).
struct WatchFacePreviewRenderer: View {
    let config: WatchFaceConfig
    let health: HealthSnapshotPayload
    let zaloUnreadCount: Int
    var size: CGSize = CGSize(width: 132, height: 162)

    var body: some View {
        ZStack {
            // Titanium / Aluminum Apple Watch Case
            RoundedRectangle(cornerRadius: size.width * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.34), Color(white: 0.16), Color(white: 0.26)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size.width, height: size.height)

            // Digital Crown & Side Button accent
            HStack {
                Spacer()
                VStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(white: 0.42))
                        .frame(width: 5, height: size.height * 0.16)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(white: 0.32))
                        .frame(width: 4, height: size.height * 0.19)
                }
                .offset(x: 3.5)
            }
            .frame(width: size.width, height: size.height)

            // OLED Screen
            RoundedRectangle(cornerRadius: size.width * 0.23, style: .continuous)
                .fill(Color.black)
                .frame(width: size.width - 10, height: size.height - 10)
                .overlay(
                    faceContent
                        .padding(10)
                )
                .clipShape(RoundedRectangle(cornerRadius: size.width * 0.23, style: .continuous))
        }
    }

    @ViewBuilder
    private var faceContent: some View {
        switch config.style {
        case .modularUltra:
            modularUltraFace
        case .liquidGlass:
            liquidGlassFace
        case .chronographPro:
            chronographFace
        case .activityDigital:
            activityDigitalFace
        case .portraitClean:
            portraitCleanFace
        case .infographMinimal:
            infographMinimalFace
        }
    }

    private var currentTimeText: String {
        let fmt = DateFormatter()
        fmt.dateFormat = config.use24HourFormat ? "HH:mm" : "hh:mm"
        return fmt.string(from: Date())
    }

    private var shortDateVN: String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.dateFormat = "EE, dd/MM"
        return fmt.string(from: Date()).uppercased()
    }

    private var modularUltraFace: some View {
        VStack(spacing: 4) {
            HStack {
                complicationPill(config.topLeft)
                Spacer()
                complicationPill(config.topRight)
            }
            Spacer(minLength: 2)
            Text(shortDateVN)
                .font(.system(size: max(8, size.width * 0.068), weight: .semibold, design: .rounded))
                .foregroundColor(config.accent.color)
            Text(currentTimeText)
                .font(.system(size: max(22, size.width * 0.25), weight: .heavy, design: .rounded))
                .foregroundColor(.white)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 2)
            HStack {
                complicationPill(config.bottomLeft)
                Spacer()
                complicationPill(config.bottomRight)
            }
        }
    }

    private var liquidGlassFace: some View {
        ZStack {
            RadialGradient(
                colors: [config.accent.color.opacity(0.42), Color.black],
                center: .topLeading,
                startRadius: 4,
                endRadius: size.width
            )
            VStack(spacing: 6) {
                Text(shortDateVN)
                    .font(.system(size: max(8, size.width * 0.07), weight: .medium, design: .rounded))
                    .foregroundColor(.white.opacity(0.85))
                Text(currentTimeText)
                    .font(.system(size: max(24, size.width * 0.27), weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.14))
                    .clipShape(Capsule())
                HStack(spacing: 8) {
                    complicationPill(config.topLeft)
                    complicationPill(config.bottomLeft)
                }
            }
        }
    }

    private var chronographFace: some View {
        ZStack {
            Circle()
                .stroke(config.accent.color.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [2, 4]))
                .padding(6)
            VStack {
                Text("26.5")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundColor(config.accent.color)
                Spacer()
                Text(currentTimeText)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
            }
            .padding(.vertical, 12)
            // Classic hands
            Rectangle()
                .fill(Color.white)
                .frame(width: 2.5, height: size.width * 0.22)
                .offset(y: -size.width * 0.11)
                .rotationEffect(.degrees(-40))
            Rectangle()
                .fill(config.accent.color)
                .frame(width: 2, height: size.width * 0.30)
                .offset(y: -size.width * 0.15)
                .rotationEffect(.degrees(55))
            Circle()
                .fill(config.accent.color)
                .frame(width: 6, height: 6)
        }
    }

    private var activityDigitalFace: some View {
        VStack(spacing: 6) {
            HStack {
                ZStack {
                    Circle().stroke(WatchTheme.heartRed.opacity(0.25), lineWidth: 4)
                    Circle().trim(from: 0, to: 0.78).stroke(WatchTheme.heartRed, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                    Circle().stroke(WatchTheme.healthGreen.opacity(0.25), lineWidth: 4).padding(5)
                    Circle().trim(from: 0, to: 0.65).stroke(WatchTheme.healthGreen, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)).padding(5)
                }
                .frame(width: size.width * 0.34, height: size.width * 0.34)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(currentTimeText)
                        .font(.system(size: max(18, size.width * 0.19), weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text("\(health.stepsToday) bước")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundColor(WatchTheme.healthGreen)
                }
            }
            Spacer()
            HStack {
                complicationPill(.heartRate)
                Spacer()
                complicationPill(.battery)
            }
        }
    }

    private var portraitCleanFace: some View {
        VStack(spacing: 2) {
            Text(shortDateVN)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(config.accent.color)
            Spacer()
            Text(currentTimeText)
                .font(.system(size: max(26, size.width * 0.28), weight: .black, design: .serif))
                .foregroundColor(.white)
            Spacer()
            Text("Zalo: \(zaloUnreadCount) tin")
                .font(.system(size: 8, weight: .bold))
                .foregroundColor(WatchTheme.zaloBlue)
        }
    }

    private var infographMinimalFace: some View {
        VStack {
            HStack {
                complicationPill(config.topLeft)
                Spacer()
                complicationPill(config.topRight)
            }
            Spacer()
            Text(currentTimeText)
                .font(.system(size: max(22, size.width * 0.24), weight: .thin, design: .rounded))
                .foregroundColor(.white)
            Spacer()
            Text("watchOS 26.5")
                .font(.system(size: 7.5, weight: .medium, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.45))
        }
    }

    private func complicationPill(_ slot: WatchComplicationSlot) -> some View {
        let label: String
        let color: Color
        switch slot {
        case .battery:
            label = "\(health.watchBatteryPercent)%"
            color = WatchTheme.healthGreen
        case .heartRate:
            label = "\(health.heartRateBPM)"
            color = WatchTheme.heartRed
        case .steps:
            label = "\(health.stepsToday / 1000)k"
            color = WatchTheme.watchOrange
        case .zaloUnread:
            label = "Z:\(zaloUnreadCount)"
            color = WatchTheme.zaloBlue
        case .spO2:
            label = "\(health.spO2Percent)%"
            color = WatchTheme.cyanRing
        case .dateVN:
            let day = Calendar.current.component(.day, from: Date())
            label = "N\(day)"
            color = config.accent.color
        }

        return HStack(spacing: 2) {
            Image(systemName: slot.symbolName)
                .font(.system(size: max(7, size.width * 0.06)))
            Text(label)
                .font(.system(size: max(7.5, size.width * 0.065), weight: .bold, design: .rounded))
        }
        .foregroundColor(color)
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(color.opacity(0.16))
        .clipShape(Capsule())
    }
}
