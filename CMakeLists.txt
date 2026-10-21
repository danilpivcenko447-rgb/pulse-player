cmake_minimum_required(VERSION 3.16)

project(MusicPlayer VERSION 0.1.0 LANGUAGES CXX)

# Стандарт C++17 согласно AGENTS.md
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Включаем автоматическую генерацию MOC, UIC и RCC
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
set(CMAKE_AUTOUIC ON)

# Поиск необходимых компонентов Qt 6 (включая Multimedia для звука)
find_package(Qt6 REQUIRED COMPONENTS Quick QuickControls2 Multimedia)

# Подавление предупреждения о структуре подпапок QML в Qt 6.8+
if(COMMAND qt_policy)
    qt_policy(SET QTP0004 NEW)
endif()

# Стандартная настройка проекта Qt (доступна с Qt 6.3+)
if(COMMAND qt_standard_project_setup)
    qt_standard_project_setup()
endif()

# Исполняемый файл приложения
qt_add_executable(MusicPlayer
    src/main.cpp
)

target_include_directories(MusicPlayer PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/src
)

# Регистрация модуля QML, исходников C++ и ресурсов
qt_add_qml_module(MusicPlayer
    URI MusicPlayer
    VERSION 1.0
    RESOURCE_PREFIX "/qt/qml"
    SOURCES
        src/audioplayer.h
        src/audioplayer.cpp
    QML_FILES
        qml/Main.qml
)

# Линковка зависимостей Qt
target_link_libraries(MusicPlayer PRIVATE
    Qt6::Quick
    Qt6::QuickControls2
    Qt6::Multimedia
)

# Для Windows: скрываем консольное окно в Release-сборке
if(WIN32 AND NOT CMAKE_BUILD_TYPE STREQUAL "Debug")
    set_property(TARGET MusicPlayer PROPERTY WIN32_EXECUTABLE TRUE)
endif()
