pragma Singleton
import QtQuick

QtObject {
    id: theme

    // Цветовая палитра тёмной темы (Material 3 / PixelPlayer)
    readonly property color background: "#121212"
    readonly property color surface: "#181818"
    readonly property color surfaceVariant: "#202020"
    readonly property color surfaceHover: "#282828"
    readonly property color surfaceActive: "#333333"
    readonly property color card: "#181818"
    readonly property color cardBorder: "#282828"
    readonly property color border: "#282828"
    readonly property color borderLight: "#3A3A3A"
    readonly property color divider: "#242424"

    // Акцентный цвет
    property color accent: "#8A70D6"
    readonly property color accentHover: Qt.lighter(accent, 1.15)
    readonly property color accentPressed: Qt.darker(accent, 1.25)
    readonly property color accentDim: Qt.rgba(accent.r, accent.g, accent.b, 0.18)

    // Текстовые цвета разного уровня контраста
    readonly property color textPrimary: "#FFFFFF"
    readonly property color textSecondary: "#A8A8A8"
    readonly property color textTertiary: "#6C6C6C"

    // Радиусы скругления
    readonly property real radiusSmall: 6
    readonly property real radiusMedium: 10
    readonly property real radiusLarge: 14
    readonly property real radiusCard: 16
    readonly property real radiusPill: 999

    // Длительности анимаций (200-350 мс согласно требованиям)
    readonly property int animFast: 180
    readonly property int animNormal: 250
    readonly property int animSlow: 350

    // Размеры шрифтов
    readonly property int fontCaption: 11
    readonly property int fontBody: 13
    readonly property int fontSubtitle: 15
    readonly property int fontTitle: 18
    readonly property int fontHeader: 22
}
