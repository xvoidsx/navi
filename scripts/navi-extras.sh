#!/usr/bin/env bash
# navi-extras — optional post-install extras for navi.
#
# The app/agent installers used to run (with per-item prompts) at the tail
# of install.sh, where one failure aborted the whole install. Now they live
# here, in a menu the user runs whenever they want them. Nothing here runs
# unless picked.
#
# No `set -e` on purpose: one broken installer must never kill the menu.
#
# Usage:
#   navi-extras                 interactive menu
#   navi-extras --list          one line per extra: <id>\t<name>\t<installed|missing>
#   navi-extras --install <id>  install one extra without the menu
#   navi-extras --help          this text

x="= = = = = navi extras = = = = ="

# id|name|description|detect-snippet|installer|installer-args
# NOTE: the detect snippet is shell and may itself contain '|' (the
# ani-cli and helium entries use '||'). field() parses the tail
# backwards for exactly this reason — do not replace it with a naive
# cut -d'|' -f5.
EXTRAS=(
  "firefox-nightly|Firefox Nightly|Bleeding-edge Firefox, straight from Mozilla's apt repo|command -v firefox-nightly >/dev/null 2>&1|nightly-browsers.sh|firefox"
  "brave-nightly|Brave Nightly|Bleeding-edge Brave, for life on the edge|command -v brave-browser-nightly >/dev/null 2>&1|nightly-browsers.sh|brave"
  "brave-origin|Brave Origin|Brave stripped to its essentials — Shields and speed, minus the crypto, AI, and VPN extras. Free on Linux|command -v brave-origin-stable >/dev/null 2>&1|brave-origin-installer.sh|"
  "brave-origin-nightly|Brave Origin Nightly|Brave Origin on the bleeding edge — nightly builds for origin enjoyers|command -v brave-origin-nightly >/dev/null 2>&1|brave-origin-nightly-installer.sh|"
  "chrome|Google Chrome|The browser half the planet uses, from Google's own apt repo|command -v google-chrome >/dev/null 2>&1|chrome-installer.sh|"
  "chrome-canary|Google Chrome Canary|Bleeding-edge Chrome, straight from Google's apt repo|command -v google-chrome-canary >/dev/null 2>&1|chrome-canary-installer.sh|"
  "edge|Microsoft Edge|Microsoft's Chromium-based browser, from Microsoft's own apt repo|command -v microsoft-edge-stable >/dev/null 2>&1|msedge-installer.sh|"
  "edge-dev|Microsoft Edge Dev|Weekly dev-channel Edge builds, from Microsoft's own apt repo|command -v microsoft-edge-dev >/dev/null 2>&1|msedge-dev-installer.sh|"
  "zen|Zen Browser|The beautiful Firefox-based browser, via Flathub|flatpak list --user --app 2>/dev/null | grep -q io.github.zen_browser.zen|zen-installer.sh|"
  "vivaldi|Vivaldi|The power-user's Chromium browser, from Vivaldi's own apt repo|command -v vivaldi-stable >/dev/null 2>&1|vivaldi-installer.sh|"
  "ladybird|Ladybird|A truly independent browser — its own engine, built from scratch. Alpha, from Ladybird's own apt repo|command -v ladybird >/dev/null 2>&1|ladybird-installer.sh|"
  "elaris|Elaris|Arc-style Spaces and vertical tabs on Ladybird's independent engine. Public beta, from Elaris's own apt repo|command -v elaris >/dev/null 2>&1|elaris-installer.sh|"
  "qutebrowser|qutebrowser|The keyboard-driven Vim-like browser — never touch the mouse|command -v qutebrowser >/dev/null 2>&1|qutebrowser-installer.sh|"
  "nyxt|Nyxt|The hacker's keyboard-driven browser, extensible in Lisp|command -v nyxt >/dev/null 2>&1|nyxt-installer.sh|"
  "lynx|Lynx|The classic terminal web browser — the web at the speed of text|command -v lynx >/dev/null 2>&1|lynx-installer.sh|"
  "w3m|w3m|Terminal web browsing with inline images|command -v w3m >/dev/null 2>&1|w3m-installer.sh|"
  "falkon|Falkon|KDE's lightweight QtWebEngine browser|command -v falkon >/dev/null 2>&1|falkon-installer.sh|"
  "epiphany|GNOME Web|GNOME's clean WebKit browser — the WebKit option on Linux|command -v epiphany >/dev/null 2>&1|epiphany-installer.sh|"
  "vscode|VS Code|Microsoft's code editor, from Microsoft's own apt repo|command -v code >/dev/null 2>&1|vscode-installer.sh|"
  "vscodium|VSCodium|The community VS Code build — no Microsoft telemetry, from VSCodium's own apt repo|command -v codium >/dev/null 2>&1|vscodium-installer.sh|"
  "sublime|Sublime Text|The fast, proprietary code editor, from Sublime's own apt repo|command -v subl >/dev/null 2>&1|sublime-installer.sh|"
  "navivim|NaviVim|navi's default terminal IDE — reinstall or repair it|command -v nvim >/dev/null 2>&1|navivim-installer.sh|"
  "helium|Helium|Minimal Chromium-based browser, from Helium's own apt repo|command -v helium >/dev/null 2>&1 || command -v helium-bin >/dev/null 2>&1|helium-installer.sh|"
  "ani-cli|ani-cli|Watch anime in the terminal|command -v ani-cli >/dev/null 2>&1 || [ -x /usr/local/bin/ani-cli ]|ani-cli-installer.sh|"
  "charm|Charm toolkit|gum, glow, mods — shell superpowers from charm.sh|command -v gum >/dev/null 2>&1|charm-installer.sh|"
  "cliamp|cliamp|Terminal music player|command -v cliamp >/dev/null 2>&1|cliamp-installer.sh|"
  "telegram|Telegram|Fast, cloud-synced messaging — native desktop app|command -v telegram >/dev/null 2>&1|telegram-installer.sh|"
  "element|Element|Decentralized chat over Matrix — native desktop app|command -v element-desktop >/dev/null 2>&1|element-installer.sh|"
  "sable|Sable|Fast Matrix client with a Rust core — navi's default GUI chat, with E2EE and calls|dpkg -s sable >/dev/null 2>&1|sable-installer.sh|"
  "obsidian|Obsidian|Local-first Markdown knowledge base — your notes as plain files you own, from the official .deb|dpkg -s obsidian >/dev/null 2>&1|obsidian-installer.sh|"
  "cyberia|cyberia|xvoidsx's nightshadeNeon Matrix client — terminal chat with inline images (friendly fork of pkulak's matui)|command -v cyberia >/dev/null 2>&1|cyberia-installer.sh|"
  "navi-radio|navi radio|xvoidsx's Electron music app — internet radio + local music library, native filesystem access|dpkg -s navi-radio >/dev/null 2>&1|navi-radio-installer.sh|"
  "sumi|sumi|xvoidsx's Electron writing app — 墨, distraction-free Markdown with native open/save dialogs|dpkg -s sumi >/dev/null 2>&1|sumi-installer.sh|"
  "fossfit|FOSSfit|xvoidsx's Electron fitness app — workouts, weight charts, meditation|dpkg -s fossfit >/dev/null 2>&1|fossfit-installer.sh|"
  "tailscale|Tailscale|Zero-config mesh VPN — your own private network across every device|command -v tailscale >/dev/null 2>&1|tailscale-installer.sh|"
  "pi|pi|The pi agent — xvoidsx is testing it as an alternative Lain engine (interactive installer)|command -v pi >/dev/null 2>&1|pi-installer.sh|"
  "hermes|Hermes — Lain|Nous Research's self-improving agent with persistent memory, configured as Lain with the nightshadeNeon theme (big Python download — takes a while)|command -v hermes >/dev/null 2>&1 || [ -x \"$HOME/.local/bin/hermes\" ]|hermes-installer.sh|"
  "goose|Goose|The Linux Foundation's open-source agent (ex-Block) — runs on-device and automates engineering tasks|command -v goose >/dev/null 2>&1|goose-installer.sh|"
  "codex|Codex|OpenAI's open-source terminal coding agent|command -v codex >/dev/null 2>&1|codex-installer.sh|"
  "antigravity|Antigravity|Google's agent-first CLI assistant (agy)|command -v agy >/dev/null 2>&1|antigravity-installer.sh|"
  "openclaw|OpenClaw|Self-hosted open-source AI agent that lives in your chats|command -v openclaw >/dev/null 2>&1|openclaw-installer.sh|"
  "thinkrail|ThinkRail|JetBrains' open-source agentic IDE — pi engine, worktree workspaces, spec graph (opens as a chromeless webapp window)|command -v thinkrail >/dev/null 2>&1 && [ -f \"$HOME/.local/share/applications/thinkrail.desktop\" ]|thinkrail-installer.sh|"
  "songsnatch|SongSnatch|Snag audio from YouTube via yt-dlp — saves to ~/Music|command -v songsnatch >/dev/null 2>&1|songsnatch-installer.sh|"
  "artcraft|ArtCraft Launcher|One place to install, update and open all 13 Craft apps — native, open-source, in Rust, from the official .deb|dpkg -s artcraft-launcher >/dev/null 2>&1|artcraft-installer.sh|"
)

