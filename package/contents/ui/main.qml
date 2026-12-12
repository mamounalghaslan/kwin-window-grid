import QtCore
import QtQuick
import org.kde.kwin
import "../code/gridlogic.js" as Logic
import "Tiles.js" as Tiles

Item {
    id: root

    // kwriteconfig6 --file kwinrc --group Script-kwin-window-grid --key debug true
    property bool debug: KWin.readConfig("debug", false)
    // window internalId -> {output, desktop, span, time}: where we last placed it.
    property var spans: ({})
    // The window drag in progress: {window, capturing, output, desktop, span}.
    property var drag: null
    // A span waiting for KWin to finish its own drop handling.
    property var pendingPlace: null
    // The screen and desktop the panel is editing.
    property var panelTarget: null

    function log(message) {
        if (debug) {
            console.info("kwin-window-grid: " + message);
        }
    }

    // ---- grid storage -------------------------------------------------

    // KWin saves the tile tree itself, but on load it forces every tile to at
    // least 15 % of the screen, which mangles grids finer than 6 cells. So the
    // grids are kept here too and re-applied when they don't match.
    Settings {
        id: store
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/kwin-window-gridrc"
        category: "Grids"
        property string grids: "{}"
    }

    function gridKey(output, desktop) {
        return output.name + "|" + desktop.id;
    }

    function savedGrids() {
        try {
            return JSON.parse(store.grids) || {};
        } catch (e) {
            return {};
        }
    }

    function saveGrid(output, desktop, rows, cols, padding) {
        const all = savedGrids();
        all[gridKey(output, desktop)] = { rows: rows, cols: cols, padding: padding };
        store.grids = JSON.stringify(all);
    }

    function enforceGrids() {
        const all = savedGrids();
        for (const output of Workspace.screens) {
            for (const desktop of Workspace.desktops) {
                const grid = all[gridKey(output, desktop)];
                const tile = grid ? Workspace.rootTile(output, desktop) : null;
                if (!tile) {
                    continue;
                }
                const now = Logic.detectGrid(Tiles.leafCells(tile), Tiles.rootRect(tile));
                if (!now || now.rows !== grid.rows || now.cols !== grid.cols || tile.padding !== grid.padding) {
                    log("restoring " + grid.rows + "x" + grid.cols + " on " + gridKey(output, desktop));
                    Tiles.applyGrid(tile, grid.rows, grid.cols, grid.padding);
                }
            }
        }
    }

    function cellsFor(output, desktop) {
        const tile = Workspace.rootTile(output, desktop);
        if (!tile) {
            return { cells: [], root: { x: 0, y: 0, width: 1, height: 1 }, padding: 0 };
        }
        return { cells: Tiles.leafCells(tile), root: Tiles.rootRect(tile), padding: tile.padding };
    }

    // ---- placing windows ----------------------------------------------

    function windowKey(window) {
        return String(window.internalId);
    }

    function canPlace(window) {
        return !!window && !window.deleted && !window.outline && !window.specialWindow
            && window.moveable && window.resizeable && !window.fullScreen && window.maximizeMode === 0;
    }

    function forget(window) {
        if (spans[windowKey(window)]) {
            delete spans[windowKey(window)];
            log("forgot " + window.resourceClass);
        }
    }

    // The remembered span, if the window is still where we put it.
    function memory(window) {
        const m = spans[windowKey(window)];
        if (!m) {
            return null;
        }
        if (m.output !== window.output || m.desktop !== Workspace.currentDesktop) {
            forget(window);
            return null;
        }
        return m;
    }

    function place(window, output, desktop, span) {
        const info = cellsFor(output, desktop);
        if (!info.cells[span.anchor] || !info.cells[span.end]) {
            return false;
        }
        const r = Logic.spanRect(info.cells, span, info.padding, info.root);
        // Recorded first: moving the window fires signals that consult it.
        spans[windowKey(window)] = { output: output, desktop: desktop, span: span, time: Date.now() };
        if (window.tile) {
            // Never leave the window in a native tile: KWin would give it its
            // old size back the next time it is moved by hand.
            window.tile.unmanage(window);
        }
        window.frameGeometry = Qt.rect(r.x, r.y, r.width, r.height);
        log("placed " + window.resourceClass + " span " + span.anchor + ".." + span.end
            + " at " + r.x + "," + r.y + " " + r.width + "x" + r.height);
        return true;
    }

    function center(window) {
        const g = window.frameGeometry;
        return { x: g.x + g.width / 2, y: g.y + g.height / 2 };
    }

    function snap(window) {
        const info = cellsFor(window.output, Workspace.currentDesktop);
        const cell = Logic.nearestCell(info.cells, center(window));
        if (cell >= 0) {
            place(window, window.output, Workspace.currentDesktop, { anchor: cell, end: cell });
        }
    }

    // ---- keyboard -----------------------------------------------------

    // The active window and its remembered span; snaps it onto the grid and
    // returns null when it has none (the first key press only snaps).
    function keyboardTarget() {
        const window = Workspace.activeWindow;
        if (!canPlace(window)) {
            return null;
        }
        const m = memory(window);
        const info = cellsFor(window.output, Workspace.currentDesktop);
        if (!m || !info.cells[m.span.anchor] || !info.cells[m.span.end]) {
            snap(window);
            return null;
        }
        return { window: window, span: m.span, info: info };
    }

    function moveWindow(dir) {
        const t = keyboardTarget();
        if (!t) {
            return;
        }
        const moved = Logic.moveSpan(t.info.cells, t.span, dir);
        if (moved) {
            place(t.window, t.window.output, Workspace.currentDesktop, moved);
            return;
        }
        // At the grid's edge: carry on to the screen in that direction, if any.
        const screens = Workspace.screens;
        const rects = screens.map(s => Tiles.plainRect(s.geometry));
        const next = Logic.neighbor(rects, screens.indexOf(t.window.output), dir);
        if (next < 0) {
            return;
        }
        const info = cellsFor(screens[next], Workspace.currentDesktop);
        const cell = Logic.nearestCell(info.cells, center(t.window));
        if (cell >= 0) {
            place(t.window, screens[next], Workspace.currentDesktop, { anchor: cell, end: cell });
        }
    }

    function extendWindow(dir) {
        const t = keyboardTarget();
        if (!t) {
            return;
        }
        const extended = Logic.extendSpan(t.info.cells, t.span, dir);
        if (extended.end !== t.span.end) {
            place(t.window, t.window.output, Workspace.currentDesktop, extended);
        }
    }

    ShortcutHandler {
        name: "WindowGridMoveLeft"
        text: "Window Grid: Move window left"
        sequence: "Meta+Left"
        onActivated: root.moveWindow("left")
    }
    ShortcutHandler {
        name: "WindowGridMoveRight"
        text: "Window Grid: Move window right"
        sequence: "Meta+Right"
        onActivated: root.moveWindow("right")
    }
    ShortcutHandler {
        name: "WindowGridMoveUp"
        text: "Window Grid: Move window up"
        sequence: "Meta+Up"
        onActivated: root.moveWindow("up")
    }
    ShortcutHandler {
        name: "WindowGridMoveDown"
        text: "Window Grid: Move window down"
        sequence: "Meta+Down"
        onActivated: root.moveWindow("down")
    }
    ShortcutHandler {
        name: "WindowGridExtendLeft"
        text: "Window Grid: Extend window left"
        sequence: "Meta+Shift+Left"
        onActivated: root.extendWindow("left")
    }
    ShortcutHandler {
        name: "WindowGridExtendRight"
        text: "Window Grid: Extend window right"
        sequence: "Meta+Shift+Right"
        onActivated: root.extendWindow("right")
    }
    ShortcutHandler {
        name: "WindowGridExtendUp"
        text: "Window Grid: Extend window up"
        sequence: "Meta+Shift+Up"
        onActivated: root.extendWindow("up")
    }
    ShortcutHandler {
        name: "WindowGridExtendDown"
        text: "Window Grid: Extend window down"
        sequence: "Meta+Shift+Down"
        onActivated: root.extendWindow("down")
    }

    // ---- Shift-drag ---------------------------------------------------
    //
    // KWin does not tell scripts about modifier keys. But while a window is
    // being dragged, holding Shift makes KWin show its "outline" window over
    // the tile under the cursor, and that window shows up here like any other.
    // So: outline appears mid-drag = Shift went down; disappears = Shift up.

    function outputAt(pos) {
        for (const output of Workspace.screens) {
            const g = output.geometry;
            if (pos.x >= g.x && pos.x < g.x + g.width && pos.y >= g.y && pos.y < g.y + g.height) {
                return output;
            }
        }
        return Workspace.activeScreen;
    }

    // KWin also shows the outline, without Shift, when a window is dragged
    // near the left, right or top edge of the screen's usable area (edge
    // snapping; KWin's zones are 20 px at the sides and 5 px at the top).
    // An outline that appears there proves nothing about Shift.
    function inSnapZone(pos) {
        const output = outputAt(pos);
        const tile = Workspace.rootTile(output, Workspace.currentDesktop);
        const area = tile ? Tiles.rootRect(tile) : Tiles.plainRect(output.geometry);
        const side = 28;
        const top = 12;
        return pos.x < area.x + side || pos.x >= area.x + area.width - side || pos.y < area.y + top;
    }

    function startCapture() {
        const pos = Workspace.cursorPos;
        const output = outputAt(pos);
        const desktop = Workspace.currentDesktop;
        const cell = Logic.cellAt(cellsFor(output, desktop).cells, pos);
        drag.capturing = true;
        drag.output = output;
        drag.desktop = desktop;
        drag.span = cell >= 0 ? { anchor: cell, end: cell } : null;
        log("capture start, cell " + cell);
        updateHighlight();
    }

    function stopCapture() {
        cancelTimer.stop();
        if (drag) {
            drag.capturing = false;
            drag.span = null;
        }
        highlight.visible = false;
    }

    function updateHighlight() {
        if (!drag || !drag.capturing || !drag.span) {
            highlight.visible = false;
            return;
        }
        const info = cellsFor(drag.output, drag.desktop);
        highlight.show(Logic.spanRect(info.cells, drag.span, info.padding, info.root));
    }

    function onDragStarted(window) {
        forget(window);
        drag = window.move ? {
            window: window, capturing: false, output: null, desktop: null, span: null,
            outline: false, stepsOutsideZone: 0
        } : null;
    }

    function onDragStepped(window) {
        if (!drag || drag.window !== window) {
            return;
        }
        const pos = Workspace.cursorPos;
        if (!drag.capturing) {
            // An outline that showed up in a snap zone is Shift after all if it
            // is still there once the cursor is clearly out of the zone; KWin
            // hides its edge-snapping outline as soon as the cursor leaves.
            if (drag.outline && !inSnapZone(pos)) {
                drag.stepsOutsideZone++;
                if (drag.stepsOutsideZone >= 3) {
                    startCapture();
                }
            } else {
                drag.stepsOutsideZone = 0;
            }
            return;
        }
        if (outputAt(pos) !== drag.output) {
            startCapture();
            return;
        }
        const cell = Logic.cellAt(cellsFor(drag.output, drag.desktop).cells, pos);
        if (cell < 0 || (drag.span && drag.span.end === cell)) {
            return;
        }
        drag.span = { anchor: drag.span ? drag.span.anchor : cell, end: cell };
        updateHighlight();
    }

    function onDragFinished(window) {
        const finished = drag;
        cancelTimer.stop();
        drag = null;
        highlight.visible = false;
        if (!finished || finished.window !== window || !finished.capturing || !finished.span || !canPlace(window)) {
            return;
        }
        log("capture dropped, span " + finished.span.anchor + ".." + finished.span.end);
        // A real drop with Shift held makes KWin assign its own tile right after
        // this signal; a drag cancelled with Esc does not. Wait for that tile:
        // it tells the two apart and lets our placement be the last word.
        pendingPlace = { window: window, output: finished.output, desktop: finished.desktop, span: finished.span };
        placeTimer.restart();
    }

    function placePending() {
        const p = pendingPlace;
        pendingPlace = null;
        placeTimer.stop();
        if (p && canPlace(p.window)) {
            place(p.window, p.output, p.desktop, p.span);
        }
    }

    function onTileChanged(window) {
        if (!window.tile) {
            return;
        }
        if (pendingPlace && pendingPlace.window === window) {
            placePending();
            return;
        }
        // KWin's tile arrived after we had already placed the window.
        const m = spans[windowKey(window)];
        if (m && Date.now() - m.time < 500) {
            place(window, m.output, m.desktop, m.span);
        }
    }

    // Something other than us moved or resized the window. Changes right
    // after a placement are that placement taking effect.
    function onGeometryChanged(window) {
        const m = spans[windowKey(window)];
        if (m && Date.now() - m.time > 500 && !(drag && drag.window === window)) {
            forget(window);
        }
    }

    function onWindowGone(window) {
        forget(window);
        if (drag && drag.window === window) {
            stopCapture();
            drag = null;
        }
        if (pendingPlace && pendingPlace.window === window) {
            pendingPlace = null;
            placeTimer.stop();
        }
    }

    // One set of listeners per window. They belong to this script, so they go
    // away with it; listeners attached from JavaScript would outlive an unload.
    Instantiator {
        model: WindowModel {}

        delegate: Connections {
            required property var window

            target: window

            function onInteractiveMoveResizeStarted() {
                root.onDragStarted(window);
            }
            function onInteractiveMoveResizeStepped() {
                root.onDragStepped(window);
            }
            function onInteractiveMoveResizeFinished() {
                root.onDragFinished(window);
            }
            function onTileChanged() {
                root.onTileChanged(window);
            }
            function onFrameGeometryChanged() {
                root.onGeometryChanged(window);
            }
            function onClosed() {
                root.onWindowGone(window);
            }
            function onOutputChanged() {
                root.memory(window);
            }
            function onDesktopsChanged() {
                root.memory(window);
            }
            function onFullScreenChanged() {
                if (window.fullScreen) {
                    root.forget(window);
                }
            }
            function onMaximizedChanged() {
                if (window.maximizeMode !== 0) {
                    root.forget(window);
                }
            }
        }
    }

    // Shift was released. The outline also disappears at the very moment of a
    // drop, just before the drag-finished signal, so wait a beat before
    // treating it as a cancel.
    Timer {
        id: cancelTimer
        interval: 40
        onTriggered: {
            root.log("capture cancelled");
            root.stopCapture();
        }
    }

    // No tile arrived after a drag ended: it was cancelled, not dropped.
    Timer {
        id: placeTimer
        interval: 150
        onTriggered: {
            root.log("drag ended without a drop, span discarded");
            root.pendingPlace = null;
        }
    }

    Connections {
        target: Workspace

        function onWindowAdded(window) {
            if (!window.outline || !root.drag) {
                return;
            }
            root.drag.outline = true;
            root.drag.stepsOutsideZone = 0;
            if (root.drag.capturing) {
                // Shift came back before the cancel fired: keep the capture.
                cancelTimer.stop();
                return;
            }
            if (root.inSnapZone(Workspace.cursorPos)) {
                root.log("outline in an edge-snapping zone: not taken as Shift");
                return;
            }
            root.startCapture();
        }

        function onWindowRemoved(window) {
            if (!window.outline || !root.drag) {
                return;
            }
            root.drag.outline = false;
            if (root.drag.capturing) {
                cancelTimer.restart();
            }
        }

        function onScreensChanged() {
            root.stopCapture();
            panel.cancel();
            root.enforceGrids();
        }

        function onCurrentDesktopChanged() {
            root.stopCapture();
            panel.cancel();
        }

        function onDesktopsChanged() {
            root.enforceGrids();
        }
    }

    // ---- panel --------------------------------------------------------

    function togglePanel() {
        log("toggle panel, visible=" + panel.visible);
        if (panel.visible) {
            panel.dismiss();
            return;
        }
        const output = outputAt(Workspace.cursorPos);
        const desktop = Workspace.currentDesktop;
        const tile = Workspace.rootTile(output, desktop);
        if (!tile) {
            return;
        }
        const area = Tiles.rootRect(tile);
        const grid = Logic.detectGrid(Tiles.leafCells(tile), area) || { rows: 2, cols: 2 };
        panelTarget = { output: output, desktop: desktop };
        panel.open(output.geometry, area, grid.rows, grid.cols, Math.round(tile.padding));
        log("panel opened on " + output.name + " visible=" + panel.visible + " at " + panel.x + "," + panel.y + " " + panel.width + "x" + panel.height);
    }

    // A Window whose parent is an Item stays hidden until that Item is itself
    // in a window, which this script's root never is. So the windows hang off
    // a plain object instead.
    property QtObject windows: QtObject {
        property var highlight: Highlight {
            id: highlight
        }

        property var panel: Panel {
            id: panel

            onEdited: (rows, cols, padding) => {
                const t = root.panelTarget;
                const present = t && Workspace.screens.indexOf(t.output) >= 0
                    && Workspace.desktops.indexOf(t.desktop) >= 0;
                const tile = present ? Workspace.rootTile(t.output, t.desktop) : null;
                if (!tile) {
                    return;
                }
                Tiles.applyGrid(tile, rows, cols, padding);
                root.saveGrid(t.output, t.desktop, rows, cols, padding);
                root.log("grid " + rows + "x" + cols + " padding " + padding + " on " + root.gridKey(t.output, t.desktop));
            }
        }
    }

    ShortcutHandler {
        name: "WindowGridPanel"
        text: "Window Grid: Edit grid"
        sequence: "Meta+T"
        onActivated: root.togglePanel()
    }

    Component.onCompleted: {
        enforceGrids();
        log("loaded");
    }
}
