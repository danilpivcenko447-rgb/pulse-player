pragma Singleton
import QtQuick
import MusicPlayer

QtObject {
    id: theme
    property string themeMode: PaletteExtractor.themeMode
    onThemeModeChanged: { if (PaletteExtractor.themeMode !== themeMode) PaletteExtractor.themeMode = themeMode; }
    property bool dynamicColors: PaletteExtractor.dynamicColors
    onDynamicColorsChanged: { if (PaletteExtractor.dynamicColors !== dynamicColors) PaletteExtractor.dynamicColors = dynamicColors; }
    property Item backdropItem: null
    property Item pageBackdropItem: null
    readonly property bool liquidGlass: AppearanceSettings.visualStyle === "liquid"
    readonly property bool minimal: AppearanceSettings.visualStyle === "minimal"
    readonly property bool animationsEnabled: AppearanceSettings.animationsEnabled
    readonly property bool ambientMotion: animationsEnabled && AppearanceSettings.ambientMotion && liquidGlass
    readonly property bool systemIsDark: PaletteExtractor.systemIsDark
    readonly property color manualBackground: PaletteExtractor.effectiveIsDark ? AppearanceSettings.darkBackground : AppearanceSettings.lightBackground
    readonly property bool isDark: dynamicColors ? PaletteExtractor.effectiveIsDark : luminance(manualBackground) < 0.35
    function mix(a, b, amount) { return Qt.rgba(a.r*(1-amount)+b.r*amount, a.g*(1-amount)+b.g*amount, a.b*(1-amount)+b.b*amount, 1); }
    function alpha(color, amount) { return Qt.rgba(color.r, color.g, color.b, amount); }
    function lerp(a, b, t) { return a + (b - a) * t; }
    function luminance(color) {
        function channel(v) { return v <= 0.04045 ? v/12.92 : Math.pow((v+0.055)/1.055, 2.4); }
        return 0.2126*channel(color.r)+0.7152*channel(color.g)+0.0722*channel(color.b);
    }
    // Контрастный текст подбирается и для крайних пользовательских цветов.
    function contrastText(background) { return luminance(background) > 0.179 ? Qt.rgba(0.063, 0.063, 0.078, 1) : Qt.rgba(1, 1, 1, 1); }
    function duration(ms) { return animationsEnabled ? Math.round(ms / AppearanceSettings.animationSpeed) : 0; }
    function countLabel(n, one, few, many) {
        const v = Math.abs(n), tens = v % 100, units = v % 10;
        return n + " " + (tens >= 11 && tens <= 14 ? many : (units === 1 ? one : (units >= 2 && units <= 4 ? few : many)));
    }
    function tracks(n) { return countLabel(n, qsTr("трек"), qsTr("трека"), qsTr("треков")); }
    function albums(n) { return countLabel(n, qsTr("альбом"), qsTr("альбома"), qsTr("альбомов")); }
    function artists(n) { return countLabel(n, qsTr("исполнитель"), qsTr("исполнителя"), qsTr("исполнителей")); }
    readonly property color primary: dynamicColors ? PaletteExtractor.primary : AppearanceSettings.accent
    readonly property color primaryText: contrastText(primary)
    readonly property color primaryContainer: dynamicColors ? PaletteExtractor.primaryContainer : mix(surface, primary, isDark ? 0.24 : 0.42)
    readonly property color primaryContainerText: contrastText(primaryContainer)
    readonly property color secondary: dynamicColors ? PaletteExtractor.secondary : AppearanceSettings.companion
    readonly property color secondaryContainer: dynamicColors ? PaletteExtractor.secondaryContainer : mix(surface, secondary, isDark ? 0.2 : 0.4)
    readonly property color secondaryContainerText: contrastText(secondaryContainer)
    readonly property color tertiary: dynamicColors ? PaletteExtractor.tertiary : mix(primary, secondary, 0.5)
    readonly property color surface: dynamicColors ? PaletteExtractor.surface : manualBackground
    readonly property color surfaceContainerLow: dynamicColors ? PaletteExtractor.surfaceContainerLow : mix(surface, isDark ? Qt.color("white") : Qt.color("black"), isDark ? 0.035 : 0.012)
    readonly property color surfaceContainer: dynamicColors ? PaletteExtractor.surfaceContainer : mix(surface, isDark ? Qt.color("white") : Qt.color("black"), isDark ? 0.06 : 0.025)
    readonly property color surfaceContainerHigh: dynamicColors ? PaletteExtractor.surfaceContainerHigh : mix(surface, isDark ? Qt.color("white") : Qt.color("black"), isDark ? 0.09 : 0.045)
    readonly property color surfaceContainerHighest: dynamicColors ? PaletteExtractor.surfaceContainerHighest : mix(surface, isDark ? Qt.color("white") : Qt.color("black"), isDark ? 0.14 : 0.075)
    readonly property color foreground: contrastText(surface)
    readonly property color mutedText: mix(surface, foreground, isDark ? 0.74 : 0.8)
    readonly property color outline: mix(surface, foreground, 0.48)
    readonly property color outlineVariant: mix(surface, foreground, isDark ? 0.15 : 0.12)
    readonly property color glassBorder: alpha(foreground, isDark ? 0.14 : 0.16)
    readonly property color background: surface
    readonly property color card: surfaceContainer
    readonly property color cardBorder: outlineVariant
    readonly property color border: outlineVariant
    readonly property color borderLight: outlineVariant
    readonly property color divider: outlineVariant
    readonly property color surfaceVariant: surfaceContainerHigh
    readonly property color surfaceHover: surfaceContainerHighest
    readonly property color surfaceActive: primaryContainer
    readonly property color sliderGroove: surfaceContainerHighest
    readonly property color accent: primary
    readonly property color accentHover: mix(primary, Qt.color("white"), 0.1)
    readonly property color accentPressed: mix(primary, Qt.color("black"), 0.12)
    readonly property color accentDim: primaryContainer
    readonly property color textOnAccent: primaryText
    readonly property color accentText: primaryText
    readonly property color textPrimary: foreground
    readonly property color textSecondary: mutedText
    readonly property color textTertiary: mix(surface, foreground, isDark ? 0.62 : 0.68)
    readonly property color error: Qt.color("#FF5252")
    readonly property color danger: Qt.color("#FF5252")
    readonly property real radiusSmall: minimal ? 5 : 8
    readonly property real radiusMedium: minimal ? 8 : 14
    readonly property real radiusLarge: minimal ? 12 : 20
    readonly property real radiusCard: minimal ? 12 : (liquidGlass ? 28 : 24)
    readonly property real radiusPill: 999
    readonly property int animFast: duration(175)
    readonly property int animNormal: duration(240)
    readonly property int animSlow: duration(400)
    readonly property string fontFamily: "Segoe UI"
    readonly property string fontDisplay: fontFamily
    readonly property string fontBodyFamily: fontFamily
    readonly property int fontCaption: 12
    readonly property int fontBody: 13
    readonly property int fontSubtitle: 15
    readonly property int fontSubheader: fontSubtitle
    readonly property int fontTitle: 18
    readonly property int fontHeader: 22

    // Алиасы для обратной совместимости
    readonly property int fontSizeCaption: fontCaption
    readonly property int fontSizeBody: fontBody
    readonly property int fontSizeSubtitle: fontSubtitle
    readonly property int fontSizeTitle: fontTitle
    readonly property int fontSizeHeader: fontHeader

    // ================== КОНСТАНТЫ РАЗМЕРОВ И ОТСТУПОВ ==================
    readonly property real minWindowWidth: 960
    readonly property real minWindowHeight: 620
    readonly property real pagePadding: 28
    readonly property real cardRadius: 22
    readonly property real cardPadding: 16
    readonly property real cardPaddingHorizontal: 16
    readonly property real cardPaddingVertical: 12
    readonly property real buttonHeight: 40
    readonly property real buttonRadius: 20
    readonly property real iconSize: 18
    readonly property real spacingBetweenBlocks: 24
    readonly property real spacingItems: 12
    readonly property real bottomScrollMargin: 170

    // ================== ЕДИНЫЕ ТОКЕНЫ СТЕКЛА, КАРТОЧЕК И СОСТОЯНИЙ ==================
    readonly property color cardFill: isDark ? Qt.rgba(1, 1, 1, 0.07) : Qt.rgba(0, 0, 0, 0.04)
    readonly property color cardFillHover: isDark ? Qt.rgba(1, 1, 1, 0.11) : Qt.rgba(0, 0, 0, 0.07)
    readonly property color cardFillPressed: isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.10)
    readonly property color pillFill: isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.05)
    readonly property color pillFillHover: isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.09)
    readonly property color pillFillPressed: isDark ? Qt.rgba(1, 1, 1, 0.05) : Qt.rgba(0, 0, 0, 0.12)
    readonly property color pillFillActive: isDark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.12)
    readonly property color glassDarkBase: Qt.rgba(17/255, 17/255, 22/255, 1.0)
    readonly property color glassBorderColor: isDark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.10)
    readonly property color glassBevelColor: isDark ? Qt.rgba(1, 1, 1, 0.07) : Qt.rgba(1, 1, 1, 0.35)
    readonly property color buttonFilledBg: Qt.color("#FFFFFF")
    readonly property color buttonFilledHover: Qt.rgba(242/255, 242/255, 246/255, 1.0)
    readonly property color buttonFilledPressed: Qt.rgba(215/255, 215/255, 220/255, 1.0)
    readonly property color buttonFilledText: Qt.color("#111114")
    readonly property color spotifyGreen: Qt.color("#1DB954")

    // ================== ЕДИНЫЕ ПАРАМЕТРЫ ЖИДКОГО СТЕКЛА (BITCHORD LIQUID GLASS) ==================
    property bool hasActiveTrack: false
    readonly property real glassResolutionScale: 0.33
    readonly property int glassBlur: 36
    readonly property real glassBlurAmount: 0.85
    readonly property real glassSaturation: 0.50
    readonly property real glassBrightness: 0.0
    readonly property bool glassRefraction: true
    readonly property real glassRefractionHeight: 16.0
    readonly property real glassRefractionAmount: 14.0
    readonly property real glassChromaticAberration: 0.75
    readonly property real glassHighlightStrength: 1.0
    readonly property real glassShadowBlur: 0.75
    readonly property real glassShadowOffsetY: 3.0
    readonly property real glassShadowOpacity: isDark ? 0.14 : 0.08
    readonly property color glassShadowColor: Qt.rgba(0, 0, 0, isDark ? 0.25 : 0.14)
    readonly property color glassTint: {
        const base = isDark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0.98, 0.98, 0.98, 1);
        const tinted = hasActiveTrack ? mix(base, primary, isDark ? 0.28 : 0.18) : base;
        return alpha(tinted, isDark ? 0.09 : 0.40);
    }
    readonly property color glassEdge: {
        const base = Qt.rgba(1, 1, 1, 1);
        const tinted = hasActiveTrack ? mix(base, primary, 0.30) : base;
        return alpha(tinted, isDark ? 0.10 : 0.16);
    }
    readonly property color glassHighlight: {
        const base = Qt.rgba(1, 1, 1, 1);
        const tinted = hasActiveTrack ? mix(base, primary, 0.24) : base;
        return alpha(tinted, isDark ? 0.22 : 0.36);
    }
    readonly property color glassCapsuleFill: {
        const base = Qt.rgba(1, 1, 1, 1);
        const tinted = hasActiveTrack ? mix(base, primary, 0.32) : base;
        return alpha(tinted, isDark ? 0.16 : 0.52);
    }
    readonly property color glassCapsuleBorder: {
        const base = Qt.rgba(1, 1, 1, 1);
        const tinted = hasActiveTrack ? mix(base, primary, 0.32) : base;
        return alpha(tinted, isDark ? 0.14 : 0.28);
    }
    // Производные токены для кнопок, чипов и карточек в стиле Liquid Glass (без тяжёлого FBO на каждом элементе списка)
    readonly property color glassButtonTint: {
        const base = isDark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0.98, 0.98, 0.99, 1);
        const tinted = hasActiveTrack ? mix(base, primary, isDark ? 0.22 : 0.14) : base;
        return alpha(tinted, isDark ? 0.10 : 0.48);
    }
    readonly property color glassButtonHover: {
        const base = isDark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(1, 1, 1, 1);
        const tinted = hasActiveTrack ? mix(base, primary, isDark ? 0.26 : 0.18) : base;
        return alpha(tinted, isDark ? 0.18 : 0.68);
    }
    readonly property color glassButtonPressed: {
        const base = isDark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0.92, 0.92, 0.95, 1);
        const tinted = hasActiveTrack ? mix(base, primary, isDark ? 0.18 : 0.12) : base;
        return alpha(tinted, isDark ? 0.07 : 0.36);
    }
    // Акцентное жидкое стекло для основных кнопок ("filled") в стиле меню и панели плеера
    readonly property color glassFilledBg: {
        const base = hasActiveTrack ? mix(primary, isDark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0.96, 0.96, 0.98, 1), isDark ? 0.14 : 0.06) : primary;
        return alpha(base, isDark ? 0.48 : 0.80);
    }
    readonly property color glassFilledHover: {
        const base = hasActiveTrack ? mix(primary, Qt.rgba(1, 1, 1, 1), isDark ? 0.22 : 0.10) : mix(primary, Qt.rgba(1, 1, 1, 1), 0.12);
        return alpha(base, isDark ? 0.62 : 0.90);
    }
    readonly property color glassFilledPressed: {
        const base = hasActiveTrack ? mix(primary, Qt.rgba(0, 0, 0, 1), 0.08) : mix(primary, Qt.rgba(0, 0, 0, 1), 0.10);
        return alpha(base, isDark ? 0.38 : 0.72);
    }
    readonly property color glassFilledBorder: {
        const base = mix(primary, Qt.rgba(1, 1, 1, 1), isDark ? 0.48 : 0.32);
        return alpha(base, isDark ? 0.46 : 0.56);
    }
    readonly property color glassFilledText: contrastText(mix(surface, Qt.rgba(glassFilledBg.r, glassFilledBg.g, glassFilledBg.b, 1), glassFilledBg.a))
    readonly property color glassCardFill: {
        const base = isDark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(1, 1, 1, 1);
        const tinted = hasActiveTrack ? mix(base, primary, isDark ? 0.22 : 0.14) : base;
        return alpha(tinted, isDark ? 0.08 : 0.44);
    }
    readonly property color glassCardHover: {
        const base = isDark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(1, 1, 1, 1);
        const tinted = hasActiveTrack ? mix(base, primary, isDark ? 0.26 : 0.18) : base;
        return alpha(tinted, isDark ? 0.13 : 0.58);
    }
    readonly property color glassCardPressed: {
        const base = isDark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0.95, 0.95, 0.97, 1);
        return alpha(base, isDark ? 0.16 : 0.68);
    }
    readonly property color glassCardBorder: alpha(glassEdge, isDark ? 0.85 : 1.0)
    readonly property color glassCardBevel: alpha(glassHighlight, isDark ? 0.28 : 0.55)
    readonly property color glassTextPrimary: isDark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0.06, 0.06, 0.08, 1)
    readonly property color glassTextMuted: alpha(glassTextPrimary, 0.65)
    readonly property real glassTabStretch: 0.16
    readonly property real glassTabSquash: 0.50
    readonly property color glassFallbackTint: hasActiveTrack
        ? alpha(mix(surfaceContainerHighest, primary, isDark ? 0.16 : 0.12), AppearanceSettings.glassOpacity)
        : alpha(surfaceContainerHighest, AppearanceSettings.glassOpacity)
}
