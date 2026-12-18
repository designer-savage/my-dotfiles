import QtQuick

Rectangle {
    id: surface
    required property var shell
    property color tint: shell.accent
    radius: 15
    color: Qt.alpha(shell.glassTint, Math.min(0.91, shell.glassAlpha + 0.19))
    border.color: shell.hairline

    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: surface.radius - 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.alpha(surface.tint, 0.14) }
            GradientStop { position: 1; color: "transparent" }
        }
    }
}
