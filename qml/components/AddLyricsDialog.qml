import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

// Диалог ручного добавления текста к треку (LRC или обычный текст)
Popup {
    id: root

    property var lyricsManager: null
    signal selectFileRequested()

    modal: true
    focus: true
    anchors.centerIn: parent
    width: Math.min(parent.width - 32, 540)
    height: Math.min(parent.height - 48, 520)
    padding: 0
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    dim: true

    Overlay.modal: Rectangle {
        color: Qt.rgba(0, 0, 0, 0.65)
        Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
    }

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.94; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutBack; easing.overshoot: 1.15 }
        }
    }

    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(150); easing.type: Easing.InCubic }
            NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: Theme.duration(150); easing.type: Easing.InCubic }
        }
    }

    background: Rectangle {
        radius: Theme.radiusLarge
        color: Theme.isDark ? Qt.rgba(20/255, 20/255, 26/255, 0.96) : Qt.rgba(252/255, 252/255, 255/255, 0.98)
        border.width: 1
        border.color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.14) : Qt.rgba(0, 0, 0, 0.12)

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Theme.alpha(Theme.primary, 0.05)
        }
    }

    contentItem: ColumnLayout {
        spacing: 0

        // Заголовок
        RowLayout {
            Layout.fillWidth: true
            Layout.margins: 18
            spacing: 12

            Icon {
                name: "edit"
                size: 22
                color: Theme.primary
            }

            Text {
                text: qsTr("Добавить текст песни")
                font.family: Theme.fontDisplay
                font.pixelSize: 18
                font.bold: true
                color: Theme.textPrimary
                Layout.fillWidth: true
            }

            IconButton {
                iconName: "close"
                variant: "standard"
                implicitWidth: 32
                implicitHeight: 32
                onClicked: root.close()
            }
        }

        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: Theme.divider
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: 18
            spacing: 14

            // Кнопка выбора локального .lrc файла
            Rectangle {
                Layout.fillWidth: true
                height: 48
                radius: 12
                color: fileBtnMouse.pressed ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.20)
                     : (fileBtnMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(1, 1, 1, 0.04))
                border.color: fileBtnMouse.containsMouse ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.5) : Qt.rgba(1, 1, 1, 0.10)
                border.width: 1

                MouseArea {
                    id: fileBtnMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.close();
                        root.selectFileRequested();
                    }
                }

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 10

                    Icon {
                        name: "folder_open"
                        size: 20
                        color: Theme.primary
                    }

                    Text {
                        text: qsTr("Выбрать готовый файл .lrc с диска...")
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                        font.bold: true
                        color: Theme.textPrimary
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.divider }
                Text { text: qsTr("или вставьте текст вручную"); font.pixelSize: 12; color: Theme.textTertiary }
                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.divider }
            }

            // Текстовое поле для вставки текста
            ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                TextArea {
                    id: lyricsInput
                    placeholderText: qsTr("Вставьте строки текста песни или синхронизированный LRC текст ([00:12.34] слова...)...")
                    placeholderTextColor: Theme.textTertiary
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    color: Theme.textPrimary
                    wrapMode: TextEdit.Wrap
                    selectByMouse: true

                    background: Rectangle {
                        radius: 12
                        color: Qt.rgba(0, 0, 0, 0.25)
                        border.color: lyricsInput.activeFocus ? Theme.primary : Qt.rgba(1, 1, 1, 0.10)
                        border.width: 1
                    }
                }
            }

            // Кнопки действий
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Item { Layout.fillWidth: true }

                ExpressiveButton {
                    text: qsTr("Отмена")
                    variant: "standard"
                    onClicked: {
                        lyricsInput.text = "";
                        root.close();
                    }
                }

                ExpressiveButton {
                    text: qsTr("Сохранить и применить")
                    variant: "filled"
                    enabled: lyricsInput.text.trim().length > 0
                    onClicked: {
                        if (root.lyricsManager) {
                            root.lyricsManager.setCustomLyricsText(lyricsInput.text);
                        }
                        lyricsInput.text = "";
                        root.close();
                    }
                }
            }
        }
    }
}
