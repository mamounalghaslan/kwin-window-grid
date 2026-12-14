import QtCore
import QtQuick
import org.kde.kwin as KWinComponents
import "../code/gridlogic.js" as Logic
import "Tiles.js" as Tiles

// The grid panel. It is an effect, not part of the script, because KWin only
// gives keyboard input to effects: a window owned by a script never gets keys.
KWinComponents.SceneEffect {
    id: effect

    // The screen being edited and the desktop it is shown on, fixed when the
    // panel opens. The grid goes on every desktop of that screen.
    property var targetScreen: null
    property var targetDesktop: null
    // Bumped on every open so the view reloads the current grid.
    property int session: 0
    // How many screens show the panel right now. KWin does not start the panel
    // while another full-screen effect runs (the slide between desktops), yet
    // `visible` reads true all the same, so this is what says it is really up.
    property int views: 0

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

    function stored(key) {
        try {
            return JSON.parse(store.value(key, "{}")) || {};
        } catch (e) {
            return {};
        }
    }

    // The target screen's grid: {rows, cols, padding, area}. The saved one if
    // there is one, else whatever the tiles show now.
    function currentGrid() {
        const tile = rootTile();
        if (!tile) {
            return null;
        }
        const area = Tiles.rootRect(tile);
        const saved = Logic.findGrid(stored("screens"), stored("grids"), targetScreen);
        if (saved) {
            return { rows: saved.rows, cols: saved.cols, padding: saved.padding, area: area };
        }
        const grid = Logic.detectGrid(Tiles.leafCells(tile), area) || { rows: 2, cols: 2 };
        return { rows: grid.rows, cols: grid.cols, padding: Math.round(tile.padding), area: area };
    }

    // Puts the grid on every desktop of the target screen and saves it for
    // the script, which restores grids KWin mangles on restart.
    function apply(rows, cols, padding) {
        if (!rootTile()) {
            return;
        }
        for (const desktop of KWinComponents.Workspace.desktops) {
            const tile = KWinComponents.Workspace.rootTile(targetScreen, desktop);
            if (tile) {
                Tiles.applyGrid(tile, rows, cols, padding);
            }
        }
        const all = stored("screens");
        all[Logic.screenKey(targetScreen)] = { rows: rows, cols: cols, padding: padding };
        store.setValue("screens", JSON.stringify(all));
    }

    function open() {
        targetScreen = screenAt(KWinComponents.Workspace.cursorPos);
        targetDesktop = KWinComponents.Workspace.currentDesktop;
        session++;
        visible = true;
        openTimer.tries = 0;
        openTimer.restart();
    }

    function close() {
        openTimer.stop();
        visible = false;
    }

    // Keeps asking until the panel is up, for the second or so that KWin
    // refuses while it animates a desktop switch.
    Timer {
        id: openTimer
        property int tries: 0
        interval: 100
        repeat: true
        onTriggered: {
            if (effect.views > 0) {
                stop();
            } else if (++tries > 20) {
                effect.close();
            } else {
                effect.visible = false;
                effect.visible = true;
            }
        }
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
        onActivated: effect.views > 0 || openTimer.running ? effect.close() : effect.open()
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
