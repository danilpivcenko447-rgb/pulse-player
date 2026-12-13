#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D source;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float itemWidth;
    float featherPx;
    vec4 activeColor;
    vec4 dimColor;
};

void main()
{
    vec4 tex = texture(source, qt_TexCoord0);
    float textAlpha = tex.a;
    if (textAlpha <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    float w = max(itemWidth, 1.0);
    float feather = clamp(featherPx / w, 0.02, 0.35);
    // Плавный градиентный переход шириной ~12 px на фронте заливки (в стиле Apple Music / BitChord)
    float edge = mix(-feather, 1.0 + feather, clamp(progress, 0.0, 1.0));
    float mask = 1.0 - smoothstep(edge - feather, edge + feather, qt_TexCoord0.x);

    vec4 col = mix(dimColor, activeColor, mask);
    float outAlpha = textAlpha * col.a * qt_Opacity;
    fragColor = vec4(col.rgb * outAlpha, outAlpha);
}
