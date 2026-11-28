import QtQuick
import QtQuick.Layouts
import MusicPlayer

// Стеклянная полоса фильтров/вкладок с плавно скользящей капсулой (в стиле BitChord / Apple Music)
GlassPanel {
    id: root

    property var model: []
    property string currentKey: ""
    property int currentIndex: -1
    property int pillHeight: 34
    property int spacing: 4
    property int horizontalPadding: 6

    signal itemSelected(int index, string key, var itemData)

    height: pillHeight + 8
    implicitHeight: height
    implicitWidth: Math.max(120, pillRow.implicitWidth + horizontalPadding * 2)
    cornerRadius: height / 2
    elevationShadow: false
    refraction: Theme.glassRefraction

    readonly property int resolvedIndex: {
        if (root.currentIndex >= 0 && root.currentIndex < root.model.length) {
            return root.currentIndex;
        }
        for (var i = 0; i < root.model.length; ++i) {
            if (root.model[i] && String(root.model[i].key) === root.currentKey) {
                return i;
            }
        }
        return -1;
    }

    property real targetPillX: 0
    property real targetPillWidth: 0
    property bool pillReady: false

    function syncCapsule(animate) {
        const idx = root.resolvedIndex;
        if (idx < 0 || idx >= itemRepeater.count) {
            pillReady = false;
            return;
        }
        const it = itemRepeater.itemAt(idx);
        if (!it || it.width <= 0) return;
        targetPillX = it.x;
        targetPillWidth = it.width;
        if (!pillReady) {
            slidingCapsule.x = it.x;
            slidingCapsule.width = it.width;
            pillReady = true;
        }
        // Плавно докручиваем горизонтальную прокрутку, если полоса не помещается по ширине
        if (trackFlick.contentWidth > trackFlick.width) {
            const viewLeft = trackFlick.contentX;
            const viewRight = viewLeft + trackFlick.width;
            if (it.x < viewLeft + 12) {
                trackFlick.contentX = Math.max(0, it.x - 12);
            } else if (it.x + it.width > viewRight - 12) {
                trackFlick.contentX = Math.min(trackFlick.contentWidth - trackFlick.width, it.x + it.width - trackFlick.width + 12);
            }
        }
    }

    onResolvedIndexChanged: Qt.callLater(syncCapsule)
    onWidthChanged: Qt.callLater(syncCapsule)
    Component.onCompleted: Qt.callLater(syncCapsule)

    Flickable {
        id: trackFlick
        anchors.fill: parent
        anchors.leftMargin: root.horizontalPadding
        anchors.rightMargin: root.horizontalPadding
        contentWidth: pillRow.implicitWidth
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        interactive: contentWidth > width

        Behavior on contentX {
            NumberAnimation { duration: Theme.animNormal; easing.type: Easing.OutCubic }
        }

        // Скользящая капсула активного фильтра / вкладки (в едином стиле с GlassTabBar)
        Rectangle {
            id: slidingCapsule
            y: 4
            height: root.pillHeight
            radius: height / 2
            visible: root.pillReady && root.resolvedIndex >= 0
            color: Theme.glassCapsuleFill
            border.color: Theme.glassCapsuleBorder
            border.width: 1

            x: root.targetPillX
            width: root.targetPillWidth

            readonly property real lag: width > 1
                ? Math.min(1.0, Math.abs(root.targetPillX - x) / Math.max(48, width))
                : 0.0

            transform: Scale {
                origin.x: slidingCapsule.width * 0.5
                origin.y: slidingCapsule.height * 0.5
                xScale: 1.0 + slidingCapsule.lag * Theme.glassTabStretch
                yScale: 1.0 - slidingCapsule.lag * Theme.glassTabStretch * Theme.glassTabSquash
            }

            Behavior on x { NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: Theme.duration(260); easing.type: Easing.OutCubic } }
        }

        Row {
            id: pillRow
            y: 4
            height: root.pillHeight
            spacing: root.spacing

            Repeater {
                id: itemRepeater
                model: root.model

                delegate: Item {
                    id: chipDelegate
                    readonly property bool isActive: root.resolvedIndex === index
                    readonly property bool isHovered: chipMouse.containsMouse

                    height: root.pillHeight
                    width: Math.max(44, itemRow.implicitWidth + 22)

                    onXChanged: if (isActive) Qt.callLater(root.syncCapsule)
                    onWidthChanged: if (isActive) Qt.callLater(root.syncCapsule)
                    Component.onCompleted: if (isActive) Qt.callLater(root.syncCapsule)

                    scale: chipMouse.pressed ? 0.96 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

                    // Лёгкая подсветка только при наведении на неактивный пункт
                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: (!chipDelegate.isActive && chipDelegate.isHovered)
                            ? Theme.alpha(Theme.glassTextPrimary, Theme.isDark ? 0.07 : 0.06)
                            : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.animFast } }
                    }

                    RowLayout {
                        id: itemRow
                        anchors.centerIn: parent
                        spacing: 6

                        Icon {
                            visible: !!(modelData && modelData.icon)
                            name: (modelData && modelData.icon) ? modelData.icon : ""
                            size: 15
                            color: chipDelegate.isActive ? Theme.glassTextPrimary : (chipDelegate.isHovered ? Theme.glassTextPrimary : Theme.glassTextMuted)
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        }

                        Text {
                            text: (modelData && (modelData.text || modelData.title)) ? (modelData.text || modelData.title) : ""
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontCaption
                            font.weight: chipDelegate.isActive ? Font.DemiBold : Font.Normal
                            renderType: Text.NativeRendering
                            color: chipDelegate.isActive ? Theme.glassTextPrimary : (chipDelegate.isHovered ? Theme.glassTextPrimary : Theme.glassTextMuted)
                            Behavior on color { ColorAnimation { duration: Theme.animFast } }
                        }
                    }

                    MouseArea {
                        id: chipMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        Accessible.role: Accessible.Button
                        Accessible.name: (modelData && (modelData.text || modelData.title)) ? (modelData.text || modelData.title) : ""
                        Accessible.onPressAction: {
                            const k = (modelData && modelData.key !== undefined) ? String(modelData.key) : String(index);
                            root.itemSelected(index, k, modelData);
                        }
                        onClicked: {
                            const k = (modelData && modelData.key !== undefined) ? String(modelData.key) : String(index);
                            root.itemSelected(index, k, modelData);
                        }
                    }
                }
            }
        }
    }
}
