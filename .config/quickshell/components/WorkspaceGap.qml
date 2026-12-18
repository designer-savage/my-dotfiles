import QtQuick

MouseArea {
    id: gap
    property int workspaceId: -1
    property bool available: true
    property bool dragging: false
    property bool dropActive: false
    required property color background
    required property color borderColor
    required property color textColor
    required property string fontFamily
    property bool revealed: false
    signal triggered()

    enabled: available && workspaceId > 0
    hoverEnabled: true
    cursorShape: revealed ? Qt.PointingHandCursor : Qt.ArrowCursor
    onContainsMouseChanged: if (!containsMouse) revealed = false
    onEnabledChanged: if (!enabled) revealed = false
    onWorkspaceIdChanged: revealed = false
    onClicked: function(mouse) {
        mouse.accepted = true
        if (revealed) triggered()
    }
    Timer {
        interval: 600
        running: gap.containsMouse && gap.enabled
        onTriggered: gap.revealed = true
    }
    Rectangle {
        anchors.centerIn: parent
        width: 60
        height: 60
        radius: width / 2
        opacity: gap.revealed || (gap.dragging && gap.workspaceId > 0) ? 1 : 0
        color: gap.background
        border.width: gap.dropActive ? 2 : 1
        border.color: gap.borderColor
        Behavior on opacity { NumberAnimation { duration: 100 } }
        Accessible.role: Accessible.Button
        Accessible.name: "Добавить рабочий стол " + gap.workspaceId
        Text {
            anchors.centerIn: parent
            width: parent.width - 4
            horizontalAlignment: Text.AlignHCenter
            text: "+" + gap.workspaceId
            color: gap.textColor
            font.family: gap.fontFamily
            font.pixelSize: 22
            minimumPixelSize: 15
            fontSizeMode: Text.HorizontalFit
        }
    }
}
