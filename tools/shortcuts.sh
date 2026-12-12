#!/bin/bash
# Hands KWin's global shortcuts over to the window grid and back.
#   shortcuts.sh take     save the current bindings, then unbind the stock actions
#   shortcuts.sh claim    bind the window grid actions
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

# Qt key codes: Meta 0x10000000, Shift 0x02000000, Left/Up/Right/Down 0x01000012..15.
META=$((0x10000000))
SHIFT=$((0x02000000))
declare -A OURS=(
    ["WindowGridPanel"]=$((META | 0x54))
    ["WindowGridMoveLeft"]=$((META | 0x01000012))
    ["WindowGridMoveUp"]=$((META | 0x01000013))
    ["WindowGridMoveRight"]=$((META | 0x01000014))
    ["WindowGridMoveDown"]=$((META | 0x01000015))
    ["WindowGridExtendLeft"]=$((META | SHIFT | 0x01000012))
    ["WindowGridExtendUp"]=$((META | SHIFT | 0x01000013))
    ["WindowGridExtendRight"]=$((META | SHIFT | 0x01000014))
    ["WindowGridExtendDown"]=$((META | SHIFT | 0x01000015))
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
    if [[ ! -f "$BACKUP" ]]; then
        mkdir -p "$(dirname "$BACKUP")"
        : >"$BACKUP.tmp"
        for action in "${STOCK[@]}"; do
            # A failed read must stop here, before anything is unbound.
            keys="$(get_keys "$action")"
            [[ -n "$keys" ]] || { echo "could not read the shortcut for '$action'" >&2; exit 1; }
            printf '%s\t%s\n' "$action" "$keys" >>"$BACKUP.tmp"
        done
        mv "$BACKUP.tmp" "$BACKUP"
        # Remember whether KWin's tile editor had been switched off by hand.
        kreadconfig6 --file kwinrc --group Plugins --key tileseditorEnabled >"$EDITOR_STATE"
    fi
    for action in "${STOCK[@]}"; do
        set_keys "$action" 0
    done
    ;;
claim)
    for action in "${!OURS[@]}"; do
        set_keys "$action" 1 4 "${OURS[$action]}" 0 0 0
    done
    ;;
restore)
    for action in "${!OURS[@]}"; do
        set_keys "$action" 0
        accel unregister ss kwin "$action" >/dev/null || true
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
