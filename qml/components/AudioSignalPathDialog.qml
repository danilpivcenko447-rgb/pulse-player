import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

// Визуальный диалог полного пути аудиосигнала (Декодер -> Ресемплер -> DSP -> Квантование -> Выход)
Popup {
    id: root

    property var player: null
    property var eqManager: null
    property var spatialManager: null
    property var wasapiManager: null

    signal openEqualizerRequested()
    signal openOutputSettingsRequested()
    signal openTrackPropertiesRequested()

    anchors.centerIn: Overlay.overlay
    modal: true
    focus: true
    dim: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    padding: 20
    width: Math.min(580, Overlay.overlay ? Overlay.overlay.width - 32 : 580)
    height: Math.min(spBodyCol.implicitHeight + spHeaderRow.implicitHeight + spActionsRow.implicitHeight + 76,
                     Overlay.overlay ? Overlay.overlay.height - 32 : 700)

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.animFast; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.94; to: 1.0; duration: Theme.animFast; easing.type: Easing.OutCubic }
        }
    }
    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.animFast; easing.type: Easing.InCubic }
            NumberAnimation { property: "scale"; from: 1.0; to: 0.95; duration: Theme.animFast; easing.type: Easing.InCubic }
        }
    }

    Overlay.modal: Rectangle {
        color: Qt.rgba(0, 0, 0, 0.52)
        Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
    }

    background: GlassSurface {
        radius: Theme.radiusCard
        surfaceColor: Theme.surfaceContainerHighest
        elevationShadow: true
    }

    readonly property bool isBitPerfectFlow: {
        if (!wasapiManager || !wasapiManager.exclusiveEnabled || wasapiManager.exclusiveFallback) return false;
        if (eqManager && (eqManager.enabled || eqManager.loudnessEnabled || eqManager.nightModeEnabled)) return false;
        if (spatialManager && spatialManager.enabled) return false;
        if (player && player.actualResampledRate > 0) return false;
        if (player && player.volume < 0.995) return false;
        return !!(player && player.hasTrack);
    }

    // Вспомогательный компонент одного звена пайплайна
    component PipelineNode: Item {
        id: nodeItem
        property string stepTitle: ""
        property string stepDetails: ""
        property string iconName: "equalizer"
        property bool activeNode: true
        property bool showConnectorBelow: true
        property color badgeColor: activeNode ? Theme.primary : Theme.textTertiary

        Layout.fillWidth: true
        implicitHeight: Math.max(nodeCard.implicitHeight + (showConnectorBelow ? 12 : 0), 56)

        // Вертикальная соединительная линия к следующему звену
        Rectangle {
            visible: nodeItem.showConnectorBelow
            x: 19
            y: 42
            width: 2
            height: Math.max(8, nodeItem.height - 34)
            radius: 1
            color: nodeItem.activeNode ? Theme.alpha(nodeItem.badgeColor, 0.35) : Theme.alpha(Theme.textTertiary, 0.18)
        }

        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 12

            // Круглый узел с иконкой
            Rectangle {
                Layout.preferredWidth: 40
                Layout.preferredHeight: 40
                Layout.alignment: Qt.AlignTop
                radius: 20
                color: nodeItem.activeNode
                    ? Theme.alpha(nodeItem.badgeColor, Theme.isDark ? 0.22 : 0.16)
                    : Theme.alpha(Theme.glassTextPrimary, 0.05)
                border.width: 1
                border.color: nodeItem.activeNode
                    ? Theme.alpha(nodeItem.badgeColor, 0.45)
                    : Theme.alpha(Theme.glassTextPrimary, 0.10)

                Icon {
                    anchors.centerIn: parent
                    name: nodeItem.iconName
                    size: 18
                    color: nodeItem.activeNode ? nodeItem.badgeColor : Theme.textTertiary
                }
            }

            // Карточка описания звена в едином стеклянном стиле Pulse
            Rectangle {
                id: nodeCard
                Layout.fillWidth: true
                implicitHeight: nodeTextCol.implicitHeight + 16
                radius: Theme.radiusMedium
                color: nodeItem.activeNode
                    ? Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.07 : 0.06)
                    : Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.03 : 0.025)
                border.width: 1
                border.color: nodeItem.activeNode
                    ? Theme.alpha(Theme.glassEdge, Theme.isDark ? 0.35 : 0.25)
                    : "transparent"
                opacity: nodeItem.activeNode ? 1.0 : 0.68

                ColumnLayout {
                    id: nodeTextCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 8
                    spacing: 2

                    Text {
                        text: nodeItem.stepTitle
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.fontCaption
                        font.bold: true
                        color: nodeItem.activeNode ? nodeItem.badgeColor : Theme.textSecondary
                        Layout.fillWidth: true
                    }

                    Text {
                        text: nodeItem.stepDetails
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        color: Theme.textPrimary
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }
                }
            }
        }
    }

    contentItem: ColumnLayout {
        clip: true
        spacing: 12

        // Заголовок
        RowLayout {
            id: spHeaderRow
            Layout.fillWidth: true
            spacing: 10

            Icon {
                name: "equalizer"
                size: 20
                color: Theme.primary
            }

            Text {
                text: qsTr("Поток аудио (Signal Path)")
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.fontTitle
                font.bold: true
                color: Theme.textPrimary
                Layout.fillWidth: true
            }

            Rectangle {
                implicitWidth: statusPillTxt.implicitWidth + 16
                implicitHeight: 24
                radius: Theme.radiusPill
                color: root.isBitPerfectFlow
                    ? Qt.rgba(0.13, 0.77, 0.37, 0.18)
                    : ((root.wasapiManager && root.wasapiManager.exclusiveEnabled && !root.wasapiManager.exclusiveFallback)
                        ? Theme.alpha(Theme.primary, 0.18)
                        : Theme.glassButtonTint)
                border.width: 1
                border.color: root.isBitPerfectFlow
                    ? Qt.rgba(0.13, 0.77, 0.37, 0.45)
                    : ((root.wasapiManager && root.wasapiManager.exclusiveEnabled && !root.wasapiManager.exclusiveFallback)
                        ? Theme.alpha(Theme.primary, 0.40)
                        : Theme.alpha(Theme.glassTextPrimary, 0.12))

                Text {
                    id: statusPillTxt
                    anchors.centerIn: parent
                    text: root.isBitPerfectFlow
                        ? qsTr("BIT-PERFECT")
                        : ((root.wasapiManager && root.wasapiManager.exclusiveEnabled && !root.wasapiManager.exclusiveFallback)
                            ? qsTr("EXCLUSIVE")
                            : qsTr("WASAPI SHARED"))
                    font.family: Theme.fontDisplay
                    font.pixelSize: 10
                    font.bold: true
                    color: root.isBitPerfectFlow
                        ? "#22C55E"
                        : ((root.wasapiManager && root.wasapiManager.exclusiveEnabled && !root.wasapiManager.exclusiveFallback)
                            ? Theme.primary
                            : Theme.textSecondary)
                }
            }

            IconButton {
                iconName: "close"
                iconSize: 16
                implicitWidth: 30
                implicitHeight: 30
                variant: "tonal"
                onClicked: root.close()
            }
        }

        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: spBodyCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                id: spBodyCol
                width: parent.width
                spacing: 0

                // 1. Источник / Декодер
                PipelineNode {
                    iconName: (root.player && (root.player.isLossless || root.player.isHiRes)) ? "lossless" : "audio_file"
                    activeNode: !!(root.player && root.player.hasTrack)
                    badgeColor: (root.player && root.player.isHiRes) ? "#F59E0B" : Theme.primary
                    stepTitle: qsTr("1. Источник и декодер")
                    stepDetails: {
                        if (!root.player || !root.player.hasTrack) {
                            return qsTr("Нет активного трека");
                        }
                        var fmt = root.player.currentFormatInfo || qsTr("Аудиопоток");
                        var mem = root.player.isMemoryLoaded
                            ? qsTr(" · Memory Play (%1 МБ RAM)").arg(root.player.memoryBufferMb.toFixed(1))
                            : "";
                        var rg = "";
                        if (root.player.replayGainEnabled) {
                            if (root.player.hasReplayGain) {
                                var rgModeTxt = root.player.replayGainMode === 1 ? qsTr("Альбом") : qsTr("Трек");
                                rg = qsTr(" · RG (%1 %2 dB)").arg(rgModeTxt).arg(root.player.replayGainDb.toFixed(1));
                            } else if (Math.abs(root.player.replayGainFallbackPreampDb) > 0.05) {
                                rg = qsTr(" · Fallback Preamp %1 dB").arg(root.player.replayGainFallbackPreampDb.toFixed(1));
                            }
                        }
                        return fmt + mem + rg;
                    }
                }

                // 2. Ресемплер
                PipelineNode {
                    iconName: "refresh"
                    activeNode: !!(root.player && root.player.actualResampledRate > 0)
                    stepTitle: qsTr("2. Ресемплер (Kaiser Sinc 24-tap)")
                    stepDetails: {
                        if (root.player && root.player.actualResampledRate > 0 && root.player.sampleRate > 0) {
                            return qsTr("%1 кГц → %2 кГц (256 фаз)").arg((root.player.sampleRate / 1000.0).toFixed(1).replace(/\.0$/, "")).arg((root.player.actualResampledRate / 1000.0).toFixed(1).replace(/\.0$/, ""));
                        }
                        if (root.wasapiManager && root.wasapiManager.targetSampleRate === -1) {
                            return qsTr("Авто (без изменений, частота поддерживается ЦАП)");
                        }
                        return qsTr("Байпас · нативная частота трека");
                    }
                }

                // 3. Эквалайзер и DSP
                PipelineNode {
                    iconName: "equalizer"
                    activeNode: !!(root.eqManager && (root.eqManager.enabled || root.eqManager.loudnessEnabled || root.eqManager.nightModeEnabled || root.eqManager.warmthEnabled || root.eqManager.subHarmonicEnabled)) || !!(root.spatialManager && root.spatialManager.enabled)
                    stepTitle: qsTr("3. Эквалайзер и DSP (64-bit / True-Peak 2×)")
                    stepDetails: {
                        var parts = [];
                        if (root.eqManager && root.eqManager.enabled) {
                            parts.push(qsTr("GEQ: %1").arg(root.eqManager.currentPreset));
                            if (root.eqManager.hasAutoEq) {
                                parts.push(qsTr("PEQ (%1)").arg(root.eqManager.autoEqBandCount));
                            }
                            if (Math.abs(root.eqManager.preamp) > 0.05) {
                                parts.push(qsTr("Preamp %1 dB").arg(root.eqManager.preamp.toFixed(1)));
                            }
                            if (root.eqManager.crossfeedEnabled) {
                                parts.push(qsTr("Crossfeed %1%").arg(Math.round(root.eqManager.crossfeedLevel * 100)));
                            }
                            if (root.eqManager.mono) parts.push(qsTr("Моно"));
                            if (root.eqManager.limiterEnabled) parts.push(qsTr("True-Peak лимитер"));
                        }
                        if (root.eqManager && root.eqManager.loudnessEnabled) parts.push(qsTr("Тонкомпенсация"));
                        if (root.eqManager && root.eqManager.nightModeEnabled) parts.push(qsTr("Ночной режим DRC"));
                        if (root.eqManager && root.eqManager.warmthEnabled) parts.push(qsTr("Ламповое тепло %1%").arg(Math.round(root.eqManager.warmthLevel * 100)));
                        if (root.eqManager && root.eqManager.subHarmonicEnabled) parts.push(qsTr("Суб-гармоники %1%").arg(Math.round(root.eqManager.subHarmonicLevel * 100)));
                        if (root.spatialManager && root.spatialManager.enabled) {
                            parts.push(qsTr("Spatial: %1").arg(root.spatialManager.modeName));
                        }
                        return parts.length > 0 ? parts.join(" · ") : qsTr("Байпас · обработка отключена");
                    }
                }

                // 4. Квантование и Dither
                PipelineNode {
                    iconName: "diamond"
                    activeNode: !!(root.wasapiManager && root.wasapiManager.exclusiveEnabled && !root.wasapiManager.exclusiveFallback)
                    badgeColor: root.isBitPerfectFlow ? "#22C55E" : Theme.primary
                    stepTitle: qsTr("4. Квантование и Dither")
                    stepDetails: {
                        if (!root.wasapiManager || !root.wasapiManager.exclusiveEnabled || root.wasapiManager.exclusiveFallback) {
                            return qsTr("Управляется системным микшером Windows");
                        }
                        var fmtText = root.wasapiManager.targetSampleFormatText;
                        var dither = root.wasapiManager.ditherEnabled ? qsTr("TPDF Dither Вкл") : qsTr("Без дизеринга");
                        var volTxt = (root.player && root.player.volume < 0.995)
                            ? qsTr(" · Громкость %1%").arg(Math.round(root.player.volume * 100))
                            : qsTr(" · Громкость 100%");
                        return qsTr("Цель: %1 · %2%3").arg(fmtText, dither, volTxt);
                    }
                }

                // 5. Аппаратный аудиовыход
                PipelineNode {
                    iconName: (root.player && root.player.currentAudioDeviceIcon) ? root.player.currentAudioDeviceIcon : "output_speaker"
                    activeNode: true
                    showConnectorBelow: false
                    badgeColor: (root.wasapiManager && root.wasapiManager.exclusiveFallback)
                        ? "#FF9800"
                        : (root.isBitPerfectFlow ? "#22C55E" : Theme.primary)
                    stepTitle: qsTr("5. Устройство вывода")
                    stepDetails: {
                        var dev = (root.player && root.player.currentAudioDeviceName)
                            ? root.player.currentAudioDeviceName
                            : qsTr("Системное устройство");
                        if (root.wasapiManager) {
                            return dev + " — " + root.wasapiManager.activeDriverText + " (" + root.wasapiManager.activeOutputFormatText + ")";
                        }
                        return dev;
                    }
                }
            }
        }

        // Кнопки быстрого перехода (адаптивный перенос исключает вылезание за правый край)
        RowLayout {
            id: spActionsRow
            Layout.fillWidth: true
            spacing: 8

            Flow {
                Layout.fillWidth: true
                spacing: 8

                ExpressiveButton {
                    variant: "tonal"
                    iconName: "tune"
                    text: qsTr("Эквалайзер")
                    onClicked: {
                        root.close();
                        root.openEqualizerRequested();
                    }
                }

                ExpressiveButton {
                    variant: "tonal"
                    iconName: "settings"
                    text: qsTr("Вывод")
                    onClicked: {
                        root.close();
                        root.openOutputSettingsRequested();
                    }
                }

                ExpressiveButton {
                    variant: "tonal"
                    iconName: "info"
                    text: qsTr("Файл")
                    visible: !!(root.player && root.player.hasTrack)
                    onClicked: {
                        root.close();
                        root.openTrackPropertiesRequested();
                    }
                }
            }

            ExpressiveButton {
                variant: "filled"
                text: qsTr("Закрыть")
                onClicked: root.close()
            }
        }
    }
}
