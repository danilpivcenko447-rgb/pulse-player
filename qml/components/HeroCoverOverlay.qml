import QtQuick
import MusicPlayer

// Плавный hero-перелёт обложки/фото поверх исчезающей сетки при открытии и закрытии альбома/исполнителя
Item {
    id: heroRoot

    property real progress: 0.0
    property rect originRect: Qt.rect(0, 0, 140, 140)
    property rect targetRect: Qt.rect(44, 96, 108, 108)
    property real startRadius: Theme.radiusLarge
    property real endRadius: Theme.radiusLarge
    property string coverSource: ""
    property string fallbackIcon: "album"
    property color accentGlowColor: Theme.primary

    z: 30
    visible: heroRoot.progress > 0.001 && heroRoot.progress < 0.998
    opacity: heroRoot.progress >= 0.995 ? 0.0 : 1.0

    readonly property real easeT: heroRoot.progress
    // sin^2 даёт нулевую скорость в точках t=0 и t=1 — полёт заканчивается абсолютно мягко без рывка
    readonly property real sinHalf: Math.sin(Math.max(0.0, Math.min(1.0, easeT)) * Math.PI)
    readonly property real midPulse: sinHalf * sinHalf
    readonly property real heroRadius: heroRoot.startRadius + (heroRoot.endRadius - heroRoot.startRadius) * easeT

    x: heroRoot.originRect.x + (heroRoot.targetRect.x - heroRoot.originRect.x) * easeT
    y: heroRoot.originRect.y + (heroRoot.targetRect.y - heroRoot.originRect.y) * easeT
    width: Math.max(20, heroRoot.originRect.width + (heroRoot.targetRect.width - heroRoot.originRect.width) * easeT)
    height: Math.max(20, heroRoot.originRect.height + (heroRoot.targetRect.height - heroRoot.originRect.height) * easeT)
    scale: 1.0 + 0.055 * midPulse

    // Мягкая тень, усиливающая фокус на обложке во время перехода
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: Math.round(8 * heroRoot.midPulse + 3)
        radius: heroRoot.heroRadius
        color: Qt.rgba(0, 0, 0, 0.42 * (0.25 + 0.75 * heroRoot.midPulse))
        z: 0
    }

    // Деликатное свечение акцента в пике полёта
    Rectangle {
        anchors.centerIn: parent
        width: parent.width + 8
        height: parent.height + 8
        radius: heroRoot.heroRadius + 3
        color: Qt.rgba(heroRoot.accentGlowColor.r, heroRoot.accentGlowColor.g, heroRoot.accentGlowColor.b, 0.24 * heroRoot.midPulse)
        visible: heroRoot.coverSource !== ""
        z: 0
    }

    Rectangle {
        anchors.fill: parent
        radius: heroRoot.heroRadius
        color: Theme.liquidGlass ? Theme.glassCardFill : Theme.surfaceContainerHighest
        clip: true
        z: 1

        RoundedImage {
            id: heroImg
            anchors.fill: parent
            radius: heroRoot.heroRadius
            source: heroRoot.coverSource
            sourceSize: Qt.size(360, 360)
            fillMode: Image.PreserveAspectCrop
            asynchronous: false
            smooth: true
            mipmap: true
            cache: true
            visible: hasValidImage
        }

        Icon {
            anchors.centerIn: parent
            name: heroRoot.fallbackIcon
            size: Math.max(28, Math.round(heroRoot.width * 0.34))
            color: Theme.glassTextMuted
            visible: !heroImg.hasValidImage
        }
    }
}
