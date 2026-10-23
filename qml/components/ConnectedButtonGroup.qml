import QtQuick
import QtQuick.Layouts
import MusicPlayer

RowLayout {
    id: root

    // Высота группы
    implicitHeight: 48
    spacing: 3

    // Вспомогательное свойство для внешних углов
    property real outerRadius: Theme.radiusPill
    property real innerRadius: Theme.radiusSmall
}
