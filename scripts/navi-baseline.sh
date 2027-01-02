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
#   ollama    binary present, llama-server runner present, service unit
#             exists + enabled + running, API answering on :11434
#             (issue #6 field report: binary alone is NOT healthy —
#             the unit and llama-server were both missing)
#   wisp      navi's default harness (~/.local/bin/wisp), plus the
#             reasoning registration of the shelf models in
#             ~/.wisp/agent/models.json (issue #7: reasoning:true +
#             thinkingLevelMap off->"none" + compat, so thinking-off
#             reaches ollama instead of a hidden reasoning pass)
#   omp       /usr/bin/omp
#   opencode  /usr/bin/opencode
#   herdr     /usr/bin/herdr (the agent runtime, pinned like install.sh)
#   saisei    Modelfile refreshed (navi's file), model provisioned, or
#             navi-saisei-pull.service armed for next login
#   shelf     agent-center model manifest + Modelfiles present in share
#   persona   ~/.wisp/agent/SOUL.md seeded ONLY if absent
#
# What it never does: overwrite a user config. SOUL.md, wisp
# settings.json, and everything else you customized stay yours —
# seed-if-absent, always. The one surgical exception is the issue-#7
# registration repair: in models.json it patches ONLY the reasoning
# fields (reasoning / thinkingLevelMap.off / compat.
# supportsReasoningEffort) of navi's own shelf-model entries, merges
# around any other keys you set, and leaves a .navi-baseline.bak copy
# of the file it touched. Optional agents (hermes, goose,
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
# Env (testing): NAVI_WIRED_SRC, NAVI_SHARE_WIRED, NAVI_DEFAULTS_STAMP,
# NAVI_DOAS, NAVI_LLAMA_SERVER (pin runner path), NAVI_OLLAMA_API
# (probe URL, or "none" to skip the API probe).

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

# A binary counts as installed only if it resolves to a non-empty
# executable — a dangling symlink or a zero-byte stub from an aborted
# first boot is a partial install, not a healthy one.
bin_ok() { # bin_ok <name>
  local path
  path="$(command -v "$1" 2>/dev/null)" || return 1
  [ -n "$path" ] && [ -x "$path" ] && [ -s "$path" ]
}
path_bin_ok() { [ -x "$1" ] && [ -s "$1" ]; }

# ollama is two pieces: the CLI/daemon binary and the llama-server
# runner it spawns per model. Issue #6's machine had the binary with
# no runner (and no service unit) — every model load died with
# "llama-server binary not found" while `command -v ollama` passed.
llama_server_ok() {
  local cand ollama_bin
  if [ -n "${NAVI_LLAMA_SERVER:-}" ]; then
    path_bin_ok "$NAVI_LLAMA_SERVER"
    return
  fi
  ollama_bin="$(command -v ollama 2>/dev/null)"
  for cand in \
      ${ollama_bin:+"$(dirname "$ollama_bin")/../lib/ollama/llama-server"} \
      /usr/local/lib/ollama/llama-server \
      /usr/lib/ollama/llama-server \
      /usr/local/lib64/ollama/llama-server \
      "$HOME/.ollama/lib/ollama/llama-server"; do
    path_bin_ok "$cand" && return 0
  done
  bin_ok llama-server
}

ollama_unit_exists() {
  systemctl cat ollama >/dev/null 2>&1
}

# The official installer is the repair for every ollama partial state
# (missing binary, missing llama-server, missing unit, missing ollama
# user): it lays down all of them and is idempotent over an existing
# install — exactly the fix that worked by hand in issue #6.
# Returns 0 repaired, 1 failed, 2 skipped (offline / no elevation).
install_ollama() {
  [ -n "$DOAS" ] || return 2
  host_up "$U_OLLAMA" || return 2
  local tmp; tmp="$(mktemp)"
  if fetch "$U_OLLAMA" -o "$tmp" \
      && $DOAS setsid timeout -k 30 300 sh "$tmp" </dev/null; then
    rm -f "$tmp"
    return 0
  fi
  rm -f "$tmp"
  return 1
}

