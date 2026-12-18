import QtQuick
import QtQuick.Layouts

RowLayout {
    id: header
    required property var shell
    required property string title
    required property string glyph
    required property bool powered
    required property bool canToggle
    required property bool scanning
    required property string scanLabel
    signal toggleRequested()
    signal scanRequested()
    spacing: 8

    Text {
        text: header.glyph
        color: header.shell.labelSecondary
        font.family: "Phosphor"
        font.pixelSize: 20
    }
    Text {
        Layout.fillWidth: true
        text: header.title
        color: header.shell.label
        font.family: header.shell.uiFont
        font.pixelSize: 20
        font.weight: Font.DemiBold
    }
    Rectangle {
        implicitHeight: 28
        implicitWidth: Math.max(58, scanText.implicitWidth + 14)
        radius: 8
        visible: header.powered
        color: scanAction.containsMouse && !header.scanning ? header.shell.hoverBg : "transparent"
        Text {
            id: scanText
            anchors.centerIn: parent
            text: header.scanning ? "Поиск…" : header.scanLabel
            color: header.scanning ? header.shell.labelSecondary : header.shell.accent
            font.family: header.shell.uiFont
            font.pixelSize: 12
            font.weight: Font.Medium
        }
        PanelAction {
            id: scanAction
            anchors.fill: parent
            enabled: !header.scanning
            hoverEnabled: true
            onActivated: header.scanRequested()
        }
    }
    Rectangle {
        implicitWidth: 42
        implicitHeight: 24
        radius: 12
        color: header.powered ? header.shell.accent : header.shell.hoverBg
        opacity: header.canToggle ? 1 : 0.55
        Behavior on color { ColorAnimation { duration: 150 } }
        Rectangle {
            width: 18
            height: 18
            radius: 9
            y: 3
            x: header.powered ? 21 : 3
            color: header.powered ? header.shell.glassTint : header.shell.labelSecondary
            Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        }
        PanelAction {
            anchors.fill: parent
            enabled: header.canToggle
            onActivated: header.toggleRequested()
        }
    }
}
