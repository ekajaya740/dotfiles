# dotfiles

Personal configuration for Neovim (LazyVim + coc.nvim), Vim, tmux, zsh,
[oh-my-pi](https://github.com/can1357/oh-my-pi), [Pi](https://github.com/earendil-works/pi),
and Claude Code.
Everything is stowed into `$HOME` with GNU Stow, except the pieces noted below.

**Neovim includes:**
- [rest.nvim](https://github.com/rest-nvim/rest.nvim) - HTTP client for testing APIs directly from `.http` files (see [AGENTS.md](./AGENTS.md) for usage)
- [Arduino-Nvim](https://github.com/yuukiflow/Arduino-Nvim) - compile, upload, serial monitor, library manager, and LSP for `.ino` sketches

**AI harnesses** mostly ride the same **OpenCode Go** endpoint, so they share a
model catalog (Claude Code is the exception — it keeps Anthropic's own API):

- **oh-my-pi (OMP)** - AI coding agent for the terminal (`omp` CLI), with OpenCode Go model roles. It is also the ACP hub: Claude Code and any future Codex/Antigravity ACP adapter are registered as omp providers from `omp/.omp/agent/extensions/acp/agents.json` (see [AGENTS.md](./AGENTS.md#acp-agents))
- **Pi** - playground harness; its only tracked config is the RTK extension. The throughput plugin (`npm:omp-throughput`) is machine-local app state, not tracked
- **Claude Code** - stays on Anthropic's own API (no `ANTHROPIC_BASE_URL`). No plugin is wired from this repo: `jev-router`, which asked TypeSafe Jev (via OrcaRouter SystemOne) which agent and model a subagent call needed, went with the broken jev CLI (see [AGENTS.md](./AGENTS.md))

## Repository Layout

### Stowed packages

Deployed by `stow <package>` (see `bootstrap.sh`); the package name is the
top-level directory.

- `nvim/.config/nvim/` -> `~/.config/nvim`
- `vim/.vimrc`, `vim/.vim/` -> `~/.vimrc`, `~/.vim`
- `tmux/.tmux.conf` -> `~/.tmux.conf`
- `zsh/.zshenv` -> `~/.zshenv`
- `zsh/.zshenv.local.example` -> `~/.zshenv.local.example` (reference for the gitignored `~/.zshenv.local`; `bootstrap.sh` seeds a missing local file from it)
- `zsh/.zprofile` -> `~/.zprofile`
- `zsh/.zshrc` -> `~/.zshrc`
- `zsh/.p10k.zsh` -> `~/.p10k.zsh` (placeholder, run `p10k configure` to generate)
- `omp/.omp/agent/config.yml` -> `~/.omp/agent/config.yml` (settings, model roles)
- `omp/.omp/agent/models.yml` -> `~/.omp/agent/models.yml` (custom providers & models)
- `omp/.omp/agent/mcp.json` -> `~/.omp/agent/mcp.json` (MCP servers)
- `omp/.omp/agent/extensions/rtk.ts` -> `~/.omp/agent/extensions/rtk.ts` (RTK command rewrite; written by `rtk init`, refreshed on bootstrap/pull)
- `omp/.omp/agent/extensions/acp/{index.js,agents.json}` -> `~/.omp/agent/extensions/acp/` (ACP provider bridge and its agent registry)
- `pi/.pi/agent/extensions/rtk.ts` -> `~/.pi/agent/extensions/rtk.ts` (RTK command rewrite; the only tracked Pi config)
- `pi-roam/.config/pi/server/default/models.json` -> `~/.config/pi/server/default/models.json` (**optional**: `--only pi-roam`; the same `console-ollama-cloud` provider OMP uses, plus a pinned Node 26.15.1 wrapper at `~/.local/bin/pi-roam` because Pi Roam is Node-only)
- `omarchy/.config/hypr/` -> `~/.config/hypr` (Hyprland/Omarchy; **Arch-only, stow by hand** — not in `STOW_PACKAGES`)

`omp` and `pi` share their target directory with app-managed state
(databases, sessions, credentials), so they must be stowed with `--no-folding`
(handled by `bootstrap.sh` and `sync-dotfiles.sh` via `STOW_NO_FOLDING`).

### Stowing a subset

`bootstrap.sh` and `sync-dotfiles.sh` both take `--only`, and the UI is how you
pick interactively. A fresh machine can take just the harness configs:

```bash
./bootstrap.sh --only omp,pi --skip-deps --stow-only   # harness configs only
./bootstrap.sh --only harness --stow-only              # group name works too
./sync-dotfiles.sh --stow-only --only harness          # daily sync, harness only
```

### Optional extras

Installs that touch more than the stowed files are opt-in: bootstrap asks once
per applicable extra (default no) and never asks when stdin is not a terminal.

The installer UI is the default: a bare `./bootstrap.sh` opens it on a terminal
with Bash 5 and offers to install
[DABT](https://github.com/DinosaursAreCute/DinosAmazingBashTui) once if it is
missing. Without Bash 5 or a terminal it uses the line flow. The UI only picks
packages and extras, then runs this same script in a pane.

```bash
./bootstrap.sh                             # the installer UI (offers to install Bash 5 + DABT)
./bootstrap.sh --no-ui                     # the line flow instead
./bootstrap.sh --plan                      # show packages, extras, phases; change nothing
./bootstrap.sh --with claude,arduino       # enable specific extras
./bootstrap.sh --yes                       # accept every applicable extra
./bootstrap.sh --no-input                  # never prompt (extras stay off)
./bootstrap.sh --without zsh-stack         # force one off
```

| Extra | Runs when | Does |
| --- | --- | --- |
| `claude` | Claude Code is installed | `claude/install.sh` merge + `rtk init claude` |
| `opendesign` | `omp` selected | MCP wrappers; server stays disabled |
| `codebase-memory` | `omp` selected | `codebase-memory-mcp` npm package |
| `arduino` | `nvim` selected | Arduino-Nvim toolchain |
| `zsh-stack` | `zsh` selected | Oh My Zsh, login shell change, p10k |
| `lightpanda` | full selection | Lightpanda headless browser |

`rtk` is not an extra: it installs and refreshes whenever a harness is selected,
because every harness hook shells out to it. Claude's hooks are initialized with
the `claude` extra, which also checks omp's ACP registration for `claude-code`.
Extras live in `scripts/extras.sh`.

Selecting `nvim` also runs a headless `:Lazy install` (pinned plugins only, no
updates; `--skip-deps` skips it) and audits the Mason list: missing
LSP/DAP/linter packages are reported with the `:MasonInstall` command, never
downloaded implicitly.

Groups (`harness`, `editor`, `shell`) and the package list live in
`scripts/packages.sh`, shared by both scripts and the CI validator. Selecting a
subset never unlinks the packages you left out.

### Not stowed (installer scripts and tooling)

- `claude/.claude/settings.json` -> merged into `~/.claude/settings.json` by `claude/install.sh` (plugin and marketplace enablement, permission bypass, and agent-stack Bash allow rules; no model keys, no status line)
- `claude/.claude/mcp.json.template` -> merged into `~/.claude.json` by `claude/install.sh` (user-scope MCP servers)
- `LOCAL-CONFIG.md` -> tracked note listing config that lives outside this repo, with where each piece lives and how to promote it; reasoning in [docs/local-config.md](./docs/local-config.md)
- `docs/secrets.md` -> how the shell reaches a secret: precedence, `pass` and macOS Keychain naming rules, moving a key off `~/.zshenv.local`, verification, troubleshooting
- `local-config.example.md` -> template for a per-host, gitignored `local-config.local` symlink to `~/local-config.md` — that host's own promotion backlog (see *Local config* in [AGENTS.md](./AGENTS.md))
- `hypr-lua/omarchy4/` -> Omarchy 4 Lua port (not yet stowed)
- `~/.agents/skills` (a symlink to the separate `ekajaya740/skills` collection repo) -> **not tracked**; third-party agent skills, see *Agent Skills* below

### Repo tooling and CI

- `scripts/packages.sh` -> the single source of truth for package lists, groups, and the `--no-folding` rule; sourced by both installers and the validator
- `scripts/deps.sh` -> the one dependency manifest (`name|category|trigger|brew|apt|pacman|probe`): `required` (every run), `ui` (Bash 5), `system` (per selected package), `mise` (toolchain); read by the installers, the UI, and the validator
- `scripts/ui.sh` -> finds a Bash 5 binary and DABT for the installer UI
- `installer/` -> the DABT installer UI (`dotfiles-tui.sh` + `config/` pages); not stowed, not a package
- `scripts/validate.sh` -> the check suite (ShellCheck, JSON, YAML, `stow --simulate`, changelog); run it locally with `make validate`
- `scripts/release_dotfiles.py` -> tags the version at the top of `CHANGELOG.md`
- `scripts/templates/` -> installer sources for the OpenDesign MCP wrappers and the `opendesign-headless` user unit; `bootstrap.sh` fills in the host's checkout and Node 24 paths, and leaves the MCP server disabled in `mcp.json`
- `CHANGELOG.md` -> drives releases; the newest `## [x.y.z]` section is what ships
- `.github/workflows/validate.yml` -> runs `scripts/validate.sh` on every push and PR
- `.github/workflows/release.yml` -> on a `CHANGELOG.md` bump to `main`, tags `vX.Y.Z` and publishes the release

## Dependencies

`scripts/deps.sh` is the one manifest: OS packages and mise toolchains, with the
Homebrew, apt and pacman name for each and the packages that need it. Do not
restate the list here — `./bootstrap.sh --plan` prints what this host would
install, and the category table is in
[AGENTS.md](./AGENTS.md#installer-ui).

- The installer UI additionally needs Bash 5 and DABT; it offers both, and the line flow never requires them.
- `bun` (installed by mise) is required by oh-my-pi, which is not in the mise registry: `bun install -g @oh-my-pi/pi-coding-agent`.
- `tidy` (`rest.nvim` formatter) is not a manifest row; install it from your package manager.

### Recommended

- `ripgrep`, `fd`, `fzf`, `tree-sitter`
- `lua-language-server`, `stylua`, `shellcheck`, `shfmt`
- `graphviz` (for `graphviz.vim`)
- `chafa` (media preview tooling)
- `arduino-cli`, `arduino-language-server`, `clangd` (Arduino-Nvim; on Arch: `sudo pacman -S arduino-cli arduino-language-server clang`)

`bootstrap.sh --with arduino` installs the Arduino tools on supported
platforms. Configure the CLI once after installing it:

```bash
arduino-cli config init
arduino-cli core install arduino:avr
```

### Zsh

- **Oh My Zsh** - Framework for managing zsh configuration
- **Powerlevel10k** - Prompt theme
- **Default shell** - `bootstrap.sh` sets zsh as the login shell when it is not already
- **Bun path** - `BUN_INSTALL` and `~/.bun/bin` are exported from `.zshenv`, so non-interactive shells and agent hooks find bun (completions stay in `.zshrc`)
- **Plugins** (custom, must install separately):
  - `zsh-autosuggestions` - Fish-like autosuggestions
  - `zsh-syntax-highlighting` - Real-time syntax highlighting

### Optional by environment

### Platform Detection

The zsh configuration automatically detects your platform:

 **Omarchy** - Detected via `/etc/os-release` ID, `~/.local/share/omarchy`, `~/.config/omarchy`, or `Hyprland` desktop
 **Arch Linux** - Detected via `/etc/os-release` ID matching `arch`, `archlinux`, or `omarchy`
 **macOS** - Detected via `uname`

Omarchy-specific behavior:
 Uses bundled powerlevel10k from `$DOTFILES_OMARCHY_HOME/zsh/plugins/powerlevel10k` if available
 Skips `startx` in `.zprofile` (Omarchy uses Wayland/Hyprland)
 Sets `DOTFILES_IS_OMARCHY=1` and `DOTFILES_OMARCHY_HOME` environment variables

- Linux clipboard helpers: `xclip` (X11) and/or `wl-clipboard` (Wayland)
- Android/iOS simulator tools if you use `telescope-simulators.nvim`
- JDK 17+ if you use Java via `coc-java`

## Install Dependencies

### Quick install (recommended)

The `bootstrap.sh` script handles everything including mise, node, yarn, make, neovim, vim, pi, and omp:

```bash
bash bootstrap.sh
```

To install only one package's config and dependencies, pass `--only`
(e.g. `bash bootstrap.sh --only omp`); group names (`harness`, `editor`,
`shell`) work there too. The UI is the interactive way to pick. See
[AGENTS.md](./AGENTS.md#selecting-packages) for the exact scope.

### Manual install

#### mise (runtime version manager)

```bash
curl https://mise.run | sh
mise use -g node@lts yarn@latest pnpm@12.29.0 bun@1.4.5 go@1.26 claude@2.1.339 make@latest neovim@stable vim@latest pi@latest
```

#### macOS (Homebrew)

```bash
xcode-select --install
brew install git stow tmux zsh jq tidy-html5 ripgrep fd fzf tree-sitter lua-language-server stylua shellcheck shfmt graphviz chafa
brew install powerlevel10k
# If not using mise for neovim/vim/node/yarn/pnpm/bun/make:
# brew install neovim vim node yarn make bun
```

#### Arch Linux (pacman)

```bash
sudo pacman -S --needed git stow tmux zsh base-devel jq tidy ripgrep fd fzf tree-sitter lua-language-server stylua shellcheck shfmt graphviz chafa xclip wl-clipboard
# If not using mise for neovim/vim/node/yarn/pnpm/bun/make:
# sudo pacman -S --needed neovim vim nodejs npm yarn make bun
```

### Arch Linux (yay)

Use this if you prefer a single command through AUR helper flow, or if a package is temporarily missing in official repos.

```bash
yay -S --needed git stow tmux zsh base-devel jq tidy ripgrep fd fzf tree-sitter lua-language-server stylua shellcheck shfmt graphviz chafa xclip wl-clipboard
# If not using mise for neovim/vim/node/yarn/pnpm/bun/make:
# yay -S --needed neovim vim nodejs npm yarn make bun-bin
# Powerlevel10k (AUR)
yay -S --needed zsh-theme-powerlevel10k-git
```

### Install Oh My Zsh

```bash
sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
```

### Install Custom Zsh Plugins

```bash
# zsh-autosuggestions
git clone https://github.com/zsh-users/zsh-autosuggestions ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/zsh-autosuggestions

# zsh-syntax-highlighting
git clone https://github.com/zsh-users/zsh-syntax-highlighting.git ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/zsh-syntax-highlighting
```

## For Humans

### 1) Clone

```bash
git clone <your-repo-url> ~/dotfiles
```

### 2) Back up existing config

```bash
[ -e ~/.config/nvim ] && mv ~/.config/nvim ~/.config/nvim.bak.$(date +%Y%m%d-%H%M%S)
[ -e ~/.tmux.conf ] && mv ~/.tmux.conf ~/.tmux.conf.bak.$(date +%Y%m%d-%H%M%S)
[ -e ~/.zshenv ] && mv ~/.zshenv ~/.zshenv.bak.$(date +%Y%m%d-%H%M%S)
[ -e ~/.zprofile ] && mv ~/.zprofile ~/.zprofile.bak.$(date +%Y%m%d-%H%M%S)
[ -e ~/.zshrc ] && mv ~/.zshrc ~/.zshrc.bak.$(date +%Y%m%d-%H%M%S)
[ -e ~/.p10k.zsh ] && mv ~/.p10k.zsh ~/.p10k.zsh.bak.$(date +%Y%m%d-%H%M%S)
[ -e ~/.omp/agent/config.yml ] && mv ~/.omp/agent/config.yml ~/.omp/agent/config.yml.bak.$(date +%Y%m%d-%H%M%S)
[ -e ~/.omp/agent/models.yml ] && mv ~/.omp/agent/models.yml ~/.omp/agent/models.yml.bak.$(date +%Y%m%d-%H%M%S)
```

### 3) Symlink this repo into home config paths

```bash
cd ~/dotfiles
stow nvim tmux zsh vim

# omp and pi share their target directory with app state, so they
# must not be folded (see STOW_NO_FOLDING in scripts/packages.sh).
stow --no-folding omp pi
```

### 4) Install mise and dev tools

```bash
curl https://mise.run | sh
mise use -g node@lts yarn@latest pnpm@12.29.0 bun@1.4.5 go@1.26 claude@2.1.339 make@latest neovim@stable vim@latest pi@latest
```

### 5) Install oh-my-pi (omp)

```bash
bun install -g @oh-my-pi/pi-coding-agent
# or: curl -fsSL https://raw.githubusercontent.com/can1357/oh-my-pi/main/scripts/install.sh | sh
```

### 6) First run

- Open `nvim` and let `lazy.nvim` install plugins.
- Coc will auto-install configured extensions on first startup (Java support comes from `coc-java`).
- Install TPM if needed: `git clone https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm`, then press `prefix + I` in tmux.
- Run `p10k configure` to set up your powerlevel10k prompt (installs Meslo Nerd Font for icons).
- Restart your shell or run `exec zsh` to activate mise and all tools.
- Run `omp` once before stowing to create `~/.omp/agent/` with local state, then `stow omp` to symlink config files.
- Run `claude` once so `~/.claude/` exists, then deploy its config: `bash claude/install.sh` (merges `settings.json` and the MCP servers).

## Validation and Releases

One script holds every check, and CI runs that same script, so a green local run
means a green pipeline:

```bash
make validate          # or: ./scripts/validate.sh
```

It runs ShellCheck over the shell scripts, parses every JSON and YAML config,
dry-runs `stow` for every stowed package, and validates `CHANGELOG.md`. Every check
is fail-closed — a missing tool or a broken file exits non-zero.

### Cutting a release

Releases come from `CHANGELOG.md`: add a `## [x.y.z] - YYYY-MM-DD` section at the
top with the release notes and merge to `main`. CI then tags `vX.Y.Z` and
publishes a GitHub release from those notes. To see what is pending, or to
tag locally:

```bash
make release-check                              # what would be released?
python3 scripts/release_dotfiles.py --tag       # create the tag locally
```

`make lint-shell` still runs ShellCheck over just the zsh configs; it is
informational, because ShellCheck does not understand zsh syntax.

## Keybindings

See [KEYBINDINGS.md](./KEYBINDINGS.md) for a complete reference of custom keybindings for tmux, Neovim, and zsh.

## For Agents

See [AGENTS.md](./AGENTS.md) for automation and CI-style setup guidelines.