check_ollama() {
  say "ollama (local model runtime)"
  # Three pieces, checked separately — issue #6 was binary-present,
  # runner-and-unit-missing, which the old binary+service check
  # would have half-passed. Any missing piece means the official
  # installer re-runs (it repairs all three at once).
  local need_install="" rc
  bin_ok ollama || need_install="ollama binary missing"
  if [ -z "$need_install" ] && ! llama_server_ok; then
    need_install="llama-server runner missing"
  fi
  if [ -z "$need_install" ] && command -v systemctl >/dev/null 2>&1 \
     && ! ollama_unit_exists; then
    need_install="ollama.service unit missing"
  fi
  if [ -n "$need_install" ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
      would "re-run official ollama installer ($need_install)"
      return 0
    fi
    install_ollama; rc=$?
    if [ "$rc" -eq 2 ]; then
      if [ -z "$DOAS" ]; then
        fail "$need_install and no doas/sudo to repair it"
      else
        skip "$need_install, installer host unreachable — re-run navi-baseline when online"
      fi
      return 0
    elif [ "$rc" -ne 0 ]; then
      fail "ollama installer failed ($need_install)"
      return 0
    fi
    # Verify the repair actually landed — an installer exiting 0
    # over a still-broken tree is how issue #6 happened.
    if bin_ok ollama && llama_server_ok; then
      fixed "ollama installed with llama-server runner ($need_install)"
    else
      fail "ollama installer ran but binary/llama-server still missing"
      return 0
    fi
  else
    ok "ollama installed"
    ok "llama-server runner present"
  fi
  if ! command -v systemctl >/dev/null 2>&1; then
    skip "no systemctl — cannot check ollama.service"
    return 0
  fi
  if ! ollama_unit_exists; then
    fail "ollama.service unit still missing after installer"
    return 0
  fi
  if systemctl is-enabled --quiet ollama 2>/dev/null \
     && systemctl is-active --quiet ollama 2>/dev/null; then
    ok "ollama.service enabled and running"
  elif [ "$DRY_RUN" -eq 1 ]; then
    would "enable and start ollama.service"
    return 0
  elif [ -n "$DOAS" ] \
       && { $DOAS systemctl unmask ollama >/dev/null 2>&1 || true; } \
       && $DOAS systemctl enable --now ollama >/dev/null 2>&1 \
       && systemctl is-active --quiet ollama 2>/dev/null; then
    fixed "ollama.service enabled and started"
  else
    fail "ollama.service not running — try: doas systemctl enable --now ollama"
    return 0
  fi
  # Enabled+active is not the same as answering: a wedged daemon
  # passes systemctl and fails every model load. Probe the API,
  # restart once, probe again.
  local api="${NAVI_OLLAMA_API:-}"
  if [ -z "$api" ]; then
    case "${OLLAMA_HOST:-}" in
      http://*|https://*) api="${OLLAMA_HOST%/}/api/version" ;;
      ?*)                 api="http://${OLLAMA_HOST}/api/version" ;;
      *)                  api="http://127.0.0.1:11434/api/version" ;;
    esac
  fi
  [ "$api" = "none" ] && return 0
  if curl -fsS --connect-timeout 5 --max-time 10 -o /dev/null "$api" 2>/dev/null; then
    ok "ollama API answering"
  elif [ "$DRY_RUN" -eq 1 ]; then
    would "restart ollama.service (API not answering)"
  elif [ -n "$DOAS" ] \
       && $DOAS systemctl restart ollama >/dev/null 2>&1 \
       && curl -fsS --connect-timeout 5 --max-time 10 -o /dev/null "$api" 2>/dev/null; then
    fixed "ollama API answering after restart"
  else
    fail "ollama API not answering at $api — check: systemctl status ollama"
  fi
}

