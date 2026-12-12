import QtCore
import QtQuick
import org.kde.kwin as KWinComponents
import "../code/gridlogic.js" as Logic
import "Tiles.js" as Tiles

// The grid panel. It is an effect, not part of the script, because KWin only
// gives keyboard input to effects: a window owned by a script never gets keys.
KWinComponents.SceneEffect {
    id: effect

    // The screen and desktop being edited, fixed when the panel opens.
    property var targetScreen: null
    property var targetDesktop: null
    // Bumped on every open so the view reloads the current grid.
    property int session: 0

    function screenAt(pos) {
        for (const screen of KWinComponents.Workspace.screens) {
            const g = screen.geometry;
            if (pos.x >= g.x && pos.x < g.x + g.width && pos.y >= g.y && pos.y < g.y + g.height) {
                return screen;
            }
        }
        return KWinComponents.Workspace.activeScreen;
    }

    function rootTile() {
        const present = targetScreen && targetDesktop
            && KWinComponents.Workspace.screens.indexOf(targetScreen) >= 0
            && KWinComponents.Workspace.desktops.indexOf(targetDesktop) >= 0;
        return present ? KWinComponents.Workspace.rootTile(targetScreen, targetDesktop) : null;
    }

    // The grid on the target now: {rows, cols, padding, area}.
    function currentGrid() {
        const tile = rootTile();
        if (!tile) {
            return null;
        }
        const area = Tiles.rootRect(tile);
        const grid = Logic.detectGrid(Tiles.leafCells(tile), area) || { rows: 2, cols: 2 };
        return { rows: grid.rows, cols: grid.cols, padding: Math.round(tile.padding), area: area };
    }

    function apply(rows, cols, padding) {
        const tile = rootTile();
        if (!tile) {
            return;
        }
        Tiles.applyGrid(tile, rows, cols, padding);
        // Kept for the script, which restores grids KWin mangles on restart.
        let all = {};
        try {
            all = JSON.parse(store.value("grids", "{}")) || {};
        } catch (e) {
            all = {};
        }
        all[targetScreen.name + "|" + targetDesktop.id] = { rows: rows, cols: cols, padding: padding };
        store.setValue("grids", JSON.stringify(all));
    }

    function open() {
        targetScreen = screenAt(KWinComponents.Workspace.cursorPos);
        targetDesktop = KWinComponents.Workspace.currentDesktop;
        session++;
        visible = true;
    }

    function close() {
        visible = false;
    }

    delegate: PanelView {
        panel: effect
    }

    Settings {
        id: store
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/kwin-window-gridrc"
        category: "Grids"
    }

    KWinComponents.ShortcutHandler {
        name: "WindowGridPanel"
        text: "Window Grid: Edit grid"
        sequence: "Meta+T"
        onActivated: effect.visible ? effect.close() : effect.open()
    }

    Connections {
        target: KWinComponents.Workspace

        function onCurrentDesktopChanged() {
            effect.close();
        }

        function onScreensChanged() {
            effect.close();
        }
    }
}
