import Foundation
import SwiftUI

// MARK: - Watch Face Models (Synced between iOS 15.8 & watchOS 26.5)

public enum WatchFaceStyle: String, Codable, CaseIterable, Identifiable {
    case modularUltra = "modular_ultra"
    case liquidGlass = "liquid_glass"
    case chronographPro = "chronograph_pro"
    case activityDigital = "activity_digital"
    case portraitClean = "portrait_clean"
    case infographMinimal = "infograph_minimal"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .modularUltra: return "Modular Ultra"
        case .liquidGlass: return "Liquid Glass 26"
        case .chronographPro: return "Chronograph Pro"
        case .activityDigital: return "Hoạt động Số"
        case .portraitClean: return "Chân dung OLED"
        case .infographMinimal: return "Tối giản Pro"
        }
    }

    public var subtitle: String {
        switch self {
        case .modularUltra: return "Đầy đủ chỉ số sức khỏe, pin & Zalo"
        case .liquidGlass: return "Kính lỏng chuẩn watchOS 26.5"
        case .chronographPro: return "Kim cổ điển kèm vòng bấm giờ"
        case .activityDigital: return "3 vòng vận động lớn & giờ rõ nét"
        case .portraitClean: return "Số lớn nổi khối & lịch ngày Việt"
        case .infographMinimal: return "Nền đen OLED siêu tiết kiệm pin"
        }
    }
}

public enum WatchFaceAccent: String, Codable, CaseIterable, Identifiable {
    case watchOrange = "orange"
    case zaloBlue = "zalo_blue"
    case emerald = "emerald"
    case crimson = "crimson"
    case glacialCyan = "cyan"
    case titaniumWhite = "white"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .watchOrange: return "Cam Ultra"
        case .zaloBlue: return "Xanh Zalo"
        case .emerald: return "Xanh Lá"
        case .crimson: return "Đỏ Nhịp Tim"
        case .glacialCyan: return "Xanh Băng"
        case .titaniumWhite: return "Titan Trắng"
        }
    }

    public var color: Color {
        switch self {
        case .watchOrange: return Color(red: 1.0, green: 0.62, blue: 0.04)
        case .zaloBlue: return Color(red: 0.0, green: 0.41, blue: 1.0)
        case .emerald: return Color(red: 0.19, green: 0.82, blue: 0.35)
        case .crimson: return Color(red: 1.0, green: 0.27, blue: 0.23)
        case .glacialCyan: return Color(red: 0.39, green: 0.82, blue: 1.0)
        case .titaniumWhite: return Color(red: 0.92, green: 0.92, blue: 0.95)
        }
    }
}

public enum WatchComplicationSlot: String, Codable, CaseIterable, Identifiable {
    case battery = "Pin"
    case heartRate = "Nhịp tim"
    case steps = "Bước chân"
    case zaloUnread = "Zalo"
    case spO2 = "SpO2"
    case dateVN = "Ngày"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .battery: return "battery.75"
        case .heartRate: return "heart.fill"
        case .steps: return "figure.walk"
        case .zaloUnread: return "bubble.left.and.bubble.right.fill"
        case .spO2: return "lungs.fill"
        case .dateVN: return "calendar"
        }
    }
}

public struct WatchFaceConfig: Codable, Equatable {
    public var style: WatchFaceStyle
    public var accent: WatchFaceAccent
    public var topLeft: WatchComplicationSlot
    public var topRight: WatchComplicationSlot
    public var bottomLeft: WatchComplicationSlot
    public var bottomRight: WatchComplicationSlot
    public var showSeconds: Bool
    public var use24HourFormat: Bool

    public static let `default` = WatchFaceConfig(
        style: .modularUltra,
        accent: .watchOrange,
        topLeft: .heartRate,
        topRight: .battery,
        bottomLeft: .zaloUnread,
        bottomRight: .steps,
        showSeconds: true,
        use24HourFormat: true
    )

    public init(
        style: WatchFaceStyle,
        accent: WatchFaceAccent,
        topLeft: WatchComplicationSlot,
        topRight: WatchComplicationSlot,
        bottomLeft: WatchComplicationSlot,
        bottomRight: WatchComplicationSlot,
        showSeconds: Bool = true,
        use24HourFormat: Bool = true
    ) {
        self.style = style
        self.accent = accent
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomLeft = bottomLeft
        self.bottomRight = bottomRight
        self.showSeconds = showSeconds
        self.use24HourFormat = use24HourFormat
    }
}
