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
            to: 62.83185307179586 // ровно 20 * PI для бесшовного зацикливания
            duration: 65000 // 65 секунд на полный бесшовный цикл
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

    // ================== СЛОЙ 1: МЯГКИЙ MESH-ГРАДИЕНТ (КОГДА НЕТ ОБЛОЖКИ) ==================
    // Рендерится в низком разрешении (160x120) с большим радиусом размытия,
    // чтобы границы пятен полностью растворялись без эффекта «кружков»
    Item {
        id: orbsLayer
        anchors.fill: parent
        visible: !(root.player && root.player.hasCover)
        opacity: 0.88 * root.intensity
        layer.enabled: !root.isFrozen
        layer.textureSize: Qt.size(160, 120)
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 52
            blurMultiplier: 1.8
            blur: 1.0
        }

        // Волна 1: Верх-слева (Основной акцентный цвет)
        Rectangle {
            width: Math.max(root.width * 0.82, 520)
            height: width * 0.78
            radius: height / 2
            x: -width * 0.25 + (root.active ? 60 * Math.sin(root.phase * 0.9) : 0)
            y: -height * 0.22 + (root.active ? 45 * Math.cos(root.phase * 0.7) : 0)
            scale: (1.0 + 0.14 * Math.sin(root.phase * 1.2)) * root.breathe
            color: Theme.alpha(root.color0, 0.44)
        }

        // Волна 2: Верх-справа (Вторичный цвет альбома)
        Rectangle {
            width: Math.max(root.width * 0.76, 480)
            height: width * 0.80
            radius: height / 2
            x: root.width - width * 0.65 + (root.active ? 55 * Math.cos(root.phase * 0.8) : 0)
            y: -height * 0.08 + (root.active ? 50 * Math.sin(root.phase * 1.1) : 0)
            scale: (1.0 + 0.16 * Math.cos(root.phase * 0.9)) * root.breathe
            color: Theme.alpha(root.color1, 0.38)
        }

        // Волна 3: Низ-слева (Третичный тон)
        Rectangle {
            width: Math.max(root.width * 0.86, 560)
            height: width * 0.76
            radius: height / 2
            x: -width * 0.15 + (root.active ? 65 * Math.sin(root.phase * 0.6 + 1.8) : 0)
            y: root.height - height * 0.60 + (root.active ? 42 * Math.cos(root.phase * 0.8 + 0.5) : 0)
            scale: (1.0 + 0.13 * Math.sin(root.phase * 0.7 + 2.0)) * root.breathe
            color: Theme.alpha(root.color2, 0.34)
        }

        // Волна 4: Низ-справа (Глубокий оттенок контейнера)
        Rectangle {
            width: Math.max(root.width * 0.78, 520)
            height: width * 0.82
            radius: height / 2
            x: root.width - width * 0.50 + (root.active ? 48 * Math.cos(root.phase * 1.0 + 2.2) : 0)
            y: root.height - height * 0.52 + (root.active ? 52 * Math.sin(root.phase * 0.8 + 1.1) : 0)
            scale: (1.0 + 0.15 * Math.cos(root.phase * 1.1 + 1.0)) * root.breathe
            color: Theme.alpha(root.color3, 0.34)
        }

        // Волна 5: Центральное свечение
        Rectangle {
            width: Math.max(root.width * 0.65, 420)
            height: width * 0.75
            radius: height / 2
            x: (root.width - width) / 2 + (root.active ? 32 * Math.sin(root.phase * 0.5 + 3.0) : 0)
            y: (root.height - height) / 2 + (root.active ? 30 * Math.cos(root.phase * 0.6 + 1.5) : 0)
            scale: 0.95 + (root.isPlayingNow ? 0.20 * (root.breathe - 1.0) * 3.0 : 0.0)
            color: Theme.alpha(root.color4, 0.28)
        }
    }

    // ================== СЛОЙ 2: ОРГАНИЧЕСКИЙ «ЖИДКИЙ» ПОТОК ИЗ ОБЛОЖКИ ==================
    // Два встречно-дрейфующих слоя самой обложки в одном низкоразмерном размытом буфере (256x256):
    // даёт плавное перетекание цветов в стиле Apple Music без геометрических кругов
    Item {
        id: liquidCoverCanvas
        anchors.fill: parent
        visible: !!(root.player && root.player.hasCover) && !root.isFrozen
        opacity: 0.88 * root.intensity
        clip: true
        layer.enabled: visible
        layer.textureSize: Qt.size(160, 160)
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 48
            blurMultiplier: 1.4
            blur: 1.0
            // Без искусственной накрутки насыщенности, чтобы серые/тёмные обложки с мелкими деталями не давали розовых пятен
            saturation: 0.0
            brightness: -0.06
        }

        // Основной слой обложки (медленный дрейф + мягкое дыхание)
        Image {
            id: coverLayerA
            anchors.fill: parent
            source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
            sourceSize: Qt.size(160, 160)
            fillMode: Image.PreserveAspectCrop
            smooth: true
            mipmap: false
            scale: 1.48 + 0.08 * (root.breathe - 1.0)
            x: root.active ? 42 * Math.sin(root.phase * 0.4) : 0
            y: root.active ? 34 * Math.cos(root.phase * 0.3) : 0
            rotation: root.active ? 10.0 * Math.sin(root.phase * 0.2) : 0
        }

        // Второй слой той же обложки (перевёрнут и смещён в противофазе для объёмного перетекания)
        Image {
            id: coverLayerB
            anchors.fill: parent
            source: coverLayerA.source
            sourceSize: Qt.size(160, 160)
            fillMode: Image.PreserveAspectCrop
            smooth: true
            mipmap: false
            opacity: 0.58
            scale: 1.74 + 0.10 * (root.breathe - 1.0)
            x: root.active ? -48 * Math.cos(root.phase * 0.3 + 0.8) : 0
            y: root.active ? -38 * Math.sin(root.phase * 0.2 + 1.2) : 0
            rotation: 180 + (root.active ? -14.0 * Math.cos(root.phase * 0.2 + 0.5) : 0)
        }
    }

    // ================== СЛОЙ 3: ДИНАМИЧЕСКИЙ МЯГКИЙ БЛИК ==================
    Rectangle {
        anchors.fill: parent
        opacity: 0.12 * root.intensity
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.alpha(root.color0, 0.30) }
            GradientStop { position: 0.5; color: "transparent" }
            GradientStop { position: 1.0; color: Theme.alpha(root.color1, 0.26) }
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
