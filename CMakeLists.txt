cmake_minimum_required(VERSION 3.16)

project(Pulse VERSION 1.0.0 LANGUAGES CXX)

# По умолчанию собираем в Release (-O3 -DNDEBUG), если тип сборки не задан явно
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type" FORCE)
endif()

# Стандарт C++17 согласно AGENTS.md
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Включаем автоматическую генерацию MOC, UIC и RCC
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
set(CMAKE_AUTOUIC ON)

# Поиск необходимых компонентов Qt 6 (включая Multimedia для звука, Sql для БД, Network для онлайн-текстов и ShaderTools для GLSL)
find_package(Qt6 REQUIRED COMPONENTS Quick QuickControls2 Multimedia SpatialAudio Sql Network ShaderTools)

# Подавление предупреждения о структуре подпапок QML в Qt 6.8+
if(COMMAND qt_policy)
    qt_policy(SET QTP0004 NEW)
endif()

# Стандартная настройка проекта Qt (доступна с Qt 6.3+)
if(COMMAND qt_standard_project_setup)
    qt_standard_project_setup()
endif()

# Подключение TagLib через FetchContent (статическая библиотека)
include(FetchContent)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "Build TagLib as static library" FORCE)
set(BUILD_TESTING OFF CACHE BOOL "Disable TagLib tests" FORCE)
set(BUILD_EXAMPLES OFF CACHE BOOL "Disable TagLib examples" FORCE)

FetchContent_Declare(
    taglib
    GIT_REPOSITORY https://github.com/taglib/taglib.git
    GIT_TAG        v2.0.2
    GIT_SHALLOW    TRUE
)
FetchContent_MakeAvailable(taglib)

