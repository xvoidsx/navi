#!/usr/bin/env bash
# hermes installer (optional — navi-extras / naviApps agents shelf)
# ( Hermes Agent by Nous Research, MIT — configured as Lain on navi )
#
# Hermes left navi's default install in the 2026-12-29 agent sweep:
# wisp is the default harness now, and hermes downloads ~120MB of
# Python plus a full dep sync — minutes on slow hardware that a fresh
# install no longer has to pay. This reuses the exact logic that used
# to run in install.sh (fetch first, never pipe-to-bash; setsid +
# 20-minute timeout for slow machines), then seeds the Lain identity
# layer the same way install.sh does when hermes is present.
set -euo pipefail
x="= = = = = hermes installer = = = = ="

HERMES_INSTALL_URL="https://raw.githubusercontent.com/NousResearch/hermes-agent/main/scripts/install.sh"

lain_src() {
    # repo checkout: scripts/installers/../../wired/lain
    # deployed navi: /usr/share/navi/wired/lain
    local cand
    cand="$(cd "$(dirname "$0")/../.." 2>/dev/null && pwd)/wired/lain"
    if [ -d "$cand" ]; then echo "$cand"; return 0; fi
    if [ -d /usr/share/navi/wired/lain ]; then
        echo /usr/share/navi/wired/lain; return 0
    fi
    return 1
}

seed_lain_layer() {
    local src
    src="$(lain_src)" || {
        echo "  WARNING: lain identity source not found — skipping identity layer"
        return 0
    }
    # Hermes-native persona: seed only if absent, never overwrite a
    # customized SOUL.md. (install.sh additionally replaces the stock
    # Hermes default on fresh provisioning; here the user explicitly
    # chose hermes, so seed-if-absent is the whole rule.)
    mkdir -p "$HOME/.hermes/memories" "$HOME/.hermes/skins" \
             "$HOME/.config/hermes/lain"
    [ -f "$HOME/.hermes/SOUL.md" ] || cp "$src/SOUL.md" "$HOME/.hermes/SOUL.md"
    for f in USER.md MEMORY.md; do
        [ -f "$HOME/.hermes/memories/$f" ] \
            || cp "$src/$f" "$HOME/.hermes/memories/$f"
    done
    cp -r "$src/." "$HOME/.config/hermes/lain/"
    if [ -f "$src/skins/nightshadeNeon.yaml" ]; then
        cp "$src/skins/nightshadeNeon.yaml" "$HOME/.hermes/skins/"
        # activate the skin without clobbering an existing choice
        cfg="$HOME/.hermes/config.yaml"
        if [ -f "$cfg" ]; then
            if ! grep -qE '^[[:space:]]*skin:' "$cfg"; then
                if grep -qE '^display:' "$cfg"; then
                    sed -i -E 's|^(display:[[:space:]]*)$|\1\n  skin: nightshadeNeon|' "$cfg"
                else
                    printf '\ndisplay:\n  skin: nightshadeNeon\n' >> "$cfg"
                fi
            fi
        else
            printf 'display:\n  skin: nightshadeNeon\n' > "$cfg"
        fi
    fi
    echo "  lain identity layer seeded (~/.hermes + ~/.config/hermes/lain)"
}

main() {
    echo "$x"; sleep 1
    if command -v hermes >/dev/null 2>&1 || [ -x "$HOME/.local/bin/hermes" ]; then
        echo "  hermes already installed"
        seed_lain_layer
        exit 0
    fi
    tmp="$(mktemp)"
    trap 'rm -f "$tmp"' EXIT
    echo "  downloading hermes installer (this one takes a while —"
    echo "  ~120MB of Python plus dependencies)..."
    curl -fsSL --connect-timeout 20 --max-time 600 \
        --retry 3 --retry-all-errors \
        -o "$tmp" "$HERMES_INSTALL_URL"
    setsid timeout -k 60 1200 bash "$tmp" --non-interactive </dev/null
    if ! command -v hermes >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/hermes" ]; then
        echo "  hermes did not land on PATH — install may have failed" >&2
        exit 1
    fi
    seed_lain_layer
    echo "  hermes installed, configured as Lain."
    echo "  run 'navi-lain' or 'hermes setup' to choose your model."
    echo "  (re-run install.sh --deploy-only to add Rina Hermes ACP to naviCode)"
}
# - - - - - |
main
