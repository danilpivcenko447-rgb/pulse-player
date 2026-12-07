import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

// Всплывающее окно выбора аудиоустройства вывода (Apple Music / BitChord AudioOutputSheet)
Popup {
    id: root

    property var player: null
    property var wasapiManager: null
    property var eqManager: null

    signal openSignalPathRequested()

    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    dim: true

    Overlay.modal: Rectangle {
        color: Qt.rgba(0, 0, 0, 0.28)
        Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
    }

    implicitWidth: Math.min(500, (Overlay.overlay ? Overlay.overlay.width - 32 : 500))
    implicitHeight: Math.min(580, contentCol.implicitHeight + 36)

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.animFast; easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; from: 0.94; to: 1.0; duration: Theme.animFast; easing.type: Easing.OutCubic }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.animFast; easing.type: Easing.InCubic }
        NumberAnimation { property: "scale"; from: 1.0; to: 0.95; duration: Theme.animFast; easing.type: Easing.InCubic }
    }

    background: GlassSurface {
        radius: 22
        surfaceColor: Theme.surfaceContainerHigh
        elevationShadow: true
    }

    contentItem: Item {
        ColumnLayout {
            id: contentCol
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12

            // Верхний индикатор (Drag Handle)
            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 36
                implicitHeight: 4
                radius: 2
                color: Theme.alpha(Theme.glassTextPrimary, 0.25)
            }

            // Информационная строка текущего режима вывода (WASAPI Shared — системные звуки активны)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                visible: !!root.wasapiManager

                // Компактная строка активного формата вывода
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: statusRow.implicitHeight + 12
                    radius: 10
                    color: (root.wasapiManager && root.wasapiManager.exclusiveFallback)
                        ? Qt.rgba(1.0, 0.60, 0.15, 0.14)
                        : Theme.alpha(Theme.primary, Theme.isDark ? 0.10 : 0.08)
                    border.width: 1
                    border.color: (root.wasapiManager && root.wasapiManager.exclusiveFallback)
                        ? Qt.rgba(1.0, 0.60, 0.15, 0.35)
                        : Theme.alpha(Theme.primary, 0.22)

                    RowLayout {
                        id: statusRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Icon {
                            name: (root.wasapiManager && root.wasapiManager.exclusiveEnabled && !root.wasapiManager.exclusiveFallback)
                                ? "diamond"
                                : "info"
                            size: 14
                            color: (root.wasapiManager && root.wasapiManager.exclusiveFallback)
                                ? "#FF9800"
                                : ((root.wasapiManager && root.wasapiManager.exclusiveEnabled) ? Theme.primary : Theme.textSecondary)
                        }

                        Text {
                            Layout.fillWidth: true
                            text: root.wasapiManager
                                ? (root.wasapiManager.activeDriverText + " · " + root.wasapiManager.activeOutputFormatText)
                                : ""
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.bold: !!(root.wasapiManager && root.wasapiManager.exclusiveEnabled && !root.wasapiManager.exclusiveFallback)
                            color: (root.wasapiManager && root.wasapiManager.exclusiveFallback)
                                ? "#FF9800"
                                : Theme.textPrimary
                            wrapMode: Text.WordWrap
                        }

                        ExpressiveButton {
                            variant: "tonal"
                            implicitHeight: 26
                            cornerRadius: 8
                            text: qsTr("Поток")
                            onClicked: {
                                root.close();
                                root.openSignalPathRequested();
                            }
                        }
                    }
                }
            }

            // Заголовок и текущее устройство
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: qsTr("Аудиовыход")
                        font.family: Theme.fontDisplay
                        font.pixelSize: 18
                        font.bold: true
                        color: Theme.textPrimary
                    }

                    Text {
                        text: qsTr("Куда выводится звук плеера")
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: Theme.textSecondary
                    }
                }

                IconButton {
                    iconName: "close"
                    iconSize: 16
                    implicitWidth: 32
                    implicitHeight: 32
                    variant: "tonal"
                    tooltipText: qsTr("Закрыть")
                    onClicked: root.close()
                }
            }

            // Список устройств (ровный скролл без наползания на нижнюю кнопку)
            Flickable {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(248, deviceListCol.implicitHeight)
                Layout.maximumHeight: 248
                contentHeight: deviceListCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                ColumnLayout {
                    id: deviceListCol
                    width: parent.width - 4
                    spacing: 6

                    Repeater {
                        model: root.player ? root.player.audioDevices : []

                        delegate: Rectangle {
                            id: deviceDelegate
                            Layout.fillWidth: true
                            implicitHeight: 54
                            radius: 14

                            readonly property bool isSelected: !!modelData.isSelected
                            readonly property bool isHovered: mouseArea.containsMouse

                            color: isSelected
                                ? Theme.alpha(Theme.primary, Theme.isDark ? 0.22 : 0.18)
                                : (isHovered ? Theme.glassButtonHover : Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.05 : 0.04))
                            border.color: isSelected ? Theme.alpha(Theme.primary, 0.45) : "transparent"
                            border.width: isSelected ? 1 : 0

                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                            Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 14
                                spacing: 12

                                // Круглый контейнер иконки устройства (наушники / динамики / ЦАП)
                                Rectangle {
                                    implicitWidth: 38
                                    implicitHeight: 38
                                    radius: 19
                                    color: deviceDelegate.isSelected
                                        ? Theme.alpha(Theme.primary, 0.28)
                                        : Theme.glassButtonTint
                                    border.width: 0

                                    Icon {
                                        anchors.centerIn: parent
                                        name: modelData.iconName || "output_speaker"
                                        size: 20
                                        color: deviceDelegate.isSelected ? Theme.primary : Theme.textPrimary
                                    }
                                }

                                // Название и статус
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    Text {
                                        text: modelData.name || qsTr("Аудиоустройство")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        font.bold: deviceDelegate.isSelected
                                        color: Theme.textPrimary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        readonly property string driverBadge: {
                                            var _ver = root.wasapiManager ? root.wasapiManager.deviceProfileVersion : 0;
                                            var _en = root.wasapiManager ? root.wasapiManager.deviceProfilesEnabled : false;
                                            if (!root.wasapiManager || !_en || !modelData.id) return "";
                                            return root.wasapiManager.deviceDriverLabel(modelData.id);
                                        }
                                        readonly property string eqBadge: {
                                            var _en = root.eqManager ? (root.eqManager.deviceProfilesEnabled && root.eqManager.enabled) : false;
                                            var _pr = root.eqManager ? root.eqManager.currentPreset : "";
                                            var _ae = root.eqManager ? root.eqManager.autoEqName : "";
                                            var _cf = root.eqManager ? root.eqManager.crossfeedEnabled : false;
                                            if (!root.eqManager || !root.eqManager.deviceProfilesEnabled || !modelData.id) return "";
                                            return root.eqManager.deviceEqSummary(modelData.id);
                                        }
                                        text: {
                                            var base = deviceDelegate.isSelected
                                                ? qsTr("Воспроизводится сейчас")
                                                : (modelData.isDefault ? qsTr("Системное по умолчанию") : qsTr("Доступно"));
                                            var extras = [];
                                            if (driverBadge) extras.push(driverBadge);
                                            if (eqBadge) extras.push(eqBadge);
                                            return extras.length > 0 ? (base + " · " + extras.join(" · ")) : base;
                                        }
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: deviceDelegate.isSelected ? Theme.primary : Theme.textSecondary
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                // Галочка выбора
                                Icon {
                                    visible: deviceDelegate.isSelected
                                    name: "check"
                                    size: 18
                                    color: Theme.primary
                                }
                            }

                            MouseArea {
                                id: mouseArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.player && modelData.id) {
                                        root.player.selectAudioDevice(modelData.id);
                                    }
                                    root.close();
                                }
                            }
                        }
                    }
                }
            }

            // Кнопка возврата к системному аудиовыходу по умолчанию (единый стиль кнопок Pulse)
            ExpressiveButton {
                Layout.fillWidth: true
                implicitHeight: 38
                cornerRadius: 12
                variant: "tonal"
                iconName: "restart_alt"
                iconSize: 15
                text: qsTr("Использовать системное устройство по умолчанию")
                onClicked: {
                    if (root.player) {
                        root.player.selectDefaultAudioDevice();
                    }
                    root.close();
                }
            }
        }
    }
}
