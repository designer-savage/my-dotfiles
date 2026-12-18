import QtQuick

Column {
    id: month
    required property var shell
    required property date today
    readonly property var ru: Qt.locale("ru_RU")
    readonly property string monthName: ru.standaloneMonthName(today.getMonth())
    readonly property int offset: (new Date(today.getFullYear(), today.getMonth(), 1).getDay() + 6) % 7
    readonly property int dayCount: new Date(today.getFullYear(), today.getMonth() + 1, 0).getDate()
    readonly property int weeks: Math.ceil((offset + dayCount) / 7)
    readonly property int cellWidth: 36
    spacing: 5

    Item {
        width: 7 * month.cellWidth
        height: 26
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            text: month.monthName.charAt(0).toUpperCase() + month.monthName.slice(1)
            color: month.shell.label
            font.family: month.shell.uiFont
            font.pixelSize: 20
            font.weight: Font.DemiBold
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            text: month.today.getFullYear()
            color: month.shell.labelSecondary
            font.family: month.shell.uiFont
            font.pixelSize: 14
        }
    }
    Row {
        Repeater {
            model: 7
            Text {
                required property int index
                width: month.cellWidth
                height: 18
                text: month.ru.standaloneDayName((index + 1) % 7, Locale.ShortFormat)
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                color: month.shell.accentAlt
                font.family: month.shell.uiFont
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }
        }
    }
    Grid {
        columns: 7
        rowSpacing: 2
        Repeater {
            model: 7 * month.weeks
            Item {
                required property int index
                readonly property int day: index - month.offset + 1
                readonly property bool current: day === month.today.getDate()
                width: month.cellWidth
                height: 23
                Rectangle {
                    anchors.centerIn: parent
                    width: 28
                    height: 23
                    radius: 8
                    visible: parent.current
                    color: month.shell.accent
                }
                Text {
                    anchors.centerIn: parent
                    text: parent.day > 0 && parent.day <= month.dayCount ? parent.day : ""
                    color: parent.current ? month.shell.glassTint : month.shell.label
                    font.family: month.shell.uiFont
                    font.pixelSize: 14
                    font.weight: parent.current ? Font.Bold : Font.Medium
                }
            }
        }
    }
}
