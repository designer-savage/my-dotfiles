import QtQuick

MouseArea {
    id: action
    signal activated()
    activeFocusOnTab: enabled && visible
    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: activated()
    Keys.onPressed: event => {
        if (![Qt.Key_Space, Qt.Key_Return, Qt.Key_Enter].includes(event.key)) return
        event.accepted = true
        if (!event.isAutoRepeat) activated()
    }
    Rectangle {
        anchors.fill: parent
        visible: action.activeFocus
        color: "transparent"
        radius: Math.min(8, height / 2)
        border.color: root.accent
        border.width: 2
    }
}
