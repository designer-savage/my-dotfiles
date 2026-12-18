import QtQuick

ListView {
    id: list
    boundsBehavior: Flickable.StopAtBounds

    WheelHandler {
        target: null
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            // Keep continuous touchpad motion; one full wheel notch advances three rows.
            const delta = event.pixelDelta.y !== 0 ? event.pixelDelta.y * 6
                                                  : event.angleDelta.y * 144 / 120
            if (delta === 0) return
            list.cancelFlick()
            const end = list.originY + Math.max(0, list.contentHeight - list.height)
            list.contentY = Math.max(list.originY, Math.min(end, list.contentY - delta))
            event.accepted = true
        }
    }
}
