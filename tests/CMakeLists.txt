find_package(Qt6 REQUIRED COMPONENTS Test Core Sql Network Multimedia Gui)

set(TEST_COMMON_INCLUDES
    ${CMAKE_SOURCE_DIR}/src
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
    ${taglib_SOURCE_DIR}/taglib/wavpack
    ${taglib_SOURCE_DIR}/taglib/mpc
    ${taglib_SOURCE_DIR}/taglib/asf
    ${taglib_BINARY_DIR}
)

function(add_player_test TEST_NAME)
    add_executable(${TEST_NAME} ${ARGN})
    set_target_properties(${TEST_NAME} PROPERTIES AUTOMOC ON)
    target_include_directories(${TEST_NAME} PRIVATE ${TEST_COMMON_INCLUDES})
    target_compile_definitions(${TEST_NAME} PRIVATE TAGLIB_STATIC)
    if(MSVC)
        target_compile_options(${TEST_NAME} PRIVATE /W4)
    else()
        target_compile_options(${TEST_NAME} PRIVATE -Wall -Wextra -Wpedantic)
    endif()
    target_link_libraries(${TEST_NAME} PRIVATE
        Qt6::Test
        Qt6::Core
        Qt6::Sql
        Qt6::Network
        Qt6::Multimedia
        Qt6::Gui
        tag
    )
    add_test(NAME ${TEST_NAME} COMMAND ${TEST_NAME})
    # Добавляем путь к DLL Qt и компилятора MinGW в окружение запуска тестов CTest
    set_tests_properties(${TEST_NAME} PROPERTIES
        ENVIRONMENT "PATH=$<TARGET_FILE_DIR:Qt6::Core>\;C:/Qt/Tools/mingw1310_64/bin\;$ENV{PATH}"
    )
endfunction()

# 1. Тесты базы данных SQLite
add_player_test(test_database
    test_database.cpp
    ${CMAKE_SOURCE_DIR}/src/databasemanager.cpp
    ${CMAKE_SOURCE_DIR}/src/libraryscanner.cpp
    ${CMAKE_SOURCE_DIR}/src/dsddecoder.cpp
)

# 2. Тесты текстов песен и .lrc
add_player_test(test_lyrics
    test_lyrics.cpp
    ${CMAKE_SOURCE_DIR}/src/lyricsmanager.cpp
    ${CMAKE_SOURCE_DIR}/src/databasemanager.cpp
    ${CMAKE_SOURCE_DIR}/src/libraryscanner.cpp
    ${CMAKE_SOURCE_DIR}/src/dsddecoder.cpp
)

# 3. Тесты очереди воспроизведения
add_player_test(test_queue
    test_queue.cpp
    ${CMAKE_SOURCE_DIR}/src/playbackqueue.cpp
)

# 4. Тесты сканера библиотеки и артистов
add_player_test(test_scanner
    test_scanner.cpp
    ${CMAKE_SOURCE_DIR}/src/libraryscanner.cpp
    ${CMAKE_SOURCE_DIR}/src/databasemanager.cpp
    ${CMAKE_SOURCE_DIR}/src/dsddecoder.cpp
)

# 5. Нагрузочные тесты
add_player_test(test_stress
    test_stress.cpp
    ${CMAKE_SOURCE_DIR}/src/databasemanager.cpp
    ${CMAKE_SOURCE_DIR}/src/playbackqueue.cpp
    ${CMAKE_SOURCE_DIR}/src/lyricsmanager.cpp
    ${CMAKE_SOURCE_DIR}/src/libraryscanner.cpp
    ${CMAKE_SOURCE_DIR}/src/dsddecoder.cpp
)

# 6. Тесты учёта прослушиваний и статистики
add_player_test(test_stats
    test_stats.cpp
    ${CMAKE_SOURCE_DIR}/src/databasemanager.cpp
    ${CMAKE_SOURCE_DIR}/src/statsmanager.cpp
    ${CMAKE_SOURCE_DIR}/src/libraryscanner.cpp
    ${CMAKE_SOURCE_DIR}/src/dsddecoder.cpp
)

# 7. Тесты генератора «Плейлист дня»
add_player_test(test_daily_playlist
    test_daily_playlist.cpp
    ${CMAKE_SOURCE_DIR}/src/databasemanager.cpp
    ${CMAKE_SOURCE_DIR}/src/dailyplaylistgenerator.cpp
    ${CMAKE_SOURCE_DIR}/src/libraryscanner.cpp
    ${CMAKE_SOURCE_DIR}/src/dsddecoder.cpp
)

# 8. Тесты палитры Material 3 и модели HCT
add_player_test(test_palette
    test_palette.cpp
    ${CMAKE_SOURCE_DIR}/src/paletteextractor.cpp
)

# 9. Тесты 10-полосного DSP-эквалайзера, темброблока и пресетов
add_player_test(test_equalizer
    test_equalizer.cpp
    ${CMAKE_SOURCE_DIR}/src/audioequalizerdsp.cpp
    ${CMAKE_SOURCE_DIR}/src/equalizermanager.cpp
)

# 10. Тесты нативного DSD-декодера (.dsf / .dff)
add_player_test(test_dsd
    test_dsd.cpp
    ${CMAKE_SOURCE_DIR}/src/dsddecoder.cpp
)

# 11. Тесты WASAPI Exclusive движка (IAudioClient + упаковка форматов)
add_player_test(test_wasapi
    test_wasapi.cpp
    ${CMAKE_SOURCE_DIR}/src/wasapiexclusiveengine.cpp
    ${CMAKE_SOURCE_DIR}/src/audioresampler.cpp
)
if(WIN32)
    target_link_libraries(test_wasapi PRIVATE avrt ole32)
endif()
