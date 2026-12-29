#!/usr/bin/env bash
# hermes installer — shim. The canonical optional installer lives at
# scripts/installers/hermes-installer.sh (navi-extras / naviApps);
# hermes left the default install in the 2026-12-29 agent sweep.
exec bash "$(dirname "$0")/../hermes-installer.sh" "$@"
