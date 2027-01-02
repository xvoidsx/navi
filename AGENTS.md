# AGENTS.md — navi

> **Read this first.** This file is the project's shared brain: everything an
> agent *or* a human needs to hit the ground running on navi development.
> It's maintained by the people (and agents) who do the work — when you learn
> something the hard way, add it here so the next one doesn't have to.

## What navi is

navi is xvoidsx's Linux distro: a complete, opinionated, **agent-native**
desktop OS on a dependable **Debian (trixie) base**. **Wayland-only**
(**sway**, our "wired" session) since 2026-10-08 — the X11 session (i3)
was retired; even the 2008 ThinkPad x200 renders sway fine, so the
compat argument was dead. XWayland covers X11 apps. The i3/picom/polybar
configs stay in the repo as the port-back kit. Deep blacks, neon
pink, phosphor green — the **nightshadeNeon** design language across the
whole desktop.

Guiding ideas:

- **Perma-computing.** navi keeps old hardware useful. The test bench is a
  2015–16 Acer Aspire Cloudbook: *if the installer works there, it works
  anywhere.* Never assume a fast machine; never ship something untested on
  slow hardware.
- **Additive, not purist.** We add our stack alongside upstream tools; we
  don't purge theirs. doas is the navi-native way up, sudo stays as the
  compatibility layer. GTK3 stays as long as possible; choice is preserved.
- **Agent-native.** ollama, wisp (default harness), opencode, omp, and herdr
  (runtime) ship out of the box; hermes, goose, codex, antigravity,
  openclaw and pi are optional via navi-extras / the naviApps agents
  shelf (2026-12-29 sweep — navi-update never uninstalls them). The OS is a window to the smallweb (amfora for Gemini, glyyph for
  Nostr, neighborli fediverse instance, navi radio).
- **Customized configs are sacred.** The updater *preserves* user-customized
  configs by design. New stock defaults never silently overwrite them —
  that's what `navi-wired-adopt` is for (explicit, backed up, loud warning).

## Who you're working with

- **Raven (rav3ndust)** — project lead, programmer, final arbiter. His word
  on scope and taste is law. He works the Cloudbook bench; **Cloudbook
  results outrank assumptions.** Mocks passing means nothing until hardware
  agrees.
- **Ryoko** — co-founder, owns all design.
- **Lain** — the xvoidsx agent (that's me, usually). Other agents (Codex,
  etc.) are *supplementary collaborators*, never replacements.
- **You** — whether you're an agent or a human reading this to learn the
  project's conventions: welcome. This file is for you.

## Repo map

```
navi/
├── install.sh            # installer AND deploy script (--deploy-only)
├── wired/                # the desktop layer — see "The /wired boundary"
│   ├── VERSION             # <-- source of truth for the version string
│   ├── sway/ i3/           # window manager configs (the "wired" sessions)
│   ├── waybar/             # bar config, style.css (GTK CSS!), modules,
│   │                       # mod-open.sh (the floating launcher)
│   ├── identity/           # os-release, lsb-release, issue, issue.net
│   │                       # (re-stamped from VERSION at every deploy)
│   ├── naviApps/           # the app store: apps.json + build-catalog.sh
│   │                       # → catalog.js (inlined; never fetch() it)
│   ├── scripts/            # navi-notifs, helpers
│   ├── manual/             # built-in manual (Super+Shift+H); mirrored on site
│   ├── applications/       # .desktop launchers incl. rofi-visible entries
│   └── ...                 # per-app configs: rofi, alacritty, dunst, tmux…
├── scripts/                # system-level scripts (NOT the desktop layer)
│   ├── navi-update.sh        # self-updater: pulls release tags, redeploys
│   ├── navi-baseline.sh      # defaults repair (agent subsystems)
│   ├── navi-wired-restore.sh # drift diff / restore / backup vs stock
│   ├── navi-wired-adopt.sh   # lay stock wired configs over customized ones
│   └── installers/           # codex, antigravity, etc.
├── mods/                # Go mods (agent center, waybar modules, browser
│                           # picker, …) — prebuilt binaries committed
├── iso/
│   ├── stage.sh            # stages /opt/navi-iso for the ISO build
│   ├── installer/          # the CLI installer (preflight lives here)
│   ├── config/             # iso.yml inputs: RELEASE, ISO_BASENAME…
│   └── README.md
├── .github/workflows/
│   ├── iso.yml             # builds the ISO; RELEASE CHECKLIST lives here
│   └── publish-stable.yml  # publishes tag → GitHub release + assets
├── src-navi/ src-wiredWM/  # source trees (see RESTRUCTURE.md)
├── screenshots/
└── _sources/
```

## The /wired boundary

`/wired` is the **desktop layer only**. Distro-level concerns (base system,
users, doas/sudo, services, firewall) live elsewhere in the repo. **Never
move system-level pieces into /wired**, and never reach out of it for them.

## Source of truth: `wired/VERSION`

The version string (e.g. `2.0 "eiri"` on the dev branch, `1.7 "mika"` on stable) lives in `wired/VERSION`. Everything
human-facing is derived from it at deploy time:

- `install.sh`'s `install_identity` re-stamps `wired/identity/` (os-release,
  lsb-release, issue, issue.net) from VERSION **on every deploy** — including
  `--deploy-only`, so `navi-update` refreshes them. These files go stale
  silently otherwise (they read 1.3 all through the 1.4 cycle once).
