#!/usr/bin/env bash
#
# navi-baseline — bring a navi machine up to distribution defaults for
# the agent subsystems, and repair a partial first boot.
#
# Born from issue #6 (2026-12-30): a fresh eiri install where ollama and
# friends only partially set up, and the user quite reasonably asked for
# a re-baseline instead of a reinstall. This is that script. navi-update
# offers it whenever the shipped defaults version (wired/DEFAULTS_VERSION)
# is newer than the machine's stamp (/var/lib/navi/defaults-applied):
#
#     navi has new defaults since the last update. want to apply them? [y/N]
#
# What it checks, and repairs when missing/broken:
#   ollama    installed, service enabled and running
#   wisp      navi's default harness (~/.local/bin/wisp)
#   omp       /usr/bin/omp
#   opencode  /usr/bin/opencode
#   herdr     /usr/bin/herdr (the agent runtime, pinned like install.sh)
#   saisei    Modelfile refreshed (navi's file), model provisioned, or
#             navi-saisei-pull.service armed for next login
#   shelf     agent-center model manifest + Modelfiles present in share
#   persona   ~/.wisp/agent/SOUL.md seeded ONLY if absent
#
# What it never does: overwrite a user config. SOUL.md, wisp
# models.json/settings.json, and everything else you customized stay
# yours — seed-if-absent, always. Optional agents (hermes, goose,
# codex, antigravity, openclaw, pi) are not touched either way:
# baseline neither installs nor removes them.
#
# Idempotent: on a healthy machine every line reports ok and nothing
# changes. The defaults stamp is written only when nothing was skipped
# or failed, so an offline run leaves the navi-update prompt armed for
# next time instead of pretending the defaults landed.
#
#   navi-baseline [--dry-run] [--yes]
#
# --dry-run   report what would be fixed, change nothing, write no stamp
# --yes       accepted for symmetry with navi-update; baseline asks
#             nothing itself (the asking happens in navi-update)
#
# Run as your normal user; privileged steps elevate via doas/sudo.
# Env (testing): NAVI_WIRED_SRC, NAVI_DEFAULTS_STAMP, NAVI_DOAS.

set -u

DRY_RUN=0
for a in "$@"; do
  case "$a" in
    --dry-run) DRY_RUN=1 ;;
    --yes) ;;
    --help|-h) sed -n '2,42p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $a (try --help)" >&2; exit 2 ;;
  esac
done

if [ "$(id -u)" -eq 0 ] && [ -z "${NAVI_BASELINE_ALLOW_ROOT:-}" ]; then
  echo "    ! run navi-baseline as your user, not root" >&2
  exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd)"
WIRED_SRC="${NAVI_WIRED_SRC:-}"
if [ -z "$WIRED_SRC" ]; then
  if [ -f "$SCRIPT_DIR/../wired/DEFAULTS_VERSION" ]; then
    WIRED_SRC="$SCRIPT_DIR/../wired"
  else
    WIRED_SRC="/usr/share/navi/wired"
  fi
fi
SHARE_WIRED="${NAVI_SHARE_WIRED:-/usr/share/navi/wired}"
STAMP_FILE="${NAVI_DEFAULTS_STAMP:-/var/lib/navi/defaults-applied}"
DEFAULTS_VERSION=""
[ -f "$WIRED_SRC/DEFAULTS_VERSION" ] && DEFAULTS_VERSION="$(tr -d '[:space:]' < "$WIRED_SRC/DEFAULTS_VERSION")"
[ -n "$DEFAULTS_VERSION" ] || DEFAULTS_VERSION="1"

DOAS="${NAVI_DOAS:-}"
if [ -z "$DOAS" ]; then
  if command -v doas >/dev/null 2>&1; then DOAS="doas"
  elif command -v sudo >/dev/null 2>&1; then DOAS="sudo"
  fi
fi

# installer endpoints — the same ones install.sh setup_agents uses
U_OLLAMA="https://ollama.com/install.sh"
U_WISP="https://raw.githubusercontent.com/xvoidsx/wisp/dev/install.sh"
U_OPENCODE="https://opencode.ai/install"
U_OMP="https://omp.sh/install"
U_GITHUB="https://github.com"
U_HF="https://huggingface.co"
HERDR_URL_BASE="https://github.com/ogulcancelik/herdr/releases/download/v0.9.0/herdr-linux"
SAISEI_HF="hf.co/xxvoidsxx/LFM3-1.7B-Heretic-Abliterated-GGUF:Q4_K_M"

