
import SwiftUI

enum LiquidPeelAnchor {
    case topLeading
    case topTrailing
    case bottomLeading
    case bottomTrailing

    var normalized: SIMD2<Float> {
        switch self {
        case .topLeading:
            return SIMD2<Float>(0, 0)
        case .topTrailing:
            return SIMD2<Float>(1, 0)
        case .bottomLeading:
            return SIMD2<Float>(0, 1)
        case .bottomTrailing:
            return SIMD2<Float>(1, 1)
        }
    }

    /// Направление, в которое тянут угол (к центру карточки).
    var pullDirection: SIMD2<Float> {
        switch self {
        case .topLeading:
            return SIMD2<Float>(1, 1)
        case .topTrailing:
            return SIMD2<Float>(-1, 1)
        case .bottomLeading:
            return SIMD2<Float>(1, -1)
        case .bottomTrailing:
            return SIMD2<Float>(-1, -1)
        }
    }
}

struct LiquidPeelConfiguration {
    var anchor: LiquidPeelAnchor = .bottomTrailing

    /// Ширина градиента затенения изнанки от линии сгиба, px.
    /// Не ограничивает язычок: его размер задаёт сам жест (как в референсе).
    var shadingWidth: Float = 40

    /// Сила тени сгиба на подложке и оставшейся плёнке, 0...1.
    var shadowStrength: Float = 0.48

    /// Радиус морозного размытия оставшейся плёнки, px.
    var frostRadius: Float = 2

    /// Доля диагонали карточки, необходимая для полного снятия.
    var peelThreshold: CGFloat = 0.55

    /// Радиус области, в которой можно начать жест.
    var touchRadius: CGFloat = 110

    var springResponse: Double = 0.42
    var springDamping: Double = 0.82

    init(
        anchor: LiquidPeelAnchor = .bottomTrailing,
        shadingWidth: Float = 40,
        /// - Deprecated: Используйте `shadingWidth`. Оставлен для
        ///   совместимости со старыми местами вызова.
        foldWidth: Float? = nil,
        shadowStrength: Float = 0.48,
        frostRadius: Float = 2,
        peelThreshold: CGFloat = 0.55,
        touchRadius: CGFloat = 110,
        springResponse: Double = 0.42,
        springDamping: Double = 0.82
    ) {
        self.anchor = anchor
        self.shadingWidth = foldWidth ?? shadingWidth
        self.shadowStrength = shadowStrength
        self.frostRadius = frostRadius
        self.peelThreshold = peelThreshold
        self.touchRadius = touchRadius
        self.springResponse = springResponse
        self.springDamping = springDamping
    }
}

struct LiquidPeelView<Front: View, Back: View>: View {

    private let configuration: LiquidPeelConfiguration
    private let front: Front
    private let back: Back

    @State private var dragVector: CGSize = .zero
    @State private var gestureStartOffset: CGSize?
    @State private var isPeeled = false

    /// `layerEffect` висит только пока наклейка не в покое. В исходном
    /// положении рендерится обычная вьюха — превью не ломается после
    /// возврата наклейки пружиной обратно.
    @State private var isEffectActive = false

