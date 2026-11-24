import QtQuick

import QtQuick.Controls

import QtQuick.Layouts

import MusicPlayer



// Полноэкранный живой визуализатор: вращающийся Picture Disc с обложкой альбома НА ВЕСЬ ДИАМЕТР,

// тонкими дорожками и органической реакцией на музыку

Item {

    id: root



    property var player: null

    property var lyricsManager: null

    property var whisperGenerator: null

    property var vinylArtManager: null

    property bool active: true



    signal selectSourceRequested()

    signal retrySearchRequested()

    signal showToastRequested(string msg)



    readonly property bool isPlaying: !!(root.player && root.player.isPlaying)

    readonly property color accentColor: Theme.accent

    readonly property color primaryColor: Theme.primary

    readonly property color secondaryColor: Theme.secondary



    // Реальные аудио-параметры трека из C++ аудио-движка Pulse

    // Управление спектральным анализатором Core Audio:

    // активируем только когда визуализатор реально открыт и воспроизводится музыка

    readonly property bool effectiveVisualizerActive: root.active && root.visible && root.isPlaying && !(root.player && root.player.windowMinimized)

    onEffectiveVisualizerActiveChanged: {

        if (root.player) {

            root.player.visualizerActive = effectiveVisualizerActive;

        }

    }

    onPlayerChanged: {

        if (root.player) {

            root.player.visualizerActive = effectiveVisualizerActive;

        }

    }

    Component.onCompleted: {

        if (root.player) {

            root.player.visualizerActive = effectiveVisualizerActive;

        }

    }

    Component.onDestruction: {

        if (root.player) {

            root.player.visualizerActive = false;

        }

    }



    readonly property real audioLevel: (root.player && root.isPlaying) ? Number(root.player.audioLevel) : 0.0

    readonly property real beatLevel: (root.player && root.isPlaying) ? Number(root.player.beatLevel) : 0.0



    property real customDiscSize: 0



    // Крупный адаптивный диаметр диска (согласован по размеру с обложкой альбома слева)

    readonly property real discSize: customDiscSize > 0

        ? customDiscSize

        : Math.max(240, Math.min(Math.min(root.width - 48, root.height * 0.68), 380))



    // Наличие локального файла диска (если пользователь положил cd.png или vinyl.png рядом с треком)

    readonly property bool hasVinylLabel: !!(root.player && root.player.hasVinylLabel && root.player.vinylLabelUrl)



    // Плавная физическая реакция диска на удар бочки / бита (Spring Beat Pulse)

    property real beatScale: 1.0

    onBeatLevelChanged: {

        if (!root.isPlaying) {

            beatScale = 1.0;

            return;

        }

        beatScale = 1.0 + root.beatLevel * 0.075 + root.audioLevel * 0.020;

    }



    Behavior on beatScale {

        NumberAnimation {

            duration: 110

            easing.type: Easing.OutCubic

        }

    }



    // ЦЕНТРАЛЬНАЯ КРУПНАЯ АНИМАЦИОННАЯ СЦЕНА (ДИСК + ВЫЛЕТАЮЩИЕ НОТЫ + РЕАКТИВНАЯ АУРА)

    Item {

        anchors.centerIn: parent

        width: root.discSize * 1.55

        height: root.discSize * 1.55



        // 1. Органическая реактивная аура свечения (дышит и вспыхивает от громкости и бита)

        Rectangle {

            id: auraGlow

            anchors.centerIn: parent

            width: root.discSize * (1.22 + root.audioLevel * 0.36 + root.beatLevel * 0.20)

            height: width

            radius: width / 2

            color: Theme.alpha(root.accentColor, Theme.isDark ? 0.16 : 0.20)

            opacity: root.isPlaying ? (0.24 + root.audioLevel * 0.45 + root.beatLevel * 0.30) : 0.10



            Behavior on width {

                NumberAnimation { duration: 120; easing.type: Easing.OutQuad }

            }

            Behavior on opacity {

                NumberAnimation { duration: 120 }

            }

        }



        // 2. Ударные волны резонанса (выбиваются наружу в такт басам и биту)

        Repeater {

            model: [

                { baseScale: 1.05, beatMult: 0.34, alphaMult: 0.70 },

                { baseScale: 1.16, beatMult: 0.46, alphaMult: 0.50 },

                { baseScale: 1.30, beatMult: 0.56, alphaMult: 0.35 }

            ]



            Rectangle {

                anchors.centerIn: parent

                width: root.discSize

                height: root.discSize

                radius: width / 2

                color: "transparent"

                border.width: 1.5

                border.color: Theme.alpha(root.accentColor, 0.45)



                scale: modelData.baseScale + root.beatLevel * modelData.beatMult + root.audioLevel * 0.12

                opacity: root.isPlaying ? Math.min(0.70, (root.beatLevel * 0.65 + root.audioLevel * 0.25) * modelData.alphaMult) : 0.0



                Behavior on scale {

                    NumberAnimation { duration: 130 + index * 30; easing.type: Easing.OutQuad }

                }

                Behavior on opacity {

                    NumberAnimation { duration: 140 }

                }

            }

        }



        // 3. НОТЫ, ВЫЛЕТАЮЩИЕ ИЗ ДИСКА

        Repeater {

            model: 6



            Item {

                id: particleItem



                property real emissionAngle: (index * 60 + Math.random() * 40) * (Math.PI / 180.0)

                property real flightProgress: 0.0

                property string noteIcon: ["music_note", "music_note_beamed", "music_note_stem", "music_note_sixteenth", "auto_awesome", "diamond"][index % 6]



                SequentialAnimation on flightProgress {

                    running: root.isPlaying

                    loops: Animation.Infinite



                    PauseAnimation {

                        duration: index * 420 + 100

                    }



                    ScriptAction {

                        script: {

                            particleItem.emissionAngle = Math.random() * Math.PI * 2;

                            const icons = ["music_note", "music_note_beamed", "music_note_stem", "music_note_sixteenth", "auto_awesome", "diamond"];

                            particleItem.noteIcon = icons[Math.floor(Math.random() * icons.length)];

                        }

                    }



                    NumberAnimation {

                        from: 0.0

                        to: 1.0

                        duration: 2200 + (index % 3) * 400

                        easing.type: Easing.OutCubic

                    }

                }



                readonly property real curRadius: (root.discSize * 0.50) + flightProgress * (root.discSize * (0.35 + root.beatLevel * 0.15))



                x: (parent.width / 2) + Math.cos(emissionAngle) * curRadius

                y: (parent.height / 2) + Math.sin(emissionAngle) * curRadius



                opacity: root.isPlaying

                    ? Math.sin(flightProgress * Math.PI) * (0.35 + root.audioLevel * 0.45 + root.beatLevel * 0.20)

                    : 0.0



                scale: 0.65 + flightProgress * 0.45 + root.beatLevel * 0.15

                rotation: emissionAngle * (180.0 / Math.PI) + flightProgress * 50



                Icon {

                    anchors.centerIn: parent

                    name: particleItem.noteIcon

                    size: 16 + (index % 3) * 2

                    color: (index % 2 === 0) ? root.accentColor : root.secondaryColor

                }

            }

        }



        // 4. КРУПНЫЙ ВРАЩАЮЩИЙСЯ ДИСК С ОБЛОЖКОЙ НА ВЕСЬ ДИАМЕТР (FULL BLEED)

        Item {

            id: cdContainer

            anchors.centerIn: parent

            width: root.discSize

            height: root.discSize

            scale: root.beatScale



            // ВРАЩАЮЩЕЕСЯ ТЕЛО ДИСКА

            Rectangle {

                id: rotatingDiscBody

                anchors.fill: parent

                radius: width / 2

                clip: true

                color: Theme.isDark ? "#121318" : "#E4E7EE"

                border.color: Theme.alpha(root.accentColor, 0.45)

                border.width: 1.5



                NumberAnimation on rotation {

                    id: discRotationAnim

                    from: 0

                    to: 360

                    duration: 14000

                    loops: Animation.Infinite

                    running: true

                    paused: !root.effectiveVisualizerActive

                }



                // ОБЛОЖКА АЛЬБОМА НА ВЕСЬ ДИАМЕТР (100% ШИРИНЫ И ВЫСОТЫ ДИСКА)

                RoundedImage {

                    anchors.fill: parent

                    radius: width / 2

                    source: {

                        if (root.hasVinylLabel) return root.player.vinylLabelUrl;

                        if (root.player && root.player.hasCover && root.player.coverArtUrl) return root.player.coverArtUrl;

                        return "";

                    }

                    fillMode: Image.PreserveAspectCrop

                    smooth: true

                    mipmap: true

                    visible: !!(root.player && root.player.hasCover && root.player.coverArtUrl) || root.hasVinylLabel

                }



                // Фолбэк-иконка альбома, если у аудиофайла вообще нет обложки

                Icon {

                    anchors.centerIn: parent

                    name: "album"

                    size: Math.round(parent.width * 0.45)

                    color: Theme.textOnAccent

                    visible: (!root.player || !root.player.hasCover) && !root.hasVinylLabel

                }



                // Тонкие прозрачные бороздки поверх обложки (эффект винила / диска)

                Repeater {

                    model: [0.94, 0.86, 0.78, 0.70, 0.62]

                    Rectangle {

                        anchors.centerIn: parent

                        width: rotatingDiscBody.width * modelData

                        height: width

                        radius: width / 2

                        color: "transparent"

                        border.color: Qt.rgba(255, 255, 255, 0.10)

                        border.width: 1

                    }

                }



                // Внешний защитный кант

                Rectangle {

                    anchors.fill: parent

                    radius: width / 2

                    color: "transparent"

                    border.color: Qt.rgba(255, 255, 255, 0.28)

                    border.width: 1.5

                }



                // ЦЕНТРАЛЬНОЕ МИНИАТЮРНОЕ ОТВЕРСТИЕ ШПИНДЕЛЯ (ТОЧКА 14px)

                Rectangle {

                    anchors.centerIn: parent

                    width: 14

                    height: 14

                    radius: 7

                    color: Theme.isDark ? "#0A0B0E" : "#D4D7DE"

                    border.color: Qt.rgba(255, 255, 255, 0.65)

                    border.width: 1.5

                    z: 10

                }

            }

        }

    }



    // Компактные кнопки управления текстом (только для обычных треков без слов в сплит-режиме)

    RowLayout {

        anchors.bottom: parent.bottom

        anchors.horizontalCenter: parent.horizontalCenter

        anchors.bottomMargin: 24

        spacing: 12

        visible: root.customDiscSize === 0 && !!(root.lyricsManager && !root.lyricsManager.isInstrumental && !root.lyricsManager.hasLyrics)



        ExpressiveButton {

            variant: "filled"

            iconName: "auto_awesome"

            text: (root.whisperGenerator && root.whisperGenerator.isGenerating)

                ? qsTr("Генерация (%1%)...").arg(Math.round(root.whisperGenerator.progress * 100))

                : qsTr("Сгенерировать караоке")

            visible: !!root.whisperGenerator

            enabled: root.player && root.player.hasTrack && (!root.whisperGenerator || !root.whisperGenerator.isGenerating)

            onClicked: {

                if (root.whisperGenerator && root.player && root.player.hasTrack) {

                    const promptHint = (root.player.artist && root.player.trackTitle)

                        ? (root.player.artist + " — " + root.player.trackTitle)

                        : (root.player.trackTitle || "");

                    root.whisperGenerator.generateLyrics(root.player.currentFilePath, "", promptHint);

                    root.showToastRequested(qsTr("Запуск генерации текста через Whisper..."));

                }

            }

        }



        ExpressiveButton {

            variant: "tonal"

            iconName: "public"

            text: qsTr("Выбрать источник...")

            onClicked: root.selectSourceRequested()

        }

    }

}