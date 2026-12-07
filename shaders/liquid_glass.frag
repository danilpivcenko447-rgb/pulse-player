#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    float cornerRadius;
    float refractionHeight;
    float refractionAmount;
    float chromaticAberration;
    float highlightStrength;
    vec4 tintColor;
    vec4 edgeColor;
    vec4 highlightColor;
};

layout(binding = 1) uniform sampler2D source;

// Знаковая дистанция до скруглённого прямоугольника с центром в (0, 0)
float sdRoundedBox(vec2 p, vec2 halfSize, float r)
{
    vec2 q = abs(p) - (halfSize - vec2(r));
    return length(max(q, vec2(0.0))) - r + min(max(q.x, q.y), 0.0);
}

// Единичная нормаль к контуру скруглённого прямоугольника
vec2 gradRoundedBox(vec2 p, vec2 halfSize, float r)
{
    vec2 q = abs(p) - (halfSize - vec2(r));
    vec2 s = vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
    if (q.x >= 0.0 || q.y >= 0.0) {
        vec2 m = max(q, vec2(0.0));
        float len = max(length(m), 1e-5);
        return s * (m / len);
    }
    float gx = step(q.y, q.x);
    return s * vec2(gx, 1.0 - gx);
}

void main()
{
    vec2 safeSize = max(itemSize, vec2(2.0));
    vec2 halfSize = safeSize * 0.5;
    vec2 centered = qt_TexCoord0 * safeSize - halfSize;
    float r = clamp(cornerRadius, 0.0, min(halfSize.x, halfSize.y));

    float sd = sdRoundedBox(centered, halfSize, r);
    // Мягкое сглаживание внешнего края (антиалиасинг 1 px)
    float mask = clamp(0.5 - sd, 0.0, 1.0);
    if (mask <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    float gradR = min(r * 1.4, min(halfSize.x, halfSize.y));
    vec2 rimGrad = gradRoundedBox(centered, halfSize, gradR);
    float centerLen = length(centered);
    vec2 depthDir = centerLen > 1e-4 ? (centered / centerLen) : vec2(0.0);
    vec2 normalDir = normalize(rimGrad + 0.25 * depthDir);

    // Преломление по краям панели (линзовый профиль по глубине от границы)
    vec2 refractedUv = qt_TexCoord0;
    float dispScale = 0.0;
    float refH = max(0.0, min(refractionHeight, min(halfSize.x, halfSize.y)));
    if (refH > 0.5 && refractionAmount > 0.0 && -sd < refH) {
        float edgeDepth = clamp(1.0 - max(0.0, -sd) / refH, 0.0, 1.0);
        float lensProfile = 1.0 - sqrt(max(0.0, 1.0 - edgeDepth * edgeDepth));
        dispScale = lensProfile * refractionAmount;
        vec2 offsetUv = (-dispScale * normalDir) / safeSize;
        refractedUv = clamp(qt_TexCoord0 + offsetUv, vec2(0.002), vec2(0.998));
    }

    // Выборка размытого фона с опциональной лёгкой угловой дисперсией (хроматической аберрацией)
    vec4 bgSample;
    if (chromaticAberration > 0.01 && dispScale > 0.01) {
        float cornerFactor = (centered.x * centered.y) / max(halfSize.x * halfSize.y, 1.0);
        vec2 dispUv = ((-dispScale * normalDir) / safeSize) * (chromaticAberration * cornerFactor * 0.45);
        float rCh = texture(source, clamp(refractedUv + dispUv, vec2(0.002), vec2(0.998))).r;
        vec4 gCh = texture(source, refractedUv);
        float bCh = texture(source, clamp(refractedUv - dispUv, vec2(0.002), vec2(0.998))).b;
        bgSample = vec4(rCh, gCh.g, bCh, gCh.a);
    } else {
        bgSample = texture(source, refractedUv);
    }

    // Безопасное восстановление непремультиплицированного RGB без тёмных краёв на полупрозрачных границах
    vec3 bgRgb = bgSample.a > 0.02 ? clamp(bgSample.rgb / bgSample.a, 0.0, 1.0) : tintColor.rgb;
    bgRgb = mix(tintColor.rgb, bgRgb, smoothstep(0.0, 0.12, bgSample.a));

    // Слой стеклянной тонировки (tint)
    vec3 glassRgb = mix(bgRgb, tintColor.rgb, tintColor.a);

    // Деликатный верхний блик поверхности без молочной засветки крупных карточек
    float topSheen = smoothstep(0.45, 0.0, qt_TexCoord0.y);
    glassRgb += highlightColor.rgb * (highlightColor.a * 0.065 * topSheen * highlightStrength);

    // Тонкая кромка и направленный блик под 45° по периметру
    float rimMask = smoothstep(-2.0, -0.45, sd) * (1.0 - smoothstep(-0.2, 0.6, sd));
    float dirLight = abs(dot(rimGrad, vec2(0.70710678, 0.70710678)));
    vec3 rimContrib = edgeColor.rgb * edgeColor.a
                    + highlightColor.rgb * (highlightColor.a * dirLight * highlightStrength);
    glassRgb += rimContrib * rimMask;

    glassRgb = clamp(glassRgb, 0.0, 1.0);
    float outAlpha = mask * qt_Opacity;
    fragColor = vec4(glassRgb * outAlpha, outAlpha);
}
