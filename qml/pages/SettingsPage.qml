import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    required property var scanner
    required property var folderModel
    required property var eqManager
    required property var lyricsManager
    required property var statsManager
    required property var folderDialog
    required property var fileDialog
    required property var clearStatsConfirmDialog

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 14

        SectionHeader {
            Layout.fillWidth: true
            title: qsTr("Настройки")
            subtitle: qsTr("Внешний вид, библиотека, воспроизведение и интеграции")
        }

        Flickable {
            id: settingsFlickable
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: settingsContentCol.implicitHeight + 24
            boundsBehavior: Flickable.StopAtBounds

            ScrollBar.vertical: ScrollBar { active: settingsFlickable.moving || hovered }

            ColumnLayout {
                id: settingsContentCol
                width: settingsFlickable.width - (settingsFlickable.ScrollBar.vertical.visible ? 14 : 0)
                spacing: 16

                // Карточка 1: Внешний вид
                Card {
                    Layout.fillWidth: true
                    implicitHeight: appearanceCol.implicitHeight + 32
                    level: "high"

                    ColumnLayout {
                        id: appearanceCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 16
                        spacing: 14

                        Text {
                            text: qsTr("Оформление")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 17
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        Text {
                            text: qsTr("Выберите режим темы. При включённой динамической адаптации цвета плеера гармонично подстраиваются под обложку текущего трека.")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        // Режимы темы
                        RowLayout {
                            spacing: 8
                            Chip {
                                text: qsTr("Тёмная")
                                iconName: "dark_mode"
                                checked: Theme.themeMode === "dark"
                                onClicked: Theme.themeMode = "dark"
                            }
                            Chip {
                                text: qsTr("Светлая")
                                iconName: "light_mode"
                                checked: Theme.themeMode === "light"
                                onClicked: Theme.themeMode = "light"
                            }
                            Chip {
                                text: qsTr("Системная")
                                iconName: "devices"
                                checked: Theme.themeMode === "system"
                                onClicked: Theme.themeMode = "system"
                            }
                        }

                        // Динамические цвета
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    text: qsTr("Динамические цвета из обложки")
                                    font.pixelSize: Theme.fontBody
                                    font.bold: true
                                    color: Theme.textPrimary
                                }
                                Text {
                                    text: qsTr("Извлекать доминантный оттенок из обложки и адаптировать палитру")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                }
                            }

                            Switch {
                                Accessible.name: qsTr("Цвета из обложки")
                                checked: Theme.dynamicColors
                                onToggled: Theme.dynamicColors = checked
                            }
                        }

                        // Индикатор текущей палитры токенов
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                text: qsTr("Палитра:")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textTertiary
                            }

                            Repeater {
                                model: [
                                    { label: "Primary", col: Theme.primary },
                                    { label: "Secondary", col: Theme.secondary },
                                    { label: "Tertiary", col: Theme.tertiary },
                                    { label: "Container", col: Theme.primaryContainer },
                                    { label: "Surface", col: Theme.surface }
                                ]

                                Rectangle {
                                    width: 24
                                    height: 24
                                    radius: 12
                                    color: modelData.col

                                    ExpressiveToolTip {
                                        visible: swatchMouse.containsMouse
                                        text: modelData.label
                                        delay: 300
                                    }


                                    MouseArea {
                                        id: swatchMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                    }
                                }
                            }
                        }
                    }
                }

                Card {
                    Layout.fillWidth: true
                    implicitHeight: personalAppearance.implicitHeight + 40
                    level: "high"
                    AppearancePanel {
                        id: personalAppearance
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.margins: 20
                    }
                }
                // Карточка 2: Библиотека
                Card {
                    Layout.fillWidth: true
                    implicitHeight: libCol.implicitHeight + 32
                    level: "high"

                    ColumnLayout {
                        id: libCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 16
                        spacing: 14

                        Text {
                            text: qsTr("Музыкальная библиотека")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 17
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        Text {
                            text: qsTr("Добавляйте папки для постоянного сканирования или открывайте отдельные треки с диска.")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        RowLayout {
                            spacing: 8

                            ExpressiveButton {
                                variant: "filled"
                                iconName: "add"
                                text: qsTr("Добавить папку")
                                onClicked: folderDialog.open()
                            }

                            ExpressiveButton {
                                variant: "tonal"
                                iconName: "refresh"
                                text: qsTr("Пересканировать")
                                enabled: !scanner.isScanning && folderModel.count > 0
                                onClicked: scanner.rescanAll()
                            }

                            ExpressiveButton {
                                variant: "tonal"
                                iconName: "audio_file"
                                text: qsTr("Открыть аудиофайл...")
                                onClicked: fileDialog.open()
                            }
                        }
                    }
                }

                // Карточка 3: Звук и Crossfade
                Card {
                    Layout.fillWidth: true
                    implicitHeight: soundCol.implicitHeight + 32
                    level: "high"

                    ColumnLayout {
                        id: soundCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 16
                        spacing: 14

                        Text {
                            text: qsTr("Воспроизведение и звук")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 17
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: qsTr("Плавный переход между треками (Crossfade)")
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                color: Theme.textPrimary
                                Layout.fillWidth: true
                            }
                            Text {
                                text: player.crossfadeMs === 0 ? qsTr("Без перекрытия треков") : qsTr("Активен: %1 с").arg(player.crossfadeMs / 1000)
                                font.pixelSize: Theme.fontCaption
                                font.bold: true
                                color: Theme.primary
                            }
                        }

                        RowLayout {
                            spacing: 8
                            Repeater {
                                model: [
                                    { text: qsTr("Выкл"), val: 0 },
                                    { text: qsTr("1 с"), val: 1000 },
                                    { text: qsTr("2 с"), val: 2000 },
                                    { text: qsTr("3 с"), val: 3000 },
                                    { text: qsTr("4 с"), val: 4000 }
                                ]
                                Chip {
                                    text: modelData.text
                                    checked: player.crossfadeMs === modelData.val
                                    onClicked: player.crossfadeMs = modelData.val
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: Theme.divider
                        }

                        // Автоматическая нормализация громкости (ReplayGain / EBU R128)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    text: qsTr("Нормализация громкости (ReplayGain / EBU R128)")
                                    font.pixelSize: Theme.fontBody
                                    font.bold: true
                                    color: Theme.textPrimary
                                }
                                Text {
                                    text: qsTr("Выравнивает громкость разнородных треков на основе тегов без клиппинга")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                }
                            }

                            Switch {
                                Accessible.name: qsTr("Нормализация громкости")
                                checked: player.replayGainEnabled
                                onToggled: player.replayGainEnabled = checked
                            }
                        }
                    }
                }

                // Карточка 4: Тексты песен
                Card {
                    Layout.fillWidth: true
                    implicitHeight: lyricsCol.implicitHeight + 32
                    level: "high"

                    ColumnLayout {
                        id: lyricsCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 16
                        spacing: 14

                        Text {
                            text: qsTr("Тексты песен")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 17
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    text: qsTr("Загружать тексты из интернета (LRCLIB)")
                                    font.pixelSize: Theme.fontBody
                                    font.bold: true
                                    color: Theme.textPrimary
                                }
                                Text {
                                    text: qsTr("В LRCLIB передаются название трека, исполнитель и длительность. Локальные .lrc работают без интернета.")
                                    font.pixelSize: Theme.fontCaption
                                    color: Theme.textSecondary
                                }
                            }

                            Switch {
                                Accessible.name: qsTr("Онлайн-поиск текстов песен")
                                checked: lyricsManager.fetchOnline
                                onToggled: lyricsManager.fetchOnline = checked
                            }
                        }
                    }
                }
            }
        }
    }
}