check_wisp() {
  say "wisp (default harness)"
  if path_bin_ok "$HOME/.local/bin/wisp" || path_bin_ok /usr/bin/wisp \
     || bin_ok wisp; then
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

# Issue #7: saisei/miko (and every shelf model) reason by default in
# ollama. Registered as reasoning:false — or reasoning:true without the
# off->"none" map — wisp's thinking-off default never reaches ollama as
# reasoning_effort:"none", and every answer pays for a full hidden
# reasoning pass (127s vs 18s on BluesySum's ThinkPad E595). Fresh seeds
# are fixed in wisp/shelf.json; this repairs existing models.json files,
# patching only the reasoning fields of navi's shelf entries and merging
# around everything else the user set.
check_wisp_models() {
  say "wisp model registration (thinking-off reaches ollama)"
  local models_json="$HOME/.wisp/agent/models.json"
  if [ ! -f "$models_json" ]; then
    ok "no models.json yet — fresh wisp seed carries the fixed registration"
    return 0
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    skip "python3 missing — cannot check models.json registration"
    return 0
  fi
  # Shelf ids from the shipped manifest when present; the wisp seed trio
  # is the fallback (it is a subset of the shelf).
  local shelf_json=""
  for cand in "$WIRED_SRC/lain/modelfiles/shelf.json" \
              "$SHARE_WIRED/lain/modelfiles/shelf.json"; do
    [ -f "$cand" ] && { shelf_json="$cand"; break; }
  done
  local out rc
  out="$(python3 - "$models_json" "$DRY_RUN" "$shelf_json" <<'PY'
import json, os, sys, tempfile

path, dry, shelf_path = sys.argv[1], sys.argv[2] == "1", sys.argv[3]
ids = ["saisei-abliterated:latest", "miko:latest", "xvoidsx-lfm3:1.7b-32k"]
if shelf_path:
    try:
        with open(shelf_path) as f:
            shelf = json.load(f)
        found = [m["ollama"] for m in shelf.get("models", []) if m.get("ollama")]
        if found:
            ids = found
    except Exception:
        pass
try:
    with open(path) as f:
        doc = json.load(f)
except Exception as e:
    print("error: models.json is not plain JSON (%s) — left untouched" % e)
    sys.exit(1)
models = []
providers = doc.get("providers") if isinstance(doc, dict) else None
if isinstance(providers, dict):
    ollama = providers.get("ollama")
    if isinstance(ollama, dict) and isinstance(ollama.get("models"), list):
        models = ollama["models"]
changed = []
present = 0
for entry in models:
    if not isinstance(entry, dict) or entry.get("id") not in ids:
        continue
    present += 1
    fixes = []
    if entry.get("reasoning") is not True:
        fixes.append("reasoning")
    tlm = entry.get("thinkingLevelMap")
    if not isinstance(tlm, dict) or tlm.get("off") != "none":
        fixes.append("thinkingLevelMap.off")
    compat = entry.get("compat")
    if not isinstance(compat, dict) or compat.get("supportsReasoningEffort") is not True:
        fixes.append("compat.supportsReasoningEffort")
    if not fixes:
        continue
    changed.append(entry["id"] + " (" + ", ".join(fixes) + ")")
    if not dry:
        entry["reasoning"] = True
        if not isinstance(tlm, dict):
            tlm = {}
            entry["thinkingLevelMap"] = tlm
        tlm["off"] = "none"
        if not isinstance(compat, dict):
            compat = {}
            entry["compat"] = compat
        compat["supportsReasoningEffort"] = True
if present == 0:
    print("none: no shelf models registered yet — agent center adds them fixed")
    sys.exit(0)
if not changed:
    print("ok: %d shelf model(s) registered reasoning + off->none" % present)
    sys.exit(0)
if dry:
    print("would: " + "; ".join(changed))
    sys.exit(10)
try:
    with open(path, "rb") as f:
        original = f.read()
    with open(path + ".navi-baseline.bak", "wb") as f:
        f.write(original)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".models.json.")
    with os.fdopen(fd, "w") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")
    os.chmod(tmp, os.stat(path).st_mode & 0o777)
    os.replace(tmp, path)
except Exception as e:
    print("error: could not rewrite models.json (%s)" % e)
    sys.exit(1)
print("fixed: " + "; ".join(changed))
PY
)"; rc=$?
  case "$rc" in
    0)  case "$out" in
          fixed:*) fixed "reasoning registration patched in models.json: ${out#fixed: }" ;;
          *)       ok "${out#*: }" ;;
        esac ;;
    10) would "patch reasoning registration in models.json: ${out#would: }" ;;
    *)  fail "models.json registration check: ${out#error: }" ;;
  esac
}

check_opencode() {
  say "opencode"
  if path_bin_ok /usr/bin/opencode || bin_ok opencode; then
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
  if path_bin_ok /usr/bin/omp || bin_ok omp; then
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
  if path_bin_ok /usr/bin/herdr || bin_ok herdr; then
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
  if [ -s "$HOME/.wisp/agent/SOUL.md" ]; then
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
  if ! bin_ok ollama; then
    skip "saisei provisioning waits on ollama"
    return 0
  fi
  # Listed is not the same as whole: a pull interrupted mid-blob can
  # leave a name in `ollama list` whose manifest `ollama show`
  # rejects. Only a show-verified model counts as present.
  if ollama list 2>/dev/null | grep -q "^saisei-abliterated" \
     && ollama show saisei-abliterated >/dev/null 2>&1; then
    ok "saisei-abliterated:latest present"
    return 0
  fi
  if [ "$DRY_RUN" -eq 1 ]; then
    would "provision saisei-abliterated (HF Q4_K_M pull + ollama create)"
    return 0
  fi
  if ollama list >/dev/null 2>&1 && host_up "$U_HF"; then
    echo "    · provisioning saisei-abliterated:latest (about 1.1 GB, one time)..."
    if [ -f "$mf_dest" ] \
        && timeout -k 30 1800 ollama pull "$SAISEI_HF" \
        && timeout -k 30 300 ollama create saisei-abliterated -f "$mf_dest" \
        && ollama show saisei-abliterated >/dev/null 2>&1; then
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
  if [ -s "$shelf" ] && grep -q '"models"' "$shelf" \
     && ls "$SHARE_WIRED/lain/modelfiles/"Modelfile.* >/dev/null 2>&1; then
    ok "shelf manifest + Modelfiles present ($shelf)"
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
check_wisp_models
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
