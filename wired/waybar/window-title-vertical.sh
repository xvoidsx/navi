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
# mode. Re-emits on sway window events (focus, title, new, close); no
# polling.
#
# The title is capped at 20 characters (about 220px at the rail's 9px
# font) so a long browser-tab title can't push the clock off the rail.
# Longer titles truncate with an ellipsis. The full title lives in the
# tooltip. When nothing is focused, the module goes blank.

import json
import subprocess
import sys

MAX_CHARS = 20


def run(*args):
    try:
        p = subprocess.run(list(args), capture_output=True, text=True, timeout=8)
    except Exception:
        return None
    if p.returncode != 0:
        return None
    return p.stdout


def focused_title():
    """Walk the sway tree and return the focused leaf's title, or ''."""
    out = run("swaymsg", "-t", "get_tree")
    if not out:
        return ""
    try:
        tree = json.loads(out)
    except Exception:
        return ""
    # Depth-first search for the focused node. The tree nests outputs ->
    # workspaces -> containers -> windows; the focused leaf carries the
    # title in `name`.
    stack = [tree]
    while stack:
        node = stack.pop()
        if not isinstance(node, dict):
            continue
        if node.get("focused"):
            name = node.get("name") or ""
            return name.strip()
        for child in node.get("nodes", []) or []:
            stack.append(child)
        for child in node.get("floating_nodes", []) or []:
            stack.append(child)
    return ""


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
    emit(focused_title())
    # Subscribe to window events; every event re-queries the tree and
    # re-emits, so the title follows focus, retitles, opens and closes.
    try:
        proc = subprocess.Popen(
            ["swaymsg", "-t", "subscribe", '["window"]'],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
        )
    except Exception:
        return
    for _line in proc.stdout:
        emit(focused_title())
    proc.wait()


if __name__ == "__main__":
    main()
