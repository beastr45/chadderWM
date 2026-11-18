#!/bin/sh
# rofi front-end for chadwm workspaces. Reads the table the WM publishes and
# sends one fsignal per invocation. Needs jq and rofi.
#   workspace-menu.sh [switch|send|add|manage]
J="${XDG_RUNTIME_DIR:-/tmp}/chadwm/workspaces.json"
ROFI_CFG="$HOME/.config/chadwm/rofi/config.rasi"
sig() { xsetroot -name "fsignal:$*"; }

[ -r "$J" ] || { echo "workspace-menu: $J not found (is chadwm running?)" >&2; exit 1; }

pick() { # $1 = prompt; prints the chosen workspace id
    row=$(jq -r '.workspaces[] | "\(.id)\t\(.name)  [\(.state)]  \(.windows)w"' "$J" |
        rofi -dmenu -i -p "$1" -config "$ROFI_CFG") || return 1
    id=${row%%	*}
    [ -n "$id" ] || return 1
    printf '%s\n' "$id"
}

case "${1:-switch}" in
switch) id=$(pick workspace) && sig "workspace_switch ui $id" ;;
send)   id=$(pick "send to") && sig "workspace_send ui $id" ;;
add)    id=$(pick "share into") && sig "workspace_add ui $id" ;;
manage)
    act=$(printf 'new\nsend and follow\nshare into\nremove from\n' |
        rofi -dmenu -i -p workspace -config "$ROFI_CFG") || exit 0
    case "$act" in
    new)                sig "workspace_new" ;;
    "send and follow")  id=$(pick "send to") && sig "workspace_carry ui $id" ;;
    "share into")       id=$(pick "share into") && sig "workspace_add ui $id" ;;
    "remove from")      id=$(pick "remove from") && sig "workspace_remove ui $id" ;;
    esac ;;
*) echo "usage: $0 [switch|send|add|manage]" >&2; exit 1 ;;
esac
