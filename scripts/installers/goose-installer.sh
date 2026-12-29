#!/usr/bin/env bash
# goose installer (optional — navi-extras / naviApps agents shelf)
# ( goose is the Linux Foundation Agentic AI Foundation's open-source
#   agent, ex-Block — https://github.com/aaif-goose/goose )
#
# Goose left navi's default install in the 2026-12-29 agent sweep
# (wisp/omp/opencode ship by default, herdr is the runtime). This is
# the exact install logic that used to run in install.sh: pinned
# release (never float on the moving `stable` tag), musl variant
# (fully static, sidesteps libssl), CONFIGURE=false (first-run
# `goose configure` happens at user-invocation time). The script
# unpacks a .tar.bz2, so bzip2 must be present (it is, in navi PKGS).
set -euo pipefail
x="= = = = = goose installer = = = = ="

PRIV="sudo"
command -v doas >/dev/null 2>&1 && PRIV="doas"
GOOSE_VERSION="v1.50.1"
GOOSE_URL="https://github.com/aaif-goose/goose/releases/download/${GOOSE_VERSION}/download_cli.sh"

main() {
    echo "$x"; sleep 1
    if [ -x /usr/bin/goose ]; then
        echo "  goose already installed at /usr/bin/goose"
        exit 0
    fi
    tmp="$(mktemp)"
    trap 'rm -f "$tmp"' EXIT
    echo "  downloading goose ${GOOSE_VERSION} installer..."
    curl -fsSL --connect-timeout 20 --max-time 600 \
        --retry 3 --retry-all-errors \
        -o "$tmp" "$GOOSE_URL"
    echo "  installing goose ${GOOSE_VERSION} -> /usr/bin/goose..."
    $PRIV setsid timeout -k 30 300 env GOOSE_BIN_DIR=/usr/bin \
        GOOSE_VERSION="$GOOSE_VERSION" GOOSE_LINUX_VARIANT=musl \
        CONFIGURE=false bash "$tmp" </dev/null
    [ -x /usr/bin/goose ] \
        || { echo "  goose did not land in /usr/bin — install may have failed" >&2; exit 1; }
    echo "  goose ${GOOSE_VERSION} installed. Run 'goose configure' to set it up."
    echo "  (the goose/herdr awareness plugin deploys on the next navi-update)"
}
# - - - - - |
main
