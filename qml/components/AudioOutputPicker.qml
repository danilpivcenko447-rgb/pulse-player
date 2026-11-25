import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

// Всплывающее окно выбора аудиоустройства вывода (Apple Music / BitChord AudioOutputSheet)
Popup {
    id: root

    property var player: null
    property var wasapiManager: null

    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    dim: true

    Overlay.modal: Rectangle {
        color: Qt.rgba(0, 0, 0, 0.45)
        Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
    }

    implicitWidth: Math.min(420, (Overlay.overlay ? Overlay.overlay.width - 32 : 420))
    implicitHeight: Math.min(540, contentCol.implicitHeight + 40)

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
                color: Qt.rgba(1, 1, 1, 0.25)
            }

            // Индикатор WASAPI Exclusive (Бит-в-бит)
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 36
                radius: 10
                visible: !!(root.wasapiManager && root.wasapiManager.exclusiveEnabled)
                color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.16)
                border.width: 1
                border.color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.35)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 8

                    Icon {
                        name: "diamond"
                        size: 16
                        color: Theme.primary
                    }

                    Text {
                        Layout.fillWidth: true
                        text: qsTr("WASAPI Exclusive: Прямой вывод (Бит-в-бит)")
                        font.family: Theme.fontDisplay
                        font.pixelSize: 11
                        font.bold: true
                        color: Theme.primary
                        elide: Text.ElideRight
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

            // Список устройств
            ScrollView {
                Layout.fillWidth: true
                Layout.maximumHeight: 320
                Layout.preferredHeight: deviceListCol.implicitHeight
                clip: true
                ScrollBar.vertical: ScrollBar { active: true }

                ColumnLayout {
                    id: deviceListCol
                    width: parent.width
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
                                ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.18)
                                : (isHovered ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(1, 1, 1, 0.03))
                            border.color: isSelected
                                ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.45)
                                : (isHovered ? Qt.rgba(1, 1, 1, 0.12) : "transparent")
                            border.width: 1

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
                                        ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.28)
                                        : Qt.rgba(1, 1, 1, 0.08)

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
                                        text: deviceDelegate.isSelected
                                            ? qsTr("Воспроизводится сейчас")
                                            : (modelData.isDefault ? qsTr("Системное по умолчанию") : qsTr("Доступно"))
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

            // Кнопка возврата к системному аудиовыходу по умолчанию
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 38
                radius: 12
                color: defaultMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(1, 1, 1, 0.03)
                border.color: Qt.rgba(1, 1, 1, 0.08)
                border.width: 1

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 8

                    Icon {
                        name: "restart_alt"
                        size: 15
                        color: Theme.textSecondary
                    }

                    Text {
                        text: qsTr("Использовать системное устройство по умолчанию")
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: Theme.textSecondary
                    }
                }

                MouseArea {
                    id: defaultMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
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
}
