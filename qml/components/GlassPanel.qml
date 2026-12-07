// GlassPanel.qml — единый компонент «Жидкого стекла» (Liquid Glass) в стиле BitChord / iOS 26.
// Пайплайн: ShaderEffectSource (scale 0.33x) -> MultiEffect (blur + vibrancy) -> GLSL ShaderEffect (преломление, дисперсия, SDF-блик под 45°) или запасной вариант без шейдера.
import QtQuick
import QtQuick.Effects
import MusicPlayer

Item {
    id: root

    // Что размываем: по умолчанию страница целиком; для вложенных карточек автоматически берётся фон Theme.backdropItem.
    property Item backdrop: Theme.pageBackdropItem ? Theme.pageBackdropItem : Theme.backdropItem

    property real cornerRadius: height / 2
    property real blurAmount: Theme.glassBlurAmount
    property int blurMax: Theme.glassBlur
    property real saturationBoost: Theme.glassSaturation
    property real brightnessBoost: Theme.glassBrightness
    property color tint: Theme.glassTint
    property color edgeColor: Theme.glassEdge
    property color highlightColor: Theme.glassHighlight
    property color fallbackTint: Theme.glassFallbackTint

    // Опциональное преломление краёв и хроматическая аберрация через скомпилированный GLSL-шейдер (.frag -> .qsb)
    property bool refraction: Theme.glassRefraction
    property real refractionHeight: Theme.glassRefractionHeight
    property real refractionAmount: Theme.glassRefractionAmount
    property real chromaticAberration: Theme.glassChromaticAberration
    property real highlightStrength: Theme.glassHighlightStrength
    property real resolutionScale: Theme.glassResolutionScale

    property bool glassEnabled: Theme.liquidGlass
    property bool elevationShadow: true
    property bool live: true

    default property alias content: contentItem.data

    function isAncestorOf(candidate, target) {
        var cur = target;
        while (cur) {
            if (cur === candidate) return true;
            cur = cur.parent;
        }
        return false;
    }

    // Исключаем рекурсивный захват и захват из другого Window (например всплывающих Popup/Toast),
    // иначе ShaderEffectSource выдаёт предупреждение и не рисует фон
    readonly property Item effectiveBackdrop: {
        if (!root.glassEnabled) return null;
        var candidate = null;
        if (root.backdrop && root.backdrop !== root && !root.isAncestorOf(root.backdrop, root)) {
            candidate = root.backdrop;
        } else if (Theme.backdropItem && Theme.backdropItem !== root && !root.isAncestorOf(Theme.backdropItem, root)) {
            candidate = Theme.backdropItem;
        }
        if (!candidate || !root.Window.window || !candidate.Window.window || root.Window.window !== candidate.Window.window) {
            return null;
        }
        return candidate;
    }

    readonly property bool useCapture: root.glassEnabled && root.visible && root.width > 0 && root.height > 0 && root.effectiveBackdrop !== null
    readonly property bool useRefractionShader: root.useCapture && root.refraction

    // Прямоугольник захвата с явным пересчётом через syncSourceRect() + polishSyncTimer:
    // надёжно отслеживает отложенное C++-позиционирование Qt Quick Popup/Dialog (QQuickPopupPositioner),
    // анимации scale (enter/exit) и сдвиг родительских контейнеров при ресайзе окна.
    property rect resolvedSourceRect: Qt.rect(0, 0, 1, 1)
    property rect paddedSourceRect: Qt.rect(0, 0, 1, 1)
    property real blurPadLeft: 0
    property real blurPadTop: 0
    property real blurPadRight: 0
    property real blurPadBottom: 0

    function syncSourceRect() {
        if (!root.useCapture || !root.effectiveBackdrop) {
            return;
        }
        const bw = root.effectiveBackdrop.width;
        const bh = root.effectiveBackdrop.height;
        if (bw <= 1 || bh <= 1) {
            return;
        }
        const tl = root.mapToItem(root.effectiveBackdrop, 0, 0);
        const br = root.mapToItem(root.effectiveBackdrop, root.width, root.height);
        const rawW = Math.max(1, br.x - tl.x);
        const rawH = Math.max(1, br.y - tl.y);
        const sx = Math.max(0, Math.min(bw - 1, tl.x));
        const sy = Math.max(0, Math.min(bh - 1, tl.y));
        const sw = Math.max(1, Math.min(bw - sx, rawW - Math.max(0, -tl.x)));
        const sh = Math.max(1, Math.min(bh - sy, rawH - Math.max(0, -tl.y)));
        const nextRect = Qt.rect(sx, sy, sw, sh);

        // Захватываем небольшой запас фона вокруг панели, чтобы MultiEffect не размывал пустую границу в чёрную кайму
        const wantPad = root.useRefractionShader ? 18 : 0;
        const pL = Math.min(wantPad, sx);
        const pT = Math.min(wantPad, sy);
        const pR = Math.min(wantPad, Math.max(0, bw - (sx + sw)));
        const pB = Math.min(wantPad, Math.max(0, bh - (sy + sh)));
        const nextPadded = Qt.rect(sx - pL, sy - pT, sw + pL + pR, sh + pT + pB);

        if (Math.abs(resolvedSourceRect.x - nextRect.x) > 0.25
                || Math.abs(resolvedSourceRect.y - nextRect.y) > 0.25
                || Math.abs(resolvedSourceRect.width - nextRect.width) > 0.25
                || Math.abs(resolvedSourceRect.height - nextRect.height) > 0.25
                || Math.abs(blurPadLeft - pL) > 0.25
                || Math.abs(blurPadTop - pT) > 0.25
                || Math.abs(blurPadRight - pR) > 0.25
                || Math.abs(blurPadBottom - pB) > 0.25) {
            blurPadLeft = pL;
            blurPadTop = pT;
            blurPadRight = pR;
            blurPadBottom = pB;
            resolvedSourceRect = nextRect;
            paddedSourceRect = nextPadded;
            snapshot.scheduleUpdate();
            if (root.useRefractionShader) {
                blurredSnapshot.scheduleUpdate();
            }
        }
    }

    function kickPolishSync() {
        syncSourceRect();
        if (root.useCapture) {
            snapshot.scheduleUpdate();
            if (root.useRefractionShader) {
                blurredSnapshot.scheduleUpdate();
            }
        }
        Qt.callLater(syncSourceRect);
        polishSyncTimer.remaining = 20;
        if (!polishSyncTimer.running) {
            polishSyncTimer.restart();
        }
    }

    Timer {
        id: polishSyncTimer
        interval: 16
        repeat: true
        property int remaining: 0
        onTriggered: {
            root.syncSourceRect();
            if (root.useCapture && !root.live) {
                snapshot.scheduleUpdate();
                if (root.useRefractionShader) {
                    blurredSnapshot.scheduleUpdate();
                }
            }
            if (--remaining <= 0) {
                stop();
            }
        }
    }

    onXChanged: syncSourceRect()
    onYChanged: syncSourceRect()
    onWidthChanged: kickPolishSync()
    onHeightChanged: kickPolishSync()
    onVisibleChanged: if (visible) kickPolishSync()
    onUseCaptureChanged: if (useCapture) kickPolishSync()
    onEffectiveBackdropChanged: kickPolishSync()
    Component.onCompleted: kickPolishSync()

    Connections {
        target: root.parent
        ignoreUnknownSignals: true
        function onXChanged() { root.syncSourceRect(); }
        function onYChanged() { root.syncSourceRect(); }
        function onWidthChanged() { root.syncSourceRect(); }
        function onHeightChanged() { root.syncSourceRect(); }
        function onScaleChanged() { root.syncSourceRect(); }
    }

    Connections {
        target: root.parent ? root.parent.parent : null
        ignoreUnknownSignals: true
        function onXChanged() { root.syncSourceRect(); }
        function onYChanged() { root.syncSourceRect(); }
        function onWidthChanged() { root.syncSourceRect(); }
        function onHeightChanged() { root.syncSourceRect(); }
        function onScaleChanged() { root.syncSourceRect(); }
        function onVisibleChanged() { root.kickPolishSync(); }
    }

    Connections {
        target: (root.parent && root.parent.parent) ? root.parent.parent.parent : null
        ignoreUnknownSignals: true
        function onXChanged() { root.syncSourceRect(); }
        function onYChanged() { root.syncSourceRect(); }
        function onWidthChanged() { root.syncSourceRect(); }
        function onHeightChanged() { root.syncSourceRect(); }
    }

    Connections {
        target: root.effectiveBackdrop
        ignoreUnknownSignals: true
        function onWidthChanged() { root.kickPolishSync(); }
        function onHeightChanged() { root.kickPolishSync(); }
        function onXChanged() { root.syncSourceRect(); }
        function onYChanged() { root.syncSourceRect(); }
    }

    // При смене трека / палитры обложки фон перекрашивается плавно (~500 мс) —
    // обновляем статический снимок GlassPanel (live: false), чтобы не оставался цвет прошлого трека
    Connections {
        target: Theme
        ignoreUnknownSignals: true
        function onPrimaryChanged() {
            if (root.useCapture && !root.live) {
                polishSyncTimer.remaining = 38;
                if (!polishSyncTimer.running) polishSyncTimer.restart();
            }
        }
        function onSurfaceChanged() {
            if (root.useCapture && !root.live) {
                polishSyncTimer.remaining = 38;
                if (!polishSyncTimer.running) polishSyncTimer.restart();
            }
        }
        function onBackgroundChanged() {
            if (root.useCapture && !root.live) {
                polishSyncTimer.remaining = 38;
                if (!polishSyncTimer.running) polishSyncTimer.restart();
            }
        }
    }

    // 1. Захват области под панелью с понижением разрешения (BitChord: 0.33x для высокой производительности)
    ShaderEffectSource {
        id: snapshot
        x: -root.blurPadLeft
        y: -root.blurPadTop
        width: root.width + root.blurPadLeft + root.blurPadRight
        height: root.height + root.blurPadTop + root.blurPadBottom
        sourceItem: root.effectiveBackdrop
        sourceRect: root.useRefractionShader ? root.paddedSourceRect : root.resolvedSourceRect
        visible: false
        live: root.useCapture && root.live
        recursive: false
        textureSize: Qt.size(
            Math.max(48, Math.round(width * root.resolutionScale)),
            Math.max(24, Math.round(height * root.resolutionScale))
        )
    }

    // 2. Внешняя тень через отдельный SDF-шейдер: рисуется ТОЛЬКО снаружи контура, никогда не создаёт белый/чёрный прямоугольник под стеклом
    ShaderEffect {
        id: glassDropShadow
        readonly property real shadowPad: 22
        x: -shadowPad
        y: -shadowPad
        width: root.width + shadowPad * 2
        height: root.height + shadowPad * 2
        z: -1
        visible: root.elevationShadow && root.width > 0 && root.height > 0

        property size effectSize: Qt.size(width, height)
        property size panelSize: Qt.size(root.width, root.height)
        property real cornerRadius: root.cornerRadius
        property real shadowSpread: 9.0
        property real shadowOffsetY: Theme.glassShadowOffsetY
        property color shadowColor: Theme.alpha(Theme.glassShadowColor, Theme.glassShadowOpacity)

        fragmentShader: "qrc:/qt/qml/MusicPlayer/shaders/glass_shadow.frag.qsb"
    }

    // 3. Маска скруглённой формы (используется исключительно для безшейдерного режима без прямого рендера)
    Rectangle {
        id: maskShape
        anchors.fill: parent
        radius: root.cornerRadius
        color: "black"
        visible: false
        layer.enabled: root.useCapture && !root.useRefractionShader
    }

    // 4. Размытие и насыщенность (MultiEffect поверх расширенного 0.33x снимка без тёмной каймы на краях)
    MultiEffect {
        id: blurEffect
        x: -root.blurPadLeft
        y: -root.blurPadTop
        width: root.width + root.blurPadLeft + root.blurPadRight
        height: root.height + root.blurPadTop + root.blurPadBottom
        source: snapshot
        visible: root.useCapture
        blurEnabled: true
        blurMax: root.blurMax
        blur: root.blurAmount
        saturation: root.saturationBoost
        brightness: root.brightnessBoost
        maskEnabled: !root.useRefractionShader
        maskSource: root.useRefractionShader ? null : maskShape
    }

    // Живой захват центральной области MultiEffect для GLSL-шейдера
    ShaderEffectSource {
        id: blurredSnapshot
        anchors.fill: parent
        sourceItem: blurEffect
        sourceRect: Qt.rect(root.blurPadLeft, root.blurPadTop, Math.max(1, root.width), Math.max(1, root.height))
        visible: false
        hideSource: root.useRefractionShader
        live: root.useCapture && root.live && root.useRefractionShader
        recursive: false
        textureSize: Qt.size(Math.max(48, Math.round(root.width)), Math.max(24, Math.round(root.height)))
    }

    // 5А. Путь с GLSL-шейдером (линзовое преломление краёв, дисперсия, тонировка и блик под 45°)
    ShaderEffect {
        id: glassRefractionShader
        anchors.fill: parent
        visible: root.useRefractionShader

        property variant source: blurredSnapshot
        property size itemSize: Qt.size(root.width, root.height)
        property real cornerRadius: root.cornerRadius
        property real refractionHeight: root.refractionHeight
        property real refractionAmount: root.refractionAmount
        property real chromaticAberration: root.chromaticAberration
        property real highlightStrength: root.highlightStrength
        property color tintColor: root.tint
        property color edgeColor: root.edgeColor
        property color highlightColor: root.highlightColor

        fragmentShader: "qrc:/qt/qml/MusicPlayer/shaders/liquid_glass.frag.qsb"
    }

    // 5Б. Запасной вариант без шейдера или при выключенном динамическом захвате фона
    Rectangle {
        anchors.fill: parent
        visible: !root.useRefractionShader
        radius: root.cornerRadius
        color: root.useCapture ? root.tint : root.fallbackTint
        border.width: 1
        border.color: root.edgeColor
    }

    // 6. Деликатный верхний блик поверхности для безшейдерного запасного режима (без молочной засветки)
    Rectangle {
        visible: !root.useRefractionShader && root.glassEnabled && root.width > root.cornerRadius
        x: Math.max(2, root.cornerRadius * 0.4)
        y: 1
        width: Math.max(0, root.width - Math.max(4, root.cornerRadius * 0.8))
        height: Math.min(18, root.height * 0.36)
        radius: root.cornerRadius * 0.75
        gradient: Gradient {
            GradientStop { position: 0.0; color: root.highlightColor }
            GradientStop { position: 1.0; color: "transparent" }
        }
        opacity: 0.14
    }

    // 7. Контент панели
    Item {
        id: contentItem
        anchors.fill: parent
    }
}
