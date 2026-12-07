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
    minimumWidth: isMiniPlayer ? 320 : Theme.minWindowWidth
    minimumHeight: isMiniPlayer ? 100 : Theme.minWindowHeight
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

    function shuffleAllTracks() {
        if (!trackModel || trackModel.count === 0) {
            root.showToast(qsTr("Медиатека пуста"));
            return;
        }
        player.shuffle = true;
        const randIdx = Math.floor(Math.random() * trackModel.count);
        player.setQueue(trackModel.getAllTracksAsList(), randIdx);
        player.play();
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

    function openNowPlaying() {
        if (typeof nowPlayingOverlay !== "undefined" && nowPlayingOverlay) {
            nowPlayingOverlay.showLyrics = true;
        }
        if (!navigationHistory.isRestoring && (!navigationHistory.current || navigationHistory.current.page !== "now_playing")) {
            var baseParams = (navigationHistory.current && navigationHistory.current.params)
                ? Object.assign({}, navigationHistory.current.params)
                : { section: root.currentSection };
            baseParams.nowPlaying = true;
            navigationHistory.navigate("now_playing", baseParams, root.getCurrentScrollY());
        }
        root.nowPlayingOpen = true;
    }

    function closeNowPlaying() {
        if (!navigationHistory.isRestoring && navigationHistory.current && navigationHistory.current.page === "now_playing" && navigationHistory.canGoBack) {
            navigationHistory.back(root.getCurrentScrollY());
            return;
        }
        root.nowPlayingOpen = false;
    }

    function toggleNowPlaying() {
        if (root.focusTrackKaraokeMode) {
            root.focusTrackKaraokeMode = false;
            root.currentSection = savedSectionBeforeFocus !== undefined ? savedSectionBeforeFocus : 0;
        }
        if (root.nowPlayingOpen) {
            root.closeNowPlaying();
        } else {
            root.openNowPlaying();
        }
    }

    // Горячая клавиша Ctrl+K для экрана «Сейчас играет» (Now Playing / Караоке)
    Shortcut {
        sequence: "Ctrl+K"
        onActivated: root.toggleNowPlaying()
    }

    // Клавиатурные сокращения для навигации по истории
    Shortcut {
        sequences: [StandardKey.Back, "Alt+Left"]
        onActivated: root.handleBack()
    }
    Shortcut {
        sequences: [StandardKey.Forward, "Alt+Right"]
        onActivated: root.handleForward()
    }

    // Связка с C++ GlobalKeyFilter для 100% перехвата Ctrl+K на любой раскладке клавиатуры,
    // а также боковых кнопок мыши для перемещения назад и вперёд
    Connections {
        target: (typeof globalKeyFilter !== "undefined") ? globalKeyFilter : null
        function onNavigateBackRequested() {
            root.handleBack();
        }
        function onNavigateForwardRequested() {
            root.handleForward();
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

    // Выход из верхнего модального диалога/меню, очереди, «Сейчас играет» или режима фокуса по Escape
    Shortcut {
        sequence: "Escape"
        enabled: root.hasOpenOverlay()
        onActivated: {
            if (root.closeTopOverlay()) {
                return;
            }
            if (root.nowPlayingOpen) {
                root.closeNowPlaying();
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

    Shortcut { sequence: "Ctrl+1"; onActivated: root.goToSection(9) }
    Shortcut { sequence: "Ctrl+2"; onActivated: root.goToSection(0) }
    Shortcut { sequence: "Ctrl+3"; onActivated: root.goToSection(1) }
    Shortcut { sequence: "Ctrl+4"; onActivated: root.goToSection(2) }
    Shortcut { sequence: "Ctrl+5"; onActivated: root.goToSection(8) }
    Shortcut { sequence: "Ctrl+6"; onActivated: root.goToSection(10) }
    Shortcut { sequence: "Ctrl+7"; onActivated: root.goToSection(11) }
    Shortcut { sequence: "Ctrl+8"; onActivated: root.goToSection(6) }

    // ================== ЕДИНЫЙ СЕРВИС ИСТОРИИ НАВИГАЦИИ ==================
    NavigationHistory {
        id: navigationHistory
        onApplyRequested: (targetItem) => root.applyNavState(targetItem)
    }

    function sectionPageName(sec) {
        switch (sec) {
            case 9: return "home";
            case 0: return "tracks";
            case 1: return "albums";
            case 2: return "artists";
            case 8: return "favorites";
            case 10: return "playlists";
            case 11: return "spotify";
            case 7: return "daily_playlist";
            case 5: return "stats";
            case 6: return "settings";
            case 3: return "folders";
            case 4: return "lyrics";
            default: return "section_" + sec;
        }
    }

    function getCurrentScrollY() {
        switch (root.currentSection) {
            case 9: return (typeof homePage !== "undefined" && homePage && homePage.currentScrollY) ? homePage.currentScrollY() : 0;
            case 0: return (tracksPage && tracksPage.currentScrollY) ? tracksPage.currentScrollY() : 0;
            case 1: return (albumsPage && albumsPage.currentScrollY) ? albumsPage.currentScrollY() : 0;
            case 2: return (artistsPage && artistsPage.currentScrollY) ? artistsPage.currentScrollY() : 0;
            case 8: return (typeof favoritesPage !== "undefined" && favoritesPage && favoritesPage.currentScrollY) ? favoritesPage.currentScrollY() : 0;
            case 7: return (typeof dailyPlaylistPage !== "undefined" && dailyPlaylistPage && dailyPlaylistPage.currentScrollY) ? dailyPlaylistPage.currentScrollY() : 0;
            case 10: return (typeof playlistsPage !== "undefined" && playlistsPage && playlistsPage.currentScrollY) ? playlistsPage.currentScrollY() : 0;
            case 5: return (typeof statsPage !== "undefined" && statsPage && statsPage.currentScrollY) ? statsPage.currentScrollY() : 0;
            case 6: return (typeof settingsPage !== "undefined" && settingsPage && settingsPage.currentScrollY) ? settingsPage.currentScrollY() : 0;
            default: return 0;
        }
    }

    function restoreScrollY(sec, y) {
        if (!y || y <= 0) return;
        Qt.callLater(function() {
            switch (sec) {
                case 9: if (typeof homePage !== "undefined" && homePage && homePage.setScrollY) homePage.setScrollY(y); break;
                case 0: if (tracksPage && tracksPage.setScrollY) tracksPage.setScrollY(y); break;
                case 1: if (albumsPage && albumsPage.setScrollY) albumsPage.setScrollY(y); break;
                case 2: if (artistsPage && artistsPage.setScrollY) artistsPage.setScrollY(y); break;
                case 8: if (typeof favoritesPage !== "undefined" && favoritesPage && favoritesPage.setScrollY) favoritesPage.setScrollY(y); break;
                case 7: if (typeof dailyPlaylistPage !== "undefined" && dailyPlaylistPage && dailyPlaylistPage.setScrollY) dailyPlaylistPage.setScrollY(y); break;
                case 10: if (typeof playlistsPage !== "undefined" && playlistsPage && playlistsPage.setScrollY) playlistsPage.setScrollY(y); break;
                case 5: if (typeof statsPage !== "undefined" && statsPage && statsPage.setScrollY) statsPage.setScrollY(y); break;
                case 6: if (typeof settingsPage !== "undefined" && settingsPage && settingsPage.setScrollY) settingsPage.setScrollY(y); break;
            }
        });
    }

    // Модальные диалоги, меню и оверлеи, блокирующие навигацию «Вперёд» (кроме обычного экрана «Сейчас играет»)
    function hasBlockingOverlay() {
        if (typeof spotlightDialog !== "undefined" && spotlightDialog && spotlightDialog.isOpen) return true;
        if (typeof trackContextMenu !== "undefined" && trackContextMenu && trackContextMenu.opened) return true;
        if (typeof deleteTrackDialog !== "undefined" && deleteTrackDialog && deleteTrackDialog.opened) return true;
        if (typeof tagEditorDialog !== "undefined" && tagEditorDialog && tagEditorDialog.opened) return true;
        if (typeof addToPlaylistDialog !== "undefined" && addToPlaylistDialog && addToPlaylistDialog.opened) return true;
        if (typeof propertiesDialog !== "undefined" && propertiesDialog && propertiesDialog.opened) return true;
        if (typeof clearStatsConfirmDialog !== "undefined" && clearStatsConfirmDialog && clearStatsConfirmDialog.opened) return true;
        if (typeof equalizerDialog !== "undefined" && equalizerDialog && equalizerDialog.opened) return true;
        if (typeof globalSignalPathDialog !== "undefined" && globalSignalPathDialog && globalSignalPathDialog.opened) return true;
        if (typeof batchTagDialog !== "undefined" && batchTagDialog && batchTagDialog.opened) return true;
        if (typeof abxComparatorDialog !== "undefined" && abxComparatorDialog && abxComparatorDialog.opened) return true;
        if (root.nowPlayingOpen && typeof nowPlayingOverlay !== "undefined" && nowPlayingOverlay && nowPlayingOverlay.hasOpenPopup()) return true;
        if (root.currentSection === 1 && albumsPage && albumsPage.hasOpenPopup()) return true;
        if (root.currentSection === 2 && artistsPage && artistsPage.hasOpenPopup()) return true;
        if (root.currentSection === 10 && typeof playlistsPage !== "undefined" && playlistsPage && playlistsPage.hasOpenPopup()) return true;
        if (root.currentSection === 4 && typeof lyricsPage !== "undefined" && lyricsPage && lyricsPage.hasOpenPopup()) return true;
        if (root.currentSection === 6 && typeof settingsPage !== "undefined" && settingsPage && settingsPage.hasOpenPopup()) return true;
        if (root.currentSection === 11 && typeof spotifyPage !== "undefined" && spotifyPage && spotifyPage.hasOpenPopup()) return true;
        if (typeof pulseWrappedOverlay !== "undefined" && pulseWrappedOverlay && pulseWrappedOverlay.isOpen) return true;
        if (root.queueDrawerOpen) return true;
        if (root.focusTrackKaraokeMode) return true;
        return false;
    }

    // Проверка наличия открытых оверлеев/диалогов/меню (включая «Сейчас играет» для доступности кнопки «Назад»)
    function hasOpenOverlay() {
        return root.hasBlockingOverlay() || root.nowPlayingOpen;
    }

    // Закрытие самого верхнего блокирующего оверлея/диалога/меню без затрагивания истории страниц
    function closeTopOverlay() {
        if (typeof spotlightDialog !== "undefined" && spotlightDialog && spotlightDialog.isOpen) {
            spotlightDialog.close();
            return true;
        }
        if (typeof trackContextMenu !== "undefined" && trackContextMenu && trackContextMenu.opened) {
            trackContextMenu.close();
            return true;
        }
        if (typeof deleteTrackDialog !== "undefined" && deleteTrackDialog && deleteTrackDialog.opened) {
            deleteTrackDialog.close();
            return true;
        }
        if (typeof tagEditorDialog !== "undefined" && tagEditorDialog && tagEditorDialog.opened) {
            tagEditorDialog.close();
            return true;
        }
        if (typeof addToPlaylistDialog !== "undefined" && addToPlaylistDialog && addToPlaylistDialog.opened) {
            addToPlaylistDialog.close();
            return true;
        }
        if (typeof propertiesDialog !== "undefined" && propertiesDialog && propertiesDialog.opened) {
            propertiesDialog.close();
            return true;
        }
        if (typeof clearStatsConfirmDialog !== "undefined" && clearStatsConfirmDialog && clearStatsConfirmDialog.opened) {
            clearStatsConfirmDialog.close();
            return true;
        }
        if (typeof equalizerDialog !== "undefined" && equalizerDialog && equalizerDialog.opened) {
            equalizerDialog.close();
            return true;
        }
        if (typeof globalSignalPathDialog !== "undefined" && globalSignalPathDialog && globalSignalPathDialog.opened) {
            globalSignalPathDialog.close();
            return true;
        }
        if (typeof abxComparatorDialog !== "undefined" && abxComparatorDialog && abxComparatorDialog.opened) {
            abxComparatorDialog.close();
            return true;
        }
        if (typeof batchTagDialog !== "undefined" && batchTagDialog && batchTagDialog.opened) {
            batchTagDialog.close();
            return true;
        }
        if (root.nowPlayingOpen && typeof nowPlayingOverlay !== "undefined" && nowPlayingOverlay && nowPlayingOverlay.closeTopPopup()) {
            return true;
        }
        if (root.currentSection === 1 && albumsPage && albumsPage.closeTopPopup()) return true;
        if (root.currentSection === 2 && artistsPage && artistsPage.closeTopPopup()) return true;
        if (root.currentSection === 10 && typeof playlistsPage !== "undefined" && playlistsPage && playlistsPage.closeTopPopup()) return true;
        if (root.currentSection === 4 && typeof lyricsPage !== "undefined" && lyricsPage && lyricsPage.closeTopPopup()) return true;
        if (root.currentSection === 6 && typeof settingsPage !== "undefined" && settingsPage && settingsPage.closeTopPopup()) return true;
        if (root.currentSection === 11 && typeof spotifyPage !== "undefined" && spotifyPage && spotifyPage.closeTopPopup()) return true;
        if (typeof pulseWrappedOverlay !== "undefined" && pulseWrappedOverlay && pulseWrappedOverlay.isOpen) {
            pulseWrappedOverlay.close();
            return true;
        }
        if (root.queueDrawerOpen) {
            root.queueDrawerOpen = false;
            return true;
        }
        if (root.focusTrackKaraokeMode) {
            root.toggleFocusTrackKaraoke();
            return true;
        }
        return false;
    }

    property real lastNavActionTime: 0

    function handleBack() {
        var now = Date.now();
        if (now - root.lastNavActionTime < 45) return;
        root.lastNavActionTime = now;

        // 1. Сначала закрываем диалоги/меню/очередь без изменения истории страниц
        if (root.closeTopOverlay()) {
            return;
        }

        // 2. Идём назад по истории (включая выход из «Сейчас играет» обратно к странице/артисту/альбому)
        if (!navigationHistory.back(root.getCurrentScrollY()) && root.nowPlayingOpen) {
            root.nowPlayingOpen = false;
        }
    }

    function handleForward() {
        var now = Date.now();
        if (now - root.lastNavActionTime < 45) return;
        root.lastNavActionTime = now;

        // Диалоги/меню блокируют «Вперёд», но с обычного экрана «Сейчас играет» можно шагнуть вперёд по истории
        if (root.hasBlockingOverlay()) {
            return;
        }

        navigationHistory.forward(root.getCurrentScrollY());
    }

    readonly property bool canGoBack: root.hasOpenOverlay() || navigationHistory.canGoBack
    readonly property bool canGoForward: !root.hasBlockingOverlay() && navigationHistory.canGoForward

    function applyNavState(st) {
        if (!st) return;
        var params = st.params || {};

        if (st.page === "now_playing") {
            if (typeof nowPlayingOverlay !== "undefined" && nowPlayingOverlay) {
                nowPlayingOverlay.showLyrics = true;
            }
            root.nowPlayingOpen = true;
            return;
        }

        if (root.nowPlayingOpen) {
            root.nowPlayingOpen = false;
        }

        if (searchInput && searchInput.text !== (params.searchText || "")) {
            searchInput.text = params.searchText || "";
        }

        const prevSection = root.currentSection;
        if (params.section !== undefined && root.currentSection !== params.section) {
            root.currentSection = params.section;
        }

        if (albumsPage) {
            if (st.page === "album_detail" && params.albumId > 0) {
                albumsPage.openAlbumById(params.albumId, params.albumData, params.returnSection, params.returnArtistId, params.returnArtistData);
            } else if (prevSection === 1 && root.currentSection === 1 && albumsPage.selectedAlbumId !== -1) {
                // Сбрасываем выбор сразу только внутри уже активной вкладки Альбомы;
                // при уходе на другую вкладку сброс произойдёт в onOpacityChanged после затухания, чтобы сетка не проскакивала поверх.
                albumsPage.resetSelectionDirect();
            }
        }

        if (artistsPage) {
            if (st.page === "artist_detail" && params.artistId !== undefined && params.artistId !== -1 && params.artistId !== 0) {
                if (artistsPage.selectedArtistId === params.artistId) {
                    artistsPage.artistDetailTab = params.artistTab || ((params.artistData && params.artistData.isOnlineOnly) || params.artistId < -1 ? "discography" : "albums");
                } else {
                    artistsPage.openArtistById(params.artistId, params.artistData, params.artistTab);
                }
            } else if (prevSection === 2 && root.currentSection === 2 && artistsPage.selectedArtistId !== -1) {
                artistsPage.resetSelectionDirect();
            }
        }

        if (typeof playlistsPage !== "undefined" && playlistsPage) {
            if (st.page === "playlist_detail" && params.playlistId > 0) {
                playlistsPage.openPlaylist(params.playlistId, params.playlistData);
            } else if (prevSection === 10 && root.currentSection === 10 && playlistsPage.selectedPlaylistId !== -1) {
                playlistsPage.resetSelectionDirect();
            }
        }

        if (st.page === "tracks" && trackModel) {
            trackModel.smartFilter = params.smartFilter || "all";
        }

        if (st.page === "stats") {
            if (typeof statsManager !== "undefined" && statsManager && params.statsPeriod !== undefined) {
                statsManager.setPeriod(params.statsPeriod);
            }
            if (typeof statsPage !== "undefined" && statsPage && params.statsTopTab !== undefined) {
                statsPage.currentTopTab = params.statsTopTab;
            }
        }

        if (st.page === "settings" && typeof settingsPage !== "undefined" && settingsPage) {
            settingsPage.currentCategory = (params.settingsCategory !== undefined) ? params.settingsCategory : 0;
        }

        if (st.page === "spotify" && typeof spotifyPage !== "undefined" && spotifyPage) {
            spotifyPage.activeTab = (params.spotifyTab !== undefined) ? params.spotifyTab : 0;
        }

        if (st.scrollY !== undefined && st.scrollY > 0) {
            root.restoreScrollY(params.section, st.scrollY);
        }
    }

    function goToSection(sec) {
        var page = root.sectionPageName(sec);
        var params = { section: sec };
        if (sec === 0 && typeof trackModel !== "undefined" && trackModel) {
            params.smartFilter = trackModel.smartFilter;
        }
        if (sec === 5) {
            if (typeof statsManager !== "undefined" && statsManager) {
                params.statsPeriod = statsManager.period;
            }
            if (typeof statsPage !== "undefined" && statsPage) {
                params.statsTopTab = statsPage.currentTopTab;
            }
        }
        if (sec === 6 && typeof settingsPage !== "undefined" && settingsPage) {
            params.settingsCategory = settingsPage.currentCategory;
        }
        if (sec === 11 && typeof spotifyPage !== "undefined" && spotifyPage) {
            params.spotifyTab = spotifyPage.activeTab;
        }

        var prevScroll = root.getCurrentScrollY();
        if (root.currentSection === sec) {
            if (sec === 0 && typeof trackModel !== "undefined" && trackModel && trackModel.smartFilter !== "all") {
                params.smartFilter = "all";
                navigationHistory.navigate("tracks", params, prevScroll);
                trackModel.smartFilter = "all";
                return;
            }
            if (sec === 1 && albumsPage && albumsPage.selectedAlbumId !== -1) {
                navigationHistory.navigate("albums", params, prevScroll);
                albumsPage.resetSelectionDirect();
                return;
            }
            if (sec === 2 && artistsPage && artistsPage.selectedArtistId !== -1) {
                navigationHistory.navigate("artists", params, prevScroll);
                artistsPage.resetSelectionDirect();
                return;
            }
            if (sec === 10 && typeof playlistsPage !== "undefined" && playlistsPage && playlistsPage.selectedPlaylistId !== -1) {
                navigationHistory.navigate("playlists", params, prevScroll);
                playlistsPage.resetSelectionDirect();
                return;
            }
            // Повторное нажатие на текущую вкладку не создаёт дублей в истории
            navigationHistory.navigate(page, params, prevScroll);
            return;
        }

        navigationHistory.navigate(page, params, prevScroll);
        root.currentSection = sec;
    }

    function openAlbum(albumId, albumData, returnSection, returnArtistId, returnArtistData) {
        var params = {
            section: 1,
            albumId: albumId,
            albumData: albumData,
            returnSection: returnSection !== undefined ? returnSection : -1,
            returnArtistId: returnArtistId !== undefined ? returnArtistId : -1,
            returnArtistData: returnArtistData !== undefined ? returnArtistData : null
        };
        navigationHistory.navigate("album_detail", params, root.getCurrentScrollY());
        root.currentSection = 1;
        if (albumsPage) {
            albumsPage.openAlbumById(albumId, albumData, returnSection, returnArtistId, returnArtistData);
        }
    }

    function openArtist(artistId, artistData) {
        var isOnline = (artistData && artistData.isOnlineOnly) || (artistId < -1);
        var params = {
            section: 2,
            artistId: artistId,
            artistData: artistData,
            artistTab: isOnline ? "discography" : "albums"
        };
        navigationHistory.navigate("artist_detail", params, root.getCurrentScrollY());
        root.currentSection = 2;
        if (artistsPage) {
            artistsPage.openArtistById(artistId, artistData, params.artistTab);
        }
    }

    function openPlaylist(playlistId, playlistData) {
        var params = {
            section: 10,
            playlistId: playlistId,
            playlistData: playlistData
        };
        navigationHistory.navigate("playlist_detail", params, root.getCurrentScrollY());
        root.currentSection = 10;
        if (typeof playlistsPage !== "undefined" && playlistsPage) {
            playlistsPage.openPlaylist(playlistId, playlistData);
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
            root.goToSection(11);
            if (typeof spotifyPage !== "undefined" && spotifyPage) {
                spotifyPage.openArtistSearch(name);
            }
            root.nowPlayingOpen = false;
            return;
        }

        const data = artistModel.getArtistByName(name);
        if (!data || data.id === undefined || data.id === null) {
            root.goToSection(11);
            if (typeof spotifyPage !== "undefined" && spotifyPage) {
                spotifyPage.openArtistSearch(name);
            }
            root.nowPlayingOpen = false;
            return;
        }
        root.openArtist(data.id, data);
        root.nowPlayingOpen = false;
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
            root.goToSection(11);
            if (typeof SpotifyManager !== "undefined" && SpotifyManager) {
                SpotifyManager.searchSpotify(name);
            }
            root.nowPlayingOpen = false;
            return;
        }

        var data = (trackId && trackId > 0 && albumModel.getAlbumByTrackId)
            ? albumModel.getAlbumByTrackId(trackId)
            : null;
        if (!data || data.id === undefined || data.id === null) {
            data = albumModel.getAlbumByName(name, artistName || "");
        }
        if (!data || data.id === undefined || data.id === null) {
            root.goToSection(11);
            if (typeof SpotifyManager !== "undefined" && SpotifyManager) {
                SpotifyManager.searchSpotify(name);
            }
            root.nowPlayingOpen = false;
            return;
        }
        root.openAlbum(data.id, data, 0);
        root.nowPlayingOpen = false;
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

    // Сворачиваемая боковая панель и карточка текущего трека (в стиле Spotify)
    property bool sidebarCollapsed: false
    property bool nowPlayingCollapsed: !player.hasTrack
    property bool nowPlayingOpen: false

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

    // Интеграция с Windows 10/11 SMTC (виджет громкости / экрана блокировки и медиа-клавиши наушников)
    WindowsSmtcManager {
        id: windowsSmtcManager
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
        onEqChanged: (enabled, preampDb, gains, bassDb, trebleDb, balance, mono) => {
            player.updateEqualizer(enabled, preampDb, gains, bassDb, trebleDb, balance, mono)
        }
        onAdvancedDspChanged: {
            player.updateAdvancedDsp(
                eqManager.limiterEnabled,
                eqManager.crossfeedEnabled,
                eqManager.crossfeedLevel,
                eqManager.autoEqRaw,
                eqManager.autoEqPreamp,
                eqManager.loudnessEnabled,
                eqManager.nightModeEnabled,
                eqManager.warmthEnabled ? eqManager.warmthLevel : 0.0,
                eqManager.subHarmonicEnabled ? eqManager.subHarmonicLevel : 0.0
            )
        }
        Component.onCompleted: {
            player.setPreampFactor(eqManager.effectivePreampFactor())
            player.updateEqualizer(
                eqManager.enabled,
                eqManager.preamp,
                eqManager.gainsList(),
                eqManager.bass,
                eqManager.treble,
                eqManager.balance,
                eqManager.mono
            )
            player.updateAdvancedDsp(
                eqManager.limiterEnabled,
                eqManager.crossfeedEnabled,
                eqManager.crossfeedLevel,
                eqManager.autoEqRaw,
                eqManager.autoEqPreamp,
                eqManager.loudnessEnabled,
                eqManager.nightModeEnabled,
                eqManager.warmthEnabled ? eqManager.warmthLevel : 0.0,
                eqManager.subHarmonicEnabled ? eqManager.subHarmonicLevel : 0.0
            )
            eqManager.onAudioDeviceChanged(player.currentAudioDeviceId, player.currentAudioDeviceName)
        }
    }

    // Включаем живой 512-точечный FFT-анализатор спектра только когда открыт диалог эквалайзера
    Binding {
        target: player
        property: "spectrumActive"
        value: equalizerDialog.opened
    }

    Connections {
        target: player
        function onAudioDeviceChanged() {
            eqManager.onAudioDeviceChanged(player.currentAudioDeviceId, player.currentAudioDeviceName)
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
                    root.openPlaylist(newId, playlistManager.getPlaylistDetails(newId));
                }
            } else {
                root.showToast(qsTr("Не удалось импортировать плейлист"));
            }
        }
    }

    Component.onCompleted: {
        navigationHistory.init("home", { section: 9 });
        if (folderModel.count > 0) {
            scanner.rescanAll();
        } else if (scanner.shouldPromptForMusicFolder()) {
            Qt.callLater(() => firstLaunchFolderDialog.open());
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
            qsTr("Все аудиофайлы (*.mp3 *.flac *.wav *.ogg *.oga *.opus *.m4a *.alac *.aac *.aiff *.aif *.wma *.wv *.ape *.mpc *.tta *.dsf *.dff)"),
            qsTr("Lossless / DSD (*.flac *.wav *.aiff *.aif *.wv *.ape *.alac *.tta *.dsf *.dff)"),
            qsTr("Opus / OGG (*.opus *.ogg *.oga)"),
            qsTr("MP3 / AAC / M4A (*.mp3 *.aac *.m4a *.wma)"),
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
            scanner.markMusicFolderPromptHandled();
            scanner.addFolder(selectedFolder);
        }
    }

    // Стартовый диалог выбора папки с музыкой при самом первом запуске (когда библиотека ещё пустая)
    Dialog {
        id: firstLaunchFolderDialog
        anchors.centerIn: parent
        modal: true
        width: 440
        padding: 24
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        onRejected: scanner.markMusicFolderPromptHandled()

        Overlay.modal: Rectangle {
            color: Qt.rgba(0, 0, 0, 0.62)
            Behavior on opacity { NumberAnimation { duration: Theme.animNormal } }
        }

        background: GlassSurface {
            radius: Theme.radiusLarge
            elevationShadow: true
        }

        contentItem: ColumnLayout {
            spacing: 16

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    Layout.preferredWidth: 42
                    Layout.preferredHeight: 42
                    radius: Theme.radiusMedium
                    color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.18)

                    Icon {
                        anchors.centerIn: parent
                        name: "folder_open"
                        size: 22
                        color: Theme.primary
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: qsTr("Добро пожаловать в Pulse")
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.fontTitle
                        font.bold: true
                        color: Theme.textPrimary
                    }

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: qsTr("Первый запуск")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontCaption
                        color: Theme.primary
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                text: qsTr("Выберите папку, в которой хранится ваша музыка, чтобы Pulse просканировал треки, альбомы и обложки.")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                color: Theme.textSecondary
                wrapMode: Text.WordWrap
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Item { Layout.fillWidth: true }

                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("Пропустить")
                    onClicked: {
                        scanner.markMusicFolderPromptHandled();
                        firstLaunchFolderDialog.close();
                    }
                }

                ExpressiveButton {
                    variant: "filled"
                    iconName: "folder_open"
                    text: qsTr("Выбрать папку")
                    onClicked: {
                        scanner.markMusicFolderPromptHandled();
                        firstLaunchFolderDialog.close();
                        folderDialog.open();
                    }
                }
            }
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
                root.openNowPlaying();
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
            color: Qt.rgba(0, 0, 0, 0.34)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: GlassSurface {
            radius: Theme.radiusCard
            surfaceColor: Theme.surfaceContainerHighest
            elevationShadow: true
            live: false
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
    Popup {
        id: tagEditorDialog
        property string filePath: ""
        property string editTitle: ""
        property string editArtist: ""
        property string editAlbum: ""
        property string editYear: ""
        property string editGenre: ""
        property string editTrackNumber: ""

        anchors.centerIn: parent
        modal: true
        dim: true
        width: 440
        padding: 22
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        onOpened: {
            tagTitleInput.cursorPosition = 0;
            tagArtistInput.cursorPosition = 0;
            tagAlbumInput.cursorPosition = 0;
            tagGenreInput.cursorPosition = 0;
        }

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
            color: Qt.rgba(0, 0, 0, 0.58)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: GlassSurface {
            radius: Theme.radiusCard
            surfaceColor: Theme.surfaceContainerHighest
            elevationShadow: true
            live: false
        }

        contentItem: ColumnLayout {
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Icon {
                    name: "edit"
                    size: 20
                    color: Theme.accent
                }

                Text {
                    text: qsTr("Редактирование аудиотегов")
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.fontHeader
                    font.bold: true
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                }

                IconButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    iconSize: 18
                    iconName: "close"
                    onClicked: tagEditorDialog.close()
                }
            }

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
                    background: Rectangle {
                        color: Theme.pillFill
                        radius: Theme.radiusSmall
                        border.width: tagTitleInput.activeFocus ? 1 : 0
                        border.color: Theme.accent
                    }
                }

                Text { text: qsTr("Исполнитель:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagArtistInput
                    text: tagEditorDialog.editArtist
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                    background: Rectangle {
                        color: Theme.pillFill
                        radius: Theme.radiusSmall
                        border.width: tagArtistInput.activeFocus ? 1 : 0
                        border.color: Theme.accent
                    }
                }

                Text { text: qsTr("Альбом:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagAlbumInput
                    text: tagEditorDialog.editAlbum
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                    background: Rectangle {
                        color: Theme.pillFill
                        radius: Theme.radiusSmall
                        border.width: tagAlbumInput.activeFocus ? 1 : 0
                        border.color: Theme.accent
                    }
                }

                Text { text: qsTr("Год:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagYearInput
                    validator: IntValidator { bottom: 0; top: 9999 }
                    Accessible.name: qsTr("Год выпуска")
                    text: tagEditorDialog.editYear
                    color: Theme.textPrimary
                    Layout.preferredWidth: 100
                    background: Rectangle {
                        color: Theme.pillFill
                        radius: Theme.radiusSmall
                        border.width: tagYearInput.activeFocus ? 1 : 0
                        border.color: Theme.accent
                    }
                }

                Text { text: qsTr("Жанр:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagGenreInput
                    text: tagEditorDialog.editGenre
                    color: Theme.textPrimary
                    Layout.fillWidth: true
                    background: Rectangle {
                        color: Theme.pillFill
                        radius: Theme.radiusSmall
                        border.width: tagGenreInput.activeFocus ? 1 : 0
                        border.color: Theme.accent
                    }
                }

                Text { text: qsTr("Номер трека:"); color: Theme.textSecondary; font.pixelSize: Theme.fontCaption }
                TextField {
                    id: tagTrackNumInput
                    validator: IntValidator { bottom: 0; top: 9999 }
                    Accessible.name: qsTr("Номер трека")
                    text: tagEditorDialog.editTrackNumber
                    color: Theme.textPrimary
                    Layout.preferredWidth: 100
                    background: Rectangle {
                        color: Theme.pillFill
                        radius: Theme.radiusSmall
                        border.width: tagTrackNumInput.activeFocus ? 1 : 0
                        border.color: Theme.accent
                    }
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 10
                Layout.topMargin: 6

                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("Отмена")
                    onClicked: tagEditorDialog.close()
                }

                ExpressiveButton {
                    variant: "filled"
                    iconName: "check"
                    text: qsTr("Сохранить")
                    onClicked: {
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
                        tagEditorDialog.close();
                    }
                }
            }
        }
    }

    // Диалог добавления трека в плейлист
    Dialog {
        id: addToPlaylistDialog
        property var trackToAdd: null
        header: Item {}
        footer: Item {}
        anchors.centerIn: parent
        modal: true
        width: 380
        padding: 22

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
            color: Qt.rgba(0, 0, 0, 0.34)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: GlassSurface {
            radius: Theme.radiusCard
            surfaceColor: Theme.surfaceContainerHighest
            elevationShadow: true
            live: false
        }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: qsTr("Добавить в плейлист")
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.fontHeader
                    font.bold: true
                    color: Theme.glassTextPrimary
                    Layout.fillWidth: true
                }
                IconButton {
                    iconName: "close"
                    iconSize: 16
                    variant: "glass"
                    implicitWidth: 32
                    implicitHeight: 32
                    onClicked: addToPlaylistDialog.close()
                }
            }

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

    // Диалог детальных свойств аудиофайла (единый стиль Liquid Glass без стандартной серой шапки)
    Dialog {
        id: propertiesDialog
        property var trackData: null
        header: Item {}
        footer: Item {}
        anchors.centerIn: parent
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        width: Math.min(580, root.width - 32)
        padding: 22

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
            color: Qt.rgba(0, 0, 0, 0.34)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: GlassSurface {
            radius: Theme.radiusCard
            surfaceColor: Theme.surfaceContainerHighest
            elevationShadow: true
            live: false
        }

        contentItem: ColumnLayout {
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Text {
                    text: qsTr("Свойства аудиофайла")
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.fontHeader
                    font.bold: true
                    color: Theme.glassTextPrimary
                    Layout.fillWidth: true
                }

                IconButton {
                    iconName: "close"
                    iconSize: 16
                    variant: "glass"
                    implicitWidth: 32
                    implicitHeight: 32
                    onClicked: propertiesDialog.close()
                }
            }

            RowLayout {
                spacing: 12
                Layout.fillWidth: true

                Rectangle {
                    width: 50
                    height: 50
                    radius: Theme.radiusMedium
                    color: Theme.glassCardFill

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
            color: Qt.rgba(0, 0, 0, 0.34)
            Behavior on opacity { NumberAnimation { duration: Theme.duration(200) } }
        }

        background: GlassSurface {
            implicitWidth: 380
            implicitHeight: 160
            radius: Theme.radiusCard
            surfaceColor: Theme.surfaceContainerHighest
            elevationShadow: true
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

    component EqHorizontalSlider : RowLayout {
        property string labelText: ""
        property real fromValue: -12.0
        property real toValue: 12.0
        property real stepValue: 0.5
        property real currentValue: 0.0
        property string valueText: "0.0 dB"
        property bool isModified: Math.abs(currentValue) > 0.01
        property bool centerZero: true
        signal valueChangedByUser(real newValue)
        signal resetRequested()

        Layout.fillWidth: true
        spacing: 8

        Text {
            text: labelText
            font.pixelSize: Theme.fontCaption
            color: Theme.textSecondary
            Layout.preferredWidth: 108
            elide: Text.ElideRight

            TapHandler {
                onDoubleTapped: resetRequested()
            }
        }

        Slider {
            id: hSlider
            Layout.fillWidth: true
            implicitHeight: 26
            from: fromValue
            to: toValue
            stepSize: stepValue
            Component.onCompleted: value = currentValue
            onMoved: valueChangedByUser(value)

            Binding {
                target: hSlider
                property: "value"
                value: currentValue
                when: !hSlider.pressed
            }

            HoverHandler { cursorShape: Qt.PointingHandCursor }

            WheelHandler {
                target: hSlider
                onWheel: (wheel) => {
                    var delta = (wheel.angleDelta.y > 0) ? stepValue : -stepValue;
                    var nextVal = Math.max(fromValue, Math.min(toValue, currentValue + delta));
                    valueChangedByUser(nextVal);
                }
            }

            background: Rectangle {
                x: hSlider.leftPadding
                y: hSlider.topPadding + hSlider.availableHeight / 2 - height / 2
                width: hSlider.availableWidth
                height: 4
                radius: 2
                color: Theme.sliderGroove

                // Подсветка от центра (для -12..+12 и L/R) либо от левого края
                Rectangle {
                    x: centerZero ? Math.min(parent.width * 0.5, hSlider.visualPosition * parent.width) : 0
                    width: centerZero
                        ? Math.abs(hSlider.visualPosition * parent.width - parent.width * 0.5)
                        : hSlider.visualPosition * parent.width
                    height: parent.height
                    radius: 2
                    color: Theme.accent
                }

                Rectangle {
                    visible: centerZero
                    x: parent.width * 0.5 - 1
                    y: -3
                    width: 2
                    height: 10
                    radius: 1
                    color: Theme.textTertiary
                    opacity: 0.55
                }
            }

            handle: Rectangle {
                implicitWidth: 15
                implicitHeight: 15
                x: hSlider.leftPadding + hSlider.visualPosition * (hSlider.availableWidth - width)
                y: hSlider.topPadding + hSlider.availableHeight / 2 - height / 2
                width: 15
                height: 15
                radius: 8
                color: hSlider.hovered ? Theme.textOnAccent : Theme.accent
                border.color: Theme.isDark ? Qt.rgba(0, 0, 0, 0.3) : Qt.rgba(1, 1, 1, 0.5)
                border.width: 1
                scale: hSlider.pressed ? 1.15 : (hSlider.hovered ? 1.08 : 1.0)
                Behavior on scale { NumberAnimation { duration: Theme.duration(100) } }
            }
        }

        Text {
            text: valueText
            font.pixelSize: Theme.fontCaption
            font.bold: true
            color: isModified ? Theme.accent : Theme.textTertiary
            Layout.preferredWidth: 58
            horizontalAlignment: Text.AlignRight
        }
    }

    // Диалоговое окно 10-полосного DSP-эквалайзера, тембра (Bass/Treble) и баланса
    Dialog {
        id: equalizerDialog
        anchors.centerIn: parent
        modal: true
        dim: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        padding: 18
        width: Math.min(parent ? parent.width - 32 : 700, 700)
        height: Math.min(eqBodyCol.implicitHeight + eqHeaderRow.implicitHeight + 64, parent ? parent.height - 32 : 760)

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

        background: GlassSurface {
            radius: Theme.radiusCard
            surfaceColor: Theme.surfaceContainerHighest
            elevationShadow: true
            live: false
        }

        contentItem: ColumnLayout {
            spacing: 12

            // Верхняя плашка: Иконка + Заголовок + Переключатель Вкл/Выкл + Кнопка закрытия
            RowLayout {
                id: eqHeaderRow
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
                        text: qsTr("Эквалайзер и DSP (10 полос)")
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.fontTitle
                        font.bold: true
                        color: Theme.textPrimary
                    }

                    Text {
                        text: eqManager.enabled
                            ? qsTr("Активен: %1 • Preamp: %2 дБ").arg(eqManager.currentPreset).arg(eqManager.preamp >= 0 ? "+" + eqManager.preamp.toFixed(1) : eqManager.preamp.toFixed(1))
                            : qsTr("Выключен (звук воспроизводится без изменений)")
                        font.pixelSize: Theme.fontCaption
                        color: eqManager.enabled ? Theme.accent : Theme.textTertiary
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }

                // Слепой ABX-тест A/B/X и быстрое A/B-сравнение (EQ / Bypass)
                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("ABX")
                    tooltipText: qsTr("Запустить слепой аудиофильский тест A/B/X")
                    implicitHeight: 30
                    onClicked: abxComparatorDialog.open()
                }

                ExpressiveButton {
                    variant: eqManager.enabled ? "tonal" : "outlined"
                    text: eqManager.enabled ? qsTr("A/B: EQ") : qsTr("A/B: Bypass")
                    tooltipText: qsTr("Мгновенное переключение между обработкой EQ и чистым сигналом")
                    implicitHeight: 30
                    onClicked: eqManager.enabled = !eqManager.enabled
                }

                // Переключатель ВКЛ / ВЫКЛ
                ExpressiveSwitch {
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

            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: eqBodyCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                ColumnLayout {
                    id: eqBodyCol
                    width: parent.width
                    spacing: 14

            // Переключатель режима эквалайзера: Графический (10 полос) <-> Параметрический (PEQ)
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Chip {
                    text: qsTr("Графический (10 полос)")
                    iconName: "bar_chart"
                    checked: eqManager.eqViewMode === 0
                    onClicked: eqManager.setEqViewMode(0)
                }

                Chip {
                    text: eqManager.peqBandCount > 0
                        ? qsTr("Параметрический PEQ (%1)").arg(eqManager.peqBandCount)
                        : qsTr("Параметрический PEQ")
                    iconName: "tune"
                    checked: eqManager.eqViewMode === 1
                    onClicked: eqManager.setEqViewMode(1)
                }

                Item { Layout.fillWidth: true }

                ExpressiveButton {
                    variant: "tonal"
                    text: qsTr("Авто-Preamp")
                    tooltipText: qsTr("Автоматически снизить Preamp под максимальный подъём полос во избежание перегруза")
                    implicitHeight: 30
                    visible: eqManager.eqViewMode === 0
                    enabled: eqManager.enabled
                    onClicked: eqManager.autoAdjustPreamp()
                }
            }

            // Быстрые пресеты звучания
            ColumnLayout {
                id: presetsSection
                Layout.fillWidth: true
                spacing: 8
                visible: eqManager.eqViewMode === 0
                opacity: eqManager.enabled ? 1.0 : 0.4
                enabled: eqManager.enabled
                property bool showSaveInput: false
                Behavior on opacity { NumberAnimation { duration: Theme.duration(150) } }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: qsTr("Пресеты звучания:")
                        font.pixelSize: Theme.fontCaption
                        font.bold: true
                        color: Theme.textSecondary
                        Layout.fillWidth: true
                    }

                    ExpressiveButton {
                        variant: "tonal"
                        iconName: "save"
                        text: qsTr("Сохранить свой")
                        implicitHeight: 28
                        visible: !presetsSection.showSaveInput
                        onClicked: {
                            presetsSection.showSaveInput = true;
                            customPresetField.text = "";
                            customPresetField.forceActiveFocus();
                        }
                    }
                }

                // Встроенная строка сохранения пользовательского пресета (без лишних рамок)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    visible: presetsSection.showSaveInput

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: Theme.radiusPill
                        color: Theme.pillFill

                        TextInput {
                            id: customPresetField
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            verticalAlignment: Text.AlignVCenter
                            color: Theme.textPrimary
                            font.pixelSize: Theme.fontCaption
                            clip: true
                            selectByMouse: true
                            onAccepted: {
                                if (eqManager.saveCustomPreset(text)) {
                                    presetsSection.showSaveInput = false;
                                }
                            }

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("Название нового пресета...")
                                color: Theme.textTertiary
                                font.pixelSize: Theme.fontCaption
                                visible: !customPresetField.text && !customPresetField.activeFocus
                            }
                        }
                    }

                    ExpressiveButton {
                        variant: "filled"
                        text: qsTr("Сохранить")
                        implicitHeight: 32
                        enabled: customPresetField.text.trim().length > 0
                        onClicked: {
                            if (eqManager.saveCustomPreset(customPresetField.text)) {
                                presetsSection.showSaveInput = false;
                            }
                        }
                    }

                    ExpressiveButton {
                        variant: "outlined"
                        text: qsTr("Отмена")
                        implicitHeight: 32
                        onClicked: presetsSection.showSaveInput = false
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: eqManager.presets

                        delegate: Rectangle {
                            id: presetChip
                            readonly property bool isCustom: eqManager.isCustomPreset(modelData)
                            readonly property bool isSelected: eqManager.currentPreset === modelData
                            width: chipRow.implicitWidth + 20
                            height: 28
                            radius: 14
                            color: isSelected
                                ? Theme.accent
                                : (chipMouse.containsMouse ? Theme.pillFillHover : Theme.pillFill)
                            border.width: 0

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

                            RowLayout {
                                id: chipRow
                                anchors.centerIn: parent
                                spacing: 4

                                Text {
                                    text: modelData
                                    font.pixelSize: 11
                                    font.bold: presetChip.isSelected
                                    color: presetChip.isSelected ? Theme.textOnAccent : Theme.textPrimary
                                }

                                Text {
                                    visible: presetChip.isCustom
                                    text: "×"
                                    font.pixelSize: 13
                                    font.bold: true
                                    color: presetChip.isSelected ? Theme.textOnAccent : Theme.textSecondary

                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -3
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: (mouse) => {
                                            mouse.accepted = true;
                                            eqManager.deleteCustomPreset(modelData);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Полосы частот эквалайзера (10 октавных полос ISO, Гц) + живой FFT-спектр и кривая АЧХ
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 190
                radius: Theme.radiusMedium
                color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.06 : 0.05)
                border.width: 1
                border.color: Theme.alpha(Theme.glassEdge, 0.25)
                clip: true
                visible: eqManager.eqViewMode === 0
                opacity: eqManager.enabled ? 1.0 : 0.4
                enabled: eqManager.enabled
                Behavior on opacity { NumberAnimation { duration: Theme.duration(150) } }

                Canvas {
                    id: eqCurveCanvas
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    anchors.topMargin: 26
                    anchors.bottomMargin: 42
                    opacity: eqManager.enabled ? 0.92 : 0.35

                    Connections {
                        target: eqManager
                        function onBandGainsChanged() { eqCurveCanvas.requestPaint(); }
                        function onEnabledChanged() { eqCurveCanvas.requestPaint(); }
                    }
                    Connections {
                        target: player
                        function onSpectrumBandsChanged() {
                            if (equalizerDialog.opened && eqManager.eqViewMode === 0) {
                                eqCurveCanvas.requestPaint();
                            }
                        }
                    }
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    Component.onCompleted: requestPaint()

                    onPaint: {
                        var ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        var gains = eqManager.bandGains;
                        if (!gains || gains.length < 2 || width <= 0 || height <= 0) return;

                        // Живой студийный FFT-спектроанализатор (FabFilter-style) под кривой эквалайзера
                        var spec = player.spectrumBands;
                        if (spec && spec.length > 1) {
                            var sLen = spec.length;
                            var sPts = [];
                            for (var si = 0; si < sLen; ++si) {
                                var sv = Math.max(0.0, Math.min(1.0, Number(spec[si])));
                                sPts.push({
                                    x: (si / (sLen - 1)) * width,
                                    y: height - sv * (height * 0.92)
                                });
                            }
                            ctx.beginPath();
                            ctx.moveTo(0, height);
                            ctx.lineTo(sPts[0].x, sPts[0].y);
                            for (var sj = 0; sj < sLen - 1; ++sj) {
                                var sxc = (sPts[sj].x + sPts[sj + 1].x) * 0.5;
                                var syc = (sPts[sj].y + sPts[sj + 1].y) * 0.5;
                                ctx.quadraticCurveTo(sPts[sj].x, sPts[sj].y, sxc, syc);
                            }
                            ctx.lineTo(sPts[sLen - 1].x, sPts[sLen - 1].y);
                            ctx.lineTo(width, height);
                            ctx.closePath();

                            var specGrad = ctx.createLinearGradient(0, 0, 0, height);
                            specGrad.addColorStop(0.0, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.34));
                            specGrad.addColorStop(1.0, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.03));
                            ctx.fillStyle = specGrad;
                            ctx.fill();

                            ctx.beginPath();
                            ctx.moveTo(sPts[0].x, sPts[0].y);
                            for (var sk = 0; sk < sLen - 1; ++sk) {
                                var sxc2 = (sPts[sk].x + sPts[sk + 1].x) * 0.5;
                                var syc2 = (sPts[sk].y + sPts[sk + 1].y) * 0.5;
                                ctx.quadraticCurveTo(sPts[sk].x, sPts[sk].y, sxc2, syc2);
                            }
                            ctx.lineTo(sPts[sLen - 1].x, sPts[sLen - 1].y);
                            ctx.strokeStyle = Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42);
                            ctx.lineWidth = 1.2;
                            ctx.stroke();
                        }

                        var n = gains.length;
                        var pts = [];
                        for (var i = 0; i < n; ++i) {
                            var px = (i + 0.5) * width / n;
                            var g = Math.max(-12.0, Math.min(12.0, Number(gains[i])));
                            var py = ((12.0 - g) / 24.0) * height;
                            pts.push({ x: px, y: py });
                        }

                        // Нулевая линия
                        ctx.strokeStyle = Qt.rgba(Theme.textTertiary.r, Theme.textTertiary.g, Theme.textTertiary.b, 0.25);
                        ctx.lineWidth = 1;
                        ctx.beginPath();
                        ctx.moveTo(0, height * 0.5);
                        ctx.lineTo(width, height * 0.5);
                        ctx.stroke();

                        // Плавная кривая АЧХ
                        ctx.beginPath();
                        ctx.moveTo(pts[0].x, pts[0].y);
                        for (var j = 0; j < n - 1; ++j) {
                            var xc = (pts[j].x + pts[j + 1].x) * 0.5;
                            var yc = (pts[j].y + pts[j + 1].y) * 0.5;
                            ctx.quadraticCurveTo(pts[j].x, pts[j].y, xc, yc);
                        }
                        ctx.lineTo(pts[n - 1].x, pts[n - 1].y);

                        ctx.strokeStyle = Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.72);
                        ctx.lineWidth = 2;
                        ctx.stroke();

                        // Мягкая заливка под кривой к нулевой линии
                        ctx.lineTo(pts[n - 1].x, height * 0.5);
                        ctx.lineTo(pts[0].x, height * 0.5);
                        ctx.closePath();
                        ctx.fillStyle = Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14);
                        ctx.fill();
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 4

                    Repeater {
                        model: eqManager.bands

                        delegate: ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 3
                            readonly property real bandGain: (eqManager.bandGains && index < eqManager.bandGains.length)
                                ? Number(eqManager.bandGains[index])
                                : 0.0

                            // Значение дБ (компактно, чтобы все 10 полос не сжимались)
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: (bandGain > 0 ? "+" : "") + bandGain.toFixed(1)
                                font.pixelSize: 10
                                font.bold: true
                                color: bandGain !== 0 ? Theme.accent : Theme.textTertiary
                            }

                            // Вертикальный слайдер (в Qt.Vertical to=12 наверху, from=-12 внизу)
                            Slider {
                                id: bandSlider
                                Layout.alignment: Qt.AlignHCenter
                                Layout.fillHeight: true
                                Layout.preferredWidth: 28
                                implicitWidth: 28
                                orientation: Qt.Vertical
                                from: -12.0
                                to: 12.0
                                stepSize: 0.5
                                Component.onCompleted: value = bandGain
                                onMoved: eqManager.setBandGain(index, value)

                                Binding {
                                    target: bandSlider
                                    property: "value"
                                    value: bandGain
                                    when: !bandSlider.pressed
                                }

                                HoverHandler {
                                    cursorShape: Qt.PointingHandCursor
                                }

                                TapHandler {
                                    onDoubleTapped: eqManager.setBandGain(index, 0.0)
                                }

                                WheelHandler {
                                    target: bandSlider
                                    onWheel: (wheel) => {
                                        var step = 0.5;
                                        var delta = (wheel.angleDelta.y > 0) ? step : -step;
                                        var newGain = Math.max(-12.0, Math.min(12.0, bandGain + delta));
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

                                    // Подсветка отклонения от нулевой линии
                                    Rectangle {
                                        x: 0
                                        y: Math.min(parent.height * 0.5, bandSlider.visualPosition * parent.height)
                                        width: parent.width
                                        height: Math.abs(bandSlider.visualPosition * parent.height - parent.height * 0.5)
                                        radius: 2
                                        color: Theme.accent
                                    }

                                    // Отметка нулевого уровня
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 10
                                        height: 1
                                        color: Theme.textTertiary
                                        opacity: 0.55
                                    }
                                }

                                handle: Rectangle {
                                    implicitWidth: 14
                                    implicitHeight: 14
                                    x: bandSlider.leftPadding + bandSlider.availableWidth / 2 - width / 2
                                    y: bandSlider.topPadding + bandSlider.visualPosition * (bandSlider.availableHeight - height)
                                    width: 14
                                    height: 14
                                    radius: 7
                                    color: bandSlider.hovered ? Theme.textOnAccent : Theme.accent
                                    border.color: Theme.isDark ? Qt.rgba(0,0,0,0.3) : Qt.rgba(1,1,1,0.5)
                                    border.width: 1
                                    scale: bandSlider.pressed ? 1.15 : (bandSlider.hovered ? 1.08 : 1.0)
                                    Behavior on scale { NumberAnimation { duration: Theme.duration(100) } }
                                }
                            }

                            // Частота (Гц / кГц)
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: modelData.freq
                                font.pixelSize: 11
                                font.bold: true
                                color: Theme.textPrimary
                            }

                            // Короткое название диапазона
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

            // Блок предусиления, тембра (Bass/Treble) и стереобаланса
            GridLayout {
                Layout.fillWidth: true
                columns: equalizerDialog.width >= 580 ? 2 : 1
                columnSpacing: 16
                rowSpacing: 8
                visible: eqManager.eqViewMode === 0
                opacity: eqManager.enabled ? 1.0 : 0.4
                enabled: eqManager.enabled
                Behavior on opacity { NumberAnimation { duration: Theme.duration(150) } }

                EqHorizontalSlider {
                    labelText: qsTr("Предусиление:")
                    fromValue: -6.0
                    toValue: 6.0
                    stepValue: 0.5
                    currentValue: eqManager.preamp
                    valueText: (eqManager.preamp > 0 ? "+" : "") + eqManager.preamp.toFixed(1) + " dB"
                    onValueChangedByUser: (val) => eqManager.preamp = val
                    onResetRequested: eqManager.preamp = 0.0
                }

                EqHorizontalSlider {
                    labelText: qsTr("Бас (90 Гц):")
                    fromValue: -12.0
                    toValue: 12.0
                    stepValue: 0.5
                    currentValue: eqManager.bass
                    valueText: (eqManager.bass > 0 ? "+" : "") + eqManager.bass.toFixed(1) + " dB"
                    onValueChangedByUser: (val) => eqManager.bass = val
                    onResetRequested: eqManager.bass = 0.0
                }

                EqHorizontalSlider {
                    labelText: qsTr("Высокие (10 кГц):")
                    fromValue: -12.0
                    toValue: 12.0
                    stepValue: 0.5
                    currentValue: eqManager.treble
                    valueText: (eqManager.treble > 0 ? "+" : "") + eqManager.treble.toFixed(1) + " dB"
                    onValueChangedByUser: (val) => eqManager.treble = val
                    onResetRequested: eqManager.treble = 0.0
                }

                EqHorizontalSlider {
                    labelText: qsTr("Баланс (L / R):")
                    fromValue: -1.0
                    toValue: 1.0
                    stepValue: 0.05
                    currentValue: eqManager.balance
                    isModified: Math.abs(eqManager.balance) > 0.02
                    valueText: Math.abs(eqManager.balance) <= 0.02
                        ? qsTr("Центр")
                        : (eqManager.balance < 0
                            ? qsTr("Л %1%").arg(Math.round(-eqManager.balance * 100))
                            : qsTr("П %1%").arg(Math.round(eqManager.balance * 100)))
                    onValueChangedByUser: (val) => eqManager.balance = Math.abs(val) < 0.03 ? 0.0 : val
                    onResetRequested: eqManager.balance = 0.0
                }
            }

            // ================== ПАРАМЕТРИЧЕСКИЙ РЕЖИМ (PEQ, ДО 16 ФИЛЬТРОВ) ==================
            ColumnLayout {
                id: peqEditorSection
                Layout.fillWidth: true
                spacing: 10
                visible: eqManager.eqViewMode === 1
                opacity: eqManager.enabled ? 1.0 : 0.45
                enabled: eqManager.enabled
                Behavior on opacity { NumberAnimation { duration: Theme.duration(150) } }

                // Панель действий и Preamp PEQ
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    ExpressiveButton {
                        variant: "filled"
                        iconName: "add"
                        text: qsTr("Добавить полосу")
                        enabled: eqManager.peqBandCount < 16
                        onClicked: {
                            var presetsFreq = [65, 160, 400, 1000, 2600, 6200, 11000];
                            var f = presetsFreq[eqManager.peqBandCount % presetsFreq.length];
                            eqManager.addPeqBand(0, f, 0.0, 1.4);
                        }
                    }

                    ExpressiveButton {
                        variant: "tonal"
                        iconName: "auto_awesome"
                        text: qsTr("Шаблон (4)")
                        onClicked: eqManager.loadDefaultPeqTemplate()
                    }

                    ExpressiveButton {
                        variant: "tonal"
                        iconName: "upload"
                        text: qsTr("Импорт .txt")
                        onClicked: autoEqFileDialog.open()
                    }

                    Item { Layout.fillWidth: true }

                    ExpressiveButton {
                        variant: "tonal"
                        iconName: "delete"
                        text: qsTr("Очистить")
                        visible: eqManager.peqBandCount > 0
                        onClicked: eqManager.clearAutoEq()
                    }
                }

                // Суммарный график АЧХ PEQ + живой FFT-спектр (20 Гц .. 20 кГц, логарифмическая шкала)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 156
                    radius: Theme.radiusMedium
                    color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.06 : 0.05)
                    border.width: 1
                    border.color: Theme.alpha(Theme.glassEdge, 0.25)
                    clip: true

                    Canvas {
                        id: peqCurveCanvas
                        anchors.fill: parent
                        anchors.margins: 10

                        Connections {
                            target: eqManager
                            function onAdvancedDspChanged() { peqCurveCanvas.requestPaint(); }
                            function onPeqStructureChanged() { peqCurveCanvas.requestPaint(); }
                            function onEqViewModeChanged() { peqCurveCanvas.requestPaint(); }
                            function onEnabledChanged() { peqCurveCanvas.requestPaint(); }
                        }
                        Connections {
                            target: player
                            function onSpectrumBandsChanged() {
                                if (equalizerDialog.opened && eqManager.eqViewMode === 1) {
                                    peqCurveCanvas.requestPaint();
                                }
                            }
                        }
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        Component.onCompleted: requestPaint()

                        onPaint: {
                            var ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            if (width <= 0 || height <= 0) return;

                            var spec = player.spectrumBands;
                            if (spec && spec.length > 1) {
                                var sLen = spec.length;
                                var sPts = [];
                                for (var si = 0; si < sLen; ++si) {
                                    var sv = Math.max(0.0, Math.min(1.0, Number(spec[si])));
                                    sPts.push({
                                        x: (si / (sLen - 1)) * width,
                                        y: height - sv * (height * 0.92)
                                    });
                                }
                                ctx.beginPath();
                                ctx.moveTo(0, height);
                                ctx.lineTo(sPts[0].x, sPts[0].y);
                                for (var sj = 0; sj < sLen - 1; ++sj) {
                                    var sxc = (sPts[sj].x + sPts[sj + 1].x) * 0.5;
                                    var syc = (sPts[sj].y + sPts[sj + 1].y) * 0.5;
                                    ctx.quadraticCurveTo(sPts[sj].x, sPts[sj].y, sxc, syc);
                                }
                                ctx.lineTo(sPts[sLen - 1].x, sPts[sLen - 1].y);
                                ctx.lineTo(width, height);
                                ctx.closePath();

                                var specGrad = ctx.createLinearGradient(0, 0, 0, height);
                                specGrad.addColorStop(0.0, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.34));
                                specGrad.addColorStop(1.0, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.03));
                                ctx.fillStyle = specGrad;
                                ctx.fill();

                                ctx.beginPath();
                                ctx.moveTo(sPts[0].x, sPts[0].y);
                                for (var sk = 0; sk < sLen - 1; ++sk) {
                                    var sxc2 = (sPts[sk].x + sPts[sk + 1].x) * 0.5;
                                    var syc2 = (sPts[sk].y + sPts[sk + 1].y) * 0.5;
                                    ctx.quadraticCurveTo(sPts[sk].x, sPts[sk].y, sxc2, syc2);
                                }
                                ctx.lineTo(sPts[sLen - 1].x, sPts[sLen - 1].y);
                                ctx.strokeStyle = Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45);
                                ctx.lineWidth = 1.25;
                                ctx.stroke();
                            }

                            var bands = eqManager.peqBands || [];
                            var minLog = Math.log(20.0) / Math.LN10;
                            var maxLog = Math.log(20000.0) / Math.LN10;
                            var spanLog = maxLog - minLog;

                            // Сетка частот 100 Гц, 1 кГц, 10 кГц и нулевая линия 0 дБ
                            ctx.strokeStyle = Qt.rgba(Theme.textTertiary.r, Theme.textTertiary.g, Theme.textTertiary.b, 0.22);
                            ctx.lineWidth = 1;
                            ctx.beginPath();
                            ctx.moveTo(0, height * 0.5);
                            ctx.lineTo(width, height * 0.5);
                            var gridFreqs = [50, 100, 250, 500, 1000, 2500, 5000, 10000];
                            for (var gi = 0; gi < gridFreqs.length; ++gi) {
                                var gx = ((Math.log(gridFreqs[gi]) / Math.LN10 - minLog) / spanLog) * width;
                                ctx.moveTo(gx, 0);
                                ctx.lineTo(gx, height);
                            }
                            ctx.stroke();

                            // Кривая суммарного усиления по 96 точкам
                            var N = 96;
                            var pts = [];
                            for (var i = 0; i < N; ++i) {
                                var t = i / (N - 1);
                                var f = Math.pow(10.0, minLog + t * spanLog);
                                var totalDb = 0.0;
                                for (var b = 0; b < bands.length; ++b) {
                                    var spec = bands[b];
                                    var fc = Math.max(20.0, Number(spec.freq));
                                    var gain = Number(spec.gain);
                                    var q = Math.max(0.2, Number(spec.q));
                                    var typ = Number(spec.type);
                                    if (typ === 1) {
                                        var rLs = Math.pow(f / fc, Math.max(1.0, q * 2.0));
                                        totalDb += gain / (1.0 + rLs);
                                    } else if (typ === 2) {
                                        var rHs = Math.pow(fc / f, Math.max(1.0, q * 2.0));
                                        totalDb += gain / (1.0 + rHs);
                                    } else {
                                        var d = (f / fc - fc / f) * q;
                                        totalDb += gain / (1.0 + d * d);
                                    }
                                }
                                totalDb = Math.max(-15.0, Math.min(15.0, totalDb));
                                pts.push({
                                    x: t * width,
                                    y: ((15.0 - totalDb) / 30.0) * height
                                });
                            }

                            ctx.beginPath();
                            ctx.moveTo(pts[0].x, pts[0].y);
                            for (var k = 1; k < pts.length; ++k) {
                                ctx.lineTo(pts[k].x, pts[k].y);
                            }
                            ctx.strokeStyle = Theme.accent;
                            ctx.lineWidth = 2.2;
                            ctx.stroke();

                            ctx.lineTo(pts[pts.length - 1].x, height * 0.5);
                            ctx.lineTo(pts[0].x, height * 0.5);
                            ctx.closePath();
                            ctx.fillStyle = Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16);
                            ctx.fill();

                            // Точки-узлы для каждой полосы PEQ
                            for (var m = 0; m < bands.length; ++m) {
                                var sp = bands[m];
                                var fx = ((Math.log(Math.max(20.0, Number(sp.freq))) / Math.LN10 - minLog) / spanLog) * width;
                                var fy = ((15.0 - Math.max(-15.0, Math.min(15.0, Number(sp.gain)))) / 30.0) * height;
                                ctx.beginPath();
                                ctx.arc(fx, fy, 4.2, 0, Math.PI * 2);
                                ctx.fillStyle = Theme.accent;
                                ctx.fill();
                            }
                        }
                    }

                    // Подписи частот по низу графика
                    Row {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 6
                        spacing: 0
                        Repeater {
                            model: ["20 Гц", "100 Гц", "1 кГц", "10 кГц", "20 кГц"]
                            Text {
                                width: parent.width / 5
                                horizontalAlignment: index === 0 ? Text.AlignLeft : (index === 4 ? Text.AlignRight : Text.AlignHCenter)
                                text: modelData
                                font.pixelSize: 9
                                color: Theme.textTertiary
                            }
                        }
                    }
                }

                // Preamp параметрического блока
                EqHorizontalSlider {
                    labelText: qsTr("PEQ Preamp:")
                    fromValue: -15.0
                    toValue: 6.0
                    stepValue: 0.5
                    currentValue: eqManager.autoEqPreamp
                    valueText: (eqManager.autoEqPreamp > 0 ? "+" : "") + eqManager.autoEqPreamp.toFixed(1) + " dB"
                    onValueChangedByUser: (val) => eqManager.setAutoEqPreamp(val)
                    onResetRequested: eqManager.setAutoEqPreamp(0.0)
                }

                // Пустое состояние PEQ
                Text {
                    visible: eqManager.peqBandCount === 0
                    text: qsTr("Параметрические фильтры не заданы. Нажмите «Добавить полосу», выберите «Шаблон (4)» или импортируйте профиль AutoEQ (.txt).")
                    font.pixelSize: Theme.fontCaption
                    color: Theme.textSecondary
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                // Карточки редактирования каждой параметрической полосы
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    visible: eqManager.peqBandCount > 0

                    Repeater {
                        model: eqManager.peqBandCount

                        delegate: Rectangle {
                            id: peqRowCard
                            Layout.fillWidth: true
                            implicitHeight: peqBandCol.implicitHeight + 16
                            radius: Theme.radiusMedium
                            color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.06 : 0.05)
                            border.width: 1
                            border.color: Theme.alpha(Theme.glassEdge, 0.25)

                            readonly property var bandSpec: (eqManager.peqBands && index < eqManager.peqBands.length)
                                ? eqManager.peqBands[index]
                                : ({ type: 0, freq: 1000, gain: 0, q: 1.4 })
                            readonly property int fType: Number(bandSpec.type || 0)
                            readonly property real fFreq: Number(bandSpec.freq || 1000)
                            readonly property real fGain: Number(bandSpec.gain || 0)
                            readonly property real fQ: Number(bandSpec.q || 1.4)

                            ColumnLayout {
                                id: peqBandCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 8
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Text {
                                        text: "#" + (index + 1)
                                        font.pixelSize: Theme.fontCaption
                                        font.bold: true
                                        color: Theme.accent
                                    }

                                    Repeater {
                                        model: [
                                            { label: "PK", code: 0 },
                                            { label: "LS", code: 1 },
                                            { label: "HS", code: 2 }
                                        ]
                                        Chip {
                                            implicitHeight: 24
                                            text: modelData.label
                                            checked: peqRowCard.fType === modelData.code
                                            onClicked: eqManager.updatePeqBand(index, modelData.code, peqRowCard.fFreq, peqRowCard.fGain, peqRowCard.fQ)
                                        }
                                    }

                                    Item { Layout.fillWidth: true }

                                    Text {
                                        text: (peqRowCard.fFreq >= 1000
                                            ? (peqRowCard.fFreq / 1000.0).toFixed(2) + " кГц"
                                            : Math.round(peqRowCard.fFreq) + " Гц")
                                            + "  |  " + (peqRowCard.fGain > 0 ? "+" : "") + peqRowCard.fGain.toFixed(1) + " дБ"
                                            + "  |  Q " + peqRowCard.fQ.toFixed(2)
                                        font.pixelSize: 11
                                        font.bold: true
                                        color: Theme.textPrimary
                                    }

                                    IconButton {
                                        iconName: "close"
                                        iconSize: 14
                                        implicitWidth: 24
                                        implicitHeight: 24
                                        variant: "tonal"
                                        tooltipText: qsTr("Удалить полосу")
                                        onClicked: eqManager.removePeqBand(index)
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: qsTr("Fc")
                                        font.pixelSize: 11
                                        color: Theme.textSecondary
                                    }
                                    ExpressiveSlider {
                                        id: freqSlider
                                        Layout.fillWidth: true
                                        from: Math.log(20.0) / Math.LN10
                                        to: Math.log(20000.0) / Math.LN10
                                        stepSize: 0.005
                                        Component.onCompleted: value = Math.log(Math.max(20.0, peqRowCard.fFreq)) / Math.LN10
                                        onMoved: eqManager.updatePeqBand(index, peqRowCard.fType, Math.pow(10.0, value), peqRowCard.fGain, peqRowCard.fQ)
                                        Binding {
                                            target: freqSlider
                                            property: "value"
                                            value: Math.log(Math.max(20.0, peqRowCard.fFreq)) / Math.LN10
                                            when: !freqSlider.pressed
                                        }
                                    }

                                    Text {
                                        text: qsTr("Gain")
                                        font.pixelSize: 11
                                        color: Theme.textSecondary
                                    }
                                    ExpressiveSlider {
                                        id: gainSlider
                                        Layout.fillWidth: true
                                        from: -15.0
                                        to: 15.0
                                        stepSize: 0.5
                                        Component.onCompleted: value = peqRowCard.fGain
                                        onMoved: eqManager.updatePeqBand(index, peqRowCard.fType, peqRowCard.fFreq, value, peqRowCard.fQ)
                                        Binding {
                                            target: gainSlider
                                            property: "value"
                                            value: peqRowCard.fGain
                                            when: !gainSlider.pressed
                                        }
                                    }

                                    Text {
                                        text: "Q"
                                        font.pixelSize: 11
                                        color: Theme.textSecondary
                                    }
                                    ExpressiveSlider {
                                        id: qSlider
                                        Layout.preferredWidth: 96
                                        from: 0.3
                                        to: 10.0
                                        stepSize: 0.1
                                        Component.onCompleted: value = peqRowCard.fQ
                                        onMoved: eqManager.updatePeqBand(index, peqRowCard.fType, peqRowCard.fFreq, peqRowCard.fGain, value)
                                        Binding {
                                            target: qSlider
                                            property: "value"
                                            value: peqRowCard.fQ
                                            when: !qSlider.pressed
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Нижняя панель действий
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 2

                ExpressiveButton {
                    variant: "tonal"
                    iconName: "restart_alt"
                    text: qsTr("Сбросить всё (Flat)")
                    onClicked: eqManager.resetToFlat()
                }

                RowLayout {
                    spacing: 6
                    opacity: eqManager.enabled ? 1.0 : 0.4
                    enabled: eqManager.enabled

                    ExpressiveSwitch {
                        id: monoSwitch
                        checked: eqManager.mono
                        onToggled: eqManager.mono = checked
                    }

                    Text {
                        text: qsTr("Моно (L+R)")
                        font.pixelSize: Theme.fontCaption
                        color: eqManager.mono ? Theme.accent : Theme.textSecondary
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

            // Расширенный DSP: Авто-профили устройств, Лимитер, Crossfeed, Тонкомпенсация, Ночной режим и AutoEQ
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: advDspCol.implicitHeight + 18
                radius: Theme.radiusMedium
                color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.06 : 0.05)
                border.width: 1
                border.color: Theme.alpha(Theme.glassEdge, 0.25)
                clip: true

                ColumnLayout {
                    id: advDspCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            ExpressiveSwitch {
                                checked: eqManager.deviceProfilesEnabled
                                onToggled: {
                                    eqManager.deviceProfilesEnabled = checked;
                                    wasapiManager.deviceProfilesEnabled = checked;
                                }
                            }
                            Text {
                                text: eqManager.activeDeviceName
                                      ? qsTr("Профиль устройства (%1)").arg(eqManager.activeDeviceName)
                                      : qsTr("Авто-профиль устройства")
                                font.pixelSize: Theme.fontCaption
                                font.bold: eqManager.deviceProfilesEnabled
                                color: eqManager.deviceProfilesEnabled ? Theme.textPrimary : Theme.textSecondary
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        ExpressiveButton {
                            variant: "tonal"
                            iconName: "restart_alt"
                            text: qsTr("Сброс профиля")
                            visible: eqManager.deviceProfilesEnabled && (eqManager.enabled || eqManager.hasAutoEq || eqManager.crossfeedEnabled || eqManager.loudnessEnabled || eqManager.nightModeEnabled || eqManager.warmthEnabled || eqManager.subHarmonicEnabled)
                            onClicked: {
                                eqManager.resetCurrentDeviceProfile();
                                root.showToast(qsTr("Профиль эквалайзера для устройства сброшен"));
                            }
                        }
                    }

                    // Сетка переключателей DSP (ровные 2 колонки без наезда и обрезания)
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 8
                        rowSpacing: 8

                        // 1. Лимитер + GR LED
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 38
                            radius: Theme.radiusSmall
                            color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.05 : 0.04)
                            border.width: 1
                            border.color: eqManager.limiterEnabled ? Theme.alpha(Theme.accent, 0.30) : Theme.alpha(Theme.glassEdge, 0.14)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    text: qsTr("Лимитер")
                                    font.pixelSize: Theme.fontCaption
                                    font.bold: eqManager.limiterEnabled
                                    color: eqManager.limiterEnabled ? Theme.textPrimary : Theme.textSecondary
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }

                                // Живой индикатор срабатывания пик-лимитера (GR LED + дБ)
                                Rectangle {
                                    visible: eqManager.limiterEnabled
                                    height: 20
                                    implicitWidth: grRow.implicitWidth + 10
                                    radius: 10
                                    color: player.limiterEngaged
                                        ? Theme.alpha("#FF5252", 0.22)
                                        : Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.08 : 0.06)
                                    border.width: 1
                                    border.color: player.limiterEngaged
                                        ? Theme.alpha("#FF5252", 0.65)
                                        : Theme.alpha(Theme.glassEdge, 0.20)
                                    Behavior on color { ColorAnimation { duration: Theme.duration(90) } }

                                    RowLayout {
                                        id: grRow
                                        anchors.centerIn: parent
                                        spacing: 4
                                        Rectangle {
                                            width: 6
                                            height: 6
                                            radius: 3
                                            color: player.limiterEngaged ? "#FF5252" : Theme.alpha(Theme.accent, 0.55)
                                            Behavior on color { ColorAnimation { duration: Theme.duration(80) } }
                                        }
                                        Text {
                                            text: player.limiterEngaged
                                                ? qsTr("GR -%1").arg(player.limiterReductionDb.toFixed(1))
                                                : qsTr("GR 0.0")
                                            font.pixelSize: 10
                                            font.bold: player.limiterEngaged
                                            font.family: Theme.fontMono
                                            color: player.limiterEngaged ? "#FF8A80" : Theme.textTertiary
                                        }
                                    }
                                }

                                ExpressiveSwitch {
                                    checked: eqManager.limiterEnabled
                                    onToggled: eqManager.limiterEnabled = checked
                                }
                            }
                        }

                        // 2. Тонкомпенсация
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 38
                            radius: Theme.radiusSmall
                            color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.05 : 0.04)
                            border.width: 1
                            border.color: eqManager.loudnessEnabled ? Theme.alpha(Theme.accent, 0.38) : Theme.alpha(Theme.glassEdge, 0.14)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    text: qsTr("Тонкомпенсация")
                                    font.pixelSize: Theme.fontCaption
                                    font.bold: eqManager.loudnessEnabled
                                    color: eqManager.loudnessEnabled ? Theme.accent : Theme.textSecondary
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }

                                ExpressiveSwitch {
                                    checked: eqManager.loudnessEnabled
                                    onToggled: eqManager.loudnessEnabled = checked
                                }
                            }
                        }

                        // 3. Ночной режим (DRC)
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 38
                            radius: Theme.radiusSmall
                            color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.05 : 0.04)
                            border.width: 1
                            border.color: eqManager.nightModeEnabled ? Theme.alpha(Theme.accent, 0.38) : Theme.alpha(Theme.glassEdge, 0.14)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    text: qsTr("Ночной режим (DRC)")
                                    font.pixelSize: Theme.fontCaption
                                    font.bold: eqManager.nightModeEnabled
                                    color: eqManager.nightModeEnabled ? Theme.accent : Theme.textSecondary
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }

                                ExpressiveSwitch {
                                    checked: eqManager.nightModeEnabled
                                    onToggled: eqManager.nightModeEnabled = checked
                                }
                            }
                        }

                        // 4. Crossfeed
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 38
                            radius: Theme.radiusSmall
                            color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.05 : 0.04)
                            border.width: 1
                            border.color: eqManager.crossfeedEnabled ? Theme.alpha(Theme.accent, 0.38) : Theme.alpha(Theme.glassEdge, 0.14)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    text: qsTr("Crossfeed")
                                    font.pixelSize: Theme.fontCaption
                                    font.bold: eqManager.crossfeedEnabled
                                    color: eqManager.crossfeedEnabled ? Theme.accent : Theme.textSecondary
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }

                                ExpressiveSwitch {
                                    checked: eqManager.crossfeedEnabled
                                    onToggled: eqManager.crossfeedEnabled = checked
                                }
                            }
                        }

                        // 5. Ламповое тепло
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 38
                            radius: Theme.radiusSmall
                            color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.05 : 0.04)
                            border.width: 1
                            border.color: eqManager.warmthEnabled ? Theme.alpha(Theme.accent, 0.38) : Theme.alpha(Theme.glassEdge, 0.14)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    text: qsTr("Ламповое тепло")
                                    font.pixelSize: Theme.fontCaption
                                    font.bold: eqManager.warmthEnabled
                                    color: eqManager.warmthEnabled ? Theme.accent : Theme.textSecondary
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }

                                ExpressiveSwitch {
                                    checked: eqManager.warmthEnabled
                                    onToggled: eqManager.warmthEnabled = checked
                                }
                            }
                        }

                        // 6. Суб-гармоники
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 38
                            radius: Theme.radiusSmall
                            color: Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.05 : 0.04)
                            border.width: 1
                            border.color: eqManager.subHarmonicEnabled ? Theme.alpha(Theme.accent, 0.38) : Theme.alpha(Theme.glassEdge, 0.14)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    text: qsTr("Суб-гармоники")
                                    font.pixelSize: Theme.fontCaption
                                    font.bold: eqManager.subHarmonicEnabled
                                    color: eqManager.subHarmonicEnabled ? Theme.accent : Theme.textSecondary
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }

                                ExpressiveSwitch {
                                    checked: eqManager.subHarmonicEnabled
                                    onToggled: eqManager.subHarmonicEnabled = checked
                                }
                            }
                        }
                    }

                    // Активные ползунки параметров на всю ширину блока (ничего не вылезает за границы)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: eqManager.crossfeedEnabled || eqManager.warmthEnabled || eqManager.subHarmonicEnabled

                        EqHorizontalSlider {
                            Layout.fillWidth: true
                            visible: eqManager.crossfeedEnabled
                            labelText: qsTr("Сцена (Crossfeed):")
                            fromValue: 0.1
                            toValue: 1.0
                            stepValue: 0.05
                            currentValue: eqManager.crossfeedLevel
                            valueText: Math.round(eqManager.crossfeedLevel * 100) + "%"
                            onValueChangedByUser: (val) => eqManager.crossfeedLevel = val
                            onResetRequested: eqManager.crossfeedLevel = 0.35
                        }

                        EqHorizontalSlider {
                            Layout.fillWidth: true
                            visible: eqManager.warmthEnabled
                            labelText: qsTr("Накал лампы:")
                            fromValue: 0.1
                            toValue: 1.0
                            stepValue: 0.05
                            currentValue: eqManager.warmthLevel
                            valueText: Math.round(eqManager.warmthLevel * 100) + "%"
                            onValueChangedByUser: (val) => eqManager.warmthLevel = val
                            onResetRequested: eqManager.warmthLevel = 0.35
                        }

                        EqHorizontalSlider {
                            Layout.fillWidth: true
                            visible: eqManager.subHarmonicEnabled
                            labelText: qsTr("Суб-гармоники (Бас):")
                            fromValue: 0.1
                            toValue: 1.0
                            stepValue: 0.05
                            currentValue: eqManager.subHarmonicLevel
                            valueText: Math.round(eqManager.subHarmonicLevel * 100) + "%"
                            onValueChangedByUser: (val) => eqManager.subHarmonicLevel = val
                            onResetRequested: eqManager.subHarmonicLevel = 0.35
                        }
                    }

                    // Кнопки импорта и сброса PEQ
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        ExpressiveButton {
                            variant: "tonal"
                            iconName: "upload"
                            Layout.fillWidth: true
                            text: eqManager.hasAutoEq
                                  ? qsTr("AutoEQ: %1 (%2)").arg(eqManager.autoEqName).arg(eqManager.autoEqBandCount)
                                  : qsTr("Импорт AutoEQ (.txt)")
                            onClicked: autoEqFileDialog.open()
                        }

                        ExpressiveButton {
                            variant: "tonal"
                            iconName: "close"
                            visible: eqManager.hasAutoEq
                            text: qsTr("Сброс PEQ")
                            onClicked: eqManager.clearAutoEq()
                        }
                    }
                }
            }
                }
            }

            FileDialog {
                id: autoEqFileDialog
                title: qsTr("Выберите профиль AutoEQ / EqualizerAPO (.txt)")
                nameFilters: [qsTr("Профили AutoEQ (*.txt)"), qsTr("Все файлы (*)")]
                onAccepted: {
                    if (!eqManager.importAutoEqFile(selectedFile)) {
                        root.showToast(qsTr("Не удалось прочитать фильтры AutoEQ из файла"));
                    } else {
                        root.showToast(qsTr("Загружен профиль AutoEQ: %1").arg(eqManager.autoEqName));
                    }
                }
            }
        }
    }

    // ================== ФОНОВЫЙ КОНТЕНТ (ПОДЛОЖКА ДЛЯ LIQUID GLASS ПАНЕЛЕЙ) ==================
    // Динамически переключаем pageBackdropItem на активный верхний слой (Now Playing или Pulse Wrapped),
    // чтобы диалоги (Аудиовыход, Toast, меню) размывали экран перед пользователем, а не скрытые страницы.
    Binding {
        target: Theme
        property: "pageBackdropItem"
        value: {
            if (typeof pulseWrappedOverlay !== "undefined" && pulseWrappedOverlay && pulseWrappedOverlay.isOpen) {
                return pulseWrappedOverlay;
            }
            if (root.nowPlayingOpen && typeof nowPlayingOverlay !== "undefined" && nowPlayingOverlay && nowPlayingOverlay.transitionProgress >= 0.99) {
                return nowPlayingOverlay;
            }
            return pageContent;
        }
    }

    Item {
        id: pageContent
        anchors.fill: parent
        visible: !root.isMiniPlayer

        AmbientBackdrop {
            id: appBackdrop
            anchors.fill: parent
            player: player
            visible: !nowPlayingOverlay || nowPlayingOverlay.transitionProgress < 0.99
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
                spacing: 6
                Layout.alignment: Qt.AlignVCenter

                IconButton {
                    iconName: "arrow_back"
                    iconSize: 18
                    variant: "glass"
                    implicitWidth: 36
                    implicitHeight: 36
                    tooltipText: qsTr("Назад (Боковая кнопка мыши / Alt+←)")
                    enabled: root.canGoBack
                    opacity: enabled ? 1.0 : 0.35
                    onClicked: root.handleBack()
                }

                IconButton {
                    iconName: "arrow_forward"
                    iconSize: 18
                    variant: "glass"
                    implicitWidth: 36
                    implicitHeight: 36
                    tooltipText: qsTr("Вперёд (Боковая кнопка мыши / Alt+→)")
                    enabled: root.canGoForward
                    opacity: enabled ? 1.0 : 0.35
                    onClicked: root.handleForward()
                }
            }

            // Пружинный разделитель слева для центрирования строки поиска
            Item {
                Layout.fillWidth: true
            }

            // Поле живого поиска по библиотеке (по центру) на базе единого GlassPanel
            GlassPanel {
                Layout.preferredWidth: 440
                Layout.maximumWidth: 520
                implicitHeight: 38
                height: 38
                backdrop: appBackdrop
                cornerRadius: height / 2
                elevationShadow: false
                live: Theme.ambientMotion
                edgeColor: searchInput.activeFocus ? Theme.primary : Theme.glassEdge

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 10
                    spacing: 8

                    AppIcon {
                        name: "search"
                        implicitWidth: 16
                        implicitHeight: 16
                        iconColor: Theme.glassTextMuted
                    }

                    TextInput {
                        id: searchInput
                        Accessible.name: qsTr("Поиск по музыкальной библиотеке")
                        Layout.fillWidth: true
                        color: Theme.glassTextPrimary
                        font.pixelSize: Theme.fontBody
                        clip: true
                        selectByMouse: true

                        Text {
                            anchors.fill: parent
                            text: qsTr("Поиск треков, альбомов, артистов...")
                            color: Theme.glassTextMuted
                            font.pixelSize: Theme.fontBody
                            visible: !searchInput.text && !searchInput.activeFocus
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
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
                            if (!navigationHistory.isRestoring) {
                                var targetSec = root.currentSection;
                                if (text.trim().length > 0 && targetSec !== 1 && targetSec !== 2 &&
                                    targetSec !== 8 && targetSec !== 0) {
                                    targetSec = 0;
                                }
                                navigationHistory.updateSearchQuery(targetSec, root.sectionPageName(targetSec), text, root.getCurrentScrollY());
                                if (text.trim().length > 0 && root.currentSection !== targetSec) {
                                    root.currentSection = targetSec;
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
                    IconButton {
                        visible: searchInput.text !== ""
                        implicitWidth: 24
                        implicitHeight: 24
                        iconName: "close"
                        iconSize: 14
                        tooltipText: qsTr("Очистить поиск")
                        onClicked: {
                            searchInput.text = "";
                            searchInput.forceActiveFocus();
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
                                                    root.goToSection(modelData.index);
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
                                                        root.goToSection(modelData.index);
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
                        id: homePage
                        anchors.fill: parent
                        player: player
                        playlistManager: playlistManager
                        trackModel: trackModel
                        statsManager: statsManager
                        z: root.currentSection === 9 ? 2 : 1
                        visible: opacity > 0.01
                        opacity: root.currentSection === 9 ? 1.0 : 0.0
                        enabled: root.currentSection === 9
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(110); easing.type: Easing.OutCubic } }
                        onOpenDailyPlaylist: root.goToSection(7)
                        onOpenTracks: root.goToSection(0)
                        onOpenFavorites: root.goToSection(8)
                        onOpenPulseWrapped: root.openPulseWrapped()
                    }

                    TracksPage {
                        id: tracksPage
                        anchors.fill: parent
                        player: player
                        trackModel: trackModel
                        albumModel: albumModel
                        trackContextMenu: trackContextMenu
                        isScanning: scanner.isScanning
                        onClearSearch: searchInput.text = ""
                        onAddFolder: folderDialog.open()
                        onOpenFiles: fileDialog.open()
                        onRescanRequested: scanner.rescanAll()
                        onOpenBatchTagRequested: (flt) => batchTagDialog.openForFilter(flt)
                        onOpenAlbumRequested: (albumId, albumData) => {
                            root.openAlbum(albumId, albumData, 0);
                        }
                        onSmartFilterChangedByUser: (filter) => {
                            if (!navigationHistory.isRestoring && root.currentSection === 0) {
                                navigationHistory.navigate("tracks", {
                                    section: 0,
                                    smartFilter: filter
                                }, root.getCurrentScrollY());
                            }
                        }
                        z: root.currentSection === 0 ? 2 : 1
                        visible: opacity > 0.01
                        opacity: root.currentSection === 0 ? 1.0 : 0.0
                        enabled: root.currentSection === 0
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(110); easing.type: Easing.OutCubic } }
                    }

                    FavoritesPage {
                        id: favoritesPage
                        anchors.fill: parent
                        player: player
                        favoriteTrackModel: favoriteTrackModel
                        trackContextMenu: trackContextMenu
                        z: root.currentSection === 8 ? 2 : 1
                        visible: opacity > 0.01
                        opacity: root.currentSection === 8 ? 1.0 : 0.0
                        enabled: root.currentSection === 8
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(110); easing.type: Easing.OutCubic } }
                    }

                    DailyPlaylistPage {
                        id: dailyPlaylistPage
                        anchors.fill: parent
                        player: player
                        playlistManager: playlistManager
                        trackContextMenu: trackContextMenu
                        exportPlaylistDialog: exportPlaylistDialog
                        importPlaylistDialog: importPlaylistDialog
                        z: root.currentSection === 7 ? 2 : 1
                        visible: opacity > 0.01
                        opacity: root.currentSection === 7 ? 1.0 : 0.0
                        enabled: root.currentSection === 7
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(110); easing.type: Easing.OutCubic } }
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
                        onOpenPlaylistRequested: (playlistId, playlistData) => root.openPlaylist(playlistId, playlistData)
                        onBackRequested: {
                            if (!navigationHistory.back(root.getCurrentScrollY())) {
                                playlistsPage.resetSelectionDirect();
                            }
                        }
                        z: root.currentSection === 10 ? 2 : 1
                        visible: opacity > 0.01
                        opacity: root.currentSection === 10 ? 1.0 : 0.0
                        enabled: root.currentSection === 10
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(110); easing.type: Easing.OutCubic } }
                        onOpacityChanged: {
                            if (opacity <= 0.01 && root.currentSection !== 10 && selectedPlaylistId !== -1) {
                                resetSelectionDirect();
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
                        isScanning: scanner.isScanning
                        onRescanRequested: scanner.rescanAll()
                        onShowToastRequested: (msg) => root.showToast(msg)
                        onOpenAlbumRequested: (albumId, albumData) => root.openAlbum(albumId, albumData, -1)
                        onBackRequested: {
                            if (!navigationHistory.back(root.getCurrentScrollY())) {
                                albumsPage.resetSelectionDirect();
                            }
                        }
                        z: root.currentSection === 1 ? 2 : 1
                        visible: opacity > 0.01
                        opacity: root.currentSection === 1 ? 1.0 : 0.0
                        enabled: root.currentSection === 1
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(110); easing.type: Easing.OutCubic } }
                        onOpacityChanged: {
                            if (opacity <= 0.01 && root.currentSection !== 1 && (selectedAlbumId !== -1 || transitionProgress > 0.001)) {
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
                        onOpenArtistRequested: (artistId, artistData) => root.openArtist(artistId, artistData)
                        onOpenAlbumRequested: (albumId, albumData, heroRect) => {
                            if (albumsPage && heroRect && heroRect.width > 0 && heroRect.height > 0) {
                                var uri = (albumData && albumData.coverUri) ? albumData.coverUri : "";
                                albumsPage.prepareHeroFromRect(albumId, uri, heroRect);
                            }
                            root.openAlbum(albumId, albumData, 2, artistsPage.selectedArtistId, artistsPage.selectedArtistData);
                        }
                        onOpenAlbumInSpotifyRequested: (albumTitle, artistName, coverUrl, deezerAlbumId) => {
                            root.goToSection(11);
                            if (typeof spotifyPage !== "undefined" && spotifyPage) {
                                spotifyPage.openDiscographyAlbum(albumTitle, artistName, coverUrl, deezerAlbumId);
                            }
                        }
                        onBackRequested: {
                            if (!navigationHistory.back(root.getCurrentScrollY())) {
                                artistsPage.resetSelectionDirect();
                            }
                        }
                        onArtistTabChangedByUser: (tab) => {
                            if (!navigationHistory.isRestoring && root.currentSection === 2 && artistsPage.selectedArtistId !== -1) {
                                navigationHistory.navigate("artist_detail", {
                                    section: 2,
                                    artistId: artistsPage.selectedArtistId,
                                    artistData: artistsPage.selectedArtistData,
                                    artistTab: tab
                                }, root.getCurrentScrollY());
                            }
                        }
                        onShowToastRequested: (msg) => root.showToast(msg)
                        z: root.currentSection === 2 ? 2 : 1
                        visible: opacity > 0.01
                        opacity: root.currentSection === 2 ? 1.0 : 0.0
                        enabled: root.currentSection === 2
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(110); easing.type: Easing.OutCubic } }
                        onOpacityChanged: {
                            if (opacity <= 0.01 && root.currentSection !== 2 && (selectedArtistId !== -1 || transitionProgress > 0.001)) {
                                resetSelectionDirect();
                            }
                        }
                    }

                    FoldersPage {
                        scanner: scanner
                        anchors.fill: parent
                        folderModel: folderModel
                        folderDialog: folderDialog
                        z: root.currentSection === 3 ? 2 : 1
                        visible: opacity > 0.01
                        opacity: root.currentSection === 3 ? 1.0 : 0.0
                        enabled: root.currentSection === 3
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(110); easing.type: Easing.OutCubic } }
                    }

                    LyricsPage {
                        id: lyricsPage
                        anchors.fill: parent
                        player: player
                        lyricsManager: lyricsManager
                        lrcFileDialog: lrcFileDialog
                        whisperGenerator: whisperGenerator
                        focusMode: root.focusTrackKaraokeMode
                        onExitFocusMode: root.toggleFocusTrackKaraoke()
                        onToggleFocusRequested: root.toggleFocusTrackKaraoke()
                        onShowToastRequested: (msg) => root.showToast(msg)
                        z: root.currentSection === 4 ? 2 : 1
                        visible: opacity > 0.01
                        opacity: root.currentSection === 4 ? 1.0 : 0.0
                        enabled: root.currentSection === 4
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(110); easing.type: Easing.OutCubic } }
                    }

                    StatsPage {
                        id: statsPage
                        anchors.fill: parent
                        player: player
                        statsManager: statsManager
                        clearStatsConfirmDialog: clearStatsConfirmDialog
                        z: root.currentSection === 5 ? 2 : 1
                        visible: opacity > 0.01
                        opacity: root.currentSection === 5 ? 1.0 : 0.0
                        enabled: root.currentSection === 5
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(110); easing.type: Easing.OutCubic } }
                        onOpenArtist: (id, data) => root.openArtist(id, data)
                        onOpenWrappedRequested: root.openPulseWrapped()
                        onPeriodChangedByUser: (period) => {
                            if (!navigationHistory.isRestoring && root.currentSection === 5) {
                                navigationHistory.navigate("stats", {
                                    section: 5,
                                    statsPeriod: period,
                                    statsTopTab: statsPage.currentTopTab
                                }, root.getCurrentScrollY());
                            }
                        }
                        onTopTabChangedByUser: (tab) => {
                            if (!navigationHistory.isRestoring && root.currentSection === 5) {
                                navigationHistory.navigate("stats", {
                                    section: 5,
                                    statsPeriod: statsManager.period,
                                    statsTopTab: tab
                                }, root.getCurrentScrollY());
                            }
                        }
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
                        onCategoryChangedByUser: (cat) => {
                            if (!navigationHistory.isRestoring && root.currentSection === 6) {
                                navigationHistory.navigate("settings", {
                                    section: 6,
                                    settingsCategory: cat
                                }, root.getCurrentScrollY());
                            }
                        }
                        onOpenSpotifyRequested: root.goToSection(11)
                        onOpenEqualizerRequested: equalizerDialog.open()
                        onOpenSignalPathRequested: globalSignalPathDialog.open()
                        onOpenBatchTagRequested: batchTagDialog.openForFilter("")
                        onOpenAbxComparatorRequested: abxComparatorDialog.open()
                        z: root.currentSection === 6 ? 2 : 1
                        visible: opacity > 0.01
                        opacity: root.currentSection === 6 ? 1.0 : 0.0
                        enabled: root.currentSection === 6
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(110); easing.type: Easing.OutCubic } }
                    }

                    SpotifyPage {
                        id: spotifyPage
                        anchors.fill: parent
                        player: player
                        playlistManager: playlistManager
                        onShowToastRequested: (msg) => root.showToast(msg)
                        onTabChangedByUser: (tab) => {
                            if (!navigationHistory.isRestoring && root.currentSection === 11) {
                                navigationHistory.navigate("spotify", {
                                    section: 11,
                                    spotifyTab: tab
                                }, root.getCurrentScrollY());
                            }
                        }
                        onOpenNowPlayingRequested: {
                            root.openNowPlaying();
                        }
                        z: root.currentSection === 11 ? 2 : 1
                        visible: opacity > 0.01
                        opacity: root.currentSection === 11 ? 1.0 : 0.0
                        enabled: root.currentSection === 11
                        Behavior on opacity { NumberAnimation { duration: Theme.duration(110); easing.type: Easing.OutCubic } }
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
            wasapiManager: wasapiManager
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
                    root.closeNowPlaying();
                } else {
                    root.openNowPlaying();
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

    Binding {
        target: Theme
        property: "hasActiveTrack"
        value: player.hasTrack
    }

    readonly property bool isNowPlayingAnimating: typeof nowPlayingOverlay !== "undefined" && nowPlayingOverlay && nowPlayingOverlay.transitionProgress > 0.001 && nowPlayingOverlay.transitionProgress < 0.999

    // ================== ПЛАВАЮЩИЙ МИНИ-ПЛЕЕР LIQUID GLASS (ЕДИНЫЕ ТОКЕНЫ Theme) ==================
    GlassPanel {
        id: floatingMiniPlayer
        backdrop: pageContent
        elevationShadow: false
        live: Theme.ambientMotion && !root.isNowPlayingAnimating
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: floatingBottomControls.top
        anchors.bottomMargin: 10
        width: Math.min(parent.width - 24, 860)
        height: 64
        cornerRadius: height / 2
        visible: !root.isMiniPlayer && (!nowPlayingOverlay || nowPlayingOverlay.transitionProgress < 0.34)
        opacity: (nowPlayingOverlay && nowPlayingOverlay.transitionProgress > 0.0) ? Math.max(0.0, 1.0 - nowPlayingOverlay.transitionProgress * 3.0) : 1.0
        z: 25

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
            anchors.leftMargin: 16
            anchors.rightMargin: 14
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

                    // Скруглённая обложка альбома (концентрично вписана в скругление капсулы)
                    Item {
                        id: miniCoverContainer
                        implicitWidth: 42
                        implicitHeight: 42
                        Layout.alignment: Qt.AlignVCenter
                        opacity: (nowPlayingOverlay && nowPlayingOverlay.transitionProgress > 0.001) ? 0.0 : 1.0

                        RoundedImage {
                            id: miniCoverImage
                            anchors.fill: parent
                            radius: 14
                            source: (player && player.hasCover) ? player.coverArtUrl : ""
                            fillMode: Image.PreserveAspectCrop
                            visible: player && player.hasCover && status === Image.Ready
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: 14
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
                            color: Theme.glassTextPrimary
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
                                color: Theme.glassTextMuted
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                Layout.fillWidth: true
                            }

                            FormatChip {
                                visible: player && player.hasTrack && formatText.length > 0
                                formatText: (player && player.hasTrack) ? (player.fileFormat || "") : ""
                                Layout.preferredHeight: 18
                                onClicked: globalSignalPathDialog.open()
                            }
                        }
                    }
                }
            }

            // Правая часть: регулятор громкости перед кнопками Like, Previous, Play/Pause, Next
            RowLayout {
                spacing: 6
                Layout.alignment: Qt.AlignVCenter

                RowLayout {
                    id: miniVolumeRow
                    visible: floatingMiniPlayer.width >= 520
                    spacing: 6
                    Layout.alignment: Qt.AlignVCenter
                    property real savedVolumeBeforeMute: 0.7

                    WheelHandler {
                        onWheel: (wheel) => {
                            if (!player) return;
                            var delta = wheel.angleDelta.y > 0 ? 0.02 : -0.02;
                            var nextVol = Math.round(Math.max(0.0, Math.min(1.0, player.volume + delta)) * 50) / 50;
                            player.setVolume(nextVol);
                        }
                    }

                    Button {
                        id: miniMuteButton
                        implicitWidth: 34
                        implicitHeight: 34
                        padding: 0
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: Item {
                            GlassPanel {
                                anchors.fill: parent
                                visible: Theme.liquidGlass
                                backdrop: pageContent
                                cornerRadius: 17
                                elevationShadow: false
                                live: Theme.ambientMotion && !root.isNowPlayingAnimating
                                tint: miniMuteButton.pressed ? Theme.glassButtonPressed : (miniMuteButton.hovered ? Theme.glassButtonHover : Theme.glassButtonTint)
                                fallbackTint: Theme.glassButtonTint
                                edgeColor: Qt.rgba(1, 1, 1, miniMuteButton.hovered ? 0.24 : 0.14)
                                highlightColor: Qt.rgba(1, 1, 1, 0.30)
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: !Theme.liquidGlass
                                color: miniMuteButton.hovered ? Theme.pillFill : "transparent"
                                radius: 17
                                Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                            }
                        }
                        contentItem: Item {
                            Icon {
                                anchors.centerIn: parent
                                name: (!player || player.volume <= 0.001) ? "volume_off" : "volume_up"
                                size: 18
                                color: (!player || player.volume <= 0.001) ? Theme.glassTextMuted : Theme.glassTextPrimary
                            }
                        }
                        scale: pressed ? 0.90 : (hovered ? 1.06 : 1.0)
                        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                        onClicked: {
                            if (!player) return;
                            if (player.volume > 0.001) {
                                miniVolumeRow.savedVolumeBeforeMute = player.volume;
                                player.setVolume(0.0);
                            } else {
                                player.setVolume(miniVolumeRow.savedVolumeBeforeMute > 0.02 ? miniVolumeRow.savedVolumeBeforeMute : 0.7);
                            }
                        }
                    }

                    Slider {
                        id: miniVolumeSlider
                        Accessible.name: qsTr("Громкость")
                        Layout.preferredWidth: 84
                        Layout.alignment: Qt.AlignVCenter
                        from: 0.0
                        to: 1.0
                        stepSize: 0.02
                        snapMode: Slider.SnapAlways

                        Binding on value {
                            when: !miniVolumeSlider.pressed && !!player
                            value: player ? player.volume : 0.7
                            restoreMode: Binding.RestoreBinding
                        }

                        onMoved: {
                            if (!player) return;
                            var v = Math.round(value * 50) / 50;
                            if (v > 0.001) miniVolumeRow.savedVolumeBeforeMute = v;
                            player.setVolume(v);
                        }

                        HoverHandler { cursorShape: Qt.PointingHandCursor }

                        background: Rectangle {
                            x: miniVolumeSlider.leftPadding
                            y: miniVolumeSlider.topPadding + miniVolumeSlider.availableHeight / 2 - height / 2
                            width: miniVolumeSlider.availableWidth
                            height: (miniVolumeSlider.hovered || miniVolumeSlider.pressed) ? 5.5 : 3.5
                            radius: height / 2
                            color: Qt.rgba(1, 1, 1, 0.16)
                            Behavior on height { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                            Rectangle {
                                width: Math.min(parent.width, Math.max(0, miniVolumeSlider.visualPosition * parent.width))
                                height: parent.height
                                radius: parent.radius
                                color: Qt.rgba(1, 1, 1, 0.90)
                            }
                        }

                        handle: Rectangle {
                            x: miniVolumeSlider.leftPadding + miniVolumeSlider.visualPosition * (miniVolumeSlider.availableWidth - width)
                            y: miniVolumeSlider.topPadding + miniVolumeSlider.availableHeight / 2 - height / 2
                            width: miniVolumeSlider.pressed ? 13 : (miniVolumeSlider.hovered ? 11 : 9)
                            height: width
                            radius: width / 2
                            color: "#FFFFFF"
                            Behavior on width { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                        }
                    }

                    Text {
                        visible: floatingMiniPlayer.width >= 620
                        text: Math.round((player ? player.volume : 0.7) * 100) + "%"
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.bold: true
                        color: (miniVolumeSlider.hovered || miniVolumeSlider.pressed) ? "#FFFFFF" : Theme.glassTextMuted
                        Layout.preferredWidth: 32
                        horizontalAlignment: Text.AlignRight
                        Layout.alignment: Qt.AlignVCenter
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    }
                }

                // Тонкий разделитель между регулятором громкости и кнопками управления
                Rectangle {
                    visible: floatingMiniPlayer.width >= 520
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 22
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    Layout.alignment: Qt.AlignVCenter
                    color: Qt.rgba(1, 1, 1, 0.14)
                }

                // Кнопка «В любимые» (touch target >= 36x36)
                Button {
                    id: miniLikeButton
                    implicitWidth: 38
                    implicitHeight: 38
                    padding: 0
                    visible: player && player.hasTrack
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Item {
                        GlassPanel {
                            anchors.fill: parent
                            visible: Theme.liquidGlass
                            backdrop: pageContent
                            cornerRadius: 19
                            elevationShadow: false
                            live: Theme.ambientMotion && !root.isNowPlayingAnimating
                            tint: miniLikeButton.pressed ? Theme.glassButtonPressed : (miniLikeButton.hovered ? Theme.glassButtonHover : Theme.glassButtonTint)
                            fallbackTint: Theme.glassButtonTint
                            edgeColor: Qt.rgba(1, 1, 1, miniLikeButton.hovered ? 0.24 : 0.14)
                            highlightColor: Qt.rgba(1, 1, 1, 0.30)
                        }
                        Rectangle {
                            anchors.fill: parent
                            visible: !Theme.liquidGlass
                            color: miniLikeButton.hovered ? Theme.pillFill : "transparent"
                            radius: 19
                            Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                        }
                    }
                    readonly property bool isSpotifyTrack: {
                        if (!player || !player.hasTrack) return false;
                        if (player.isSpotifyTrack) return true;
                        if (player.isOnline) return true;
                        var fp = player.currentFilePath || "";
                        return fp.indexOf("spotify:") === 0 || fp.indexOf("online:") === 0 || fp.indexOf("http://") === 0 || fp.indexOf("https://") === 0;
                    }
                    property bool isFavorite: {
                        if (isSpotifyTrack) {
                            var _sync = SpotifyManager.likedTracks;
                            return typeof SpotifyManager !== "undefined" && SpotifyManager && SpotifyManager.isSpotifyTrackLiked("", player.artist, player.trackTitle);
                        }
                        return !!(player && player.currentTrackRating === 1);
                    }
                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            name: miniLikeButton.isFavorite ? "favorite" : "favorite_border"
                            size: 18
                            color: miniLikeButton.isFavorite ? (miniLikeButton.isSpotifyTrack ? Theme.spotifyGreen : Theme.glassTextPrimary) : Theme.glassTextMuted
                        }
                    }
                    scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                    onClicked: {
                        if (!player) return;
                        if (isSpotifyTrack) {
                            SpotifyManager.toggleSpotifyTrackLiked("", player.artist, player.trackTitle, player.album, player.coverArtUrl, player.duration);
                        } else {
                            var wasLiked = (player.currentTrackRating === 1);
                            player.setRating(wasLiked ? 0 : 1);
                        }
                    }
                }

                // Предыдущий трек
                Button {
                    id: miniPrevButton
                    implicitWidth: 38
                    implicitHeight: 38
                    padding: 0
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Item {
                        GlassPanel {
                            anchors.fill: parent
                            visible: Theme.liquidGlass
                            backdrop: pageContent
                            cornerRadius: 19
                            elevationShadow: false
                            live: Theme.ambientMotion && !root.isNowPlayingAnimating
                            tint: miniPrevButton.pressed ? Theme.glassButtonPressed : (miniPrevButton.hovered ? Theme.glassButtonHover : Theme.glassButtonTint)
                            fallbackTint: Theme.glassButtonTint
                            edgeColor: Qt.rgba(1, 1, 1, miniPrevButton.hovered ? 0.24 : 0.14)
                            highlightColor: Qt.rgba(1, 1, 1, 0.30)
                        }
                        Rectangle {
                            anchors.fill: parent
                            visible: !Theme.liquidGlass
                            color: miniPrevButton.hovered ? Theme.pillFill : "transparent"
                            radius: 19
                            Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                        }
                    }
                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            name: "skip_previous"
                            size: 20
                            color: Theme.glassTextPrimary
                        }
                    }
                    scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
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
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Item {
                        GlassPanel {
                            anchors.fill: parent
                            visible: Theme.liquidGlass
                            backdrop: pageContent
                            cornerRadius: 20
                            elevationShadow: false
                            live: Theme.ambientMotion && !root.isNowPlayingAnimating
                            tint: miniPlayButton.pressed ? Theme.glassFilledPressed : (miniPlayButton.hovered ? Theme.glassFilledHover : Theme.glassFilledBg)
                            fallbackTint: Theme.glassFilledBg
                            edgeColor: Qt.rgba(1, 1, 1, miniPlayButton.hovered ? 0.30 : 0.20)
                            highlightColor: Qt.rgba(1, 1, 1, 0.36)
                        }
                        Rectangle {
                            anchors.fill: parent
                            visible: !Theme.liquidGlass
                            color: miniPlayButton.hovered ? Theme.pillFillHover : Theme.pillFill
                            radius: 20
                            Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                        }
                    }
                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            name: (player && player.isPlaying) ? "pause" : "play_arrow"
                            size: 22
                            color: Theme.glassTextPrimary
                        }
                    }
                    scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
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
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Item {
                        GlassPanel {
                            anchors.fill: parent
                            visible: Theme.liquidGlass
                            backdrop: pageContent
                            cornerRadius: 19
                            elevationShadow: false
                            live: Theme.ambientMotion && !root.isNowPlayingAnimating
                            tint: miniNextButton.pressed ? Theme.glassButtonPressed : (miniNextButton.hovered ? Theme.glassButtonHover : Theme.glassButtonTint)
                            fallbackTint: Theme.glassButtonTint
                            edgeColor: Qt.rgba(1, 1, 1, miniNextButton.hovered ? 0.24 : 0.14)
                            highlightColor: Qt.rgba(1, 1, 1, 0.30)
                        }
                        Rectangle {
                            anchors.fill: parent
                            visible: !Theme.liquidGlass
                            color: miniNextButton.hovered ? Theme.pillFill : "transparent"
                            radius: 19
                            Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
                        }
                    }
                    contentItem: Item {
                        Icon {
                            anchors.centerIn: parent
                            name: "skip_next"
                            size: 20
                            color: Theme.glassTextPrimary
                        }
                    }
                    scale: pressed ? 0.90 : (hovered ? 1.08 : 1.0)
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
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
        width: Math.min(parent.width - 24, 860)
        height: 56
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 16
        visible: !root.isMiniPlayer && (!nowPlayingOverlay || nowPlayingOverlay.transitionProgress < 0.34)
        opacity: (nowPlayingOverlay && nowPlayingOverlay.transitionProgress > 0.0) ? Math.max(0.0, 1.0 - nowPlayingOverlay.transitionProgress * 3.0) : 1.0
        z: 25

        // ТАБ-БАР (ОБЩИЙ КОМПОНЕНТ GlassTabBar С ЕДИНЫМИ ТОКЕНАМИ СТЕКЛА)
        GlassTabBar {
            id: floatingTabBar
            backdrop: pageContent
            live: Theme.ambientMotion && !root.isNowPlayingAnimating
            anchors.left: parent.left
            anchors.right: floatingSearchButton.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            maxCapsuleWidth: 76
            labelPixelSize: 10

            activeIndex: {
                switch (root.currentSection) {
                    case 9: return 0;  // Главная
                    case 0: return 1;  // Треки
                    case 1: return 2;  // Альбомы
                    case 2: return 3;  // Артисты
                    case 8: return 4;  // Любимые
                    case 10: return 5; // Плейлисты
                    case 7: return 6;  // Плейлист дня
                    case 5: return 7;  // Статистика
                    case 11: return 8; // Spotify
                    case 6: return 9;  // Настройки
                    default: return -1;
                }
            }

            model: [
                { name: qsTr("Главная"), icon: "home", section: 9 },
                { name: qsTr("Треки"), icon: "library_music", section: 0 },
                { name: qsTr("Альбомы"), icon: "album", section: 1 },
                { name: qsTr("Артисты"), icon: "person", section: 2 },
                { name: qsTr("Любимые"), icon: "favorite", section: 8 },
                { name: qsTr("Плейлисты"), icon: "queue_music", section: 10 },
                { name: qsTr("Плейлист дня"), icon: "auto_awesome", section: 7 },
                { name: qsTr("Статистика"), icon: "bar_chart", section: 5 },
                { name: qsTr("Spotify"), icon: "spotify", section: 11, accentColor: Theme.spotifyGreen },
                { name: qsTr("Настройки"), icon: "tune", section: 6 }
            ]

            onTabClicked: (index, tabData) => {
                if (tabData && tabData.section !== undefined) {
                    root.goToSection(tabData.section);
                }
            }
        }

        // КНОПКА ПОИСКА (Отдельная круглая GlassPanel справа от таб-бара)
        GlassPanel {
            id: floatingSearchButton
            backdrop: pageContent
            elevationShadow: false
            live: Theme.ambientMotion && !root.isNowPlayingAnimating
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 56
            height: 56
            cornerRadius: height / 2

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
                color: searchMouse.containsMouse ? Theme.glassTextPrimary : Theme.alpha(Theme.glassTextPrimary, 0.85)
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
                    HoverHandler { cursorShape: miniPlayBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    opacity: miniPlayBtn.enabled ? 1.0 : 0.45
                    scale: !miniPlayBtn.enabled ? 1.0 : (pressed ? 0.92 : (hovered ? 1.06 : 1.0))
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
                        Behavior on color { ColorAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }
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
                        root.showToast(qsTr("Добавлено в очередь: %1 треков").arg(count));
                    } else {
                        root.showToast(qsTr("Воспроизведение: %1 треков").arg(count));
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

    // Всплывающие плашки (Toast) отключены по запросу пользователя, чтобы не перекрывать кнопки управления
    function showToast(msg) {
        // Не показываем всплывающую плашку поверх интерфейса
    }

    // Полноэкранный экран «Сейчас играет» (Now Playing View в стиле PixelPlayer)
    NowPlayingView {
        id: nowPlayingOverlay
        anchors.fill: parent
        z: 90
        originItem: floatingMiniPlayer
        player: player
        eqManager: eqManager
        lyricsManager: lyricsManager
        whisperGenerator: whisperGenerator
        spatialManager: spatialManager
        wasapiManager: wasapiManager
        isOpen: root.nowPlayingOpen
        queueOpen: root.queueDrawerOpen
        onShowToastRequested: (msg) => root.showToast(msg)
        onCloseRequested: root.closeNowPlaying()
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
        onOpenOutputSettingsRequested: {
            root.closeNowPlaying();
            root.goToSection(6);
            settingsPage.currentCategory = 1;
        }
        floatingLyricsActive: desktopFloatingLyrics.visible
        onToggleFloatingLyricsRequested: root.toggleDesktopFloatingLyrics()
    }

    // Глобальный визуальный диалог «Поток аудио» в один клик (из мини-плеера, пикера вывода и Настроек)
    AudioSignalPathDialog {
        id: globalSignalPathDialog
        player: player
        eqManager: eqManager
        spatialManager: spatialManager
        wasapiManager: wasapiManager
        onOpenEqualizerRequested: equalizerDialog.open()
        onOpenOutputSettingsRequested: {
            root.goToSection(6);
            settingsPage.currentCategory = 1;
        }
        onOpenTrackPropertiesRequested: {
            if (player.hasTrack) {
                propertiesDialog.trackData = player.getTrackProperties(player.currentFilePath);
                propertiesDialog.open();
            }
        }
    }

    // Массовый пакетный редактор тегов (RegExp) и переименователь файлов/папок
    BatchTagDialog {
        id: batchTagDialog
        onShowToastRequested: (msg) => root.showToast(msg)
    }

    // Аудиофильский слепой ABX-компаратор
    AbxComparatorDialog {
        id: abxComparatorDialog
        player: player
        eqManager: eqManager
        onShowToastRequested: (msg) => root.showToast(msg)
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
        player: player
        onShowToastRequested: (msg) => root.showToast(msg)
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
            root.openAlbum(albumId, albumData, 0);
        }
        onOpenArtistRequested: (artistId, artistData) => {
            root.openArtist(artistId, artistData);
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
                root.goToSection(6);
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
