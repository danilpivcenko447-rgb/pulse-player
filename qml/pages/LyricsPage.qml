import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "../components"

Item {
    id: root

    required property var player
    required property var lyricsManager
    required property var lrcFileDialog

    property bool focusMode: false
    signal exitFocusMode()

    property bool showAlternatives: false

    Connections {
        target: player
        function onCurrentFilePathChanged() {
            root.showAlternatives = false;
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        // Верхняя панель (режим фокуса или стандартный)
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: player.hasTrack ? player.trackTitle : qsTr("Текст песни")
                    font.family: Theme.fontDisplay
                    font.pixelSize: 22
                    font.bold: true
                    color: Theme.textPrimary
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                RowLayout {
                    spacing: 8
                    Text {
                        text: player.hasTrack ? player.artist : qsTr("Трек не выбран")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                    }

                    Chip {
                        visible: lyricsManager.hasLyrics || lyricsManager.isInstrumental
                        text: lyricsManager.isInstrumental ? qsTr("Инструментал") : lyricsManager.sourceName
                        iconName: "lyrics"
                        checked: true
                    }
                }
            }

            // Кнопки управления синхронизацией
            RowLayout {
                spacing: 4

                IconButton {
                    iconName: "refresh"
                    tooltipText: qsTr("Повторить поиск текста")
                    onClicked: lyricsManager.retrySearch()
                }

                IconButton {
                    iconName: "edit"
                    tooltipText: qsTr("Сдвинуть назад на 0.5 с")
                    onClicked: lyricsManager.adjustOffset(-500)
                }

                IconButton {
                    iconName: "edit"
                    tooltipText: qsTr("Сдвинуть вперёд на 0.5 с")
                    onClicked: lyricsManager.adjustOffset(500)
                }

                IconButton {
                    iconName: "upload"
                    tooltipText: qsTr("Выбрать .lrc файл")
                    onClicked: lrcFileDialog.open()
                }

                ExpressiveButton {
                    variant: "tonal"
                    text: root.focusMode ? qsTr("Выйти из фокуса") : qsTr("Фокус-режим")
                    iconName: "auto_awesome"
                    onClicked: {
                        if (root.focusMode) {
                            root.exitFocusMode();
                        } else {
                            root.focusMode = true;
                        }
                    }
                }
            }
        }

        // Область отображения текста
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Загрузка
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 12
                visible: lyricsManager.isLoading

                BusyIndicator {
                    Layout.alignment: Qt.AlignHCenter
                    running: lyricsManager.isLoading
                }

                Text {
                    text: qsTr("Поиск текста...")
                    font.pixelSize: Theme.fontBody
                    color: Theme.textSecondary
                }
            }

            // Инструментал
            EmptyState {
                visible: !lyricsManager.isLoading && lyricsManager.isInstrumental
                iconName: "music_note"
                title: qsTr("Инструментальная композиция")
                subtitle: qsTr("Для этого трека слова не требуются")
            }

            // Текст не найден
            EmptyState {
                visible: !lyricsManager.isLoading && !lyricsManager.hasLyrics && !lyricsManager.isInstrumental && !root.showAlternatives
                iconName: "lyrics"
                title: qsTr("Текст не найден")
                subtitle: lyricsManager.failureReason !== "" ? lyricsManager.failureReason : qsTr("Текст не найден локально или в онлайн-базе")
                actionText: qsTr("Выбрать .lrc файл")
                onActionClicked: lrcFileDialog.open()
            }

            // Синхронизированный караоке-текст
            ListView {
                id: lyricsListView
                anchors.fill: parent
                visible: !lyricsManager.isLoading && lyricsManager.hasLyrics && lyricsManager.isSynced && !root.showAlternatives
                clip: true
                model: lyricsManager.lines
                spacing: 12
                boundsBehavior: Flickable.StopAtBounds

                preferredHighlightBegin: height * 0.38
                preferredHighlightEnd: height * 0.42
                highlightRangeMode: ListView.ApplyRange
                highlightMoveDuration: 400
                currentIndex: lyricsManager.currentLineIndex

                ScrollBar.vertical: ScrollBar { active: lyricsListView.moving || lyricsListView.hovered }

                header: Item {
                    width: lyricsListView.width
                    height: Math.max(20, Math.round(lyricsListView.height * 0.35))
                }

                footer: Item {
                    width: lyricsListView.width
                    height: Math.max(20, Math.round(lyricsListView.height * 0.45))
                }

                Connections {
                    target: lyricsManager
                    function onCurrentLineIndexChanged() {
                        if (lyricsManager.currentLineIndex >= 0 && lyricsListView.count > lyricsManager.currentLineIndex) {
                            if (!lyricsListView.moving && !lyricsListView.flicking) {
                                lyricsListView.currentIndex = lyricsManager.currentLineIndex;
                            }
                        }
                    }
                }

                delegate: Item {
                    id: lyricLineDelegate
                    width: lyricsListView.width
                    height: Math.max(44, lineCard.implicitHeight + 8)

                    readonly property bool isCurrent: index === lyricsManager.currentLineIndex

                    Rectangle {
                        id: lineCard
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(parent.width - 24, 800)
                        implicitHeight: lineText.implicitHeight + 16
                        radius: Theme.radiusLarge
                        color: lyricLineDelegate.isCurrent ? Theme.primaryContainer : (lineMouse.containsMouse ? Theme.surfaceContainerHighest : "transparent")

                        Behavior on color { ColorAnimation { duration: Theme.animFast } }

                        Text {
                            id: lineText
                            anchors.centerIn: parent
                            width: parent.width - 32
                            textFormat: lyricLineDelegate.isCurrent ? Text.RichText : Text.PlainText
                            text: lyricLineDelegate.isCurrent
                                ? lyricsManager.formatKaraokeLineHtml(index, player.position, Theme.primary, Theme.onPrimaryContainer, Theme.textTertiary)
                                : (modelData.text !== "" ? modelData.text : " ")
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            font.family: Theme.fontDisplay
                            font.pixelSize: lyricLineDelegate.isCurrent ? 20 : 16
                            font.bold: lyricLineDelegate.isCurrent
                            color: lyricLineDelegate.isCurrent ? Theme.onPrimaryContainer : Theme.textSecondary
                            opacity: lyricLineDelegate.isCurrent ? 1.0 : (lineMouse.containsMouse ? 0.85 : 0.45)
                            scale: lyricLineDelegate.isCurrent ? 1.04 : 1.0

                            Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }
                            Behavior on scale { NumberAnimation { duration: Theme.animNormal } }
                        }

                        MouseArea {
                            id: lineMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (modelData.time !== undefined) {
                                    player.setPosition(modelData.time);
                                    lyricsListView.currentIndex = index;
                                }
                            }
                        }
                    }
                }
            }

            // Обычный несинхронизированный текст
            Flickable {
                anchors.fill: parent
                visible: !lyricsManager.isLoading && lyricsManager.hasLyrics && !lyricsManager.isSynced && !root.showAlternatives
                contentWidth: width
                contentHeight: plainLyricsText.implicitHeight + 40
                clip: true

                ScrollBar.vertical: ScrollBar { active: true }

                Text {
                    id: plainLyricsText
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: 20
                    width: Math.min(parent.width - 48, 700)
                    text: lyricsManager.plainLyrics
                    horizontalAlignment: Text.AlignHCenter
                    font.family: Theme.fontFamily
                    font.pixelSize: 16
                    lineHeight: 1.4
                    color: Theme.textSecondary
                    wrapMode: Text.WordWrap
                }
            }
        }
    }
}