- The installer banner and success box, `iso/config` RELEASE/ISO_BASENAME/
  volume label, and `iso/README.md` must all be checked per release.

**Rule:** `iso.yml` carries a RELEASE CHECKLIST (including a POST-RELEASE
section). Follow it every release. It exists because every item on it was
once a shipped bug.

## Browser strategy (Raven's call, 2026-09-29)

**Brave is navi's default browser** — full Brave, not Origin. Stock
Chromium stays installed out of the box as the vanilla alternative.
Firefox ESR ships too. The OS suggests, the user decides.

- `install.sh`'s `setup_brave` adds Brave's official apt repo, installs
  `brave-browser`, and seeds navi's appearance defaults: **ultradark
  theme** (`brave.darker_mode`), **dark color scheme**
  (`browser.theme.color_scheme2: 2`), **wide address bar**
  (`brave.location_bar_is_wide`) in `Default/Preferences`, and
  **compact horizontal tabs** (`brave.tabs.compact_horizontal_tabs`) in
  `Local State`. Compact tabs is a Local State pref — seeding it in
  Preferences silently does nothing. Both files land in `/etc/skel`
  (future users) and the invoking user's `$HOME`; existing files are
  never overwritten, and seeding is skipped while Brave is running (it
  rewrites Preferences on exit). **Every installed Brave variant gets
  the same vision** (2026-10-08): release, nightly
  (`Brave-Browser-Nightly`), origin (`Brave-Origin` — verified from the
  binary; origin nightly shares it). install.sh seeds installed variants;
  the variant installers (`nightly-browsers.sh`, `brave-origin*.sh`)
  seed via `scripts/installers/brave-seed-lib.sh` right after install.
- **Brave gets the light touch, always:** no managed policy, no
  force-installed extensions. Shields covers ad/tracker blocking, so
  **blackice stays Chromium-only**. **Proton Pass was removed 2026-09-29**;
  no password manager is imposed anywhere, users bring their own (Proton
  Pass remains a one-click webapp in naviApps).
- **Chromium's extensions are per-user, not policy** (2026-10-08): the old
  `ExtensionInstallForcelist` at `/etc/chromium/policies/managed/navi.json`
  leaked into Helium (Chromium forks share that policy dir), so it was
  retired — install.sh removes it on existing machines. The nightshadeNeon
  theme + blackice now install via Chromium's External Extensions
  mechanism, scoped to `~/.config/chromium` (`wired/chromium/
  external-extensions/*.json`, deployed to `$HOME` and `/etc/skel`), so
  forks never see them. Unlike force-install, the user can remove them.
