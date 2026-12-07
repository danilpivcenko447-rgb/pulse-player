# Pulse — Desktop Music Player (Windows x64)

Десктопный музыкальный плеер для Windows 10/11 на **C++17 + Qt 6 (QML)** с интерфейсом в стиле **Liquid Glass**, динамическими акцентами из обложки текущего альбома и продвинутым аудиотрактом.

## Основные возможности
- **Локальная медиатека:** быстрое инкрементальное сканирование папок (SQLite), альбомы, исполнители, «Плейлист дня», статистика и «Pulse Wrapped».
- **Качество звука:** 10-полосный параметрический эквалайзер (`BiquadFilter`), полифазный ресемплер (`AudioResampler`), поддержка **DSD** (`DsdDecoder`), ReplayGain, пропуск тишины, кроссфейд и вывод через **WASAPI Shared**.
- **Караоке и тексты песен:** пословная подсветка караоке, локальные `.lrc` и теги (`TagLib`), 6 онлайн-источников (`LRC.cx`, `NetEase Music`, `QQMusic`, `KuGou`, `LRCLIB`, `Lyrics.ovh`), перевод на русский и оффлайн-генерация через `whisper.cpp`.
- **Интеграция с Windows:** SMTC (медиаклавиши и системный оверлей), глобальные горячие клавиши на любой раскладке, системный трей, компактный мини-плеер (`Ctrl+M`).
- **Spotify:** просмотр плейлистов, «Любимые треки», онлайн-стриминг и загрузка.

## Стек и сборка
- **C++17**, **Qt 6** (`Quick`, `QuickControls2`, `Multimedia`, `SpatialAudio`, `Sql`, `Network`, `ShaderTools`)
- **CMake ≥ 3.16**, **Ninja**, **MinGW 64-bit**
- **TagLib v2.0.2** (`FetchContent`, статическая линковка)
- **whisper.cpp** (`3rdparty/whisper.cpp`)

```powershell
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build --parallel 8
ctest --test-dir build --output-on-failure
```

Сборка портативной папки `dist/Pulse` и установщика `dist/Pulse-Setup.exe`:
```powershell
powershell -ExecutionPolicy Bypass -File .\deploy.ps1
```
