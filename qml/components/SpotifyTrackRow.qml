import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import MusicPlayer

// Компонент строки трека Spotify в стиле нативного списка треков Pulse (Скриншот 2)
Rectangle {
    id: root

    property var trackData: null
    property int trackIndex: -1
    property string sourceView: "playlist" // "search", "playlist", "liked"
    property var player: null
    property var trackMenu: null
    property var deleteDialog: null
    property bool showAlbum: true

    signal toastRequested(string msg)
    signal searchRequested(string query, string filter)

    readonly property var activeTrack: {
        if (trackData && typeof trackData === "object") return trackData;
        if (typeof modelData !== "undefined" && modelData && typeof modelData === "object") return modelData;
        if (typeof model !== "undefined" && model && typeof model === "object") return model;
        return null;
    }
    readonly property int effectiveIndex: {
        if (trackIndex !== undefined && trackIndex >= 0) return trackIndex;
        if (typeof index !== "undefined" && index >= 0) return index;
        return 0;
    }

    readonly property string safeTitle: (activeTrack && activeTrack.title) ? activeTrack.title : (typeof title !== "undefined" ? title : "")
    readonly property string safeArtist: (activeTrack && activeTrack.artist) ? activeTrack.artist : (typeof artist !== "undefined" ? artist : "")
    readonly property string safeAlbum: (activeTrack && activeTrack.album) ? activeTrack.album : (typeof album !== "undefined" ? album : "")
    readonly property string safeCoverUrl: (activeTrack && activeTrack.coverUrl) ? activeTrack.coverUrl : (typeof coverUrl !== "undefined" ? coverUrl : "")
    readonly property string safeId: (activeTrack && activeTrack.id) ? activeTrack.id : (typeof id !== "undefined" ? id : "")
    readonly property string safeAlbumId: (activeTrack && activeTrack.albumId) ? activeTrack.albumId : (typeof albumId !== "undefined" ? albumId : "")
    readonly property int safeDurationMs: (activeTrack && activeTrack.durationMs) ? activeTrack.durationMs : (typeof durationMs !== "undefined" ? durationMs : 0)
    readonly property string safeDurationText: (activeTrack && activeTrack.durationText) ? activeTrack.durationText : (typeof durationText !== "undefined" ? durationText : "")

    implicitHeight: 52
    Layout.fillWidth: true
    radius: 8

    property int matchRev: SpotifyManager.matchRevision
    property bool isLocal: matchRev >= 0 && SpotifyManager.isTrackLocal(safeArtist, safeTitle)
    property var likedListRef: SpotifyManager.likedTracks
    property bool isLiked: (likedListRef !== undefined) && SpotifyManager.isSpotifyTrackLiked(safeId, safeArtist, safeTitle)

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

    readonly property bool isCurrentTrack: {
        if (!player || !player.hasTrack) return false;
        if (!safeTitle || safeTitle.length === 0) return false;
        var pTitle = ("" + player.trackTitle).trim().toLowerCase();
        var sTitle = ("" + safeTitle).trim().toLowerCase();
        if (pTitle !== sTitle && pTitle.indexOf(sTitle) === -1 && sTitle.indexOf(pTitle) === -1) {
            return false;
        }
        if (!safeArtist || safeArtist.length === 0) return true;
        var pArtist = ("" + player.artist).trim().toLowerCase();
        var sArtist = ("" + safeArtist).trim().toLowerCase();
        return pArtist.length === 0 || sArtist.length === 0 ||
               pArtist === sArtist || pArtist.indexOf(sArtist) !== -1 || sArtist.indexOf(pArtist) !== -1;
    }
    readonly property bool isCurrentPlaying: isCurrentTrack && player.isPlaying

    color: isCurrentTrack
        ? Theme.alpha("#1DB954", rowMouse.containsMouse ? 0.22 : 0.14)
        : (rowMouse.containsMouse ? Theme.alpha(Theme.surfaceContainerHighest, 0.60) : "transparent")

    Behavior on color { ColorAnimation { duration: Theme.animFast } }

    function play() {
        if (!player || !activeTrack) return;
        if (isCurrentPlaying) {
            player.pause();
            return;
        }
        if (sourceView === "search") {
            SpotifyManager.playSearchResultTrack(effectiveIndex, player);
        } else if (sourceView === "liked") {
            SpotifyManager.playLikedTrack(effectiveIndex, player);
        } else {
            SpotifyManager.playPlaylistTrack(effectiveIndex, player);
        }
    }

    // Воспроизведение по 1 клику по всей карточке (или правый клик для контекстного меню)
    MouseArea {
        id: rowMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton

        onClicked: (mouse) => {
            if (mouse.button === Qt.RightButton) {
                if (trackMenu && activeTrack) {
                    trackMenu.openForTrack(activeTrack, isLocal, isLiked, effectiveIndex, sourceView, this);
                }
            } else {
                root.play();
            }
        }

        onDoubleClicked: root.play()
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 12
        spacing: 12

        // Номер трека (#) или иконка Play/Pause при наведении / активном треке
        Item {
            Layout.preferredWidth: 26
            Layout.preferredHeight: 26

            Text {
                anchors.centerIn: parent
                visible: !rowMouse.containsMouse && !isCurrentTrack
                text: (root.effectiveIndex + 1).toString()
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeCaption
                font.bold: true
                color: Theme.textTertiary
            }

            Icon {
                anchors.centerIn: parent
                visible: rowMouse.containsMouse || isCurrentTrack
                name: isCurrentPlaying ? "pause" : "play_arrow"
                size: 18
                color: isCurrentTrack ? "#1DB954" : Theme.textPrimary
            }
        }

        // Обложка трека с аппаратным скруглением углов
        Rectangle {
            Layout.preferredWidth: 40
            Layout.preferredHeight: 40
            radius: 6
            color: Theme.surfaceContainerHighest
            clip: true

            RoundedImage {
                anchors.fill: parent
                radius: 6
                source: root.safeCoverUrl
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }

            Icon {
                anchors.centerIn: parent
                name: "music_note"
                size: 20
                color: Theme.textTertiary
                visible: !root.safeCoverUrl
            }
        }

        // Название трека и артист
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                Layout.fillWidth: true
                text: root.safeTitle
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeBody
                font.bold: true
                color: isCurrentTrack ? "#1DB954" : (rowMouse.containsMouse ? "#FFFFFF" : Theme.textPrimary)
                elide: Text.ElideRight
            }

            Text {
                id: artistLabel
                Layout.fillWidth: true
                text: root.safeArtist
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeCaption
                color: artistMouse.containsMouse ? Theme.primary : Theme.textTertiary
                elide: Text.ElideRight

                MouseArea {
                    id: artistMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    z: 2
                    onClicked: {
                        var arts = (root.activeTrack && root.activeTrack.artists && Array.isArray(root.activeTrack.artists) && root.activeTrack.artists.length > 0)
                            ? root.activeTrack.artists
                            : root.splitArtists(root.safeArtist);
                        if (arts.length > 1 && trackMenu && root.activeTrack) {
                            trackMenu.openForTrack(root.activeTrack, isLocal, isLiked, effectiveIndex, sourceView, artistLabel);
                        } else {
                            var targetArt = (arts && arts.length === 1) ? arts[0] : root.safeArtist;
                            root.searchRequested(targetArt, "artists");
                        }
                    }
                }
            }
        }

        // Альбом (отдельная колонка, кликабельная)
        Text {
            Layout.preferredWidth: 190
            visible: root.showAlbum && root.width > 720
            text: root.safeAlbum
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeCaption
            color: albumMouse.containsMouse ? Theme.primary : Theme.textSecondary
            elide: Text.ElideRight

            MouseArea {
                id: albumMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                z: 2
                onClicked: {
                    if (root.safeAlbumId) {
                        SpotifyManager.openAlbumById(root.safeAlbumId, root.safeAlbum, root.safeCoverUrl);
                    } else if (root.safeAlbum) {
                        root.searchRequested(root.safeAlbum, "albums");
                    }
                }
            }
        }

        // Кнопка сердечка (В избранное / Удалить из избранного)
        IconButton {
            z: 2
            implicitWidth: 32
            implicitHeight: 32
            iconName: isLiked ? "favorite" : "favorite_border"
            iconSize: 18
            iconColor: isLiked ? "#1DB954" : (hovered ? Theme.textPrimary : Theme.textTertiary)
            opacity: isLiked || rowMouse.containsMouse || hovered ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
            tooltipText: isLiked ? qsTr("Удалить из любимых") : qsTr("В любимые треки")
            onClicked: {
                if (root.activeTrack) {
                    SpotifyManager.toggleSpotifyTrackLiked(root.safeId, root.safeArtist, root.safeTitle, root.safeAlbum, root.safeCoverUrl, root.safeDurationMs);
                }
            }
        }

        // Длительность трека
        Text {
            Layout.preferredWidth: 44
            horizontalAlignment: Text.AlignRight
            text: {
                if (root.safeDurationText && root.safeDurationText.length > 0) return root.safeDurationText;
                var ms = root.safeDurationMs;
                var totalSec = Math.floor(ms / 1000);
                var m = Math.floor(totalSec / 60);
                var s = totalSec % 60;
                return m + ":" + (s < 10 ? "0" + s : s);
            }
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeCaption
            color: Theme.textTertiary
        }

        // Статус: На ПК или Онлайн (векторные SVG-иконки вместо эмодзи)
        Rectangle {
            implicitWidth: statusPillRow.implicitWidth + 14
            implicitHeight: 22
            radius: Theme.radiusPill
            color: isLocal ? Qt.rgba(29/255, 185/255, 84/255, 0.16) : Qt.rgba(52/255, 152/255, 219/255, 0.14)

            RowLayout {
                id: statusPillRow
                anchors.centerIn: parent
                spacing: 4
                Icon {
                    name: isLocal ? "check" : "public"
                    size: 11
                    color: isLocal ? "#1DB954" : (Theme.isDark ? "#85C1E9" : "#2980B9")
                }
                Text {
                    text: isLocal ? qsTr("На ПК") : qsTr("Онлайн")
                    font.pixelSize: 10
                    font.bold: isLocal
                    color: isLocal ? "#1DB954" : (Theme.isDark ? "#85C1E9" : "#2980B9")
                }
            }
        }

        // Кнопка Скачать / Удалить с ПК
        IconButton {
            z: 2
            visible: !isLocal
            iconName: "download"
            iconSize: 17
            iconColor: hovered ? Theme.primary : Theme.textSecondary
            tooltipText: qsTr("Скачать на ПК")
            onClicked: {
                if (root.activeTrack) {
                    SpotifyManager.downloadSingleTrack(root.safeArtist, root.safeTitle, root.safeCoverUrl, root.safeAlbum);
                    root.toastRequested(qsTr("Запуск скачивания: %1 — %2").arg(root.safeArtist).arg(root.safeTitle));
                }
            }
        }

        IconButton {
            z: 2
            visible: isLocal
            iconName: "delete"
            iconSize: 17
            iconColor: hovered ? "#FF5252" : Theme.textTertiary
            tooltipText: qsTr("Удалить с ПК")
            onClicked: {
                if (deleteDialog && root.activeTrack) {
                    deleteDialog.targetArtist = root.safeArtist;
                    deleteDialog.targetTitle = root.safeTitle;
                    deleteDialog.open();
                }
            }
        }

        // Кнопка меню действий с треком (...)
        IconButton {
            id: moreBtn
            z: 2
            iconName: "more_vert"
            iconSize: 17
            iconColor: hovered ? Theme.textPrimary : Theme.textSecondary
            tooltipText: qsTr("Действия с треком")
            onClicked: {
                if (trackMenu && root.activeTrack) {
                    trackMenu.openForTrack(root.activeTrack, isLocal, isLiked, effectiveIndex, sourceView, moreBtn);
                }
            }
        }
    }
}
