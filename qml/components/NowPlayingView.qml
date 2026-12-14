import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Dialogs
import MusicPlayer

Item {
    id: root

    property var player
    property var eqManager: null
    property var lyricsManager: null
    property var spatialManager: null
    property var wasapiManager: null
    property bool isOpen: false
    property bool queueOpen: false
    property bool showLyrics: true
    property bool floatingLyricsActive: false
    property var whisperGenerator: null
    property var vinylArtManager: null
    signal toggleFloatingLyricsRequested()

    // Плавная органическая анимация дыхания обложки альбома при воспроизведении (замораживается при сворачивании и модальных окнах)
    property real coverBreathScale: 1.0
    SequentialAnimation on coverBreathScale {
        running: !!(root.player && root.player.isPlaying && root.isOpen && !root.player.windowMinimized && !root.hasOpenPopup() && Theme.animationsEnabled)
        loops: Animation.Infinite
        NumberAnimation { from: 1.0; to: 1.026; duration: 2800; easing.type: Easing.InOutSine }
        NumberAnimation { from: 1.026; to: 1.0; duration: 2800; easing.type: Easing.InOutSine }
    }

    signal closeRequested()
    signal openLyricsRequested()
    signal openQueueRequested()
    signal openTrackPropertiesRequested()
    signal addToPlaylistRequested(string filePath)
    signal openTagEditorRequested(string filePath)
    signal openEqualizerRequested()
    signal openOutputSettingsRequested()
    signal openLrcFileDialogRequested()
    signal openArtistRequested(string artist)
    signal openAlbumRequested(string album)
    signal showToastRequested(string message)

    function showToast(msg) {
        showToastRequested(msg);
    }

    property var originItem: null

    property real transitionProgress: isOpen ? 1.0 : 0.0
    Behavior on transitionProgress {
        NumberAnimation {
            duration: root.isOpen ? Theme.duration(360) : Theme.duration(280)
            easing.type: Easing.OutCubic
        }
    }

    visible: isOpen || transitionProgress > 0.001

    function getEstimatedTargetRect() {
        var margin = 24;
        var sideMargin = (root.width >= 720) ? 36 : 16;
        var availW = Math.max(320, root.width - margin * 2 - sideMargin * 2);
        var splitContainerW = Math.min(availW, Math.max(960, Math.round(root.height * 1.65)), 1520);
        var splitOffsetX = (root.width - splitContainerW) / 2;
        var splitW = Math.min(640, Math.max(300, Math.round(splitContainerW * 0.44)));
        // Нижняя панель управления и док занимают около 230px:
        var bottomControlsH = 230;
        var splitH = Math.max(220, root.height - margin * 2 - 48 - 12 - bottomControlsH - 12);
        var maxH = Math.max(220, splitH - 120);
        var maxW = Math.max(220, splitW - 24);
        var size = Math.min(580, Math.min(maxH, maxW));
        var targetX = splitOffsetX + (splitW - size) / 2;
        var totalColH = size + 12 + 100;
        var topOffset = Math.max(0, (splitH - totalColH) / 2);
        var targetY = margin + 48 + 12 + topOffset;
        return Qt.rect(targetX, targetY, size, size);
    }

    property rect originCoverRect: Qt.rect(36, root.height - 80, 46, 46)
    property rect targetCoverRect: getEstimatedTargetRect()

    function updateTargetCoverRect() {
        if (npCoverContainer && npCoverContainer.parent && npCoverContainer.width > 20 && npCoverContainer.height > 20) {
            var p = npCoverContainer.mapToItem(root, 0, 0);
            var curOffsetY = (contentTranslate && contentTranslate.y) ? contentTranslate.y : 0;
            if (p.x > 0 && p.y > 0) {
                targetCoverRect = Qt.rect(p.x, p.y - curOffsetY, npCoverContainer.width, npCoverContainer.height);
                return;
            }
        }
        targetCoverRect = getEstimatedTargetRect();
    }

    function captureGeometry() {
        if (originItem && typeof originItem.getCoverGlobalRect === "function") {
            originCoverRect = originItem.getCoverGlobalRect(root);
        } else {
            originCoverRect = Qt.rect(36, Math.max(100, root.height - 80), 46, 46);
        }
        updateTargetCoverRect();
    }

    // При каждом открытии «Сейчас играет» сразу показываем полноэкранный сплит-режим
    onIsOpenChanged: {
        if (isOpen) {
            root.showLyrics = true;
            captureGeometry();
            Qt.callLater(updateTargetCoverRect);
        } else {
            captureGeometry();
        }
    }
    onWidthChanged: if (isOpen) { captureGeometry(); Qt.callLater(updateTargetCoverRect); }
    onHeightChanged: if (isOpen) { captureGeometry(); Qt.callLater(updateTargetCoverRect); }

    function hasOpenPopup() {
        return !!(npArtistSelectMenu && npArtistSelectMenu.opened)
            || !!(trackActionsMenu && trackActionsMenu.opened)
            || !!(headerOffsetPopup && headerOffsetPopup.opened)
            || !!(lyricsSourceDialog && lyricsSourceDialog.opened)
            || !!(smartWhisperDialog && smartWhisperDialog.opened)
            || !!(addLyricsDialog && addLyricsDialog.opened)
            || !!(npOutputPicker && npOutputPicker.opened);
    }

    function closeTopPopup() {
        if (npArtistSelectMenu && npArtistSelectMenu.opened) { npArtistSelectMenu.close(); return true; }
        if (trackActionsMenu && trackActionsMenu.opened) { trackActionsMenu.close(); return true; }
        if (headerOffsetPopup && headerOffsetPopup.opened) { headerOffsetPopup.close(); return true; }
        if (lyricsSourceDialog && lyricsSourceDialog.opened) { lyricsSourceDialog.close(); return true; }
        if (smartWhisperDialog && smartWhisperDialog.opened) { smartWhisperDialog.close(); return true; }
        if (addLyricsDialog && addLyricsDialog.opened) { addLyricsDialog.close(); return true; }
        if (npOutputPicker && npOutputPicker.opened) { npOutputPicker.close(); return true; }
        return false;
    }

    // Перехват клавиши Escape для быстрого закрытия
    Keys.onEscapePressed: (event) => {
        if (!root.closeTopPopup()) {
            root.closeRequested();
        }
        event.accepted = true;
    }

    // Блокируем клики под оверлеем
    MouseArea {
        anchors.fill: parent
        z: -1
        onClicked: {}
    }

    // ================== ЖИВОЙ АНИМИРОВАННЫЙ MESH GRADIENT ФОН (BITCHORD / APPLE MUSIC) ==================
    Item {
        id: npBackdrop
        anchors.fill: parent
        z: -1

        Rectangle {
            anchors.fill: parent
            opacity: root.transitionProgress
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.mix(Theme.background, Theme.primary, 0.22) }
                GradientStop { position: 0.55; color: Theme.background }
                GradientStop { position: 1.0; color: Theme.mix(Theme.background, Theme.secondary, 0.18) }
            }
        }

        // MeshGradientBackdrop рендерится в низком разрешении (160x160) и плавно проявляется с первого кадра открытия.
        // Непрерывные анимации дрейфа/дыхания (active) включаем после завершения 360 мс перехода,
        // чтобы во время анимации открытия не пересобирать FBO каждый кадр.
        MeshGradientBackdrop {
            anchors.fill: parent
            player: root.player
            active: root.isOpen && root.transitionProgress >= 0.99
            visible: root.transitionProgress > 0.001
            opacity: root.transitionProgress
        }
    }

    function openActionsMenu(btn) {
        var p = btn.mapToItem(root, 0, 0);
        var menuW = trackActionsMenu.implicitWidth > 0 ? trackActionsMenu.implicitWidth : 390;
        var menuH = trackActionsMenu.contentHeight > 0 ? (trackActionsMenu.contentHeight + 16) : 480;
        var x = Math.max(16, Math.min(root.width - menuW - 16, p.x + btn.width - menuW));
        var y = Math.max(16, Math.min(root.height - menuH - 16, p.y + btn.height + 6));
        trackActionsMenu.popup(root, x, y);
    }

    // Генерация пословных меток для построчного текста (LRC без Whisper или перевода),
    // чтобы при переносе на 2+ строк подсветка шла строго последовательно строка за строкой,
    // а не одновременно с начала обеих строк.
    function makeSyntheticWords(rawText, startTime, duration) {
        if (!rawText) return [];
        var str = ("" + rawText).trim();
        if (str.length === 0) return [];

        var tokens = str.split(/\s+/);
        if (tokens.length === 0) return [];

        var totalChars = 0;
        for (var i = 0; i < tokens.length; i++) {
            totalChars += Math.max(1, tokens[i].length);
        }
        if (totalChars <= 0) totalChars = 1;

        var wordsList = [];
        var cur = startTime;
        var dur = Math.max(600, duration);

        for (var j = 0; j < tokens.length; j++) {
            var wLen = Math.max(1, tokens[j].length);
            var wDur = (wLen / totalChars) * dur;
            wDur = Math.max(80, wDur);
            var nxt = (j === tokens.length - 1) ? (startTime + dur) : Math.round(cur + wDur);
            wordsList.push({
                word: tokens[j],
                startTime: cur,
                endTime: nxt
            });
            cur = nxt;
        }
        return wordsList;
    }

    // Отделяет бэк-вокал / продюсер-теги в скобках из любого места строки (включая вложенные скобки)
    // и убирает все скобки, сохраняя относительную позицию для синтетических таймингов LRC.
    function splitParentheticalLyrics(rawText) {
        if (!rawText) return { main: "", adlib: "", adlibRatio: 0.5 };
        var str = ("" + rawText).trim();
        var depth = 0;
        var blockStart = -1;
        var firstIdx = -1;
        var mainParts = [];
        var adlibParts = [];
        var mainSegStart = 0;

        for (var i = 0; i < str.length; i++) {
            var ch = str.charAt(i);
            if (ch === "(") {
                if (depth === 0) {
                    if (i > mainSegStart) {
                        mainParts.push(str.slice(mainSegStart, i));
                    }
                    blockStart = i;
                    if (firstIdx < 0) firstIdx = i;
                }
                depth++;
            } else if (ch === ")" && depth > 0) {
                depth--;
                if (depth === 0 && blockStart >= 0) {
                    var inner = str.slice(blockStart + 1, i).replace(/[()]/g, "").trim();
                    if (inner.length > 0) adlibParts.push(inner);
                    mainSegStart = i + 1;
                    blockStart = -1;
                }
            }
        }
        // Если осталась незакрытая скобка — возвращаем остаток в основной текст, не ломая строку
        if (depth > 0 && blockStart >= 0) {
            mainParts.push(str.slice(blockStart));
        } else if (mainSegStart < str.length) {
            mainParts.push(str.slice(mainSegStart));
        }

        if (adlibParts.length === 0) {
            return { main: str, adlib: "", adlibRatio: 0.5 };
        }
        var mainStr = mainParts.join(" ").replace(/\s+/g, " ").replace(/\s+([.,!?;:])/g, "$1").trim();
        var ratio = (str.length > 0 && firstIdx >= 0) ? Math.max(0.0, Math.min(0.85, firstIdx / str.length)) : 0.5;
        return {
            main: mainStr,
            adlib: adlibParts.join("  "),
            adlibRatio: ratio
        };
    }

    function stripOuterParensFromWords(wordSlice) {
        if (!wordSlice || wordSlice.length === 0) return [];
        var out = [];
        for (var k = 0; k < wordSlice.length; k++) {
            var item = wordSlice[k];
            var raw = item && item.word ? ("" + item.word) : "";
            var w = raw.replace(/[()]/g, "").trim();
            if (w.length > 0) {
                var entry = {
                    word: w,
                    startTime: item.startTime,
                    endTime: item.endTime
                };
                if (item.syllables && item.syllables.length > 0) {
                    var moved = [];
                    var pos = 0;
                    for (var c = 0; c < raw.length; c++) {
                        moved.push(pos);
                        var ch = raw.charAt(c);
                        if (ch !== "(" && ch !== ")") pos++;
                    }
                    moved.push(pos);
                    var syls = [];
                    for (var s = 0; s < item.syllables.length; s++) {
                        var syl = item.syllables[s];
                        var sc = Math.max(0, Math.min(w.length, moved[Math.min(raw.length, Math.max(0, syl.startChar))] || 0));
                        var ec = Math.max(sc, Math.min(w.length, moved[Math.min(raw.length, Math.max(0, syl.endChar))] || w.length));
                        syls.push({
                            startTime: syl.startTime,
                            endTime: syl.endTime,
                            startChar: sc,
                            endChar: ec
                        });
                    }
                    entry.syllables = syls;
                }
                out.push(entry);
            }
        }
        return out;
    }

    function splitTimedWordsForAdlib(words, mainText, adlibText) {
        if (!adlibText || adlibText.length === 0) {
            return { mainWords: words || [], adlibWords: [] };
        }
        if (!words || words.length === 0) {
            return { mainWords: [], adlibWords: [] };
        }
        if (!mainText || mainText.length === 0) {
            return { mainWords: [], adlibWords: stripOuterParensFromWords(words) };
        }
        // Учитываем вложенную глубину скобок среди пословных меток
        var mainWords = [];
        var rawAdlibWords = [];
        var parenDepth = 0;
        for (var i = 0; i < words.length; i++) {
            var item = words[i];
            var w = item && item.word ? ("" + item.word).trim() : "";
            var openCount = (w.match(/\(/g) || []).length;
            var closeCount = (w.match(/\)/g) || []).length;
            if (parenDepth > 0 || openCount > 0) {
                rawAdlibWords.push(item);
                parenDepth = Math.max(0, parenDepth + openCount - closeCount);
            } else {
                mainWords.push(item);
            }
        }
        return {
            mainWords: mainWords,
            adlibWords: stripOuterParensFromWords(rawAdlibWords)
        };
    }


    LyricsSourceDialog {
        id: lyricsSourceDialog
        lyricsManager: root.lyricsManager
        player: root.player
    }

    SmartWhisperDialog {
        id: smartWhisperDialog
        lyricsManager: root.lyricsManager
        player: root.player
        whisperGenerator: root.whisperGenerator
        onToastRequested: (msg) => root.showToast(msg)
    }

    AddLyricsDialog {
        id: addLyricsDialog
        lyricsManager: root.lyricsManager
        onSelectFileRequested: root.openLrcFileDialogRequested()
    }

    // Визуальный диалог полного пути аудиосигнала (Signal Path в 1 клик)
    AudioSignalPathDialog {
        id: signalPathDialog
        player: root.player
        eqManager: root.eqManager
        spatialManager: root.spatialManager
        wasapiManager: root.wasapiManager
        onOpenEqualizerRequested: root.openEqualizerRequested()
        onOpenOutputSettingsRequested: root.openOutputSettingsRequested()
        onOpenTrackPropertiesRequested: root.openTrackPropertiesRequested()
    }

    Connections {
        target: root.lyricsManager
        function onSaveNotificationChanged() {
            if (root.lyricsManager && root.lyricsManager.saveNotification && root.lyricsManager.saveNotification.length > 0) {
                root.showToast(root.lyricsManager.saveNotification);
            }
        }
    }

    // Вспомогательная функция разделения нескольких авторов
    function splitArtists(artistStr) {
        if (!artistStr) return [];
        var str = ("" + artistStr).trim();
        if (!str) return [];

        var placeholder = "___COMMA___";
        var protectedStr = str.replace(/Tyler,\s*The Creator/gi, "Tyler" + placeholder + " The Creator");

        var clean = protectedStr.replace(/\s+(feat\.?|ft\.?)\s+/gi, ", ")
                                .replace(/\s+&\s+/g, ", ")
                                .replace(/\s*\/\s*/g, ", ");
        var parts = clean.split(",");
        var result = [];
        var seen = {};
        for (var i = 0; i < parts.length; ++i) {
            var a = parts[i].replace(new RegExp(placeholder, "g"), ",").trim();
            if (a.length > 0 && !seen[a.toLowerCase()]) {
                seen[a.toLowerCase()] = true;
                result.push(a);
            }
        }
        return result;
    }

    // Компонент пункта меню конкретного исполнителя
    Component {
        id: npArtistMenuItemComponent
        MenuItem {
            property string artistName: ""
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/person.svg"
            onTriggered: {
                npArtistSelectMenu.close();
                root.openArtistRequested(artistName);
            }
        }
    }

    // Меню быстрого выбора конкретного артиста для перехода
    ExpressiveMenu {
        id: npArtistSelectMenu
        implicitWidth: 260
        transformOrigin: Item.TopLeft
    }

    function openArtistSelectMenu(sourceItem, artists) {
        while (npArtistSelectMenu.count > 0) {
            npArtistSelectMenu.removeItem(npArtistSelectMenu.itemAt(0));
        }
        for (var i = 0; i < artists.length; ++i) {
            var artName = artists[i];
            var mi = npArtistMenuItemComponent.createObject(npArtistSelectMenu, {
                "text": artName,
                "artistName": artName
            });
            if (mi) {
                npArtistSelectMenu.addItem(mi);
            }
        }
        var p = sourceItem.mapToItem(root, 0, sourceItem.height + 4);
        var menuW = npArtistSelectMenu.implicitWidth > 0 ? npArtistSelectMenu.implicitWidth : 260;
        var menuX = Math.max(16, Math.min(root.width - menuW - 16, p.x + (sourceItem.width - menuW) / 2));
        var menuY = Math.max(16, Math.min(root.height - 240, p.y));
        npArtistSelectMenu.popup(root, menuX, menuY);
    }

    // ================== МЕНЮ «...» (MORE ACTIONS) ==================
    ExpressiveMenu {
        id: trackActionsMenu
        implicitWidth: 390
        width: implicitWidth
        property string filePath: (root.player && root.player.currentFilePath) ? root.player.currentFilePath : ""

        // 1. Плейлисты и избранное
        MenuItem {
            text: qsTr("Добавить в плейлист...")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/playlist_add.svg"
            enabled: !!(root.player && root.player.hasTrack)
            onTriggered: root.addToPlaylistRequested(trackActionsMenu.filePath)
        }

        MenuItem {
            readonly property bool isSpotifyTrack: {
                if (!root.player || !root.player.hasTrack) return false;
                if (root.player.isSpotifyTrack) return true;
                if (root.player.isOnline) return true;
                var fp = root.player.currentFilePath || "";
                return fp.indexOf("spotify:") === 0 || fp.indexOf("online:") === 0 || fp.indexOf("http://") === 0 || fp.indexOf("https://") === 0;
            }
            readonly property bool isFav: {
                if (isSpotifyTrack) {
                    var _ref = SpotifyManager.likedTracks;
                    return typeof SpotifyManager !== "undefined" && SpotifyManager && SpotifyManager.isSpotifyTrackLiked("", root.player.artist, root.player.trackTitle);
                }
                return !!(root.player && root.player.currentTrackRating === 1);
            }
            text: isFav ? qsTr("Удалить из избранного") : qsTr("Добавить в избранное")
            icon.source: isFav ? "qrc:/qt/qml/MusicPlayer/resources/icons/favorite.svg" : "qrc:/qt/qml/MusicPlayer/resources/icons/favorite_border.svg"
            onTriggered: {
                if (!root.player || !root.player.hasTrack) return;
                if (isSpotifyTrack) {
                    SpotifyManager.toggleSpotifyTrackLiked("", root.player.artist, root.player.trackTitle, root.player.album, root.player.coverArtUrl, root.player.duration);
                } else {
                    var wasFav = (root.player.currentTrackRating === 1);
                    root.player.setRating(wasFav ? 0 : 1);
                }
            }
        }

        MenuSeparator {}

        // 2. Тексты и караоке
        MenuItem {
            text: qsTr("Добавить текст...")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/lyrics.svg"
            onTriggered: addLyricsDialog.open()
        }

        MenuItem {
            text: (root.whisperGenerator && root.whisperGenerator.isGenerating)
                ? qsTr("Генерация текста... (%1%)").arg(Math.round(root.whisperGenerator.progress * 100))
                : qsTr("Сгенерировать текст (Whisper)")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/auto_awesome.svg"
            visible: !!root.whisperGenerator
            enabled: root.player && root.player.hasTrack && (!root.whisperGenerator || !root.whisperGenerator.isGenerating)
            onTriggered: {
                if (root.whisperGenerator && root.player && root.player.hasTrack) {
                    smartWhisperDialog.open();
                }
            }
        }

        MenuItem {
            text: qsTr("Сохранить текст в теги аудиофайла")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/save.svg"
            enabled: !!(root.lyricsManager && root.lyricsManager.hasLyrics)
            onTriggered: {
                if (root.lyricsManager) {
                    root.lyricsManager.saveLyricsToTrackTags();
                }
            }
        }

        MenuItem {
            text: root.floatingLyricsActive ? qsTr("Плавающий текст на рабочем столе: ВКЛ") : qsTr("Плавающий текст на рабочем столе: ВЫКЛ")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/lyrics.svg"
            onTriggered: root.toggleFloatingLyricsRequested()
        }

        MenuItem {
            text: qsTr("Убрать статус инструментала и найти текст")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/search.svg"
            visible: !!(root.lyricsManager && root.lyricsManager.isInstrumental)
            onTriggered: {
                if (root.lyricsManager) {
                    root.lyricsManager.unmarkInstrumentalAndSearch();
                    root.showToast(qsTr("Статус инструментала снят, выполняется поиск текста..."));
                }
            }
        }

        MenuItem {
            text: qsTr("Пометить как инструментальный трек")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/music_note.svg"
            visible: !!(root.lyricsManager && !root.lyricsManager.isInstrumental)
            onTriggered: {
                if (root.lyricsManager) {
                    root.lyricsManager.setInstrumental(true);
                    root.showToast(qsTr("Трек помечен как инструментальный"));
                }
            }
        }

        MenuSeparator {}

        // 3. Звук и эффекты
        MenuItem {
            text: qsTr("Эквалайзер")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/equalizer.svg"
            onTriggered: root.openEqualizerRequested()
        }

        MenuItem {
            text: qsTr("Скорость воспроизведения: %1×").arg(Number(root.player ? root.player.playbackRate : 1.0).toFixed(2))
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/play_arrow.svg"
            onTriggered: {
                if (root.player) {
                    root.player.cyclePlaybackRate();
                    root.showToast(qsTr("Скорость воспроизведения: %1×").arg(Number(root.player.playbackRate).toFixed(2)));
                }
            }
        }

        MenuSeparator {}

        // 4. Файл и оформление винила
        MenuItem {
            text: qsTr("Свойства аудиофайла...")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/info.svg"
            onTriggered: root.openTrackPropertiesRequested()
        }

        MenuItem {
            text: qsTr("Редактировать теги...")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/edit.svg"
            onTriggered: {
                if (trackActionsMenu.filePath) {
                    root.openTagEditorRequested(trackActionsMenu.filePath);
                }
            }
        }

        MenuItem {
            text: qsTr("Открыть в Проводнике")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/folder_open.svg"
            onTriggered: {
                if (root.player && trackActionsMenu.filePath) {
                    root.player.showInExplorer(trackActionsMenu.filePath);
                }
            }
        }

        MenuItem {
            text: qsTr("Экспорт карточки «Сейчас играет» (PNG)")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/image.svg"
            visible: !!(root.player && root.player.hasTrack)
            onTriggered: {
                if (!root.player || !root.player.hasTrack) return;
                var base = (root.player.artist ? (root.player.artist + " - ") : "") + (root.player.trackTitle || "NowPlaying");
                nowPlayingExportDialog.currentFile = root.player.makeExportPngUrl(base);
                nowPlayingExportDialog.open();
            }
        }

        MenuItem {
            text: qsTr("Выбрать скан винила из файла...")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/image.svg"
            onTriggered: nowPlayingVinylDialog.open()
        }

        MenuItem {
            text: qsTr("Найти скан винила онлайн (MusicBrainz)")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/search.svg"
            onTriggered: {
                if (root.player) {
                    root.player.searchVinylArt();
                    root.showToast(qsTr("Поиск скана винила в базах данных..."));
                }
            }
        }

        MenuItem {
            text: qsTr("Сбросить скан винила")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/delete.svg"
            visible: !!(root.player && root.player.hasVinylLabel)
            onTriggered: {
                if (root.player) {
                    root.player.resetVinylArt();
                    root.showToast(qsTr("Скан винила сброшен"));
                }
            }
        }
    }

    // ================== ОСНОВНОЙ КОНТЕНТ ==================
    ColumnLayout {
        id: contentColumn
        anchors.fill: parent
        anchors.margins: 24
        spacing: 12
        opacity: Math.max(0.0, Math.min(1.0, (root.transitionProgress - 0.12) / 0.88))
        transform: Translate {
            id: contentTranslate
            y: (1.0 - root.transitionProgress) * 16
        }

        // 1. ВЕРХНЯЯ ПАНЕЛЬ (HEADER)
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 48

            // Кнопка сворачивания вниз (chevron down / arrow back)
            IconButton {
                id: collapseBtn
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                iconName: "arrow_back"
                variant: "glass"
                glassBackdrop: npBackdrop
                glassLive: Theme.ambientMotion && root.transitionProgress >= 0.99
                tooltipText: qsTr("Свернуть (Esc / Ctrl+L)")
                Accessible.name: qsTr("Свернуть экран Сейчас играет")
                onClicked: root.closeRequested()
            }

            // Заголовок в центре
            Text {
                anchors.centerIn: parent
                text: qsTr("Сейчас играет")
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.fontHeader
                font.bold: true
                color: Theme.textPrimary
            }

            // Правые действия: кнопки сохранения текста в теги, сдвига синхронизации и «...» (действие с треком)
            RowLayout {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: 40
                spacing: 8


                // Кнопка сохранения текста в теги аудиофайла (ID3 / FLAC / MP4)
                IconButton {
                    id: headerSaveLyricsBtn
                    iconName: "save"
                    variant: "glass"
                    glassBackdrop: npBackdrop
                    glassLive: Theme.ambientMotion && root.transitionProgress >= 0.99
                    visible: root.showLyrics && !!(root.lyricsManager && root.lyricsManager.hasLyrics)
                    tooltipText: qsTr("Сохранить текст в теги аудиофайла")
                    onClicked: {
                        if (root.lyricsManager) {
                            root.lyricsManager.saveLyricsToTrackTags();
                            if (root.lyricsManager.saveNotification) {
                                root.showToast(root.lyricsManager.saveNotification);
                            }
                        }
                    }
                }

                // Кнопка генерации караоке-текста из аудио (Whisper)
                IconButton {
                    id: headerWhisperBtn
                    iconName: "auto_awesome"
                    variant: (root.whisperGenerator && root.whisperGenerator.isGenerating) ? "filled" : "glass"
                    glassBackdrop: npBackdrop
                    glassLive: Theme.ambientMotion && root.transitionProgress >= 0.99
                    visible: !!root.whisperGenerator
                    tooltipText: (root.whisperGenerator && root.whisperGenerator.isGenerating)
                        ? qsTr("Генерация текста... (%1%)").arg(Math.round(root.whisperGenerator.progress * 100))
                        : qsTr("Сгенерировать караоке-текст из аудио (Whisper)")
                    enabled: root.player && root.player.hasTrack && (!root.whisperGenerator || !root.whisperGenerator.isGenerating)
                    onClicked: {
                        if (root.whisperGenerator && root.player && root.player.hasTrack) {
                            smartWhisperDialog.open();
                        }
                    }
                }

                // Кнопка точной подстройки синхронизации караоке (Liquid Glass Popover)
                IconButton {
                    id: headerSyncTuneBtn
                    iconName: "tune"
                    variant: headerOffsetPopup.opened ? "filled" : ((root.lyricsManager && root.lyricsManager.offsetMs !== 0) ? "filled" : "glass")
                    glassBackdrop: npBackdrop
                    glassLive: Theme.ambientMotion && root.transitionProgress >= 0.99
                    visible: root.showLyrics && !!(root.lyricsManager && root.lyricsManager.isSynced)
                    tooltipText: qsTr("Сдвиг синхронизации караоке")
                    onClicked: {
                        if (headerOffsetPopup.opened) headerOffsetPopup.close();
                        else headerOffsetPopup.open();
                    }

                    Popup {
                        id: headerOffsetPopup
                        y: parent.height + 8
                        x: -width + parent.width
                        padding: 0
                        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                        background: Item {}

                        contentItem: LyricsOffsetBar {
                            lyricsManager: root.lyricsManager
                        }
                    }
                }

                // Кнопка «...» в правом верхнем углу (доступна во всех режимах)
                // Liquid Glass капсула «Инструментальный трек» (общий GlassPanel)
                GlassPanel {
                    id: headerInstBadge
                    backdrop: npBackdrop
                    visible: root.showLyrics && !!(root.lyricsManager && root.lyricsManager.isInstrumental)
                    height: 30
                    cornerRadius: height / 2
                    elevationShadow: false
                    refraction: false
                    implicitWidth: headerInstBadgeRow.implicitWidth + 24
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredHeight: 30

                    RowLayout {
                        id: headerInstBadgeRow
                        anchors.centerIn: parent
                        spacing: 7

                        Icon {
                            name: "equalizer"
                            size: 14
                            color: Theme.accent
                            Layout.alignment: Qt.AlignVCenter
                        }

                        Text {
                            text: qsTr("ИНСТРУМЕНТАЛЬНЫЙ ТРЕК")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 10
                            font.bold: true
                            font.letterSpacing: 0.9
                            color: Theme.textPrimary
                            verticalAlignment: Text.AlignVCenter
                            Layout.alignment: Qt.AlignVCenter
                        }
                    }

                    MouseArea {
                        id: headerInstBadgeMouse
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        hoverEnabled: true
                        onClicked: {
                            if (root.lyricsManager) {
                                root.lyricsManager.unmarkInstrumentalAndSearch();
                                root.showToast(qsTr("Статус инструментала снят, выполняется поиск текста..."));
                            }
                        }
                    }

                    ExpressiveToolTip {
                        visible: headerInstBadgeMouse.containsMouse
                        text: qsTr("Нажмите, чтобы убрать статус инструментала и найти текст")
                    }
                }

                IconButton {
                    id: headerMoreBtn
                    iconName: "more_horiz"
                    variant: "glass"
                    glassBackdrop: npBackdrop
                    glassLive: Theme.ambientMotion && root.transitionProgress >= 0.99
                    tooltipText: qsTr("Действия с треком")
                    onClicked: {
                        root.openActionsMenu(headerMoreBtn);
                    }
                }
            }
        }

        // 2. ЦЕНТРАЛЬНАЯ ОБЛАСТЬ (ОБЛОЖКА ИЛИ ТЕКСТЫ)
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 160
            clip: true

            // ПОСТОЯННЫЙ СПЛИТ-РЕЖИМ (СЛЕВА ОБЛОЖКА И ИНФО, СПРАВА ВИНИЛ ИЛИ КАРАОКЕ)
            // На широких экранах центрируем контейнер и ограничиваем ширину, чтобы сохранять пропорции
            Item {
                id: splitContainer
                readonly property real sideMargin: (root.width >= 720) ? 36 : 16
                readonly property real availWidth: Math.max(320, parent.width - sideMargin * 2)
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(availWidth, Math.max(960, Math.round(root.height * 1.65)), 1520)

                // ЛЕВАЯ КОЛОНКА (ОБЛОЖКА, НАЗВАНИЕ, АВТОР, ФОРМАТ, БЫСТРЫЕ КНОПКИ)
                Item {
                    id: splitLeftColumn
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Math.min(640, Math.max(300, Math.round(parent.width * 0.44)))
                    clip: true
                    visible: root.width >= 680

                    ColumnLayout {
                        anchors.centerIn: parent
                        width: parent.width
                        spacing: Math.min(12, Math.max(6, Math.round(parent.height * 0.016)))

                    // Обложка с мягкой тенью и анимацией дыхания
                    Item {
                        id: npCoverContainer
                        Layout.alignment: Qt.AlignHCenter
                        readonly property real maxCoverByHeight: Math.max(120, splitLeftColumn.height - 172)
                        readonly property real maxCoverByWidth: Math.max(120, splitLeftColumn.width - 24)
                        readonly property real coverSize: Math.min(580, Math.min(maxCoverByHeight, maxCoverByWidth))
                        readonly property real coverRadius: Math.min(32, Math.max(20, Math.round(coverSize * 0.08)))
                        width: coverSize
                        height: coverSize
                        implicitWidth: coverSize
                        implicitHeight: coverSize
                        Layout.preferredWidth: coverSize
                        Layout.preferredHeight: coverSize
                        opacity: root.transitionProgress >= 0.99 ? 1.0 : 0.0
                        onWidthChanged: root.updateTargetCoverRect()
                        onHeightChanged: root.updateTargetCoverRect()
                        onXChanged: root.updateTargetCoverRect()
                        onYChanged: root.updateTargetCoverRect()

                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 8
                            radius: npCoverContainer.coverRadius
                            color: Qt.rgba(0, 0, 0, 0.40)
                            z: 1
                        }

                        scale: (root.player && root.player.isPlaying) ? root.coverBreathScale : 1.0
                        Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }

                        Rectangle {
                            anchors.fill: parent
                            radius: npCoverContainer.coverRadius
                            color: Theme.surfaceContainerHighest
                            clip: true
                            z: 2

                            RoundedImage {
                                anchors.fill: parent
                                radius: npCoverContainer.coverRadius
                                source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
                                sourceSize: Qt.size(960, 960)
                                fillMode: Image.PreserveAspectCrop
                                smooth: true
                                mipmap: true
                                visible: !!(root.player && (root.player.hasCover || (root.player.coverArtUrl && root.player.coverArtUrl.length > 0)))
                            }

                            Icon {
                                anchors.centerIn: parent
                                name: "music_note"
                                size: Math.round(npCoverContainer.coverSize * 0.28)
                                color: Theme.textTertiary
                                visible: !root.player || (!root.player.hasCover && (!root.player.coverArtUrl || root.player.coverArtUrl.length === 0))
                            }
                        }
                    }

                    // Название трека, Исполнитель и Альбом
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 6

                        Text {
                            text: (root.player && root.player.hasTrack) ? root.player.trackTitle : qsTr("Нет активного трека")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 22
                            font.bold: true
                            color: Theme.textPrimary
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        // Аккуратная центрированная строка с исполнителем и альбомом
                        Row {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 6

                            // Кнопка перехода к исполнителю
                            Rectangle {
                                id: npArtistButton
                                implicitHeight: 28
                                implicitWidth: npArtistText.implicitWidth + 14
                                radius: Theme.radiusPill
                                color: npArtistMouse.containsMouse ? Theme.alpha(Theme.surfaceContainerHighest, 0.65) : "transparent"
                                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                Text {
                                    id: npArtistText
                                    anchors.centerIn: parent
                                    text: (root.player && root.player.hasTrack) ? (root.player.artist || qsTr("Неизвестный исполнитель")) : ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 15
                                    font.weight: Font.Medium
                                    color: npArtistMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary
                                    elide: Text.ElideRight
                                    width: Math.min(implicitWidth, npAlbumButton.visible ? Math.max(100, Math.floor((splitLeftColumn.width - 64) * 0.45)) : splitLeftColumn.width - 48)
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                }

                                MouseArea {
                                    id: npArtistMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!root.player || !root.player.hasTrack) return;
                                        var arts = root.splitArtists(root.player.artist || "");
                                        if (arts.length > 1) {
                                            root.openArtistSelectMenu(npArtistButton, arts);
                                        } else {
                                            var target = (arts.length === 1) ? arts[0] : (root.player.artist || "");
                                            root.openArtistRequested(target);
                                        }
                                    }
                                }

                                ExpressiveToolTip {
                                    visible: npArtistMouse.containsMouse && npArtistText.text !== ""
                                    text: {
                                        var arts = root.splitArtists(root.player ? (root.player.artist || "") : "");
                                        if (arts.length > 1) {
                                            return qsTr("Выбрать исполнителя (%1)").arg(arts.join(", "));
                                        }
                                        return qsTr("Перейти к исполнителю «%1»").arg(root.player ? (root.player.artist || "") : "");
                                    }
                                }
                            }

                            // Разделитель-точка
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "•"
                                font.pixelSize: 14
                                color: Theme.textTertiary
                                visible: npAlbumButton.visible
                            }

                            // Кнопка перехода к альбому
                            Rectangle {
                                id: npAlbumButton
                                visible: !!(root.player && root.player.hasTrack && root.player.album && root.player.album.trim() !== "")
                                implicitHeight: 28
                                implicitWidth: albumInnerRow.implicitWidth + 14
                                radius: Theme.radiusPill
                                color: npAlbumMouse.containsMouse ? Theme.alpha(Theme.surfaceContainerHighest, 0.65) : "transparent"
                                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                Row {
                                    id: albumInnerRow
                                    anchors.centerIn: parent
                                    spacing: 5

                                    Icon {
                                        name: "album"
                                        size: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: npAlbumMouse.containsMouse ? Theme.primary : Theme.textSecondary
                                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                    }

                                    Text {
                                        id: npAlbumText
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: (root.player && root.player.hasTrack) ? (root.player.album || "") : ""
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 15
                                        font.weight: Font.Medium
                                        color: npAlbumMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary
                                        elide: Text.ElideRight
                                        width: Math.min(implicitWidth, Math.max(100, Math.floor((splitLeftColumn.width - 64) * 0.50)))
                                        horizontalAlignment: Text.AlignLeft
                                        verticalAlignment: Text.AlignVCenter
                                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                                    }
                                }

                                MouseArea {
                                    id: npAlbumMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (root.player && root.player.hasTrack) {
                                            root.openAlbumRequested(root.player.album || "");
                                        }
                                    }
                                }

                                ExpressiveToolTip {
                                    visible: npAlbumMouse.containsMouse && npAlbumText.text !== ""
                                    text: qsTr("Перейти к альбому «%1»").arg(root.player ? (root.player.album || "") : "")
                                }
                            }
                        }
                    }

                    // Чип аудио-формата (открывает подробный «Путь сигнала / Signal Path»)
                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        FormatChip {
                            player: root.player
                            spatialManager: root.spatialManager
                            formatText: (root.player && root.player.currentFormatInfo) ? root.player.currentFormatInfo : ""
                            onClicked: signalPathDialog.open()
                        }
                    }

                    // Стерео Peak-Meter (L/R) с пик-холдом и True-Peak (dBTP)
                    StereoPeakMeter {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 4
                        Layout.preferredWidth: 220
                        Layout.preferredHeight: 28
                        implicitWidth: 220
                        implicitHeight: 28
                        visible: !!(root.player && root.player.hasTrack)
                        player: root.player
                        opacity: (root.player && root.player.isPlaying) ? 0.95 : 0.45
                        Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }
                    }

                }

                    }

                // ПРАВАЯ КОЛОНКА (КАРАОКЕ / ТЕКСТ ПЕСНИ)
                Item {
                    id: splitRightColumn
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    anchors.left: splitLeftColumn.visible ? splitLeftColumn.right : parent.left
                    anchors.leftMargin: splitLeftColumn.visible ? 32 : 0



                // Загрузка текстов
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 12
                    visible: !!(root.lyricsManager && root.lyricsManager.isLoading)

                    BusyIndicator {
                        Layout.alignment: Qt.AlignHCenter
                        running: !!(root.lyricsManager && root.lyricsManager.isLoading)
                    }
                    Text {
                        text: qsTr("Поиск текста песни...")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        color: Theme.textSecondary
                        Layout.alignment: Qt.AlignHCenter
                    }
                }


                // Виниловый визуализатор (всегда справа при отсутствии текста, для инструменталов или когда текст скрыт)
                InstrumentalVisualizer {
                    anchors.fill: parent
                    visible: !root.showLyrics || !root.lyricsManager || (!root.lyricsManager.isLoading && !root.lyricsManager.hasLyrics) || (root.lyricsManager && root.lyricsManager.isInstrumental)
                    player: root.player
                    lyricsManager: root.lyricsManager
                    whisperGenerator: root.whisperGenerator
                    vinylArtManager: root.vinylArtManager
                    active: root.isOpen && visible
                    onSelectSourceRequested: lyricsSourceDialog.open()
                    onShowToastRequested: (msg) => root.showToast(msg)
                    onRetrySearchRequested: {
                        if (root.lyricsManager) {
                            root.lyricsManager.setInstrumental(false);
                        }
                    }
                }
                // Нижняя панель источника и перевода (Скриншот 1 и Скриншот 5)
                Item {
                    id: npLyricsBottomBar
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 8
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 48
                    z: 35
                    visible: root.showLyrics && !!(root.lyricsManager && !root.lyricsManager.isLoading && root.lyricsManager.hasLyrics && !root.lyricsManager.isInstrumental)



                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Math.max(16, Math.round((parent.width - Math.min(parent.width - 48, 760)) / 2))
                        anchors.rightMargin: anchors.leftMargin
                        spacing: 12

                        // Кнопка выбора источника текстов (глобус)
                        IconButton {
                            iconName: "public"
                            variant: "tonal"
                            glassBackdrop: npBackdrop
                            implicitWidth: 38
                            implicitHeight: 38
                            tooltipText: qsTr("Выбрать источник текста песни")
                            onClicked: lyricsSourceDialog.open()
                        }

                        Item { Layout.fillWidth: true }

                        ColumnLayout {
                            spacing: 1
                            Layout.alignment: Qt.AlignHCenter

                            // Ссылка-название источника текстов
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: qsTr("Текст песни: %1").arg(root.lyricsManager ? (root.lyricsManager.sourceName || "LRCLIB") : "LRCLIB")
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                font.underline: sourceMouseArea.containsMouse
                                color: sourceMouseArea.containsMouse ? Theme.primary : Theme.textSecondary

                                MouseArea {
                                    id: sourceMouseArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: lyricsSourceDialog.open()
                }
            }

                            // Индикатор перевода (как на Скриншоте 5)
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                visible: !!(root.lyricsManager && root.lyricsManager.isTranslated)
                                text: qsTr("Переведено на Русский")
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: "#FFFFFF"
                            }

                            // Статус выбора/сохранения текста (например, если в выбранной базе нет текста)
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.maximumWidth: 320
                                visible: !!(root.lyricsManager && root.lyricsManager.saveNotification && root.lyricsManager.saveNotification.length > 0)
                                text: root.lyricsManager ? root.lyricsManager.saveNotification : ""
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                elide: Text.ElideRight
                                color: (root.lyricsManager && root.lyricsManager.saveNotificationIsError) ? "#FF8A80" : Theme.primary
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Кнопка включения перевода на русский 文A
                        IconButton {
                            iconName: "translate"
                            variant: (root.lyricsManager && root.lyricsManager.isTranslated) ? "filled" : "tonal"
                            glassBackdrop: npBackdrop
                            implicitWidth: 38
                            implicitHeight: 38
                            tooltipText: qsTr("Перевести текст на русский язык")
                            onClicked: {
                                if (root.lyricsManager) {
                                    root.lyricsManager.toggleTranslation();
                                }
                            }
                        }
                    }
                }

                // Маска плавного затухания текста сверху и снизу (включается только вместе с эффектом списка)
                Rectangle {
                    id: npLyricsFadeMask
                    anchors.fill: npLyricsListView
                    visible: false
                    layer.enabled: npLyricsListView.layer.enabled
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.07; color: "transparent" }
                        GradientStop { position: 0.25; color: "#FFFFFFFF" }
                        GradientStop { position: 0.70; color: "#FFFFFFFF" }
                        GradientStop { position: 0.92; color: "transparent" }
                        GradientStop { position: 1.0; color: "transparent" }
                    }
                }

                // Синхронизированный караоке-текст (LRC)
                ListView {
                    id: npLyricsListView
                    anchors.fill: parent
                    anchors.bottomMargin: 68
                    // Симметричный адаптивный контейнер с достаточным запасом для исключения обрезания
                    readonly property real maxContentWidth: Math.min(parent.width - 48, 760)
                    anchors.leftMargin: Math.max(16, Math.round((parent.width - maxContentWidth) / 2))
                    anchors.rightMargin: anchors.leftMargin
                    visible: root.showLyrics && !!(root.lyricsManager && !root.lyricsManager.isLoading && root.lyricsManager.hasLyrics && root.lyricsManager.isSynced && !root.lyricsManager.isInstrumental)
                    clip: true
                    layer.enabled: visible && width > 0 && height > 0 && root.transitionProgress >= 0.98
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: npLyricsFadeMask
                        // В Qt 6 MultiEffect без maskSpreadAtMin: 1.0 альфа-маска работает как жёсткий бинарный обрез (0 или 1)
                        maskThresholdMin: 0.0
                        maskSpreadAtMin: 1.0
                    }
                    model: root.lyricsManager ? root.lyricsManager.lines : []
                    spacing: (root.lyricsManager && root.lyricsManager.isTranslated) ? 36 : 22
                    boundsBehavior: Flickable.StopAtBounds

                    // Отключаем StrictlyEnforceRange, чтобы ListView не замирал на строках разной высоты;
                    // плавная прокрутка вверх и свободный ручной скролл с авто-возвратом через 3.5 сек.
                    highlightRangeMode: ListView.NoHighlightRange
                    highlight: Item { visible: false }
                    currentIndex: root.lyricsManager ? root.lyricsManager.currentLineIndex : -1

                    property bool userScrolling: false
                    property bool programmaticScroll: false
                    // Режим «жёсткой привязки»: пока вёрстка делегатов не устоялась (новый трек / показ списка),
                    // позиция выставляется мгновенно, без анимации из старого положения (иначе текст «ползёт» с конца вверх)
                    property bool snapMode: false

                    function beginSnap() {
                        snapMode = true;
                        npSnapSettle.restart();
                    }

                    NumberAnimation {
                        id: npLyricsScrollAnim
                        target: npLyricsListView
                        property: "contentY"
                        duration: Theme.duration(440)
                        easing.type: Easing.OutCubic
                    }

                    Timer {
                        id: npSnapSettle
                        interval: 260
                        repeat: false
                        onTriggered: {
                            npLyricsListView.snapMode = false;
                            if (npLyricsListView.visible && !npLyricsListView.userScrolling) {
                                npLyricsListView.scrollToActiveLine(false);
                            }
                        }
                    }

                    Timer {
                        id: npUserScrollCooldown
                        interval: 3500
                        repeat: false
                        onTriggered: {
                            npLyricsListView.userScrolling = false;
                            npLyricsListView.scrollToActiveLine(true);
                        }
                    }

                    // MouseArea с acceptedButtons: Qt.NoButton и wheel.accepted = false не блокирует
                    // нативный скролл ListView и клики по строкам, но мгновенно прерывает автоскролл при прокрутке колесом
                    MouseArea {
                        anchors.fill: parent
                        z: 5
                        acceptedButtons: Qt.NoButton
                        onWheel: (wheel) => {
                            wheel.accepted = false;
                            npLyricsScrollAnim.stop();
                            npLyricsListView.userScrolling = true;
                            npUserScrollCooldown.restart();
                        }
                    }

                    onContentYChanged: {
                        // Пользовательской прокруткой считаем только реальный жест (перетаскивание, инерция, ползунок).
                        // Раньше любое изменение contentY (пересчёт вёрстки, смена модели) ошибочно блокировало автоскролл на 3.5 с.
                        if (!visible || npLyricsScrollAnim.running || programmaticScroll) return;
                        if (!(dragging || flicking || npLyricsScrollBar.pressed)) return;
                        userScrolling = true;
                        npUserScrollCooldown.restart();
                    }

                    onMovementStarted: {
                        if (programmaticScroll) return;
                        npLyricsScrollAnim.stop();
                        userScrolling = true;
                        npUserScrollCooldown.restart();
                    }

                    function scrollToActiveLine(animate) {
                        if (!visible || !root.lyricsManager || count <= 0 || height <= 0) return;
                        if (snapMode) animate = false;
                        const idx = root.lyricsManager.currentLineIndex;
                        const anchorY = Math.round(height * 0.38);
                        const minY = originY;
                        const maxY = originY + Math.max(0, contentHeight - height);

                        // При старте трека (до первой отметки времени idx === -1) ставим 1-ю строку в центр
                        if (idx < 0 || count <= idx) {
                            const startTargetY = Math.max(minY, Math.min(maxY, -anchorY));
                            if (Math.abs(contentY - startTargetY) < 2) return;
                            programmaticScroll = true;
                            npLyricsScrollAnim.stop();
                            contentY = startTargetY;
                            programmaticScroll = false;
                            return;
                        }

                        if (!currentItem || Math.abs(currentItem.y - (contentY + anchorY)) > height * 1.4) {
                            programmaticScroll = true;
                            npLyricsScrollAnim.stop();
                            positionViewAtIndex(idx, ListView.Center);
                            programmaticScroll = false;
                            if (animate) {
                                Qt.callLater(function() { npLyricsListView.scrollToActiveLine(true); });
                                return;
                            }
                        }
                        if (!currentItem) return;
                        const targetY = Math.max(minY, Math.min(maxY, currentItem.y - anchorY));
                        if (Math.abs(contentY - targetY) < 4) return;
                        if (animate) {
                            npLyricsScrollAnim.stop();
                            npLyricsScrollAnim.from = contentY;
                            npLyricsScrollAnim.to = targetY;
                            npLyricsScrollAnim.restart();
                        } else {
                            programmaticScroll = true;
                            npLyricsScrollAnim.stop();
                            contentY = targetY;
                            programmaticScroll = false;
                        }
                    }

                    ScrollBar.vertical: ScrollBar { id: npLyricsScrollBar; active: npLyricsListView.moving || hovered }

                    // header и footer чуть больше anchorY (38%), чтобы даже самая первая и последняя строки стояли ровно по центру
                    header: Item {
                        width: npLyricsListView.width
                        height: Math.max(40, Math.round(npLyricsListView.height * 0.42))
                    }
                    footer: Item {
                        width: npLyricsListView.width
                        height: Math.max(40, Math.round(npLyricsListView.height * 0.50))
                    }

                    onVisibleChanged: if (visible) { beginSnap(); Qt.callLater(function() { scrollToActiveLine(false); }); }
                    onCountChanged: if (visible) { beginSnap(); Qt.callLater(function() { scrollToActiveLine(false); }); }
                    // Новая модель строк (смена трека) — сразу сбрасываем автоскролл и позицию, не дожидаясь lyricsChanged
                    onModelChanged: {
                        npUserScrollCooldown.stop();
                        npLyricsScrollAnim.stop();
                        userScrolling = false;
                        beginSnap();
                        if (visible) Qt.callLater(function() { scrollToActiveLine(false); });
                    }
                    // Пока вёрстка нового трека не устоялась (snapMode), пересчитываем привязку мгновенно;
                    // во время обычного проигрывания НЕ прерываем плавную анимацию npLyricsScrollAnim!
                    onContentHeightChanged: if (visible && snapMode && !userScrolling) Qt.callLater(function() { scrollToActiveLine(false); })
                    onOriginYChanged: if (visible && snapMode && !userScrolling) Qt.callLater(function() { scrollToActiveLine(false); })
                    onWidthChanged: if (visible && !userScrolling) Qt.callLater(function() { scrollToActiveLine(false); })
                    onHeightChanged: if (visible && !userScrolling) Qt.callLater(function() { scrollToActiveLine(false); })

                    Connections {
                        target: root.lyricsManager
                        function onLyricsChanged() {
                            npUserScrollCooldown.stop();
                            npLyricsScrollAnim.stop();
                            npLyricsListView.userScrolling = false;
                            npLyricsListView.beginSnap();
                            Qt.callLater(function() { npLyricsListView.scrollToActiveLine(false); });
                        }
                        function onTranslationChanged() {
                            Qt.callLater(function() {
                                if (!npLyricsListView.userScrolling) npLyricsListView.scrollToActiveLine(true);
                            });
                        }
                        function onCurrentLineIndexChanged() {
                            if (!npLyricsListView.userScrolling) {
                                Qt.callLater(function() { npLyricsListView.scrollToActiveLine(true); });
                            }
                        }
                    }

                    delegate: Item {
                        id: lyricLineDelegate
                        width: npLyricsListView.width
                        readonly property var parsedLine: root.splitParentheticalLyrics(modelData ? modelData.text : "")
                        readonly property string mainText: parsedLine.main
                        readonly property string adlibText: parsedLine.adlib
                        readonly property bool hasMainText: !isInstrumentalLine && mainText.length > 0
                        readonly property bool hasAdlib: !isInstrumentalLine && adlibText.length > 0

                        readonly property bool hasTranslation: !!(root.lyricsManager && root.lyricsManager.isTranslated && modelData && modelData.translation)
                        readonly property var parsedTransLine: root.splitParentheticalLyrics(hasTranslation ? modelData.translation : "")
                        readonly property string transMainText: parsedTransLine.main
                        readonly property string transAdlibText: parsedTransLine.adlib
                        readonly property bool hasTransMain: hasTranslation && transMainText.length > 0
                        readonly property bool hasTransAdlib: hasTranslation && transAdlibText.length > 0

                        readonly property real mainTextHeight: hasMainText
                            ? (isCurrent ? npKaraokeWordLine.implicitHeight : lyricLineTextBase.implicitHeight)
                            : 0
                        readonly property real adlibTextHeight: hasAdlib
                            ? ((isCurrent ? npAdlibKaraokeLine.implicitHeight : lyricLineAdlibBase.implicitHeight) + (hasMainText ? 4 : 0))
                            : 0

                        readonly property real transMainHeight: hasTransMain
                            ? ((isCurrent ? lyricLineTransKaraoke.implicitHeight : lyricLineTransBase.implicitHeight) + 8)
                            : 0
                        readonly property real transAdlibHeight: hasTransAdlib
                            ? ((isCurrent ? npTransAdlibKaraokeLine.implicitHeight : lyricLineTransAdlibBase.implicitHeight) + (hasTransMain ? 4 : 8))
                            : 0

                        height: isInstrumentalLine ? 48 : (mainTextHeight + adlibTextHeight + transMainHeight + transAdlibHeight + 20)

                        readonly property bool isInstrumentalLine: !!modelData.isInstrumental
                            || (typeof modelData.text === "string" && (
                                modelData.text.trim() === "" ||
                                modelData.text.trim() === "..." ||
                                modelData.text.trim() === "…" ||
                                modelData.text.trim() === ". . ." ||
                                modelData.text.trim() === "♪ ♪ ♪" ||
                                modelData.text.trim() === "//" ||
                                /^\s*(\.{2,}|…|[\s\.\u2026♪♫♩♬]+)\s*$/.test(modelData.text)
                            ))
                        readonly property bool isCurrent: index === (root.lyricsManager ? root.lyricsManager.currentLineIndex : -1)
                        readonly property int lineDist: Math.abs(index - (root.lyricsManager ? root.lyricsManager.currentLineIndex : 0))
                        readonly property bool isHovered: lineMouse.containsMouse

                        readonly property real lineStartTime: (modelData && modelData.time !== undefined) ? modelData.time : 0
                        readonly property real nextLineStartTime: {
                            if (!root.lyricsManager || !root.lyricsManager.lines) return lineStartTime + 4000;
                            if (index + 1 < root.lyricsManager.lines.length && root.lyricsManager.lines[index + 1].time !== undefined) {
                                return root.lyricsManager.lines[index + 1].time;
            }
                            return lineStartTime + 4000;
                        }
                        // Если в строке есть пословные метки (караоке), используем время окончания последнего слова,
                        // чтобы подсветка не продолжалась во время паузы перед следующей строкой
                        readonly property real singingEndTime: {
                            if (modelData && modelData.words && modelData.words.length > 0) {
                                var lastW = modelData.words[modelData.words.length - 1];
                                if (lastW && lastW.endTime && lastW.endTime > lineStartTime) {
                                    return lastW.endTime;
                }
            }
                            return nextLineStartTime;
                        }
                        readonly property real lineDuration: Math.max(800, singingEndTime - lineStartTime)

                        readonly property var effectiveMainWords: {
                            if (!isCurrent || !hasMainText) return [];
                            if (modelData && modelData.words && modelData.words.length > 0) {
                                return root.splitTimedWordsForAdlib(modelData.words, mainText, adlibText).mainWords;
                            }
                            return root.makeSyntheticWords(mainText, lineStartTime, lineDuration);
                        }

                        readonly property var effectiveAdlibWords: {
                            if (!isCurrent || !hasAdlib) return [];
                            if (modelData && modelData.words && modelData.words.length > 0) {
                                return root.splitTimedWordsForAdlib(modelData.words, mainText, adlibText).adlibWords;
                            }
                            if (!hasMainText) {
                                return root.makeSyntheticWords(adlibText, lineStartTime, lineDuration);
                            }
                            // В обычном LRC без пословных меток запускаем бэк-вокал параллельно по его позиции в строке (или с середины),
                            // а не строго после окончания всей основной фразы
                            const startRatio = Math.min(0.55, parsedLine.adlibRatio !== undefined ? parsedLine.adlibRatio : 0.5);
                            const adlibStart = lineStartTime + Math.round(lineDuration * startRatio);
                            const adlibLen = Math.max(1, adlibText.replace(/\s+/g, "").length);
                            const mainLen = Math.max(1, mainText.replace(/\s+/g, "").length);
                            const rawDur = Math.round(lineDuration * Math.min(0.75, Math.max(0.30, adlibLen / (mainLen + adlibLen) + 0.15)));
                            const adlibDur = Math.max(350, Math.min(rawDur, (lineStartTime + lineDuration) - adlibStart));
                            return root.makeSyntheticWords(adlibText, adlibStart, adlibDur);
                        }

                        readonly property bool isAdlibSinging: isCurrent && hasAdlib && effectiveAdlibWords.length > 0
                            && (root.player ? (root.player.position + 70) >= effectiveAdlibWords[0].startTime : false)

                        readonly property bool isRightOnlyLine: hasAdlib && !hasMainText

                        readonly property var effectiveTransMainWords: {
                            if (!isCurrent || !hasTransMain) return [];
                            return root.makeSyntheticWords(transMainText, lineStartTime, lineDuration);
                        }

                        readonly property var effectiveTransAdlibWords: {
                            if (!isCurrent || !hasTransAdlib) return [];
                            if (!hasTransMain) {
                                return root.makeSyntheticWords(transAdlibText, lineStartTime, lineDuration);
                            }
                            const startRatio = Math.min(0.55, parsedTransLine.adlibRatio !== undefined ? parsedTransLine.adlibRatio : 0.5);
                            const adlibStart = (hasAdlib && effectiveAdlibWords.length > 0)
                                ? effectiveAdlibWords[0].startTime
                                : (lineStartTime + Math.round(lineDuration * startRatio));
                            const adlibLen = Math.max(1, transAdlibText.replace(/\s+/g, "").length);
                            const mainLen = Math.max(1, transMainText.replace(/\s+/g, "").length);
                            const rawDur = Math.round(lineDuration * Math.min(0.75, Math.max(0.30, adlibLen / (mainLen + adlibLen) + 0.15)));
                            const adlibDur = Math.max(350, Math.min(rawDur, (lineStartTime + lineDuration) - adlibStart));
                            return root.makeSyntheticWords(transAdlibText, adlibStart, adlibDur);
                        }

                        readonly property bool isTransAdlibSinging: isCurrent && hasTransAdlib && effectiveTransAdlibWords.length > 0
                            && (root.player ? (root.player.position + 70) >= effectiveTransAdlibWords[0].startTime : false)

                        // ВАЖНО: точка масштабирования строго слева, чтобы строка расширялась вправо и никогда не срезала начальную букву слева
                        transformOrigin: Item.Left
                        scale: isCurrent ? 1.05 : (isHovered ? 0.91 : (lineDist === 1 ? 0.86 : (lineDist === 2 ? 0.82 : 0.79)))
                        // Строки дальше 3-й от активной полностью растворяются (0.0), чтобы никогда не резались у верхнего/нижнего края
                        opacity: isCurrent ? 1.0 : (isHovered ? 0.90 : (lineDist === 1 ? 0.50 : (lineDist === 2 ? 0.28 : (lineDist === 3 ? 0.14 : 0.0))))

                        Behavior on scale { NumberAnimation { duration: Theme.duration(380); easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(380); easing.type: Easing.OutCubic } }

                        transform: Translate {
                            y: isCurrent ? -2 : 0
                            Behavior on y { NumberAnimation { duration: Theme.duration(380); easing.type: Easing.OutCubic } }
                        }

                        Item {
                            id: npLineContent
                            anchors.fill: parent

                            layer.enabled: root.transitionProgress >= 0.99 && !lyricLineDelegate.isCurrent && !lyricLineDelegate.isHovered && lyricLineDelegate.opacity > 0.01
                            layer.effect: MultiEffect {
                                blurEnabled: true
                                blurMax: 24
                                blur: lyricLineDelegate.lineDist === 1 ? 0.34 : (lyricLineDelegate.lineDist === 2 ? 0.65 : 1.0)
                                blurMultiplier: 1.4
                            }

                            // Пословное караоке для активной строки (с поддержкой переноса на 2+ строк)
                            KaraokeWordLine {
                                id: npKaraokeWordLine
                                visible: lyricLineDelegate.hasMainText && lyricLineDelegate.isCurrent
                                anchors.top: parent.top
                                anchors.topMargin: 10
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.right: parent.right
                                anchors.rightMargin: Math.round(parent.width * 0.08) + 24
                                words: lyricLineDelegate.effectiveMainWords
                                currentPosition: root.player ? root.player.position : 0
                                accentColor: "#FFFFFF"
                                primaryColor: "#FFFFFF"
                                dimColor: Qt.rgba(255, 255, 255, 0.56)
                                fontFamily: Theme.fontDisplay
                                pixelSize: 22
                                bold: true
                            }

                            // Статический текст для неактивных строк (одинаковый базовый размер шрифта исключает скачок высоты при смене строки)
                            Item {
                                id: lyricLineTextContainer
                                visible: lyricLineDelegate.hasMainText && !lyricLineDelegate.isCurrent
                                anchors.top: parent.top
                                anchors.topMargin: 10
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.right: parent.right
                                anchors.rightMargin: Math.round(parent.width * 0.08) + 24
                                height: lyricLineTextBase.implicitHeight
                                implicitHeight: lyricLineTextBase.implicitHeight

                                Text {
                                    id: lyricLineTextBase
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    width: parent.width
                                    text: lyricLineDelegate.mainText !== "" ? lyricLineDelegate.mainText : " "
                                    wrapMode: Text.WordWrap
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: 22
                                    font.bold: true
                                    color: Qt.rgba(255, 255, 255, 0.86)
                                }
                            }

                            // Бэк-вокал / текст в скобках справа (Apple Music style) с плавной анимацией появления и акцента
                            Item {
                                id: adlibAnchorBlock
                                visible: lyricLineDelegate.hasAdlib
                                anchors.top: lyricLineDelegate.hasMainText
                                    ? (lyricLineDelegate.isCurrent ? npKaraokeWordLine.bottom : lyricLineTextContainer.bottom)
                                    : parent.top
                                anchors.topMargin: lyricLineDelegate.hasMainText ? 4 : 10
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.right: parent.right
                                anchors.rightMargin: Math.round(parent.width * 0.08) + 24
                                height: lyricLineDelegate.isCurrent
                                    ? npAdlibKaraokeLine.implicitHeight
                                    : lyricLineAdlibBase.implicitHeight

                                transformOrigin: Item.Right
                                scale: lyricLineDelegate.isCurrent ? (lyricLineDelegate.isAdlibSinging ? 1.04 : 0.97) : 0.94
                                opacity: lyricLineDelegate.isCurrent ? (lyricLineDelegate.isAdlibSinging ? 0.95 : 0.68) : 0.60
                                Behavior on scale { NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic } }

                                transform: Translate {
                                    y: lyricLineDelegate.isAdlibSinging ? -1.5 : 0
                                    Behavior on y { NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic } }
                                }

                                KaraokeWordLine {
                                    id: npAdlibKaraokeLine
                                    visible: lyricLineDelegate.hasAdlib && lyricLineDelegate.isCurrent
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    alignment: Text.AlignRight
                                    words: lyricLineDelegate.effectiveAdlibWords
                                    currentPosition: root.player ? root.player.position : 0
                                    accentColor: "#FFFFFF"
                                    primaryColor: "#FFFFFF"
                                    dimColor: Qt.rgba(255, 255, 255, 0.48)
                                    fontFamily: Theme.fontDisplay
                                    pixelSize: 16
                                    bold: true
                                }

                                Text {
                                    id: lyricLineAdlibBase
                                    visible: lyricLineDelegate.hasAdlib && !lyricLineDelegate.isCurrent
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    horizontalAlignment: Text.AlignRight
                                    text: lyricLineDelegate.adlibText
                                    wrapMode: Text.WordWrap
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: 16
                                    font.bold: true
                                    color: Theme.alpha(Theme.textSecondary, 0.80)
                                }
                            }

                            // Караоке перевода для активной строки (с той же анимацией микро-подъёма и 2x чёткостью, как у оригинала)
                            KaraokeWordLine {
                                id: lyricLineTransKaraoke
                                visible: lyricLineDelegate.isCurrent && lyricLineDelegate.hasTransMain
                                anchors.top: lyricLineDelegate.hasAdlib ? adlibAnchorBlock.bottom : npKaraokeWordLine.bottom
                                anchors.topMargin: 8
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.right: parent.right
                                anchors.rightMargin: Math.round(parent.width * 0.08) + 24
                                alignment: lyricLineDelegate.isRightOnlyLine ? Text.AlignRight : Text.AlignLeft
                                words: lyricLineDelegate.effectiveTransMainWords
                                currentPosition: root.player ? root.player.position : 0
                                enableScale: true
                                accentColor: "#FFFFFF"
                                primaryColor: "#FFFFFF"
                                dimColor: Qt.rgba(255, 255, 255, 0.58)
                                fontFamily: Theme.fontFamily
                                pixelSize: 16
                                bold: true
                            }

                            // Статический перевод для неактивных строк
                            Item {
                                id: lyricLineTranslationContainer
                                visible: !lyricLineDelegate.isCurrent && lyricLineDelegate.hasTransMain
                                anchors.top: lyricLineDelegate.hasAdlib ? adlibAnchorBlock.bottom : lyricLineTextContainer.bottom
                                anchors.topMargin: 8
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.right: parent.right
                                anchors.rightMargin: Math.round(parent.width * 0.08) + 24
                                height: lyricLineTransBase.implicitHeight
                                implicitHeight: lyricLineTransBase.implicitHeight

                                Text {
                                    id: lyricLineTransBase
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    width: parent.width
                                    horizontalAlignment: lyricLineDelegate.isRightOnlyLine ? Text.AlignRight : Text.AlignLeft
                                    text: lyricLineDelegate.transMainText
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 16
                                    font.bold: false
                                    color: Qt.rgba(255, 255, 255, 0.58)
                                    wrapMode: Text.WordWrap
                                }
                            }

                            // Перевод текста в скобках справа (под правым блоком оригинала) с плавной анимацией
                            Item {
                                id: transAdlibBlock
                                visible: lyricLineDelegate.hasTransAdlib
                                anchors.top: lyricLineDelegate.hasTransMain
                                    ? (lyricLineDelegate.isCurrent ? lyricLineTransKaraoke.bottom : lyricLineTranslationContainer.bottom)
                                    : (lyricLineDelegate.hasAdlib ? adlibAnchorBlock.bottom : (lyricLineDelegate.isCurrent ? npKaraokeWordLine.bottom : lyricLineTextContainer.bottom))
                                anchors.topMargin: lyricLineDelegate.hasTransMain ? 4 : 8
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.right: parent.right
                                anchors.rightMargin: Math.round(parent.width * 0.08) + 24
                                height: lyricLineDelegate.isCurrent
                                    ? npTransAdlibKaraokeLine.implicitHeight
                                    : lyricLineTransAdlibBase.implicitHeight

                                transformOrigin: Item.Right
                                scale: lyricLineDelegate.isCurrent ? (lyricLineDelegate.isTransAdlibSinging ? 1.04 : 0.97) : 0.94
                                opacity: lyricLineDelegate.isCurrent ? (lyricLineDelegate.isTransAdlibSinging ? 0.95 : 0.68) : 0.60
                                Behavior on scale { NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic } }

                                transform: Translate {
                                    y: lyricLineDelegate.isTransAdlibSinging ? -1.5 : 0
                                    Behavior on y { NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic } }
                                }

                                KaraokeWordLine {
                                    id: npTransAdlibKaraokeLine
                                    visible: lyricLineDelegate.hasTransAdlib && lyricLineDelegate.isCurrent
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    alignment: Text.AlignRight
                                    words: lyricLineDelegate.effectiveTransAdlibWords
                                    currentPosition: root.player ? root.player.position : 0
                                    enableScale: true
                                    accentColor: "#FFFFFF"
                                    primaryColor: "#FFFFFF"
                                    dimColor: Qt.rgba(255, 255, 255, 0.50)
                                    fontFamily: Theme.fontFamily
                                    pixelSize: 14
                                    bold: true
                                }

                                Text {
                                    id: lyricLineTransAdlibBase
                                    visible: lyricLineDelegate.hasTransAdlib && !lyricLineDelegate.isCurrent
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    horizontalAlignment: Text.AlignRight
                                    text: lyricLineDelegate.transAdlibText
                                    wrapMode: Text.WordWrap
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 14
                                    font.bold: false
                                    color: Theme.alpha(Theme.textSecondary, 0.72)
                                }
                            }

                            // Индикатор инструментального проигрыша (прыгающие ноты волной в паузах песни)
                            InstrumentalBreakIndicator {
                                visible: lyricLineDelegate.isInstrumentalLine
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                active: lyricLineDelegate.isCurrent
                                playing: !!(root.player && root.player.isPlaying)
                                accentColor: "#FFFFFF"
            }
                        }

                        MouseArea {
                            id: lineMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (modelData.time !== undefined && root.player) {
                                    root.player.setPosition(modelData.time);
                                    npLyricsListView.userScrolling = false;
                                    Qt.callLater(function() { npLyricsListView.scrollToActiveLine(true); });
                                }
                            }
                        }
                    }
                }



                // Несинхронизированный сплошной текст
                Flickable {
                    anchors.fill: parent
                    anchors.bottomMargin: 68
                    visible: root.showLyrics && !!(root.lyricsManager && !root.lyricsManager.isLoading && root.lyricsManager.hasLyrics && !root.lyricsManager.isSynced && !root.lyricsManager.isInstrumental)
                    contentWidth: width
                    contentHeight: plainTextItem.implicitHeight + 60
                    clip: true
                    ScrollBar.vertical: ScrollBar { active: true }

                    Text {
                        id: plainTextItem
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: 20
                        width: Math.min(parent.width - 64, 820)
                        text: root.lyricsManager ? root.lyricsManager.plainLyrics : ""
                        horizontalAlignment: Text.AlignLeft
                        font.family: Theme.fontFamily
                        font.pixelSize: 18
                        lineHeight: 1.5
                        color: Theme.textPrimary
                        wrapMode: Text.WordWrap
                    }
                }
            }
        }
    }

        // 3. НИЖНЯЯ ПАНЕЛЬ УПРАВЛЕНИЯ И ДОК (CONTROLS & FLOATING DOCK)
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: 540
            Layout.minimumHeight: implicitHeight
            spacing: 10

            // Волнообразный слайдер (WavySlider)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                WavySlider {
                    id: npSlider
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    from: 0
                    to: (root.player && root.player.duration > 0) ? root.player.duration : 1
                    isPlaying: root.player ? root.player.isPlaying : false

                    Binding on value {
                        when: !npSlider.pressed && root.player
                        value: root.player ? root.player.position : 0
                        restoreMode: Binding.RestoreBinding
                    }

                    onSeekRequested: (val) => {
                        if (root.player) root.player.setPosition(val);
                    }
                }

                // Отметки времени: слева текущее, справа оставшееся
                RowLayout {
                    Layout.fillWidth: true

                    Text {
                        text: (root.player && root.player.hasTrack) ? root.player.positionText : "0:00"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        text: (root.player && root.player.hasTrack) ? root.player.durationText : "0:00"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                    }
                }
            }

            // Кнопки управления: [Spacer] [Shuffle] [Prev] [Play/Pause] [Next] [Repeat] [Like]
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 16

                // Спейсер для идеальной симметрии и центрирования кнопки Play/Pause
                Item {
                    implicitWidth: 42
                    implicitHeight: 42
                }

                IconButton {
                    implicitWidth: 42
                    implicitHeight: 42
                    iconSize: 20
                    iconName: "shuffle"
                    checked: !!(root.player && root.player.shuffle)
                    variant: (root.player && root.player.shuffle) ? "filled" : "tonal"
                    glassBackdrop: npBackdrop
                    tooltipText: qsTr("Случайный порядок")
                    onClicked: if (root.player) root.player.toggleShuffle()
                }

                IconButton {
                    implicitWidth: 48
                    implicitHeight: 48
                    iconSize: 26
                    iconName: "skip_previous"
                    variant: "glass"
                    glassBackdrop: npBackdrop
                    glassLive: Theme.ambientMotion && root.transitionProgress >= 0.99
                    iconColor: Theme.isDark ? "#FFFFFF" : Theme.textPrimary
                    tooltipText: qsTr("Предыдущий трек")
                    onClicked: if (root.player) root.player.playPrevious()
                }

                Button {
                    id: npPlayPauseBtn
                    implicitWidth: 66
                    implicitHeight: 66
                    padding: 0
                    scale: pressed ? 0.94 : (hovered ? 1.04 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                    onClicked: if (root.player) root.player.togglePlayPause()

                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            name: (root.player && root.player.isPlaying) ? "pause" : "play_arrow"
                            size: 34
                            color: Theme.liquidGlass ? "#FFFFFF" : "#111114"
                        }
                    }

                    background: Item {
                        GlassPanel {
                            anchors.fill: parent
                            visible: Theme.liquidGlass
                            backdrop: npBackdrop
                            cornerRadius: 33
                            elevationShadow: false
                            live: Theme.ambientMotion && root.transitionProgress >= 0.99
                            tint: npPlayPauseBtn.pressed
                                ? Theme.glassFilledPressed
                                : (npPlayPauseBtn.hovered ? Theme.glassFilledHover : Theme.glassFilledBg)
                            fallbackTint: Theme.glassFilledBg
                            edgeColor: Qt.rgba(1, 1, 1, npPlayPauseBtn.hovered ? 0.30 : 0.20)
                            highlightColor: Qt.rgba(1, 1, 1, 0.36)
                        }
                        Rectangle {
                            anchors.fill: parent
                            visible: !Theme.liquidGlass
                            radius: 33
                            color: npPlayPauseBtn.pressed
                                ? Qt.rgba(215/255, 215/255, 220/255, 1.0)
                                : (npPlayPauseBtn.hovered ? Qt.rgba(242/255, 242/255, 246/255, 1.0) : "#FFFFFF")
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        }
                    }
                }

                IconButton {
                    implicitWidth: 48
                    implicitHeight: 48
                    iconSize: 26
                    iconName: "skip_next"
                    variant: "glass"
                    glassBackdrop: npBackdrop
                    glassLive: Theme.ambientMotion && root.transitionProgress >= 0.99
                    iconColor: Theme.isDark ? "#FFFFFF" : Theme.textPrimary
                    tooltipText: qsTr("Следующий трек")
                    onClicked: if (root.player) root.player.playNext()
                }

                IconButton {
                    implicitWidth: 42
                    implicitHeight: 42
                    iconSize: 20
                    iconName: (root.player && root.player.repeatMode === 2) ? "repeat_one" : "repeat"
                    checked: !!(root.player && root.player.repeatMode > 0)
                    variant: (root.player && root.player.repeatMode > 0) ? "filled" : "tonal"
                    glassBackdrop: npBackdrop
                    tooltipText: qsTr("Режим повтора")
                    onClicked: {
                        if (root.player) {
                            root.player.repeatMode = (root.player.repeatMode + 1) % 3;
                        }
                    }
                }

                // Кнопка «Лайк» (в избранное) с тактильной микроанимацией Heart Burst
                Item {
                    id: transportLikeContainer
                    implicitWidth: 42
                    implicitHeight: 42

                    readonly property bool isSpotifyTrack: {
                        if (!root.player || !root.player.hasTrack) return false;
                        if (root.player.isSpotifyTrack) return true;
                        if (root.player.isOnline) return true;
                        var fp = root.player.currentFilePath || "";
                        return fp.indexOf("spotify:") === 0 || fp.indexOf("online:") === 0 || fp.indexOf("http://") === 0 || fp.indexOf("https://") === 0;
                    }
                    readonly property bool liked: {
                        if (isSpotifyTrack) {
                            var _sync = SpotifyManager.likedTracks;
                            return typeof SpotifyManager !== "undefined" && SpotifyManager && SpotifyManager.isSpotifyTrackLiked("", root.player.artist, root.player.trackTitle);
                        }
                        return !!(root.player && root.player.hasTrack && root.player.currentTrackRating === 1);
                    }
                    property bool _lastLiked: liked

                    onLikedChanged: {
                        if (liked && !_lastLiked) {
                            transportBurstAnim.restart();
                        } else if (!liked && _lastLiked) {
                            transportUnlikeAnim.restart();
                        }
                        _lastLiked = liked;
                    }

                    // Расширяющееся световое кольцо при добавлении в избранное
                    Rectangle {
                        id: transportBurstRing
                        anchors.centerIn: parent
                        width: 42
                        height: 42
                        radius: 21
                        color: "transparent"
                        border.color: transportLikeContainer.isSpotifyTrack ? Theme.spotifyGreen : Theme.primary
                        border.width: 2.5
                        opacity: 0.0
                        scale: 0.3
                        z: 1
                    }

                    // 8 светящихся микро-искр, разлетающихся по кругу
                    Repeater {
                        id: transportSparks
                        model: 8
                        delegate: Rectangle {
                            readonly property real angleRad: (index * 45) * Math.PI / 180.0
                            readonly property real targetDist: 26

                            width: 3.5
                            height: 3.5
                            radius: 1.75
                            color: {
                                var baseCol = transportLikeContainer.isSpotifyTrack ? Theme.spotifyGreen : Theme.primary;
                                return (index % 2 === 0) ? baseCol : Qt.lighter(baseCol, 1.35);
                            }
                            opacity: transportBurstRing.opacity
                            z: 2

                            x: (transportLikeContainer.width - width) / 2 + Math.cos(angleRad) * (transportBurstRing.scale * targetDist)
                            y: (transportLikeContainer.height - height) / 2 + Math.sin(angleRad) * (transportBurstRing.scale * targetDist)
                        }
                    }

                    // Кнопка «Лайк» (в избранное)
                    IconButton {
                        id: transportLikeBtn
                        anchors.centerIn: parent
                        glassBackdrop: npBackdrop
                        implicitWidth: 42
                        implicitHeight: 42
                        iconSize: 20
                        iconName: transportLikeContainer.liked ? "favorite" : "favorite_border"
                        checked: transportLikeContainer.liked
                        variant: transportLikeContainer.liked ? "filled" : "tonal"
                        customColor: (transportLikeContainer.liked && transportLikeContainer.isSpotifyTrack) ? Theme.spotifyGreen : "transparent"
                        iconColor: (transportLikeContainer.liked && transportLikeContainer.isSpotifyTrack) ? "#FFFFFF" : "transparent"
                        enabled: !!(root.player && root.player.hasTrack)
                        tooltipText: transportLikeContainer.liked ? qsTr("Убрать из избранного") : qsTr("Добавить в избранное")
                        z: 3

                        property real likeScale: 1.0
                        transform: Scale {
                            origin.x: transportLikeBtn.width / 2
                            origin.y: transportLikeBtn.height / 2
                            xScale: transportLikeBtn.likeScale
                            yScale: transportLikeBtn.likeScale
                        }

                        onClicked: {
                            if (root.player && root.player.hasTrack) {
                                if (transportLikeContainer.isSpotifyTrack) {
                                    SpotifyManager.toggleSpotifyTrackLiked("", root.player.artist, root.player.trackTitle, root.player.album, root.player.coverArtUrl, root.player.duration);
                                } else {
                                    var wasLiked = (root.player.currentTrackRating === 1);
                                    root.player.setRating(wasLiked ? 0 : 1);
                                }
                            }
                        }
                    }

                    // Всплеск частиц и пружинящая анимация лайка (Heart Burst)
                    ParallelAnimation {
                        id: transportBurstAnim

                        SequentialAnimation {
                            ParallelAnimation {
                                NumberAnimation {
                                    target: transportBurstRing
                                    property: "scale"
                                    from: 0.3
                                    to: 1.6
                                    duration: 380
                                    easing.type: Easing.OutCubic
                                }
                                NumberAnimation {
                                    target: transportBurstRing
                                    property: "opacity"
                                    from: 0.95
                                    to: 0.0
                                    duration: 380
                                    easing.type: Easing.InQuad
                                }
                            }
                        }

                        SequentialAnimation {
                            NumberAnimation {
                                target: transportLikeBtn
                                property: "likeScale"
                                from: 1.0
                                to: 0.65
                                duration: 80
                                easing.type: Easing.InQuad
                            }
                            NumberAnimation {
                                target: transportLikeBtn
                                property: "likeScale"
                                from: 0.65
                                to: 1.38
                                duration: 160
                                easing.type: Easing.OutBack
                                easing.overshoot: 2.2
                            }
                            NumberAnimation {
                                target: transportLikeBtn
                                property: "likeScale"
                                from: 1.38
                                to: 1.0
                                duration: 110
                                easing.type: Easing.OutQuad
                            }
                        }
                    }

                    // Мягкий отклик при снятии лайка
                    SequentialAnimation {
                        id: transportUnlikeAnim
                        NumberAnimation {
                            target: transportLikeBtn
                            property: "likeScale"
                            from: 1.0
                            to: 0.82
                            duration: 75
                            easing.type: Easing.InQuad
                        }
                        NumberAnimation {
                            target: transportLikeBtn
                            property: "likeScale"
                            from: 0.82
                            to: 1.0
                            duration: 110
                            easing.type: Easing.OutQuad
                        }
                    }
                }


            }

            // Плавный ползунок громкости с мини-иконками, процентами рядом и шагом 2% колесом мыши
            RowLayout {
                id: volRow
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: 420
                spacing: 10

                IconButton {
                    implicitWidth: 28
                    implicitHeight: 28
                    iconSize: 18
                    iconName: (root.player && root.player.volume === 0) ? "volume_off" : "volume_down"
                    variant: "standard"
                    tooltipText: (root.player && root.player.volume === 0) ? qsTr("Включить звук") : qsTr("Выключить звук")
                    onClicked: {
                        if (root.player) {
                            if (root.player.volume > 0) {
                                root.player.setVolume(0.0);
                            } else {
                                root.player.setVolume(1.0);
                            }
                        }
                    }
                }

                Slider {
                    id: npVolSlider
                    Accessible.name: qsTr("Громкость")
                    Accessible.description: Math.round(value * 100) + "%"
                    Layout.fillWidth: true
                    implicitHeight: 28
                    padding: 4
                    from: 0.0
                    to: 1.0

                    // Плавная интерполяция позиции при клике/прокрутке/кнопках; при перетаскивании — без задержки
                    property real smoothPos: npVolSlider.visualPosition
                    Behavior on smoothPos {
                        enabled: !npVolSlider.pressed && Theme.animationsEnabled
                        NumberAnimation { duration: Theme.duration(160); easing.type: Easing.OutCubic }
                    }

                    Binding on value {
                        when: !npVolSlider.pressed && root.player
                        value: root.player ? root.player.volume : 1.0
                        restoreMode: Binding.RestoreBinding
                    }

                    onMoved: if (root.player) root.player.setVolume(value)

                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                    }

                    // Единственный обработчик колеса мыши с мягким шагом 2%
                    WheelHandler {
                        target: npVolSlider
                        orientation: Qt.Vertical
                        onWheel: (event) => {
                            var delta = event.angleDelta.y > 0 ? 0.02 : -0.02;
                            if (root.player) {
                                var newVol = Math.max(0.0, Math.min(1.0, root.player.volume + delta));
                                root.player.setVolume(Math.round(newVol * 100) / 100.0);
                            }
                        }
                    }

                    background: Rectangle {
                        x: npVolSlider.leftPadding + npVolHandle.width * 0.5
                        y: npVolSlider.topPadding + npVolSlider.availableHeight / 2 - height / 2
                        width: Math.max(0, npVolSlider.availableWidth - npVolHandle.width)
                        height: (npVolSlider.hovered || npVolSlider.pressed) ? 6 : 4
                        radius: height / 2
                        color: Qt.rgba(255, 255, 255, 0.16)

                        Behavior on height { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                        Rectangle {
                            width: Math.min(parent.width, Math.max(0, npVolSlider.smoothPos * parent.width))
                            height: parent.height
                            radius: parent.radius
                            color: Qt.rgba(255, 255, 255, 0.92)
                        }
                    }

                    handle: Rectangle {
                        id: npVolHandle
                        x: npVolSlider.leftPadding + npVolSlider.smoothPos * Math.max(0, npVolSlider.availableWidth - width)
                        y: npVolSlider.topPadding + npVolSlider.availableHeight / 2 - height / 2
                        width: npVolSlider.pressed ? 15 : (npVolSlider.hovered ? 13 : 11)
                        height: width
                        radius: width / 2
                        color: "#FFFFFF"

                        Behavior on width { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    }
                }

                IconButton {
                    implicitWidth: 28
                    implicitHeight: 28
                    iconSize: 18
                    iconName: "volume_up"
                    variant: "standard"
                    tooltipText: qsTr("Максимальная громкость")
                    onClicked: if (root.player) root.player.setVolume(1.0)
                }

                Text {
                    id: npVolumePercentText
                    text: Math.round((npVolSlider.pressed ? npVolSlider.value : (root.player ? root.player.volume : 1.0)) * 100) + "%"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontCaption
                    font.bold: true
                    color: (npVolSlider.hovered || npVolSlider.pressed) ? "#FFFFFF" : Theme.textSecondary
                    Layout.preferredWidth: 36
                    horizontalAlignment: Text.AlignRight
                    Layout.alignment: Qt.AlignVCenter
                    Behavior on color { ColorAnimation { duration: Theme.animFast } }
                }

                IconButton {
                    id: npOutputDeviceBtn
                    implicitWidth: 32
                    implicitHeight: 32
                    iconSize: 18
                    iconName: (root.player && root.player.currentAudioDeviceIcon) ? root.player.currentAudioDeviceIcon : "output_speaker"
                    tooltipText: qsTr("Аудиовыход: %1\nНажмите для выбора устройства").arg((root.player && root.player.currentAudioDeviceName) ? root.player.currentAudioDeviceName : qsTr("По умолчанию"))
                    onClicked: npOutputPicker.open()
                }
            }

            // ПЛАВАЮЩИЙ ДОК НАВИГАЦИИ (ОБЩИЙ КОМПОНЕНТ GlassTabBar С ЕДИНЫМИ ТОКЕНАМИ СТЕКЛА)
            GlassTabBar {
                id: pillDockSurface
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: Math.min(root.width - 48, 420)
                implicitWidth: Layout.preferredWidth
                width: Layout.preferredWidth
                backdrop: npBackdrop
                live: Theme.ambientMotion && root.transitionProgress >= 0.99
                maxCapsuleWidth: 72
                labelPixelSize: 11

                activeIndex: {
                    if (root.queueOpen) return 2;
                    if (npOutputPicker.visible) return 3;
                    if (!root.showLyrics) return 1;
                    if (root.lyricsManager && (root.lyricsManager.isInstrumental || (!root.lyricsManager.isLoading && !root.lyricsManager.hasLyrics))) return 1;
                    return 0; // Текст песни
                }

                model: [
                    {
                        id: "lyrics",
                        name: (root.lyricsManager && root.lyricsManager.isInstrumental) ? qsTr("Инструм.") : qsTr("Текст"),
                        icon: (root.lyricsManager && root.lyricsManager.isInstrumental) ? "music_note" : "lyrics"
                    },
                    {
                        id: "vinyl",
                        name: qsTr("Винил"),
                        icon: "album"
                    },
                    {
                        id: "queue",
                        name: qsTr("Очередь"),
                        icon: "queue"
                    },
                    {
                        id: "device",
                        name: qsTr("Вывод"),
                        icon: (root.player && root.player.currentAudioDeviceIcon) ? root.player.currentAudioDeviceIcon : "devices"
                    },
                    {
                        id: "artist",
                        name: qsTr("Артист"),
                        icon: "person"
                    }
                ]

                onTabClicked: (index, tabData) => {
                    switch (index) {
                    case 0: // Текст песни
                        if (root.lyricsManager && root.lyricsManager.isInstrumental) {
                            root.showToast(qsTr("Инструментальный трек — композиция исполняется без слов"));
                            return;
                        }
                        if (!root.lyricsManager || !root.lyricsManager.hasLyrics) {
                            root.showToast(qsTr("Текст песни отсутствует — отображается винил"));
                            return;
                        }
                        root.showLyrics = true;
                        break;
                    case 1: // Винил
                        root.showLyrics = false;
                        break;
                    case 2: // Очередь
                        root.openQueueRequested();
                        break;
                    case 3: // Вывод
                        if (npOutputPicker.visible) {
                            npOutputPicker.close();
                        } else {
                            npOutputPicker.open();
                        }
                        break;
                    case 4: // Артист
                        if (root.player && root.player.hasTrack) {
                            var artistName = root.player.artist || "";
                            root.openArtistRequested(artistName);
                            root.showToast(artistName ? qsTr("Исполнитель: %1").arg(artistName) : qsTr("Неизвестный исполнитель"));
                        } else {
                            root.showToast(qsTr("Нет активного трека"));
                        }
                        break;
                    }
                }
            }
        }
    }



    // ================== МОРФИНГ-ОБЛОЖКА HERO ДЛЯ ПЛАВНОГО РАСКРЫТИЯ ИЗ НИЖНЕЙ ПАНЕЛИ ==================
    Item {
        id: heroCoverItem
        z: 25
        visible: root.transitionProgress > 0.001 && root.transitionProgress < 0.999
        opacity: root.transitionProgress >= 0.99 ? 0.0 : 1.0

        readonly property real easeT: root.transitionProgress

        x: root.originCoverRect.x + (root.targetCoverRect.x - root.originCoverRect.x) * easeT
        y: root.originCoverRect.y + (root.targetCoverRect.y - root.originCoverRect.y) * easeT
        width: Math.max(20, root.originCoverRect.width + (root.targetCoverRect.width - root.originCoverRect.width) * easeT)
        height: Math.max(20, root.originCoverRect.height + (root.targetCoverRect.height - root.originCoverRect.height) * easeT)
        readonly property real heroRadius: Theme.radiusMedium + (npCoverContainer.coverRadius - Theme.radiusMedium) * easeT

        scale: (root.player && root.player.isPlaying) ? (1.0 + (root.coverBreathScale - 1.0) * easeT) : 1.0

        // Мягкая рассеянная тень обложки в процессе полёта (плавно затухает при посадке)
        Rectangle {
            anchors.fill: parent
            anchors.topMargin: Math.round(6 * heroCoverItem.easeT)
            radius: heroCoverItem.heroRadius
            color: Qt.rgba(0, 0, 0, 0.45 * heroCoverItem.easeT)
            z: 0
        }

        // Неоновое свечение в тон трека, проявляющееся по мере приближения к нижней панели
        Rectangle {
            anchors.centerIn: parent
            width: parent.width + 6
            height: parent.height + 6
            radius: heroCoverItem.heroRadius + 2
            color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.35 * (1.0 - heroCoverItem.easeT))
            visible: !!(root.player && root.player.isPlaying && (root.player.hasCover || (root.player.coverArtUrl && root.player.coverArtUrl.length > 0)))
            z: 0
        }

        Rectangle {
            anchors.fill: parent
            radius: heroCoverItem.heroRadius
            color: Theme.surfaceContainerHighest
            clip: true
            z: 1

            RoundedImage {
                anchors.fill: parent
                radius: heroCoverItem.heroRadius
                source: (root.player && root.player.coverArtUrl) ? root.player.coverArtUrl : ""
                sourceSize: Qt.size(600, 600)
                fillMode: Image.PreserveAspectCrop
                smooth: true
                mipmap: true
                visible: !!(root.player && (root.player.hasCover || (root.player.coverArtUrl && root.player.coverArtUrl.length > 0)))
            }

            Icon {
                anchors.centerIn: parent
                name: "music_note"
                size: Math.round(heroCoverItem.width * 0.28)
                color: Theme.textTertiary
                visible: !root.player || (!root.player.hasCover && (!root.player.coverArtUrl || root.player.coverArtUrl.length === 0))
            }
        }
    }

    AudioOutputPicker {
        id: npOutputPicker
        player: root.player
        wasapiManager: root.wasapiManager
        eqManager: root.eqManager
        onOpenSignalPathRequested: signalPathDialog.open()
        x: Math.round((parent.width - width) / 2)
        y: Math.round((parent.height - height) / 2)
    }


    FileDialog {
        id: nowPlayingVinylDialog
        title: qsTr("Выберите изображение скана винила или диска")
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Файлы изображений (*.png *.jpg *.jpeg *.webp)"), qsTr("Все файлы (*.*)")]
        onAccepted: {
            if (root.player && selectedFile) {
                const ok = root.player.setCustomVinylArt(selectedFile);
                if (ok) {
                    root.showToast(qsTr("Скан винила успешно применён"));
                } else {
                    root.showToast(qsTr("Не удалось применить изображение"));
                }
            }
        }
    }

    FileDialog {
        id: nowPlayingExportDialog
        title: qsTr("Экспорт карточки «Сейчас играет» в PNG")
        fileMode: FileDialog.SaveFile
        nameFilters: [qsTr("Изображения PNG (*.png)")]
        onAccepted: {
            if (!root.player || !selectedFile) return;
            const localPath = root.player.urlToLocalFile(selectedFile);
            exportCardStage.visible = true;
            Qt.callLater(function() {
                const started = exportShareCard.grabToImage(function(result) {
                    exportCardStage.visible = false;
                    if (result && result.saveToFile(localPath)) {
                        root.showToast(qsTr("Карточка «Сейчас играет» сохранена в PNG"));
                    } else {
                        root.showToast(qsTr("Не удалось сохранить карточку PNG"));
                    }
                }, Qt.size(900, 1125));
                if (!started) {
                    exportCardStage.visible = false;
                    root.showToast(qsTr("Не удалось выполнить захват изображения"));
                }
            });
        }
    }

    // Скрытый шаблон карточки «Сейчас играет» (900x1125) для экспорта в PNG (выключен до момента экспорта)
    Item {
        id: exportCardStage
        visible: false
        width: 0
        height: 0
        clip: true

        Rectangle {
            id: exportShareCard
            width: 900
            height: 1125
            color: "#090B11"

            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.alpha(Theme.primary, 0.42) }
                    GradientStop { position: 0.48; color: Theme.alpha(Theme.secondary, 0.24) }
                    GradientStop { position: 1.0; color: "#080A0F" }
                }
            }
            Rectangle {
                width: 900
                height: 900
                x: -180
                y: -160
                radius: 450
                color: Theme.alpha(Theme.primary, 0.22)
            }
            Rectangle {
                width: 780
                height: 780
                x: 280
                y: 420
                radius: 390
                color: Theme.alpha(Theme.tertiary, 0.16)
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 28
                radius: 38
                color: Qt.rgba(1, 1, 1, 0.04)
                border.width: 1.5
                border.color: Qt.rgba(1, 1, 1, 0.14)
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 68
                spacing: 26

                Item {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 660
                    Layout.preferredHeight: 660

                    Rectangle {
                        id: exportCoverMask
                        anchors.fill: parent
                        radius: 32
                        visible: false
                    }

                    Item {
                        anchors.fill: parent
                        layer.enabled: true
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskSource: exportCoverMask
                        }

                        Rectangle {
                            anchors.fill: parent
                            color: "#151924"
                            visible: !(root.player && root.player.hasCover)
                            Icon {
                                anchors.centerIn: parent
                                name: "music_note"
                                size: 150
                                color: Theme.alpha(Theme.primary, 0.75)
                            }
                        }

                        Image {
                            anchors.fill: parent
                            asynchronous: false
                            fillMode: Image.PreserveAspectCrop
                            source: (root.player && root.player.hasCover) ? root.player.coverArtUrl : ""
                            visible: !!(root.player && root.player.hasCover)
                            smooth: true
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 32
                        color: "transparent"
                        border.width: 1.5
                        border.color: Qt.rgba(1, 1, 1, 0.18)
                    }
                }

                Item { Layout.fillHeight: true }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Text {
                        text: root.player ? (root.player.trackTitle || qsTr("Без названия")) : ""
                        font.family: Theme.fontDisplay
                        font.pixelSize: 44
                        font.bold: true
                        color: "#FFFFFF"
                        elide: Text.ElideRight
                        maximumLineCount: 2
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    Text {
                        text: root.player ? (root.player.artist || qsTr("Неизвестный исполнитель")) : ""
                        font.family: Theme.fontFamily
                        font.pixelSize: 29
                        font.bold: true
                        color: Theme.primary
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        Layout.fillWidth: true
                    }

                    Text {
                        text: root.player ? (root.player.album || "") : ""
                        visible: text.length > 0
                        font.family: Theme.fontFamily
                        font.pixelSize: 22
                        color: Qt.rgba(1, 1, 1, 0.68)
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        Layout.fillWidth: true
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1.5
                    color: Qt.rgba(1, 1, 1, 0.12)
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14

                    Rectangle {
                        width: 40
                        height: 40
                        radius: 20
                        color: Theme.primary

                        Icon {
                            anchors.centerIn: parent
                            name: "equalizer"
                            size: 22
                            color: Theme.textOnAccent
                        }
                    }

                    Column {
                        spacing: 2
                        Text {
                            text: "PULSE"
                            font.family: Theme.fontDisplay
                            font.pixelSize: 21
                            font.bold: true
                            font.letterSpacing: 2.2
                            color: "#FFFFFF"
                        }
                        Text {
                            text: qsTr("СЕЙЧАС ИГРАЕТ")
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.letterSpacing: 1.5
                            color: Qt.rgba(1, 1, 1, 0.56)
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        visible: !!(root.player && root.player.currentFormatInfo)
                        height: 36
                        implicitWidth: fmtExportTxt.implicitWidth + 28
                        radius: 18
                        color: Qt.rgba(1, 1, 1, 0.10)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.18)

                        Text {
                            id: fmtExportTxt
                            anchors.centerIn: parent
                            text: root.player ? (root.player.currentFormatInfo || "") : ""
                            font.family: Theme.fontMono
                            font.pixelSize: 16
                            font.bold: true
                            color: Qt.rgba(1, 1, 1, 0.88)
                        }
                    }
                }
            }
        }
    }
}