N_OK=0; N_FIXED=0; N_SKIPPED=0; N_FAILED=0
say()  { echo "──▶ $1"; }
ok()   { echo "    ✓ $1"; N_OK=$((N_OK + 1)); }
fixed(){ echo "    ✓ $1 (fixed)"; N_FIXED=$((N_FIXED + 1)); }
skip() { echo "    · $1 (skipped)"; N_SKIPPED=$((N_SKIPPED + 1)); }
fail() { echo "    ! $1 (failed)"; N_FAILED=$((N_FAILED + 1)); }
would(){ echo "    · would fix: $1 (dry-run)"; N_FIXED=$((N_FIXED + 1)); }

fetch() { curl -fsSL --connect-timeout 20 --max-time 600 --retry 3 --retry-all-errors "$@"; }
host_up() { curl -fsS --connect-timeout 10 --max-time 15 -o /dev/null "$1" 2>/dev/null; }

check_ollama() {
  say "ollama (local model runtime)"
  if command -v ollama >/dev/null 2>&1; then
    ok "ollama installed"
  elif [ "$DRY_RUN" -eq 1 ]; then
    would "install ollama (official installer)"
    return 0
  elif [ -z "$DOAS" ]; then
    fail "ollama missing and no doas/sudo to install it"
    return 0
  elif ! host_up "$U_OLLAMA"; then
    skip "ollama missing, installer host unreachable — re-run navi-baseline when online"
    return 0
  else
    local tmp; tmp="$(mktemp)"
    if fetch "$U_OLLAMA" -o "$tmp" \
        && $DOAS setsid timeout -k 30 300 sh "$tmp" </dev/null; then
      fixed "ollama installed"
    else
      fail "ollama install failed"
    fi
    rm -f "$tmp"
  fi
  # A present binary with a dead service is exactly the partial
  # first-boot state from issue #6 — check both halves.
  if ! command -v systemctl >/dev/null 2>&1; then
    skip "no systemctl — cannot check ollama.service"
  elif systemctl is-enabled --quiet ollama 2>/dev/null \
       && systemctl is-active --quiet ollama 2>/dev/null; then
    ok "ollama.service enabled and running"
  elif [ "$DRY_RUN" -eq 1 ]; then
    would "enable and start ollama.service"
  elif [ -n "$DOAS" ] && $DOAS systemctl enable --now ollama >/dev/null 2>&1; then
    fixed "ollama.service enabled and started"
  else
    fail "ollama.service not running — try: doas systemctl enable --now ollama"
  fi
}

check_wisp() {
  say "wisp (default harness)"
  if [ -x "$HOME/.local/bin/wisp" ] || [ -x /usr/bin/wisp ] \
     || command -v wisp >/dev/null 2>&1; then
    ok "wisp installed"
  elif [ "$DRY_RUN" -eq 1 ]; then
    would "install wisp (xvoidsx/wisp installer, as your user)"
  elif ! host_up "$U_WISP"; then
    skip "wisp missing, installer unreachable — re-run navi-baseline when online"
  else
    local tmp; tmp="$(mktemp)"
    if fetch "$U_WISP" -o "$tmp" \
        && setsid timeout -k 30 300 sh "$tmp" </dev/null; then
      fixed "wisp installed -> ~/.local/bin/wisp"
    else
      fail "wisp install failed"
    fi
    rm -f "$tmp"
  fi
}

check_opencode() {
  say "opencode"
  if [ -x /usr/bin/opencode ] || command -v opencode >/dev/null 2>&1; then
    ok "opencode installed"
  elif [ "$DRY_RUN" -eq 1 ]; then
    would "install opencode -> /usr/bin/opencode"
  elif [ -z "$DOAS" ]; then
    fail "opencode missing and no doas/sudo to install it"
  elif ! host_up "$U_OPENCODE"; then
    skip "opencode missing, installer host unreachable — re-run navi-baseline when online"
  else
    local tmp; tmp="$(mktemp)"
    if fetch "$U_OPENCODE" -o "$tmp" \
        && setsid timeout -k 30 300 bash "$tmp" </dev/null \
        && [ -x "$HOME/.opencode/bin/opencode" ] \
        && $DOAS install -m 0755 "$HOME/.opencode/bin/opencode" /usr/bin/opencode; then
      fixed "opencode -> /usr/bin/opencode"
    else
      fail "opencode install failed"
    fi
    rm -f "$tmp"
  fi
}

