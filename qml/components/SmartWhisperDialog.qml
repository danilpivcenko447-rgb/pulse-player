import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

// Диалог подтверждения и умного выбора источника текста в аутентичном стиле Liquid Glass
Popup {
    id: root

    property var lyricsManager: null
    property var player: null
    property var whisperGenerator: null

    signal toastRequested(string message)

    modal: true
    focus: true
    anchors.centerIn: parent
    width: Math.min(parent ? parent.width - 32 : 500, 520)
    padding: 0
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    dim: true

    Overlay.modal: Rectangle {
        color: Qt.rgba(0, 0, 0, 0.65)
        Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
    }

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(220); easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.94; to: 1.0; duration: Theme.duration(220); easing.type: Easing.OutBack; easing.overshoot: 1.12 }
        }
    }

    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(160); easing.type: Easing.InCubic }
            NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: Theme.duration(160); easing.type: Easing.InCubic }
        }
    }

    // Подложка диалога в аутентичном стиле Liquid Glass
    background: Rectangle {
        radius: 24
        color: Theme.isDark ? Qt.rgba(20/255, 20/255, 26/255, 0.96) : Qt.rgba(252/255, 252/255, 255/255, 0.98)
        border.width: 1
        border.color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.14) : Qt.rgba(0, 0, 0, 0.12)

        // Мягкий акцентный оттенок активного трека
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Theme.alpha(Theme.primary, 0.05)
        }
    }

    readonly property bool isAlreadySynced: {
        if (!lyricsManager || !lyricsManager.hasLyrics || !lyricsManager.isSynced) return false;
        var src = (lyricsManager.sourceName || "").toLowerCase();
        return (src.indexOf("lrclib") !== -1 || src.indexOf("lrc.red") !== -1 || src.indexOf("apple music") !== -1 || src.indexOf("теги") !== -1 || src.indexOf("kugou") !== -1);
    }

    readonly property bool hasLocalLrc: {
        if (!lyricsManager) return false;
        var src = (lyricsManager.sourceName || "").toLowerCase();
        return (src.indexOf("пользовательский .lrc") !== -1 || src.indexOf("локальный") !== -1);
    }

    function startWhisperDirect() {
        if (whisperGenerator && player && player.hasTrack) {
            const promptHint = (player.artist && player.trackTitle)
                ? (player.artist + " - " + player.trackTitle)
                : (player.trackTitle || "");
            whisperGenerator.generateLyrics(player.currentFilePath, "", promptHint);
            root.toastRequested(qsTr("Запуск генерации текста через Whisper..."));
        }
        root.close();
    }

    function loadFromLrclib() {
        if (lyricsManager) {
            lyricsManager.fetchFromProvider("lrclib");
            root.toastRequested(qsTr("Загрузка текста из базы LRCLIB..."));
        }
        root.close();
    }

    function deleteLocalLrc() {
        if (lyricsManager) {
            lyricsManager.deleteLocalLrcFile();
        }
        root.close();
    }

    contentItem: ColumnLayout {
        spacing: 0

        // 1. ЗАГОЛОВОК ДИАЛОГА (LIQUID GLASS HEADER)
        RowLayout {
            Layout.fillWidth: true
            Layout.margins: 18
            spacing: 12

            Rectangle {
                width: 40
                height: 40
                radius: 12
                color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.20)
                border.color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.35)
                border.width: 1
                clip: true

                RoundedImage {
                    anchors.fill: parent
                    radius: 12
                    source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
                    visible: !!(root.player && root.player.hasCover)
                    fillMode: Image.PreserveAspectCrop
                }

                Icon {
                    anchors.centerIn: parent
                    name: "auto_awesome"
                    size: 20
                    color: Theme.primary
                    visible: !root.player || !root.player.hasCover
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: root.isAlreadySynced
                        ? qsTr("Текст песни уже синхронизирован")
                        : (root.hasLocalLrc
                            ? qsTr("Выбор источника караоке")
                            : qsTr("Синхронизация текста (Whisper)"))
                    font.family: Theme.fontDisplay
                    font.pixelSize: 17
                    font.bold: true
                    color: Theme.textPrimary
                }

                Text {
                    text: (player && player.hasTrack)
                        ? (player.artist + " — " + player.trackTitle)
                        : (root.lyricsManager ? qsTr("Текущий источник: %1").arg(root.lyricsManager.sourceName || "") : "")
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    color: Theme.primary
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            IconButton {
                iconName: "close"
                variant: "standard"
                implicitWidth: 32
                implicitHeight: 32
                onClicked: root.close()
            }
        }

        // 2. ОПИСАНИЕ СИТУАЦИИ
        Text {
            Layout.fillWidth: true
            Layout.leftMargin: 18
            Layout.rightMargin: 18
            Layout.bottomMargin: 14
            wrapMode: Text.WordWrap
            font.family: Theme.fontFamily
            font.pixelSize: 13
            lineHeight: 1.35
            color: Theme.textSecondary
            text: {
                if (root.isAlreadySynced) {
                    return qsTr("Для этого трека уже загружен точный текст (%1).\nПри повторном распознавании через Whisper нейросеть слушает аудио на слух, что может привести к ошибкам в словах.").arg(root.lyricsManager ? root.lyricsManager.sourceName : "");
                } else if (root.hasLocalLrc) {
                    return qsTr("Для трека активен локальный файл .lrc (распознанный ранее). В онлайн-базе LRCLIB доступен проверенный студийный текст со всеми словами и точными таймкодами.");
                } else {
                    return qsTr("Для этого трека ещё нет синхронизированного текста. Вы можете найти проверенную версию в базе LRCLIB или распознать слова нейросетью Whisper.");
                }
            }
        }

        // 3. ИНТЕРАКТИВНЫЕ ПЛИТКИ ДЕЙСТВИЙ В СТИЛЕ LIQUID GLASS
        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            Layout.bottomMargin: 18
            spacing: 8

            // ПЛИТКА 1: РЕКОМЕНДУЕМОЕ ДЕЙСТВИЕ
            Rectangle {
                id: recTile
                Layout.fillWidth: true
                height: 58
                radius: 16
                color: recMouse.pressed
                    ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.25)
                    : (recMouse.containsMouse
                        ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.18)
                        : Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.10))
                border.color: recMouse.containsMouse
                    ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.55)
                    : Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.35)
                border.width: 1

                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                MouseArea {
                    id: recMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.isAlreadySynced) {
                            root.close();
                        } else {
                            root.loadFromLrclib();
                        }
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 16
                    spacing: 12

                    Rectangle {
                        implicitWidth: 38
                        implicitHeight: 38
                        radius: 19
                        color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.22)
                        border.color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.40)
                        border.width: 1

                        Icon {
                            anchors.centerIn: parent
                            name: root.isAlreadySynced ? "check" : "public"
                            size: 18
                            color: Theme.primary
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            text: root.isAlreadySynced
                                ? qsTr("Оставить текущий текст")
                                : qsTr("Загрузить точный текст из LRCLIB")
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.bold: true
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                        }

                        Text {
                            text: root.isAlreadySynced
                                ? qsTr("Сохранить качественный проверенный текст")
                                : qsTr("Проверенный текст караоке из открытой базы")
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.primary
                            elide: Text.ElideRight
                        }
                    }

                    Rectangle {
                        height: 20
                        radius: 10
                        width: recBadgeText.implicitWidth + 12
                        color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.25)
                        border.color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.45)
                        border.width: 1

                        Text {
                            id: recBadgeText
                            anchors.centerIn: parent
                            text: qsTr("Рекомендуется")
                            font.pixelSize: 10
                            font.bold: true
                            color: Theme.primary
                        }
                    }
                }
            }

            // ПЛИТКА 2: ЗАПУСК WHISPER
            Rectangle {
                id: whisperTile
                Layout.fillWidth: true
                height: 58
                radius: 16
                color: whisperMouse.pressed
                    ? Qt.rgba(1, 1, 1, 0.12)
                    : (whisperMouse.containsMouse
                        ? Qt.rgba(1, 1, 1, Theme.isDark ? 0.08 : 0.45)
                        : Qt.rgba(1, 1, 1, Theme.isDark ? 0.04 : 0.25))
                border.color: whisperMouse.containsMouse
                    ? Qt.rgba(1, 1, 1, Theme.isDark ? 0.20 : 0.45)
                    : Qt.rgba(1, 1, 1, Theme.isDark ? 0.08 : 0.18)
                border.width: 1

                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                MouseArea {
                    id: whisperMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.startWhisperDirect()
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 16
                    spacing: 12

                    Rectangle {
                        implicitWidth: 38
                        implicitHeight: 38
                        radius: 19
                        color: Qt.rgba(1, 1, 1, Theme.isDark ? 0.08 : 0.35)
                        border.color: Qt.rgba(1, 1, 1, Theme.isDark ? 0.12 : 0.25)
                        border.width: 1

                        Icon {
                            anchors.centerIn: parent
                            name: "auto_awesome"
                            size: 18
                            color: Theme.textPrimary
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            text: root.isAlreadySynced
                                ? qsTr("Сгенерировать через Whisper AI всё равно")
                                : (root.hasLocalLrc
                                    ? qsTr("Сгенерировать через Whisper AI заново")
                                    : qsTr("Сгенерировать караоке через Whisper AI"))
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.bold: true
                            color: Theme.textPrimary
                            elide: Text.ElideRight
                        }

                        Text {
                            text: qsTr("Локальное нейросетевое распознавание из звука")
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.textSecondary
                            elide: Text.ElideRight
                        }
                    }

                    Icon {
                        name: "arrow_forward"
                        size: 16
                        color: Theme.textTertiary
                        visible: whisperMouse.containsMouse
                    }
                }
            }

            // ПЛИТКА 3: УДАЛЕНИЕ ЛОКАЛЬНОГО .LRC (ТОЛЬКО ЕСЛИ ОН ДЕЙСТВИТЕЛЬНО АКТИВЕН)
            Rectangle {
                id: deleteTile
                Layout.fillWidth: true
                height: 50
                radius: 14
                visible: root.hasLocalLrc
                color: deleteMouse.pressed
                    ? Qt.rgba(255/255, 75/255, 75/255, 0.18)
                    : (deleteMouse.containsMouse
                        ? Qt.rgba(255/255, 75/255, 75/255, 0.10)
                        : Qt.rgba(255/255, 75/255, 75/255, 0.04))
                border.color: deleteMouse.containsMouse
                    ? Qt.rgba(255/255, 75/255, 75/255, 0.35)
                    : Qt.rgba(255/255, 75/255, 75/255, 0.15)
                border.width: 1

                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                MouseArea {
                    id: deleteMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.deleteLocalLrc()
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 16
                    spacing: 12

                    Icon {
                        name: "delete"
                        size: 18
                        color: "#FF6B6B"
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        Text {
                            text: qsTr("Удалить локальный .lrc файл")
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.bold: true
                            color: "#FF6B6B"
                        }

                        Text {
                            text: qsTr("Удалить файл с диска и загружать текст из баз")
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            color: Theme.textTertiary
                        }
                    }
                }
            }
        }
    }
}
