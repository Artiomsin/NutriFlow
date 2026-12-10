import SwiftUI

enum CardSurfaceLevel {
    /// Standard information card.
    case raised
    /// A primary card that should stand forward from the surrounding content.
    case prominent
    /// A quiet surface nested inside another card.
    case inset
    /// A compact surface that represents a tappable row or control.
    case interactive
}

extension View {
    func appCardSurface(
        cornerRadius: CGFloat = AppRadius.medium,
        level: CardSurfaceLevel = .raised
    ) -> some View {
        modifier(
            AppCardSurfaceModifier(
                cornerRadius: cornerRadius
            )
        )
    }
}

private struct AppCardSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .background {
                shape.fill(AppColors.surface)
            }
    }
}
