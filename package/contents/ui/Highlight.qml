import QtQuick
import org.kde.kirigami as Kirigami

// The span preview shown while Shift-dragging. Never takes input.
// Qt.ToolTip keeps KWin from routing keyboard input to this window.
Window {
    id: highlight

    function show(rect) {
        x = rect.x;
        y = rect.y;
        width = rect.width;
        height = rect.height;
        visible = true;
    }

    flags: Qt.ToolTip | Qt.FramelessWindowHint | Qt.BypassWindowManagerHint | Qt.WindowTransparentForInput
    color: "transparent"
    visible: false

    Rectangle {
        anchors.fill: parent
        radius: Kirigami.Units.cornerRadius
        color: Qt.alpha(Kirigami.Theme.highlightColor, 0.35)
        border.color: Kirigami.Theme.highlightColor
        border.width: 2
    }
}
