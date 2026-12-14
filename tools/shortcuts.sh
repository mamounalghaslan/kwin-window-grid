#!/bin/bash
# Lays out the arrow-key shortcuts for the window grid, and puts them back.
#
#   Meta+arrow        focus the window in that direction   (stock, moved from Meta+Alt)
#   Meta+Ctrl+arrow   move the window on the grid           (ours)
#   Meta+Alt+arrow    grow or shrink the window's span      (ours)
#   Meta+Shift+arrow  switch one virtual desktop            (stock, moved from Meta+Ctrl)
#
#   shortcuts.sh take     save the current bindings, then unbind the stock actions
#   shortcuts.sh claim    bind the window grid actions and the stock ones that move
#   shortcuts.sh restore  give the saved bindings and tile editor setting back, drop ours
set -euo pipefail

BACKUP="${XDG_STATE_HOME:-$HOME/.local/state}/kwin-window-grid/shortcuts.bak"
EDITOR_STATE="$(dirname "$BACKUP")/tileseditor.bak"

# Stock (and stale third-party) actions that sit on the keys we need.
STOCK=(
    "Edit Tiles"
    "Window Quick Tile Left"
    "Window Quick Tile Right"
    "Window Quick Tile Top"
    "Window Quick Tile Bottom"
    "Window to Next Screen"
    "Window to Previous Screen"
    "KZones: Move active window left"
    "KZones: Move active window right"
    "KZones: Move active window up"
    "KZones: Move active window down"
)

# Qt key codes: modifiers below, Left/Up/Right/Down 0x01000012..15.
META=$((0x10000000))
SHIFT=$((0x02000000))
CTRL=$((0x04000000))
ALT=$((0x08000000))
LEFT=$((0x01000012))
UP=$((0x01000013))
RIGHT=$((0x01000014))
DOWN=$((0x01000015))
declare -A OURS=(
    ["WindowGridPanel"]=$((META | 0x54))
    ["WindowGridMoveLeft"]=$((META | CTRL | LEFT))
    ["WindowGridMoveUp"]=$((META | CTRL | UP))
    ["WindowGridMoveRight"]=$((META | CTRL | RIGHT))
    ["WindowGridMoveDown"]=$((META | CTRL | DOWN))
    ["WindowGridExtendLeft"]=$((META | ALT | LEFT))
    ["WindowGridExtendUp"]=$((META | ALT | UP))
    ["WindowGridExtendRight"]=$((META | ALT | RIGHT))
    ["WindowGridExtendDown"]=$((META | ALT | DOWN))
)

# Stock actions that keep working, on other keys: the grid takes the ones
# they had, and they get the ones the grid's layout leaves free.
declare -A MOVED=(
    ["Switch Window Left"]=$((META | LEFT))
    ["Switch Window Up"]=$((META | UP))
    ["Switch Window Right"]=$((META | RIGHT))
    ["Switch Window Down"]=$((META | DOWN))
    ["Switch One Desktop to the Left"]=$((META | SHIFT | LEFT))
    ["Switch One Desktop Up"]=$((META | SHIFT | UP))
    ["Switch One Desktop to the Right"]=$((META | SHIFT | RIGHT))
    ["Switch One Desktop Down"]=$((META | SHIFT | DOWN))
)

accel() {
    busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel "$@"
}

# Prints the action's keys as busctl arguments, e.g. "1 4 268435540 0 0 0" or "0".
get_keys() {
    accel shortcutKeys as 4 kwin "$1" "" "" | sed 's/^a(ai) //'
}

# set_keys ACTION KEYS...   (KEYS in the same form get_keys prints)
set_keys() {
    local action="$1"
    shift
    # shellcheck disable=SC2086
    accel setForeignShortcutKeys "asa(ai)" 4 kwin "$action" "" "" "$@" >/dev/null
}

case "${1:-}" in
take)
    mkdir -p "$(dirname "$BACKUP")"
    if [[ ! -f "$BACKUP" ]]; then
        # Remember whether KWin's tile editor had been switched off by hand.
        kreadconfig6 --file kwinrc --group Plugins --key tileseditorEnabled >"$EDITOR_STATE"
    fi
    # Each action is saved the first time it is taken and never again, so an
    # update that takes more actions adds them without touching the rest.
    touch "$BACKUP"
    cp "$BACKUP" "$BACKUP.tmp"
    for action in "${STOCK[@]}" "${!MOVED[@]}"; do
        if ! cut -f1 "$BACKUP" | grep -qxF "$action"; then
            # A failed read must stop here, before anything is unbound.
            keys="$(get_keys "$action")"
            [[ -n "$keys" ]] || { echo "could not read the shortcut for '$action'" >&2; rm -f "$BACKUP.tmp"; exit 1; }
            printf '%s\t%s\n' "$action" "$keys" >>"$BACKUP.tmp"
        fi
    done
    mv "$BACKUP.tmp" "$BACKUP"
    for action in "${STOCK[@]}" "${!MOVED[@]}"; do
        set_keys "$action" 0
    done
    ;;
claim)
    # Everything is unbound first: a key still held by another action is refused.
    for action in "${!OURS[@]}" "${!MOVED[@]}"; do
        set_keys "$action" 0
    done
    for action in "${!OURS[@]}"; do
        set_keys "$action" 1 4 "${OURS[$action]}" 0 0 0
    done
    for action in "${!MOVED[@]}"; do
        set_keys "$action" 1 4 "${MOVED[$action]}" 0 0 0
    done
    ;;
restore)
    for action in "${!OURS[@]}"; do
        set_keys "$action" 0
        accel unregister ss kwin "$action" >/dev/null || true
    done
    for action in "${!MOVED[@]}"; do
        set_keys "$action" 0
    done
    if [[ -s "$EDITOR_STATE" ]]; then
        kwriteconfig6 --file kwinrc --group Plugins --key tileseditorEnabled "$(cat "$EDITOR_STATE")"
    else
        kwriteconfig6 --file kwinrc --group Plugins --key tileseditorEnabled --delete
    fi
    rm -f "$EDITOR_STATE"
    if [[ -f "$BACKUP" ]]; then
        while IFS=$'\t' read -r action keys; do
            # shellcheck disable=SC2086
            set_keys "$action" $keys
        done <"$BACKUP"
        rm -f "$BACKUP"
    fi
    ;;
*)
    echo "usage: $0 take|claim|restore" >&2
    exit 2
    ;;
esac
