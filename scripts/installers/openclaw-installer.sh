#!/usr/bin/env bash
# openclaw installer (optional — navi-extras / naviApps agents shelf)
# ( OpenClaw is a self-hosted open-source AI agent that lives in your
#   chats — https://openclaw.ai )
# Fetch first, never pipe-to-bash (navi rule). --no-onboard keeps the
# install non-interactive; onboarding is the user's to run after.
set -euo pipefail
x="= = = = = openclaw installer = = = = ="

main() {
    echo "$x"; sleep 1
    if command -v openclaw >/dev/null 2>&1; then
        echo "  openclaw already installed at $(command -v openclaw)"
        exit 0
    fi
    tmp="$(mktemp)"
    trap 'rm -f "$tmp"' EXIT
    echo "  downloading openclaw installer..."
    curl -fsSL --connect-timeout 20 --max-time 600 \
        --retry 3 --retry-all-errors \
        -o "$tmp" https://openclaw.ai/install.sh
    bash "$tmp" --no-prompt --no-onboard </dev/null
    command -v openclaw >/dev/null 2>&1 \
        || { echo "  openclaw did not land on PATH — install may have failed" >&2; exit 1; }
    echo "  openclaw installed. Run 'openclaw onboard' when you're ready."
}
# - - - - - |
main
