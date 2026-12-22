# dsh — DeepSeek Harness

Tracked config for [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness),
plus the installer for its optional desktop app. **Not a stow package**: dsh
rewrites `cordis.patch.yml` with an atomic rename, and a rename replaces a
symlink instead of writing through it, so the config is copied by `install.sh`.

`bootstrap.sh` runs the installer with `--web-only`: the web UI, web profile,
daemon, and session archive are deployed without the Tauri desktop app. The
desktop app remains an opt-in install.

## Desktop app per platform

DeepSeek's own desktop build ships for macOS (Apple Silicon) and Windows only.
Linux has no official desktop build, so this package uses the community Tauri
build:

| Platform | App | Source |
|---|---|---|
| Linux | `dsh-tauri/deepseek-harness-desktop` AppImage, pinned `0.35.3`, sha256-verified | <https://github.com/dsh-tauri/deepseek-harness-desktop> |
| macOS | Official DeepSeek Harness `.dmg` (Apple Silicon) | <https://www.deepseek.com/en/download/> |

The desktop app is optional; this machine's bootstrap is web-only. The Tauri app
is third-party code with agent access; the official macOS app is DeepSeek's own.
Both boot the Harness core from `~/.dsh`.

**Do not install the distro CLI `deepseek-dsh` alongside the Linux app.** The
Tauri app reuses a system `dsh` when it finds one, but that CLI refuses the
Electron-managed `desktop` profile, so the app's internal plugin install fails
(`profile "desktop" is managed exclusively by the Electron application`).
Remove the distro package (`sudo pacman -R deepseek-dsh` on Arch/Omarchy); the
app then installs and uses its own core under
`~/.local/share/dsh-tauri/dependencies/` and provides the `dsh` command through
`~/.local/bin/dsh`. `install.sh` refuses to continue while the package is
installed.

## What is deployed

| Tracked | Live |
|---|---|
| `dsh/.dsh/profiles/desktop/cordis.patch.yml` | `~/.dsh/profiles/desktop/cordis.patch.yml` (desktop apps) |
| `dsh/.dsh/profiles/web/cordis.patch.yml` | `~/.dsh/profiles/web/cordis.patch.yml` (`dsh web` CLI) |
| `dsh/.config/dsh/env.example` | `~/.config/dsh/env.example` |
| `dsh/bin/ai-session-archive` | `~/.local/bin/ai-session-archive` (session snapshot) |
| `dsh/bin/ai-session-notion.py` | `~/.local/bin/ai-session-notion.py` (Notion summary writer) |
| `dsh/systemd/ai-session-archive.{service,timer}` | `~/.config/systemd/user/` (daily timer) |

The live `~/.config/dsh/env` (mode 600) and everything else under `~/.dsh`
(sessions, storages, credentials) are machine-local and never tracked. In
`--web-only` mode the desktop profile is not copied; the tracked file remains
for opt-in desktop installs.

## Model route

Both profiles route to the same connection every harness in this repo uses:
Ollama Cloud through the OpenCode Console connection, OpenAI-compatible,
`deepseek-v4.1-flash` (displayed as `DeepSeek V4.1 Flash 1214`) with `max`
reasoning. The key is `OPENCODE_API_KEY`.

- Terminal `dsh` gets the key from the zsh pass loader.
- Desktop launches get it from `~/.config/dsh/env`, sourced by the Linux
  launcher before the app starts. On macOS the official app stores the key in
  its own credential store (Settings → Models); GUI launches do not read shell
  env.

## Daemon and interfaces

`dsh web` **is** the daemon: the harness core binds `127.0.0.1:3080` and serves
the web UI, its JSON API and WebSocket event streams. Every interface is a web
client of that one process:

- **Browser** opens the per-boot token URL once (`dsh-web-url` prints it from
  the journal); the token is exchanged for a signed session cookie, which
  authenticates API and WebSocket calls and survives daemon restarts until it
  expires (30 days). Reopen the token URL only after that.
- **Tauri desktop app** embeds the same web UI in its Chromium window. Its
  React shell talks to Rust over Tauri IPC (windows, tray, plugin manager,
  updates), Rust spawns and health-checks the harness process, and the embedded
  page talks directly to it on loopback. It runs `--profile desktop --port
  3080`; if 3080 is taken it picks a higher port.
