import QtQuick
import QtQuick.Effects
import MusicPlayer

// Аутентичный Apple Music / BitChord Liquid Mesh Gradient фон:
// Создаёт живое, «дышащее» окружение из палитры текущей обложки альбома.
// Многослойные световые волны (Mesh Blobs) органично переливаются,
// дрейфуют по экрану и пульсируют в такт музыке.
Item {
    id: root

    property var player: null
    property bool active: false
    property real intensity: 1.0
    property real scrimOpacity: 1.0
    property string trackKey: (player && player.currentFilePath) ? player.currentFilePath : ""

    // 5 цветов палитры берутся НАПРЯМУЮ из PaletteExtractor обложки текущего альбома
    property color color0: Theme.primary
    property color color1: Theme.secondary
    property color color2: Theme.tertiary
    property color color3: Theme.primaryContainer
    property color color4: Theme.secondaryContainer
    property color baseColor: Theme.isDark ? Qt.darker(Theme.surface, 1.25) : Qt.lighter(Theme.surface, 1.05)

    // Заморозка эффектов, шейдеров и таймеров при сворачивании или неактивности
    readonly property bool isFrozen: !root.active || !root.visible || !!(root.player && root.player.windowMinimized)

    // ================== ЧАСЫ ОРГАНИЧЕСКОГО ДВИЖЕНИЯ ==================
    // phase: непрерывный линейный дрейф световых пятен
    property real phase: 0.0

    SequentialAnimation {
        id: driftAnimation
        running: !root.isFrozen && Theme.animationsEnabled
        loops: Animation.Infinite
        NumberAnimation {
            target: root
            property: "phase"
            from: 0.0
            to: 62.83185 // 20 * PI
            duration: 65000 // 65 секунд на полный неповторяющийся цикл
            easing.type: Easing.Linear
        }
    }

    // breathe: мягкое дыхание и реакция на ритм (пульсация во время воспроизведения)
    property real breathe: 1.0
    property bool isPlayingNow: !!(root.player && root.player.isPlaying)

    SequentialAnimation {
        id: breatheAnimation
        running: !root.isFrozen && Theme.animationsEnabled && root.isPlayingNow
        loops: Animation.Infinite
        NumberAnimation {
            target: root
            property: "breathe"
            from: 0.94
            to: 1.07
            duration: 2700
            easing.type: Easing.InOutSine
        }
        NumberAnimation {
            target: root
            property: "breathe"
            from: 1.07
            to: 0.94
            duration: 2700
            easing.type: Easing.InOutSine
        }
    }

    // При паузе плавно возвращаем дыхание в 1.0
    Behavior on breathe {
        enabled: !root.isPlayingNow
        NumberAnimation { duration: 800; easing.type: Easing.OutQuad }
    }

    // ================== СЛОЙ 0: ГЛУБОКАЯ ТЁМНАЯ ПОДЛОЖКА ==================
    Rectangle {
        anchors.fill: parent
        color: root.baseColor
    }

    // ================== СЛОЙ 1: ЖИВЫЕ ОРГАНИЧЕСКИЕ СВЕТОВЫЕ ВОЛНЫ (MESH BLOBS) ==================
    // Аппаратно-ускоренные через GPU MultiEffect размытые световые эллипсы,
    // создающие текущий градиент жидкого света
    Item {
        id: orbsLayer
        anchors.fill: parent
        opacity: 0.88 * root.intensity
        layer.enabled: !root.isFrozen
        // Живой градиент полностью размыт — рендер в 1/4 разрешения экономит десятки МБ видеопамяти/ОЗУ
        layer.textureSize: Qt.size(Math.max(128, Math.round(width / 4)), Math.max(128, Math.round(height / 4)))
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 24
            blur: 1.0
        }

        // Пятно 1: Верх-слева (Основной акцентный цвет)
        Rectangle {
            width: Math.max(root.width * 0.72, 480)
            height: width
            radius: width / 2
            x: -width * 0.22 + (root.active ? 60 * Math.sin(root.phase * 0.9) : 0)
            y: -height * 0.20 + (root.active ? 45 * Math.cos(root.phase * 0.75) : 0)
            scale: (1.0 + 0.14 * Math.sin(root.phase * 1.2)) * root.breathe
            color: Theme.alpha(root.color0, 0.48)
        }

        // Пятно 2: Верх-справа (Вторичный цвет альбома)
        Rectangle {
            width: Math.max(root.width * 0.68, 440)
            height: width
            radius: width / 2
            x: root.width - width * 0.68 + (root.active ? 55 * Math.cos(root.phase * 0.8) : 0)
            y: -height * 0.05 + (root.active ? 50 * Math.sin(root.phase * 1.1) : 0)
            scale: (1.0 + 0.16 * Math.cos(root.phase * 0.95)) * root.breathe
            color: Theme.alpha(root.color1, 0.42)
        }

        // Пятно 3: Низ-слева / центр (Третичный тон)
        Rectangle {
            width: Math.max(root.width * 0.78, 520)
            height: width
            radius: width / 2
            x: -width * 0.10 + (root.active ? 65 * Math.sin(root.phase * 0.65 + 1.8) : 0)
            y: root.height - height * 0.62 + (root.active ? 42 * Math.cos(root.phase * 0.85 + 0.5) : 0)
            scale: (1.0 + 0.13 * Math.sin(root.phase * 0.7 + 2.0)) * root.breathe
            color: Theme.alpha(root.color2, 0.38)
        }

        // Пятно 4: Низ-справа (Теплый оттенок контейнера)
        Rectangle {
            width: Math.max(root.width * 0.70, 500)
            height: width
            radius: width / 2
            x: root.width - width * 0.52 + (root.active ? 48 * Math.cos(root.phase * 1.05 + 2.2) : 0)
            y: root.height - height * 0.55 + (root.active ? 52 * Math.sin(root.phase * 0.8 + 1.1) : 0)
            scale: (1.0 + 0.15 * Math.cos(root.phase * 1.15 + 1.0)) * root.breathe
            color: Theme.alpha(root.color3, 0.36)
        }

        // Пятно 5: Центр (Пульсирующее глубокое сердце палитры)
        Rectangle {
            width: Math.max(root.width * 0.55, 380)
            height: width
            radius: width / 2
            x: (root.width - width) / 2 + (root.active ? 32 * Math.sin(root.phase * 0.5 + 3.0) : 0)
            y: (root.height - height) / 2 + (root.active ? 30 * Math.cos(root.phase * 0.55 + 1.5) : 0)
            scale: 0.92 + (root.isPlayingNow ? 0.22 * (root.breathe - 1.0) * 3.0 : 0.0)
            color: Theme.alpha(root.color4, 0.32)
        }
    }

    // ================== СЛОЙ 2: АППАРАТНО РАЗМЫТАЯ ТЕКСТУРА ОБЛОЖКИ ==================
    // Передаёт уникальный хроматический рисунок оригинального арта
    Image {
        id: coverSourceImg
        anchors.fill: parent
        source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
        sourceSize: Qt.size(384, 384)
        fillMode: Image.PreserveAspectCrop
        visible: false
        smooth: true
        mipmap: false
    }

    MultiEffect {
        id: coverBlurEffect
        anchors.fill: parent
        source: coverSourceImg
        visible: !!(root.player && root.player.hasCover) && !root.isFrozen
        scale: 1.24 + 0.06 * (root.breathe - 1.0)
        x: root.active ? 18 * Math.sin(root.phase * 0.35) : 0
        y: root.active ? 14 * Math.cos(root.phase * 0.30) : 0
        rotation: root.active ? 2.2 * Math.sin(root.phase * 0.20) : 0
        blurEnabled: true
        blurMax: 88
        blur: 1.0
        saturation: 0.48
        brightness: -0.05
        opacity: 0.65 * root.intensity
    }

    // ================== СЛОЙ 3: ДИНАМИЧЕСКИЙ МЯГКИЙ БЛИК ==================
    Rectangle {
        anchors.fill: parent
        opacity: 0.14 * root.intensity
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.alpha(root.color0, 0.35) }
            GradientStop { position: 0.5; color: "transparent" }
            GradientStop { position: 1.0; color: Theme.alpha(root.color1, 0.30) }
        }
    }

    // ================== СЛОЙ 4: ЗАЩИТНАЯ ВУАЛЬ (APPLE MUSIC SCRIM) ==================
    // Гарантирует кристальную читаемость караоке-текста и элементов управления
    Rectangle {
        anchors.fill: parent
        opacity: root.scrimOpacity
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: Theme.isDark ? Qt.rgba(0.02, 0.02, 0.04, 0.46) : Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.42)
            }
            GradientStop {
                position: 0.28
                color: Theme.isDark ? Qt.rgba(0.02, 0.02, 0.04, 0.16) : Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.18)
            }
            GradientStop {
                position: 0.66
                color: Theme.isDark ? Qt.rgba(0.02, 0.02, 0.04, 0.32) : Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.36)
            }
            GradientStop {
                position: 1.0
                color: Theme.isDark ? Qt.rgba(0.02, 0.02, 0.04, 0.18) : Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.22)
            }
        }
    }
}
