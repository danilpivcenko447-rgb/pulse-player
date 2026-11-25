import QtQuick
import QtQuick.Controls
import MusicPlayer

ToolTip {
    id: tip

    delay: 500
    timeout: 4500
    topPadding: 6
    bottomPadding: 6
    leftPadding: 10
    rightPadding: 10

    enter: Transition {
        NumberAnimation {
            property: "opacity"
            from: 0.0
            to: 1.0
            duration: Theme.duration(140)
            easing.type: Easing.OutCubic
        }
    }

    exit: Transition {
        NumberAnimation {
            property: "opacity"
            from: 1.0
            to: 0.0
            duration: Theme.duration(100)
            easing.type: Easing.InCubic
        }
    }

    contentItem: Text {
        id: tipText
        text: tip.text
        width: Math.min(tipMetrics.width + 2, 280)
        wrapMode: Text.Wrap
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontCaption
        color: Theme.textPrimary
        verticalAlignment: Text.AlignVCenter

        TextMetrics {
            id: tipMetrics
            font: tipText.font
            text: tip.text
        }
    }

    background: Rectangle {
        radius: Theme.radiusSmall
        color: Qt.rgba(Theme.surfaceContainerHighest.r, Theme.surfaceContainerHighest.g, Theme.surfaceContainerHighest.b, 0.96)
        border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
        border.width: 1

        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: Math.max(0, Theme.radiusSmall - 1)
            color: "transparent"
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(255, 255, 255, 0.35)
            border.width: 1
        }
    }
}
