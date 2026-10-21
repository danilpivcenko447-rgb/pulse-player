import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQuick.Effects
import MusicPlayer

ApplicationWindow {
    id: root

    width: 800
    height: 540
    minimumWidth: 640
    minimumHeight: 460
    visible: true
    title: qsTr("Music Player")

    // Тёмный цвет окна
    color: "#121212"

    // Основной цвет акцента (в духе PixelPlayer)
    property color accentColor: "#8A70D6"

    // Экземпляр C++ класса воспроизведения и метаданных
    AudioPlayer {
        id: player
    }

    // Системный диалог выбора файла
    FileDialog {
        id: fileDialog
        title: qsTr("Выберите аудиофайл")
        nameFilters: [
            qsTr("Аудиофайлы (*.mp3 *.flac *.wav *.ogg)"),
            qsTr("MP3 файлы (*.mp3)"),
            qsTr("FLAC файлы (*.flac)"),
            qsTr("WAV файлы (*.wav)"),
            qsTr("OGG файлы (*.ogg)"),
            qsTr("Все файлы (*.*)")
        ]
        fileMode: FileDialog.OpenFile
        onAccepted: {
            player.openFile(selectedFile)
        }
    }

    // Тёмная подложка фона
    background: Rectangle {
        color: "#121212"
    }

    // Основной вертикальный макет окна
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 20

        // Верхняя панель: заголовок и кнопка выбора файла
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Text {
                text: qsTr("Music Player")
                font.pixelSize: 20
                font.bold: true
                color: "#FFFFFF"
                Layout.fillWidth: true
            }

            // Кнопка открытия файла
            Button {
                id: openButton
                text: qsTr("Открыть файл")
                onClicked: fileDialog.open()

                contentItem: Text {
                    text: openButton.text
                    font.pixelSize: 13
                    font.bold: true
                    color: "#FFFFFF"
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }

                background: Rectangle {
                    implicitWidth: 130
                    implicitHeight: 38
                    radius: 8
                    color: openButton.pressed
                        ? Qt.darker(root.accentColor, 1.25)
                        : (openButton.hovered ? Qt.lighter(root.accentColor, 1.15) : root.accentColor)

                    Behavior on color {
                        ColorAnimation { duration: 150 }
                    }
                }
            }
        }

        // Центральная карточка: обложка и информация о треке
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 16
            color: "#181818"
            border.color: "#282828"
            border.width: 1

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 14
                width: Math.min(parent.width - 48, 520)

                // Контейнер обложки / заглушки с нотой
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    width: 150
                    height: 150

                    // 1. Заглушка с нотой (отображается, если обложки нет)
                    Rectangle {
                        anchors.fill: parent
                        radius: 14
                        color: "#242424"
                        visible: !player.hasCover

                        Text {
                            anchors.centerIn: parent
                            text: "♪"
                            font.pixelSize: 58
                            color: player.hasTrack ? root.accentColor : "#555555"

                            Behavior on color {
                                ColorAnimation { duration: 250 }
                            }
                        }

                        scale: player.isPlaying ? 1.05 : 1.0
                        Behavior on scale {
                            NumberAnimation { duration: 300; easing.type: Easing.OutQuad }
                        }
                    }

                    // 2. Исходный компонент изображения (скрыт, служит источником маски)
                    Image {
                        id: coverSource
                        anchors.fill: parent
                        visible: false
                        source: player.coverArtUrl
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        mipmap: true
                    }

                    // 3. Форма маски с закругленными углами
                    Rectangle {
                        id: coverMask
                        anchors.fill: parent
                        radius: 14
                        visible: false
                    }

                    // 4. Эффект отображения скругленной обложки
                    MultiEffect {
                        anchors.fill: parent
                        visible: player.hasCover
                        source: coverSource
                        maskEnabled: true
                        maskSource: coverMask

                        scale: player.isPlaying ? 1.03 : 1.0
                        Behavior on scale {
                            NumberAnimation { duration: 300; easing.type: Easing.OutQuad }
                        }
                    }
                }

                // Крупное название текущего трека (или имя файла без расширения)
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideMiddle
                    text: player.hasTrack ? player.trackTitle : qsTr("Файл не выбран")
                    font.pixelSize: 20
                    font.bold: true
                    color: player.hasTrack ? "#F0F0F0" : "#777777"
                }

                // Исполнитель и альбом под названием
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideMiddle
                    visible: player.hasTrack && (player.artist !== "" || player.album !== "")
                    text: {
                        if (player.artist !== "" && player.album !== "") {
                            return player.artist + "  •  " + player.album
                        } else if (player.artist !== "") {
                            return player.artist
                        } else {
                            return player.album
                        }
                    }
                    font.pixelSize: 14
                    color: "#A0A0A0"
                }

                // Статус трека (отображается при невыбранном файле или отсутствии тегов исполнителя/альбома)
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    visible: !player.hasTrack || (player.artist === "" && player.album === "")
                    text: player.hasTrack
                        ? (player.isPlaying ? qsTr("Воспроизведение") : qsTr("Пауза"))
                        : qsTr("Нажмите «Открыть файл» для выбора трека")
                    font.pixelSize: 13
                    color: "#666666"
                }
            }
        }

        // Нижняя панель управления: позиция, кнопки, громкость
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 128
            radius: 16
            color: "#181818"
            border.color: "#282828"
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 10

                // 1. Позиция трека с ползунком и временем
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    // Текущее время
                    Text {
                        text: player.positionText
                        font.pixelSize: 12
                        color: "#999999"
                        Layout.preferredWidth: 42
                        horizontalAlignment: Text.AlignRight
                    }

                    // Ползунок позиции воспроизведения
                    Slider {
                        id: positionSlider
                        Layout.fillWidth: true
                        from: 0
                        to: player.duration > 0 ? player.duration : 1
                        value: player.position
                        enabled: player.hasTrack && player.duration > 0
                        onMoved: player.setPosition(value)

                        background: Rectangle {
                            x: positionSlider.leftPadding
                            y: positionSlider.topPadding + positionSlider.availableHeight / 2 - height / 2
                            width: positionSlider.availableWidth
                            height: 6
                            radius: 3
                            color: "#2D2D2D"

                            Rectangle {
                                width: positionSlider.visualPosition * parent.width
                                height: parent.height
                                radius: 3
                                color: root.accentColor

                                Behavior on color {
                                    ColorAnimation { duration: 250 }
                                }
                            }
                        }

                        handle: Rectangle {
                            x: positionSlider.leftPadding + positionSlider.visualPosition * (positionSlider.availableWidth - width)
                            y: positionSlider.topPadding + positionSlider.availableHeight / 2 - height / 2
                            width: positionSlider.pressed ? 16 : (positionSlider.hovered ? 14 : 12)
                            height: width
                            radius: width / 2
                            color: positionSlider.hovered ? "#FFFFFF" : root.accentColor
                            border.color: "#FFFFFF"
                            border.width: positionSlider.pressed ? 2 : 0

                            Behavior on width { NumberAnimation { duration: 120 } }
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                    }

                    // Общая длительность
                    Text {
                        text: player.durationText
                        font.pixelSize: 12
                        color: "#999999"
                        Layout.preferredWidth: 42
                    }
                }

                // 2. Блок кнопок управления и громкости
                RowLayout {
                    Layout.fillWidth: true

                    // Пустой блок для центрирования кнопок Play/Pause
                    Item {
                        Layout.fillWidth: true
                    }

                    // Кнопка Play / Pause
                    Button {
                        id: playPauseButton
                        enabled: player.hasTrack
                        onClicked: player.togglePlayPause()

                        contentItem: Text {
                            text: player.isPlaying ? "❚❚" : "▶"
                            font.pixelSize: 18
                            color: player.hasTrack ? "#FFFFFF" : "#555555"
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        background: Rectangle {
                            implicitWidth: 50
                            implicitHeight: 50
                            radius: 25
                            color: !player.hasTrack
                                ? "#262626"
                                : (playPauseButton.pressed
                                    ? Qt.darker(root.accentColor, 1.25)
                                    : (playPauseButton.hovered ? Qt.lighter(root.accentColor, 1.2) : root.accentColor))
                            scale: playPauseButton.pressed ? 0.94 : (playPauseButton.hovered ? 1.06 : 1.0)

                            Behavior on color { ColorAnimation { duration: 150 } }
                            Behavior on scale { NumberAnimation { duration: 120 } }
                        }
                    }

                    // Контейнер регулировки громкости
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignRight
                        spacing: 8

                        Item { Layout.fillWidth: true }

                        Text {
                            text: player.volume === 0 ? "🔇" : (player.volume < 0.5 ? "🔉" : "🔊")
                            font.pixelSize: 14
                        }

                        Slider {
                            id: volumeSlider
                            implicitWidth: 110
                            from: 0.0
                            to: 1.0
                            value: player.volume
                            onMoved: player.setVolume(value)

                            background: Rectangle {
                                x: volumeSlider.leftPadding
                                y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                                width: volumeSlider.availableWidth
                                height: 5
                                radius: 2.5
                                color: "#2D2D2D"

                                Rectangle {
                                    width: volumeSlider.visualPosition * parent.width
                                    height: parent.height
                                    radius: 2.5
                                    color: root.accentColor
                                }
                            }

                            handle: Rectangle {
                                x: volumeSlider.leftPadding + volumeSlider.visualPosition * (volumeSlider.availableWidth - width)
                                y: volumeSlider.topPadding + volumeSlider.availableHeight / 2 - height / 2
                                width: volumeSlider.pressed ? 14 : (volumeSlider.hovered ? 12 : 10)
                                height: width
                                radius: width / 2
                                color: volumeSlider.hovered ? "#FFFFFF" : root.accentColor

                                Behavior on width { NumberAnimation { duration: 120 } }
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }

                        Text {
                            text: Math.round(player.volume * 100) + "%"
                            font.pixelSize: 11
                            color: "#888888"
                            Layout.preferredWidth: 32
                        }
                    }
                }
            }
        }
    }
}
