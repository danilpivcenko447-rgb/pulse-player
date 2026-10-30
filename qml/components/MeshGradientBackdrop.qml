import QtQuick
import QtQuick.Effects
import MusicPlayer

// Аутентичный Apple Music / BitChord Mesh Gradient фон:
// Абстрактные светящиеся цветовые пятна из палитры обложки альбома (PaletteExtractor)
// с плавным дрейфом жидкого света и кроссфейдом за 1.4 секунды.
Item {
    id: root

    property var player: null
    property string trackKey: (player && player.currentFilePath) ? player.currentFilePath : ""

    // 4 цвета палитры берутся НАПРЯМУЮ из PaletteExtractor обложки текущего альбома (никаких сторонних примесей)
    property color color0: Theme.primary
    property color color1: Theme.secondary
    property color color2: Theme.tertiary
    property color color3: Theme.primaryContainer
    property color baseColor: Theme.isDark ? Qt.darker(Theme.surface, 1.2) : Qt.lighter(Theme.surface, 1.05)

    // Плавный кроссфейд цветов за 1.4 секунды при переключении песен (как в BitChord и Apple Music)
    Behavior on color0 { ColorAnimation { duration: 1400; easing.type: Easing.OutCubic } }
    Behavior on color1 { ColorAnimation { duration: 1400; easing.type: Easing.OutCubic } }
    Behavior on color2 { ColorAnimation { duration: 1400; easing.type: Easing.OutCubic } }
    Behavior on color3 { ColorAnimation { duration: 1400; easing.type: Easing.OutCubic } }
    Behavior on baseColor { ColorAnimation { duration: 1400; easing.type: Easing.OutCubic } }

    // Плавный органический дрейф световых пятен (медленное перемещение световых акцентов без масштабирования картинок)
    property real drift: 0.0

    SequentialAnimation {
        id: driftAnimation
        running: true
        loops: Animation.Infinite
        NumberAnimation {
            target: root
            property: "drift"
            from: 0.0
            to: 6.28318 // 2 * PI
            duration: 22000
            easing.type: Easing.Linear
        }
    }

    onTrackKeyChanged: {
        // При смене трека оживляем перетекание
        meshCanvas.requestPaint();
    }

    onDriftChanged: meshCanvas.requestPaint()
    onColor0Changed: meshCanvas.requestPaint()
    onColor1Changed: meshCanvas.requestPaint()
    onColor2Changed: meshCanvas.requestPaint()
    onColor3Changed: meshCanvas.requestPaint()
    onBaseColorChanged: meshCanvas.requestPaint()

    // 1. Аппаратно-ускоренный холст световых пятен (Fluid Mesh Sampler)
    Canvas {
        id: meshCanvas
        anchors.fill: parent
        scale: 1.2
        renderTarget: Canvas.FramebufferObject
        renderStrategy: Canvas.Threaded

        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var w = width;
            var h = height;
            if (w <= 0 || h <= 0) return;

            var maxDim = Math.max(w, h);
            var radius = maxDim * 0.72;

            // Базовая заливка фоном альбома
            ctx.fillStyle = root.baseColor;
            ctx.fillRect(0, 0, w, h);

            // 4 опорные точки (по квадрантам) и нелинейные скорости движения из BitChord
            var anchors = [
                { x: 0.22, y: 0.24 }, // Верх-лево
                { x: 0.78, y: 0.22 }, // Верх-право
                { x: 0.74, y: 0.76 }, // Низ-право
                { x: 0.26, y: 0.74 }  // Низ-лево
            ];
            var speeds = [1.0, -0.75, 0.85, -1.1];
            var colors = [root.color0, root.color1, root.color2, root.color3];

            for (var i = 0; i < 4; i++) {
                var sp = speeds[i];
                var cx = (anchors[i].x + 0.14 * Math.cos(root.drift * sp + i * 1.6)) * w;
                var cy = (anchors[i].y + 0.14 * Math.sin(root.drift * sp * 0.9 + i * 2.2)) * h;

                var col = colors[i];
                var cCenter = Qt.rgba(col.r, col.g, col.b, 0.82);
                var cMid = Qt.rgba(col.r, col.g, col.b, 0.38);
                var cEdge = Qt.rgba(col.r, col.g, col.b, 0.0);

                var grad = ctx.createRadialGradient(cx, cy, 0, cx, cy, radius);
                grad.addColorStop(0.0, cCenter);
                grad.addColorStop(0.50, cMid);
                grad.addColorStop(1.0, cEdge);

                ctx.fillStyle = grad;
                ctx.beginPath();
                ctx.arc(cx, cy, radius, 0, 2 * Math.PI);
                ctx.fill();
            }
        }
    }

    // 2. Мягкая диффузия (Mesh Blur) — сглаживает границы пятен в единый переливчатый градиент
    MultiEffect {
        anchors.fill: parent
        source: meshCanvas
        blurEnabled: true
        blurMax: 72
        blur: 0.92
        saturation: 0.20
        brightness: Theme.isDark ? -0.05 : 0.02
    }

    // 3. Защитная вуаль (Scrim) Apple Music:
    // Полностью прозрачный центр для сияния сочных цветов градиента,
    // и мягкое деликатное затенение вверху и внизу для безупречной читаемости текста и кнопок
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: Theme.isDark ? Qt.rgba(0.02, 0.02, 0.04, 0.35) : Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.35)
            }
            GradientStop {
                position: 0.32
                color: Theme.isDark ? Qt.rgba(0.02, 0.02, 0.04, 0.10) : Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.12)
            }
            GradientStop {
                position: 0.68
                color: Theme.isDark ? Qt.rgba(0.02, 0.02, 0.04, 0.40) : Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.45)
            }
            GradientStop {
                position: 1.0
                color: Theme.isDark ? Qt.rgba(0.02, 0.02, 0.04, 0.78) : Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.82)
            }
        }
    }
}
