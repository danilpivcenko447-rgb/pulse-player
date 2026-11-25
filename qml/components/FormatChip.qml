import QtQuick
import QtQuick.Controls
import MusicPlayer

// Информационная плашка формата и качества аудио (в стиле Apple Music и BitChord)
Rectangle {
    id: root

    property string formatText: ""
    property var player: null
    property var spatialManager: null
    property bool compact: false
    property bool clickable: true

    signal clicked()

    // Распознавание Lossless и Hi-Res качества
    readonly property bool isLossless: (player && player.isLossless) ||
        /\b(FLAC|WAV|ALAC|APE|AIFF|WV|DSD|DSF|DFF|DSD64|DSD128|DSD256|LOSSLESS)\b/i.test(formatText)
    readonly property bool isHiRes: (player && player.isHiRes) ||
        /\b(HI-RES|24[\s-]?bit|96|192|88\.2|176\.4|DSD|DSF|DFF|DSD64|DSD128|DSD256)\b/i.test(formatText)
    readonly property bool isSpatial: spatialManager && spatialManager.enabled

    // Выбор иконки (аутентичная волна Apple Lossless или глиф Dolby Atmos из BitChord)
    readonly property string qualityIconName: {
        if (isHiRes || isLossless) return "lossless";
        if (isSpatial) return "dolby_atmos";
        return "audio_file";
    }

    // Текст для отображения в плашке (краткий для компактного бара, полный для развернутого вида)
    readonly property string displayText: {
        if (!formatText) return "";
        if (!compact) {
            var full = formatText;
            if (isSpatial) full += " • Пространственный звук";
            return full;
        }
        if (player && player.audioCodec) {
            var codec = player.audioCodec;
            if (isHiRes) return "Hi-Res • " + codec;
            if (isLossless) return "Lossless • " + codec;
            if (isSpatial) return "Spatial • " + codec;
            if (player.bitrate > 0) return codec + " • " + player.bitrate + "k";
            return codec;
        }
        var parts = formatText.split("•");
        if (parts.length >= 3) {
            return parts[2].trim() + " • " + parts[0].trim();
        }
        return formatText;
    }

    visible: formatText !== ""
    implicitHeight: compact ? 22 : 28
    implicitWidth: chipRow.implicitWidth + (compact ? 16 : 24)
    radius: Theme.radiusPill

    // Подложка: нейтральное матовое стекло Liquid Glass (без окрашивания в цвет обложки)
    color: chipMouse.containsMouse
        ? Qt.rgba(255, 255, 255, 0.16)
        : Qt.rgba(255, 255, 255, 0.08)

    border.width: 1
    border.color: chipMouse.containsMouse
        ? Qt.rgba(255, 255, 255, 0.28)
        : Qt.rgba(255, 255, 255, 0.14)

    scale: chipMouse.pressed ? 0.95 : (chipMouse.containsMouse ? 1.03 : 1.0)
    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: Theme.animFast } }
    Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

    Row {
        id: chipRow
        anchors.centerIn: parent
        spacing: compact ? 5 : 7

        // Иконка формата / качества (Apple Lossless Wave или Dolby Atmos)
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            name: root.qualityIconName
            width: (name === "lossless" || name === "dolby_atmos") ? (root.compact ? 18 : 23) : (root.compact ? 12 : 14)
            height: (name === "lossless" || name === "dolby_atmos") ? (root.compact ? 10 : 13) : (root.compact ? 12 : 14)
            size: root.compact ? 12 : 14
            color: "#FFFFFF"
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.displayText
            font.family: Theme.fontFamily
            font.pixelSize: root.compact ? 10 : Theme.fontCaption
            font.bold: true
            font.letterSpacing: root.compact ? 0.3 : 0
            color: chipMouse.containsMouse ? "#FFFFFF" : Qt.rgba(255, 255, 255, 0.88)
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    MouseArea {
        id: chipMouse
        anchors.fill: parent
        enabled: root.clickable
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    ExpressiveToolTip {
        visible: chipMouse.containsMouse
        text: {
            var tip = root.formatText;
            if (root.player) {
                if (root.player.channels > 0) {
                    tip += (root.player.channels === 2 ? " • Стерео" : (root.player.channels === 1 ? " • Моно" : (" • " + root.player.channels + " канала")));
                }
                if (root.player.hasReplayGain) {
                    tip += "\nReplayGain: " + (root.player.replayGainDb > 0 ? "+" : "") + root.player.replayGainDb.toFixed(1) + " dB";
                }
            }
            if (root.isSpatial && root.spatialManager) {
                tip += "\n" + qsTr("Пространственный звук: %1").arg(root.spatialManager.currentModeName || qsTr("Включен"));
            }
            tip += "\n" + qsTr("Нажмите для подробных свойств аудиофайла");
            return tip;
        }
    }
}