    init(
        configuration: LiquidPeelConfiguration = .init(),
        @ViewBuilder front: () -> Front,
        @ViewBuilder back: () -> Back
    ) {
        self.configuration = configuration
        self.front = front()
        self.back = back()
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size

            ZStack {
                back
                    .frame(
                        width: size.width,
                        height: size.height
                    )

                if !isPeeled {
                    Group {
                        if isEffectActive {
                            front
                                .frame(
                                    width: size.width,
                                    height: size.height
                                )
                                .layerEffect(
                                    peelShader(in: size),
                                    maxSampleOffset: CGSize(
                                        width: size.width,
                                        height: size.height
                                    )
                                )
                        } else {
                            front
                                .frame(
                                    width: size.width,
                                    height: size.height
                                )
                        }
                    }
                }
            }
            .frame(
                width: size.width,
                height: size.height
            )
            .clipped()
            .overlay {
                if !isPeeled {
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(dragGesture(in: size))
                        .accessibilityLabel("Peel sticker")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction {
                            completePeel(
                                size: size,
                                animation: .spring(
                                    response: configuration.springResponse,
                                    dampingFraction: configuration.springDamping
                                )
                            )
                        }
                }
            }
        }
    }

    // MARK: - Metal Shader

    private func peelShader(in size: CGSize) -> Shader {
        let bounds = SIMD4<Float>(
            0,
            0,
            Float(size.width),
            Float(size.height)
        )

        let drag = SIMD2<Float>(
            Float(dragVector.width),
            Float(dragVector.height)
        )

        let anchor = configuration.anchor.normalized

        return ShaderLibrary.liquidPeel(
            .float4(
                bounds.x,
                bounds.y,
                bounds.z,
                bounds.w
            ),
            .float2(
                drag.x,
                drag.y
            ),
            .float2(
                anchor.x,
                anchor.y
            ),
            .float(configuration.shadingWidth),
            .float(configuration.shadowStrength),
            .float(configuration.frostRadius)
        )
    }

    // MARK: - Gesture

    private func dragGesture(in size: CGSize) -> some Gesture {
        DragGesture(
            minimumDistance: 0,
            coordinateSpace: .local
        )
        .onChanged { value in
            guard !isPeeled else {
                return
            }

            if gestureStartOffset == nil {
                let anchor = anchorPoint(in: size)

                let dx = value.startLocation.x - anchor.x
                let dy = value.startLocation.y - anchor.y

                let distance = hypot(dx, dy)

                guard distance <= configuration.touchRadius else {
                    return
                }

                gestureStartOffset = CGSize(
                    width: dx,
                    height: dy
                )

                isEffectActive = true
            }

            guard let startOffset = gestureStartOffset else {
                return
            }

            dragVector = CGSize(
                width: startOffset.width + value.translation.width,
                height: startOffset.height + value.translation.height
            )
        }
        .onEnded { _ in
            // Жест начался вне радиуса у угла — не двигаем плёнку вовсе.
            guard gestureStartOffset != nil else {
                return
            }

            gestureStartOffset = nil

            let direction = normalizedDirection

            let diagonal = max(
                hypot(size.width, size.height),
                1
            )

            let projectedDistance =
                dragVector.width * CGFloat(direction.x) +
                dragVector.height * CGFloat(direction.y)

            let progress = max(0, projectedDistance) / diagonal

            let animation = Animation.spring(
                response: configuration.springResponse,
                dampingFraction: configuration.springDamping
            )

            if progress >= configuration.peelThreshold {
                completePeel(
                    size: size,
                    animation: animation
                )
            } else {
                // Возврат в исходное положение: после остановки пружины
                // полностью снимаем эффект, чтобы в покое рендерилась
                // обычная вьюха (иначе ломается превью).
                withAnimation(
                    animation,
                    completionCriteria: .logicallyComplete
                ) {
                    dragVector = .zero
                } completion: {
                    dragVector = .zero
                    isEffectActive = false
                }
            }
        }
    }

    // MARK: - Completion

    private func completePeel(
        size: CGSize,
        animation: Animation
    ) {
        // Линия сгиба должна уйти за дальний угол карточки, иначе
        // в конце анимации останется видимый кусок язычка.
        let targetDistance =
            2 * (size.width + size.height) + 100

        let direction = normalizedDirection

        let target = CGSize(
            width: CGFloat(direction.x) * targetDistance,
            height: CGFloat(direction.y) * targetDistance
        )

        isEffectActive = true

        withAnimation(
            animation,
            completionCriteria: .logicallyComplete
        ) {
            dragVector = target
        } completion: {
            isPeeled = true
            dragVector = .zero
            isEffectActive = false
        }
    }

    // MARK: - Geometry

    private var normalizedDirection: SIMD2<Float> {
        let direction = configuration.anchor.pullDirection

        let length = max(
            sqrt(
                direction.x * direction.x +
                direction.y * direction.y
            ),
            0.001
        )

        return direction / length
    }

    private func anchorPoint(in size: CGSize) -> CGPoint {
        let anchor = configuration.anchor.normalized

        return CGPoint(
            x: CGFloat(anchor.x) * size.width,
            y: CGFloat(anchor.y) * size.height
        )
    }
}
