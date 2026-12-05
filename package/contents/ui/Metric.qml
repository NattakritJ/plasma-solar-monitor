import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PC

ColumnLayout {
    property string caption: ""
    property string reading: "—"
    property color accent: "#33bd78"
    spacing: 1
    PC.Label {
        text: parent.caption
        opacity: 0.75
        font.pointSize: 9
        elide: Text.ElideRight
        Layout.fillWidth: true
    }
    PC.Label {
        text: parent.reading
        color: parent.accent
        font.pointSize: 16
        font.weight: Font.DemiBold
        elide: Text.ElideRight
        Layout.fillWidth: true
    }
}
