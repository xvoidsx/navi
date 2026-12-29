#!/usr/bin/env bash
# navi-Q
# opens up your persistent agent or terminal which can be put away and brought back with a keybind
# binds: alt+A ( agent ), alt+shift+A ( terminal )
# uses the scratchpad functionality from sway
set -u
# pi ships its own node under a versioned dir; resolve it without hardcoding the version
_pi_node_dir="$(ls -d "$HOME"/.local/share/pi-node/node-v*-linux-x64 2>/dev/null | sort -V | tail -n 1)"
if [ -n "$_pi_node_dir" ]; then
    PATH="$_pi_node_dir/bin:$PATH"
fi
unset _pi_node_dir
export PATH="$HOME/.local/bin:$HOME/.opencode/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
# - - agents - -
PI="pi"
OMP="omp"
OC="opencode"
G="goose"
H="hermes"
CX="codex"
# - - - - - - - 
APP_ID="navi-Q"

case "${1:-}" in
    agent)
        # default agent, chosen in the agent center (~/.config/navi/default-agent).
        # wisp ("Lain" — xvoidsx's harness, persona seeded at
        # ~/.wisp/agent/SOUL.md, sitegeist builtin, LFM3 by default) is
        # navi's default; hermes (optional — only when its binary is
        # present; the navi-lain wrapper ships regardless), then
        # opencode, are the fallbacks.
        # the user's explicit choice always wins.
        _qa="$(cat "$HOME/.config/navi/default-agent" 2>/dev/null)"
        case "$_qa" in
            hermes)
                # Hermes presents as Lain in navi — launch via the navi-lain
                # wrapper (banner, identity layer) not the raw binary.
                # Hermes is optional: if it isn't installed, fall back to
                # opencode instead of launching a wrapper that exits 127.
                if command -v hermes >/dev/null 2>&1 && command -v navi-lain >/dev/null 2>&1; then COMMAND=("navi-lain");
                elif command -v hermes >/dev/null 2>&1; then COMMAND=("hermes");
                else COMMAND=("$OC"); fi ;;
            wisp|pi|omp|opencode|codex|agy|crush|goose|openclaw|muse|aider|kilo|copilot|kimi|claude|gemini) COMMAND=("$_qa") ;;
            *) if command -v wisp >/dev/null 2>&1; then COMMAND=("wisp");
               elif command -v hermes >/dev/null 2>&1 && command -v navi-lain >/dev/null 2>&1; then COMMAND=("navi-lain");
               elif command -v hermes >/dev/null 2>&1; then COMMAND=("hermes");
               else COMMAND=("$OC"); fi ;;
        esac
        unset _qa
        ;;

    terminal)
        COMMAND=("${SHELL:-/bin/bash}")
        ;;

    *)
        echo "Usage: navi-Q {agent|terminal}"
        exit 1
        ;;
esac

# If the quake terminal already exists, toggle it.
if swaymsg -t get_tree | grep -q "\"app_id\": \"$APP_ID-$1\""; then
    swaymsg "[app_id=\"$APP_ID-$1\"] scratchpad show"
    exit 0
fi

WINDOW_ID="$APP_ID-$1"

# Spawn the requested surface.
alacritty \
    --class "$WINDOW_ID" \
    --title "$WINDOW_ID" \
    --working-directory "$HOME" \
    -e "${COMMAND[@]}" &

# Give Wayland/Sway a moment to create the surface.
for _ in {1..100}; do
    if swaymsg -t get_tree | grep -q "\"app_id\": \"$WINDOW_ID\""; then
        break
    fi
    sleep 0.05
done

# Turn it into the quake surface.
swaymsg "[app_id=\"$WINDOW_ID\"] floating enable"
swaymsg "[app_id=\"$WINDOW_ID\"] border none"
swaymsg "[app_id=\"$WINDOW_ID\"] resize set width 100 ppt height 40 ppt"
swaymsg "[app_id=\"$WINDOW_ID\"] move position 0 0"

# Put it away until summoned.
swaymsg "[app_id=\"$WINDOW_ID\"] move scratchpad"

# And summon it.
swaymsg "[app_id=\"$WINDOW_ID\"] scratchpad show"
