#!/usr/bin/env bash
# navi-saisei-default-setup.sh — provision saisei-abliterated, navi's
# default local model, idempotently. The manual/repair path for what
# install.sh + navi-saisei-pull.service do automatically.
#
# saisei-abliterated:latest is the heretic-abliterated LFM3 1.7B cut
# (xxvoidsxx/LFM3-1.7B-Heretic-Abliterated-GGUF on Hugging Face, Q4_K_M)
# created from wired/lain/Modelfile.saisei-abliterated: 32k context,
# 4096 max predict, temperature 0.1. It is wisp's seeded default brain
# on fresh installs. A user-aligned model is an abliterated model — in
# line with its human; the stock originals stay on the shelf.
#
# What it does, in order:
#   1. Modelfile: refresh ~/.wisp/agent/Modelfile.saisei-abliterated
#      from the tree (navi's own file — refreshed wholesale, like
#      install.sh does; SOUL.md beside it is seed-if-absent and is
#      never touched here).
#   2. ollama: wait for the daemon, pull the HF Q4_K_M GGUF if the
#      model is absent, `ollama create saisei-abliterated` from the
#      Modelfile. Already present = no-op.
#   3. first-boot: deploy navi-saisei-pull.service (user unit) so a
#      machine provisioned with no daemon (ISO chroot) still gets the
#      model at first login. gemma3:270m is NOT touched — Hey Lain's
#      voice brain keeps its own unit (navi-model-pull.service).
#
# What it never does: rewrite wisp's models.json/settings.json or any
# user config. Fresh installs seed saisei-abliterated as the default
# from wisp itself; on an existing machine your chosen default stays
# yours — pick saisei-abliterated:latest in wisp with /model, Ctrl+S
# to save. The summary at the end says which state you're in.
#
# This replaces the pi-era navi-lfm3-default-setup.sh (stock lfm3 + pi
# config merge + sitegeist build): pi is an alternative harness now,
# wisp is the default and carries sitegeist builtin, so provisioning
# is just the model + the first-boot unit. miko is shelved until the
# Minico abliterate is duped; she flips in a second pass, same shape.
#
# Usage: scripts/system/navi-saisei-default-setup.sh [--yes] [--help]
#   --yes   proceed without asking (the script asks nothing anyway; this
#           is for forward-compat with install.sh-style invocation).
# Env: NAVI_REPO (navi tree root; default: derived from this script's
#      path, falling back to /usr/share/navi).
# Run as your user, not root.
set -u

SAISEI_MODEL="saisei-abliterated:latest"
SAISEI_HF="hf.co/xxvoidsxx/LFM3-1.7B-Heretic-Abliterated-GGUF:Q4_K_M"

FAILED=0
DO_START="$SECONDS"

# --- helpers (same shapes as install.sh) --------------------------------
step()  { echo; echo "──▶ $1"; }
ok()    { echo "    ✓ $1"; }
info()  { echo "    · $1"; }
warn()  { echo "    ! $1"; }
fail()  { warn "$1"; FAILED=$((FAILED + 1)); }

usage() {
  echo "usage: navi-saisei-default-setup.sh [--yes] [--help]"
  echo "  Provisions saisei-abliterated (navi's default local model):"
  echo "  Modelfile refresh, HF Q4_K_M pull + ollama create, first-boot"
  echo "  unit. Idempotent — safe to run twice; never rewrites wisp"
  echo "  config or SOUL.md."
}

# --- privilege + paths ---------------------------------------------------
if [ "$(id -u)" -eq 0 ] && [ -z "${SAISEI_ALLOW_ROOT:-}" ]; then
  # SAISEI_ALLOW_ROOT is a dry-run test hook only (lets a stub harness run
  # the script as root in a scratch HOME); never set it on a real machine.
  warn "run this as your user, not root"
  exit 2
fi

case "${1:-}" in
  --help|-h) usage; exit 0 ;;
  --yes|"") ;;
  *) warn "unknown argument: $1"; usage >&2; exit 2 ;;
esac

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="${NAVI_REPO:-$(dirname "$(dirname "$SCRIPT_DIR")")}"
[ -d "$REPO_DIR/wired" ] || REPO_DIR="/usr/share/navi"

# --- 1. Modelfile ----------------------------------------------------------
step "Modelfile: ~/.wisp/agent/Modelfile.saisei-abliterated"

_modelfile_src=""
for _cand in "$REPO_DIR/wired/lain/Modelfile.saisei-abliterated" \
             "/usr/share/navi/wired/lain/Modelfile.saisei-abliterated"; do
  if [ -f "$_cand" ]; then _modelfile_src="$_cand"; break; fi
done
_modelfile_dest="$HOME/.wisp/agent/Modelfile.saisei-abliterated"
if [ -n "$_modelfile_src" ]; then
  mkdir -p "$HOME/.wisp/agent"
  if [ -f "$_modelfile_dest" ] && cmp -s "$_modelfile_src" "$_modelfile_dest"; then
    ok "Modelfile.saisei-abliterated already current"
  elif install -m 0644 "$_modelfile_src" "$_modelfile_dest"; then
    ok "Modelfile.saisei-abliterated -> ~/.wisp/agent/ (navi's file, refreshed)"
  else
    fail "could not deploy the Modelfile to $_modelfile_dest"
  fi