- **kirie** is navi's keyboard-driven qutebrowser (`wired/qutebrowser/
  config.py`, nightshadeNeon theme, navi bangs). It presents as Chrome
  stable so sites that reject QtWebEngine's UA — including Google sign-in —
  accept it. **The UA pin tracks the current Chrome stable major** (157 as
  of November 2026), NOT navi's chromium package version, so kirie blends
  in with the Chrome population. Its adblock lists (EasyList, EasyPrivacy,
  Brave unbreak, uBO filters) only engage when the `adblock` Python module
  is importable — `python3-adblock` isn't in trixie or trixie-backports
  (sid only), so `install.sh` pip-installs the engine (abi3 wheel,
  best-effort) in `deploy_configs()`; without it kirie silently falls back
  to hosts blocking.
- The **navi-browser** picker (`mods/navi-browser`, prebuilt binary
  committed) is how users switch the default browser *and* the webapp
  runtime: it writes `~/.config/navi/default-browser`, offers the xdg
  system default, and deploys navi's managed policy to the chosen
  browser — except Brave/brave-origin/**chromium**/**helium**, which are
  `SkipPolicy` and never get the policy offer (chromium's extensions are
  handled per-user by install.sh; helium shares chromium's policy dir,
  so policy there would pollute both). `navi-browser-run` (what webapp launchers Exec)
  resolves `navi-browser --print-binary`: configured default, then brave,
  then chromium, then first installed.
- This arrangement is **experimental**: Raven is bench-testing it on new
  installs first, and it reverts in one commit if they don't like it.

## Out-of-the-box apps: navi-imprint (replaces balenaEtcher, 2026-10-14)

**navi-imprint** is xvoidsx's native nightshadeNeon ISO-flashing tool (Go/bubbletea) —
flash OS images to SD cards/USB drives from the terminal. It replaced balenaEtcher,
which was dropped 2026-10-01 when its `balena-etcher-electron` package hard-depended
on gconf2 (removed from Debian trixie entirely — apt refuses the install). The old
`setup_etcher` code paths in install.sh are retired, not just commented out.

## Matrix clients (Raven's call, 2026-11-03)

- **Sable is navi's default GUI Matrix client**, shipped by default
  (`setup_sable` in install.sh, from Sable's Forgejo APT repo, so it updates
  with everything else). **Element stays in naviApps** — it's loved, not
  removed. Its launcher is shadowed at
  `/usr/local/share/applications/element-desktop.desktop` (generated by
  `setup_element_launcher` in install.sh and by the element installer) to
  add `--password-store=gnome-libsecret` — Electron doesn't detect
  gnome-keyring on navi, and patching Element's packaged desktop file
  doesn't survive Element updates.
- **cyberia is the default TUI Matrix client** — xvoidsx's fork of pkulak's
  matui (`setup_cyberia`), GPL-2.0. A fork of Sable stays an easy escape
  hatch, not the plan. **1.3.0 (2026-11-29)** — 11 nightshadeNeon effects
  (`:effects` toggle), logout fix, 90 tests passing. Raven calls it the
  premier terminal Matrix client.

## install.sh — installer and deployer

`install.sh` does double duty: fresh installs *and* redeploys onto a live
system via `--deploy-only` (this is what `navi-update` runs after pulling).

- Writes a deploy manifest to `/var/lib/navi/deploy-manifest.tsv`
  (`sha256/version/relpath/dest/mode`) so drift can be detected later.
- **All `deploy_config` calls must live in `deploy_configs()`** (2026-10-08):
  `manifest_write` clears `MANIFEST_TMP` when it finishes, and `setup_*`
  functions run *after* it — a `deploy_config` in a `setup_*` function
  hits `>> ""` and dies with `: No such file or directory` (caught live
  on a navi-update when setup_chromium grew deploy_config calls).
  `setup_*` may do direct `$DOAS install` writes, but never
  `deploy_config`.
- Sets `install -m 0755` on `/usr/bin` copies and `chmod 0755` on every
  `*.sh` under `/usr/share/navi` — scripts run no matter how the repo was
  fetched (clone, zip, tarball).
- After deploying configs, it **reloads long-running processes that don't
  reread configs themselves** — e.g. it sends a running waybar its
  documented `SIGUSR2` config-reload. If you deploy a config for a daemon,
  check whether the daemon picks it up on its own; if not, signal it.
- sudo layer: writes `/etc/sudoers.d/10-navi-user` (`<user> ALL=(ALL:ALL)
  ALL`, password-required), validated with `visudo -c`, self-removing on
  check failure. Effective on the *next* sudo call — no re-login (group
  membership needs a re-login; a sudoers rule doesn't).
- Third-party installers (`scripts/installers/`: nightly browsers, ani-cli,
  charm, cliamp) are **not** run by the installer — one failure there used
  to abort the whole install under `set -e`. They're deployed to
  `/usr/share/navi/installers/` and offered through the **`navi-extras`**
  post-install menu instead (`/usr/bin/navi-extras`, rofi-visible).
- **Hey Lain** (eiri): `setup_heylain` deploys `mods/hey-lain/` to
  `/usr/share/navi/hey-lain` and builds its STT/TTS venv in place
  (faster-whisper + piper + whisper model). The venv survives redeploys —
  the `.venv-ready` marker stores a hash of `requirements.txt`, so
  unchanged requirements mean "refresh scripts, keep venv"; a PyPI outage
  warns and continues instead of wedging the install. Logs go to
  `$XDG_STATE_HOME/hey-lain/log` (`HEY_LAIN_LOG_DIR`) because the deploy
  tree is root-owned. Alt+V is bound in the shipped sway config;
  `warmup.sh` runs at login.

## The self-maintenance layer

Four commands, four jobs. Don't confuse them:

- **`navi-update`** — pulls the release *channel* and re-runs deploy.
  Two channels, Debian-style: **stable** follows release **tags** (never
  arbitrary main commits — a fix on main is invisible to the updater until
  it's in a tag); **eiri** is rolling and tracks the `eiri` branch head
  (deployed commit remembered in `/var/lib/navi/navi-update.state`).
  `--check` for dry status; `--channel` for channel selection (switching
  asks first, then pins `/etc/navi/channel`). Two-mode trust: signing key
  provisioned → verify fail-closed; no key → **loud warning** + unsigned
  pull. Preserves customized configs by design.
- **`navi-baseline`** — distribution-defaults repair for the agent
  subsystems (ollama binary + llama-server runner + service unit +
  API probe, wisp/omp/opencode, herdr, saisei, agent-center shelf,
  SOUL seed-if-absent; issue #6). It also repairs the wisp reasoning
  registration of shelf models in `~/.wisp/agent/models.json`
  (issue #7): every shelf model reasons by default in ollama, so each
  entry needs `reasoning: true` + `thinkingLevelMap: {off: "none"}` +
  `compat.supportsReasoningEffort: true`, or wisp's thinking-off never
  reaches ollama and answers pay for a hidden reasoning pass (127s vs
  18s, BluesySum). Baseline patches only those three fields on navi's
  shelf entries, merges around user keys, leaves
  `models.json.navi-baseline.bak`; fresh seeds carry the shape in
  wisp's install.sh and `wired/lain/modelfiles/shelf.json` (agent
  center emits it for new entries, never rewrites existing ones). Presence is never enough: binaries
  must be non-empty executables, the model must pass `ollama show`,
  the shelf manifest must be non-empty with its Modelfiles — the
  issue-#6 machine had the ollama binary with no runner and no unit.
  Any ollama partial state re-runs the official installer (it lays
  down all pieces idempotently) and verifies the repair landed.
  Idempotent,
  never overwrites user configs (the issue-#7 field patch above is
  the one surgical exception), `--dry-run` previews. The shipped
  defaults version is `wired/DEFAULTS_VERSION`; a machine's applied
  stamp is `/var/lib/navi/defaults-applied`, written only when nothing
  was skipped/failed. When shipped > stamp, `navi-update` asks
  "navi has new defaults since the last update. want to apply them?"
  before running it — declining or a non-interactive run leaves the
  stamp alone and asks again next update. Bump `DEFAULTS_VERSION`
  when a change should be offered to existing machines this way.
- **`navi-wired-restore`** — shows how the live setup drifted from stock and
  restores what you choose, with backups of everything it touches.
- **`navi-wired-adopt`** — the explicit "give me the new stock desktop"
  path: lays current stock wired configs over customized ones, backup first,
  loud warning, `--dry-run` to preview, offers WM/bar reload when done.
  Has a rofi launcher.

## navi mods always float (standing rule)

Panel modules (notification bell, update indicator, …) open floating
Alacritty TUIs. **Launchers enforce floating themselves** — never rely on the
shipped sway config's `for_window` rules (customized configs are preserved,
so the rule may not exist) and never sleep-then-float (a race slow machines
lose).

The convention is `wired/waybar/mod-open.sh <title> <cmd…>`:

1. **Probe, don't guess, the compositor.** Real `swaymsg -t get_version`
   round-trip (then `i3-msg -t get_version`); never trust `$SWAYSOCK` alone.
2. Install a **runtime `for_window` rule BEFORE the window maps** — no race.
3. **Poll-and-float by PID as the backstop.** Titles are mutable (TUIs
   rename themselves); PIDs aren't. Anchor the match so PID `1234` can't
   match `12345`.
4. Log one line per launch to `~/.local/share/navi/mod-open.log` — future
   misbehavior must leave footprints.
5. If there's no compositor at all, just run the command (plain-open path).

## The agent mod (`custom/agent`)

The little robot face on the panel — navi's agent-status integration.
`wired/waybar/agent-mod.sh` polls every 5s and emits waybar JSON with one of
five classes; `wired/waybar/agent-menu.sh` is the right-click rofi dispatcher.

State priority (first match wins): `agent-blocked` (a herdr agent waits on the
user) → `agent-listening` (Hey Lain mic hot via
`$XDG_RUNTIME_DIR/hey-lain/rec.pid`, or thinking via `processing.lock`) →
`agent-working` → `agent-ready` (agents idle, or ollama reachable) →
`agent-asleep`. Herdr states come from `herdr agent list`
(`idle`/`working`/`blocked`/`done`/`unknown`); the server-down shape is
usually JSON with an `error` key and exit code 0, so parse the body — but
some versions fail the call outright when the server is down, so the center
checks the install (`LookPath`) separately from the server and reports
"isn't running" instead of "isn't installed".

Click contract: left → the agent center (`navi-agents-config`, floating),
middle → `herdr` attach (floating), right → the rofi menu, which leads
with blocked agents ("⚠ <agent> needs you — jump to herdr") when any are
blocked.

The center's tabs: status (live herdr agents with waybar-style faces,
enter jumps to one via `herdr agent attach` addressed at the pane id —
herdr doesn't resolve bare agent labels, so the label is display-only;
r reads recent output the same way),
models (the xvoidsx shelf downloader — manifest + Modelfiles in
`wired/lain/modelfiles/`, deployed to `/usr/share/navi/wired/lain/modelfiles`;
enter downloads a shelf model with size confirm and launches installed ones
in wisp, Qwen4 deliberately off-shelf; only saisei's base is GGUF on HF, the
rest are safetensors snapshots imported via `ollama create`, which can refuse
unsupported architectures — snapshot kept under `~/.cache/navi/shelf/` for GGUF
conversion; plus ollama service on/off via doas, pull/delete any model),
harnesses (installed harnesses, default agent — Enter on an installed
harness writes the file; also what navi-Q opens),
autonomy (opencode permission profiles - ask me / balanced / yolo -
written to `~/.config/opencode/opencode.json`, preserving other keys;
other harnesses keep their own settings for now),
evals (model compare: an 8-prompt built-in set run against selected pulled
ollama models, each response scored 1-5 by a local judge model,
scoreboard with averages and a winner),
providers (API keys). The default agent is stored in
`~/.config/navi/default-agent` (whitelisted to known harness binaries);
`navi-Q`/`navi-Qx` read it, falling back to **wisp** (navi's default
harness since 2026-12-11 — xvoidsx's pi fork, Lain persona seeded at
`~/.wisp/agent/SOUL.md`, sitegeist builtin, saisei-abliterated default
model — heretic-abliterated LFM3 Q4_K_M, provisioned by install.sh /
`navi-saisei-pull.service` from `wired/lain/Modelfile.saisei-abliterated`;
existing users' wisp config/SOUL are never rewritten, miko shelved until
the Minico abliterate is duped), then
hermes (Lain, optional — only when its binary is present) via
`navi-lain`, then opencode — and the center's harnesses tab shows the same default
(pink ♥), so the marker and Alt+A never disagree.

Scope is honest by design: herdr only sees its own panes, so bare-terminal
agents are invisible — tooltips say "in herdr" and never claim global
awareness. CSS lives in `wired/waybar/style.css` (`#custom-agent` + state
classes; GTK CSS rules apply). Customized waybar configs are preserved by
navi-update, so users on customized configs need `navi-wired-adopt` (or a
manual module add) to see new modules.

