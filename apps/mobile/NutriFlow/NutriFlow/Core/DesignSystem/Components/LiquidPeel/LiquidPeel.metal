
#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>

using namespace metal;

/// Лёгкое морозное размытие (9 тапов): оставшаяся плёнка под язычком
/// выглядит матовой, как в референсе.
half4 lpFrost(
    float2 pos,
    SwiftUI::Layer layer,
    float radius
) {
    if (radius < 0.5) {
        return layer.sample(pos);
    }

    float2 dx = float2(radius, 0.0);
    float2 dy = float2(0.0, radius);
    float2 dxy = float2(radius, radius);

    half4 color = layer.sample(pos) * 0.28h;

    color += layer.sample(pos + dx) * 0.12h;
    color += layer.sample(pos - dx) * 0.12h;
    color += layer.sample(pos + dy) * 0.12h;
    color += layer.sample(pos - dy) * 0.12h;

    color += layer.sample(pos + dxy) * 0.06h;
    color += layer.sample(pos + float2(-radius, radius)) * 0.06h;
    color += layer.sample(pos + float2(radius, -radius)) * 0.06h;
    color += layer.sample(pos - dxy) * 0.06h;

    return color;
}

/// Эффект наклейки-промокода.
///
/// Геометрия: `anchor` — угол, за который тянут; `drag` — вектор от угла
/// к текущей позиции пальца (кончик язычка).
/// Линия сгиба — серединный перпендикуляр отрезка угол→кончик:
///   M = O + drag * 0.5,  n = -drag / |drag|,  s = dot(pos - M, n)
/// Стороны от знака `s`:
///   s > 0 — плёнка уже снята: прозрачно (видна подложка), у сгиба тень;
///   s < 0 — язычок: точка, отражённая через сгиб, внутри карточки —
///           белая изнанка; вне язычка — оставшаяся лицевая плёнка.
[[ stitchable ]]
half4 liquidPeel(
    float2 pos,
    SwiftUI::Layer layer,
    float4 bounds,
    float2 drag,
    float2 anchor,
    float shadingWidth,
    float shadowStrength,
    float frostRadius
) {
    half4 original = layer.sample(pos);

    float len = length(drag);

    if (len < 0.5) {
        return original;
    }

    float soft = max(shadingWidth, 1.0);
    float shadow = clamp(shadowStrength, 0.0, 1.0);

    float2 O = bounds.xy + anchor * bounds.zw;
    float2 M = O + drag * 0.5;
    float2 n = -drag / max(len, 0.001);
    float s = dot(pos - M, n);

    // Плёнка снята — показываем подложку. Тень сгиба на вскрытой области
    // рисуем полупрозрачным чёрным поверх подложки.
    if (s > 0.0) {
        half shadowAlpha = half(shadow * 0.62 * exp(-s / 12.0));
        return half4(half3(0.0h), shadowAlpha * original.a);
    }

    // Точка после сгиба (отражение через линию сгиба).
    float2 r = pos - 2.0 * s * n;

    float2 boundsMax = bounds.xy + bounds.zw;
    bool insideBounds =
        all(r >= bounds.xy) &&
        all(r <= boundsMax);

    half a = insideBounds ? layer.sample(r).a : 0.0h;

    if (a > 0.01h) {
        // Изнанка: у сгиба темнее (цилиндр), у кончика светлее,
        // плюс тонкий блик прямо на линии сгиба.
        half3 back = half3(0.93h, 0.94h, 0.98h)
            * half(0.78 + 0.22 * smoothstep(0.0, soft, -s))
            + half(0.3 * exp(s / 2.0));

        return half4(back * a, a);
    }

    // Оставшаяся лицевая плёнка: морозное размытие нарастает с ходом жеста,
    // у сгиба — тень от поднятого язычка.
    half4 frost = lpFrost(pos, layer, frostRadius);
    half blurMix = half(smoothstep(0.0, 40.0, len));
    half4 front = frost * blurMix + original * (1.0h - blurMix);

    half darken = half(1.0 - shadow * 0.62 * exp(s / 14.0));

    return half4(front.rgb * darken, front.a);
}
