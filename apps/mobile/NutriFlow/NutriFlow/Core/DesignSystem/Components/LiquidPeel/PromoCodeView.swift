import SwiftUI

struct PromoCodeView: View {

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool {
        colorScheme == .dark
    }

    var body: some View {
        LiquidPeelView(
            configuration: LiquidPeelConfiguration(
                anchor: .bottomTrailing,
                shadingWidth: 40,
                shadowStrength: 0.48,
                frostRadius: 2,
                peelThreshold: 0.55,
                touchRadius: 110
            )
        ) {
            frontSticker
        } back: {
            backSurface
        }
        .frame(height: 190)
        .shadow(
            color: isDark
                ? Color.black.opacity(0.45)
                : Color(red: 0.10, green: 0.67, blue: 0.43).opacity(0.20),
            radius: 16,
            x: 0,
            y: 8
        )
        .padding(.horizontal, 20)
    }

    // MARK: - Front sticker (переливающаяся «жидкая» плёнка)

    private var frontSticker: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let time = reduceMotion
                ? 0
                : context.date.timeIntervalSinceReferenceDate

            sticker(at: time)
        }
    }

    private func sticker(at time: Double) -> some View {
        // Ось градиента медленно поворачивается: цвета перетекают
        // внутри наклейки, а не плавают поверх неё.
        let angle = 0.785 + time * 0.25
        let gradientStart = UnitPoint(
            x: 0.5 - 0.5 * cos(angle),
            y: 0.5 - 0.5 * sin(angle)
        )
        let gradientEnd = UnitPoint(
            x: 0.5 + 0.5 * cos(angle),
            y: 0.5 + 0.5 * sin(angle)
        )

        return RoundedRectangle(cornerRadius: 24)
            .fill(
                LinearGradient(
                    colors: isDark
                        ? [
                            Color(red: 0.35, green: 0.95, blue: 0.65),
                            Color(red: 0.08, green: 0.75, blue: 0.48),
                            Color(red: 0.03, green: 0.52, blue: 0.38),
                            Color(red: 0.02, green: 0.32, blue: 0.25)
                        ]
                        : [
                            Color(red: 0.55, green: 0.95, blue: 0.70),
                            Color(red: 0.16, green: 0.85, blue: 0.55),
                            Color(red: 0.05, green: 0.65, blue: 0.45),
                            Color(red: 0.04, green: 0.39, blue: 0.30)
                        ],
                    startPoint: gradientStart,
                    endPoint: gradientEnd
                )
            )
            .overlay {
                RoundedRectangle(cornerRadius: 24)
                    .fill(.ultraThinMaterial)
                    .opacity(isDark ? 0.10 : 0.15)
            }
            .overlay {
                GeometryReader { geometry in
                    let width = geometry.size.width
                    let height = geometry.size.height

                    ZStack {
                        // Внутренний перелив: вторая волна цвета течёт
                        // поперёк базовой, всё обрезано по контуру наклейки.
                        LinearGradient(
                            colors: [
                                .white.opacity(0.20),
                                .clear,
                                Color(red: 0.60, green: 1.0, blue: 0.80)
                                    .opacity(0.25)
                            ],
                            startPoint: UnitPoint(
                                x: 0.5 + 0.5 * sin(time * 0.30),
                                y: 0
                            ),
                            endPoint: UnitPoint(
                                x: 0.5 + 0.5 * sin(time * 0.30) - 0.6,
                                y: 1
                            )
                        )
                        .blendMode(.screen)

                        // Полоса света внутри плёнки (пинг-понг, без рывков).
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        .white.opacity(0),
                                        .white.opacity(0.22),
                                        .white.opacity(0)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: width * 0.35, height: height * 2.2)
                            .rotationEffect(.degrees(-22))
                            .offset(x: sin(time * 0.35) * width * 0.5)
                            .blur(radius: 6)
                    }
                    .clipShape(
                        RoundedRectangle(cornerRadius: 24)
                    )
                }
            }
            .overlay {
                // Стеклянный глянец сверху.
                RoundedRectangle(cornerRadius: 24)
                    .fill(
                        LinearGradient(
                            colors: [
                                .white.opacity(isDark ? 0.20 : 0.28),
                                .white.opacity(0.05),
                                .clear
                            ],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: 24)
                    .strokeBorder(
                        .white.opacity(isDark ? 0.22 : 0.35),
                        lineWidth: 1
                    )
            }
            .overlay {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("NUTRIFLOW")
                            .font(.system(
                                size: 12,
                                weight: .bold
                            ))
                            .tracking(2)

                        Spacer()

                        Image(systemName: "sparkles")
                            .font(.system(size: 17))
                    }

                    Spacer()

                    Text("YOUR REWARD")
                        .font(.system(
                            size: 11,
                            weight: .medium
                        ))
                        .tracking(1.5)
                        .opacity(0.8)

                    Text("SPECIAL OFFER")
                        .font(.system(
                            size: 25,
                            weight: .bold,
                            design: .rounded
                        ))
                }
                .foregroundStyle(.white)
                .padding(22)
            }
            // Обрезаем все слои строго по скруглённому контуру: без этого
            // блики и глянец дают прямые углы по краям карточки.
            .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    private var backSurface: some View {
        RoundedRectangle(cornerRadius: 24)
            .fill(
                LinearGradient(
                    colors: isDark
                        ? [
                            Color(red: 0.16, green: 0.20, blue: 0.18),
                            Color(red: 0.08, green: 0.11, blue: 0.10)
                        ]
                        : [
                            Color(red: 0.98, green: 0.99, blue: 0.98),
                            Color(red: 0.88, green: 0.93, blue: 0.91)
                        ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                RoundedRectangle(cornerRadius: 24)
                    .strokeBorder(
                        .white.opacity(isDark ? 0.18 : 0.8),
                        lineWidth: 1
                    )
            }
            .overlay {
                Text("NUTRIFLOW")
                    .font(.system(
                        size: 12,
                        weight: .heavy
                    ))
                    .tracking(2)
                    .foregroundStyle(
                        isDark
                            ? Color(red: 0.55, green: 0.95, blue: 0.70)
                            : Color(red: 0.18, green: 0.42, blue: 0.31)
                    )
            }
            .clipShape(RoundedRectangle(cornerRadius: 24))
    }
}

#Preview {
    ZStack {
        Color(.systemGroupedBackground)
            .ignoresSafeArea()

        PromoCodeView()
    }
}

#Preview("Dark") {
    ZStack {
        Color(.systemGroupedBackground)
            .ignoresSafeArea()

        PromoCodeView()
    }
    .environment(\.colorScheme, .dark)
}
