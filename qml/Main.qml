import QtQuick
import QtQuick.Controls
import QtQuick.Controls.impl
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQuick.Effects
import Qt.labs.platform as Platform
import MusicPlayer
import "components"
import "pages"

ApplicationWindow {
    id: root

    width: 1300
    height: 900
    minimumWidth: isMiniPlayer ? 320 : 1300
    minimumHeight: isMiniPlayer ? 100 : 900
    flags: isMiniPlayer ? (Qt.Window | Qt.WindowStaysOnTopHint) : Qt.Window
    visible: true
    title: qsTr("Music Player")

    color: Theme.background

    palette.window: Theme.surface
    palette.windowText: Theme.textPrimary
    palette.base: Theme.surfaceContainerHigh
    palette.text: Theme.textPrimary
    palette.button: Theme.surfaceContainerHigh
    palette.buttonText: Theme.textPrimary
    palette.highlight: Theme.primaryContainer
    palette.highlightedText: Theme.primaryContainerText
    palette.light: Theme.surfaceContainerHighest
    palette.mid: Theme.outlineVariant
    palette.dark: Theme.surfaceContainerLow

    // Отслеживание сворачивания окна в панель задач или трей для заморозки фоновых шейдеров и таймеров
    readonly property bool isWindowMinimizedOrHidden: root.visibility === Window.Minimized || !root.visible
    onIsWindowMinimizedOrHiddenChanged: {
        if (player) {
            player.windowMinimized = root.isWindowMinimizedOrHidden;
        }
    }

    // appBackdrop объявлен внутри pageContent для захвата шейдером Liquid Glass

    property bool isMiniPlayer: false
    property int normalWidth: 1300
    property int normalHeight: 900

    // Режим фокуса: только активный трек с обложкой и караоке рядом
    property bool focusTrackKaraokeMode: false
    property int savedSectionBeforeFocus: 0

    // Панель очереди воспроизведения (Queue Drawer)
    property bool queueDrawerOpen: false

    function toggleQueueDrawer() {
        queueDrawerOpen = !queueDrawerOpen;
    }

    function handleShuffleButtonClicked() {
        if (player.queueCount === 0) {
            if (trackModel.count > 0) {
                player.shuffle = true;
                player.setQueue(trackModel.getAllTracksAsList(), Math.floor(Math.random() * trackModel.count));
                player.play();
            }
            return;
        }

        if (!player.isPlaying) {
            player.shuffle = true;
            player.reshuffleQueue();
            player.playQueueIndex(0);
            player.play();
        } else {
            player.toggleShuffle();
        }
    }

    function toggleMiniPlayer() {
        if (!isMiniPlayer) {
            normalWidth = root.width;
            normalHeight = root.height;
            isMiniPlayer = true;
            root.width = 380;
            root.height = 135;
        } else {
            isMiniPlayer = false;
            root.width = normalWidth;
            root.height = normalHeight;
        }
    }

    function openTagEditorForTrack(filePath) {
        if (!filePath) return;
        var props = player.getTrackProperties(filePath);
        tagEditorDialog.filePath = filePath;
        tagEditorDialog.editTitle = props.title || "";
        tagEditorDialog.editArtist = props.artist || "";
        tagEditorDialog.editAlbum = props.album || "";
        tagEditorDialog.editYear = props.year > 0 ? ("" + props.year) : "";
        tagEditorDialog.editGenre = props.genre || "";
        tagEditorDialog.editTrackNumber = props.trackNumber > 0 ? ("" + props.trackNumber) : "";
        tagEditorDialog.open();
    }

    function toggleFocusTrackKaraoke() {
        if (!focusTrackKaraokeMode) {
            savedSectionBeforeFocus = currentSection;
            focusTrackKaraokeMode = true;
            currentSection = 4;
        } else {
            focusTrackKaraokeMode = false;
            currentSection = savedSectionBeforeFocus !== undefined ? savedSectionBeforeFocus : 0;
        }
    }

    // Горячая клавиша Ctrl+M для переключения режима компактного мини-плеера
    Shortcut {
        sequence: "Ctrl+M"
        onActivated: root.toggleMiniPlayer()
    }

    function toggleNowPlaying() {
        if (root.focusTrackKaraokeMode) {
            root.focusTrackKaraokeMode = false;
            root.currentSection = savedSectionBeforeFocus !== undefined ? savedSectionBeforeFocus : 0;
        }
        root.nowPlayingOpen = !root.nowPlayingOpen;
        if (root.nowPlayingOpen) {
            nowPlayingOverlay.showLyrics = true;
        }
    }

    // Горячая клавиша Ctrl+K для экрана «Сейчас играет» (Now Playing / Караоке)
    Shortcut {
        sequence: "Ctrl+K"
        onActivated: root.toggleNowPlaying()
    }

    // Перехват боковых кнопок мыши (BackButton / ForwardButton) на уровне окна
    TapHandler {
        acceptedButtons: Qt.BackButton | Qt.ForwardButton
        gesturePolicy: TapHandler.DragThreshold
        onTapped: (eventPoint, button) => {
            if (button === Qt.BackButton) {
                root.navigateBack();
            } else if (button === Qt.ForwardButton) {
                root.navigateForward();
            }
        }
    }

    // Клавиатурные сокращения для навигации по истории
    Shortcut {
        sequences: [StandardKey.Back, "Alt+Left"]
        onActivated: root.navigateBack()
    }
    Shortcut {
        sequences: [StandardKey.Forward, "Alt+Right"]
        onActivated: root.navigateForward()
    }

    // Связка с C++ GlobalKeyFilter для 100% перехвата Ctrl+K на любой раскладке клавиатуры,
    // а также боковых кнопок мыши для перемещения назад и вперёд
    Connections {
        target: (typeof globalKeyFilter !== "undefined") ? globalKeyFilter : null
        function onNowPlayingRequested() {
            root.toggleNowPlaying();
        }
        function onNavigateBackRequested() {
            root.navigateBack();
        }
        function onNavigateForwardRequested() {
            root.navigateForward();
        }
        function onSpotlightRequested() {
            root.openSpotlight();
        }
        function onFavoriteRequested() {
            root.toggleCurrentFavorite();
        }
        function onShuffleRequested() {
            root.shuffleAllTracks();
        }
    }

    // Горячая клавиша Ctrl+Q для открытия/закрытия очереди воспроизведения
    Shortcut {
        sequence: "Ctrl+Q"
        onActivated: root.toggleQueueDrawer()
    }

    // Выход из полноэкранных оверлеев («Сейчас играет», Pulse Wrapped, режим фокуса) или закрытие очереди по Escape
    Shortcut {
        sequence: "Escape"
        enabled: (typeof pulseWrappedOverlay !== "undefined" && pulseWrappedOverlay.isOpen) || root.nowPlayingOpen || root.focusTrackKaraokeMode || root.queueDrawerOpen
        onActivated: {
            if (typeof pulseWrappedOverlay !== "undefined" && pulseWrappedOverlay.isOpen) {
                pulseWrappedOverlay.close();
            } else if (root.queueDrawerOpen) {
                root.queueDrawerOpen = false;
            } else if (root.nowPlayingOpen) {
                root.nowPlayingOpen = false;
            } else if (root.focusTrackKaraokeMode) {
                root.toggleFocusTrackKaraoke();
            }
        }
    }

    onClosing: (close) => {
        if (player.closeToTray) {
            close.accepted = false;
            root.hide();
        } else {
            // Сохраняем сессию с текущей позицией и статусом воспроизведения перед выходом
            player.saveSession();
            Qt.quit();
        }
    }

    // 0: Треки, 1: Альбомы, 2: Исполнители, 3: Папки
    property int currentSection: 9
    onCurrentSectionChanged: Qt.callLater(root.recordNavState)

    Shortcut { sequence: "Ctrl+1"; onActivated: root.currentSection = 9 }
    Shortcut { sequence: "Ctrl+2"; onActivated: root.currentSection = 0 }
    Shortcut { sequence: "Ctrl+3"; onActivated: root.currentSection = 1 }
    Shortcut { sequence: "Ctrl+4"; onActivated: root.currentSection = 2 }
    Shortcut { sequence: "Ctrl+5"; onActivated: root.currentSection = 8 }
    Shortcut { sequence: "Ctrl+6"; onActivated: root.currentSection = 10 }
    Shortcut { sequence: "Ctrl+7"; onActivated: root.currentSection = 11 }
    Shortcut { sequence: "Ctrl+8"; onActivated: root.currentSection = 6 }

    // История навигации для поддержки кнопок Назад / Вперёд (включая боковые кнопки мыши)
    property var navHistory: []
    property int navHistoryIndex: -1
    property bool isNavigatingHistory: false

    function currentNavState() {
        return {
            section: root.currentSection,
            nowPlaying: root.nowPlayingOpen,
            playlistId: (typeof playlistsPage !== "undefined" && playlistsPage && playlistsPage.selectedPlaylistId !== -1) ? playlistsPage.selectedPlaylistId : -1,
            playlistData: (typeof playlistsPage !== "undefined" && playlistsPage && playlistsPage.selectedPlaylistId !== -1) ? playlistsPage.selectedPlaylistData : null,
            albumId: (albumsPage && albumsPage.selectedAlbumId !== -1) ? albumsPage.selectedAlbumId : -1,
            albumData: (albumsPage && albumsPage.selectedAlbumId !== -1) ? albumsPage.selectedAlbumData : null,
            returnSection: albumsPage ? albumsPage.returnSection : -1,
            returnArtistId: albumsPage ? albumsPage.returnArtistId : -1,
            returnArtistData: albumsPage ? albumsPage.returnArtistData : null,
            artistId: (artistsPage && artistsPage.selectedArtistId !== -1) ? artistsPage.selectedArtistId : -1,
            artistData: (artistsPage && artistsPage.selectedArtistData) ? artistsPage.selectedArtistData : null,
            artistTab: artistsPage ? artistsPage.artistDetailTab : "albums",
            smartFilter: trackModel ? trackModel.smartFilter : "all",
            settingsCategory: (typeof settingsPage !== "undefined" && settingsPage) ? settingsPage.currentCategory : 0,
            spotifyTab: (typeof spotifyPage !== "undefined" && spotifyPage) ? spotifyPage.activeTab : 0,
            spotifyPreviewId: (typeof SpotifyManager !== "undefined" && SpotifyManager && SpotifyManager.urlPlaylistInfo && SpotifyManager.urlPlaylistInfo.id) ? SpotifyManager.urlPlaylistInfo.id : "",
            searchText: searchInput ? searchInput.text : ""
        };
    }

    function recordNavState() {
        if (root.isNavigatingHistory) return;
        var st = root.currentNavState();
        if (root.navHistory.length > 0 && root.navHistoryIndex >= 0 && root.navHistoryIndex < root.navHistory.length) {
            var top = root.navHistory[root.navHistoryIndex];
            if (top.section === st.section &&
                top.nowPlaying === st.nowPlaying &&
                top.playlistId === st.playlistId &&
                top.albumId === st.albumId &&
                top.artistId === st.artistId &&
                top.artistTab === st.artistTab &&
                top.smartFilter === st.smartFilter &&
                top.settingsCategory === st.settingsCategory &&
                top.spotifyTab === st.spotifyTab &&
                top.spotifyPreviewId === st.spotifyPreviewId &&
                top.searchText === st.searchText) {
                return;
            }
        }
        var newHist = root.navHistory.slice(0, root.navHistoryIndex + 1);
        newHist.push(st);
        if (newHist.length > 60) newHist.shift();
        root.navHistory = newHist;
        root.navHistoryIndex = root.navHistory.length - 1;
    }

    function applyNavState(st) {
        if (!st) return;
        root.isNavigatingHistory = true;
        try {
            if (st.nowPlaying !== undefined && root.nowPlayingOpen !== st.nowPlaying) {
                root.nowPlayingOpen = st.nowPlaying;
            }

            if (st.searchText !== undefined && searchInput && searchInput.text !== st.searchText) {
                searchInput.text = st.searchText;
            }

            if (st.smartFilter && trackModel && trackModel.smartFilter !== st.smartFilter) {
                trackModel.smartFilter = st.smartFilter;
            }

            // Переключаем раздел приложения
            root.currentSection = st.section;

            // Настраиваем категорию настроек
            if (st.settingsCategory !== undefined && typeof settingsPage !== "undefined" && settingsPage && settingsPage.currentCategory !== st.settingsCategory) {
                settingsPage.currentCategory = st.settingsCategory;
            }

            // Настраиваем состояние раздела артистов
            if (st.artistId !== undefined && st.artistId !== 0 && st.artistId !== -1 && artistsPage) {
                artistsPage.openArtistById(st.artistId, st.artistData);
                if (st.artistTab) artistsPage.artistDetailTab = st.artistTab;
            } else if (artistsPage && artistsPage.selectedArtistId !== -1) {
                if (st.section === 2) {
                    artistsPage.resetSelection();
                }
            }

            // Настраиваем состояние раздела альбомов
            if (st.albumId > 0 && albumsPage) {
                albumsPage.openAlbumById(st.albumId, st.albumData, st.returnSection, st.returnArtistId, st.returnArtistData);
            } else if (albumsPage && albumsPage.selectedAlbumId !== -1) {
                // Если остаёмся в разделе альбомов (st.section === 1), сразу сбрасываем выбор в сетку альбомов.
                // Если переходим в другой раздел (st.section !== 1), НЕ сбрасываем selectedAlbumId прямо сейчас,
                // чтобы во время 250мс затухания альбомов не проскакивала сетка всех альбомов!
                // Сброс выполнится автоматически по albumsPage.onOpacityChanged, когда opacity упадет до 0.
                if (st.section === 1) {
                    albumsPage.resetSelectionDirect();
                }
            }

            // Настраиваем состояние раздела плейлистов
            if (st.playlistId > 0 && typeof playlistsPage !== "undefined" && playlistsPage) {
                playlistsPage.openPlaylist(st.playlistId, st.playlistData);
            } else if (typeof playlistsPage !== "undefined" && playlistsPage && playlistsPage.selectedPlaylistId !== -1) {
                if (st.section === 10) {
                    playlistsPage.resetSelection();
                }
            }

            // Настраиваем состояние раздела Spotify
            if (st.section === 11) {
                if (typeof spotifyPage !== "undefined" && spotifyPage && st.spotifyTab !== undefined) {
                    spotifyPage.activeTab = st.spotifyTab;
                }
                if (!st.spotifyPreviewId && typeof SpotifyManager !== "undefined" && SpotifyManager && SpotifyManager.urlPlaylistInfo && SpotifyManager.urlPlaylistInfo.id) {
                    SpotifyManager.clearUrlPreview();
                }
            }
        } finally {
            Qt.callLater(() => {
                root.isNavigatingHistory = false;
            });
        }
    }

    // Вспомогательная функция разделения нескольких авторов (с защитой имён вроде Tyler, The Creator)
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

    // Универсальный переход к исполнителю: если найден в медиатеке — открывает локальную страницу,
    // если онлайн или не найден — ищет в Spotify
    function navigateToArtist(artistName, preferSpotify) {
        const name = (artistName || "").trim();
        if (!name) {
            root.showToast(qsTr("Неизвестный исполнитель"));
            return;
        }

        var isOnlineTrack = !!(player && (player.isOnline ||
                                          (player.currentFilePath && (player.currentFilePath.startsWith("online:") ||
                                                                      player.currentFilePath.startsWith("http://") ||
                                                                      player.currentFilePath.startsWith("https://")))));
        var isSpotify = (preferSpotify === true) || ((preferSpotify === undefined) && ((root.currentSection === 11) || isOnlineTrack));

        if (isSpotify) {
            root.recordNavState();
            root.currentSection = 11;
            if (typeof spotifyPage !== "undefined" && spotifyPage) {
                spotifyPage.openArtistSearch(name);
            }
            root.nowPlayingOpen = false;
            Qt.callLater(root.recordNavState);
            return;
        }

        const data = artistModel.getArtistByName(name);
        if (!data || data.id === undefined || data.id === null) {
            root.recordNavState();
            root.currentSection = 11;
            if (typeof spotifyPage !== "undefined" && spotifyPage) {
                spotifyPage.openArtistSearch(name);
            }
            root.nowPlayingOpen = false;
            Qt.callLater(root.recordNavState);
            return;
        }
        root.recordNavState();
        root.currentSection = 2;
        artistsPage.openArtistById(data.id, data);
        root.nowPlayingOpen = false;
        Qt.callLater(root.recordNavState);
    }

    // Универсальный переход к альбому: если найден в медиатеке — открывает локальный альбом,
    // если онлайн или не найден — ищет в Spotify
    function navigateToAlbum(albumName, artistName, trackId, preferSpotify) {
        const name = (albumName || "").trim();
        if (!name) {
            root.showToast(qsTr("Неизвестный альбом"));
            return;
        }

        var isOnlineTrack = !!(player && (player.isOnline ||
                                          (player.currentFilePath && (player.currentFilePath.startsWith("online:") ||
                                                                      player.currentFilePath.startsWith("http://") ||
                                                                      player.currentFilePath.startsWith("https://")))));
        var isSpotify = (preferSpotify === true) || ((preferSpotify === undefined) && ((root.currentSection === 11) || isOnlineTrack));

        if (isSpotify) {
            root.recordNavState();
            root.currentSection = 11;
            if (typeof SpotifyManager !== "undefined" && SpotifyManager) {
                SpotifyManager.searchSpotify(name);
            }
            root.nowPlayingOpen = false;
            Qt.callLater(root.recordNavState);
            return;
        }

        root.recordNavState();
        var data = (trackId && trackId > 0 && albumModel.getAlbumByTrackId)
            ? albumModel.getAlbumByTrackId(trackId)
            : null;
        if (!data || data.id === undefined || data.id === null) {
            data = albumModel.getAlbumByName(name, artistName || "");
        }
        if (!data || data.id === undefined || data.id === null) {
            root.currentSection = 11;
            if (typeof SpotifyManager !== "undefined" && SpotifyManager) {
                SpotifyManager.searchSpotify(name);
            }
            root.nowPlayingOpen = false;
            Qt.callLater(root.recordNavState);
            return;
        }
        root.currentSection = 1;
        albumsPage.openAlbumById(data.id, data, 0);
        root.nowPlayingOpen = false;
        Qt.callLater(root.recordNavState);
    }

    // Порядковый визуальный номер вкладки в боковом меню (для плавного направленного слайда при смене разделов)
    function sectionOrder(sec) {
        switch (sec) {
            case 9: return 0;  // Главная
            case 0: return 1;  // Треки
            case 8: return 2;  // Избранное
            case 10: return 3; // Плейлисты
            case 7: return 4;  // Плейлист дня
            case 1: return 5;  // Альбомы
            case 2: return 6;  // Исполнители
            case 3: return 7;  // Папки
            case 11: return 8; // Spotify Клиент
            case 5: return 9;  // Статистика
            case 6: return 10; // Настройки
            case 4: return 11; // Тексты (Focus mode)
            default: return sec;
        }
    }

    property real lastNavTime: 0

    function navigateBack() {
        var now = Date.now();
        if (now - root.lastNavTime < 180) return;
        root.lastNavTime = now;

        // Если открыт полноэкранный фокус караоке, выходим из него
        if (root.focusTrackKaraokeMode) {
            root.toggleFocusTrackKaraoke();
            return;
        }
        // Если открыт диалог выбора исполнителя в Spotify, закрываем его
        if (typeof spotifyPage !== "undefined" && spotifyPage && spotifyPage.isSelectArtistDialogOpen) {
            spotifyPage.closeSelectArtistDialog();
            return;
        }
        // Если открыты итоги Pulse Wrapped, закрываем их
        if (pulseWrappedOverlay && pulseWrappedOverlay.isOpen) {
            pulseWrappedOverlay.close();
            return;
        }
        // Если открыта выезжающая очередь, закрываем её
        if (root.queueDrawerOpen) {
            root.queueDrawerOpen = false;
            return;
        }
        // Навигация назад по стеку истории
        if (root.navHistoryIndex > 0) {
            root.navHistoryIndex--;
            root.applyNavState(root.navHistory[root.navHistoryIndex]);
            return;
        }
        // Если стек истории в начале, но открыт экран «Сейчас играет», закрываем его
        if (root.nowPlayingOpen) {
            root.nowPlayingOpen = false;
            return;
        }
        // Если активен поиск в библиотеке и мы уже в начале истории, очищаем его
        if (searchInput && searchInput.text.length > 0) {
            searchInput.text = "";
            return;
        }
        // Fallback внутри разделов, если стек пуст
        if (root.currentSection === 0 && trackModel && trackModel.smartFilter !== "all") {
            trackModel.smartFilter = "all";
            return;
        } else if (root.currentSection === 1 && albumsPage && albumsPage.selectedAlbumId !== -1) {
            if (albumsPage.returnSection !== -1) {
                var rSec = albumsPage.returnSection;
                var rArtId = albumsPage.returnArtistId;
                var rArtData = albumsPage.returnArtistData;
                root.currentSection = rSec;
                if (rSec === 2 && rArtId !== undefined && rArtId !== 0 && rArtId !== -1 && artistsPage) {
                    artistsPage.openArtistById(rArtId, rArtData);
                }
                albumsPage.resetSelectionDirect();
                root.recordNavState();
            } else {
                albumsPage.resetSelectionDirect();
            }
            return;
        } else if (root.currentSection === 2 && artistsPage && artistsPage.selectedArtistId !== -1) {
            artistsPage.resetSelection();
            return;
        } else if (root.currentSection === 6 && typeof settingsPage !== "undefined" && settingsPage && settingsPage.currentCategory !== 0) {
            settingsPage.currentCategory = 0;
            return;
        } else if (root.currentSection === 10 && typeof playlistsPage !== "undefined" && playlistsPage && playlistsPage.selectedPlaylistId !== -1) {
            playlistsPage.resetSelection();
            return;
        } else if (root.currentSection === 11) {
            if (typeof SpotifyManager !== "undefined" && SpotifyManager && SpotifyManager.urlPlaylistInfo && SpotifyManager.urlPlaylistInfo.id) {
                SpotifyManager.clearUrlPreview();
                return;
            }
            if (typeof spotifyPage !== "undefined" && spotifyPage && spotifyPage.activeTab !== 0) {
                spotifyPage.activeTab = 0;
                return;
            }
        }
    }

    function navigateForward() {
        var now = Date.now();
        if (now - root.lastNavTime < 180) return;
        root.lastNavTime = now;

        if (root.navHistoryIndex + 1 < root.navHistory.length) {
            root.navHistoryIndex++;
            root.applyNavState(root.navHistory[root.navHistoryIndex]);
        }
    }

    // Сворачиваемая боковая панель и карточка текущего трека (в стиле Spotify)
    property bool sidebarCollapsed: false
    property bool moreMenuPopupOpen: false
    property bool nowPlayingCollapsed: !player.hasTrack
    property bool nowPlayingOpen: false
    onNowPlayingOpenChanged: {
        if (nowPlayingOpen) moreMenuPopupOpen = false;
        if (!root.isNavigatingHistory) {
            Qt.callLater(root.recordNavState);
        }
    }

    // Выбранный альбом для детального просмотра (-1 = сетка альбомов)
    property int selectedAlbumId: -1
    property var selectedAlbumData: null

    // Выбранный исполнитель для детального просмотра (-1 = список исполнителей)
    property int selectedArtistId: -1
    property var selectedArtistData: null

    AudioPlayer {
        id: player
        objectName: "audioPlayer"
    }

    // Интеграция с Windows System Media Transport Controls (IslandApp, системный оверлей, медиакнопки)
    SmtcManager {
        id: smtcManager
        player: player
        window: root
    }

    IntegrationManager {
        id: integrationManager
        player: player
    }

    // Управление из превью на панели задач Windows (Taskbar Thumbnails - ITaskbarList3)
    TaskbarManager {
        id: taskbarManager
        player: player
        window: root
    }

    // WASAPI Exclusive Mode (Бит-в-бит прямой вывод для аудиофилов)
    WasapiManager {
        id: wasapiManager
        player: player
    }

    // Обработка событий аудиоплеера
    Connections {
        target: player
        function onCoverArtUrlChanged() {
            if (player.hasCover && player.coverArtUrl !== "") {
                PaletteExtractor.extractFromUrl(player.coverArtUrl);
            } else if (!player.hasCover) {
                PaletteExtractor.resetToDefault();
            }
        }
        function onTrackPlaybackError(filePath, errorString) {
            showToast(qsTr("Ошибка воспроизведения: %1").arg(errorString));
        }
    }

    // ================== ИКОНКА В СИСТЕМНОМ ТРЕЕ WINDOWS ==================
    Platform.SystemTrayIcon {
        id: trayIcon
        visible: true
        icon.source: "qrc:/qt/qml/MusicPlayer/resources/icon.png"
        tooltip: player.hasTrack ? (player.trackTitle + " — " + player.artist) : qsTr("Music Player")

        menu: Platform.Menu {
            Platform.MenuItem {
                text: root.visible ? qsTr("Свернуть в трей") : qsTr("Открыть окно плеера")
                onTriggered: {
                    if (root.visible) {
                        root.hide();
                    } else {
                        root.show();
                        root.raise();
                        root.requestActivate();
                    }
                }
            }

            Platform.MenuItem {
                text: root.isMiniPlayer ? qsTr("Обычный размер окна") : qsTr("Компактный мини-плеер")
                onTriggered: root.toggleMiniPlayer()
            }

            Platform.MenuSeparator {}

            Platform.MenuItem {
                text: player.isPlaying ? qsTr("Пауза") : qsTr("Воспроизведение")
                onTriggered: player.togglePlayPause()
            }

            Platform.MenuItem {
                text: qsTr("Следующий трек")
                enabled: player.hasTrack
                onTriggered: player.playNext()
            }

            Platform.MenuItem {
                text: qsTr("Предыдущий трек")
                enabled: player.hasTrack
                onTriggered: player.playPrevious()
            }

            Platform.MenuSeparator {}

            Platform.MenuItem {
                text: qsTr("Выход")
                onTriggered: {
                    player.stop();
                    player.saveSession();
                    Qt.quit();
                }
            }
        }

        onActivated: (reason) => {
            if (reason === Platform.SystemTrayIcon.Trigger || reason === Platform.SystemTrayIcon.DoubleClick) {
                if (root.visible) {
                    root.hide();
                } else {
                    root.show();
                    root.raise();
                    root.requestActivate();
                }
            }
        }
    }

    // ================== МУЛЬТИМЕДИЙНЫЕ КЛАВИШИ КЛАВИАТУРЫ ==================
    Shortcut {
        sequence: "Media Play"
        onActivated: player.play()
    }
    Shortcut {
        sequence: "Media Pause"
        onActivated: player.pause()
    }
    Shortcut {
        sequence: "Media Toggle Play Pause"
        onActivated: player.togglePlayPause()
    }
    Shortcut {
        sequence: "Media Next"
        onActivated: player.playNext()
    }
    Shortcut {
        sequence: "Media Previous"
        onActivated: player.playPrevious()
    }
    Shortcut {
        sequence: "Space"
        onActivated: {
            if (!searchInput.activeFocus && !(root.activeFocusItem && (root.activeFocusItem instanceof TextInput || root.activeFocusItem instanceof TextEdit))) {
                player.togglePlayPause();
            }
        }
    }
    Shortcut {
        sequence: "Ctrl+Right"
        onActivated: player.playNext()
    }
    Shortcut {
        sequence: "Ctrl+Left"
        onActivated: player.playPrevious()
    }
    Shortcut {
        sequence: "Ctrl+Up"
        onActivated: player.setVolume(Math.min(1.0, Math.round((player.volume + 0.02) * 50) / 50))
    }
    Shortcut {
        sequence: "Ctrl+Down"
        onActivated: player.setVolume(Math.max(0.0, Math.round((player.volume - 0.02) * 50) / 50))
    }
    Shortcut {
        sequence: "Ctrl+L"
        onActivated: root.toggleNowPlaying()
    }

    TrackListModel {
        id: trackModel
        onSmartFilterChanged: Qt.callLater(root.recordNavState)
    }

    TrackListModel { id: libraryTotals }
    AlbumListModel { id: albumTotals }

    TrackListModel {
        id: albumTrackModel
    }

    TrackListModel {
        id: artistTrackModel
    }

    AlbumListModel {
        id: artistAlbumModel
    }

    TrackListModel {
        id: favoriteTrackModel
        Component.onCompleted: showFavoriteTracks()
    }

    AlbumListModel {
        id: albumModel
    }

    ArtistListModel {
        id: artistModel
    }

    FolderModel {
        id: folderModel
    }

    LibraryScanner {
        id: scanner
        onIsScanningChanged: {
            if (!isScanning) {
                artistImageManager.fetchPhotosForAllArtists();
            }
        }
    }

    LyricsManager {
        id: lyricsManager
    }

    StatsManager {
        id: statsManager
    }

    PlaylistManager {
        id: playlistManager
    }

    ArtistImageManager {
        id: artistImageManager
        onArtistPhotoUpdated: (artistId, coverUri) => {
            if (root.selectedArtistId === artistId && root.selectedArtistData) {
                var d = Object.assign({}, root.selectedArtistData);
                d.coverUri = coverUri;
                d.hasPhoto = true;
                root.selectedArtistData = d;
            }
            if (artistsPage && artistsPage.selectedArtistId === artistId && artistsPage.selectedArtistData) {
                var d2 = Object.assign({}, artistsPage.selectedArtistData);
                d2.coverUri = coverUri;
                d2.hasPhoto = true;
                artistsPage.selectedArtistData = d2;
            }
        }
    }

    ArtistBioManager {
        id: artistBioManager
    }

    EqualizerManager {
        id: eqManager
        onPreampFactorChanged: (factor) => player.setPreampFactor(factor)
        onEqChanged: (enabled, preampDb, gains) => player.updateEqualizer(enabled, preampDb, gains)
        Component.onCompleted: {
            player.setPreampFactor(eqManager.effectivePreampFactor())
            player.updateEqualizer(eqManager.enabled, eqManager.preamp, eqManager.gainsList())
        }
    }

    SpatialAudioManager {
        id: spatialManager
    }

    WhisperGenerator {
        id: whisperGenerator
    }

    Connections {
        target: whisperGenerator
        function onGenerationFinished(lrcPath, success) {
            if (success) {
                root.showToast(qsTr("Караоке-текст успешно создан!"));
                if (lyricsManager && player && player.hasTrack && lrcPath !== "") {
                    lyricsManager.loadLrcFromFile("file:///" + lrcPath);
                }
            } else {
                root.showToast(whisperGenerator.statusText || qsTr("Не удалось сгенерировать текст песни"));
            }
        }
    }

    Connections {
        target: player
        function onCurrentFilePathChanged() {
            if (player.hasTrack) {
                lyricsManager.loadLyricsForTrack(
                    player.currentFilePath,
                    player.artist,
                    player.trackTitle,
                    player.album,
                    player.duration
                );
            } else {
                lyricsManager.clear();
            }
        }
        function onHasTrackChanged() {
            if (player.hasTrack && root.nowPlayingCollapsed) {
                root.nowPlayingCollapsed = false;
            } else if (!player.hasTrack) {
                lyricsManager.clear();
            }
        }
        function onPositionChanged(pos) {
            lyricsManager.updatePosition(pos);
        }
    }

    // Диалог выбора .lrc файла вручную
    FileDialog {
        id: lrcFileDialog
        title: qsTr("Выберите файл текста (.lrc)")
        nameFilters: [
            qsTr("Файлы текстов (*.lrc *.txt)"),
            qsTr("Все файлы (*.*)")
        ]
        fileMode: FileDialog.OpenFile
        onAccepted: lyricsManager.loadLrcFromFile(selectedFile)
    }

    // Диалог сохранения .lrc файла в произвольное место
    FileDialog {
        id: saveLrcFileDialog
        title: qsTr("Сохранить файл текста (.lrc)")
        nameFilters: [
            qsTr("Файлы текстов песен (*.lrc)"),
            qsTr("Все файлы (*.*)")
        ]
        fileMode: FileDialog.SaveFile
        defaultSuffix: "lrc"
        currentFolder: lyricsManager.suggestedFolderUrl
        currentFile: lyricsManager.suggestedFileUrl
        onAccepted: lyricsManager.saveLrcToFile(selectedFile)
    }

    // Диалог экспорта плейлиста в файл .m3u8
    FileDialog {
        id: exportPlaylistDialog
        title: qsTr("Экспорт плейлиста в .m3u8")
        nameFilters: [
            qsTr("Файлы плейлистов (*.m3u8 *.m3u)"),
            qsTr("Все файлы (*.*)")
        ]
        fileMode: FileDialog.SaveFile
        defaultSuffix: "m3u8"
        property int playlistIdToExport: 1
        property string suggestedFileName: "playlist.m3u8"
        currentFile: suggestedFileName
        onAccepted: {
            if (playlistManager.exportPlaylistToM3u(playlistIdToExport, selectedFile)) {
                root.showToast(qsTr("Плейлист успешно экспортирован в .m3u8!"));
            } else {
                root.showToast(qsTr("Не удалось экспортировать плейлист"));
            }
        }
    }

    // Диалог импорта плейлиста из файла .m3u8
    FileDialog {
        id: importPlaylistDialog
        title: qsTr("Импорт плейлиста из .m3u8 / .m3u")
        nameFilters: [
            qsTr("Файлы плейлистов (*.m3u8 *.m3u)"),
            qsTr("Все файлы (*.*)")
        ]
        fileMode: FileDialog.OpenFile
        onAccepted: {
            var newId = playlistManager.importPlaylistFromM3u(selectedFile);
            if (newId > 0) {
                root.showToast(qsTr("Плейлист успешно импортирован!"));
                if (typeof playlistsPage !== "undefined" && playlistsPage) {
                    playlistsPage.openPlaylist(newId, playlistManager.getPlaylistDetails(newId));
                    root.currentSection = 10;
                }
            } else {
                root.showToast(qsTr("Не удалось импортировать плейлист"));
            }
        }
    }

    Component.onCompleted: {
        Qt.callLater(root.recordNavState);
        if (folderModel.count > 0) {
            scanner.rescanAll();
        }
        artistImageManager.fetchPhotosForAllArtists();
        if (player.hasCover && player.coverArtUrl !== "") {
            PaletteExtractor.extractFromUrl(player.coverArtUrl);
        }
    }

    Component.onDestruction: {
        player.saveSession();
    }

    // Системный диалог выбора отдельного файла
    FileDialog {
        id: fileDialog
        title: qsTr("Выберите аудиофайл")
        nameFilters: [
            qsTr("Аудиофайлы (*.mp3 *.flac *.wav *.ogg *.m4a)"),
            qsTr("MP3 файлы (*.mp3)"),
            qsTr("FLAC файлы (*.flac)"),
            qsTr("WAV файлы (*.wav)"),
            qsTr("OGG файлы (*.ogg)"),
            qsTr("M4A файлы (*.m4a)"),
            qsTr("Все файлы (*.*)")
        ]
        fileMode: FileDialog.OpenFile
        onAccepted: player.openFile(selectedFile)
    }

    // Системный диалог выбора папки для библиотеки
    FolderDialog {
        id: folderDialog
        title: qsTr("Выберите папку с музыкой для добавления в библиотеку")
        onAccepted: {
            scanner.addFolder(selectedFolder);
        }
    }

    // Компонент пункта меню конкретного исполнителя для локального трека
    Component {
        id: localArtistItemComponent
        MenuItem {
            property string artistName: ""
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/person.svg"
            onTriggered: {
                trackContextMenu.close();
                root.navigateToArtist(artistName, false);
            }
        }
    }

    // ================== ГЛОБАЛЬНОЕ КОНТЕКСТНОЕ МЕНЮ ТРЕКА (ПКМ) ==================
    ExpressiveMenu {
        id: trackContextMenu
        property var targetTrack: null
        property var artistsList: []
        implicitWidth: 280
        transformOrigin: Item.TopLeft

        function updateArtistsSubMenu(arts) {
            while (localArtistSubMenu.count > 0) {
                localArtistSubMenu.removeItem(localArtistSubMenu.itemAt(0));
            }
            if (!arts || arts.length <= 1) return;
            for (var i = 0; i < arts.length; ++i) {
                var artName = arts[i];
                var mi = localArtistItemComponent.createObject(localArtistSubMenu, {
                    "text": artName,
                    "artistName": artName
                });
                if (mi) {
                    localArtistSubMenu.addItem(mi);
                }
            }
        }

        function openForTrack(trackData, arg1, arg2, arg3) {
            targetTrack = trackData;
            artistsList = root.splitArtists(trackData ? trackData.artist : "");
            updateArtistsSubMenu(artistsList);
            var overlayItem = Overlay.overlay || root.contentItem;
            // Если передан sourceItem и относительные координаты (x, y)
            if (arg1 && typeof arg1 === "object" && typeof arg2 === "number" && typeof arg3 === "number") {
                var pt = arg1.mapToItem(overlayItem, arg2, arg3);
                popup(overlayItem, pt.x, pt.y);
            } else if (typeof arg1 === "number" && typeof arg2 === "number") {
                popup(overlayItem, arg1, arg2);
            } else {
                popup();
            }
        }

        MenuItem {
            text: qsTr("Воспроизвести сейчас")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/play_arrow.svg"
            onTriggered: {
                if (!trackContextMenu.targetTrack) return;
                var tr = trackContextMenu.targetTrack;
                if (tr.filePath) {
                    player.playTrack(tr.filePath);
                    root.showToast(qsTr("Играет «%1»").arg(tr.title || qsTr("Трек")));
                }
            }
        }

        MenuItem {
            text: qsTr("Воспроизвести следующим")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/skip_next.svg"
            onTriggered: {
                if (!trackContextMenu.targetTrack) return;
                var tr = trackContextMenu.targetTrack;
                player.playNextInQueue(tr);
                root.showToast(qsTr("«%1» будет сыгран следующим").arg(tr.title || qsTr("Трек")));
            }
        }

        MenuItem {
            text: qsTr("Добавить в очередь")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/queue.svg"
            onTriggered: {
                if (!trackContextMenu.targetTrack) return;
                var tr = trackContextMenu.targetTrack;
                player.addToQueue(tr);
                root.showToast(qsTr("«%1» добавлен в очередь").arg(tr.title || qsTr("Трек")));
            }
        }

        MenuItem {
            text: qsTr("Сейчас играет · Текст песни")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/lyrics.svg"
            onTriggered: {
                if (!trackContextMenu.targetTrack) return;
                var tr = trackContextMenu.targetTrack;
                if (tr.filePath) {
                    player.playTrack(tr.filePath);
                }
                root.nowPlayingOpen = true;
                nowPlayingOverlay.showLyrics = true;
            }
        }

        MenuSeparator {
            contentItem: Rectangle {
                implicitHeight: 1
                color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
            }
        }

        // Избранное / Любимые треки
        MenuItem {
            text: (trackContextMenu.targetTrack && trackContextMenu.targetTrack.rating === 1)
                  ? qsTr("Удалить из любимых")
                  : qsTr("Добавить в любимые треки")
            icon.source: (trackContextMenu.targetTrack && trackContextMenu.targetTrack.rating === 1)
                  ? "qrc:/qt/qml/MusicPlayer/resources/icons/favorite_border.svg"
                  : "qrc:/qt/qml/MusicPlayer/resources/icons/favorite.svg"
            onTriggered: {
                if (!trackContextMenu.targetTrack || !trackContextMenu.targetTrack.filePath) return;
                var tr = trackContextMenu.targetTrack;
                var newRating = (tr.rating === 1) ? 0 : 1;
                player.setTrackRating(tr.filePath, newRating);
                tr.rating = newRating;
                root.showToast(newRating === 1 ? qsTr("Добавлено в любимые треки") : qsTr("Удалено из любимых"));
            }
        }

        // Пункт «Перейти к исполнителю»: если один автор
        MenuItem {
            id: localSingleArtistMenuItem
            visible: !trackContextMenu.artistsList || trackContextMenu.artistsList.length <= 1
            text: {
                var arts = trackContextMenu.artistsList;
                var singleName = (arts && arts.length === 1) ? arts[0] : (trackContextMenu.targetTrack ? trackContextMenu.targetTrack.artist : "");
                var disp = (singleName || "").trim();
                if (disp.length > 28) {
                    disp = disp.substring(0, 26) + "…";
                }
                return disp ? qsTr("Перейти к исполнителю: %1").arg(disp) : qsTr("Перейти к исполнителю");
            }
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/person.svg"
            onTriggered: {
                if (!trackContextMenu.targetTrack) return;
                var arts = trackContextMenu.artistsList;
                var singleName = (arts && arts.length === 1) ? arts[0] : (trackContextMenu.targetTrack.artist || "");
                root.navigateToArtist(singleName, false);
            }
        }

        // Если авторов несколько — каскадное подменю с выбором
        ExpressiveMenu {
            id: localArtistSubMenu
            title: qsTr("Перейти к исполнителю")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/person.svg"
            visible: trackContextMenu.artistsList && trackContextMenu.artistsList.length > 1
        }

        // Переход к альбому
        MenuItem {
            id: localAlbumMenuItem
            visible: !!(trackContextMenu.targetTrack && trackContextMenu.targetTrack.album && trackContextMenu.targetTrack.album.trim().length > 0)
            text: {
                var alb = trackContextMenu.targetTrack ? (trackContextMenu.targetTrack.album || "").trim() : "";
                if (alb.length > 28) {
                    alb = alb.substring(0, 26) + "…";
                }
                return alb ? qsTr("Перейти к альбому: %1").arg(alb) : qsTr("Перейти к альбому");
            }
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/album.svg"
            onTriggered: {
                if (!trackContextMenu.targetTrack) return;
                var tr = trackContextMenu.targetTrack;
                root.navigateToAlbum(tr.album, tr.artist, tr.id, false);
            }
        }

        MenuSeparator {
            contentItem: Rectangle {
                implicitHeight: 1
                color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
            }
        }

        MenuItem {
            text: qsTr("Добавить в плейлист...")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/playlist_add.svg"
            onTriggered: {
                if (trackContextMenu.targetTrack) {
                    addToPlaylistDialog.trackToAdd = trackContextMenu.targetTrack;
                    addToPlaylistDialog.open();
                }
            }
        }

        MenuSeparator {
            contentItem: Rectangle {
                implicitHeight: 1
                color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
            }
        }

        MenuItem {
            text: qsTr("Показать в Проводнике")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/folder.svg"
            onTriggered: {
                if (trackContextMenu.targetTrack && trackContextMenu.targetTrack.filePath) {
                    player.showInExplorer(trackContextMenu.targetTrack.filePath);
                }
            }
        }

        MenuItem {
            text: qsTr("Свойства файла...")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/audio_file.svg"
            onTriggered: {
                if (trackContextMenu.targetTrack && trackContextMenu.targetTrack.filePath) {
                    propertiesDialog.trackData = player.getTrackProperties(trackContextMenu.targetTrack.filePath);
                    propertiesDialog.open();
                }
            }
        }

        MenuItem {
            text: qsTr("Редактировать теги...")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/edit.svg"
            onTriggered: {
                if (trackContextMenu.targetTrack && trackContextMenu.targetTrack.filePath) {
                    root.openTagEditorForTrack(trackContextMenu.targetTrack.filePath);
                }
            }
        }

        MenuSeparator {
            contentItem: Rectangle {
                implicitHeight: 1
                color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
            }
        }

        MenuItem {
            text: qsTr("Удалить трек...")
            icon.source: "qrc:/qt/qml/MusicPlayer/resources/icons/delete.svg"
            onTriggered: {
                if (trackContextMenu.targetTrack) {
                    deleteTrackDialog.targetTrack = trackContextMenu.targetTrack;
                    deleteTrackDialog.open();
                }
            }
        }
    }

    // Диалог подтверждения удаления трека
    Dialog {
        id: deleteTrackDialog
        property var targetTrack: null

        anchors.centerIn: parent
        modal: true
        width: 440
        header: null
        footer: null

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(140); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: Theme.duration(140); easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: Rectangle {
            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.96)
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
            border.width: 1
            radius: Theme.radiusLarge
        }

        contentItem: ColumnLayout {
            spacing: 16

            RowLayout {
                spacing: 14
                Rectangle {
                    Layout.preferredWidth: 42
                    Layout.preferredHeight: 42
                    radius: 21
                    color: Qt.rgba(255/255, 82/255, 82/255, 0.16)
                    Icon {
                        anchors.centerIn: parent
                        name: "delete"
                        size: 22
                        color: "#FF5252"
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: qsTr("Удалить трек")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeTitle
                        font.bold: true
                        color: Theme.textPrimary
                    }
                    Text {
                        text: deleteTrackDialog.targetTrack ? ((deleteTrackDialog.targetTrack.artist || qsTr("Неизвестный исполнитель")) + " — " + (deleteTrackDialog.targetTrack.title || qsTr("Трек"))) : ""
                        font.pixelSize: Theme.fontSizeCaption
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }

            Text {
                text: qsTr("Вы действительно хотите удалить этот трек из медиатеки?")
                font.pixelSize: Theme.fontSizeBody
                color: Theme.textPrimary
            }

            // Чекбокс удаления файла в корзину Windows
            RowLayout {
                spacing: 8
                CheckBox {
                    id: deleteDiskCheck
                    checked: false
                }
                Text {
                    text: qsTr("Также удалить файл с диска (в корзину Windows)")
                    font.pixelSize: Theme.fontSizeCaption
                    color: Theme.textSecondary
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: deleteDiskCheck.checked = !deleteDiskCheck.checked
                    }
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 10

                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("Отмена")
                    onClicked: deleteTrackDialog.close()
                }

                ExpressiveButton {
                    variant: "filled"
                    text: qsTr("Удалить")
                    onClicked: {
                        if (deleteTrackDialog.targetTrack) {
                            var tr = deleteTrackDialog.targetTrack;
                            var tId = tr.id !== undefined ? tr.id : (tr.trackId !== undefined ? tr.trackId : 0);
                            var ok = false;
                            if (tId > 0) {
                                ok = player.deleteTrack(tId, deleteDiskCheck.checked);
                            }
                            if (ok) {
                                root.showToast(deleteDiskCheck.checked 
                                    ? qsTr("Трек удалён из медиатеки и отправлен в корзину")
                                    : qsTr("Трек удалён из медиатеки"));
                            }
                        }
                        deleteTrackDialog.close();
                    }
                }
            }
        }
    }

    // Диалог редактирования тегов через TagLib
    Dialog {
        id: tagEditorDialog
        property string filePath: ""
        property string editTitle: ""
        property string editArtist: ""
        property string editAlbum: ""
        property string editYear: ""
        property string editGenre: ""
        property string editTrackNumber: ""

        title: qsTr("Редактирование аудиотегов")
        anchors.centerIn: parent
        modal: true
        width: 440
        standardButtons: Dialog.Save | Dialog.Cancel

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(140); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: Theme.duration(140); easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: Rectangle {
            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.92)
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
            border.width: 1
            radius: Theme.radiusLarge

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Theme.radiusLarge - 1
                color: "transparent"
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(255, 255, 255, 0.35)
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 10

            Text {
                text: qsTr("Файл: %1").arg(tagEditorDialog.filePath.split("/").pop().split("\\").pop())
                font.pixelSize: Theme.fontCaption
                color: Theme.textSecondary
                elide: Text.ElideMiddle
                Layout.fillWidth: true
            }

            GridLayout {
                columns: 2
                columnSpacing: 12
                rowSpacing: 8
                Layout.fillWidth: true

                Text { text: qsTr("Название:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagTitleInput
                    text: tagEditorDialog.editTitle
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                    background: Rectangle { color: Theme.surfaceVariant; radius: 4; border.color: tagTitleInput.activeFocus ? Theme.accent : Theme.borderLight }
                }

                Text { text: qsTr("Исполнитель:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagArtistInput
                    text: tagEditorDialog.editArtist
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                    background: Rectangle { color: Theme.surfaceVariant; radius: 4; border.color: tagArtistInput.activeFocus ? Theme.accent : Theme.borderLight }
                }

                Text { text: qsTr("Альбом:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagAlbumInput
                    text: tagEditorDialog.editAlbum
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                    background: Rectangle { color: Theme.surfaceVariant; radius: 4; border.color: tagAlbumInput.activeFocus ? Theme.accent : Theme.borderLight }
                }

                Text { text: qsTr("Год:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagYearInput
                    validator: IntValidator { bottom: 0; top: 9999 }
                    Accessible.name: qsTr("Год выпуска")
                    text: tagEditorDialog.editYear
                    color: Theme.textPrimary
                    Layout.preferredWidth: 100
                    background: Rectangle { color: Theme.surfaceVariant; radius: 4; border.color: tagYearInput.activeFocus ? Theme.accent : Theme.borderLight }
                }

                Text { text: qsTr("Жанр:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagGenreInput
                    text: tagEditorDialog.editGenre
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                    background: Rectangle { color: Theme.surfaceVariant; radius: 4; border.color: tagGenreInput.activeFocus ? Theme.accent : Theme.borderLight }
                }

                Text { text: qsTr("Номер трека:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagTrackNumInput
                    validator: IntValidator { bottom: 0; top: 9999 }
                    Accessible.name: qsTr("Номер трека")
                    text: tagEditorDialog.editTrackNumber
                    color: Theme.textPrimary
                    Layout.preferredWidth: 100
                    background: Rectangle { color: Theme.surfaceVariant; radius: 4; border.color: tagTrackNumInput.activeFocus ? Theme.accent : Theme.borderLight }
                }
            }
        }

        onAccepted: {
            var y = parseInt(tagYearInput.text) || 0;
            var num = parseInt(tagTrackNumInput.text) || 0;
            var ok = player.updateTrackTags(
                tagEditorDialog.filePath,
                tagTitleInput.text,
                tagArtistInput.text,
                tagAlbumInput.text,
                y,
                tagGenreInput.text,
                num
            );
            if (ok) {
                showToast(qsTr("Теги сохранены в аудиофайл"));
            } else {
                showToast(qsTr("Не удалось записать теги. Проверьте доступ к файлу и его формат."));
            }
        }
    }

    // Диалог добавления трека в плейлист
    Dialog {
        id: addToPlaylistDialog
        property var trackToAdd: null
        title: qsTr("Добавить в плейлист")
        anchors.centerIn: parent
        modal: true
        width: 360
        standardButtons: Dialog.Close

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(140); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: Theme.duration(140); easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: Rectangle {
            color: Theme.isDark ? "#202024" : Theme.surface
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
            border.width: 1
            radius: Theme.radiusLarge

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Theme.radiusLarge - 1
                color: "transparent"
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(255, 255, 255, 0.35)
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 12

            Text {
                text: addToPlaylistDialog.trackToAdd ? (addToPlaylistDialog.trackToAdd.title || "") : ""
                font.pixelSize: Theme.fontBody
                font.bold: true
                color: Theme.textPrimary
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            // Быстрое создание нового плейлиста
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TextField {
                    id: newPlaylistInput
                    placeholderText: qsTr("Имя нового плейлиста...")
                    Layout.fillWidth: true
                    color: Theme.textPrimary
                    background: Rectangle {
                        color: Theme.surfaceVariant
                        radius: Theme.radiusSmall
                        border.color: newPlaylistInput.activeFocus ? Theme.accent : Theme.borderLight
                    }
                }

                ExpressiveButton {
                    variant: "filled"
                    text: qsTr("Создать")
                    enabled: newPlaylistInput.text.trim().length > 0
                    onClicked: {
                        var newId = playlistManager.createPlaylist(newPlaylistInput.text.trim());
                        if (newId > 0 && addToPlaylistDialog.trackToAdd && addToPlaylistDialog.trackToAdd.id > 0) {
                            playlistManager.addTrackToPlaylist(newId, addToPlaylistDialog.trackToAdd.id);
                        }
                        newPlaylistInput.text = "";
                        addToPlaylistDialog.close();
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Theme.divider
            }

            Text {
                text: qsTr("Существующие плейлисты:")
                font.pixelSize: Theme.fontCaption
                color: Theme.textSecondary
            }

            ListView {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(200, Math.max(40, count * 36))
                clip: true
                model: playlistManager.allPlaylists

                delegate: Rectangle {
                    width: parent ? parent.width : 300
                    height: 34
                    radius: Theme.radiusSmall
                    color: plItemMouse.containsMouse ? Theme.surfaceHover : "transparent"

                    MouseArea {
                        id: plItemMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (addToPlaylistDialog.trackToAdd && addToPlaylistDialog.trackToAdd.id > 0) {
                                playlistManager.addTrackToPlaylist(modelData.id, addToPlaylistDialog.trackToAdd.id);
                            }
                            addToPlaylistDialog.close();
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8

                        Text {
                            text: (modelData.name || "")
                            font.pixelSize: Theme.fontBody
                            color: Theme.textPrimary
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }

                        Text {
                            text: qsTr("%1 тр.").arg(modelData.trackCount || 0)
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textTertiary
                        }
                    }
                }
            }
        }
    }

    // Диалог детальных свойств аудиофайла
    Dialog {
        id: propertiesDialog
        property var trackData: null
        title: qsTr("Свойства аудиофайла")
        anchors.centerIn: parent
        modal: true
        width: Math.min(580, root.width - 32)
        padding: 20

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(140); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: Theme.duration(140); easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.65)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: Rectangle {
            color: Theme.isDark ? "#202024" : Theme.surface
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
            border.width: 1
            radius: Theme.radiusLarge

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Theme.radiusLarge - 1
                color: "transparent"
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(255, 255, 255, 0.35)
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                spacing: 12
                Layout.fillWidth: true

                Rectangle {
                    width: 50
                    height: 50
                    radius: Theme.radiusMedium
                    color: Theme.surfaceVariant
                    border.color: Theme.borderLight
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: propertiesDialog.trackData ? (propertiesDialog.trackData.format || "MP3") : qsTr("Аудио")
                        font.pixelSize: 14
                        font.bold: true
                        color: Theme.accent
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: propertiesDialog.trackData ? (propertiesDialog.trackData.title || "") : ""
                        font.pixelSize: Theme.fontSubtitle
                        font.bold: true
                        color: Theme.textPrimary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: propertiesDialog.trackData ? (propertiesDialog.trackData.artist || qsTr("Неизвестный исполнитель")) : ""
                        font.pixelSize: Theme.fontBody
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Theme.divider
            }

            GridLayout {
                columns: 2
                columnSpacing: 16
                rowSpacing: 6
                Layout.fillWidth: true

                Text { text: qsTr("Альбом:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                Text { text: propertiesDialog.trackData ? (propertiesDialog.trackData.album || "—") : "—"; color: Theme.textPrimary; font.pixelSize: Theme.fontCaption; elide: Text.ElideRight; Layout.fillWidth: true }

                Text { text: qsTr("Длительность:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                Text { text: propertiesDialog.trackData ? (propertiesDialog.trackData.durationText || "—") : "—"; color: Theme.textPrimary; font.pixelSize: Theme.fontCaption }

                Text { text: qsTr("Формат / Битрейт:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                Text { text: propertiesDialog.trackData ? (propertiesDialog.trackData.format + "  •  " + propertiesDialog.trackData.bitrate) : "—"; color: Theme.textPrimary; font.pixelSize: Theme.fontCaption }

                Text { text: qsTr("Частота / Каналы:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                Text { text: propertiesDialog.trackData ? (propertiesDialog.trackData.sampleRate + "  •  " + propertiesDialog.trackData.channels) : "—"; color: Theme.textPrimary; font.pixelSize: Theme.fontCaption }

                Text { text: qsTr("Размер файла:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                Text { text: propertiesDialog.trackData ? (propertiesDialog.trackData.fileSizeText || "—") : "—"; color: Theme.textPrimary; font.pixelSize: Theme.fontCaption }

                Text { text: qsTr("Изменён:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                Text { text: propertiesDialog.trackData ? (propertiesDialog.trackData.lastModified || "—") : "—"; color: Theme.textPrimary; font.pixelSize: Theme.fontCaption }

                Text { text: qsTr("Путь к файлу:"); color: Theme.textTertiary; font.pixelSize: Theme.fontCaption }
                TextEdit {
                    text: propertiesDialog.trackData ? (propertiesDialog.trackData.filePath || "") : ""
                    color: Theme.textSecondary
                    font.pixelSize: Theme.fontCaption
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.WrapAnywhere
                    Layout.fillWidth: true
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Theme.divider
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                ExpressiveButton {
                    variant: "tonal"
                    iconName: "edit"
                    text: qsTr("Редактировать теги...")
                    onClicked: {
                        if (propertiesDialog.trackData && propertiesDialog.trackData.filePath) {
                            var pPath = propertiesDialog.trackData.filePath;
                            propertiesDialog.close();
                            root.openTagEditorForTrack(pPath);
                        }
                    }
                }

                ExpressiveButton {
                    variant: "tonal"
                    iconName: "folder_open"
                    text: qsTr("Открыть в Проводнике")
                    onClicked: {
                        if (propertiesDialog.trackData && propertiesDialog.trackData.filePath) {
                            player.showInExplorer(propertiesDialog.trackData.filePath);
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                ExpressiveButton {
                    variant: "filled"
                    text: qsTr("Закрыть")
                    onClicked: propertiesDialog.close()
                }
            }
        }
    }

    // Диалог подтверждения очистки истории прослушиваний
    Dialog {
        id: clearStatsConfirmDialog
        anchors.centerIn: parent
        modal: true
        dim: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutBack; easing.overshoot: 1.1 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(140); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.94; duration: Theme.duration(140); easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.55)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: Rectangle {
            implicitWidth: 380
            implicitHeight: 160
            radius: Theme.radiusCard
            color: Theme.isDark ? "#202024" : Theme.surface
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
            border.width: 1

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Theme.radiusCard - 1
                color: "transparent"
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(255, 255, 255, 0.35)
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 16

            Text {
                text: qsTr("Очистить историю?")
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.fontHeader
                font.bold: true
                color: Theme.textPrimary
            }

            Text {
                text: qsTr("Вы действительно хотите удалить все записи о прослушиваниях треков?\nОценки «Нравится/Не нравится» сохранятся.")
                font.pixelSize: Theme.fontBody
                color: Theme.textSecondary
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 10

                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("Отмена")
                    onClicked: clearStatsConfirmDialog.close()
                }

                ExpressiveButton {
                    variant: "filled"
                    text: qsTr("Очистить")
                    onClicked: {
                        statsManager.clearHistory();
                        clearStatsConfirmDialog.close();
                    }
                }
            }
        }
    }

    // Диалоговое окно эквалайзера с пресетами и регуляторами частот
    Dialog {
        id: equalizerDialog
        anchors.centerIn: parent
        modal: true
        dim: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        width: 580

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.94; to: 1.0; duration: Theme.duration(200); easing.type: Easing.OutBack; easing.overshoot: 1.08 }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: Theme.duration(140); easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1.0; to: 0.95; duration: Theme.duration(140); easing.type: Easing.InCubic }
            }
        }
        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.6)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: Rectangle {
            radius: Theme.radiusCard
            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.96)
            border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
            border.width: 1

            // Двойной контур в стиле Fluent / Material 3
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Theme.radiusCard - 1
                color: "transparent"
                border.color: Theme.isDark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(255, 255, 255, 0.35)
                border.width: 1
            }
        }

        contentItem: ColumnLayout {
            spacing: 16

            // Верхняя плашка: Иконка + Заголовок + Переключатель Вкл/Выкл + Кнопка закрытия
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    width: 36
                    height: 36
                    radius: Theme.radiusMedium
                    color: eqManager.enabled ? Theme.accentDim : Theme.surfaceVariant
                    border.color: eqManager.enabled ? Theme.accent : Theme.borderLight
                    border.width: 1

                    AppIcon {
                        anchors.centerIn: parent
                        name: "bar_chart"
                        size: 20
                        iconColor: eqManager.enabled ? Theme.accent : Theme.textSecondary
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: qsTr("Эквалайзер")
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.fontTitle
                        font.bold: true
                        color: Theme.textPrimary
                    }

                    Text {
                        text: eqManager.enabled
                            ? qsTr("Активен: %1 • Предусиление: %2 дБ").arg(eqManager.currentPreset).arg(eqManager.preamp >= 0 ? "+" + eqManager.preamp.toFixed(1) : eqManager.preamp.toFixed(1))
                            : qsTr("Выключен (звук воспроизводится без изменений)")
                        font.pixelSize: Theme.fontCaption
                        color: eqManager.enabled ? Theme.accent : Theme.textTertiary
                    }
                }

                // Переключатель ВКЛ / ВЫКЛ
                Switch {
                    id: eqSwitch
                    checked: eqManager.enabled
                    onToggled: eqManager.enabled = checked
                }

                // Кнопка закрытия окна
                IconButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    iconSize: 18
                    iconName: "close"
                    onClicked: equalizerDialog.close()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Theme.divider
            }

            // Быстрые пресеты звучания
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                opacity: eqManager.enabled ? 1.0 : 0.4
                enabled: eqManager.enabled
                Behavior on opacity { NumberAnimation { duration: Theme.duration(150) } }

                Text {
                    text: qsTr("Пресеты звучания:")
                    font.pixelSize: Theme.fontCaption
                    font.bold: true
                    color: Theme.textSecondary
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: eqManager.presets

                        delegate: Rectangle {
                            id: presetChip
                            width: chipText.implicitWidth + 18
                            height: 28
                            radius: 14
                            color: eqManager.currentPreset === modelData
                                ? Theme.accent
                                : (chipMouse.containsMouse ? Theme.surfaceHover : Theme.surfaceVariant)
                            border.color: eqManager.currentPreset === modelData ? Theme.accent : Theme.borderLight
                            border.width: 1

                            scale: chipMouse.pressed ? 0.95 : (chipMouse.containsMouse ? 1.02 : 1.0)
                            Behavior on scale { NumberAnimation { duration: Theme.duration(100) } }
                            Behavior on color { ColorAnimation { duration: Theme.duration(120) } }

                            MouseArea {
                                id: chipMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: eqManager.setPreset(modelData)
                            }

                            Text {
                                id: chipText
                                anchors.centerIn: parent
                                text: modelData
                                font.pixelSize: 11
                                font.bold: eqManager.currentPreset === modelData
                                color: eqManager.currentPreset === modelData ? Theme.textOnAccent : Theme.textPrimary
                            }
                        }
                    }
                }
            }

            // Полосы частот эквалайзера (5 полос)
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 185
                radius: Theme.radiusMedium
                color: Theme.surfaceVariant
                border.color: Theme.borderLight
                border.width: 1
                opacity: eqManager.enabled ? 1.0 : 0.4
                enabled: eqManager.enabled
                Behavior on opacity { NumberAnimation { duration: Theme.duration(150) } }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 12

                    Repeater {
                        model: eqManager.bands

                        delegate: ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 4

                            // Значение дБ
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: (modelData.gain > 0 ? "+" : "") + Number(modelData.gain).toFixed(1) + " dB"
                                font.pixelSize: 10
                                font.bold: true
                                color: modelData.gain !== 0 ? Theme.accent : Theme.textTertiary
                            }

                            // Вертикальный слайдер
                            Slider {
                                id: bandSlider
                                Layout.alignment: Qt.AlignHCenter
                                Layout.fillHeight: true
                                Layout.preferredWidth: 32
                                implicitWidth: 32
                                orientation: Qt.Vertical
                                from: 12.0
                                to: -12.0
                                stepSize: 0.5
                                value: modelData.gain
                                onMoved: eqManager.setBandGain(index, value)

                                HoverHandler {
                                    cursorShape: Qt.PointingHandCursor
                                }

                                WheelHandler {
                                    target: bandSlider
                                    onWheel: (wheel) => {
                                        var step = 0.5;
                                        var delta = (wheel.angleDelta.y > 0) ? step : -step;
                                        var newGain = Math.max(-12.0, Math.min(12.0, modelData.gain + delta));
                                        eqManager.setBandGain(index, newGain);
                                    }
                                }

                                background: Rectangle {
                                    implicitWidth: 4
                                    x: bandSlider.leftPadding + bandSlider.availableWidth / 2 - width / 2
                                    y: bandSlider.topPadding
                                    width: 4
                                    height: bandSlider.availableHeight
                                    radius: 2
                                    color: Theme.sliderGroove

                                    // Отметка нулевого уровня
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 10
                                        height: 1
                                        color: Theme.textTertiary
                                        opacity: 0.5
                                    }
                                }

                                handle: Rectangle {
                                    implicitWidth: 16
                                    implicitHeight: 16
                                    x: bandSlider.leftPadding + bandSlider.availableWidth / 2 - width / 2
                                    y: bandSlider.topPadding + bandSlider.visualPosition * (bandSlider.availableHeight - height)
                                    width: 16
                                    height: 16
                                    radius: 8
                                    color: bandSlider.hovered ? Theme.textOnAccent : Theme.accent
                                    border.color: Theme.isDark ? Qt.rgba(0,0,0,0.3) : Qt.rgba(1,1,1,0.5)
                                    border.width: 1
                                    scale: bandSlider.pressed ? 1.15 : (bandSlider.hovered ? 1.08 : 1.0)
                                    Behavior on scale { NumberAnimation { duration: Theme.duration(100) } }
                                }
                            }

                            // Частота
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.freq
                                font.pixelSize: 11
                                font.bold: true
                                color: Theme.textPrimary
                            }

                            // Название диапазона
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.label
                                font.pixelSize: 9
                                color: Theme.textTertiary
                            }
                        }
                    }
                }
            }

            // Ползунок предусиления (Preamp)
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                opacity: eqManager.enabled ? 1.0 : 0.4
                enabled: eqManager.enabled
                Behavior on opacity { NumberAnimation { duration: Theme.duration(150) } }

                Text {
                    text: qsTr("Предусиление (Preamp):")
                    font.pixelSize: Theme.fontCaption
                    color: Theme.textSecondary
                }

                Slider {
                    id: preampSlider
                    Layout.fillWidth: true
                    implicitHeight: 28
                    from: -6.0
                    to: 6.0
                    stepSize: 0.5
                    value: eqManager.preamp
                    onMoved: eqManager.preamp = value

                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                    }

                    WheelHandler {
                        target: preampSlider
                        onWheel: (wheel) => {
                            var step = 0.5;
                            var delta = (wheel.angleDelta.y > 0) ? step : -step;
                            var newPreamp = Math.max(-6.0, Math.min(6.0, eqManager.preamp + delta));
                            eqManager.preamp = newPreamp;
                        }
                    }

                    background: Rectangle {
                        x: preampSlider.leftPadding
                        y: preampSlider.topPadding + preampSlider.availableHeight / 2 - height / 2
                        width: preampSlider.availableWidth
                        height: 4
                        radius: 2
                        color: Theme.sliderGroove

                        Rectangle {
                            width: preampSlider.visualPosition * parent.width
                            height: parent.height
                            radius: 2
                            color: Theme.accent
                        }
                    }

                    handle: Rectangle {
                        implicitWidth: 16
                        implicitHeight: 16
                        x: preampSlider.leftPadding + preampSlider.visualPosition * (preampSlider.availableWidth - width)
                        y: preampSlider.topPadding + preampSlider.availableHeight / 2 - height / 2
                        width: 16
                        height: 16
                        radius: 8
                        color: preampSlider.hovered ? Theme.textOnAccent : Theme.accent
                    }
                }

                Text {
                    text: (eqManager.preamp >= 0 ? "+" : "") + eqManager.preamp.toFixed(1) + " dB"
                    font.pixelSize: Theme.fontCaption
                    font.bold: true
                    color: eqManager.preamp !== 0 ? Theme.accent : Theme.textTertiary
                    Layout.preferredWidth: 48
                    horizontalAlignment: Text.AlignRight
                }
            }

            // Нижняя панель действий
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4

                ExpressiveButton {
                    variant: "tonal"
                    iconName: "restart_alt"
                    text: qsTr("Сбросить всё (Flat)")
                    onClicked: {
                        eqManager.resetToFlat();
                        eqManager.preamp = 0.0;
                    }
                }

                Item { Layout.fillWidth: true }

                ExpressiveButton {
                    variant: "filled"
                    iconName: "check"
                    text: qsTr("Готово")
                    onClicked: equalizerDialog.close()
                }
            }
        }
    }

    // ================== ФОНОВЫЙ КОНТЕНТ (ПОДЛОЖКА ДЛЯ LIQUID GLASS ПАНЕЛЕЙ) ==================
    Item {
        id: pageContent
        anchors.fill: parent
        visible: !root.isMiniPlayer

        AmbientBackdrop {
            id: appBackdrop
            anchors.fill: parent
            player: player
            z: -2
            Component.onCompleted: Theme.backdropItem = appBackdrop
        }

        // Мягкий эмбиент-градиент от цвета обложки (PixelPlayer ambient backdrop glow)
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            z: -1

            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: parent.height * 0.7
                gradient: Gradient {
                    GradientStop {
                        position: 0.0
                        color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                    }
                    GradientStop {
                        position: 0.55
                        color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.04)
                    }
                    GradientStop {
                        position: 1.0
                        color: "transparent"
                    }
                }
            }
        }

        // Общий затемняющий слой для превосходной читаемости белого текста поверх обложки (вместо тёмного контейнера)
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.25)
            z: -1
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 12

        // ================== ВЕРХНЯЯ ПАНЕЛЬ ==================
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            // Глобальный хоткей Ctrl+F для быстрого перехода к поиску
            Shortcut {
                sequences: [StandardKey.Find, "Ctrl+F"]
                onActivated: {
                    searchInput.forceActiveFocus();
                    searchInput.selectAll();
                }
            }

            // Кнопки навигации назад и вперёд по истории
            Row {
                spacing: 4
                Layout.alignment: Qt.AlignVCenter

                IconButton {
                    iconName: "arrow_back"
                    iconSize: 18
                    tooltipText: qsTr("Назад (Боковая кнопка мыши / Alt+←)")
                    enabled: root.navHistoryIndex > 0 || (root.currentSection === 0 && trackModel && trackModel.smartFilter !== "all") || (root.currentSection === 1 && albumsPage && albumsPage.selectedAlbumId !== -1) || (root.currentSection === 2 && artistsPage && artistsPage.selectedArtistId !== -1)
                    onClicked: root.navigateBack()
                }

                IconButton {
                    iconName: "arrow_forward"
                    iconSize: 18
                    tooltipText: qsTr("Вперёд (Боковая кнопка мыши / Alt+→)")
                    enabled: root.navHistoryIndex + 1 < root.navHistory.length
                    onClicked: root.navigateForward()
                }
            }

            // Пружинный разделитель слева для центрирования строки поиска
            Item {
                Layout.fillWidth: true
            }

            // Поле живого поиска по библиотеке (по центру) в стиле Frosted Glass
            Rectangle {
                Layout.preferredWidth: 440
                Layout.maximumWidth: 520
                implicitHeight: 38
                radius: Theme.radiusPill
                color: Qt.rgba(1, 1, 1, 0.08)
                border.color: searchInput.activeFocus ? Theme.primary : Qt.rgba(1, 1, 1, 0.12)
                border.width: 1

                Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 10
                    spacing: 8

                    AppIcon {
                        name: "search"
                        implicitWidth: 16
                        implicitHeight: 16
                        iconColor: Theme.textTertiary
                    }

                    TextInput {
                        id: searchInput
                        Accessible.name: qsTr("Поиск по музыкальной библиотеке")
                        Layout.fillWidth: true
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontBody
                        clip: true
                        selectByMouse: true

                        Text {
                            anchors.fill: parent
                            text: qsTr("Поиск треков, альбомов, артистов...")
                            color: Theme.textTertiary
                            font.pixelSize: Theme.fontBody
                            visible: !searchInput.text && !searchInput.activeFocus
                            verticalAlignment: Text.AlignVCenter
                        }

                        Keys.onEscapePressed: {
                            if (text !== "") {
                                text = "";
                            } else {
                                focus = false;
                            }
                        }

                        onTextChanged: {
                            trackModel.filterText = text;
                            albumModel.filterText = text;
                            artistModel.filterText = text;
                            favoriteTrackModel.filterText = text;
                            albumTrackModel.filterText = text;
                            artistTrackModel.filterText = text;
                            artistAlbumModel.filterText = text;
                            if (text.trim().length > 0) {
                                if (root.currentSection !== 1 && root.currentSection !== 2 &&
                                    root.currentSection !== 8 && root.currentSection !== 0) {
                                    root.currentSection = 0;
                                }
                            }
                        }
                    }

                    // Индикатор количества найденных совпадений
                    Rectangle {
                        visible: searchInput.text !== ""
                        implicitHeight: 18
                        implicitWidth: resultCountText.implicitWidth + 10
                        radius: 9
                        color: Theme.accentDim
                        border.color: Theme.accent
                        border.width: 1

                        Text {
                            id: resultCountText
                            anchors.centerIn: parent
                            text: {
                                if (root.currentSection === 1) return albumModel.count;
                                if (root.currentSection === 2) return artistModel.count;
                                if (root.currentSection === 8) return favoriteTrackModel.count;
                                return trackModel.count;
                            }
                            font.pixelSize: 10
                            font.bold: true
                            color: Theme.accent
                        }
                    }

                    // Кнопка очистки поиска
                    Button {
                        visible: searchInput.text !== ""
                        Accessible.name: qsTr("Очистить поиск")
                        implicitWidth: 22
                        implicitHeight: 22
                        onClicked: {
                            searchInput.text = "";
                            searchInput.forceActiveFocus();
                        }
                        background: Rectangle {
                            color: "transparent"
                        }
                        contentItem: Text {
                            text: "×"
                            font.pixelSize: 18
                            color: Theme.textSecondary
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
            }

            // Пружинный разделитель справа для центрирования строки поиска
            Item {
                Layout.fillWidth: true
            }
        }

        // Индикатор прогресса сканирования библиотеки
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: scanner.isScanning ? 36 : 0
            visible: scanner.isScanning
            radius: Theme.radiusMedium
            color: Theme.surfaceVariant
            border.color: Theme.borderLight
            clip: true

            Behavior on implicitHeight {
                NumberAnimation { duration: Theme.animNormal }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 12

                ProgressBar {
                    Layout.fillWidth: true
                    from: 0.0
                    to: 1.0
                    value: scanner.progress
                }

                Text {
                    text: scanner.statusText
                    color: Theme.accent
                    font.pixelSize: Theme.fontCaption
                    font.bold: true
                }

                Text {
                    text: scanner.currentFile
                    color: Theme.textTertiary
                    font.pixelSize: Theme.fontCaption
                    elide: Text.ElideMiddle
                    Layout.preferredWidth: 180
                }

                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("Отмена")
                    implicitHeight: 26
                    onClicked: scanner.cancel()
                }
            }
        }

        // ================== ЦЕНТРАЛЬНАЯ ОБЛАСТЬ (НАВИГАЦИЯ + КОНТЕНТ) ==================
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // БОКОВАЯ ПАНЕЛЬ НАВИГАЦИИ (скрыта в пользу нижней плавающей панели Apple Liquid Glass)
            GlassSurface {
                id: sidebarRect
                readonly property bool autoCompact: true
                readonly property bool effectivelyCollapsed: true
                readonly property real targetWidth: 0
                readonly property real collapseProgress: 1.0

                Layout.preferredWidth: 0
                Layout.fillHeight: true
                Layout.rightMargin: 0
                opacity: 0.0
                visible: false
                clip: true

                Behavior on Layout.preferredWidth { NumberAnimation { duration: Theme.duration(300); easing.type: Easing.OutCubic } }
                Behavior on Layout.rightMargin { NumberAnimation { duration: Theme.duration(300); easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: Theme.duration(300); easing.type: Easing.OutCubic } }

                elevationShadow: false
                dynamicTint: "transparent"
                radius: Theme.radiusCard
                surfaceColor: Theme.surfaceContainerLow

                Item {
                    id: sidebarContentWrapper
                    anchors.fill: parent
                    clip: true

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Math.round(Theme.lerp(10, 6, sidebarRect.collapseProgress))
                        anchors.rightMargin: Math.round(Theme.lerp(10, 6, sidebarRect.collapseProgress))
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        spacing: 4

                        // Шапка боковой панели с кнопкой сворачивания
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32

                            Text {
                                text: qsTr("МЕНЮ")
                                font.pixelSize: 10
                                font.bold: true
                                color: Theme.textTertiary
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                opacity: Math.max(0.0, Math.min(1.0, 1.0 - sidebarRect.collapseProgress * 2.2))
                                visible: opacity > 0.01
                            }

                            IconButton {
                                implicitWidth: 32
                                implicitHeight: 32
                                iconSize: 18
                                iconName: sidebarRect.effectivelyCollapsed ? "skip_next" : "skip_previous"
                                tooltipText: sidebarRect.effectivelyCollapsed ? qsTr("Развернуть меню") : qsTr("Свернуть меню")
                                anchors.right: parent.right
                                anchors.rightMargin: Math.round(Theme.lerp(0, (parent.width - 32) / 2, sidebarRect.collapseProgress))
                                anchors.verticalCenter: parent.verticalCenter
                                onClicked: root.sidebarCollapsed = !root.sidebarCollapsed
                            }
                        }

                        // Прокручиваемый список пунктов меню (для небольших экранов и окон)
                        ScrollView {
                            id: sidebarScroll
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: availableWidth
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                            ScrollBar.vertical: ScrollBar {
                                parent: sidebarScroll
                                anchors.right: sidebarScroll.right
                                anchors.top: sidebarScroll.top
                                anchors.bottom: sidebarScroll.bottom
                                width: 3
                                policy: ScrollBar.AsNeeded
                                contentItem: Rectangle {
                                    implicitWidth: 3
                                    radius: 1.5
                                    color: Theme.alpha(Theme.textTertiary, 0.35)
                                }
                                background: null
                            }

                            Item {
                                id: sidebarNavContainer
                                width: sidebarScroll.availableWidth
                                implicitHeight: sidebarNavLayout.implicitHeight

                                // Жидкостекольный скользящий индикатор активного раздела (BitChord / Apple Liquid Glass style)
                                Rectangle {
                                    id: slidingNavPill
                                    z: 0
                                    width: sidebarNavContainer.width
                                    height: sidebarRect.height < 540 ? 36 : (sidebarRect.height < 640 ? 38 : 42)
                                    radius: Theme.radiusPill
                                    visible: [9, 0, 8, 10, 7, 1, 2, 3, 11, 5, 6].indexOf(root.currentSection) !== -1

                                    property real targetY: 0
                                    y: targetY
                                    Behavior on y {
                                        NumberAnimation {
                                            duration: Theme.duration(280)
                                            easing.type: Easing.OutBack
                                            easing.overshoot: 1.15
                                        }
                                    }

                                    // Чистое нейтральное жидкое стекло: прозрачная капсула без привязки к цвету трека
                                    color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.14) : Qt.rgba(255, 255, 255, 0.65)
                                    border.width: 1
                                    border.color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.24) : Qt.rgba(255, 255, 255, 0.85)

                                    // Тонкий внутренний ободок рассеянного света
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: 1
                                        radius: Math.max(0, parent.radius - 1)
                                        color: "transparent"
                                        border.width: 1
                                        border.color: Theme.isDark ? Qt.rgba(255, 255, 255, 0.16) : Qt.rgba(255, 255, 255, 0.45)
                                    }

                                    // Верхний стеклянный блик (Gloss) по плавному контуру капсулы без обрезков
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: 1
                                        radius: Math.max(0, parent.radius - 1)
                                        color: "transparent"
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: Qt.rgba(255, 255, 255, Theme.isDark ? 0.32 : 0.60) }
                                            GradientStop { position: 0.45; color: "transparent" }
                                            GradientStop { position: 1.0; color: "transparent" }
                                        }
                                    }
                                }

                                    ColumnLayout {
                                    id: sidebarNavLayout
                                    anchors.fill: parent
                                    spacing: sidebarRect.height < 620 ? 2 : 4
                                    z: 1

                                    Repeater {
                                        model: [
                                            // СЕКЦИЯ: МЕДИАТЕКА
                                            { name: qsTr("Главная"), icon: "home", index: 9 },
                                            { name: qsTr("Треки"), icon: "music_note", index: 0 },
                                            { name: qsTr("Избранное"), icon: "favorite", index: 8 },
                                            { name: qsTr("Плейлисты"), icon: "queue", index: 10 },
                                            { name: qsTr("Плейлист дня"), icon: "auto_awesome", index: 7 },
                                            { name: qsTr("Альбомы"), icon: "album", index: 1 },
                                            { name: qsTr("Исполнители"), icon: "person", index: 2 },
                                            { name: qsTr("Папки"), icon: "folder", index: 3 },
                                            // СЕКЦИЯ: SPOTIFY
                                            { name: qsTr("Spotify"), icon: "spotify", index: 11, header: qsTr("SPOTIFY ОНЛАЙН"), isSpotify: true },
                                            // СЕКЦИЯ: СИСТЕМА
                                            { name: qsTr("Статистика"), icon: "bar_chart", index: 5, header: qsTr("СИСТЕМА") },
                                            { name: qsTr("Настройки"), icon: "settings", index: 6 }
                                        ]

                                        delegate: ColumnLayout {
                                            id: navDelegate
                                            Layout.fillWidth: true
                                            spacing: 2
                                            onYChanged: navItem.updatePillPosition()

                                            // Разделитель и заголовок категории
                                            Item {
                                                id: sectionHeaderItem
                                                Layout.fillWidth: true
                                                Layout.topMargin: modelData.header ? 6 : 0
                                                Layout.bottomMargin: modelData.header ? 2 : 0
                                                implicitHeight: modelData.header ? Math.round(Theme.lerp(18, 6, sidebarRect.collapseProgress)) : 0
                                                visible: !!modelData.header

                                                // Разделительная черта
                                                Rectangle {
                                                    anchors.top: parent.top
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.leftMargin: Math.round(Theme.lerp(8, 4, sidebarRect.collapseProgress))
                                                    anchors.rightMargin: Math.round(Theme.lerp(8, 4, sidebarRect.collapseProgress))
                                                    height: 1
                                                    color: Theme.outlineVariant
                                                    opacity: 0.35
                                                }

                                                // Текст категории (только в развернутом меню)
                                                RowLayout {
                                                    anchors.bottom: parent.bottom
                                                    anchors.left: parent.left
                                                    anchors.leftMargin: 8
                                                    spacing: 5
                                                    opacity: Math.max(0.0, Math.min(1.0, 1.0 - sidebarRect.collapseProgress * 2.2))
                                                    visible: opacity > 0.01

                                                    Rectangle {
                                                        implicitWidth: 6
                                                        implicitHeight: 6
                                                        radius: 3
                                                        color: "#1DB954"
                                                        visible: !!modelData.isSpotify
                                                    }

                                                    Text {
                                                        text: modelData.header || ""
                                                        font.pixelSize: 10
                                                        font.bold: true
                                                        color: modelData.isSpotify ? "#1DB954" : Theme.textTertiary
                                                    }
                                                }
                                            }

                                            // Кнопка пункта меню
                                            Rectangle {
                                                id: navItem
                                                activeFocusOnTab: true
                                                Accessible.role: Accessible.Button
                                                Accessible.name: modelData.name
                                                Accessible.checkable: true
                                                Accessible.checked: root.currentSection === modelData.index
                                                Accessible.onPressAction: navigate()
                                                Keys.onReturnPressed: navigate()
                                                Keys.onSpacePressed: navigate()
                                                function navigate() {
                                                    root.currentSection = modelData.index;
                                                    if (modelData.index === 1 && albumsPage) albumsPage.resetSelectionDirect();
                                                    if (modelData.index === 2 && artistsPage) artistsPage.resetSelection();
                                                    if (modelData.index === 10 && playlistsPage) playlistsPage.resetSelection();
                                                }

                                                function updatePillPosition() {
                                                    if (root.currentSection === modelData.index) {
                                                        slidingNavPill.targetY = navDelegate.y + navItem.y;
                                                    }
                                                }
                                                onYChanged: updatePillPosition()
                                                Component.onCompleted: updatePillPosition()
                                                Connections {
                                                    target: root
                                                    function onCurrentSectionChanged() {
                                                        navItem.updatePillPosition();
                                                    }
                                                }

                                                border.width: activeFocus ? 2 : 0
                                                border.color: Theme.primary
                                                Layout.fillWidth: true
                                                implicitHeight: sidebarRect.height < 540 ? 36 : (sidebarRect.height < 640 ? 38 : 42)
                                                radius: Theme.radiusPill
                                                color: navMouse.containsMouse && root.currentSection !== modelData.index
                                                    ? Theme.alpha(Theme.surfaceContainerHighest, 0.65)
                                                    : "transparent"

                                                scale: navMouse.pressed ? 0.97 : (navMouse.containsMouse && root.currentSection !== modelData.index ? 1.01 : 1.0)
                                                Behavior on scale { NumberAnimation { duration: Theme.duration(120); easing.type: Easing.OutQuad } }
                                                Behavior on color { ColorAnimation { duration: Theme.animFast } }

                                                MouseArea {
                                                    id: navMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        root.currentSection = modelData.index;
                                                        if (modelData.index === 1 && albumsPage) {
                                                            albumsPage.resetSelectionDirect();
                                                        } else if (modelData.index === 2 && artistsPage) {
                                                            artistsPage.resetSelection();
                                                        } else if (modelData.index === 10 && playlistsPage) {
                                                            playlistsPage.resetSelection();
                                                        }
                                                    }
                                                }

                                                Item {
                                                    id: iconHolder
                                                    width: 32
                                                    height: parent.height
                                                    anchors.left: parent.left
                                                    anchors.leftMargin: Math.round(Theme.lerp(12, (navItem.width - 32) / 2, sidebarRect.collapseProgress))

                                                    Icon {
                                                        anchors.centerIn: parent
                                                        name: modelData.icon
                                                        size: sidebarRect.height < 540 ? 18 : 20
                                                        color: modelData.isSpotify
                                                            ? (root.currentSection === modelData.index ? "#1DB954" : (navMouse.containsMouse ? "#1DB954" : Qt.rgba(29/255, 185/255, 84/255, 0.85)))
                                                            : (root.currentSection === modelData.index ? Theme.textPrimary : (navMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary))
                                                    }
                                                }

                                                Text {
                                                    text: modelData.name
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: sidebarRect.height < 540 ? 12 : Theme.fontBody
                                                    font.bold: root.currentSection === modelData.index
                                                    color: modelData.isSpotify
                                                        ? (root.currentSection === modelData.index ? "#1DB954" : (navMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary))
                                                        : (root.currentSection === modelData.index
                                                            ? Theme.textPrimary
                                                            : (navMouse.containsMouse ? Theme.textPrimary : Theme.textSecondary))
                                                    anchors.left: iconHolder.right
                                                    anchors.leftMargin: 8
                                                    anchors.right: parent.right
                                                    anchors.rightMargin: 10
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    opacity: Math.max(0.0, Math.min(1.0, 1.0 - sidebarRect.collapseProgress * 2.2))
                                                    visible: opacity > 0.01
                                                    verticalAlignment: Text.AlignVCenter
                                                    elide: Text.ElideRight
                                                    clip: true
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Item {
                            implicitHeight: 4
                        }

                        // Краткая статистика внизу боковой панели
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.topMargin: 4
                            Layout.bottomMargin: 4
                            spacing: 2
                            opacity: Math.max(0.0, Math.min(1.0, 1.0 - sidebarRect.collapseProgress * 2.2))
                            visible: opacity > 0.01

                            Text {
                                text: Theme.tracks(libraryTotals.count)
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textTertiary
                            }
                            Text {
                                text: Theme.albums(albumTotals.count)
                                font.pixelSize: Theme.fontCaption
                                color: Theme.textTertiary
                            }
                        }
                    }
                }
            }

            // ОСНОВНАЯ ОБЛАСТЬ КОНТЕНТА (Разделы)
            Item {
                id: mainContentArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                // Страницы приложения с плавной сменой
                Item {
                    anchors.fill: parent
                    clip: true

                    HomePage {
                        anchors.fill: parent
                        player: player
                        playlistManager: playlistManager
                        trackModel: trackModel
                        statsManager: statsManager
                        visible: opacity > 0.01
                        opacity: root.currentSection === 9 ? 1.0 : 0.0
                        enabled: root.currentSection === 9
                        transform: Translate {
                            x: root.currentSection === 9 ? 0 : (root.sectionOrder(9) > root.sectionOrder(root.currentSection) ? 36 : -36)
                            Behavior on x { NumberAnimation { duration: Theme.duration(280); easing.type: Easing.OutCubic } }
                        }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(240); easing.type: Easing.OutCubic } }
                        onOpenDailyPlaylist: root.currentSection = 7
                        onOpenTracks: root.currentSection = 0
                        onOpenFavorites: root.currentSection = 8
                        onOpenPulseWrapped: root.openPulseWrapped()
                    }

                    TracksPage {
                        id: tracksPage
                        anchors.fill: parent
                        player: player
                        trackModel: trackModel
                        albumModel: albumModel
                        trackContextMenu: trackContextMenu
                        onClearSearch: searchInput.text = ""
                        onAddFolder: folderDialog.open()
                        onOpenFiles: fileDialog.open()
                        onOpenAlbumRequested: (albumId, albumData) => {
                            root.recordNavState();
                            albumsPage.openAlbumById(albumId, albumData, 0);
                            root.currentSection = 1;
                            Qt.callLater(root.recordNavState);
                        }
                        visible: opacity > 0.01
                        opacity: root.currentSection === 0 ? 1.0 : 0.0
                        enabled: root.currentSection === 0
                        transform: Translate {
                            x: root.currentSection === 0 ? 0 : (root.sectionOrder(0) > root.sectionOrder(root.currentSection) ? 36 : -36)
                            Behavior on x { NumberAnimation { duration: Theme.duration(280); easing.type: Easing.OutCubic } }
                        }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(240); easing.type: Easing.OutCubic } }
                    }

                    FavoritesPage {
                        anchors.fill: parent
                        player: player
                        favoriteTrackModel: favoriteTrackModel
                        trackContextMenu: trackContextMenu
                        visible: opacity > 0.01
                        opacity: root.currentSection === 8 ? 1.0 : 0.0
                        enabled: root.currentSection === 8
                        transform: Translate {
                            x: root.currentSection === 8 ? 0 : (root.sectionOrder(8) > root.sectionOrder(root.currentSection) ? 36 : -36)
                            Behavior on x { NumberAnimation { duration: Theme.duration(280); easing.type: Easing.OutCubic } }
                        }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(240); easing.type: Easing.OutCubic } }
                    }

                    DailyPlaylistPage {
                        anchors.fill: parent
                        player: player
                        playlistManager: playlistManager
                        trackContextMenu: trackContextMenu
                        exportPlaylistDialog: exportPlaylistDialog
                        importPlaylistDialog: importPlaylistDialog
                        visible: opacity > 0.01
                        opacity: root.currentSection === 7 ? 1.0 : 0.0
                        enabled: root.currentSection === 7
                        transform: Translate {
                            x: root.currentSection === 7 ? 0 : (root.sectionOrder(7) > root.sectionOrder(root.currentSection) ? 36 : -36)
                            Behavior on x { NumberAnimation { duration: Theme.duration(280); easing.type: Easing.OutCubic } }
                        }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(240); easing.type: Easing.OutCubic } }
                    }

                    PlaylistsPage {
                        id: playlistsPage
                        anchors.fill: parent
                        player: player
                        playlistManager: playlistManager
                        trackContextMenu: trackContextMenu
                        exportPlaylistDialog: exportPlaylistDialog
                        importPlaylistDialog: importPlaylistDialog
                        onShowToastRequested: (msg) => root.showToast(msg)
                        onRecordNavStateRequested: Qt.callLater(root.recordNavState)
                        visible: opacity > 0.01
                        opacity: root.currentSection === 10 ? 1.0 : 0.0
                        enabled: root.currentSection === 10
                        transform: Translate {
                            x: root.currentSection === 10 ? 0 : (root.sectionOrder(10) > root.sectionOrder(root.currentSection) ? 36 : -36)
                            Behavior on x { NumberAnimation { duration: Theme.duration(280); easing.type: Easing.OutCubic } }
                        }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(240); easing.type: Easing.OutCubic } }
                        onOpacityChanged: {
                            if (opacity <= 0.01 && root.currentSection !== 10 && selectedPlaylistId !== -1) {
                                resetSelection();
                            }
                        }
                    }

                    AlbumsPage {
                        id: albumsPage
                        anchors.fill: parent
                        player: player
                        albumModel: albumModel
                        albumTrackModel: albumTrackModel
                        trackContextMenu: trackContextMenu
                        onShowToastRequested: (msg) => root.showToast(msg)
                        onRecordNavStateRequested: Qt.callLater(root.recordNavState)
                        onReturnRequested: (targetSection, targetArtistId, targetArtistData) => {
                            if (targetSection === 2 && targetArtistId !== undefined && targetArtistId !== 0 && targetArtistId !== -1 && artistsPage) {
                                root.currentSection = 2;
                                artistsPage.openArtistById(targetArtistId, targetArtistData);
                                albumsPage.resetSelectionDirect();
                                root.recordNavState();
                            } else if (root.navHistoryIndex > 0) {
                                root.navigateBack();
                            } else if (targetSection !== -1) {
                                root.currentSection = targetSection;
                                albumsPage.resetSelectionDirect();
                                root.recordNavState();
                            } else {
                                albumsPage.resetSelectionDirect();
                                root.recordNavState();
                            }
                        }
                        visible: opacity > 0.01
                        opacity: root.currentSection === 1 ? 1.0 : 0.0
                        enabled: root.currentSection === 1
                        transform: Translate {
                            x: root.currentSection === 1 ? 0 : (root.sectionOrder(1) > root.sectionOrder(root.currentSection) ? 36 : -36)
                            Behavior on x { NumberAnimation { duration: Theme.duration(280); easing.type: Easing.OutCubic } }
                        }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(240); easing.type: Easing.OutCubic } }
                        onOpacityChanged: {
                            if (opacity <= 0.01 && root.currentSection !== 1 && selectedAlbumId !== -1) {
                                resetSelectionDirect();
                            }
                        }
                    }

                    ArtistsPage {
                        id: artistsPage
                        anchors.fill: parent
                        player: player
                        artistModel: artistModel
                        artistTrackModel: artistTrackModel
                        artistAlbumModel: artistAlbumModel
                        artistImageManager: artistImageManager
                        artistBioManager: artistBioManager
                        trackContextMenu: trackContextMenu
                        onRecordNavStateRequested: Qt.callLater(root.recordNavState)
                        onOpenAlbumRequested: (albumId, albumData) => {
                            root.recordNavState();
                            albumsPage.openAlbumById(albumId, albumData, 2, artistsPage.selectedArtistId, artistsPage.selectedArtistData);
                            root.currentSection = 1;
                            Qt.callLater(root.recordNavState);
                        }
                        onShowToastRequested: (msg) => root.showToast(msg)
                        visible: opacity > 0.01
                        opacity: root.currentSection === 2 ? 1.0 : 0.0
                        enabled: root.currentSection === 2
                        transform: Translate {
                            x: root.currentSection === 2 ? 0 : (root.sectionOrder(2) > root.sectionOrder(root.currentSection) ? 36 : -36)
                            Behavior on x { NumberAnimation { duration: Theme.duration(280); easing.type: Easing.OutCubic } }
                        }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(240); easing.type: Easing.OutCubic } }
                    }

                    FoldersPage {
                        scanner: scanner
                        anchors.fill: parent
                        folderModel: folderModel
                        folderDialog: folderDialog
                        visible: opacity > 0.01
                        opacity: root.currentSection === 3 ? 1.0 : 0.0
                        enabled: root.currentSection === 3
                        transform: Translate {
                            x: root.currentSection === 3 ? 0 : (root.sectionOrder(3) > root.sectionOrder(root.currentSection) ? 36 : -36)
                            Behavior on x { NumberAnimation { duration: Theme.duration(280); easing.type: Easing.OutCubic } }
                        }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(240); easing.type: Easing.OutCubic } }
                    }

                    LyricsPage {
                        anchors.fill: parent
                        player: player
                        lyricsManager: lyricsManager
                        lrcFileDialog: lrcFileDialog
                        whisperGenerator: whisperGenerator
                        focusMode: root.focusTrackKaraokeMode
                        onExitFocusMode: root.toggleFocusTrackKaraoke()
                        onToggleFocusRequested: root.toggleFocusTrackKaraoke()
                        visible: opacity > 0.01
                        opacity: root.currentSection === 4 ? 1.0 : 0.0
                        enabled: root.currentSection === 4
                        transform: Translate {
                            x: root.currentSection === 4 ? 0 : (root.sectionOrder(4) > root.sectionOrder(root.currentSection) ? 36 : -36)
                            Behavior on x { NumberAnimation { duration: Theme.duration(280); easing.type: Easing.OutCubic } }
                        }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(240); easing.type: Easing.OutCubic } }
                    }

                    StatsPage {
                        anchors.fill: parent
                        player: player
                        statsManager: statsManager
                        clearStatsConfirmDialog: clearStatsConfirmDialog
                        visible: opacity > 0.01
                        opacity: root.currentSection === 5 ? 1.0 : 0.0
                        enabled: root.currentSection === 5
                        transform: Translate {
                            x: root.currentSection === 5 ? 0 : (root.sectionOrder(5) > root.sectionOrder(root.currentSection) ? 36 : -36)
                            Behavior on x { NumberAnimation { duration: Theme.duration(280); easing.type: Easing.OutCubic } }
                        }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(250); easing.type: Easing.OutCubic } }
                        onOpenArtist: (id, data) => {
                            root.currentSection = 2;
                            artistsPage.openArtistById(id, data);
                        }
                        onOpenAlbum: (id, data) => {
                            albumsPage.openAlbumById(id, data, 5);
                            root.currentSection = 1;
                        }
                        onOpenWrappedRequested: root.openPulseWrapped()
                    }

                    SettingsPage {
                        id: settingsPage
                        anchors.fill: parent
                        player: player
                        scanner: scanner
                        folderModel: folderModel
                        eqManager: eqManager
                        spatialManager: spatialManager
                        integrationManager: integrationManager
                        taskbarManager: taskbarManager
                        wasapiManager: wasapiManager
                        lyricsManager: lyricsManager
                        statsManager: statsManager
                        folderDialog: folderDialog
                        fileDialog: fileDialog
                        clearStatsConfirmDialog: clearStatsConfirmDialog
                        onShowToastRequested: (msg) => root.showToast(msg)
                        onRecordNavStateRequested: Qt.callLater(root.recordNavState)
                        onOpenSpotifyRequested: {
                            root.recordNavState();
                            root.currentSection = 11;
                        }
                        visible: opacity > 0.01
                        opacity: root.currentSection === 6 ? 1.0 : 0.0
                        enabled: root.currentSection === 6
                        transform: Translate {
                            x: root.currentSection === 6 ? 0 : (root.sectionOrder(6) > root.sectionOrder(root.currentSection) ? 36 : -36)
                            Behavior on x { NumberAnimation { duration: Theme.duration(280); easing.type: Easing.OutCubic } }
                        }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(240); easing.type: Easing.OutCubic } }
                    }

                    SpotifyPage {
                        id: spotifyPage
                        anchors.fill: parent
                        player: player
                        playlistManager: playlistManager
                        onShowToastRequested: (msg) => root.showToast(msg)
                        onRecordNavStateRequested: Qt.callLater(root.recordNavState)
                        onNavigateBackRequested: root.navigateBack()
                        onNavigateForwardRequested: root.navigateForward()
                        onOpenNowPlayingRequested: {
                            root.nowPlayingOpen = true;
                            nowPlayingOverlay.showLyrics = true;
                        }
                        visible: opacity > 0.01
                        opacity: root.currentSection === 11 ? 1.0 : 0.0
                        enabled: root.currentSection === 11
                        transform: Translate {
                            x: root.currentSection === 11 ? 0 : (root.sectionOrder(11) > root.sectionOrder(root.currentSection) ? 36 : -36)
                            Behavior on x { NumberAnimation { duration: Theme.duration(280); easing.type: Easing.OutCubic } }
                        }
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(240); easing.type: Easing.OutCubic } }
                    }
                }
            }
        }

        // ================== НИЖНЯЯ ПАНЕЛЬ ПЛЕЕРА (MATERIAL 3) ==================
        // Старая док-панель скрыта, заменена на плавающий Liquid Glass мини-плеер и таб-бар
        BottomPlayerBar {
            id: bottomPlayer
            visible: false
            Layout.fillWidth: true
            Layout.leftMargin: 0
            Layout.rightMargin: 0
            Layout.bottomMargin: 0
            implicitHeight: 0
            player: player
            coverHidden: root.nowPlayingOpen || (nowPlayingOverlay && nowPlayingOverlay.transitionProgress > 0.001)
            eqManager: eqManager
            spatialManager: spatialManager
            queueDrawerOpen: root.queueDrawerOpen
            focusMode: root.focusTrackKaraokeMode
            lyricsActive: root.nowPlayingOpen && nowPlayingOverlay && nowPlayingOverlay.showLyrics
            isAlwaysOnTop: (root.flags & Qt.WindowStaysOnTopHint) !== 0
            floatingLyricsActive: desktopFloatingLyrics.visible
            onToggleFloatingLyrics: root.toggleDesktopFloatingLyrics()
            onOpenNowPlaying: root.toggleNowPlaying()
            onToggleQueueDrawer: root.toggleQueueDrawer()
            onOpenLyrics: {
                if (root.nowPlayingOpen && nowPlayingOverlay && nowPlayingOverlay.showLyrics) {
                    root.nowPlayingOpen = false;
                } else {
                    if (nowPlayingOverlay) nowPlayingOverlay.showLyrics = true;
                    root.nowPlayingOpen = true;
                }
            }
            onExitFocusMode: root.toggleFocusTrackKaraoke()
            onOpenEqualizer: equalizerDialog.open()
            onToggleMiniPlayer: root.toggleMiniPlayer()
            onToggleAlwaysOnTop: {
                if ((root.flags & Qt.WindowStaysOnTopHint) !== 0) {
                    root.flags = root.flags & ~Qt.WindowStaysOnTopHint;
                } else {
                    root.flags = root.flags | Qt.WindowStaysOnTopHint;
                }
            }
            onOpenTrackProperties: {
                if (player.hasTrack) {
                    propertiesDialog.trackData = player.getTrackProperties(player.currentFilePath);
                    propertiesDialog.open();
                }
            }
            onOpenTagEditor: {
                if (player.hasTrack) {
                    root.openTagEditorForTrack(player.currentFilePath);
                }
            }
            onAddCurrentTrackToPlaylist: {
                if (player && player.hasTrack) {
                    var tr = player.getTrackProperties(player.currentFilePath);
                    if (!tr || !tr.id || tr.id <= 0) {
                        tr = {
                            id: player.currentTrackId,
                            title: player.trackTitle,
                            artist: player.artist,
                            filePath: player.currentFilePath
                        };
                    }
                    addToPlaylistDialog.trackToAdd = tr;
                    addToPlaylistDialog.open();
                }
            }
        }
    }
}

    // Фоновый перехватчик кликов для закрытия всплывающего меню «Ещё»
    MouseArea {
        anchors.fill: parent
        z: 24
        visible: root.moreMenuPopupOpen
        onClicked: root.moreMenuPopupOpen = false
    }

    // ================== ПЛАВАЮЩИЙ МИНИ-ПЛЕЕР LIQUID GLASS (APPLE STYLE) ==================
    GlassPanel {
        id: floatingMiniPlayer
        backdrop: pageContent
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: floatingBottomControls.top
        anchors.bottomMargin: 10
        width: Math.min(parent.width - 48, 788)
        height: 64
        cornerRadius: height / 2
        visible: !root.isMiniPlayer && (!root.nowPlayingOpen || (nowPlayingOverlay && nowPlayingOverlay.transitionProgress < 0.99))
        opacity: (nowPlayingOverlay && nowPlayingOverlay.transitionProgress > 0.0) ? Math.max(0.0, 1.0 - nowPlayingOverlay.transitionProgress * 3.0) : 1.0
        z: 25

        blurMax: 48
        blurAmount: 1.0
        saturationBoost: 0.60
        brightnessBoost: 0.0
        tint: Qt.rgba(20/255, 22/255, 28/255, 0.45)
        edgeColor: Qt.rgba(1, 1, 1, 0.22)
        highlightColor: Qt.rgba(1, 1, 1, 0.25)

        function getCoverGlobalRect(targetItem) {
            if (!targetItem || !miniCoverContainer) return Qt.rect(x + 10, y + 10, 44, 44);
            var p = miniCoverContainer.mapToItem(targetItem, 0, 0);
            if (p.x > 0 && p.y > 0) {
                return Qt.rect(p.x, p.y, miniCoverContainer.width, miniCoverContainer.height);
            }
            var fp = floatingMiniPlayer.mapToItem(targetItem, 0, 0);
            return Qt.rect(fp.x + 10, fp.y + (floatingMiniPlayer.height - 44) / 2, 44, 44);
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 18
            spacing: 12

            // Левая часть: обложка альбома + инфо о треке (кликабельно для открытия NowPlayingView)
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                Button {
                    anchors.fill: parent
                    background: null
                    focusPolicy: Qt.NoFocus
                    Accessible.name: qsTr("Открыть сейчас играет")
                    onClicked: root.toggleNowPlaying()
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.toggleNowPlaying()
                }

                RowLayout {
                    anchors.fill: parent
                    spacing: 12

                    // Скруглённая обложка альбома
                    Item {
                        id: miniCoverContainer
                        implicitWidth: 44
                        implicitHeight: 44
                        Layout.alignment: Qt.AlignVCenter
                        opacity: (nowPlayingOverlay && nowPlayingOverlay.transitionProgress > 0.001) ? 0.0 : 1.0

                        RoundedImage {
                            id: miniCoverImage
                            anchors.fill: parent
                            radius: 10
                            source: (player && player.hasCover) ? player.coverArtUrl : ""
                            fillMode: Image.PreserveAspectCrop
                            visible: player && player.hasCover && status === Image.Ready
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: 10
                            color: Qt.rgba(1, 1, 1, 0.10)
                            border.color: Qt.rgba(1, 1, 1, 0.15)
                            border.width: 1
                            visible: !miniCoverImage.visible

                            Icon {
                                anchors.centerIn: parent
                                name: "music_note"
                                size: 22
                                color: "#FFFFFF"
                            }
                        }
                    }

                    // Название и артист
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 2
                        clip: true

                        Text {
                            text: (player && player.hasTrack) ? player.trackTitle : qsTr("Pulse")
                            font.family: Theme.fontDisplay
                            font.pixelSize: 14
                            font.bold: true
                            color: "#FFFFFF"
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            Layout.fillWidth: true
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            clip: true

                            Text {
                                text: (player && player.hasTrack) ? (player.artist || qsTr("Неизвестный исполнитель")) : qsTr("Выберите трек")
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Qt.rgba(1, 1, 1, 0.70)
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                Layout.fillWidth: true
                            }

                            FormatChip {
                                visible: player && player.hasTrack && formatText.length > 0
                                formatText: (player && player.hasTrack) ? (player.fileFormat || "") : ""
                                Layout.preferredHeight: 18
                            }
                        }
                    }
                }
            }

            // Правая часть: кнопки Like, Previous, Play/Pause, Next в RowLayout с одинаковым шагом
            RowLayout {
                spacing: 6
                Layout.alignment: Qt.AlignVCenter

                // Кнопка «В любимые» (touch target >= 36x36)
                Button {
                    id: miniLikeButton
                    implicitWidth: 38
                    implicitHeight: 38
                    padding: 0
                    visible: player && player.hasTrack
                    background: Rectangle {
                        color: "transparent"
                        radius: 19
                    }
                    property bool isFavorite: {
                        var _sync = SpotifyManager.likedTracks;
                        return !!(player && (
                            player.currentTrackRating === 1 ||
                            SpotifyManager.isSpotifyTrackLiked("", player.artist, player.trackTitle)
                        ));
                    }
                    property bool isSpotifyTrack: {
                        if (!player || !player.hasTrack) return false;
                        if (player.isOnline) return true;
                        var fp = player.currentFilePath || "";
                        if (fp.indexOf("spotify:") === 0 || fp.indexOf("online:") === 0 || fp.indexOf("http://") === 0 || fp.indexOf("https://") === 0) return true;
                        return typeof SpotifyManager !== "undefined" && SpotifyManager && SpotifyManager.isSpotifyTrackLiked("", player.artist, player.trackTitle);
                    }
                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            name: miniLikeButton.isFavorite ? "favorite" : "favorite_border"
                            size: 20
                            color: miniLikeButton.isFavorite ? (miniLikeButton.isSpotifyTrack ? Theme.spotifyGreen : "#FFFFFF") : Qt.rgba(1, 1, 1, 0.70)
                        }
                    }
                    scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Theme.animFast } }
                    onClicked: {
                        if (!player) return;
                        var wasLiked = (player.currentTrackRating === 1) ||
                                       SpotifyManager.isSpotifyTrackLiked("", player.artist, player.trackTitle);
                        player.setRating(wasLiked ? 0 : 1);
                        SpotifyManager.toggleSpotifyTrackLiked("", player.artist, player.trackTitle, player.album, player.coverArtUrl, player.duration);
                    }
                }

                // Предыдущий трек
                Button {
                    id: miniPrevButton
                    implicitWidth: 38
                    implicitHeight: 38
                    padding: 0
                    background: Rectangle {
                        color: "transparent"
                        radius: 19
                    }
                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            name: "skip_previous"
                            size: 22
                            color: "#FFFFFF"
                        }
                    }
                    scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Theme.animFast } }
                    onClicked: {
                        if (player) player.playPrevious();
                    }
                }

                // Play / Pause
                Button {
                    id: miniPlayButton
                    implicitWidth: 40
                    implicitHeight: 40
                    padding: 0
                    background: Rectangle {
                        color: "transparent"
                        radius: 20
                    }
                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            name: (player && player.isPlaying) ? "pause" : "play_arrow"
                            size: 24
                            color: "#FFFFFF"
                        }
                    }
                    scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Theme.animFast } }
                    onClicked: {
                        if (player) player.togglePlayPause();
                    }
                }

                // Следующий трек
                Button {
                    id: miniNextButton
                    implicitWidth: 38
                    implicitHeight: 38
                    padding: 0
                    background: Rectangle {
                        color: "transparent"
                        radius: 19
                    }
                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            name: "skip_next"
                            size: 22
                            color: "#FFFFFF"
                        }
                    }
                    scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Theme.animFast } }
                    onClicked: {
                        if (player) player.playNext();
                    }
                }
            }
        }
    }

    // ================== НИЖНИЕ ЭЛЕМЕНТЫ: ТАБ-БАР И КНОПКА ПОИСКА ==================
    Item {
        id: floatingBottomControls
        width: Math.min(parent.width - 48, 788)
        height: 56
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 16
        visible: !root.isMiniPlayer && (!root.nowPlayingOpen || (nowPlayingOverlay && nowPlayingOverlay.transitionProgress < 0.99))
        opacity: (nowPlayingOverlay && nowPlayingOverlay.transitionProgress > 0.0) ? Math.max(0.0, 1.0 - nowPlayingOverlay.transitionProgress * 3.0) : 1.0
        z: 25

        // Всплывающее меню «Ещё» (Папки, Статистика, Плейлист дня)
        GlassPanel {
            id: moreMenuPopup
            backdrop: pageContent
            visible: root.moreMenuPopupOpen
            opacity: visible ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Theme.animFast } }
            z: 50
            anchors.bottom: floatingTabBar.top
            anchors.bottomMargin: 10
            anchors.horizontalCenter: floatingTabBar.left
            anchors.horizontalCenterOffset: Math.round(16 + 7.5 * ((floatingTabBar.width - 32) / 9))
            width: 200
            height: moreMenuColumn.implicitHeight + 16
            cornerRadius: 18

            blurMax: 48
            blurAmount: 1.0
            saturationBoost: 0.60
            brightnessBoost: 0.0
            tint: Qt.rgba(20/255, 22/255, 28/255, 0.45)
            edgeColor: Qt.rgba(1, 1, 1, 0.22)
            highlightColor: Qt.rgba(1, 1, 1, 0.25)

            ColumnLayout {
                id: moreMenuColumn
                anchors.fill: parent
                anchors.margins: 8
                spacing: 4

                // Папки (секция 3)
                Rectangle {
                    Layout.fillWidth: true
                    height: 38
                    radius: 12
                    color: folderMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : (root.currentSection === 3 ? Qt.rgba(1, 1, 1, 0.18) : "transparent")
                    border.width: root.currentSection === 3 ? 1 : 0
                    border.color: Qt.rgba(1, 1, 1, 0.25)

                    MouseArea {
                        id: folderMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.currentSection = 3;
                            root.moreMenuPopupOpen = false;
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        Icon {
                            name: "folder"
                            size: 18
                            color: root.currentSection === 3 ? "#FFFFFF" : (folderMouse.containsMouse ? "#FFFFFF" : Qt.rgba(1, 1, 1, 0.75))
                        }
                        Text {
                            text: qsTr("Папки")
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.bold: root.currentSection === 3
                            color: root.currentSection === 3 ? "#FFFFFF" : (folderMouse.containsMouse ? "#FFFFFF" : Qt.rgba(1, 1, 1, 0.75))
                            Layout.fillWidth: true
                        }
                    }
                }

                // Статистика (секция 5)
                Rectangle {
                    Layout.fillWidth: true
                    height: 38
                    radius: 12
                    color: statsMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : (root.currentSection === 5 ? Qt.rgba(1, 1, 1, 0.18) : "transparent")
                    border.width: root.currentSection === 5 ? 1 : 0
                    border.color: Qt.rgba(1, 1, 1, 0.25)

                    MouseArea {
                        id: statsMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.currentSection = 5;
                            root.moreMenuPopupOpen = false;
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        Icon {
                            name: "bar_chart"
                            size: 18
                            color: root.currentSection === 5 ? "#FFFFFF" : (statsMouse.containsMouse ? "#FFFFFF" : Qt.rgba(1, 1, 1, 0.75))
                        }
                        Text {
                            text: qsTr("Статистика")
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.bold: root.currentSection === 5
                            color: root.currentSection === 5 ? "#FFFFFF" : (statsMouse.containsMouse ? "#FFFFFF" : Qt.rgba(1, 1, 1, 0.75))
                            Layout.fillWidth: true
                        }
                    }
                }

                // Плейлист дня (секция 7)
                Rectangle {
                    Layout.fillWidth: true
                    height: 38
                    radius: 12
                    color: dailyMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : (root.currentSection === 7 ? Qt.rgba(1, 1, 1, 0.18) : "transparent")
                    border.width: root.currentSection === 7 ? 1 : 0
                    border.color: Qt.rgba(1, 1, 1, 0.25)

                    MouseArea {
                        id: dailyMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.currentSection = 7;
                            root.moreMenuPopupOpen = false;
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        Icon {
                            name: "auto_awesome"
                            size: 18
                            color: root.currentSection === 7 ? "#FFFFFF" : (dailyMouse.containsMouse ? "#FFFFFF" : Qt.rgba(1, 1, 1, 0.75))
                        }
                        Text {
                            text: qsTr("Плейлист дня")
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.bold: root.currentSection === 7
                            color: root.currentSection === 7 ? "#FFFFFF" : (dailyMouse.containsMouse ? "#FFFFFF" : Qt.rgba(1, 1, 1, 0.75))
                            Layout.fillWidth: true
                        }
                    }
                }
            }
        }

        // ТАБ-БАР (Liquid Glass пилюля)
        GlassPanel {
            id: floatingTabBar
            backdrop: pageContent
            anchors.left: parent.left
            anchors.right: floatingSearchButton.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            height: 56
            cornerRadius: height / 2

            blurMax: 48
            blurAmount: 1.0
            saturationBoost: 0.60
            brightnessBoost: 0.0
            tint: Qt.rgba(20/255, 22/255, 28/255, 0.45)
            edgeColor: Qt.rgba(1, 1, 1, 0.22)
            highlightColor: Qt.rgba(1, 1, 1, 0.25)

            readonly property int activeTab: {
                switch (root.currentSection) {
                    case 9: return 0; // Главная
                    case 0: return 1; // Треки
                    case 1: return 2; // Альбомы
                    case 2: return 3; // Артисты
                    case 8: return 4; // Любимые
                    case 10: return 5; // Плейлисты
                    case 11: return 6; // Spotify
                    case 3:
                    case 5:
                    case 7:
                        return 7; // Ещё (Папки / Статистика / Плейлист дня)
                    case 6: return 8; // Настройки
                    default: return -1;
                }
            }

            // Полупрозрачная акцентная капсула под активной вкладкой (нейтральное жидкое стекло)
            Rectangle {
                id: activeTabCapsule
                y: 7
                height: 42
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.18)
                border.color: Qt.rgba(1, 1, 1, 0.32)
                border.width: 1
                width: {
                    var availW = floatingTabBar.width - 32;
                    var tabW = availW / 9;
                    return Math.min(Math.round(tabW - 6), 72);
                }
                visible: floatingTabBar.activeTab >= 0

                x: {
                    if (floatingTabBar.activeTab < 0) return -100;
                    var availW = floatingTabBar.width - 32;
                    var tabW = availW / 9;
                    return Math.round(16 + floatingTabBar.activeTab * tabW + (tabW - width) / 2);
                }

                Behavior on x {
                    NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic }
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 0

                Repeater {
                    model: [
                        { name: qsTr("Главная"), icon: "home", section: 9 },
                        { name: qsTr("Треки"), icon: "library_music", section: 0 },
                        { name: qsTr("Альбомы"), icon: "album", section: 1 },
                        { name: qsTr("Артисты"), icon: "person", section: 2 },
                        { name: qsTr("Любимые"), icon: "favorite", section: 8 },
                        { name: qsTr("Плейлисты"), icon: "queue_music", section: 10 },
                        { name: qsTr("Spotify"), icon: "spotify", section: 11, isSpotify: true },
                        { name: qsTr("Ещё"), icon: "more_horiz", section: -1, isMore: true },
                        { name: qsTr("Настройки"), icon: "tune", section: 6 }
                    ]

                    delegate: Item {
                        id: tabItem
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.fillHeight: true
                        clip: true
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData.name

                        readonly property bool isActive: floatingTabBar.activeTab === index
                        readonly property bool isHovered: tabMouse.containsMouse

                        MouseArea {
                            id: tabMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            Accessible.role: Accessible.Button
                            Accessible.name: modelData.name
                            onClicked: {
                                if (modelData.isMore) {
                                    root.moreMenuPopupOpen = !root.moreMenuPopupOpen;
                                } else {
                                    root.moreMenuPopupOpen = false;
                                    // Если нажимаем на уже активную вкладку (или кликаем дважды) — возвращаемся на Главную
                                    if (root.currentSection === modelData.section) {
                                        root.currentSection = 9;
                                    } else {
                                        root.currentSection = modelData.section;
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 2
                            width: Math.min(parent.width - 4, 68)

                            Icon {
                                Layout.alignment: Qt.AlignHCenter
                                name: modelData.icon
                                size: 19
                                color: {
                                    if (tabItem.isActive) {
                                        return modelData.isSpotify ? Theme.spotifyGreen : "#FFFFFF";
                                    }
                                    if (tabItem.isHovered) {
                                        return "#FFFFFF";
                                    }
                                    return Qt.rgba(1, 1, 1, 0.65);
                                }
                                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData.name
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.bold: tabItem.isActive
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                color: {
                                    if (tabItem.isActive) {
                                        return modelData.isSpotify ? Theme.spotifyGreen : "#FFFFFF";
                                    }
                                    if (tabItem.isHovered) {
                                        return "#FFFFFF";
                                    }
                                    return Qt.rgba(1, 1, 1, 0.65);
                                }
                                Behavior on color { ColorAnimation { duration: Theme.animFast } }
                            }
                        }
                    }
                }
            }
        }

        // КНОПКА ПОИСКА (Отдельная круглая GlassPanel справа от таб-бара)
        GlassPanel {
            id: floatingSearchButton
            backdrop: pageContent
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 56
            height: 56
            cornerRadius: 28

            blurMax: 48
            blurAmount: 1.0
            saturationBoost: 0.60
            brightnessBoost: 0.0
            tint: Qt.rgba(20/255, 22/255, 28/255, 0.45)
            edgeColor: Qt.rgba(1, 1, 1, 0.22)
            highlightColor: Qt.rgba(1, 1, 1, 0.25)

            MouseArea {
                id: searchMouse
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: true
                onClicked: root.openSpotlight()
            }

            Icon {
                anchors.centerIn: parent
                name: "search"
                size: 24
                color: searchMouse.containsMouse ? "#FFFFFF" : Qt.rgba(1, 1, 1, 0.85)
                Behavior on color { ColorAnimation { duration: Theme.animFast } }
            }
        }
    }

    // ================== КОМПАКТНЫЙ МИНИ-ПЛЕЕР (LIQUID GLASS / BIT CHORD DOCK) ==================
    GlassSurface {
        id: miniPlayerView
        anchors.fill: parent
        visible: root.isMiniPlayer
        surfaceColor: Theme.surfaceContainerLow
        dynamicTint: (player && player.hasTrack) ? Theme.primary : "transparent"
        elevationShadow: true
        radius: 0
        z: 100

        // Перетаскивание окна мини-плеера мышью за любую область фона
        DragHandler {
            target: null
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            onActiveChanged: {
                if (active) {
                    root.startSystemMove();
                }
            }
        }

        // Фоновый эмбиент-отблеск от цвета текущей обложки
        Rectangle {
            anchors.fill: parent
            z: -1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0.0
                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, Theme.isDark ? 0.22 : 0.15)
                }
                GradientStop {
                    position: 0.70
                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.03)
                }
                GradientStop {
                    position: 1.0
                    color: "transparent"
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 6

            // Верхний ряд: Обложка + Инфо о треке + Кнопка разворачивания
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                // Обложка трека с неоновым свечением
                Item {
                    Layout.preferredWidth: 46
                    Layout.preferredHeight: 46

                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width + 6
                        height: parent.height + 6
                        radius: Theme.radiusSmall + 2
                        color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.35)
                        visible: player.isPlaying && player.hasCover
                        opacity: visible ? 0.85 : 0.0
                        Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusSmall
                        color: Theme.surfaceContainerHigh
                        clip: true

                        Image {
                            id: miniCoverImg
                            anchors.fill: parent
                            source: player.coverArtUrl
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            mipmap: true
                            sourceSize.width: 92
                            sourceSize.height: 92
                            visible: player.hasCover && status === Image.Ready
                        }

                        Icon {
                            anchors.centerIn: parent
                            name: "music_note"
                            size: 22
                            color: Theme.textTertiary
                            visible: !player.hasCover || !miniCoverImg.visible
                        }
                    }
                }

                // Инфо о треке
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: player.hasTrack ? player.trackTitle : qsTr("Нет активного трека")
                        font.family: Theme.fontDisplay
                        font.pixelSize: 13
                        font.bold: true
                        color: Theme.textPrimary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Text {
                        text: player.hasTrack ? (player.artist || qsTr("Неизвестный исполнитель")) : qsTr("Music Player")
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }

                // Кнопка разворачивания обратно в полноразмерное окно
                IconButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    iconSize: 18
                    iconName: "expand"
                    tooltipText: qsTr("Развернуть в полное окно")
                    onClicked: root.toggleMiniPlayer()
                }
            }

            // Нижний ряд: Управление воспроизведением и тонкий слайдер прогресса
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                IconButton {
                    implicitWidth: 30
                    implicitHeight: 30
                    iconSize: 18
                    iconName: "skip_previous"
                    enabled: player.hasTrack
                    tooltipText: qsTr("Предыдущий трек")
                    onClicked: player.playPrevious()
                }

                // Центральная круглая кнопка Play/Pause с мягким масштабированием
                Button {
                    id: miniPlayBtn
                    Accessible.name: player.isPlaying ? qsTr("Пауза") : qsTr("Воспроизвести")
                    enabled: player.hasTrack || player.queueCount > 0
                    implicitWidth: 32
                    implicitHeight: 32
                    padding: 0
                    scale: pressed ? 0.92 : (hovered ? 1.06 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    onClicked: player.togglePlayPause()

                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            name: player.isPlaying ? "pause" : "play_arrow"
                            size: 18
                            color: Theme.primaryText
                        }
                    }

                    background: Rectangle {
                        radius: 16
                        color: miniPlayBtn.hovered ? Qt.lighter(Theme.primary, 1.08) : Theme.primary
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    }
                }

                IconButton {
                    implicitWidth: 30
                    implicitHeight: 30
                    iconSize: 18
                    iconName: "skip_next"
                    enabled: player.hasTrack
                    tooltipText: qsTr("Следующий трек")
                    onClicked: player.playNext()
                }

                // Интерактивный прогресс трека
                Slider {
                    id: miniProgressSlider
                    Layout.fillWidth: true
                    from: 0
                    to: player.duration > 0 ? player.duration : 1
                    enabled: player.hasTrack && player.duration > 0
                    value: player.position

                    onMoved: {
                        if (player) {
                            player.setPosition(value);
                        }
                    }

                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                    }

                    WheelHandler {
                        target: miniProgressSlider
                        onWheel: (wheel) => {
                            if (!player || player.duration <= 0) return;
                            const step = 5000;
                            const delta = wheel.angleDelta.y > 0 ? step : -step;
                            const newPos = Math.max(0, Math.min(player.duration, player.position + delta));
                            player.setPosition(newPos);
                        }
                    }

                    background: Rectangle {
                        anchors.centerIn: parent
                        width: parent.availableWidth
                        height: (miniProgressSlider.hovered || miniProgressSlider.pressed) ? 6 : 4
                        radius: height / 2
                        color: Theme.sliderGroove
                        Behavior on height { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                        Rectangle {
                            width: Math.min(parent.width, Math.max(0, miniProgressSlider.visualPosition * parent.width))
                            height: parent.height
                            radius: parent.radius
                            color: Theme.primary
                        }
                    }

                    handle: Rectangle {
                        x: miniProgressSlider.leftPadding + miniProgressSlider.visualPosition * (miniProgressSlider.availableWidth - width)
                        y: miniProgressSlider.topPadding + miniProgressSlider.availableHeight / 2 - height / 2
                        width: miniProgressSlider.pressed ? 10 : (miniProgressSlider.hovered ? 8 : 0)
                        height: width
                        radius: width / 2
                        color: Theme.primary
                        visible: width > 0
                    }
                }

                Text {
                    text: player.positionText
                    font.pixelSize: 10
                    font.family: Theme.fontFamily
                    color: Theme.textSecondary
                }
            }
        }
    }

    // ================== ПЕРЕТАСКИВАНИЕ ФАЙЛОВ (DRAG & DROP) ==================
    DropArea {
        id: mainDropArea
        anchors.fill: parent
        z: 9998

        onEntered: (drag) => {
            if (drag.hasUrls) {
                drag.acceptProposedAction();
            }
        }

        onDropped: (drop) => {
            if (drop.hasUrls) {
                var urlsList = [];
                for (var i = 0; i < drop.urls.length; ++i) {
                    urlsList.push(drop.urls[i]);
                }
                var appendOnly = (drop.y > root.height * 0.65);
                var count = player.handleDroppedUrls(urlsList, appendOnly);
                if (count > 0) {
                    if (appendOnly) {
                        showToast(qsTr("Добавлено в очередь: %1 треков").arg(count));
                    } else {
                        showToast(qsTr("Воспроизведение: %1 треков").arg(count));
                    }
                }
                drop.acceptProposedAction();
            }
        }
    }

    // Всплывающий оверлей при перетаскивании файлов из Проводника
    Rectangle {
        anchors.fill: parent
        z: 9999
        visible: mainDropArea.containsDrag
        color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.90)

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            // Верхняя зона: Воспроизвести сейчас
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Theme.radiusLarge
                color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.16)
                border.color: Theme.primary
                border.width: 2

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 10

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        width: 60
                        height: 60
                        radius: 30
                        color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.25)

                        Icon {
                            anchors.centerIn: parent
                            name: "play_arrow"
                            size: 32
                            color: Theme.primary
                        }
                    }

                    Text {
                        text: qsTr("Сбросьте сюда, чтобы включить музыку сейчас")
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.fontTitle
                        font.bold: true
                        color: Theme.textPrimary
                        Layout.alignment: Qt.AlignHCenter
                    }

                    Text {
                        text: qsTr("Заменит очередь и начнёт играть с первого трека")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textSecondary
                        Layout.alignment: Qt.AlignHCenter
                    }
                }
            }

            // Нижняя зона: Добавить в очередь
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 90
                radius: Theme.radiusLarge
                color: Qt.rgba(Theme.secondary.r, Theme.secondary.g, Theme.secondary.b, 0.14)
                border.color: Theme.secondary
                border.width: 2

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 14

                    Rectangle {
                        width: 44
                        height: 44
                        radius: 22
                        color: Qt.rgba(Theme.secondary.r, Theme.secondary.g, Theme.secondary.b, 0.25)

                        Icon {
                            anchors.centerIn: parent
                            name: "playlist_add"
                            size: 24
                            color: Theme.secondary
                        }
                    }

                    ColumnLayout {
                        spacing: 2
                        Text {
                            text: qsTr("Сбросьте сюда для добавления в конец очереди")
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.fontSubtitle
                            font.bold: true
                            color: Theme.textPrimary
                        }
                        Text {
                            text: qsTr("Треки добавятся в очередь без прерывания текущей песни")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            color: Theme.textSecondary
                        }
                    }
                }
            }
        }
    }

    // Всплывающее уведомление (Toast)
    Toast {
        id: globalToast
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.nowPlayingOpen ? 180 : 92
        z: 10001
    }

    function showToast(msg) {
        globalToast.show(msg);
    }

    // Полноэкранный экран «Сейчас играет» (Now Playing View в стиле PixelPlayer)
    NowPlayingView {
        id: nowPlayingOverlay
        anchors.fill: parent
        z: 90
        originItem: floatingMiniPlayer
        player: player
        lyricsManager: lyricsManager
        whisperGenerator: whisperGenerator
        spatialManager: spatialManager
        isOpen: root.nowPlayingOpen
        queueOpen: root.queueDrawerOpen
        onShowToastRequested: (msg) => root.showToast(msg)
        onCloseRequested: root.nowPlayingOpen = false
        onOpenLyricsRequested: {
            nowPlayingOverlay.showLyrics = true;
        }
        onOpenQueueRequested: {
            root.toggleQueueDrawer();
        }
        onAddToPlaylistRequested: (path) => {
            var tr = player.getTrackProperties(path);
            if (!tr || !tr.id || tr.id <= 0) {
                tr = {
                    id: player.currentTrackId,
                    title: player.trackTitle,
                    artist: player.artist,
                    filePath: path
                };
            }
            addToPlaylistDialog.trackToAdd = tr;
            addToPlaylistDialog.open();
        }
        // Переход в раздел «Исполнители» к автору трека
        onOpenArtistRequested: (artistName) => {
            root.navigateToArtist(artistName);
        }
        // Переход в раздел «Альбомы» к альбому трека
        onOpenAlbumRequested: (albumName) => {
            root.navigateToAlbum(albumName, player.artist, player.currentTrackId);
        }
        onOpenTrackPropertiesRequested: {
            if (player.hasTrack) {
                propertiesDialog.trackData = player.getTrackProperties(player.currentFilePath);
                propertiesDialog.open();
            }
        }
        onOpenTagEditorRequested: (path) => {
            root.openTagEditorForTrack(path);
        }
        onOpenEqualizerRequested: {
            equalizerDialog.open();
        }
        floatingLyricsActive: desktopFloatingLyrics.visible
        onToggleFloatingLyricsRequested: root.toggleDesktopFloatingLyrics()
    }

    // Плавающий текст караоке на рабочем столе Windows (Desktop Floating Lyrics)
    DesktopFloatingLyrics {
        id: desktopFloatingLyrics
        player: player
        lyricsManager: lyricsManager
        visible: false
        onOpenMainWindowRequested: {
            root.show();
            root.raise();
            root.requestActivate();
        }
    }

    // Функция переключения плавающего текста
    function toggleDesktopFloatingLyrics() {
        desktopFloatingLyrics.visible = !desktopFloatingLyrics.visible;
        if (desktopFloatingLyrics.visible) {
            desktopFloatingLyrics.raise();
            desktopFloatingLyrics.requestActivate();
            root.showToast(qsTr("Плавающий текст на рабочем столе включён"));
        } else {
            root.showToast(qsTr("Плавающий текст скрыт"));
        }
    }

    // Выдвижная панель «Очередь воспроизведения» (Queue Drawer)
    QueueDrawer {
        id: queueDrawer
        z: 100
        isOpen: root.queueDrawerOpen
        onCloseRequested: root.queueDrawerOpen = false
    }

    // Полноэкранный режим историй Pulse Wrapped (Итоги прослушиваний)
    PulseWrappedOverlay {
        id: pulseWrappedOverlay
        anchors.fill: parent
        z: 110
        statsManager: statsManager
    }

    function openPulseWrapped() {
        pulseWrappedOverlay.open();
    }

    // Быстрый поиск и палитра команд Spotlight (Command Palette)
    SpotlightDialog {
        id: spotlightDialog
        player: player
        playlistManager: playlistManager
        onPlayTrackRequested: (trackData) => {
            if (trackData) {
                player.setQueue([trackData], 0);
                player.play();
            }
        }
        onOpenAlbumRequested: (albumId, albumData) => {
            albumsPage.openAlbumById(albumId, albumData, 0);
            root.currentSection = 1;
        }
        onOpenArtistRequested: (artistId, artistData) => {
            artistsPage.openArtistById(artistId, artistData);
            root.currentSection = 2;
        }
        onExecuteCommandRequested: (commandId) => {
            if (commandId === "shuffle_all") {
                root.shuffleAllTracks();
            } else if (commandId === "floating_lyrics") {
                root.toggleDesktopFloatingLyrics();
            } else if (commandId === "equalizer") {
                equalizerDialog.open();
            } else if (commandId === "focus_mode") {
                root.toggleFocusTrackKaraoke();
            } else if (commandId === "queue_drawer") {
                root.toggleQueueDrawer();
            } else if (commandId === "mini_player") {
                root.toggleMiniPlayer();
            } else if (commandId === "settings_page") {
                root.currentSection = 6;
            }
        }
    }

    function openSpotlight() {
        if (spotlightDialog) {
            spotlightDialog.open();
        } else if (searchInput) {
            searchInput.forceActiveFocus();
            searchInput.selectAll();
        }
    }
}
