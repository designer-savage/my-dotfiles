import QtQuick

Rectangle {
    required property var shell
    required property var modelData
    required property bool connected
    required property bool hovered
    width: ListView.view ? ListView.view.width : 0
    radius: 9
    color: connected ? Qt.alpha(shell.accent, hovered ? 0.29 : 0.21)
                     : hovered ? shell.hoverBg : "transparent"
    Behavior on color { ColorAnimation { duration: 120 } }
}
