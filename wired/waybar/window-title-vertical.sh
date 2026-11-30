#!/usr/bin/env python3
# window-title-vertical.sh — waybar custom/window-title module source.
#
# Named .sh so install.sh's `find ... -name '*.sh' -exec chmod 0755` picks
# it up on deploy; the content is python3, for the JSON parsing.
#
# Long-running: prints one waybar-JSON object per line — the focused
# window's title, stacked one character per line so it reads top to
# bottom down the vertical rail, filling the gap between the workspaces
# and the clock the way the window title sits beside them in horizontal
# mode. Emits only when the title changes.
#
# Polls `swaymsg -t get_tree` every 0.5s. An earlier version subscribed
# to sway window events, but `swaymsg -t subscribe` block-buffers its
# output when piped, so after the first couple of events the stream went
# quiet and the title froze — polling is the reliable shape here.
# The title is the DEEPEST focused node: sway marks the focused output,
# workspace, container and window all `focused`, so the first focused
# node found can be a container, not the window. A real window is a
# `con`/`floating_con` with a pid; anything else (workspace, output)
# means nothing is focused and the module goes blank.
#
# The title is capped at 20 characters (about 243px at the rail's 10px
# font) so a long browser-tab title can't push the clock off the rail.
# Longer titles truncate with an ellipsis. The full title lives in the
# tooltip. When nothing is focused, the module goes blank.

import json
import subprocess
import sys
import time

MAX_CHARS = 20
POLL_INTERVAL = 0.5


def run(*args):
    try:
        p = subprocess.run(list(args), capture_output=True, text=True, timeout=8)
    except Exception:
        return None
    if p.returncode != 0:
        return None
    return p.stdout


def find_focused(node, depth=0):
    """Return (deepest focused node, its depth)."""
    if not isinstance(node, dict):
        return None, -1
    best = None
    best_depth = -1
    if node.get("focused"):
        best = node
        best_depth = depth
    children = (node.get("nodes") or []) + (node.get("floating_nodes") or [])
    for child in children:
        cand, cand_depth = find_focused(child, depth + 1)
        if cand is not None and cand_depth > best_depth:
            best = cand
            best_depth = cand_depth
    return best, best_depth


def focused_title():
    """Return the focused window's title, or '' when nothing is focused."""
    out = run("swaymsg", "-t", "get_tree")
    if not out:
        return ""
    try:
        tree = json.loads(out)
    except Exception:
        return ""
    node, _depth = find_focused(tree)
    if node is None:
        return ""
    # A real window is a con/floating_con with a pid. A focused workspace
    # or output is not a window — its name would be a workspace number or
    # an output name, not a title.
    if node.get("type") not in ("con", "floating_con"):
        return ""
    if node.get("pid") is None and node.get("app_id") is None:
        return ""
    return (node.get("name") or "").strip()


def emit(title):
    """Print one waybar-JSON object: the title stacked a char per line."""
    full = title
    if len(title) > MAX_CHARS:
        title = title[: MAX_CHARS - 1] + "…"
    stacked = "\n".join(title) if title else ""
    obj = {"text": stacked, "tooltip": full, "class": "window-title"}
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


def main():
    last = None
    while True:
        title = focused_title()
        if title != last:
            emit(title)
            last = title
        time.sleep(POLL_INTERVAL)


if __name__ == "__main__":
    main()
