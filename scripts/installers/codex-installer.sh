#!/usr/bin/env bash
# codex installer (optional — navi-extras / naviApps agents shelf)
# ( Codex is OpenAI's open-source terminal coding agent —
#   https://github.com/openai/codex )
# Fetch first, never pipe-to-bash (navi rule).
set -euo pipefail
x="= = = = = codex installer = = = = ="

main() {
    echo "$x"; sleep 1
    if command -v codex >/dev/null 2>&1; then
        echo "  codex already installed at $(command -v codex)"
        exit 0
    fi
    tmp="$(mktemp)"
    trap 'rm -f "$tmp"' EXIT
    echo "  downloading codex installer..."
    curl -fsSL --connect-timeout 20 --max-time 600 \
        --retry 3 --retry-all-errors \
        -o "$tmp" https://chatgpt.com/codex/install.sh
    bash "$tmp" </dev/null
    command -v codex >/dev/null 2>&1 || [ -x "$HOME/.local/bin/codex" ] \
        || { echo "  codex did not land on PATH — install may have failed" >&2; exit 1; }
    echo "  codex installed."
}
# - - - - - |
main