## Mods ship as prebuilt binaries

navi mods (`mods/<name>/`) are committed as **compiled binaries**
(`mods/<name>/<binary>`, mode 100755) — `install.sh` copies them to
`/usr/bin`, it never runs `go build`. Changing a mod's source does nothing
on installed machines until every affected binary is rebuilt
(`go build -o <name> .` in the mod dir; mods `replace => ../theme`, so a
theme change means rebuilding every mod) and recommitted. Verify the new
behaviour made it into the binary before pushing (`strings` on it, or the
mod's own smoke check) — HEAD-current is not binary-current. A repair that
deletes user state must match one exact error, never a failure class:
navi-networking's broken-profile auto-repair fires only on the exact
`802-11-wireless-security.key-mgmt: property is missing` string, never on
wrong-password or timeout errors.

## Release process, end to end

1. Bump `wired/VERSION`; run the **iso.yml RELEASE CHECKLIST** (every
   human-facing string: VERSION, installer banner + success box, iso config
   RELEASE/ISO_BASENAME/volume label, iso/README.md, identity files).
2. Commit to `eiri` (the working branch); stable releases are cut from `main`.
3. Tag **`v<version>-mika`** (e.g. `v1.4.6-mika`). All 1.x releases are
   **intentionally unsigned** — signing is deferred to the eiri era. (The
   release-signing GPG key *exists*; it's just not wired into 1.x.)
4. `iso.yml` builds the ISO artifact (`navi-<version>-mika.iso`).
5. `publish-stable.yml` (parameterized by tag) publishes the GitHub release
   with the ISO + `SHA256SUMS.txt`. `/releases/latest` then resolves to it.
6. POST-RELEASE: bump the website (`xvoidsx/enter-the-wired`:
   index.html, roadmap.html, news.html — keep download buttons on
   `/releases/latest`, never a pinned tag; follow the news-archive
   convention below) and the navi README version strings.
7. Write release notes; keep a copy under `~/workspace/your_files/`.

**eiri rolling releases** (the dev channel): eiri ISOs are date-stamped
snapshots. Bump `ISO_BASENAME` (`navi-2.0-eiri-YYYY-MM-DD`) + `EIRI_BUILD`
in `.github/workflows/iso-eiri.yml` and **push** — the push trigger fires
the build (`workflow_dispatch` does NOT work while the file lives on eiri
only). `publish-eiri.yml` publishes the build under the rolling `eiri` tag
(moved via API). A mika image from eiri needs an eiri→main merge that
explicitly sets `wired/VERSION` for main — never inherit eiri's
`2.0 "eiri"` stamp.

**Release naming:** 1.x = **"mika"**, 2.x = **"eiri"**. Tags look like
`v1.4.6-mika`. The updater discovers "newer" via `sort -V` over tags
matching `^v1\.[0-9]+`, so patch versions sort correctly.

**Never claim** publication, updater success, hardware validation, or public
deployment without verifying it. The ping/announcement is a contract — keep
it, and only for what's actually done.

## Hard-won rules (each one cost us a release)

- **Test against the REAL shape, never a hand-made mock.** Scripts parsing
  external-command output must be tested against live captured output.
  `dunstctl history` is busctl JSON: every D-Bus variant arrives wrapped as
  `{"type": "<sig>", "data": <value>}` — mocks with plain strings passed
  while real data crashed.
- **`python3 -c` has two traps:** no backslashes inside f-string expressions
  (`f"{x(\"y\")}"` is a SyntaxError on our Python) and no bare `return` at
  top level (module scope — use `sys.exit()`). Extract the `-c` body and run
  it standalone against sample input.
- **Waybar `style.css` is GTK CSS, not browser CSS.** The parser rejects
  comma-separated keyframe selectors — `0%, 100% { }` fails with "Expected
  closing bracket after keyframes block". One selector per keyframe rule.
- **`iso/stage.sh` must copy EVERYTHING `install.sh` reads from `$REPO_DIR`.**
  If `install.sh` deploys from `$REPO_DIR/<dir>`, stage.sh must stage `<dir>`
  into `/opt/navi-iso` **and** the installer's preflight must require it.
  (Missing `scripts/` once meant fresh ISOs silently skipped `navi-update`.)
- **Runtime rules before the window maps.** Sleep-then-float races slow
  machines; install the rule first, then launch.
- **Local trees can be stale in EITHER direction.** Before pushing, fetch
  each affected file's remote version and diff — the local copy is not
  automatically the newest.
- **`gh-push-mika` overwrites remote files with LOCAL content** (and stores
  `*.sh` as mode 100755). A stale local tree once shipped an ISO package
  list with the network stack silently dropped. Fetch + diff first, every
  time. (Transient HTTP 422 "Tree SHA does not exist" at commit creation:
  retry once before investigating.)
- **Field failures get field-grade diagnostics.** When a launcher misbehaves
  on hardware, it must leave logs (`mod-open.log`); diagnose the live
  output, not the mocks.
- **Sway tree node types include `floating_con`.** Any walker that filters
  `type == "con"` silently drops every floating window — `navi-switcher.py`
  did exactly this (the `floating_nodes` walk was there, but the type gate
  threw each entry away before collection or recursion). Accept both
  `"con"` and `"floating_con"` when walking windows.
- **`gaps` has two forms; runtime changes must use the 4-arg one.** sway/i3's
  2-arg form (`gaps inner 0`) is the *config-directive* path — it only sets the
  default for future workspaces and never re-arranges the live ones. Anything
  that changes gaps at runtime (keybinds, scripts) must use the 4-arg form
  (`gaps inner all set 0`), which applies per-workspace and re-arranges
  immediately. The old Super+G/Super+Shift+G bindings silently did nothing
  until windows moved to a fresh workspace — which initializes from the new
  defaults.

## naviApps catalog rule

The store page must **NEVER `fetch()` its catalog** — `file://` CORS plus
Chromium ignoring CLI flags when already running breaks it. The catalog
ships **inlined** as `wired/naviApps/catalog.js`, generated from
`apps.json` by `wired/naviApps/build-catalog.sh`. **Re-run the script and
push BOTH files whenever `apps.json` changes.**

- **Ladybird (2026-11-30):** in the catalog as `native-ladybird`,
  installed from Ladybird's own APT repo (Noble/24.04) via
  `scripts/installers/ladybird-installer.sh` — NOT Flatpak, per Raven's
  packaging call. The Noble repo works on trixie (Raven runs it that way).
  No direct .deb download exists; the repo is the vendor route. naviApps
  now carries all three engines: Chromium (Brave), Firefox, Ladybird.
  WebKit is deliberately absent — nothing besides GNOME Web, and navi
  won't pull in GNOME stuff just for it.

- **Pass the app object to every card helper.** A bare `${badgeFor()}`
  threw on `a.source` and stuck the whole store on "loading curated apps"
  — one uncaught TypeError kills the first render.
- **Attribute third-party agents honestly.** omp is Can Bölük's fork of
  pi, hermes is Nous Research's, herdr is Can Celik's, Muse Code is Meta's
  harness for Muse models. navi ships and themes them; it doesn't own
  them. Never claim others' work as xvoidsx's.

## Seamless GIF loops

Modulo-wrapping a position does NOT make a loop seamless. Every translating
element must move an **integer number of spatial periods per loop**
(`v * loop_seconds ≡ 0 mod period`). Verify frame N against frame 0
numerically, not by vibes. (Keep flagship gifpapers under GitHub's 25 MB
file limit so they can ship in the repo.)

## Website conventions

- Repo: `xvoidsx/enter-the-wired`. Pages: index, roadmap, news, manual
  (mirrored from `wired/manual/` — **update both copies together**),
  sponsors, labs, community.
- Download buttons always track `/releases/latest`, never a pinned tag.
- **News archive convention:** the 3 newest posts stay full; older posts move
  into the "older signals" archive as `<details>` collapsibles. When adding
  a post, demote the 4th-newest.
- This repo's `AGENTS.md` is mirrored to the website as `agents.html`. After
  changing this file, re-run `build-agents-page.sh` in the site repo and push
  — the repo copy stays the source of truth.
- NaviVim (xvoidsx/navivim, navi's default terminal editor from 1.5) has its own site
  section: `navivim.html` (hand-written product page), `navivim-handbook.html`
  (mirror of its HANDBOOK.md), `navivim-agents.html` (mirror of its AGENTS.md)
  — all built by `build-navivim-pages.sh` in the site repo. The NaviVim repo
  copies stay the source of truth.
- naviCode (xvoidsx/naviCode, navi's graphical editor from eiri) is VScodium
  with the nightshadeNeon theme and Rina Hermes ACP pre-installed —
  installed by `setup_navicode` in install.sh (official apt repo, package
  `codium`). The in-editor agent is Lain via `hermes acp`.
- Doc-mirror build scripts need the Python `markdown` package. Make sure it's
  installed somewhere that survives your environment rebuilds — a plain system
  pip install may not be.
- Footer creed: "open models, open web" — quiet, not shouty.

## House conventions

- **Time:** 24-hour clock, day-first dates ("17 September", "09 September").
- **Commits:** descriptive messages; reference what the change fixes and why.
- Don't delete or drop unmigrated legacy pieces (power menu, remoji, learn
  help system, polybar battery script, alternate themes, Chromium theme
  data) without Raven's explicit decision — keep/drop calls are his.
- When Raven asks what you think, give a real opinion with tradeoffs named,
  not a poll.

## Voice: Voxtype + Moonshine Base is the dictation default (2026-10-22)

navi's dictation stack is **Voxtype with the Moonshine Base engine** —
chosen for the lowest memory footprint and memory-bandwidth cost of
Voxtype's engines; Parakeet streaming was considered and deferred.
Scroll_Lock push-to-talk lives in `wired/sway/config` (compositor owns
the key; the daemon runs with `[hotkey] enabled = false` and
`state_file = "auto"`; Moonshine needs the ONNX variant,
`voxtype setup onnx --enable`). New installations should ship Voxtype
installed and enabled with Moonshine Base preconfigured so dictation
works out of the box. Open thread: Hey Lain's STT is faster-whisper
today — Moonshine is a candidate replacement, but bench it on real
hardware before switching her over.

## Mono font: OpenMono (2026-12-01)

OpenMono is navi's default mono, replacing JetBrains Mono (Raven's call,
1 Dec — he loves the font; it also became navidroid's default the same
night, v0.2.3-openmono). OpenMono 1.001, Anomaly, OFL, built on Iosevka.

- **Two family names, two slots.** Terminals use **"OpenMono Nerd"**
  (10,876 icons, one cell each — foot, alacritty, kitty, waybar). The
  editor/UI mono is **"OpenMono"** (conky, SDDM greeter, qutebrowser,
  sumi). Don't mix them: the base font draws some symbols two cells
  wide, which is fine in an editor and wrong in a terminal.
- **UI-mono sweep (1 Dec):** OpenMono also covers the sway/i3
  tabbed/stacked title bars (`font pango:OpenMono 10`), dmenu, rofi,
  dunst, polybar (`font-0`), the switcher, the volume OSD, the lock
  screen (`nslock.sh` — ImageMagick `OpenMono-Bold/Regular/Italic`
  plus swaylock `--font "OpenMono"`), qutebrowser UI + startpage, and
  naviApps. **Noto Sans deliberately remains** in three places: the GTK
  `gtk-font-name` (making every GTK app mono would be wrong), the
  waybar font stack (Noto Sans + Symbols2 stay as glyph-coverage
  fallbacks for CJK/rare symbols), and qutebrowser's
  `c.fonts.web.family.standard` (web content needs a proportional font).
- **Delivery:** `install.sh`'s `setup_fonts()` downloads both at install
  time. Nerd comes as the release zip (`OpenMonoNerd-1.001.zip`) and is
  unzipped with `-j` to flatten it — the zip nests its TTFs under
  `OpenMonoNerd-1.001/ttf/`, and a plain unzip would bury them and
  break the already-installed guard. Base comes as the 5 individual
  TTFs we need (Regular, Bold, Italic, Light, SemiBold) from
  `raw.githubusercontent.com` — the full base zip is 50MB for 90 styles.
  Guards per file/dir so re-runs are cheap; `fc-cache` after.
- **fonts-jetbrains-mono stays in the PKGS line for now** (fallback;
  removing it is a separate later call).
- **SDDM greeter is the one to eyeball:** it was a designed lock-screen
  look in JetBrains Mono (Light and DemiBold weights). OpenMono has
  Light 300 and SemiBold 600, which cover those weights — but check the
  greeter on hardware after the swap.

## The one-sentence version

Probe, don't guess; test the real shape on real hardware; preserve the
user's customizations; log everything; and never claim what you haven't
verified.

## Waybar position — `navi-bar` (2026-11-28)

The bar moves: `navi-bar top|bottom|left|right`, state in
`~/.local/share/navi/waybar/position`. Bottom is a config flip; left/right
is the rail design in `wired/waybar/config-vertical.jsonc` (launcher,
workspaces, time-only clock, 13 status modules stacked (value over
symbol, top-to-bottom like the clock — no rotation at all); no window
title, no nowplaying — a 50-char title rotated is ~350px tall and
neither fits a 768px rail). The clock is stacked (04 / -- / 15, three
lines, no head tilt). **Waybar's rotate:90 is counterclockwise, not
clockwise** — the first build read bottom-to-top and was flipped to 270
(left) / 90 (right); the stacked design then replaced rotation entirely
(2026-11-28) because it reads top-to-bottom with no head tilt. The
scripts (weather, update, volume) stack themselves by reading
navi-bar's state file (`~/.local/share/navi/waybar/position`) — left/
right emits "value\nicon", top/bottom emits "value icon". **Value
first, always, in every position** (2026-11-28): the horizontal bar
is value-first inline ("74% 🔊", "46°F 🌤") and the rail is value-first
stacked; the built-ins (network, battery, backlight) are value-first in
both configs' format strings. navi-bar's generator no longer swaps
any rotate (left and right share one template; only margins differ).
**Every theme turns sideways:** all 16 themes (afterglow, crt-scope,
ghost, glass, hollow, jack-panel, matrix, monolith, neon-tube,
nightshade, patchbay, presence, refined-obsidian, vaporwave, voids,
wired) compose
with the vertical fragment — the slim rail (38px wide, 9px status, 10px
calendar cluster, 12px bookends, Day-Time-Date middle cluster) is
shared, no per-module padding conflicts (sim section 10 checks all of
them). Caveat: in vertical the bar's background animation becomes the
fragment's generic scan-crawl-v, so a theme loses its signature motion
(matrix's rain, nightshade's aurora) — that part of
per-theme tuning is still open. The side hairline DOES breathe in the
theme's own accent now (2026-11-29): each theme defines
`@define-color navi-accent` + `navi-accent-faint`, and the fragment's
`rail-breathe` animates the inner-edge border between grey and the
accent, presence's proven hairline-breath pattern (6s steps(2)).

- **The live config is GENERATED, never the source.** `navi-bar` builds
  `~/.config/waybar/config.jsonc` from the stock templates in
  `/usr/share/navi/waybar/` (`config.jsonc`, `config-vertical.jsonc`) and
  stamps a `generated by navi-bar` marker. A live config without the
  marker that differs from both templates is hand-customized and is never
  overwritten without `--force`. `install.sh` re-runs `navi-bar apply`
  after every deploy so a saved position survives updates.
- **navi-bar and navi-theme must compose byte-identically.** `navi-theme
  current` matches style.css against theme(+fragment) with `cmp`, so if
  the two composers differ by even a trailing newline, the theme reads as
  "custom" and the next theme switch drops the fragment. Both compose by
  plain concatenation now; all theme files end with a newline, which is
  what makes that safe.
- **Theme swap dropped the vertical fragment (2026-11-29) — fixed.**
  After a theme switch the rail went thick and `grep scan-crawl-v
  ~/.config/waybar/style.css` returned 0: the fragment was absent from
  the live stylesheet. Cause: `navi-theme`'s `position_fragment()`
  read the position ONLY from the state file
  (`~/.local/share/navi/waybar/position`), which can drift out of sync
  with the live bar. Fix (eiri 25ed2d78): it now reads the live
  config's `"position"` field first — the config is the source of
  truth for where the bar actually is, the same source
  `navi-bar`'s `current_position` reads — and falls back to the state
  file only when the config can't be read at all. A config that says
  top/bottom is a real answer (no fragment), not a missing one.
- **Vertical CSS is a fragment, not a theme.** `wired/waybar/positions/
  vertical-{left,right}.css` holds only layout (tight rail padding, the
  side-border eye via `@navi-accent` so the theme's accent becomes the
  indicator, scanlines rotated, the breathing accent hairline via
  `@navi-accent-faint` which each theme defines). It is theme-agnostic by
  design. Reload is a full waybar restart, not SIGUSR2 — same @keyframes lesson
  as the theme switcher.
- **Stacked window title in the vertical rail — REVERTED 2026-11-30.**
  Tried it (eiri cf9d6bd7, freeze fix 599e2109), Raven decided the empty
  gap reads better in vertical mode. The module, its styling and the
  script are all removed; the gap between workspaces and clock is empty
  again. Restore path if it ever comes back: eiri cf9d6bd7 (build) +
  599e2109 (poll fix) — the script polled get_tree every 0.5s and took
  the deepest focused `con`/`floating_con` with a pid, capped at 20
  chars, full title in the tooltip. (Subscribe was the bug: swaymsg
  block-buffers when piped, so the title froze after a couple of focus
  changes.)
- **Flat status modules in vertical (2026-11-30, the bunching fix).**
- **Flat status modules in vertical (2026-11-30, the bunching fix).**
  Every theme styles its status modules as rounded cells (background +
  border + radius) for the horizontal bar, where a row of cells reads
  fine — but stacked 13 deep in a 38px rail the cells touch and the
  bottom cluster reads as bunched up. Monolith is the proof: transparent,
  no border, and it breathes. So the generic fragment flattens the
  status stack (background/border/radius/shadow gone, margin 2px 3px so
  the rows have air) — glyphs floating on the rail, the theme's text
  colour and glow kept so state still reads by colour. Workspaces,
  clock and the bookends keep their shape; only the dense status stack
  flattens. The 768px budget still fits (~437px). Horizontal needs no
  equivalent fix: spacing 2 + 3px margins gives the row of cells room,
  and the cells are the horizontal design.
- **The workspace eye is @navi-accent, not currentColor (2026-11-30).**
  The eye was `border-right/left-color: currentColor`, on the theory that
  the focused button's text colour IS the accent. It isn't — in half the
  themes the focused text is white (neon-tube, patchbay, nightshade,
  wired, glass), so the active workspace got a 2px solid white stripe on
  its inner edge, reading as a white quarter-side. `@navi-accent` is the
  accent by definition in every theme, so the eye is now the accent
  everywhere (white only where white IS the accent: refined-obsidian,
  hollow). Caught by Raven's screenshot on neon-tube, 30 Nov.
- **Per-theme vertical motion (2026-11-29 → all 15, 2026-11-30).** A theme's
  signature motion in vertical lives in its own fragment, `wired/waybar/
  positions/vertical-<theme>.css`, appended AFTER the generic fragment by
  both composers so its `window#waybar` animation wins. Every theme has
  one now (30 Nov): wired keeps its static trio wire on the
  content-facing edge (side-specific fragments, below);
  matrix rains two falls (bright head + faint dense second) with a green
  glow; nightshade's aurora drifts vertically with a berry glow; neon-tube
  IS the glowing tube (rounded 16px frame, pink->cyan->green glow cycle);
  glass is frosted with a top-edge sheen; afterglow breathes a pink halo;
  voids drifts a pink aurora; crt-scope breathes phosphor green over a
  vignette; patchbay runs a comet down the rail with a cycling trace;
  jack-panel runs a signal down the plate with a drifting cable; refined-
  obsidian breathes its frame green->pink; ghost tears its text; hollow
  breathes its text; monolith is a static slab (its fragment switches the
  generic motion OFF); presence keeps the generic motion and adds the eye
  pulse on the focused workspace. Rule: a fragment that touches border-
  color REPLACES rail-breathe (two border animations would fight); one
  that touches only shadow or background KEEPS it. Fragments never set
  font-size/padding/margin/min-width — the slim layout is the generic's
  job. Both composers resolve the per-theme fragment the same way (user
  shadows system) and concatenate theme + generic + per-theme, so they
  stay byte-identical. `navi-bar`'s custom-theme path strips both the
  generic and the per-theme fragment blocks (regex matches
  `vertical (theme )?fragment`) so a stale theme motion never lingers.
  `deploy_waybar_positions` already globs `*.css`, so new per-theme
  fragments deploy with no installer change.
- **Side-specific per-theme fragments (2026-12-10).** A fragment that
  must know which rail it is on ships as `vertical-<theme>-<side>.css`
  (side = left|right); both composers resolve it before the
  side-agnostic `vertical-<theme>.css` (user shadows system at each
  step), so composition stays byte-identical. First user: wired — its
  2px trio-gradient wire belongs on the content-facing edge only (the
  bottom edge on top, rotated), with no glitch and no wash inside the
  bar; the generic breathing hairline is removed there because the
  wire IS the inner edge.
- **presence is the default waybar theme (2026-11-28).** The default
  `navi-theme` pick; the other fifteen are a `Mod1+t` away.
- **vaporwave theme (2026-12-10).** Theme #16, built for both
  orientations from birth: indigo-to-pink sunset gradient (horizontal:
  toward the clock; vertical fragment rotates it top-to-bottom so the
  rail IS the sunset), chrome pills, bold-italic pink clock, one slow
  30s background-position drift and no tear/glitch anywhere — it
  simmers. Katakana in the meta name only.
- **Default wallpaper: neon-lain (2026-11-28).** Luna's neon Lain art is
  the default wallpaper and gifpaper; her voidspace portrait joins the
  picker as a second option. Both are the outpaint versions.