- **systemd daemon** (`dsh/systemd/dsh-web.service`, deployed by `install.sh`,
  not enabled): runs the mise-pinned CLI as the browser daemon on 3080 with
  profile `web`. `systemctl --user enable --now dsh-web`, then `dsh-web-url`.

Only one process can own 3080, and both cores use the same `~/.dsh` data root:
prefer running **one at a time**. Enabling the daemon while the app is running
fails until the app's core releases the port; if the app starts with the daemon
on 3080 it falls back to a higher port, but two cores sharing `~/.dsh` can
contend on storages.

The unit does not force a permission mode. To let the daemon skip tool
approvals, set `DSH_PERMISSION_MODE=danger-full-access` in `~/.config/dsh/env`
(machine-local); never put it in the tracked unit.

## Periodic session archive

`dsh/systemd/ai-session-archive.timer` runs `dsh/bin/ai-session-archive` daily
at 16:00. Each run extracts every installed assistant into a staging directory,
keeps only conversations started that day, appends the unseen ones to that
day's archive, and rebuilds `ALL_CONVERSATIONS.jsonl` from the per-source files
(never from the previous combined file). It writes a metadata-only
`summary.json`. The Notion step receives only the new batch and writes one
portable transcript note per harness, with code-block transcripts; a later batch
is a new note, never an update. The first batch is the `Initial notes —
YYYY-MM-DD` index linking to its harness notes. The newest `AI_ARCHIVE_KEEP`
days (default 30) are kept; `latest` points at the newest day. The filter uses
the conversation start date, so a session started after the 16:00 run is not
retroactively archived.

Extraction is local (no model); the only remote call is the Notion notes. Each
harness note carries that harness's conversations in full, never the local
corpus path. Output lives outside
the fetched toolkit checkout, so it never pollutes that repository's working
tree. The Notion token comes from `pass agents/NOTION_API_TOKEN` (or
`NOTION_API_TOKEN`). `dsh/install.sh` deploys the script and units but does not enable
them:

```sh
systemctl --user enable --now ai-session-archive.timer
journalctl --user -u ai-session-archive
```

Override `AI_DATA_EXTRACTION_HOME`, `AI_ARCHIVE_ROOT`, or `AI_ARCHIVE_KEEP` in
`~/.config/ai-session-archive.env` (machine-local, optional).

## Commands

```sh
./install.sh               # install the app if missing; deploy config if absent
./install.sh --check       # print actions, change nothing
./install.sh --update      # re-download the app; replace deployed config (backs up first)
./install.sh --web-only    # deploy web config/daemon only; no desktop app
```

Without `--web-only`, the script installs the Linux AppImage under
`~/.local/opt/deepseek-harness-desktop/`, writes the launcher
`~/.local/bin/deepseek-harness-desktop`, the desktop entry, and extracts the
icon from the AppImage. On macOS it mounts the official dmg and copies the
`.app` into `/Applications`.

`bootstrap.sh` calls this from `setup_machine_specific` with `--web-only`, so a
fresh machine gets the web config and daemon without the desktop app. The first
desktop launch, when the app is installed opt-in, downloads the Harness runtime
and core.

## Linux notes

- **Rendering**: if the window or the first-run plugin page overlaps or draws
  with the wrong colors, enable XWayland in the app (`force_xwayland: true`)
  and relaunch — the app's documented Linux remedy. With it the onboarding
  page rendered correctly here.
- **Scale**: the desktop shell's UI scale is `zoom_factor` in
  `~/.local/share/dsh-tauri/.store.dat` (default `1.0`). `0.8` is a smaller,
  readable size on a 1920×1200 panel; the app keeps the value across restarts.
- **CLI PATH integration**: keep it off (`cli_link_enabled: false`). The app's
  shims already live in `~/.local/bin`, which the zsh config puts first; its
  PATH wiring appends marked blocks to `~/.zshrc`, and that file is a stow
  symlink into this repo, so the blocks would dirty the tracked tree.
- The distro `deepseek-dsh` package must not be installed (see above).
