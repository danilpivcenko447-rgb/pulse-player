import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import MusicPlayer

// Аудиофильский слепой ABX-компаратор (foobar2000 foo_abx style) в едином стиле Liquid Glass
Dialog {
    id: root

    property var player: null
    property var eqManager: null
    signal showToastRequested(string message)

    onOpened: {
        abx.setEqualizerManager(root.eqManager);
    }
    onClosed: {
        if (abx.active) {
            abx.stopSession();
        }
    }

    anchors.centerIn: Overlay.overlay
    modal: true
    dim: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    padding: 20
    width: Math.min(620, Overlay.overlay ? Overlay.overlay.width - 32 : 620)
    height: Math.min(abxBodyCol.implicitHeight + 60, Overlay.overlay ? Overlay.overlay.height - 32 : 680)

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
        color: Qt.rgba(0, 0, 0, 0.56)
        Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
    }

    background: GlassSurface {
        radius: Theme.radiusCard
        surfaceColor: Theme.surfaceContainerHighest
        elevationShadow: true
        live: false
    }

    AbxComparator {
        id: abx
    }

    FileDialog {
        id: fileADialog
        title: qsTr("Выберите эталонный файл A (напр. FLAC)")
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Аудиофайлы (*.flac *.wav *.mp3 *.m4a *.aac *.ogg *.opus *.dsf *.dff)"), qsTr("Все файлы (*.*)")]
        onAccepted: abx.setFileUrlA(selectedFile)
    }

    FileDialog {
        id: fileBDialog
        title: qsTr("Выберите сравниваемый файл B (напр. MP3 320)")
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Аудиофайлы (*.flac *.wav *.mp3 *.m4a *.aac *.ogg *.opus *.dsf *.dff)"), qsTr("Все файлы (*.*)")]
        onAccepted: abx.setFileUrlB(selectedFile)
    }

    contentItem: ColumnLayout {
        id: abxBodyCol
        clip: true
        spacing: 14

        // Заголовок
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Rectangle {
                width: 38
                height: 38
                radius: Theme.radiusMedium
                color: Theme.accentDim
                border.width: 1
                border.color: Theme.alpha(Theme.accent, 0.5)

                Icon {
                    anchors.centerIn: parent
                    name: "equalizer"
                    size: 20
                    color: Theme.accent
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: qsTr("Слепой ABX-компаратор")
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.fontTitle
                    font.bold: true
                    color: Theme.textPrimary
                }
                Text {
                    text: qsTr("Честная проверка слышимости разницы без предвзятости")
                    font.pixelSize: Theme.fontCaption
                    color: Theme.textSecondary
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            IconButton {
                iconName: "close"
                tooltipText: qsTr("Закрыть")
                onClicked: root.close()
            }
        }

        // Режим сравнения
        GlassFilterBar {
            Layout.fillWidth: true
            enabled: !abx.active
            opacity: abx.active ? 0.55 : 1.0
            currentKey: "" + abx.compareMode
            model: [
                { key: "0", text: qsTr("Чистый сигнал (A) vs Текущий EQ/DSP (B)"), icon: "equalizer" },
                { key: "1", text: qsTr("Файл A vs Файл B"), icon: "audio_file" }
            ]
            onItemSelected: (idx, key) => abx.compareMode = parseInt(key)
        }

        // Выбор файлов для режима 1
        Rectangle {
            Layout.fillWidth: true
            visible: abx.compareMode === 1
            implicitHeight: filesCol.implicitHeight + 18
            radius: Theme.radiusMedium
            color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.06 : 0.05)
            border.width: 1
            border.color: Theme.alpha(Theme.glassEdge, 0.25)

            ColumnLayout {
                id: filesCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 9
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        text: "A: " + abx.fileNameA
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textPrimary
                        elide: Text.ElideMiddle
                        Layout.fillWidth: true
                    }
                    ExpressiveButton {
                        variant: "tonal"
                        enabled: !abx.active
                        text: qsTr("Выбрать A")
                        onClicked: fileADialog.open()
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        text: "B: " + abx.fileNameB
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textPrimary
                        elide: Text.ElideMiddle
                        Layout.fillWidth: true
                    }
                    ExpressiveButton {
                        variant: "tonal"
                        enabled: !abx.active
                        text: qsTr("Выбрать B")
                        onClicked: fileBDialog.open()
                    }
                }
            }
        }

        // Настройка длины серии (пока тест не активен)
        Flow {
            Layout.fillWidth: true
            spacing: 8
            visible: !abx.active

            Text {
                height: 32
                verticalAlignment: Text.AlignVCenter
                text: qsTr("Количество попыток:")
                font.pixelSize: Theme.fontCaption
                color: Theme.textSecondary
            }

            Repeater {
                model: [8, 10, 12, 16]
                Chip {
                    text: modelData + ""
                    checked: abx.totalTrials === modelData
                    onClicked: abx.totalTrials = modelData
                }
            }
        }

        // Карточка прослушивания A / B / X и ответа
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: testPadCol.implicitHeight + 24
            radius: Theme.radiusMedium
            color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.07 : 0.06)
            border.width: 1
            border.color: abx.active ? Theme.alpha(Theme.accent, 0.45) : Theme.alpha(Theme.glassEdge, 0.25)

            ColumnLayout {
                id: testPadCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 12

                // Статус / Вердикт
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: abx.verdictText
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.fontBody
                    font.bold: true
                    color: abx.finished
                        ? (abx.pValue < 0.05 ? "#22C55E" : "#FF9800")
                        : Theme.textPrimary
                }

                // Кнопки переключения источников прослушивания A / B / X
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    enabled: abx.active
                    opacity: abx.active ? 1.0 : 0.45

                    Repeater {
                        model: [
                            { slot: "A", label: qsTr("Слушать A") },
                            { slot: "B", label: qsTr("Слушать B") },
                            { slot: "X", label: qsTr("Слушать X (?)") }
                        ]
                        ExpressiveButton {
                            Layout.fillWidth: true
                            variant: abx.activeSlot === modelData.slot ? "filled" : "tonal"
                            text: modelData.label
                            onClicked: abx.selectSlot(modelData.slot)
                        }
                    }
                }

                // Кнопки ответа: X == A или X == B
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    visible: abx.active && !abx.finished

                    ExpressiveButton {
                        Layout.fillWidth: true
                        variant: "outlined"
                        text: qsTr("X звучит как A")
                        onClicked: abx.submitGuess("A")
                    }

                    ExpressiveButton {
                        Layout.fillWidth: true
                        variant: "outlined"
                        text: qsTr("X звучит как B")
                        onClicked: abx.submitGuess("B")
                    }
                }

                // Прогресс серии
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: abx.trialHistory.length > 0

                    Repeater {
                        model: abx.trialHistory
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 18
                            radius: 6
                            color: modelData.correct ? Theme.alpha("#22C55E", 0.28) : Theme.alpha("#FF5252", 0.25)
                            border.width: 1
                            border.color: modelData.correct ? "#22C55E" : "#FF5252"

                            Text {
                                anchors.centerIn: parent
                                text: modelData.trial + ":" + modelData.actual
                                font.pixelSize: 10
                                font.bold: true
                                color: Theme.textPrimary
                            }
                        }
                    }
                }
            }
        }

        // Нижние кнопки управления
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Item { Layout.fillWidth: true }

            ExpressiveButton {
                variant: "outlined"
                text: abx.active ? qsTr("Остановить тест") : qsTr("Закрыть")
                onClicked: {
                    if (abx.active) abx.stopSession();
                    else root.close();
                }
            }

            ExpressiveButton {
                variant: "filled"
                iconName: "play_arrow"
                visible: !abx.active
                text: abx.finished ? qsTr("Повторить тест") : qsTr("Начать ABX-тест")
                onClicked: {
                    if (!abx.startSession()) {
                        root.showToastRequested(qsTr("Выберите оба файла A и B перед запуском теста"));
                    }
                }
            }
        }
    }
}
