# Отчёт по реализации Liquid Glass в Pulse (по анализу BitChord)

## 1. Устройство стекла в BitChord (этап анализа)

В проекте BitChord (Kotlin + Jetpack Compose) используется **две взаимодополняющие подсистемы** прозрачного стекла:

1. **`Haze` (`dev.chrisbanes.haze`) + обёртка `OptimizedHaze.kt`**:
   - Глобальный понижающий масштаб захвата: `inputScale = HazeInputScale.Fixed(0.33f)`.
   - Применяется в:
     - `MiniPlayer.kt:344–402` (`HazeMaterials.thin(surface)`);
     - `FloatingBottomBar.kt:153–234` (запасной режим `HazeMaterials.regular(surface)`);
     - `TopFadeBlur.kt:87–215` (`HazeMaterials.ultraThin(pageColor)` / `regular`, `FADE_RUN = 32.dp`, `PEAK = 0.75f`, `SCRIM_PEAK = 0.42f`);
     - `NowPlayingScreen.kt:2176, 2259–2288` (`blurRadius = 48.dp`, `noiseFactor = 0f`, `inputScale = 0.18f` поверх Canvas);
     - `HeldContextMenu.kt:138–149` и диалогах (`LyricsOffsetSheet.kt:128–130`, `AccountAlerts.kt:837`, `AppLanguageDialog.kt:126`, `AudioPopupCard.kt:90`, `LyricsSourcesDialog.kt:117`, `TranslationLanguageDialog.kt:125`, `UpdateAvailableDialog.kt:121`).

2. **Собственный движок `Liquid Glass` на базе `Kyant0/backdrop`**:
   - Файлы: `LiquidGlass.kt:1–264`, `GlassNavBar.kt:85–180`, `FloatingTabBar.kt`, `GlassSelectionPill.kt:1–160`, `backdrop/effects/ColorFilter.kt`, `backdrop/effects/Lens.kt`, `backdrop/internal/Shaders.kt`, `backdrop/highlight/HighlightStyle.kt`, `backdrop/highlight/Highlight.kt`, `backdrop/shadow/Shadow.kt`, `MainActivity.kt:393–404`.
   - **Непрозрачное дно захвата (`MainActivity.kt:393–404`)**: перед отрисовкой контента `LayerBackdrop` рисует сплошной `drawRect(windowBackground)` — захваченный фон никогда не бывает полупрозрачным (иначе при смешении в FBO возникают тёмные провалы).
   - **Слои и константы (`LiquidGlass.kt`)**:
     - Saturation / Vibrancy: `VIBRANCY = 1f` (`saturation = 1.5f` в `ColorFilter`).
     - Blur: `BLUR_RADIUS_DP = 8f` (основной liquid glass) и до `48.dp` на полноэкранном backdrop.
     - Преломление и хроматическая дисперсия (`Shaders.kt:30–167`, `RoundedRectRefractionWithDispersionShaderString`): SDF скруглённого прямоугольника (`sd`), нелинейная функция линзы `circleMap(1 - (-sd)/refractionHeight) * refractionAmount`, смещение вдоль `normalize(gradSdRoundedRect + depthEffect * normalize(centered))`, разделение RGB-каналов на углах (`dispersion`).
     - Параметры линзы (`LiquidGlass.kt`): `LENS_HEIGHT = 0.5f`, `LENS_AMOUNT = 0.5f`, `LENS_MAX_DP = 48f`, `GLASS_RESOLUTION_SCALE = 0.33f`.
     - Заливка (`tint`): в тёмной теме поверх тёмного фона используется светлый tint `DARK_BAR_OPACITY = 0.09f` (белый/подсвеченный тон, чтобы панель не превращалась в «чёрную дыру»); в светлой теме — молочный белый `SURFACE_OPACITY = 0.4f`. Активная капсула индикатора: `DARK_INDICATOR_OPACITY = 0.14f` (тёмная тема) / `White @ 0.50f` (светлая тема).
     - Обводка и направленный блик (`Shaders.kt:170–213`, `DefaultHighlightShaderString`, `LiquidGlass.kt`): толщина `0.5.dp`, угол света `45°`, `falloff = 1.0`, `pow(abs(dot(grad, normal)), falloff)` — верхний-левый и нижний-правый края светлее, базовая кромка `White @ 0.10f`, акцентный блик до `White @ 0.50f`.
     - Тень (`Shadow.kt:24–27`): `radius = 24.dp`, `offset = (0, 4.dp)`, `Black @ 0.10f`.
     - Пружинная деформация индикатора при переключении вкладок (`FloatingBottomBar.kt`): `GlassSpring(damping = 0.72, stiffness = 320)`, `STRETCH = 0.16f`, `SQUASH = 0.5f`.

---

## 2. Таблица соответствия «BitChord → Qt 6 / QML»