# Подключение whisper.cpp для автономного распознавания текстов песен и караоке
set(WHISPER_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_SERVER OFF CACHE BOOL "" FORCE)
set(GGML_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(GGML_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
add_subdirectory(3rdparty/whisper.cpp EXCLUDE_FROM_ALL)

# Исполняемый файл приложения
set(APP_SOURCES
    src/main.cpp
    src/smtcmanager.cpp
)
if(WIN32)
    list(APPEND APP_SOURCES resources/app.rc)
    set_property(SOURCE resources/app.rc PROPERTY OBJECT_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/resources/icon.ico")
endif()

qt_add_executable(MusicPlayer
    ${APP_SOURCES}
)

target_include_directories(MusicPlayer PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/src
    ${CMAKE_CURRENT_SOURCE_DIR}/resources
    ${taglib_SOURCE_DIR}
    ${taglib_SOURCE_DIR}/taglib
    ${taglib_SOURCE_DIR}/taglib/toolkit
    ${taglib_SOURCE_DIR}/taglib/mpeg
    ${taglib_SOURCE_DIR}/taglib/mpeg/id3v2
    ${taglib_SOURCE_DIR}/taglib/mpeg/id3v2/frames
    ${taglib_SOURCE_DIR}/taglib/flac
    ${taglib_SOURCE_DIR}/taglib/ogg
    ${taglib_SOURCE_DIR}/taglib/ogg/vorbis
    ${taglib_SOURCE_DIR}/taglib/ogg/opus
    ${taglib_SOURCE_DIR}/taglib/riff
    ${taglib_SOURCE_DIR}/taglib/riff/wav
    ${taglib_SOURCE_DIR}/taglib/riff/aiff
    ${taglib_SOURCE_DIR}/taglib/mp4
    ${taglib_SOURCE_DIR}/taglib/ape
    ${taglib_SOURCE_DIR}/taglib/asf
    ${taglib_SOURCE_DIR}/taglib/wavpack
    ${taglib_SOURCE_DIR}/taglib/mpc
    ${taglib_SOURCE_DIR}/taglib/trueaudio
    ${taglib_BINARY_DIR}
)

# Определение для статической линковки TagLib (отключает __declspec(dllimport)) и текущей версии сборки
string(TIMESTAMP PULSE_BUILD_DATE "%Y.%m.%d")
target_compile_definitions(MusicPlayer PRIVATE
    TAGLIB_STATIC
    PULSE_APP_VERSION="v${PULSE_BUILD_DATE}"
)

# Строгие предупреждения компилятора для нашего кода
if(MSVC)
    target_compile_options(MusicPlayer PRIVATE /W4 /bigobj)
else()
    target_compile_options(MusicPlayer PRIVATE -Wall -Wextra -Wpedantic -Wa,-mbig-obj)
endif()

# Настройка свойств QML файлов (Theme.qml - синглтон)
set_source_files_properties(qml/Theme.qml PROPERTIES
    QT_QML_SINGLETON_TYPE TRUE
    QT_QML_SKIP_CACHEGEN TRUE
)
set_source_files_properties(qml/Main.qml PROPERTIES
    QT_QML_SKIP_CACHEGEN TRUE
)

# Регистрация модуля QML, исходников C++ и ресурсов
qt_add_qml_module(MusicPlayer
    URI MusicPlayer
    VERSION 1.0
    RESOURCE_PREFIX "/qt/qml"
    SOURCES
        src/audioplayer.h
        src/audioplayer.cpp
        src/silencedetector.h
        src/silencedetector.cpp
        src/playbackqueue.h
        src/playbackqueue.cpp
        src/databasemanager.h
        src/databasemanager.cpp
        src/tracklistmodel.h
        src/tracklistmodel.cpp
        src/albumlistmodel.h
        src/albumlistmodel.cpp
        src/artistlistmodel.h
        src/artistlistmodel.cpp
        src/artistimagemanager.h
        src/artistimagemanager.cpp
        src/artistbiomanager.h
        src/artistbiomanager.cpp
        src/coverimageprovider.h
        src/coverimageprovider.cpp
        src/libraryscanner.h
        src/libraryscanner.cpp
        src/foldermodel.h
        src/foldermodel.cpp
        src/lyricsmanager.h
        src/lyricsmanager.cpp
        src/statsmanager.h
        src/statsmanager.cpp
        src/dailyplaylistgenerator.h
        src/dailyplaylistgenerator.cpp
        src/playlistmanager.h
        src/playlistmanager.cpp
        src/equalizermanager.h
        src/equalizermanager.cpp
        src/biquadfilter.h
        src/audioequalizerdsp.h
        src/audioequalizerdsp.cpp
        src/audioresampler.h
        src/audioresampler.cpp
        src/spatialaudiomanager.h
        src/spatialaudiomanager.cpp
        src/paletteextractor.h
        src/paletteextractor.cpp
        src/appearancesettings.h
        src/appearancesettings.cpp
        src/whispergenerator.h
        src/whispergenerator.cpp
        src/integrationmanager.h
        src/integrationmanager.cpp
        src/globalkeyfilter.h
        src/globalkeyfilter.cpp
        src/taskbarmanager.h
        src/taskbarmanager.cpp
        src/windowssmtcmanager.h
        src/windowssmtcmanager.cpp
        src/wasapimanager.h
        src/wasapimanager.cpp
        src/wasapiexclusiveengine.h
        src/wasapiexclusiveengine.cpp
        src/dsddecoder.h
        src/dsddecoder.cpp
        src/vinylartmanager.h
        src/vinylartmanager.cpp
        src/favoritesservice.h
        src/favoritesservice.cpp
        src/spotifymanager.h
        src/spotifymanager.cpp
        src/batchtagmanager.h
        src/batchtagmanager.cpp
        src/abxcomparator.h
        src/abxcomparator.cpp
        src/updatechecker.h
        src/updatechecker.cpp
    QML_FILES
        qml/Theme.qml
        qml/NavigationHistory.qml
        qml/AppIcon.qml
        qml/WaveformBars.qml
        qml/QueueDrawer.qml
        qml/components/Icon.qml
        qml/components/ExpressiveButton.qml
        qml/components/IconButton.qml
        qml/components/HeartBurstButton.qml
        qml/components/ConnectedButtonGroup.qml
        qml/components/Chip.qml
        qml/components/Card.qml
        qml/components/Toast.qml
        qml/components/SectionHeader.qml
        qml/components/EmptyState.qml
        qml/components/TrackRow.qml
        qml/components/SpotifyTrackRow.qml
        qml/components/AlbumCard.qml
        qml/components/ArtistCard.qml
        qml/components/HeroCoverOverlay.qml
        qml/components/RoundedImage.qml
        qml/components/WavySlider.qml
        qml/components/FormatChip.qml
        qml/components/LyricsOffsetBar.qml
        qml/components/AudioOutputPicker.qml
        qml/components/AudioSignalPathDialog.qml
        qml/components/BatchTagDialog.qml
        qml/components/AbxComparatorDialog.qml
        qml/components/KaraokeWordLine.qml
        qml/components/BottomPlayerBar.qml
        qml/components/StereoPeakMeter.qml
        qml/components/NowPlayingView.qml
        qml/components/DesktopFloatingLyrics.qml
        qml/components/SpotlightDialog.qml
        qml/components/LyricsSourceDialog.qml
        qml/components/SmartWhisperDialog.qml
        qml/components/AddLyricsDialog.qml
        qml/components/SpotifyPlaylistsDialog.qml
        qml/components/SpotifyProxyCard.qml
        qml/components/ExpressiveMenu.qml
        qml/components/ExpressiveToolTip.qml
        qml/components/ExpressiveSlider.qml
        qml/components/ExpressiveSwitch.qml
        qml/components/GlassSurface.qml
        qml/components/GlassPanel.qml
        qml/components/GlassTabBar.qml
        qml/components/GlassFilterBar.qml
        qml/components/AmbientBackdrop.qml
        qml/components/MeshGradientBackdrop.qml
        qml/components/AppearancePanel.qml
        qml/components/InstrumentalBreakIndicator.qml
        qml/components/InstrumentalVisualizer.qml
        qml/components/PulseWrappedOverlay.qml
        qml/pages/HomePage.qml
        qml/pages/TracksPage.qml
        qml/pages/FavoritesPage.qml
        qml/pages/DailyPlaylistPage.qml
        qml/pages/PlaylistsPage.qml
        qml/pages/AlbumsPage.qml
        qml/pages/ArtistsPage.qml
        qml/pages/FoldersPage.qml
        qml/pages/LyricsPage.qml
        qml/pages/StatsPage.qml
        qml/pages/SettingsPage.qml
        qml/pages/SpotifyPage.qml
        qml/Main.qml
    RESOURCES
        resources/fonts/TTEspina-Regular.ttf
        resources/fonts/TTEspina-Bold.ttf
        resources/fonts/TTEspina-DemiBold.ttf
        resources/icon.jpg
        resources/app_icon.png
        resources/icon.png
        resources/icon.ico
        resources/icons/add.svg
        resources/icons/add_photo_alternate.svg
        resources/icons/album.svg
        resources/icons/arrow_back.svg
        resources/icons/arrow_downward.svg
        resources/icons/arrow_forward.svg
        resources/icons/arrow_upward.svg
        resources/icons/audio_file.svg
        resources/icons/auto_awesome.svg
        resources/icons/bar_chart.svg
        resources/icons/calendar_today.svg
        resources/icons/center_focus_strong.svg
        resources/icons/check.svg
        resources/icons/close.svg
        resources/icons/create_new_folder.svg
        resources/icons/dark_mode.svg
        resources/icons/delete.svg
        resources/icons/devices.svg
        resources/icons/diamond.svg
        resources/icons/dolby_atmos.svg
        resources/icons/download.svg
        resources/icons/drag_indicator.svg
        resources/icons/edit.svg
        resources/icons/equalizer.svg
        resources/icons/expand.svg
        resources/icons/explore.svg
        resources/icons/favorite.svg
        resources/icons/favorite_border.svg
        resources/icons/folder.svg
        resources/icons/folder_open.svg
        resources/icons/history.svg
        resources/icons/home.svg
        resources/icons/image.svg
        resources/icons/info.svg
        resources/icons/light_mode.svg
        resources/icons/library_music.svg
        resources/icons/lock_open.svg
        resources/icons/lossless.svg
        resources/icons/lyrics.svg
        resources/icons/menu_book.svg
        resources/icons/more_horiz.svg
        resources/icons/more_vert.svg
        resources/icons/music_note.svg
        resources/icons/music_note_beamed.svg
        resources/icons/music_note_sixteenth.svg
        resources/icons/music_note_stem.svg
        resources/icons/music_off.svg
        resources/icons/output_buds.svg
        resources/icons/output_speaker.svg
        resources/icons/pause.svg
        resources/icons/person.svg
        resources/icons/person_off.svg
        resources/icons/play_arrow.svg
        resources/icons/playlist_add.svg
        resources/icons/public.svg
        resources/icons/translate.svg
        resources/icons/tune.svg
        resources/icons/queue.svg
        resources/icons/queue_music.svg
        resources/icons/refresh.svg
        resources/icons/repeat.svg
        resources/icons/repeat_one.svg
        resources/icons/restart_alt.svg
        resources/icons/save.svg
        resources/icons/search.svg
        resources/icons/search_off.svg
        resources/icons/settings.svg
        resources/icons/shuffle.svg
        resources/icons/skip_next.svg
        resources/icons/skip_previous.svg
        resources/icons/sort.svg
        resources/icons/spotify.svg
        resources/icons/swap_vert.svg
        resources/icons/thumb_down.svg
        resources/icons/upload.svg
        resources/icons/volume_down.svg
        resources/icons/volume_mute.svg
        resources/icons/volume_off.svg
        resources/icons/volume_up.svg
)

# Компиляция GLSL фрагментных шейдеров жидкого стекла и тени в .qsb через qsb (Qt Shader Tools)
qt6_add_shaders(MusicPlayer "liquid_glass_shaders"
    PREFIX "/qt/qml/MusicPlayer"
    FILES
        shaders/liquid_glass.frag
        shaders/glass_shadow.frag
)

# Линковка зависимостей Qt и TagLib
target_link_libraries(MusicPlayer PRIVATE
    Qt6::Quick
    Qt6::QuickControls2
    Qt6::Multimedia
    Qt6::SpatialAudio
    Qt6::Sql
    Qt6::Network
    tag
    whisper
)

# Windows SMTC: WinRT Runtime API для интеграции с System Media Transport Controls
# (нужен IslandApp, медиакнопки, оверлей Windows)
if(WIN32)
    target_link_libraries(MusicPlayer PRIVATE
        runtimeobject   # RoInitialize, RoGetActivationFactory — ядро WinRT
        ole32           # CoInitialize (используется Qt)
        shcore          # CreateRandomAccessStreamOverStream
        shlwapi         # SHCreateMemStream
        avrt            # AvSetMmThreadCharacteristicsW для WASAPI Exclusive Pro Audio
    )
    # Нужны WinRT ABI-заголовки: windows.media.h, systemmediatransportcontrolsinterop.h
    # Они входят в стандартный Windows SDK, MinGW-w64 их включает
    target_compile_definitions(MusicPlayer PRIVATE
        WINVER=0x0A00         # Windows 10+
        _WIN32_WINNT=0x0A00
    )
endif()

# Для Windows: скрываем консольное окно при запуске приложения
if(WIN32)
    set_property(TARGET MusicPlayer PROPERTY WIN32_EXECUTABLE TRUE)
endif()

# Имя исполняемого файла — Pulse.exe
set_target_properties(MusicPlayer PROPERTIES
    OUTPUT_NAME "Pulse"
)

# Включение CTest и автотестов
enable_testing()
add_subdirectory(tests)
