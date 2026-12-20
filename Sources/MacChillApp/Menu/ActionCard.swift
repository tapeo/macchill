import SwiftUI

extension View {
    /// Tinted card for panel content that asks the user to act.
    func actionCard(tint: Color) -> some View {
        padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
}