check_omp() {
  say "omp"
  if [ -x /usr/bin/omp ] || command -v omp >/dev/null 2>&1; then
    ok "omp installed"
  elif [ "$DRY_RUN" -eq 1 ]; then
    would "install omp -> /usr/bin/omp"
  elif [ -z "$DOAS" ]; then
    fail "omp missing and no doas/sudo to install it"
  elif ! host_up "$U_OMP"; then
    skip "omp missing, installer host unreachable — re-run navi-baseline when online"
  else
    local tmp; tmp="$(mktemp)"
    if fetch "$U_OMP" -o "$tmp" \
        && $DOAS setsid timeout -k 30 300 env PI_INSTALL_DIR=/usr/bin sh "$tmp" </dev/null; then
      fixed "omp -> /usr/bin/omp"
    else
      fail "omp install failed"
    fi
    rm -f "$tmp"
  fi
}

check_herdr() {
  say "herdr (agent runtime)"
  if [ -x /usr/bin/herdr ] || command -v herdr >/dev/null 2>&1; then
    ok "herdr installed"
  elif [ "$DRY_RUN" -eq 1 ]; then
    would "install herdr v0.9.0 -> /usr/bin/herdr"
  elif [ -z "$DOAS" ]; then
    fail "herdr missing and no doas/sudo to install it"
  elif ! host_up "$U_GITHUB"; then
    skip "herdr missing, github unreachable — re-run navi-baseline when online"
  else
    local arch="" tmp
    case "$(uname -m)" in
      x86_64)  arch="x86_64" ;;
      aarch64) arch="aarch64" ;;
    esac
    tmp="$(mktemp)"
    if [ -n "$arch" ] \
        && fetch "${HERDR_URL_BASE}-${arch}" -o "$tmp" \
        && $DOAS install -m 0755 "$tmp" /usr/bin/herdr; then
      fixed "herdr v0.9.0 -> /usr/bin/herdr"
    else
      fail "herdr install failed"
    fi
    rm -f "$tmp"
  fi
}

check_persona() {
  say "lain persona (seed-if-absent)"
  if [ -f "$HOME/.wisp/agent/SOUL.md" ]; then
    ok "~/.wisp/agent/SOUL.md present (yours — never overwritten)"
  elif [ ! -f "$WIRED_SRC/lain/SOUL.md" ]; then
    skip "no SOUL.md in $WIRED_SRC/lain to seed from"
  elif [ "$DRY_RUN" -eq 1 ]; then
    would "seed ~/.wisp/agent/SOUL.md"
  else
    mkdir -p "$HOME/.wisp/agent"
    if cp "$WIRED_SRC/lain/SOUL.md" "$HOME/.wisp/agent/SOUL.md"; then
      fixed "Lain SOUL.md seeded for wisp"
    else
      fail "could not seed ~/.wisp/agent/SOUL.md"
    fi
  fi
}

arm_saisei_unit() {
  # deploy + enable navi-saisei-pull.service (direct symlink, same as
  # install.sh — systemctl --user enable needs a user bus we may not have)
  local src="$WIRED_SRC/systemd/navi-saisei-pull.service"
  local unit_dir="$HOME/.config/systemd/user"
  [ -f "$src" ] || return 1
  mkdir -p "$unit_dir/default.target.wants"
  install -m 0644 "$src" "$unit_dir/navi-saisei-pull.service" || return 1
  ln -sf "../navi-saisei-pull.service" \
    "$unit_dir/default.target.wants/navi-saisei-pull.service" || return 1
}

