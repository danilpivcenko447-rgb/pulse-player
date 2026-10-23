pragma Singleton
import QtQuick
import MusicPlayer

QtObject {
    id: theme

    // ================== НАСТРОЙКИ И СОСТОЯНИЕ ТЕМЫ ==================
    // Режим темы: "dark", "light" или "system"
    property string themeMode: PaletteExtractor.themeMode
    onThemeModeChanged: {
        if (PaletteExtractor.themeMode !== themeMode) {
            PaletteExtractor.themeMode = themeMode;
        }
    }

    // Включена ли динамическая адаптация палитры под обложку альбома
    property bool dynamicColors: PaletteExtractor.dynamicColors
    onDynamicColorsChanged: {
        if (PaletteExtractor.dynamicColors !== dynamicColors) {
            PaletteExtractor.dynamicColors = dynamicColors;
        }
    }

    // Итоговое состояние: темная ли тема сейчас активна
    readonly property bool isDark: PaletteExtractor.effectiveIsDark
    readonly property bool systemIsDark: PaletteExtractor.systemIsDark

    // ================== ДИЗАЙН-ТОКЕНЫ MATERIAL 3 ==================
    // Анимация плавной смены цветов выполняется в C++ через PaletteExtractor (350 мс, OutCubic)
    readonly property color primary: PaletteExtractor.primary
    readonly property color onPrimary: PaletteExtractor.onPrimary
    readonly property color primaryContainer: PaletteExtractor.primaryContainer
    readonly property color onPrimaryContainer: PaletteExtractor.onPrimaryContainer

    readonly property color secondary: PaletteExtractor.secondary
    readonly property color secondaryContainer: PaletteExtractor.secondaryContainer
    readonly property color onSecondaryContainer: PaletteExtractor.onSecondaryContainer

    readonly property color tertiary: PaletteExtractor.tertiary

    readonly property color surface: PaletteExtractor.surface
    readonly property color surfaceContainerLow: PaletteExtractor.surfaceContainerLow
    readonly property color surfaceContainer: PaletteExtractor.surfaceContainer
    readonly property color surfaceContainerHigh: PaletteExtractor.surfaceContainerHigh
    readonly property color surfaceContainerHighest: PaletteExtractor.surfaceContainerHighest

    // Текстовые роли (onSurface) с высоким контрастом и надёжными fallback:
    readonly property color onSurface: PaletteExtractor.onSurface
    readonly property color onSurfaceVariant: PaletteExtractor.onSurfaceVariant
    readonly property color outline: PaletteExtractor.outline
    readonly property color outlineVariant: PaletteExtractor.outlineVariant

    // ================== СОВМЕСТИМОСТЬ С СУЩЕСТВУЮЩИМИ КОМПОНЕНТАМИ ==================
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
    readonly property color accentHover: Qt.lighter(primary, 1.15)
    readonly property color accentPressed: Qt.darker(primary, 1.25)
    readonly property color accentDim: primaryContainer

    // Текст на акцентных элементах (например, на круглой кнопке Play)
    readonly property color textOnAccent: onPrimary
    readonly property color onAccent: onPrimary

    // Текстовые цвета разного уровня контраста с гарантией читаемости:
    // textPrimary — чёткий, высококонтрастный читаемый текст
    readonly property color textPrimary: isDark ? (onSurface.r * 255 < 120 ? "#F0EDF6" : onSurface) : (onSurface.r * 255 > 150 ? "#1C1B1F" : onSurface)
    // textSecondary — читаемый контрастный вторичный текст (исполнители, метаданные)
    readonly property color textSecondary: isDark ? (onSurfaceVariant.r * 255 < 100 ? "#C8C5D0" : onSurfaceVariant) : (onSurfaceVariant.r * 255 > 170 ? "#49454E" : onSurfaceVariant)
    // textTertiary — третичный текст (подписи, время, разделители)
    readonly property color textTertiary: isDark ? (outline.r * 255 < 80 ? "#94909C" : outline) : (outline.r * 255 > 190 ? "#7A757F" : outline)

    // ================== РАДИУСЫ СКРУГЛЕНИЯ (MATERIAL 3 EXPRESSIVE) ==================
    readonly property real radiusSmall: 8
    readonly property real radiusMedium: 12
    readonly property real radiusLarge: 16
    readonly property real radiusCard: 24
    readonly property real radiusPill: 999

    // ================== ДЛИТЕЛЬНОСТИ АНИМАЦИЙ ==================
    readonly property int animFast: 150
    readonly property int animNormal: 250
    readonly property int animSlow: 400

    // ================== ШРИФТЫ ==================
    // Единый интерфейсный шрифт для всех элементов (заголовков, треков, кнопок и метаданных)
    readonly property string fontFamily: "Segoe UI, -apple-system, BlinkMacSystemFont, Roboto, sans-serif"
    readonly property string fontDisplay: fontFamily
    readonly property string fontBodyFamily: fontFamily

    // ================== РАЗМЕРЫ ШРИФТОВ ==================
    readonly property int fontCaption: 11
    readonly property int fontBody: 13
    readonly property int fontSubtitle: 15
    readonly property int fontTitle: 18
    readonly property int fontHeader: 22
}
