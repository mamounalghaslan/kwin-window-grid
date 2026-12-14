import QtCore
import QtQuick
import org.kde.kwin
import "../code/gridlogic.js" as Logic
import "Tiles.js" as Tiles

Item {
    id: root

    // kwriteconfig6 --file kwinrc --group Script-kwin-window-grid --key debug true
    property bool debug: KWin.readConfig("debug", false)
    // window internalId -> {output, span, rect, time}: where we last placed it.
    property var spans: ({})
    // Grids that could not be built on a screen, so they are not retried forever.
    property var gaveUp: ({})
    // The window drag in progress: {window, capturing, output, desktop, span}.
    property var drag: null
    // A span waiting for KWin to finish its own drop handling.
    property var pendingPlace: null

    function log(message) {
        if (debug) {
            console.info("kwin-window-grid: " + message);
        }
    }

    // ---- grid storage -------------------------------------------------

    // KWin saves the tile tree itself, but on load it forces every tile to at
    // least 15 % of the screen, which mangles grids finer than 6 cells. So the
    // grids are kept here too and re-applied when they don't match.
    //
    // There is one grid per monitor, the same on every virtual desktop, kept
    // under "screens" by monitor model. "grids" is the older per-desktop
    // format; it is only read, as a starting value for a monitor that has
    // nothing under "screens" yet.
    Settings {
        id: store
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/kwin-window-gridrc"
        category: "Grids"
    }

    // Written by the panel effect too; read afresh every time.
    function stored(key) {
        try {
            return JSON.parse(store.value(key, "{}")) || {};
        } catch (e) {
            return {};
        }
    }

    // Makes every desktop of every monitor carry that monitor's grid.
    function enforceGrids(reason) {
        const saved = stored("screens");
        const legacy = stored("grids");
        let adopted = false;
        const restored = [];
        for (const output of Workspace.screens) {
            const grid = Logic.findGrid(saved, legacy, output);
            if (!grid) {
                continue;
            }
            const key = Logic.screenKey(output);
            if (!saved[key]) {
                saved[key] = grid;
                adopted = true;
            }
            const label = grid.cols + "x" + grid.rows + " on " + output.name;
            let count = 0;
            for (const desktop of Workspace.desktops) {
                const tile = Workspace.rootTile(output, desktop);
                const attempt = key + "|" + desktop.id + "|" + grid.rows + "x" + grid.cols;
                if (!tile || gaveUp[attempt]) {
                    continue;
                }
                const matches = () => {
                    const now = Logic.detectGrid(Tiles.leafCells(tile), Tiles.rootRect(tile));
                    return !!now && now.rows === grid.rows && now.cols === grid.cols;
                };
                if (matches() && tile.padding === grid.padding) {
                    continue;
                }
                Tiles.applyGrid(tile, grid.rows, grid.cols, grid.padding);
                if (matches()) {
                    count++;
                } else {
                    gaveUp[attempt] = true;
                    console.warn("kwin-window-grid: could not build " + label + ", desktop " + desktop.name);
                }
            }
            if (count) {
                restored.push(label + " (" + count + (count === 1 ? " desktop)" : " desktops)"));
            }
        }
        if (adopted) {
            store.setValue("screens", JSON.stringify(saved));
        }
        if (restored.length) {
            console.info("kwin-window-grid: restored " + restored.join(", ") + " after " + reason);
        }
    }

    // KWin may still be loading its own tile layout when a screen or desktop
    // appears, so the grids are checked at once and again a moment later.
    function gridsMayHaveChanged(reason) {
        enforceGrids(reason);
        recheckTimer.reason = reason;
        recheckTimer.restart();
    }

    Timer {
        id: recheckTimer
        property string reason: ""
        interval: 1500
        onTriggered: root.enforceGrids(reason)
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

    // A window the grid may move and resize, were it not maximized.
    function isOrdinary(window) {
        return !!window && !window.deleted && !window.outline && !window.specialWindow
            && window.moveable && window.resizeable && !window.fullScreen;
    }

    function canPlace(window) {
        return isOrdinary(window) && window.maximizeMode === 0;
    }

    function forget(window) {
        if (spans[windowKey(window)]) {
            delete spans[windowKey(window)];
            log("forgot " + window.resourceClass);
        }
    }

    // The remembered span, if the window is still on the screen we put it on.
    // The desktop does not matter: a screen has the same grid on all of them.
    function memory(window) {
        const m = spans[windowKey(window)];
        if (!m) {
            return null;
        }
        if (m.output !== window.output) {
            forget(window);
            return null;
        }
        return m;
    }

    function remember(window, output, span, rect) {
        spans[windowKey(window)] = { output: output, span: span, rect: rect, time: Date.now() };
    }

    function sameRect(a, b) {
        return a.x === b.x && a.y === b.y && a.width === b.width && a.height === b.height;
    }

    // The span grown, if need be, until the window's minimum size fits in it.
    // Without this a window that cannot shrink to its cells would hang over
    // its neighbours while the remembered span said otherwise.
    function fit(window, info, span) {
        return Logic.fitSpan(info.cells, span,
                             { width: window.minSize.width, height: window.minSize.height },
                             info.padding, info.root);
    }

    function place(window, output, desktop, requested) {
        const info = cellsFor(output, desktop);
        if (!info.cells[requested.anchor] || !info.cells[requested.end]) {
            return false;
        }
        const span = fit(window, info, requested);
        const r = Logic.spanRect(info.cells, span, info.padding, info.root);
        // Recorded first: moving the window fires signals that consult it.
        remember(window, output, span, r);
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

    // ---- keyboard -----------------------------------------------------

    // The active window and its span, ready to be moved or extended. Returns
    // null when the key press was used up putting the window onto the grid.
    function keyboardTarget() {
        const window = Workspace.activeWindow;
        if (!isOrdinary(window)) {
            return null;
        }
        const desktop = Workspace.currentDesktop;
        const info = cellsFor(window.output, desktop);
        if (!info.cells.length) {
            return null;
        }
        if (window.maximizeMode !== 0) {
            // A maximized window fills the screen, so it comes down onto the
            // whole grid; the next key press takes it from there.
            window.setMaximize(false, false);
            place(window, window.output, desktop, Logic.spanForRect(info.cells, info.root, info.padding, info.root));
            return null;
        }
        const m = memory(window);
        // A remembered span only counts while the grid is the one it was made
        // on: the same cells must still give the same rectangle.
        if (m && info.cells[m.span.anchor] && info.cells[m.span.end]
                && sameRect(Logic.spanRect(info.cells, m.span, info.padding, info.root), m.rect)) {
            return { window: window, span: m.span, info: info };
        }
        // Not on the grid as far as we know: take the cells closest to where
        // the window is and to the size it has.
        const now = Tiles.plainRect(window.frameGeometry);
        const span = fit(window, info, Logic.spanForRect(info.cells, now, info.padding, info.root));
        const target = Logic.spanRect(info.cells, span, info.padding, info.root);
        if (Logic.sitsIn(now, target)) {
            // It already fills those cells (placed before a restart, or lined
            // up by hand), so this key press can act on it straight away.
            remember(window, window.output, span, target);
            return { window: window, span: span, info: info };
        }
        place(window, window.output, desktop, span);
        return null;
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
        // At the grid's edge. While the window can still get smaller, the arrow
        // pulls its far side in; it keeps that size when it moves away again.
        const shrunk = Logic.shrinkSpan(t.info.cells, t.span, dir);
        if (shrunk) {
            const fitted = fit(t.window, t.info, shrunk);
            if (fitted.anchor === shrunk.anchor && fitted.end === shrunk.end) {
                place(t.window, t.window.output, Workspace.currentDesktop, shrunk);
                return;
            }
        }
        // It cannot shrink any further: carry on to the screen in that
        // direction, if any, into the cells closest to the size it has now.
        const screens = Workspace.screens;
        const rects = screens.map(s => Tiles.plainRect(s.geometry));
        const next = Logic.neighbor(rects, screens.indexOf(t.window.output), dir);
        if (next < 0) {
            return;
        }
        const info = cellsFor(screens[next], Workspace.currentDesktop);
        const entry = Logic.entryRect(Tiles.plainRect(t.window.frameGeometry), info.root, dir);
        const span = Logic.spanForRect(info.cells, entry, info.padding, info.root);
        if (span) {
            place(t.window, screens[next], Workspace.currentDesktop, span);
        }
    }

    function extendWindow(dir) {
        const t = keyboardTarget();
        if (!t) {
            return;
        }
        const extended = Logic.extendSpan(t.info.cells, t.span, dir);
        // A step that would make the span smaller than the window can get is
        // ignored, so the span never claims a size the window does not have.
        const fitted = fit(t.window, t.info, extended);
        const fits = fitted.anchor === extended.anchor && fitted.end === extended.end;
        if (extended.end !== t.span.end && fits) {
            place(t.window, t.window.output, Workspace.currentDesktop, extended);
        }
    }

    ShortcutHandler {
        name: "WindowGridMoveLeft"
        text: "Window Grid: Move window left"
        sequence: "Meta+Ctrl+Left"
        onActivated: root.moveWindow("left")
    }
    ShortcutHandler {
        name: "WindowGridMoveRight"
        text: "Window Grid: Move window right"
        sequence: "Meta+Ctrl+Right"
        onActivated: root.moveWindow("right")
    }
    ShortcutHandler {
        name: "WindowGridMoveUp"
        text: "Window Grid: Move window up"
        sequence: "Meta+Ctrl+Up"
        onActivated: root.moveWindow("up")
    }
    ShortcutHandler {
        name: "WindowGridMoveDown"
        text: "Window Grid: Move window down"
        sequence: "Meta+Ctrl+Down"
        onActivated: root.moveWindow("down")
    }
    ShortcutHandler {
        name: "WindowGridExtendLeft"
        text: "Window Grid: Extend window left"
        sequence: "Meta+Alt+Left"
        onActivated: root.extendWindow("left")
    }
    ShortcutHandler {
        name: "WindowGridExtendRight"
        text: "Window Grid: Extend window right"
        sequence: "Meta+Alt+Right"
        onActivated: root.extendWindow("right")
    }
    ShortcutHandler {
        name: "WindowGridExtendUp"
        text: "Window Grid: Extend window up"
        sequence: "Meta+Alt+Up"
        onActivated: root.extendWindow("up")
    }
    ShortcutHandler {
        name: "WindowGridExtendDown"
        text: "Window Grid: Extend window down"
        sequence: "Meta+Alt+Down"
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
        // Show what the window will really get, minimum size included.
        highlight.show(Logic.spanRect(info.cells, fit(drag.window, info, drag.span), info.padding, info.root));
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
            place(window, m.output, Workspace.currentDesktop, m.span);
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
            root.gridsMayHaveChanged("a screen change");
        }

        function onCurrentDesktopChanged() {
            root.stopCapture();
            root.enforceGrids("a desktop switch");
        }

        function onDesktopsChanged() {
            root.gridsMayHaveChanged("a desktop change");
        }
    }

    // A Window whose parent is an Item stays hidden until that Item is itself
    // in a window, which this script's root never is. So the windows hang off
    // a plain object instead.
    property QtObject windows: QtObject {
        property var highlight: Highlight {
            id: highlight
        }
    }

    Component.onCompleted: {
        gridsMayHaveChanged("start");
        log("loaded");
    }
}