check_saisei() {
  say "saisei-abliterated (default local model)"
  # Modelfile is navi's own file: refresh wholesale, like install.sh.
  local mf_src="$WIRED_SRC/lain/Modelfile.saisei-abliterated"
  local mf_dest="$HOME/.wisp/agent/Modelfile.saisei-abliterated"
  if [ ! -f "$mf_src" ]; then
    skip "Modelfile.saisei-abliterated missing from $WIRED_SRC/lain"
  elif [ -f "$mf_dest" ] && cmp -s "$mf_src" "$mf_dest"; then
    ok "Modelfile.saisei-abliterated current"
  elif [ "$DRY_RUN" -eq 1 ]; then
    would "refresh ~/.wisp/agent/Modelfile.saisei-abliterated"
  else
    mkdir -p "$HOME/.wisp/agent"
    if install -m 0644 "$mf_src" "$mf_dest"; then
      fixed "Modelfile.saisei-abliterated refreshed"
    else
      fail "could not refresh Modelfile.saisei-abliterated"
    fi
  fi
  if ! command -v ollama >/dev/null 2>&1; then
    skip "saisei provisioning waits on ollama"
    return 0
  fi
  if ollama list 2>/dev/null | grep -q "^saisei-abliterated"; then
    ok "saisei-abliterated:latest present"
    return 0
  fi
  if [ "$DRY_RUN" -eq 1 ]; then
    would "provision saisei-abliterated (HF Q4_K_M pull + ollama create)"
    return 0
  fi
  if ollama list >/dev/null 2>&1 && host_up "$U_HF"; then
    echo "    · provisioning saisei-abliterated:latest (about 1.1 GB, one time)..."
    if timeout -k 30 1800 ollama pull "$SAISEI_HF" \
        && timeout -k 30 300 ollama create saisei-abliterated -f "$mf_dest"; then
      fixed "saisei-abliterated:latest ready"
      return 0
    fi
    fail "saisei provisioning failed — navi-saisei-pull.service retries at login"
  fi
  # daemon down or offline: arm the first-login unit and say so. This is
  # a skip, not a fix — the stamp stays unwritten and navi-update asks
  # again next time, by design.
  if arm_saisei_unit; then
    skip "saisei not provisioned yet — navi-saisei-pull.service armed for next login"
  else
    fail "saisei missing and navi-saisei-pull.service could not be armed"
  fi
}

check_shelf() {
  say "agent-center model shelf"
  local shelf="$SHARE_WIRED/lain/modelfiles/shelf.json"
  if [ -f "$shelf" ]; then
    ok "shelf manifest present ($shelf)"
  elif [ "$WIRED_SRC" != "$SHARE_WIRED" ] && [ -f "$WIRED_SRC/lain/modelfiles/shelf.json" ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
      would "deploy shelf manifest + Modelfiles to $SHARE_WIRED/lain/modelfiles"
    elif [ -n "$DOAS" ] \
        && $DOAS mkdir -p "$SHARE_WIRED/lain/modelfiles" \
        && $DOAS cp -a "$WIRED_SRC/lain/modelfiles/." "$SHARE_WIRED/lain/modelfiles/"; then
      fixed "shelf manifest + Modelfiles deployed to share"
    else
      fail "shelf manifest missing from share — navi-update redeploys wired/"
    fi
  else
    fail "shelf manifest missing ($shelf) — navi-update redeploys wired/"
  fi
}

echo "navi-baseline — distribution defaults v$DEFAULTS_VERSION$([ "$DRY_RUN" -eq 1 ] && echo ' (dry-run)')"
check_ollama
check_wisp
check_omp
check_opencode
check_herdr
check_persona
check_saisei
check_shelf

say "baseline report"
echo "    ok: $N_OK · fixed: $N_FIXED · skipped: $N_SKIPPED · failed: $N_FAILED"

if [ "$DRY_RUN" -eq 1 ]; then
  echo "    dry-run — nothing changed, no stamp written"
  exit 0
fi
if [ "$N_SKIPPED" -eq 0 ] && [ "$N_FAILED" -eq 0 ]; then
  if [ -n "$DOAS" ] \
      && $DOAS mkdir -p "$(dirname "$STAMP_FILE")" \
      && printf '%s\n' "$DEFAULTS_VERSION" | $DOAS tee "$STAMP_FILE" >/dev/null; then
    echo "    ✓ defaults v$DEFAULTS_VERSION applied (stamp: $STAMP_FILE)"
  elif mkdir -p "$(dirname "$STAMP_FILE")" 2>/dev/null \
      && printf '%s\n' "$DEFAULTS_VERSION" > "$STAMP_FILE" 2>/dev/null; then
    echo "    ✓ defaults v$DEFAULTS_VERSION applied (stamp: $STAMP_FILE)"
  else
    echo "    ! defaults applied but stamp could not be written ($STAMP_FILE)"
    exit 1
  fi
  exit 0
fi
echo "    defaults v$DEFAULTS_VERSION not fully applied — stamp left alone,"
echo "    navi-update will ask again next time (or re-run: navi-baseline)"
[ "$N_FAILED" -eq 0 ] && exit 3
exit 1
