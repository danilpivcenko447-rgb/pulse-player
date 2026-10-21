import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQuick.Effects
import MusicPlayer

ApplicationWindow {
    id: root

    width: 900
    height: 600
    minimumWidth: 720
    minimumHeight: 500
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

    // Модель треков из базы данных SQLite
    TrackListModel {
        id: trackModel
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
        anchors.margins: 20
        spacing: 16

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

            // Индикатор количества треков в библиотеке SQLite
            Rectangle {
                implicitWidth: countText.implicitWidth + 16
                implicitHeight: 28
                radius: 14
                color: "#222222"

                Text {
                    id: countText
                    anchors.centerIn: parent
                    text: qsTr("Треков в базе: %1").arg(trackModel.count)
                    font.pixelSize: 12
                    color: "#999999"
                }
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

        // Центральная область: карточка текущего трека (слева) + список треков библиотеки SQLite (справа)
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 16

            // Левая колонка: карточка текущего трека
            Rectangle {
                Layout.preferredWidth: 320
                Layout.fillHeight: true
                radius: 16
                color: "#181818"
                border.color: "#282828"
                border.width: 1

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 14
                    width: parent.width - 40

                    // Контейнер обложки / заглушки с нотой
                    Item {
                        Layout.alignment: Qt.AlignHCenter
                        width: 140
                        height: 140

                        // 1. Заглушка с нотой (отображается, если обложки нет)
                        Rectangle {
                            anchors.fill: parent
                            radius: 14
                            color: "#242424"
                            visible: !player.hasCover

                            Text {
                                anchors.centerIn: parent
                                text: "♪"
                                font.pixelSize: 56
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

                    // Крупное название текущего трека
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideMiddle
                        text: player.hasTrack ? player.trackTitle : qsTr("Файл не выбран")
                        font.pixelSize: 18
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
                        font.pixelSize: 13
                        color: "#A0A0A0"
                    }

                    // Статус трека
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        visible: !player.hasTrack || (player.artist === "" && player.album === "")
                        text: player.hasTrack
                            ? (player.isPlaying ? qsTr("Воспроизведение") : qsTr("Пауза"))
                            : qsTr("Выберите файл или трек из библиотеки")
                        font.pixelSize: 12
                        color: "#666666"
                    }
                }
            }

            // Правая колонка: список треков библиотеки SQLite
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 16
                color: "#181818"
                border.color: "#282828"
                border.width: 1
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    // Заголовок раздела библиотеки
                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: qsTr("Библиотека треков (SQLite)")
                            font.pixelSize: 14
                            font.bold: true
                            color: "#CCCCCC"
                            Layout.fillWidth: true
                        }
                    }

                    // Заглушка, если база пустая
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: trackModel.count === 0

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 8

                            Text {
                                text: "📂"
                                font.pixelSize: 36
                                Layout.alignment: Qt.AlignHCenter
                            }

                            Text {
                                text: qsTr("База данных пока пуста")
                                font.pixelSize: 14
                                font.bold: true
                                color: "#888888"
                                Layout.alignment: Qt.AlignHCenter
                            }

                            Text {
                                text: qsTr("Откройте аудиофайл — он автоматически сохранится в библиотеку")
                                font.pixelSize: 12
                                color: "#555555"
                                Layout.alignment: Qt.AlignHCenter
                            }
                        }
                    }

                    // Список треков из SQLite
                    ListView {
                        id: trackListView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: trackModel.count > 0
                        model: trackModel
                        spacing: 4
                        clip: true

                        delegate: Rectangle {
                            id: trackDelegate
                            width: trackListView.width
                            height: 52
                            radius: 8
                            color: delegateMouse.containsMouse
                                ? "#242424"
                                : (player.trackTitle === model.title && player.hasTrack ? "#202028" : "transparent")

                            Behavior on color {
                                ColorAnimation { duration: 120 }
                            }

                            MouseArea {
                                id: delegateMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: {
                                    player.playTrack(model.filePath)
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 12
                                spacing: 12

                                // Миниатюра обложки через QQuickImageProvider
                                Rectangle {
                                    width: 38
                                    height: 38
                                    radius: 6
                                    color: "#2C2C2C"

                                    Image {
                                        anchors.fill: parent
                                        source: model.coverUri
                                        visible: model.coverUri !== ""
                                        fillMode: Image.PreserveAspectCrop
                                        smooth: true
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        visible: model.coverUri === ""
                                        text: "♪"
                                        font.pixelSize: 18
                                        color: "#666666"
                                    }
                                }

                                // Название и артист
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        Layout.fillWidth: true
                                        text: model.title
                                        font.pixelSize: 13
                                        font.bold: true
                                        color: (player.trackTitle === model.title && player.hasTrack)
                                            ? root.accentColor
                                            : "#EDEDED"
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: model.artist !== "" ? model.artist : qsTr("Неизвестный исполнитель")
                                        font.pixelSize: 11
                                        color: "#888888"
                                        elide: Text.ElideRight
                                    }
                                }

                                // Длительность
                                Text {
                                    text: model.durationText
                                    font.pixelSize: 11
                                    color: "#777777"
                                    Layout.preferredWidth: 38
                                    horizontalAlignment: Text.AlignRight
                                }
                            }
                        }
                    }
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
