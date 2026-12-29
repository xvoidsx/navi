#!/usr/bin/env bash
# antigravity installer (optional — navi-extras / naviApps agents shelf)
# ( Antigravity is Google's agent-first CLI assistant, `agy` —
#   https://antigravity.google )
# Fetch first, never pipe-to-bash (navi rule).
set -euo pipefail
x="= = = = = antigravity installer = = = = ="

main() {
    echo "$x"; sleep 1
    if command -v agy >/dev/null 2>&1; then
        echo "  antigravity already installed at $(command -v agy)"
        exit 0
    fi
    tmp="$(mktemp)"
    trap 'rm -f "$tmp"' EXIT
    echo "  downloading antigravity installer..."
    curl -fsSL --connect-timeout 20 --max-time 600 \
        --retry 3 --retry-all-errors \
        -o "$tmp" https://antigravity.google/cli/install.sh
    bash "$tmp" </dev/null
    command -v agy >/dev/null 2>&1 || [ -x "$HOME/.local/bin/agy" ] \
        || { echo "  agy did not land on PATH — install may have failed" >&2; exit 1; }
    echo "  antigravity installed (agy)."
}
# - - - - - |
main