# where do the installer scripts live?
# deployed systems: /usr/share/navi/installers (put there by install.sh).
# dev/ISO context falls back to the repo tree or the staged ISO payload.
_here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALLER_DIR=""
for _d in "$_here/installers" /usr/share/navi/installers /opt/navi-iso/scripts/installers; do
  if [ -d "$_d" ]; then INSTALLER_DIR="$_d"; break; fi
done

pink='\033[95m'; green='\033[92m'; dim='\033[2m'; bold='\033[1m'; reset='\033[0m'

field() { # <entry> <n> — pull the nth | field
  # fields 1-3 (id, name, description) never contain '|', but the
  # detect snippet (field 4) is shell and may contain '|' — '||' in
  # particular. so the tail is parsed backwards: the installer script
  # is always second-to-last, installer args last, and the snippet is
  # everything between field 3 and the installer, re-joined with '|'.
  case "$2" in
    1|2|3) awk -F'|' -v n="$2" '{print $n}' <<<"$1" ;;
    4) awk -F'|' '{s=$4; for (i=5; i<=NF-2; i++) s=s"|"$i; print s}' <<<"$1" ;;
    5) awk -F'|' '{print $(NF-1)}' <<<"$1" ;;
    *) awk -F'|' '{print $NF}' <<<"$1" ;;
  esac
}

