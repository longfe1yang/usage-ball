import SwiftUI

extension UsageSeverity {
    var color: Color {
        switch self {
        case .healthy:
            .green
        case .normal:
            .blue
        case .warning:
            .orange
        case .critical:
            .red
        }
    }
}

extension SkinColor {
    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue)
    }

    func mixedWithWhite(_ amount: Double) -> Color {
        let clamped = min(1, max(0, amount))
        return Color(
            red: red + (1 - red) * clamped,
            green: green + (1 - green) * clamped,
            blue: blue + (1 - blue) * clamped
        )
    }
}

extension BallSkin {
    var swiftUIColors: [Color] {
        colors.map(\.swiftUIColor)
    }
}

extension View {
    @ViewBuilder
    func adaptiveGlass<S: Shape>(in shape: S) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }
}

struct StatusDot: View {
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .shadow(color: color.opacity(0.45), radius: 3)
    }
}
