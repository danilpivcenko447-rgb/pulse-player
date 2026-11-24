import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer
import "../components"

Item {
    id: root

    property var player: null
    required property var statsManager
    required property var clearStatsConfirmDialog

    signal openArtist(int artistId, var artistData)
    signal openAlbum(int albumId, var albumData)
    signal openWrappedRequested()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 14

        // Верхняя панель: Заголовок + Вкладки периодов + Сброс
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Text {
                text: qsTr("Статистика")
                font.family: Theme.fontDisplay
                font.pixelSize: 22
                font.bold: true
                color: Theme.textPrimary
                Layout.fillWidth: true
            }

            // Переключатель периодов: 7 дней, 30 дней, Всё время
            RowLayout {
                spacing: 4

                Chip {
                    text: qsTr("7 дней")
                    iconName: "calendar_today"
                    checked: statsManager.period === 7
                    onClicked: statsManager.setPeriod(7)
                }
                Chip {
                    text: qsTr("30 дней")
                    iconName: "calendar_today"
                    checked: statsManager.period === 30
                    onClicked: statsManager.setPeriod(30)
                }
                Chip {
                    text: qsTr("Всё время")
                    iconName: "history"
                    checked: statsManager.period === 0
                    onClicked: statsManager.setPeriod(0)
                }
            }

            ExpressiveButton {
                variant: "filled"
                iconName: "auto_awesome"
                text: qsTr("Pulse Wrapped")
                tooltipText: qsTr("Интерактивные итоги прослушиваний в историях")
                onClicked: root.openWrappedRequested()
            }

            IconButton {
                iconName: "delete"
                tooltipText: qsTr("Сбросить статистику прослушиваний")
                onClicked: clearStatsConfirmDialog.open()
            }
        }

        // Скроллируемая область статистики
        Flickable {
            id: statsFlickable
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: statsContentCol.implicitHeight + 20
            boundsBehavior: Flickable.StopAtBounds

            ScrollBar.vertical: ScrollBar { active: statsFlickable.moving || hovered }

            ColumnLayout {
                id: statsContentCol
                width: statsFlickable.width - (statsFlickable.ScrollBar.vertical.visible ? 14 : 0)
                spacing: 16

                Text {
                    Layout.fillWidth: true
                    text: qsTr("Прослушивания и время учитываются отдельно. Завершённым считается трек, прослушанный не менее половины длительности или 30 секунд. Тепловая карта: чем ярче ячейка, тем больше время прослушивания.")
                    wrapMode: Text.WordWrap
                    color: Theme.textSecondary
                    font.pixelSize: Theme.fontCaption
                }
                // 1. Сводные карточки
                GridLayout {
                    Layout.fillWidth: true
                    columns: statsContentCol.width > 960 ? 6 : (statsContentCol.width > 620 ? 3 : 2)
                    columnSpacing: 10
                    rowSpacing: 10

                    // Карточка 1: Прослушано
                    Card {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 88
                        level: "high"

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 2

                            Text {
                                text: qsTr("ПРОСЛУШАНО")
                                font.pixelSize: 10
                                font.bold: true
                                color: Theme.textTertiary
                            }
                            Text {
                                text: Theme.tracks(statsManager.completedPlays)
                                font.pixelSize: 18
                                font.bold: true
                                color: Theme.primary
                            }
                            Text {
                                text: qsTr("Время: %1 • Пропусков: %2").arg(statsManager.totalTimeFormatted).arg(statsManager.skippedPlays)
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // Карточка 2: Серия дней
                    Card {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 88
                        level: "high"

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 2

                            Text {
                                text: qsTr("СЕРИЯ ДНЕЙ")
                                font.pixelSize: 10
                                font.bold: true
                                color: Theme.textTertiary
                            }
                            Text {
                                text: statsManager.streakDays > 0 ? qsTr("%1 %2").arg(statsManager.streakDays).arg(statsManager.streakDays === 1 ? "день" : (statsManager.streakDays < 5 ? "дня" : "дней")) : qsTr("0 дней")
                                font.pixelSize: 18
                                font.bold: true
                                color: statsManager.streakDays > 0 ? Theme.primary : Theme.textSecondary
                            }
                            Text {
                                text: statsManager.streakDays > 0 ? qsTr("Слушайте каждый день!") : qsTr("Послушайте трек сегодня!")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // Карточка 3: Любимое время и пиковый час
                    Card {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 88
                        level: "high"

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 2

                            Text {
                                text: qsTr("ЛЮБИМОЕ ВРЕМЯ")
                                font.pixelSize: 10
                                font.bold: true
                                color: Theme.textTertiary
                            }
                            Text {
                                text: (statsManager.favoriteTimeOfDay || "—") + (statsManager.peakHour ? (" (" + statsManager.peakHour + ")") : "")
                                font.pixelSize: 16
                                font.bold: true
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: qsTr("Пик активности: %1").arg(statsManager.peakHour || "22:00")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // Карточка 4: Пиковый день недели
                    Card {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 88
                        level: "high"

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 2

                            Text {
                                text: qsTr("ПИКОВЫЙ ДЕНЬ")
                                font.pixelSize: 10
                                font.bold: true
                                color: Theme.textTertiary
                            }
                            Text {
                                text: (statsManager.peakDay && statsManager.peakDay.dayName) ? statsManager.peakDay.dayName : "—"
                                font.pixelSize: 16
                                font.bold: true
                                color: Theme.primary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: (statsManager.peakDay && statsManager.peakDay.minutes > 0) ? qsTr("%1 мин музыки").arg(statsManager.peakDay.minutes) : qsTr("Самый активный день")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // Карточка 5: Индекс терпения
                    Card {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 88
                        level: "high"

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 2

                            Text {
                                text: qsTr("ИНДЕКС ТЕРПЕНИЯ")
                                font.pixelSize: 10
                                font.bold: true
                                color: Theme.textTertiary
                            }
                            Text {
                                text: statsManager.patienceTitle || qsTr("Дзен-слушатель")
                                font.pixelSize: 15
                                font.bold: true
                                color: Theme.secondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: qsTr("%1% завершено без скипов").arg(statsManager.patienceIndex)
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // Карточка 4: Забытая музыка
                    Card {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 88
                        level: "high"

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 2

                            Text {
                                text: qsTr("ЗАБЫТАЯ МУЗЫКА")
                                font.pixelSize: 10
                                font.bold: true
                                color: Theme.textTertiary
                            }
                            Text {
                                text: Theme.tracks(statsManager.unplayedCount)
                                font.pixelSize: 18
                                font.bold: true
                                color: Theme.secondary
                            }
                            Text {
                                text: qsTr("Ни разу не слушались")
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }
                }

                // 2. График по дням
                Card {
                    Layout.fillWidth: true
                    implicitHeight: 210
                    level: "container"

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 10

                        Text {
                            text: qsTr("Время прослушивания по дням")
                            font.pixelSize: Theme.fontBody
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            RowLayout {
                                anchors.fill: parent
                                spacing: statsManager.dailyListening.length > 14 ? 3 : 8

                                Repeater {
                                    model: statsManager.dailyListening

                                    delegate: Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        readonly property real maxMins: {
                                            var m = 1;
                                            for (var i = 0; i < statsManager.dailyListening.length; ++i) {
                                                var val = statsManager.dailyListening[i].durationMinutes;
                                                if (val > m) m = val;
                                            }
                                            return m;
                                        }
                                        readonly property real normHeight: Math.max(4, (modelData.durationMinutes / maxMins) * (parent.height - 24))

                                        ColumnLayout {
                                            anchors.fill: parent
                                            spacing: 4

                                            Item { Layout.fillHeight: true }

                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: normHeight
                                                radius: 4
                                                color: barMouse.containsMouse ? Qt.lighter(Theme.primary, 1.2) : (modelData.durationMinutes > 0 ? Theme.primary : Theme.surfaceContainerHighest)

                                                Behavior on height { NumberAnimation { duration: Theme.animNormal } }
                                                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                                MouseArea {
                                                    id: barMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true

                                                    ToolTip {
                                                        visible: barMouse.containsMouse
                                                        delay: 100
                                                        timeout: 5000
                                                        padding: 8
                                                        contentItem: Text {
                                                            text: "<b><font color='" + Theme.primary + "'>" + modelData.date + "</font></b><br>" + qsTr("%1 мин (%2 треков)").arg(modelData.durationMinutes).arg(modelData.count)
                                                            textFormat: Text.StyledText
                                                            font.pixelSize: Theme.fontCaption
                                                            color: Theme.textPrimary
                                                        }
                                                        background: Rectangle {
                                                            color: Qt.rgba(Theme.surfaceContainerHighest.r, Theme.surfaceContainerHighest.g, Theme.surfaceContainerHighest.b, 0.96)
                                                            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
                                                            border.width: 1
                                                            radius: Theme.radiusSmall
                                                        }
                                                    }
                                                }
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.dayLabel
                                                font.pixelSize: statsManager.dailyListening.length > 14 ? 8 : 10
                                                color: Theme.textTertiary
                                                horizontalAlignment: Text.AlignHCenter
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 3. Тепловая карта активности
                Card {
                    Layout.fillWidth: true
                    implicitHeight: 220
                    level: "container"

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 10

                        Text {
                            text: qsTr("Тепловая карта активности (день недели × час)")
                            font.pixelSize: Theme.fontBody
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 3
                                Item { Layout.preferredWidth: 26; implicitHeight: 12 }

                                Repeater {
                                    model: 24
                                    delegate: Text {
                                        Layout.fillWidth: true
                                        text: (index % 3 === 0) ? (index + "h") : ""
                                        font.pixelSize: 8
                                        color: Theme.textTertiary
                                        horizontalAlignment: Text.AlignHCenter
                                    }
                                }
                            }

                            Repeater {
                                model: [
                                    { name: qsTr("Пн"), dayIdx: 0 },
                                    { name: qsTr("Вт"), dayIdx: 1 },
                                    { name: qsTr("Ср"), dayIdx: 2 },
                                    { name: qsTr("Чт"), dayIdx: 3 },
                                    { name: qsTr("Пт"), dayIdx: 4 },
                                    { name: qsTr("Сб"), dayIdx: 5 },
                                    { name: qsTr("Вс"), dayIdx: 6 }
                                ]

                                delegate: RowLayout {
                                    id: dayRow
                                    readonly property int currentDayIdx: modelData.dayIdx
                                    Layout.fillWidth: true
                                    spacing: 3

                                    Text {
                                        Layout.preferredWidth: 26
                                        text: modelData.name
                                        font.pixelSize: 10
                                        color: Theme.textSecondary
                                    }

                                    Repeater {
                                        model: 24
                                        delegate: Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 14
                                            radius: 2

                                            readonly property int cellIndex: dayRow.currentDayIdx * 24 + index
                                            readonly property var cellData: (cellIndex >= 0 && cellIndex < statsManager.heatmapData.length) ? statsManager.heatmapData[cellIndex] : null
                                            readonly property real intensity: cellData ? cellData.intensity : 0.0

                                            color: cellMouse.containsMouse ? Qt.lighter(Theme.primary, 1.3)
                                                : (intensity > 0 ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.15 + intensity * 0.85) : Theme.surfaceContainerHighest)

                                            Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                            MouseArea {
                                                id: cellMouse
                                                anchors.fill: parent
                                                hoverEnabled: true

                                                ToolTip {
                                                    visible: cellMouse.containsMouse && cellData !== null
                                                    delay: 100
                                                    timeout: 5000
                                                    padding: 8
                                                    contentItem: Text {
                                                        text: cellData ? ("<b><font color='" + Theme.primary + "'>" + cellData.dayName + ", " + cellData.hourLabel + "</font></b><br>" + qsTr("%1 мин (%2 треков)").arg(cellData.durationMinutes).arg(cellData.count)) : ""
                                                        textFormat: Text.StyledText
                                                        font.pixelSize: Theme.fontCaption
                                                        color: Theme.textPrimary
                                                    }
                                                    background: Rectangle {
                                                        color: Qt.rgba(Theme.surfaceContainerHighest.r, Theme.surfaceContainerHighest.g, Theme.surfaceContainerHighest.b, 0.96)
                                                        border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
                                                        border.width: 1
                                                        radius: Theme.radiusSmall
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 4. Доли жанров
                Card {
                    Layout.fillWidth: true
                    implicitHeight: genreCol.implicitHeight + 32
                    level: "container"

                    ColumnLayout {
                        id: genreCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 16
                        spacing: 10

                        Text {
                            text: qsTr("Доли жанров")
                            font.pixelSize: Theme.fontBody
                            font.bold: true
                            color: Theme.textPrimary
                        }

                        Text {
                            visible: statsManager.genreShares.length === 0
                            text: qsTr("Нет данных о жанрах за выбранный период")
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textTertiary
                        }

                        Repeater {
                            model: statsManager.genreShares

                            delegate: ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: modelData.genre
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: Theme.textPrimary
                                        Layout.fillWidth: true
                                    }
                                    Text {
                                        text: Math.round(modelData.percentage) + "% (" + modelData.count + ")"
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 6
                                    radius: 3
                                    color: Theme.surfaceContainerHighest

                                    Rectangle {
                                        width: parent.width * (modelData.percentage / 100.0)
                                        height: parent.height
                                        radius: 3
                                        color: Theme.primary

                                        Behavior on width { NumberAnimation { duration: Theme.animNormal } }
                                    }
                                }
                            }
                        }
                    }
                }

                // 4.5. Аудиофильский профиль (Форматы и Lossless качество)
                Card {
                    Layout.fillWidth: true
                    implicitHeight: audioProfileCol.implicitHeight + 32
                    level: "container"

                    ColumnLayout {
                        id: audioProfileCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 16
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Icon {
                                name: "tune"
                                size: 20
                                color: Theme.primary
                            }

                            Text {
                                text: qsTr("Аудиофильский профиль (Форматы и качество)")
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                color: Theme.textPrimary
                                Layout.fillWidth: true
                            }

                            Rectangle {
                                implicitHeight: 24
                                implicitWidth: qualityLabel.implicitWidth + 16
                                radius: 12
                                color: Theme.alpha(Theme.primary, 0.18)
                                border.color: Theme.alpha(Theme.primary, 0.40)

                                Text {
                                    id: qualityLabel
                                    anchors.centerIn: parent
                                    text: (statsManager.audiophileStats && statsManager.audiophileStats.qualityTitle) ? statsManager.audiophileStats.qualityTitle : qsTr("Hi-Fi Аудиофил")
                                    font.pixelSize: 11
                                    font.bold: true
                                    color: Theme.primary
                                }
                            }
                        }

                        // Большая плашка Lossless %
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 64
                            radius: Theme.radiusMedium
                            color: Qt.rgba(1, 1, 1, 0.04)
                            border.color: Qt.rgba(1, 1, 1, 0.08)

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 14

                                Text { text: "🎧"; font.pixelSize: 28 }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Text {
                                        text: qsTr("%1% Lossless / Hi-Res").arg((statsManager.audiophileStats && statsManager.audiophileStats.losslessPercentage) ? statsManager.audiophileStats.losslessPercentage : 0)
                                        font.pixelSize: 18
                                        font.bold: true
                                        color: Theme.primary
                                    }
                                    Text {
                                        text: qsTr("%1 минут чистого Lossless звука без сжатия").arg((statsManager.audiophileStats && statsManager.audiophileStats.losslessMinutes) ? statsManager.audiophileStats.losslessMinutes : 0)
                                        font.pixelSize: Theme.fontCaption
                                        color: Theme.textSecondary
                                    }
                                }
                            }
                        }

                        // Разбивка по форматам библиотеки и прослушиваний
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Repeater {
                                model: (statsManager.audiophileStats && statsManager.audiophileStats.formats) ? statsManager.audiophileStats.formats : []

                                delegate: ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: modelData.format + (modelData.format === "FLAC" || modelData.format === "WAV" ? " • Lossless" : " • Сжатие")
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: Theme.textPrimary
                                            Layout.fillWidth: true
                                        }
                                        Text {
                                            text: modelData.percentage + "% (" + modelData.count + " треков, " + modelData.minutes + " мин)"
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 6
                                        radius: 3
                                        color: Theme.surfaceContainerHighest

                                        Rectangle {
                                            width: parent.width * (modelData.percentage / 100.0)
                                            height: parent.height
                                            radius: 3
                                            color: (modelData.format === "FLAC" || modelData.format === "WAV") ? Theme.primary : Theme.secondary

                                            Behavior on width { NumberAnimation { duration: Theme.animNormal } }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 5. Топ-10 (Треки / Артисты / Альбомы)
                Card {
                    id: topSectionCard
                    Layout.fillWidth: true
                    implicitHeight: topSectionsCol.implicitHeight + 32
                    level: "container"

                    property int currentTopTab: 0

                    ColumnLayout {
                        id: topSectionsCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 16
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                text: qsTr("Топ-10")
                                font.pixelSize: Theme.fontBody
                                font.bold: true
                                color: Theme.textPrimary
                                Layout.fillWidth: true
                            }

                            RowLayout {
                                spacing: 4

                                Chip {
                                    text: qsTr("Треки")
                                    iconName: "music_note"
                                    checked: topSectionCard.currentTopTab === 0
                                    onClicked: topSectionCard.currentTopTab = 0
                                }
                                Chip {
                                    text: qsTr("Артисты")
                                    iconName: "person"
                                    checked: topSectionCard.currentTopTab === 1
                                    onClicked: topSectionCard.currentTopTab = 1
                                }
                                Chip {
                                    text: qsTr("Альбомы")
                                    iconName: "album"
                                    checked: topSectionCard.currentTopTab === 2
                                    onClicked: topSectionCard.currentTopTab = 2
                                }
                            }
                        }

                        // Топ треков
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            visible: topSectionCard.currentTopTab === 0

                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                visible: statsManager.topTracks.length === 0

                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: 8

                                    Icon {
                                        name: "music_off"
                                        size: 18
                                        color: Theme.textTertiary
                                    }

                                    Text {
                                        text: qsTr("Нет данных о прослушанных треках за выбранный период")
                                        font.pixelSize: Theme.fontBody
                                        color: Theme.textSecondary
                                    }
                                }
                            }

                            Repeater {
                                model: statsManager.topTracks

                                delegate: Card {
                                    Layout.fillWidth: true
                                    implicitHeight: 52
                                    level: "high"
                                    interactive: !!(root.player && modelData.filePath)
                                    onClicked: {
                                        if (root.player && modelData.filePath) {
                                            root.player.playTrack(modelData.filePath);
                                        }
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        spacing: 12

                                        Text {
                                            text: "#" + (index + 1)
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: index === 0 ? "#FFD700" : (index === 1 ? "#C0C0C0" : (index === 2 ? "#CD7F32" : Theme.textTertiary))
                                            Layout.preferredWidth: 24
                                        }

                                        // Обложка трека
                                        Rectangle {
                                            Layout.preferredWidth: 38
                                            Layout.preferredHeight: 38
                                            radius: Theme.radiusSmall
                                            color: Theme.surfaceContainerHighest
                                            clip: true

                                            Image {
                                                anchors.fill: parent
                                                source: modelData.coverUri || ""
                                                fillMode: Image.PreserveAspectCrop
                                                visible: !!modelData.coverUri
                                                cache: true
                                            }

                                            Icon {
                                                anchors.centerIn: parent
                                                name: "music_note"
                                                size: 20
                                                color: Theme.textTertiary
                                                visible: !modelData.coverUri
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text {
                                                text: modelData.title
                                                font.pixelSize: Theme.fontBody
                                                font.bold: true
                                                color: Theme.textPrimary
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                            Text {
                                                text: modelData.artist
                                                font.pixelSize: Theme.fontCaption
                                                color: Theme.textSecondary
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Text {
                                            text: qsTr("%1 прослушиваний").arg(modelData.playCount)
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                        }
                                    }
                                }
                            }
                        }

                        // Топ артистов
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            visible: topSectionCard.currentTopTab === 1

                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                visible: statsManager.topArtists.length === 0

                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: 8

                                    Icon {
                                        name: "person_off"
                                        size: 18
                                        color: Theme.textTertiary
                                    }

                                    Text {
                                        text: qsTr("Нет данных об исполнителях за выбранный период")
                                        font.pixelSize: Theme.fontBody
                                        color: Theme.textSecondary
                                    }
                                }
                            }

                            Repeater {
                                model: statsManager.topArtists

                                delegate: Card {
                                    Layout.fillWidth: true
                                    implicitHeight: 52
                                    level: "high"
                                    interactive: true
                                    onClicked: root.openArtist(modelData.id, modelData)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        spacing: 12

                                        Text {
                                            text: "#" + (index + 1)
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: index === 0 ? "#FFD700" : (index === 1 ? "#C0C0C0" : (index === 2 ? "#CD7F32" : Theme.textTertiary))
                                            Layout.preferredWidth: 24
                                        }

                                        // Круглое фото исполнителя
                                        Rectangle {
                                            Layout.preferredWidth: 38
                                            Layout.preferredHeight: 38
                                            radius: 19
                                            color: Theme.surfaceContainerHighest
                                            clip: true

                                            Image {
                                                anchors.fill: parent
                                                source: modelData.coverUri || ""
                                                fillMode: Image.PreserveAspectCrop
                                                visible: !!modelData.coverUri
                                                cache: true
                                            }

                                            Icon {
                                                anchors.centerIn: parent
                                                name: "person"
                                                size: 20
                                                color: Theme.textTertiary
                                                visible: !modelData.coverUri
                                            }
                                        }

                                        Text {
                                            text: modelData.name
                                            font.pixelSize: Theme.fontBody
                                            font.bold: true
                                            color: Theme.textPrimary
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }

                                        Text {
                                            text: qsTr("%1 прослушиваний").arg(modelData.playCount)
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                        }
                                    }
                                }
                            }
                        }

                        // Топ альбомов
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            visible: topSectionCard.currentTopTab === 2

                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                visible: statsManager.topAlbums.length === 0

                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: 8

                                    Icon {
                                        name: "album"
                                        size: 18
                                        color: Theme.textTertiary
                                    }

                                    Text {
                                        text: qsTr("Нет данных об альбомах за выбранный период")
                                        font.pixelSize: Theme.fontBody
                                        color: Theme.textSecondary
                                    }
                                }
                            }

                            Repeater {
                                model: statsManager.topAlbums

                                delegate: Card {
                                    Layout.fillWidth: true
                                    implicitHeight: 52
                                    level: "high"
                                    interactive: true
                                    onClicked: root.openAlbum(modelData.id, modelData)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        spacing: 12

                                        Text {
                                            text: "#" + (index + 1)
                                            font.pixelSize: Theme.fontCaption
                                            font.bold: true
                                            color: index === 0 ? "#FFD700" : (index === 1 ? "#C0C0C0" : (index === 2 ? "#CD7F32" : Theme.textTertiary))
                                            Layout.preferredWidth: 24
                                        }

                                        // Обложка альбома
                                        Rectangle {
                                            Layout.preferredWidth: 38
                                            Layout.preferredHeight: 38
                                            radius: Theme.radiusSmall
                                            color: Theme.surfaceContainerHighest
                                            clip: true

                                            Image {
                                                anchors.fill: parent
                                                source: modelData.coverUri || ""
                                                fillMode: Image.PreserveAspectCrop
                                                visible: !!modelData.coverUri
                                                cache: true
                                            }

                                            Icon {
                                                anchors.centerIn: parent
                                                name: "album"
                                                size: 20
                                                color: Theme.textTertiary
                                                visible: !modelData.coverUri
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text {
                                                text: modelData.title
                                                font.pixelSize: Theme.fontBody
                                                font.bold: true
                                                color: Theme.textPrimary
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                            Text {
                                                text: modelData.artist
                                                font.pixelSize: Theme.fontCaption
                                                color: Theme.textSecondary
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Text {
                                            text: qsTr("%1 прослушиваний").arg(modelData.playCount)
                                            font.pixelSize: Theme.fontCaption
                                            color: Theme.textSecondary
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
