
import SwiftUI

/// Накладывает эффект отклеивания на любую вьюху: после снятия под ней
/// виден родительский фон (подложка не задаётся).
/// Вьюхе нужен явный размер (`frame`), например у карточки или кнопки.
struct LiquidPeelModifier: ViewModifier {

    let configuration: LiquidPeelConfiguration

    func body(content: Content) -> some View {
        LiquidPeelView(configuration: configuration) {
            content
        } back: {
            Color.clear
        }
    }
}

extension View {

    func liquidPeel(
        configuration: LiquidPeelConfiguration = .init()
    ) -> some View {
        modifier(LiquidPeelModifier(configuration: configuration))
    }
}
