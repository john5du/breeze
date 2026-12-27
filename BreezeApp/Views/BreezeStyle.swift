import SwiftUI

extension Color {
    /// Keep text and line icons readable against both light and dark grouped surfaces.
    static let breezeBlue = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.37, green: 0.78, blue: 1, alpha: 1)
            : UIColor(red: 0.02, green: 0.38, blue: 0.74, alpha: 1)
    })
}

struct BreezeBackground: View {
    var body: some View {
        LinearGradient(stops: [
            .init(color: .cyan.opacity(0.10), location: 0),
            .init(color: .clear, location: 0.48),
        ], startPoint: .top, endPoint: .bottom)
        .background(Color(.systemGroupedBackground))
        .ignoresSafeArea()
    }
}

extension View {
    func breezePanel() -> some View {
        padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
    }
}

struct AdjustmentButton: View {
    let increment: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: increment ? "plus" : "minus")
                .font(.title3.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(width: 52, height: 52)
                .background(.tint.opacity(0.11), in: Circle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }
}
