import QtQuick
import QtQuick.Controls as QQC
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../code/gridlogic.js" as Logic

// Dims one screen and shows the columns / rows / padding card.
Window {
    id: panel

    // Smallest cell edge, in pixels, the panel lets the grid reach.
    readonly property int minCell: 60
    // The screen's tiling area, in global coordinates.
    property rect area: Qt.rect(0, 0, 1, 1)
    property int rows: 2
    property int cols: 2
    property int padding: 4
    property bool loading: false

    signal edited(int rows, int cols, int padding)

    function open(screenGeometry, tilingArea, r, c, p) {
        loading = true;
        x = screenGeometry.x;
        y = screenGeometry.y;
        width = screenGeometry.width;
        height = screenGeometry.height;
        area = Qt.rect(tilingArea.x, tilingArea.y, tilingArea.width, tilingArea.height);
        rows = r;
        cols = c;
        padding = p;
        colsBox.value = c;
        rowsBox.value = r;
        padBox.value = p;
        loading = false;
        visible = true;
        requestActivate();
        colsBox.forceActiveFocus();
    }

    function dismiss() {
        if (applyTimer.running) {
            applyTimer.stop();
            edited(rows, cols, padding);
        }
        visible = false;
    }

    // Closes without applying a pending edit (its screen or desktop is gone).
    function cancel() {
        applyTimer.stop();
        visible = false;
    }

    function changed() {
        if (loading) {
            return;
        }
        const g = Logic.clampGrid(rowsBox.value, colsBox.value, padBox.value, area, minCell);
        loading = true;
        rows = g.rows;
        cols = g.cols;
        padding = g.padding;
        rowsBox.value = g.rows;
        colsBox.value = g.cols;
        padBox.value = g.padding;
        loading = false;
        applyTimer.restart();
    }

    flags: Qt.FramelessWindowHint | Qt.BypassWindowManagerHint
    color: "transparent"
    visible: false

    Timer {
        id: applyTimer
        interval: 150
        onTriggered: panel.edited(panel.rows, panel.cols, panel.padding)
    }

    Shortcut {
        sequence: "Escape"
        onActivated: panel.dismiss()
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.5)

        MouseArea {
            anchors.fill: parent
            onClicked: panel.dismiss()
        }
    }

    Repeater {
        model: Logic.gridRects({
            x: panel.area.x - panel.x, y: panel.area.y - panel.y,
            width: panel.area.width, height: panel.area.height
        }, panel.rows, panel.cols)

        Rectangle {
            required property var modelData
            readonly property real inset: Math.min(panel.padding / 2, modelData.width / 2 - 1, modelData.height / 2 - 1)

            x: modelData.x + inset
            y: modelData.y + inset
            width: modelData.width - 2 * inset
            height: modelData.height - 2 * inset
            radius: Kirigami.Units.cornerRadius
            color: Qt.alpha(Kirigami.Theme.highlightColor, 0.12)
            border.color: Qt.alpha(Kirigami.Theme.highlightColor, 0.7)
            border.width: 1
        }
    }

    Rectangle {
        id: card

        anchors.centerIn: parent
        width: form.implicitWidth + 4 * Kirigami.Units.gridUnit
        height: form.implicitHeight + 3 * Kirigami.Units.gridUnit
        radius: Kirigami.Units.cornerRadius
        color: Kirigami.Theme.backgroundColor
        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.2)
        border.width: 1

        // Clicks on the card must not close the panel.
        MouseArea {
            anchors.fill: parent
        }

        GridLayout {
            id: form

            anchors.centerIn: parent
            columns: 2
            columnSpacing: Kirigami.Units.largeSpacing
            rowSpacing: Kirigami.Units.smallSpacing

            QQC.Label {
                text: "Columns"
                color: Kirigami.Theme.textColor
            }

            QQC.SpinBox {
                id: colsBox
                from: 1
                to: 100
                editable: true
                wheelEnabled: true
                KeyNavigation.tab: rowsBox
                onValueModified: panel.changed()
            }

            QQC.Label {
                text: "Rows"
                color: Kirigami.Theme.textColor
            }

            QQC.SpinBox {
                id: rowsBox
                from: 1
                to: 100
                editable: true
                wheelEnabled: true
                KeyNavigation.tab: padBox
                onValueModified: panel.changed()
            }

            QQC.Label {
                text: "Padding"
                color: Kirigami.Theme.textColor
            }

            QQC.SpinBox {
                id: padBox
                from: 0
                to: 100
                editable: true
                wheelEnabled: true
                textFromValue: function (value) { return value + " px"; }
                valueFromText: function (text) { return parseInt(text) || 0; }
                KeyNavigation.tab: colsBox
                onValueModified: panel.changed()
            }
        }
    }
}
