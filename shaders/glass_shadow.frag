#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 effectSize;
    vec2 panelSize;
    float cornerRadius;
    float shadowSpread;
    float shadowOffsetY;
    vec4 shadowColor;
};

// Знаковая дистанция до скруглённого прямоугольника с центром в (0, 0)
float sdRoundedBox(vec2 p, vec2 halfSize, float r)
{
    vec2 q = abs(p) - (halfSize - vec2(r));
    return length(max(q, vec2(0.0))) - r + min(max(q.x, q.y), 0.0);
}

void main()
{
    vec2 safePanel = max(panelSize, vec2(2.0));
    vec2 halfSize = safePanel * 0.5;
    float r = clamp(cornerRadius, 0.0, min(halfSize.x, halfSize.y));

    // Смещаем область тени вниз по Y; внутри панели возвращаем ноль, чтобы под стеклом не было фонового прямоугольника
    vec2 centered = qt_TexCoord0 * max(effectSize, vec2(2.0)) - max(effectSize, vec2(2.0)) * 0.5 - vec2(0.0, shadowOffsetY);
    float sd = sdRoundedBox(centered, halfSize, r);
    if (sd <= -1.0) {
        fragColor = vec4(0.0);
        return;
    }

    float spread = max(shadowSpread, 2.0);
    float d = max(sd, 0.0);
    float edgeFade = smoothstep(-1.0, 0.75, sd);
    float falloff = exp(-(d * d) / (2.0 * spread * spread)) * edgeFade;

    float alpha = falloff * shadowColor.a * qt_Opacity;
    fragColor = vec4(shadowColor.rgb * alpha, alpha);
}