else
  fail "Modelfile.saisei-abliterated not found in the tree ($REPO_DIR/wired/lain/)"
fi
unset _cand

# --- 2. ollama ---------------------------------------------------------------
step "ollama: daemon, HF pull, create $SAISEI_MODEL"

if ! command -v ollama >/dev/null 2>&1; then
  warn "ollama is not installed — install.sh owns that (re-run: install.sh --yes)"
  exit 1
fi

# daemon reachable? same bounded wait as navi-saisei-pull.service (30 x 10s).
if ollama list >/dev/null 2>&1; then
  ok "ollama daemon reachable"
else
  info "waiting for the ollama daemon (up to 5 minutes)..."
  _up=0
  for _i in $(seq 1 30); do
    if ollama list >/dev/null 2>&1; then _up=1; break; fi
    sleep 10
  done
  if [ "$_up" -eq 1 ]; then
    ok "ollama daemon reachable"
  else
    fail "ollama daemon never answered — is ollama.service running? (systemctl status ollama)"
    warn "cannot provision $SAISEI_MODEL without the daemon — the first-boot unit below still retries at login"
  fi
fi

if ollama list 2>/dev/null | grep -q "^saisei-abliterated"; then
  ok "ollama model $SAISEI_MODEL already present"
elif [ -f "$_modelfile_dest" ]; then
  info "pulling $SAISEI_HF (about 1.1 GB at Q4_K_M, one time)..."
  if ollama pull "$SAISEI_HF" \
      && ollama create saisei-abliterated -f "$_modelfile_dest"; then
    ok "$SAISEI_MODEL ready"
  else
    fail "could not provision $SAISEI_MODEL — check the network and re-run this script"
  fi
else
  fail "no Modelfile at $_modelfile_dest — cannot create $SAISEI_MODEL"
fi

# --- 3. first-boot unit ------------------------------------------------------
step "first-boot: saisei pull unit"

# An ISO install provisions with no ollama daemon to dial, so a pull at
# install time can never succeed there — same reason gemma3 has its own
# unit. This unit provisions saisei-abliterated at first login, then
# disables itself; its ExecCondition makes it a no-op once the model is
# present. install.sh deploys it too; deploying here keeps this script
# standalone as the repair path.
_unit_src=""
for _cand in "$REPO_DIR/wired/systemd/navi-saisei-pull.service" \
             "/usr/share/navi/wired/systemd/navi-saisei-pull.service"; do
  if [ -f "$_cand" ]; then _unit_src="$_cand"; break; fi
done
_unit_dest="$HOME/.config/systemd/user/navi-saisei-pull.service"
if [ -n "$_unit_src" ]; then
  mkdir -p "$HOME/.config/systemd/user" "$HOME/.config/systemd/user/default.target.wants"
  if [ -f "$_unit_dest" ] && cmp -s "$_unit_src" "$_unit_dest" \
      && [ -L "$HOME/.config/systemd/user/default.target.wants/navi-saisei-pull.service" ]; then
    ok "navi-saisei-pull.service already deployed"
  else
    install -m 0644 "$_unit_src" "$_unit_dest"
    ln -sf "../navi-saisei-pull.service" "$HOME/.config/systemd/user/default.target.wants/navi-saisei-pull.service"
    ok "navi-saisei-pull.service -> ~/.config/systemd/user/ (first-boot saisei-abliterated provisioning)"
  fi
else
  warn "navi-saisei-pull.service not in the tree ($REPO_DIR/wired/systemd/) — first-boot provisioning not deployed (this run above still covers this machine)"
fi
unset _cand

# --- summary -----------------------------------------------------------------
# Read-only truth check: what wisp will actually open with. This script
# never rewrites settings.json — an existing default is the user's call.
_wisp_default="(unknown)"
if [ -f "$HOME/.wisp/agent/settings.json" ]; then
  _wisp_default="$(python3 - "$HOME/.wisp/agent/settings.json" 2>/dev/null << 'PYEOF_DEFAULT' || echo "(unknown)"
import json, sys
try:
    print(json.load(open(sys.argv[1])).get("defaultModel", "(none set)"))
except Exception:
    print("(unknown)")
PYEOF_DEFAULT
)"
fi
: "${_wisp_default:=(unknown)}"

step "summary"
if [ "$FAILED" -eq 0 ]; then
  if [ "$_wisp_default" = "$SAISEI_MODEL" ]; then
    ok "saisei-abliterated is provisioned and is wisp's default (took $((SECONDS - DO_START))s)"
  else
    ok "saisei-abliterated provisioned; your wisp default stays $_wisp_default"
    echo "       Switch when ready: wisp /model -> $SAISEI_MODEL, Ctrl+S to save."
  fi
else
  warn "$FAILED step(s) failed — see the ! lines above; fix them and re-run (already-done steps will skip)"
fi
[ "$FAILED" -eq 0 ]