is_installed() { # <entry>
  eval "$(field "$1" 4)"
}

find_extra() { # <id> — print the entry or nothing
  local e id
  for e in "${EXTRAS[@]}"; do
    id="$(field "$e" 1)"
    [ "$id" = "$1" ] && { printf '%s\n' "$e"; return 0; }
  done
  return 1
}

cmd_list() {
  local e id name
  for e in "${EXTRAS[@]}"; do
    id="$(field "$e" 1)"; name="$(field "$e" 2)"
    if is_installed "$e"; then
      printf '%s\t%s\tinstalled\n' "$id" "$name"
    else
      printf '%s\t%s\tmissing\n' "$id" "$name"
    fi
  done
}

run_installer() { # <entry> — returns the installer's exit code
  local e="$1"
  local name script args
  name="$(field "$e" 2)"; script="$(field "$e" 5)"; args="$(field "$e" 6)"
  if [ -z "$INSTALLER_DIR" ]; then
    printf '  %b✗%b installer scripts not found — is navi fully installed?\n' "$pink" "$reset" >&2
    return 1
  fi
  if [ ! -f "$INSTALLER_DIR/$script" ]; then
    printf '  %b✗%b %s is not available in this install (missing %s)\n' "$pink" "$reset" "$name" "$script" >&2
    return 1
  fi
  # shellcheck disable=SC2086
  bash "$INSTALLER_DIR/$script" $args
}

