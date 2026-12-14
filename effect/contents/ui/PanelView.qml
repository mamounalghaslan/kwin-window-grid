import QtQuick
import QtQuick.Controls as QQC
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWinComponents
import "../code/gridlogic.js" as Logic

// One of these covers each screen while the panel is open. The screen being
// edited is dimmed and shows the grid preview and the card; the others only
// catch a click to close.
FocusScope {
    id: view

    required property QtObject panel

    readonly property QtObject screen: KWinComponents.SceneView.screen
    readonly property bool isTarget: screen === panel.targetScreen
    // Smallest cell edge, in pixels, the panel lets the grid reach.
    readonly property int minCell: 60
    // The screen's tiling area, in this view's coordinates.
    property rect area: Qt.rect(0, 0, width, height)
    property int rows: 2
    property int cols: 2
    property int padding: 4
    property bool loading: false

    function load() {
        const grid = isTarget ? panel.currentGrid() : null;
        if (!grid) {
            return;
        }
        loading = true;
        area = Qt.rect(grid.area.x - screen.geometry.x, grid.area.y - screen.geometry.y,
                       grid.area.width, grid.area.height);
        rows = grid.rows;
        cols = grid.cols;
        padding = grid.padding;
        colsBox.value = grid.cols;
        rowsBox.value = grid.rows;
        padBox.value = grid.padding;
        loading = false;
        colsBox.forceActiveFocus();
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

    // Applies an edit that is still waiting, then closes.
    function dismiss() {
        if (applyTimer.running) {
            applyTimer.stop();
            panel.apply(rows, cols, padding);
        }
        panel.close();
    }

    focus: true
    Keys.onEscapePressed: dismiss()
    Keys.onPressed: event => {
        // The panel has the keyboard, so Meta+T has to be caught here to toggle.
        if (event.key === Qt.Key_T && (event.modifiers & Qt.MetaModifier)) {
            dismiss();
            event.accepted = true;
        }
    }

    Component.onCompleted: {
        panel.views++;
        load();
    }
    Component.onDestruction: {
        if (panel) {
            panel.views--;
        }
    }

    Connections {
        target: view.panel

        function onSessionChanged() {
            view.load();
        }
    }

    Timer {
        id: applyTimer
        interval: 150
        onTriggered: view.panel.apply(view.rows, view.cols, view.padding)
    }

    MouseArea {
        anchors.fill: parent
        onClicked: view.dismiss()
    }

    Rectangle {
        anchors.fill: parent
        visible: view.isTarget
        color: Qt.rgba(0, 0, 0, 0.5)
    }

    Repeater {
        model: view.isTarget ? Logic.gridRects({
            x: view.area.x, y: view.area.y, width: view.area.width, height: view.area.height
        }, view.rows, view.cols) : []

        Rectangle {
            required property var modelData
            readonly property real inset: Math.min(view.padding / 2, modelData.width / 2 - 1, modelData.height / 2 - 1)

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
        visible: view.isTarget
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
                KeyNavigation.backtab: padBox
                onValueModified: view.changed()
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
                KeyNavigation.backtab: colsBox
                onValueModified: view.changed()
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
                KeyNavigation.backtab: rowsBox
                onValueModified: view.changed()
            }
        }
    }
}
