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

    // Текстовые роли (onSurface) с выверенным контрастом Material 3:
    // onSurface: тон 90 (не #FFFFFF, мягкая тонировка, контраст около 7:1-14:1 к поверхностям для заголовков)
    readonly property color onSurface: PaletteExtractor.onSurface
    // onSurfaceVariant: тон 80 (контраст основного текста > 4.5:1)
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

    // Текстовые цвета разного уровня контраста:
    // textPrimary — мягкий тонированный тон 90 (не чистый #FFFFFF)
    readonly property color textPrimary: onSurface
    // textSecondary — тон 80 (контраст > 4.5:1)
    readonly property color textSecondary: onSurfaceVariant
    readonly property color textTertiary: outline

    // ================== РАДИУСЫ СКРУГЛЕНИЯ ==================
    readonly property real radiusSmall: 6
    readonly property real radiusMedium: 10
    readonly property real radiusLarge: 14
    readonly property real radiusCard: 16
    readonly property real radiusPill: 999

    // ================== ДЛИТЕЛЬНОСТИ АНИМАЦИЙ ==================
    readonly property int animFast: 180
    readonly property int animNormal: 250
    readonly property int animSlow: 350

    // ================== РАЗМЕРЫ ШРИФТОВ ==================
    readonly property int fontCaption: 11
    readonly property int fontBody: 13
    readonly property int fontSubtitle: 15
    readonly property int fontTitle: 18
    readonly property int fontHeader: 22
}