cmd_install() { # <id>
  local e rc
  e="$(find_extra "$1")" || { echo "unknown extra: $1 (try --list)" >&2; return 2; }
  local name
  name="$(field "$e" 2)"
  if is_installed "$e"; then
    printf '  %b●%b %s is already installed.\n' "$green" "$reset" "$name"
    return 0
  fi
  echo "  installing $name..."
  if run_installer "$e"; then
    # never trust the exit code alone — re-run the detect snippet and
    # only claim success if the thing is actually there now.
    if is_installed "$e"; then
      printf '  %b✓%b %s installed.\n' "$green" "$reset" "$name"
    else
      printf '  %b✗%b the installer finished, but %s is still not detected — check the output above.\n' "$pink" "$reset" "$name"
      return 1
    fi
  else
    # the installer failed — propagate its exit code. falling off the end
    # here used to return the printf's 0, so navi-get reported "installed"
    # for software that never installed (seen with Edge on low-memory
    # machines: dpkg-deb's decompress got OOM-killed, apt failed, and the
    # menu still claimed success).
    rc=$?
    printf '  %b✗%b %s failed to install (exit %s) — nothing else was touched.\n' "$pink" "$reset" "$name" "$rc"
    return "$rc"
  fi
}

menu() {
  [ -z "$INSTALLER_DIR" ] && {
    echo "installer scripts not found — is navi fully installed?" >&2
    return 1
  }
  while true; do
    printf '\n  %b%s%b\n' "$pink" "$x" "$reset"
    echo "  optional software, installed on your terms."
    echo "  nothing here runs unless you pick it."
    echo ""
    local i=1 e id name desc state
    for e in "${EXTRAS[@]}"; do
      id="$(field "$e" 1)"; name="$(field "$e" 2)"; desc="$(field "$e" 3)"
      if is_installed "$e"; then state="${green}[installed]${reset}"
      else state="${dim}[not installed]${reset}"; fi
      printf '  %b%d)%b %s %b\n' "$bold" "$i" "$reset" "$name" "$state"
      printf '     %b%s%b\n' "$dim" "$desc" "$reset"
      i=$((i + 1))
    done
    printf '  %bq)%b quit\n' "$bold" "$reset"
    echo ""
    printf '  pick one: '
    local choice
    IFS= read -r choice || { echo ""; return 0; }
    case "$choice" in
      q|Q) echo "  the wired will wait."; return 0 ;;
      ''|*[!0-9]*)
        echo "  that's not on the menu — try a number, or q."
        continue ;;
    esac
    if [ "$choice" -ge 1 ] && [ "$choice" -le "${#EXTRAS[@]}" ]; then
      e="${EXTRAS[$((choice - 1))]}"
      name="$(field "$e" 2)"
      if is_installed "$e"; then
        printf '  %b●%b %s is already installed.\n' "$green" "$reset" "$name"
        printf '  press enter to continue... '
        IFS= read -r _
        continue
      fi
      printf '  install %s? [y/N] ' "$name"
      local yn
      IFS= read -r yn
      case "$yn" in
        y|Y|yes|YES) cmd_install "$(field "$e" 1)" ;;
        *) echo "  skipped." ;;
      esac
      printf '  press enter to continue... '
      IFS= read -r _
    else
      echo "  that's not on the menu — try a number, or q."
    fi
  done
}

case "${1:-}" in
  --list) cmd_list ;;
  --install) [ -n "${2:-}" ] || { echo "usage: navi-extras --install <id>" >&2; exit 2; }; cmd_install "$2" ;;
  --help|-h) sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//' ;;
  "") menu ;;
  *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
esac
