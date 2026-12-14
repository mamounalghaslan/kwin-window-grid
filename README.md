# kwin-window-grid

A KWin script and a small companion effect for Plasma 6 (Wayland) that replace the
freeform tile editor with a plain grid, and let one window cover several cells.

- **Meta+T** dims the screen under the cursor and shows a small panel: columns,
  rows and padding. Every monitor has its own grid, the same on all virtual
  desktops; it follows the monitor to whichever port it is plugged into.
- **Shift-drag** a window: the cell under the cursor when Shift goes down is the
  start, the cell under the cursor now is the end, and the window fills the
  rectangle between them when you drop it. Release Shift before dropping to cancel.
- **Meta+Ctrl+arrow** moves the active window one cell, keeping its span. Against the
  edge of the grid, the same arrow shrinks the window towards that edge one cell at
  a time; it keeps the smaller size when it moves away again. Once it cannot shrink
  any further, the arrow carries it on to the next screen, into the cells closest
  to the size it has.
- **Meta+Alt+arrow** grows or shrinks the span by one row or column.

Ctrl "controls" a window and Alt "alters" it. The plain arrows are left for looking
around: **Meta+arrow** focuses the window in that direction, on any screen, and
**Meta+Shift+arrow** switches virtual desktop. Both are KWin's own actions, moved
to these keys by the installer.

A window that is not on the grid yet is first put onto it: the first Meta+Ctrl+arrow
or Meta+Alt+arrow gives it the cells closest to where it is and to the size it has,
and the next one moves or resizes it. A window that already fills its cells (after
a restart, say) moves at once. A maximized window comes down onto the whole grid.

A placed window is an ordinary window: moving it by hand keeps its size.
Fullscreen windows are left alone.

Tested on KWin 6.8.

## Install

```sh
make install
```

This installs the script and the panel effect, turns off KWin's own tile editor,
and lays the shortcuts out like this:

| Shortcut | Before | After |
|---|---|---|
| Meta+T | Toggle Tiles Editor | Edit grid |
| Meta+arrow | Quick Tile to a screen half | Focus the window in that direction |
| Meta+Ctrl+arrow | Switch one virtual desktop | Move window on the grid |
| Meta+Alt+arrow | Focus the window in that direction | Shrink/grow span |
| Meta+Shift+arrow | Window to previous/next screen (Left/Right) | Switch one virtual desktop |

Quick tiling and "window to previous/next screen" end up without a shortcut; the
grid does both. The previous bindings are saved in
`~/.local/state/kwin-window-grid/shortcuts.bak`. `make uninstall` puts them back,
re-enables the tile editor and removes both parts.

If an update changes the shortcuts, `make shortcuts` lays them out again.

After changing any file run `make upgrade`, then log out and back in:
KWin keeps the version it already loaded in memory.

## Limits

- Columns and rows: 1–100, and never so many that a cell would be under 60 px.
  Padding: 0–100 px.
- A monitor that has never been given a grid keeps KWin's default three-column
  layout until you set one.
- Changing the grid does not move windows that are already placed; the next
  Meta+Ctrl+arrow puts such a window onto the new grid.
- A window that cannot shrink to its cells gets a span grown to its minimum size,
  and Meta+Alt+arrow will not shrink it below that.

## How it works

There are two parts. `package/` is a KWin script that does the window placement:
Shift-drag, the keyboard shortcuts and restoring grids. `effect/` is a KWin effect
that shows the Meta+T panel. The panel has to be an effect because KWin only
delivers keyboard input to effects; a window opened by a script never gets keys.
`make build` copies the shared grid code into the effect's package.

The grid is KWin's own tile layout, rewritten into equal cells on every virtual
desktop of the monitor. The script also keeps each monitor's grid in
`~/.config/kwin-window-gridrc` (under `screens`, by maker and model), because KWin
refuses tiles smaller than 15 % of the screen when it loads its saved layout. The
script puts the grids back at startup, when a monitor or a virtual desktop is
added, and on every desktop switch, and says so in the journal
(`journalctl --user -b | grep kwin-window-grid`).

Earlier versions kept one grid per port and virtual desktop, under `grids`. That
entry is left alone; a monitor with nothing under `screens` starts with the grid
that was set last on its port.

KWin does not tell scripts about modifier keys. While a window is being dragged,
holding Shift makes KWin show its tile outline, and the script can see that
outline window appear and disappear. That is the Shift signal. KWin shows the same
outline when a window is dragged near the left, right or top edge of the screen
(edge snapping), so an outline that appears there is not taken as Shift unless it
is still showing after the cursor has moved away from the edge.

Set `debug=true` under `[Script-kwin-window-grid]` in `~/.config/kwinrc` to log
what the script does to the journal (`journalctl --user -f | grep kwin-window-grid`).

## Development

```sh
make test
```

runs the tests for the grid arithmetic in `package/contents/code/gridlogic.js`.

Do not try a half-working effect in your own session. KWin 6.8 crashes when an
effect whose QML failed to load is unloaded. Start a throwaway compositor instead:

```sh
dbus-run-session kwin_wayland --virtual --socket wayland-test
```

with `XDG_CONFIG_HOME` and `XDG_DATA_HOME` pointing at scratch directories that hold
a copy of the packages.

## License

GPL-2.0-or-later. See [LICENSE](LICENSE).
