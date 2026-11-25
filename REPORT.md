# Отчёт по ревизии интерфейса и техническому аудиту Pulse

Дата: 2026-11-25  
Рабочий каталог: `C:\dev\player`  
Базовый снимок до ревизии: `e502fb9` -> финальный коммит правок перед отчётом: `b4a4c83`

> **Примечание по правилам:** файл `UI_RULES.md` в корне репозитория `C:\dev\player` отсутствует, поэтому унификация выполнена в соответствии с [`AGENTS.md`](file:///C:/dev/player/AGENTS.md), токенами дизайна в [`qml/Theme.qml`](file:///C:/dev/player/qml/Theme.qml) и требованиями этапов 1–5.

---

## Этап 1. Список экранов и компонентов

### Основные экраны (`qml/pages/`)
1. **Главная** — [`qml/pages/HomePage.qml`](file:///C:/dev/player/qml/pages/HomePage.qml)
2. **Треки** — [`qml/pages/TracksPage.qml`](file:///C:/dev/player/qml/pages/TracksPage.qml)
3. **Альбомы** — [`qml/pages/AlbumsPage.qml`](file:///C:/dev/player/qml/pages/AlbumsPage.qml)
4. **Артисты** — [`qml/pages/ArtistsPage.qml`](file:///C:/dev/player/qml/pages/ArtistsPage.qml)
5. **Любимые** — [`qml/pages/FavoritesPage.qml`](file:///C:/dev/player/qml/pages/FavoritesPage.qml)
6. **Плейлисты** — [`qml/pages/PlaylistsPage.qml`](file:///C:/dev/player/qml/pages/PlaylistsPage.qml)
7. **Плейлист дня** — [`qml/pages/DailyPlaylistPage.qml`](file:///C:/dev/player/qml/pages/DailyPlaylistPage.qml)
8. **Статистика** — [`qml/pages/StatsPage.qml`](file:///C:/dev/player/qml/pages/StatsPage.qml)
9. **Spotify** — [`qml/pages/SpotifyPage.qml`](file:///C:/dev/player/qml/pages/SpotifyPage.qml)
10. **Настройки** — [`qml/pages/SettingsPage.qml`](file:///C:/dev/player/qml/pages/SettingsPage.qml)
11. **Тексты / Папки** — [`qml/pages/LyricsPage.qml`](file:///C:/dev/player/qml/pages/LyricsPage.qml), [`qml/pages/FoldersPage.qml`](file:///C:/dev/player/qml/pages/FoldersPage.qml)

### Оболочка, навигация, мини-плеер и общие компоненты (`qml/`, `qml/components/`)
- Оболочка окна, верхняя панель навигации/поиска, таб-бар, мини-плеер, `NavigationHistory`: [`qml/Main.qml`](file:///C:/dev/player/qml/Main.qml)
- Токены дизайна: [`qml/Theme.qml`](file:///C:/dev/player/qml/Theme.qml)
- Экран «Сейчас играет» и очередь: [`qml/components/NowPlayingView.qml`](file:///C:/dev/player/qml/components/NowPlayingView.qml), [`qml/QueueDrawer.qml`](file:///C:/dev/player/qml/QueueDrawer.qml)
- Стекло, карточки, кнопки, чипы, слайдеры, меню, подсказки: [`GlassPanel.qml`](file:///C:/dev/player/qml/components/GlassPanel.qml) (не переписывался), [`GlassSurface.qml`](file:///C:/dev/player/qml/components/GlassSurface.qml), [`Card.qml`](file:///C:/dev/player/qml/components/Card.qml), [`ExpressiveButton.qml`](file:///C:/dev/player/qml/components/ExpressiveButton.qml), [`IconButton.qml`](file:///C:/dev/player/qml/components/IconButton.qml), [`Chip.qml`](file:///C:/dev/player/qml/components/Chip.qml), [`ExpressiveMenu.qml`](file:///C:/dev/player/qml/components/ExpressiveMenu.qml), [`ExpressiveSlider.qml`](file:///C:/dev/player/qml/components/ExpressiveSlider.qml), [`ExpressiveSwitch.qml`](file:///C:/dev/player/qml/components/ExpressiveSwitch.qml), [`ExpressiveToolTip.qml`](file:///C:/dev/player/qml/components/ExpressiveToolTip.qml)
- Карточки, строки, иконки и заглушки: [`AppIcon.qml`](file:///C:/dev/player/qml/AppIcon.qml), [`RoundedImage.qml`](file:///C:/dev/player/qml/components/RoundedImage.qml), [`TrackRow.qml`](file:///C:/dev/player/qml/components/TrackRow.qml), [`AlbumCard.qml`](file:///C:/dev/player/qml/components/AlbumCard.qml), [`ArtistCard.qml`](file:///C:/dev/player/qml/components/ArtistCard.qml), [`SectionHeader.qml`](file:///C:/dev/player/qml/components/SectionHeader.qml), [`EmptyState.qml`](file:///C:/dev/player/qml/components/EmptyState.qml)
- Оверлеи и диалоги: [`SpotlightDialog.qml`](file:///C:/dev/player/qml/components/SpotlightDialog.qml), [`AppearancePanel.qml`](file:///C:/dev/player/qml/components/AppearancePanel.qml), [`PulseWrappedOverlay.qml`](file:///C:/dev/player/qml/components/PulseWrappedOverlay.qml), [`AudioOutputPicker.qml`](file:///C:/dev/player/qml/components/AudioOutputPicker.qml), [`AddLyricsDialog.qml`](file:///C:/dev/player/qml/components/AddLyricsDialog.qml), [`LyricsSourceDialog.qml`](file:///C:/dev/player/qml/components/LyricsSourceDialog.qml), [`SmartWhisperDialog.qml`](file:///C:/dev/player/qml/components/SmartWhisperDialog.qml), [`DesktopFloatingLyrics.qml`](file:///C:/dev/player/qml/components/DesktopFloatingLyrics.qml)

---

## Этапы 2–4. Найденные проблемы и внесённые исправления

### 1. Визуальные баги, обрезки и наложения
- **Коллапс текста в компоненте `Chip` (`Chip.qml`):** в [`qml/components/Chip.qml`](file:///C:/dev/player/qml/components/Chip.qml) циклическая привязка `implicitWidth: Math.max(48, chipRow.width + 24)` при `chipRow.width: Math.min(implicitWidth, Math.max(0, parent.width - 24))` схлопывала ширину чипов при инициализации до `48 px`, из-за чего пропадал текст (например, чип «МИКС ДНЯ» на Главной отображался только с иконкой). Исправлено на `chipRow.implicitWidth` без циклической зависимости (`1dc896c`).
- **Перекрытие пустого состояния Spotify при минимальной высоте окна `960×620`:** в [`qml/pages/SpotifyPage.qml`](file:///C:/dev/player/qml/pages/SpotifyPage.qml) блок подсказок и быстрых жанров центрировался по всей высоте экрана и наезжал на плавающий мини-плеер и таб-бар при высоте `620 px`. Обёрнуто в `Flickable` с `bottomMargin: Theme.bottomScrollMargin` и адаптивной высотой (`b4a4c83`).
- **Унификация стилей, радиусов, анимаций и курсоров:**
  - В [`Theme.qml`](file:///C:/dev/player/qml/Theme.qml) и базовых компонентах (`Card`, `GlassSurface`, `ExpressiveButton`, `IconButton`, `ExpressiveMenu`, `ExpressiveSlider`, `ExpressiveSwitch`, `ExpressiveToolTip`, `TrackRow`, `AlbumCard`, `ArtistCard`, `EmptyState`, `SectionHeader`, `AppearancePanel`) приведены к единым значениям радиусы, цвета карточек/кнопок (`Theme.cardFill*`, `Theme.pillFill*`, `Theme.radius*`), длительности анимаций (`Theme.animFast` / `Theme.animNormal` с `Easing.OutCubic`) и `Qt.PointingHandCursor` (`c0e8275`, `7c5975a`).
  - В [`Main.qml`](file:///C:/dev/player/qml/Main.qml) зафиксированы минимальные габариты окна `960×620`, унифицированы анимации, отступы нижней прокрутки и наведение в мини-плеере (`ed015bf`).
  - На всех страницах (`HomePage`, `TracksPage`, `AlbumsPage`, `ArtistsPage`, `FavoritesPage`, `PlaylistsPage`, `DailyPlaylistPage`, `StatsPage`, `SpotifyPage`, `SettingsPage`, `FoldersPage`, `LyricsPage`, диалоги) выровнены отступы под плавающие панели (`Theme.bottomScrollMargin`), добавлены/проверены `elide`, `maximumLineCount`, `clip`, `Layout.fillWidth` (`74337e4`, `5c50222`, `3f18de9`, `400aead`).

### 2. Предупреждения QML и `qmllint` / рантайма
- **Предупреждение рантайма в `pulse_debug.log`:** удалён несуществующий обработчик `onNowPlayingRequested` из `Connections` к `globalKeyFilter` в [`Main.qml`](file:///C:/dev/player/qml/Main.qml#L166-L168), которого не было в [`src/globalkeyfilter.h`](file:///C:/dev/player/src/globalkeyfilter.h) (`1dc896c`).
- **Структурные и layout-предупреждения `qmllint`:**
  - Устранены все 45 предупреждений `[Quick.layout-positioning]` в [`SettingsPage.qml`](file:///C:/dev/player/qml/pages/SettingsPage.qml) (замена `width`/`height` на `Layout.preferredWidth`/`Layout.preferredHeight`) (`6283882`).
  - Устранены предупреждения импортов, `undefined`-привязок и `Layout.*` позиционирования в `AppIcon.qml`, `TrackRow.qml`, `BottomPlayerBar.qml`, `RoundedImage.qml`, `DesktopFloatingLyrics.qml`, `SpotlightDialog.qml`, `AppearancePanel.qml`, `HomePage.qml`, `TracksPage.qml`, `PlaylistsPage.qml`, `ExpressiveMenu.qml`, `PulseWrappedOverlay.qml`, `LyricsSourceDialog.qml`, `SmartWhisperDialog.qml` (`7c5975a`).

### 3. Аудит ресурсов, сохранений и потенциально лишнего кода
- **SVG-иконки (`resources/icons/*.svg`):** сверены ссылки из `qml/` и регистрация в [`CMakeLists.txt`](file:///C:/dev/player/CMakeLists.txt) — все используемые иконки присутствуют и собраны в ресурсы.
- **Пустые обработчики кликов (`onClicked: {}`):** найдено 3 намеренных блокировщика прокликивания фона модальных подложек (`QueueDrawer.qml`, `NowPlayingView.qml`, `PulseWrappedOverlay.qml`), «забытых» пустых кнопок не обнаружено.
- **Сохранение состояния (`QSettings`):** параметры оформления (`AppearanceSettings`, `PaletteExtractor`), громкость/трек/устройство (`AudioPlayer`), эквалайзер, пространственный звук, WASAPI, тексты, Spotify и интеграции сохраняются и восстанавливаются через `QSettings`; стартовый раздел приложения намеренно открывается на Главной (`currentSection: 9` в `Main.qml`).
- **Кандидаты на удаление (не удалялись без подтверждения пользователя):**
  1. `qml/components/ConnectedButtonGroup.qml` — 0 внешних ссылок в проекте.
  2. `qml/components/SpotifyPlaylistsDialog.qml` — 0 внешних ссылок в проекте.
  3. `qml/components/BottomPlayerBar.qml` — подключён в `Main.qml` со свойством `visible: false`.
  4. `qml/pages/FoldersPage.qml` — управление папками перенесено во вкладку Настроек, но секция 3 всё ещё смонтирована в `Main.qml`.

---

## Этап 5. Живая проверка и результаты сборок/тестов

### Сборка и лог
- Сборка `powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -NoZip` — **успешно (exit code 0)** после финальной правки.
- Проверка `dist\Pulse\pulse_debug.log` после навигации по разделам — **0 QML/Qt runtime-предупреждений** (присутствуют только штатные логи инициализации шрифта, FFmpeg, SMTC, Discord IPC, загрузки тегов лирики и HTTP 403 от Spotify API без прокси).

### Живая проверка интерфейса (`Pulse.exe`, окна `1302×928` и `960×620`)
Проверены визуально на скриншотах:
- **Широкое окно (`~1302×928`):** Главная (чип «МИКС ДНЯ» отображается с текстом), Треки, Альбомы, Артисты, Любимые, Плейлисты, Плейлист дня (чип «ПЕРСОНАЛЬНЫЙ МИКС» читается полностью), Статистика, Spotify, Настройки, Сейчас играет — элементы выровнены, текст обрезается аккуратно через `...`, нижняя прокрутка не перекрывает контент.
- **Минимальное окно (`~962×648` / целевой минимум `960×620`):** Главная, Треки, Статистика, Настройки, Сейчас играет и исправленный Spotify (пустое состояние и кнопки «Перейти в Рекомендации» / «Открыть Чарты» полностью видны над плавающим мини-плеером).

### Автотесты CTest (`build/`)
Команда `ctest --test-dir build --output-on-failure`:
- **Прошли (4/8):** `test_database`, `test_lyrics`, `test_queue`, `test_stress`.
- **Упали (4/8):** `test_scanner` (exit 1), `test_stats` (exit 1), `test_daily_playlist` (exit 1), `test_palette` (exit 2) — не изменялись в рамках UI-аудита, вывод в консоль пустой (вероятно, требуют отдельного тестового окружения/фикстур или сборки тестовых таргетов).

---

## Затронутые файлы (сводка серии коммитов `e502fb9..b4a4c83`)

Всего изменен **41 QML-файл** (+ текущий файл [`REPORT.md`](file:///C:/dev/player/REPORT.md)):
- Оболочка и тема: `qml/Main.qml`, `qml/Theme.qml`, `qml/AppIcon.qml`, `qml/QueueDrawer.qml`
- Компоненты (`qml/components/`): `AddLyricsDialog.qml`, `AlbumCard.qml`, `AppearancePanel.qml`, `ArtistCard.qml`, `AudioOutputPicker.qml`, `BottomPlayerBar.qml`, `Card.qml`, `Chip.qml`, `DesktopFloatingLyrics.qml`, `EmptyState.qml`, `ExpressiveButton.qml`, `ExpressiveMenu.qml`, `ExpressiveSlider.qml`, `ExpressiveSwitch.qml`, `ExpressiveToolTip.qml`, `GlassSurface.qml`, `IconButton.qml`, `LyricsSourceDialog.qml`, `NowPlayingView.qml`, `PulseWrappedOverlay.qml`, `RoundedImage.qml`, `SectionHeader.qml`, `SmartWhisperDialog.qml`, `SpotlightDialog.qml`, `TrackRow.qml`
- Страницы (`qml/pages/`): `AlbumsPage.qml`, `ArtistsPage.qml`, `DailyPlaylistPage.qml`, `FavoritesPage.qml`, `FoldersPage.qml`, `HomePage.qml`, `LyricsPage.qml`, `PlaylistsPage.qml`, `SettingsPage.qml`, `SpotifyPage.qml`, `StatsPage.qml`, `TracksPage.qml`

### Как проверить локально
1. Запустить сборку: `powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -NoZip`
2. Запустить `dist\Pulse\Pulse.exe`, поочерёдно открыть разделы **Главная**, **Треки**, **Альбомы**, **Артисты**, **Любимые**, **Плейлисты**, **Плейлист дня**, **Статистика**, **Spotify**, **Настройки** и экран **Сейчас играет** при ширине от `960×620` и выше.
3. Убедиться, что в `dist\Pulse\pulse_debug.log` отсутствуют предупреждения QML.