| Приём в BitChord | Реализация в Pulse (Qt 6 / QML / GLSL) |
|---|---|
| `LayerBackdrop` + `drawRect(windowBackground)` | `AmbientBackdrop.qml` с непрозрачным нижним `Rectangle { color: Theme.background; z: -3 }` + `Theme.pageBackdropItem` |
| `inputScale = 0.33f` (`OptimizedHaze` / `GLASS_RESOLUTION_SCALE`) | `ShaderEffectSource.textureSize = Qt.size(w * Theme.glassResolutionScale, h * Theme.glassResolutionScale)` |
| `vibrancy(1.5f)` + Gaussian blur (`Haze` / `RenderEffect`) | `MultiEffect` с `blurEnabled: true`, `blurMax: Theme.glassBlur`, `blur: Theme.glassBlurAmount`, `saturation: Theme.glassSaturation`, `brightness: Theme.glassBrightness` |
| AGSL `RoundedRectRefractionWithDispersionShaderString` | Собственный GLSL `#version 440` шейдер [liquid_glass.frag](file:///C:/dev/player/shaders/liquid_glass.frag), скомпилированный через `qt6_add_shaders` (`Qt6::ShaderTools`) в `.qsb`, подключённый в `ShaderEffect` (`refraction: true/false` с fallback на `MultiEffect` + маску) |
| AGSL `DefaultHighlightShaderString` (45° rim) + 0.5dp border | Расчёт SDF-градиента и `pow(abs(dot(grad, lightDir)), 1.0)` в фрагментном шейдере + `Theme.glassEdge` / `Theme.glassHighlight` |
| `DARK_BAR_OPACITY = 0.09f` / `SURFACE_OPACITY = 0.40f` + динамический акцент | `Theme.glassTint`, `Theme.glassCapsuleFill`, `Theme.glassCapsuleBorder` с подмешиванием `Theme.primary` из существующего `PaletteExtractor` |
| `Shadow(24.dp, y=4.dp, Black@0.10)` | `MultiEffect` / тень в [GlassPanel.qml](file:///C:/dev/player/qml/components/GlassPanel.qml) с токенами `Theme.glassShadowBlur`, `Theme.glassShadowOffsetY`, `Theme.glassShadowOpacity`, `Theme.glassShadowColor` |
| `FloatingBottomBar` capsule stretch/squash при переходе | Пружинное растяжение (`glassTabStretch: 0.16`, `glassTabSquash: 0.50`) в [GlassTabBar.qml](file:///C:/dev/player/qml/components/GlassTabBar.qml) |

---

## 3. Архитектура и централизация параметров в Pulse

- **Единый компонент стекла**: вся логика локализована в [GlassPanel.qml](file:///C:/dev/player/qml/components/GlassPanel.qml); [GlassSurface.qml](file:///C:/dev/player/qml/components/GlassSurface.qml) является тонкой обёрткой над `GlassPanel` без дублирующей реализации.
- **Пайплайн рендера в `GlassPanel.qml`**:
  1. `ShaderEffectSource` захватывает `backdrop` в пониженном разрешении `0.33x` с защитой от рекурсии (`isAncestorOf`), управлением `live` и реактивным клампингом `sourceRect` по геометрии предков (предотвращает почернение панели при уменьшении окна).
  2. `ShaderEffect` ([glass_shadow.frag](file:///C:/dev/player/shaders/glass_shadow.frag)) рисует внешнюю SDF-тень только за пределами контура (`sd > -1.0`), не оставляя белой/чёрной подложки под полупрозрачным стеклом (и устраняя артефакты при динамическом изменении ширины `Toast`).
  3. `MultiEffect` выполняет размытие и повышение насыщенности (`vibrancy`).
  4. Промежуточный `ShaderEffectSource` (`blurredSnapshot`) передаётся в `ShaderEffect` со скомпилированным `.qsb`-шейдером [liquid_glass.frag](file:///C:/dev/player/shaders/liquid_glass.frag) (при `refraction: false` используется запасной вариант без шейдера преломления).
- **Токены в [Theme.qml](file:///C:/dev/player/qml/Theme.qml)**:
  - `glassResolutionScale` (`0.33`)
  - `glassBlur` (`36`), `glassBlurAmount` (`0.85`), `glassSaturation` (`0.50`), `glassBrightness` (`0.0`)
  - `glassRefraction` (`true`), `glassRefractionHeight` (`16.0`), `glassRefractionAmount` (`14.0`), `glassChromaticAberration` (`0.75`), `glassHighlightStrength` (`1.0`)
  - `glassShadowBlur` (`0.75`), `glassShadowOffsetY` (`3.0`), `glassShadowOpacity` (`0.14` dark / `0.08` light), `glassShadowColor`
  - `glassTint`, `glassEdge`, `glassHighlight`, `glassCapsuleFill`, `glassCapsuleBorder`, `glassButtonTint`, `glassButtonHover`, `glassButtonPressed`, `glassCardFill`, `glassCardHover`, `glassCardPressed`, `glassCardBorder`, `glassCardBevel`, `glassTextPrimary`, `glassTextMuted`, `glassFallbackTint`
  - `glassTabStretch` (`0.16`), `glassTabSquash` (`0.50`)
  - `pageBackdropItem` реактивно переключается в [Main.qml](file:///C:/dev/player/qml/Main.qml) между `pageContent`, `nowPlayingOverlay` и `pulseWrappedOverlay`, чтобы всплывающие диалоги (например, `Аудиовыход`) и `Toast` размывали текущий видимый экран.
- **Охват интерфейса**: единый стиль применён к мини-плееру ([BottomPlayerBar.qml](file:///C:/dev/player/qml/components/BottomPlayerBar.qml)), нижнему таб-бару и панели вкладок экрана «Сейчас играет» ([GlassTabBar.qml](file:///C:/dev/player/qml/components/GlassTabBar.qml)), скользящим фильтрам треков и категориям настроек ([GlassFilterBar.qml](file:///C:/dev/player/qml/components/GlassFilterBar.qml)), панели «Очередь» ([QueueDrawer.qml](file:///C:/dev/player/qml/QueueDrawer.qml)), карточке итогов ([PulseWrappedOverlay.qml](file:///C:/dev/player/qml/components/PulseWrappedOverlay.qml)), кнопкам, чипам и карточкам ([ExpressiveButton.qml](file:///C:/dev/player/qml/components/ExpressiveButton.qml), [IconButton.qml](file:///C:/dev/player/qml/components/IconButton.qml), [Chip.qml](file:///C:/dev/player/qml/components/Chip.qml), [Card.qml](file:///C:/dev/player/qml/components/Card.qml), [ArtistCard.qml](file:///C:/dev/player/qml/components/ArtistCard.qml), [FormatChip.qml](file:///C:/dev/player/qml/components/FormatChip.qml)), выбору аудиовыхода ([AudioOutputPicker.qml](file:///C:/dev/player/qml/components/AudioOutputPicker.qml)), уведомлениям ([Toast.qml](file:///C:/dev/player/qml/components/Toast.qml)), меню и диалогам ([ExpressiveMenu.qml](file:///C:/dev/player/qml/components/ExpressiveMenu.qml), [Main.qml](file:///C:/dev/player/qml/Main.qml), [NowPlayingView.qml](file:///C:/dev/player/qml/components/NowPlayingView.qml)).

---

## 4. Что не удалось воспроизвести 1:1 и почему

1. **Однопроходный `RenderEffect` + AGSL в Android `RenderNode`**: в Qt 6 нет прямого встроенного однопроходного `RenderNode` с произвольным AGSL-графом эффектов, поэтому использована двухэтапная связка `ShaderEffectSource (0.33x) → MultiEffect → ShaderEffect (.qsb)`. Визуальный и производительный эффект сохранён.
2. **Динамический видеофон Spotify Canvas с `inputScale = 0.18f` (`NowPlayingScreen`)**: в Pulse экран «Сейчас играет» использует анимированную/размытую обложку альбома и статический фон без воспроизведения потокового MP4-Canvas.
3. **Нативное размытие системных контекстных окон за пределами окна Qt**: `ExpressiveMenu` и диалоги применяют стекло внутри окна приложения (`Overlay`), не размывая окна ОС позади главного окна.

---

## 5. Результаты замера производительности и проверки

Замеры сняты с реального запуска `Pulse.exe` с `QSG_RENDER_TIMING=1` (`syncAndRender: frame rendered in Nms`) на коллекции из 2206 треков:

- **Базовый прогон (до финальной настройки непрозрачного дна `AmbientBackdrop`, 926 кадров)**:
  - Среднее время кадра: `1.03 мс`, максимум на первом кадре инициализации шейдера/буфера: `149 мс`.
- **Итоговая сборка — тёмная тема (навигация по вкладкам + прокрутка списка из 2206 треков, 2357 кадров)**:
  - Минимум: `0 мс`, **среднее: `0.93 мс`**, 95-й перцентиль: `1 мс`, максимум: `23 мс`.
- **Итоговая сборка — срез активной прокрутки вкладки «Треки» (805 кадров)**:
  - Минимум: `0 мс`, **среднее: `1.00 мс`**, 95-й перцентиль: `1 мс`, максимум: `18 мс` (лишь 1 кадр > 16 мс — стабильные 60+ FPS без рывков).
- **Итоговая сборка — светлая тема (Настройки + «Сейчас играет», 409 кадров)**:
  - Минимум: `2 мс`, **среднее: `3.04 мс`**, 95-й перцентиль: `4 мс`, максимум: `7 мс`.
- **Предупреждения QML/шейдеров в рантайме**: `0` (`RUNTIME_QML_SHADER_WARNS=0`), сборка `.frag → .qsb` через `qt6_add_shaders` выполнена без предупреждений.
