import SwiftUI

enum WatchTheme {
    static let oledBlack = Color.black
    static let cardSurface = Color(red: 0.11, green: 0.11, blue: 0.12)
    static let cardElevated = Color(red: 0.16, green: 0.16, blue: 0.18)
    static let hairline = Color.white.opacity(0.08)

    static let watchOrange = Color(red: 1.0, green: 0.62, blue: 0.04)
    static let zaloBlue = Color(red: 0.0, green: 0.41, blue: 1.0)
    static let healthGreen = Color(red: 0.19, green: 0.82, blue: 0.35)
    static let heartRed = Color(red: 1.0, green: 0.22, blue: 0.37)
    static let cyanRing = Color(red: 0.0, green: 0.85, blue: 0.96)
    static let dndPurple = Color(red: 0.56, green: 0.38, blue: 0.98)

    static func color(fromHex hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

struct WatchCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(WatchTheme.cardSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(WatchTheme.hairline, lineWidth: 1)
                    )
            )
    }
}

extension View {
    func watchCard(cornerRadius: CGFloat = 18) -> some View {
        modifier(WatchCardModifier(cornerRadius: cornerRadius))
    }
}
