#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# bootstrap.sh — dotfiles installer for macOS, Arch, Debian/Ubuntu
# Uses GNU Stow to symlink everything under ~/dotfiles/
# ─────────────────────────────────────────────────────────────
set -euo pipefail
IFS=$'\n\t'

DOTFILES_REPO="${DOTFILES_REPO:-${HOME}/dotfiles}"
DOTFILES_URL="${DOTFILES_URL:-https://github.com/ekajaya740/dotfiles.git}"

# ── utilities ────────────────────────────────────────────────
# Defined before the argument parser, which reports unknown flags via err().
info()  { printf "\033[1;34m[INFO]\033[0m  %s\n" "$*"; }
ok()    { printf "\033[1;32m[ OK ]\033[0m  %s\n" "$*"; }
warn()  { printf "\033[1;33m[WARN]\033[0m  %s\n" "$*"; }
err()   { printf "\033[1;31m[ERR]\033[0m  %s\n" "$*" >&2; }

has_cmd() { command -v "$1" &>/dev/null; }

SKIP_DEPS=false
SYNC_ONLY=false
ADOPT=false

# Package selection. Collected here as raw tokens because packages.sh is only
# available once the repo is in place; resolve_selection() runs after ensure_repo.
SELECTION=()
SELECT_ALL=false

# Each arm consumes exactly the arguments it needs; the loop must not also shift,
# or a single flag would run the body off the end of argv and die under set -u.
while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-deps) SKIP_DEPS=true; shift ;;
        --sync-only) SYNC_ONLY=true; shift ;;
        --adopt|-f|--force) ADOPT=true; shift ;;
        --only)
            [[ -n "${2:-}" ]] || { err "--only needs a value, e.g. --only omp,pi"; exit 1; }
            # Split on commas and whitespace so both --only a,b and --only "a b" work.
            IFS=', ' read -r -a _only <<< "$2"
            for _p in ${_only[@]+"${_only[@]}"}; do [[ -n "$_p" ]] && SELECTION+=("$_p"); done
            shift 2
            ;;
        --harness|--editor|--shell) SELECTION+=("${1#--}"); shift ;;
        --all) SELECT_ALL=true; shift ;;
        --help|-h)
            echo "Usage: bootstrap.sh [options]"
            echo ""
            echo "  --skip-deps    Skip installing system packages and tools (stow only)"
            echo "  --sync-only    Only restow symlinks, skip everything else"
            echo "  --adopt        Replace conflicting files with the repo's versions"
            echo ""
            echo "Package selection (default: all packages):"
            echo "  --only LIST    Stow only these, comma-separated"
            echo "                 e.g. --only omp,pi"
            echo "  --harness      Shortcut for the agent harness configs"
            echo "                 (omp pi)"
            echo "  --editor       Shortcut for nvim vim"
            echo "  --shell        Shortcut for zsh tmux"
            echo "  --all          Stow every package (the default)"
            echo ""
            echo "Available packages and groups are defined in scripts/packages.sh."
            exit 0
            ;;
        *) err "unknown flag: $1"; exit 1 ;;
    esac
done

# ── platform detection ──────────────────────────────────────
detect_platform() {
    case "$(uname -s)" in
        Darwin)  echo "macos"   ;;
        Linux)
            if [[ -f /etc/os-release ]]; then
                . /etc/os-release
                case "$ID" in
                    arch|archlinux|omarchy) echo "arch"  ;;
                    debian|ubuntu|pop|linuxmint)    echo "debian" ;;
                    *)                              echo "linux"  ;;
                esac
            else
                echo "linux"
            fi
            ;;
        *)       echo "unsupported" ;;
    esac
}
PLATFORM=$(detect_platform)

# ── sudo helper: prompt only when a step actually needs root ──
# sudo -n succeeds with passwordless or cached credentials; otherwise ask on the
# terminal. This lets one normal (non-root) run finish the bootstrap.
ensure_sudo() {
    if [[ $EUID -eq 0 ]]; then
        return 0  # already root
    fi
    if ! has_cmd sudo; then
        err "sudo is required for package installation but is not installed"
        return 1
    fi
    if sudo -n true 2>/dev/null; then
        return 0
    fi
    info "sudo is required to install system packages; you may be prompted for your password"
    if sudo -v; then
        return 0
    fi
    err "sudo authentication failed; run bootstrap.sh from a terminal or run 'sudo -v' first"
    return 1
}

# ── clone or update repo ────────────────────────────────────
ensure_repo() {
    if [[ -d "$DOTFILES_REPO/.git" ]]; then
        info "dotfiles repo exists — pulling latest"
        git -C "$DOTFILES_REPO" pull --ff-only 2>&1 || \
            warn "pull failed (uncommitted or diverged) — continuing with local repo"
    else
        info "cloning dotfiles repo"
        if [[ -d "$DOTFILES_REPO" ]]; then
            # non-git dir exists; back it up
            mv "$DOTFILES_REPO" "${DOTFILES_REPO}.bak.$(date +%s)"
        fi
        git clone "$DOTFILES_URL" "$DOTFILES_REPO"
    fi
    cd "$DOTFILES_REPO"
}

# ── package installation ────────────────────────────────────
# Some packages install a binary whose name differs from the package
# (ripgrep → rg, Debian's fd-find → fdfind). Probe the binary, not the
# package, or every run reinstalls them.
pkg_probe_cmd() {
    case "$1" in
        ripgrep) echo rg ;;
        fd-find) echo fdfind ;;
        *)       echo "$1" ;;
    esac
}

install_packages() {
    local missing=() pkg
    for pkg in "$@"; do
        has_cmd "$(pkg_probe_cmd "$pkg")" || missing+=("$pkg")
    done
    if [[ ${#missing[@]} -eq 0 ]]; then
        ok "all required packages already installed"
        return
    fi

    info "installing: ${missing[*]}"

    case $PLATFORM in
        macos)
            if ! has_cmd brew; then
                info "installing Homebrew"
                /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
                # ensure brew is on PATH for x86_64 and ARM
                if [[ -x /opt/homebrew/bin/brew ]]; then
                    eval "$(/opt/homebrew/bin/brew shellenv)"
                elif [[ -x /usr/local/bin/brew ]]; then
                    eval "$(/usr/local/bin/brew shellenv)"
                fi
            fi
            brew install "${missing[@]}"
            ;;

        arch)
            if ! ensure_sudo; then
                exit 1
            fi
            # prefer paru if available
            if has_cmd paru; then
                paru -S --noconfirm --needed "${missing[@]}"
            elif has_cmd yay; then
                yay -S --noconfirm --needed "${missing[@]}"
            else
                sudo pacman -S --noconfirm --needed "${missing[@]}"
            fi
            ;;

        debian)
            if ! ensure_sudo; then
                exit 1
            fi
            sudo apt-get update -qq
            sudo apt-get install -y -qq "${missing[@]}"
            ;;
    esac
}

# ── stow packages ────────────────────────────────────────────
# Package lists and the --no-folding rule live in scripts/packages.sh so the
# installers and the CI validator cannot drift apart. Sourced from the repo
# rather than the script's own directory, because bootstrap.sh is documented to
# be runnable straight from a curl'd copy — which means the repo may not exist
# yet, so this must run AFTER ensure_repo has cloned it.
load_packages() {
    local packages_sh="$DOTFILES_REPO/scripts/packages.sh"
    if [[ -f "$packages_sh" ]]; then
        # shellcheck source=scripts/packages.sh
        source "$packages_sh"
    else
        err "scripts/packages.sh not found in $DOTFILES_REPO"
        exit 1
    fi
}

# `claude/` is NOT stowed: the claude CLI rewrites ~/.claude/settings.json in
# place (destroying a symlink), and a plugin assembled from per-file symlinks is
# rejected. It is deployed by claude/install.sh instead.

# Runtime CLI tools each stow package needs. Emits command names; mapped to
# package names per platform in install_system_deps. Packages absent here need
# only what mise/RTK installs themselves.
selection_system_deps() {
    local pkg
    for pkg in "${STOW_SELECTION[@]}"; do
        case "$pkg" in
            zsh)       printf '%s\n' zsh fzf fd ;;
            tmux)      printf '%s\n' tmux ;;
            nvim)      printf '%s\n' rg shellcheck jq ;;
            vim)       printf '%s\n' rg fzf jq ;;
            omp|pi)    ;;  # toolchain comes from mise and RTK
        esac
    done | awk '!seen[$0]++'
}

# Install stow plus the tools the selected packages use — never the full set,
# so --only omp on Ubuntu does not pull tmux, zsh, or an unavailable lazygit.
install_system_deps() {
    local tool pkgs=() need_fd=false

    has_cmd stow || pkgs+=(stow)

    while IFS= read -r tool; do
        [[ -n "$tool" ]] || continue
        case "$tool" in
            fd)
                need_fd=true
                if [[ "$PLATFORM" == debian ]]; then
                    has_cmd fd || has_cmd fdfind || pkgs+=(fd-find)
                else
                    has_cmd fd || pkgs+=(fd)
                fi
                ;;
            rg) has_cmd rg || pkgs+=(ripgrep) ;;
            *)  has_cmd "$tool" || pkgs+=("$tool") ;;
        esac
    done < <(selection_system_deps)

    if [[ ${#pkgs[@]} -eq 0 ]]; then
        ok "all required packages already installed"
    else
        install_packages "${pkgs[@]}"
    fi

    # On Debian fd comes from fd-find as `fdfind`; expose it as `fd` only when
    # the selection actually needs it.
    if $need_fd && [[ "$PLATFORM" == debian ]] && has_cmd fdfind && ! has_cmd fd; then
        sudo ln -sf "$(command -v fdfind)" /usr/local/bin/fd 2>/dev/null \
            || warn "could not link fdfind to fd"
    fi
}

# Which packages this run should touch. Empty SELECTION (and --all) means every
# package; otherwise resolve_selection validates the names and expands groups.
resolve_packages() {
    if $SELECT_ALL || [[ ${#SELECTION[@]} -eq 0 ]]; then
        STOW_SELECTION=("${ALL_PACKAGES[@]}")
        return 0
    fi

    local resolved
    if ! resolved="$(resolve_selection ${SELECTION[@]+"${SELECTION[@]}"})"; then
        err "invalid package selection"
        exit 1
    fi
    [[ -n "$resolved" ]] || { err "no packages selected"; exit 1; }
    STOW_SELECTION=()
    while IFS= read -r pkg; do STOW_SELECTION+=("$pkg"); done <<< "$resolved"
}

stow_packages() {
    local adopt=$ADOPT

    info "stowing packages: $(IFS=' '; echo "${STOW_SELECTION[*]}")"
    $adopt && info "  --adopt mode: existing files will be replaced"

    # Un-stow first to avoid conflicts. This must cover the SAME set as the stow
    # loop below: unstowing everything and then stowing only a subset would
    # silently unlink the packages the user did not ask for.
    for pkg in ${STOW_SELECTION[@]+"${STOW_SELECTION[@]}"}; do
        if [[ -d "$DOTFILES_REPO/$pkg" ]]; then
            stow -D "$pkg" 2>/dev/null || true
        fi
    done

    # stow each package — skip on conflict unless --adopt
    for pkg in ${STOW_SELECTION[@]+"${STOW_SELECTION[@]}"}; do
        if [[ ! -d "$DOTFILES_REPO/$pkg" ]]; then
            warn "skipping $pkg — directory not found"
            continue
        fi

        local flags=()
        # --no-folding for packages whose target dir also holds app state.
        while IFS= read -r f; do
            [[ -n "$f" ]] && flags+=("$f")
        done < <(stow_flags_for "$pkg")

        if $adopt; then
            stow ${flags[@]+"${flags[@]}"} --adopt "$pkg" 2>&1 || warn "failed to stow $pkg"
        else
            local out
            out=$(stow ${flags[@]+"${flags[@]}"} "$pkg" 2>&1) && ok "stowed $pkg" || {
                warn "skipping $pkg — existing files conflict (use --adopt to replace)"
                warn "  $out"
            }
        fi
    done
}

# ── per-platform extras ─────────────────────────────────────
setup_macos_extras() {
    info "macOS extras"
    # iterm2 shell integration
    if ! has_cmd iterm2; then
        info "to install iTerm2: brew install --cask iterm2"
    fi
}

setup_arch_extras() {
    info "Arch extras"
    # nothing arch-specific beyond base packages for now
}

# ── oh-my-zsh ───────────────────────────────────────────────
setup_ohmyzsh() {
    if [[ -d "$HOME/.oh-my-zsh" ]]; then
        info "Oh My Zsh already installed"
    else
        info "installing Oh My Zsh"
        sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
    fi

    # custom plugins
    local ZSH_CUSTOM="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"

    if [[ ! -d "$ZSH_CUSTOM/plugins/zsh-autosuggestions" ]]; then
        info "installing zsh-autosuggestions"
        git clone https://github.com/zsh-users/zsh-autosuggestions "$ZSH_CUSTOM/plugins/zsh-autosuggestions"
    fi

    if [[ ! -d "$ZSH_CUSTOM/plugins/zsh-syntax-highlighting" ]]; then
        info "installing zsh-syntax-highlighting"
        git clone https://github.com/zsh-users/zsh-syntax-highlighting "$ZSH_CUSTOM/plugins/zsh-syntax-highlighting"
    fi
}

setup_powerlevel10k() {
    # Check if p10k is already available (repo or -git variant)
    if [[ -d "$HOME/.oh-my-zsh/custom/themes/powerlevel10k" ]] || \
       [[ -f /usr/share/zsh-theme-powerlevel10k/powerlevel10k.zsh-theme ]] || \
       pacman -Q zsh-theme-powerlevel10k-git 2>/dev/null; then
        ok "powerlevel10k already installed"
        return
    fi

    case $PLATFORM in
        macos)
            install_packages powerlevel10k
            ;;
        arch)
            install_packages zsh-theme-powerlevel10k
            ;;
        debian)
            local ZSH_CUSTOM="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"
            if [[ ! -d "$ZSH_CUSTOM/themes/powerlevel10k" ]]; then
                info "installing powerlevel10k from git"
                git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "$ZSH_CUSTOM/themes/powerlevel10k"
            fi
            ;;
    esac
}

# ── default shell ───────────────────────────────────────────
# current_login_shell — print the login shell recorded for the user. macOS
# keeps it in the Directory Service record, Linux in /etc/passwd; fall back to
# $SHELL when neither lookup works.
current_login_shell() {
    local shell_path=""
    case $PLATFORM in
        macos)
            shell_path="$(dscl . -read "/Users/$USER" UserShell 2>/dev/null \
                | awk '/UserShell:/ {print $2}')"
            ;;
        *)
            if has_cmd getent; then
                shell_path="$(getent passwd "$USER" 2>/dev/null | cut -d: -f7)"
            fi
            ;;
    esac
    printf '%s\n' "${shell_path:-${SHELL:-}}"
}

# setup_zsh_shell — make zsh the login shell automatically. No-op when it
# already is. Adds zsh to /etc/shells when missing (chsh refuses unlisted
# shells) and falls back to a warning with the manual command if the change
# fails, so bootstrap stays non-fatal.
setup_zsh_shell() {
    local zsh_path current candidate changed=false
    zsh_path="$(command -v zsh 2>/dev/null || true)"
    if [[ -z "$zsh_path" ]]; then
        for candidate in /bin/zsh /usr/bin/zsh /opt/homebrew/bin/zsh; do
            if [[ -x "$candidate" ]]; then
                zsh_path="$candidate"
                break
            fi
        done
    fi
    if [[ -z "$zsh_path" || ! -x "$zsh_path" ]]; then
        warn "zsh not found; leaving the login shell unchanged"
        return 0
    fi

    current="$(current_login_shell)"
    if [[ "$current" == "$zsh_path" ]]; then
        ok "login shell is already $zsh_path"
        return 0
    fi

    info "setting login shell to $zsh_path (currently ${current:-unknown})"
    if [[ -r /etc/shells ]] && ! grep -qxF "$zsh_path" /etc/shells 2>/dev/null; then
        if require_sudo; then
            printf '%s\n' "$zsh_path" | sudo tee -a /etc/shells >/dev/null 2>&1 \
                || warn "could not add $zsh_path to /etc/shells"
        else
            warn "$zsh_path is not in /etc/shells; add it before changing the shell"
        fi
    fi

    if require_sudo && sudo chsh -s "$zsh_path" "$USER" >/dev/null 2>&1; then
        changed=true
    elif chsh -s "$zsh_path" >/dev/null 2>&1; then
        changed=true
    fi

    if $changed || [[ "$(current_login_shell)" == "$zsh_path" ]]; then
        ok "login shell set to $zsh_path"
    else
        warn "could not change the login shell automatically; run: chsh -s $zsh_path"
    fi
    return 0
}

# ── mise (runtime version manager) ──────────────────────────
# mise tools required by the selection. A full install keeps the complete
# toolchain; --only pulls just what the chosen packages use.
selection_mise_tools() {
    if selection_is_full; then
        printf '%s\n' \
            node@lts yarn@latest pnpm@12.29.0 bun@1.4.5 go@1.26 \
            claude@2.1.339 make@latest neovim@stable vim@latest pi@latest
        return 0
    fi

    local pkg
    for pkg in "${STOW_SELECTION[@]}"; do
        case "$pkg" in
            omp)       printf '%s\n' node@lts bun@1.4.5 ;;
            pi)        printf '%s\n' node@lts pi@latest ;;
            nvim)      printf '%s\n' node@lts go@1.26 make@latest neovim@stable ;;
            vim)       printf '%s\n' node@lts go@1.26 vim@latest ;;
            zsh|tmux)  ;;
        esac
    done | awk '!seen[$0]++'
}

setup_mise() {
    local tools=() tool
    while IFS= read -r tool; do
        [[ -n "$tool" ]] && tools+=("$tool")
    done < <(selection_mise_tools)

    # zsh/.zshrc runs `mise activate zsh`, so zsh needs the binary even when
    # the selection has no mise-managed tools.
    if [[ ${#tools[@]} -eq 0 ]] && ! selection_includes zsh; then
        info "no mise tools required by the selected packages"
        return 0
    fi

    if ! has_cmd mise; then
        info "installing mise"
        curl -fsSL https://mise.run | MISE_QUIET=1 sh
    else
        ok "mise already installed"
    fi

    if [[ ${#tools[@]} -eq 0 ]]; then
        ok "mise installed for zsh activation"
        return 0
    fi

    # Source mise for this script session so `mise use` works
    local mise_bin
    mise_bin="$(command -v mise 2>/dev/null || echo "$HOME/.local/bin/mise")"
    if [[ -x "$mise_bin" ]]; then
        eval "$("$mise_bin" activate bash --shims)"
    fi

    # Bun global installs (oh-my-pi) must land under ~/.bun so the PATH entry
    # in ~/.zshenv finds them; bun otherwise writes its global bin to
    # ~/.cache/.bun. Put the bin dir on this script's PATH too so the omp
    # check below sees a freshly installed binary.
    export BUN_INSTALL="${BUN_INSTALL:-$HOME/.bun}"
    export PATH="$BUN_INSTALL/bin:$PATH"

    # Install the selected dev tools via mise. They are pinned deliberately so
    # a toolchain bump is a reviewable diff rather than an overnight surprise.
    info "installing $(IFS=', '; echo "${tools[*]}") via mise"
    mise use -g "${tools[@]}"

    # Project .nvmrc/.ruby-version/.python-version files resolve through mise,
    # so nvm/rbenv/pyenv are not needed.
    mise settings set not_found_auto_install true
    for tool in node ruby python; do
        mise settings add idiomatic_version_file_enable_tools "$tool"
    done

    ok "mise tools installed"

    if ! selection_includes omp; then
        return 0
    fi

    # omp (oh-my-pi) is not in the mise registry — install via bun
    if ! has_cmd omp; then
        info "installing oh-my-pi (omp) via bun"
        if has_cmd bun; then
            bun install -g @oh-my-pi/pi-coding-agent
        else
            curl -fsSL https://raw.githubusercontent.com/can1357/oh-my-pi/main/scripts/install.sh | sh
        fi
    else
        ok "omp already installed"
    fi

    # codebase-memory-mcp is enabled by default in omp's MCP config, so it must
    # exist or omp logs a spawn failure on startup. It is a plain npm package,
    # installed globally through mise's node so the binary lands on PATH as
    # `codebase-memory-mcp`.
    if ! has_cmd codebase-memory-mcp; then
        info "installing codebase-memory-mcp"
        mise use -g npm:codebase-memory-mcp@latest
    else
        ok "codebase-memory-mcp already installed"
    fi
}

# ── OpenDesign MCP (disabled by default) ─────────────────────
# mcp.json ships the open-design server with "enabled": false. Turning it on is
# a per-host act, so bootstrap only makes the command resolvable: it generates
# the wrappers and the user unit from tracked templates when this host has the
# OpenDesign checkout and its Node 24 toolchain. Nothing is enabled or started.
setup_opendesign_mcp() {
    local project="${OPENDESIGN_HOME:-$HOME/Documents/01-Projects/open-design}"
    local node_root

    if [ ! -f "$project/apps/daemon/dist/cli.js" ]; then
        info "skipping OpenDesign MCP: no checkout at $project"
        return 0
    fi

    # mise's `which` resolves a binary on PATH, not a tool@version; `where`
    # resolves the install root, which is what we append bin/node to.
    node_root="$(mise where node@24.24.0 2>/dev/null || true)"
    if [ -z "$node_root" ] || [ ! -x "$node_root/bin/node" ]; then
        warn "skipping OpenDesign MCP: install node with 'mise use -g node@24.24.0'"
        return 0
    fi

    install -d "$HOME/.local/bin"
    sed -e "s|@OPENDESIGN_NODE@|$node_root/bin/node|g" \
        -e "s|@OPENDESIGN_HOME@|$project|g" \
        "$DOTFILES_REPO/scripts/templates/od-open-design.template" \
        > "$HOME/.local/bin/od-open-design"
    cp "$DOTFILES_REPO/scripts/templates/opendesign-mcp.template" \
        "$HOME/.local/bin/opendesign-mcp"
    chmod 755 "$HOME/.local/bin/od-open-design" "$HOME/.local/bin/opendesign-mcp"
    ok "installed OpenDesign MCP wrappers (server stays disabled in mcp.json)"

    if has_cmd systemctl; then
        install -d "$HOME/.config/systemd/user"
        sed -e "s|@OPENDESIGN_HOME@|$project|g" \
            "$DOTFILES_REPO/scripts/templates/opendesign-headless.service.template" \
            > "$HOME/.config/systemd/user/opendesign-headless.service"
        systemctl --user daemon-reload >/dev/null 2>&1 \
            || warn "could not reload the user systemd manager"
        ok "installed opendesign-headless.service (not enabled)"
    fi
}

# ── Arduino-Nvim dependencies ────────────────────────────────
# Optional editor support: keep failures non-fatal so a laptop without the
# Arduino toolchain still completes bootstrap. README documents the core install.
setup_arduino() {
    info "checking Arduino-Nvim dependencies"
    export PATH="$HOME/.local/bin:$PATH"
    mkdir -p "$HOME/.local/bin"

    if ! has_cmd arduino-cli; then
        case $PLATFORM in
            arch|macos)
                install_packages arduino-cli || warn "could not install arduino-cli"
                ;;
            *)
                if ! BINDIR="$HOME/.local/bin" sh -c "$(curl -fsSL https://raw.githubusercontent.com/arduino/arduino-cli/master/install.sh)"; then
                    warn "could not install arduino-cli"
                fi
                ;;
        esac
    fi

    if ! has_cmd arduino-language-server; then
        case $PLATFORM in
            arch)
                install_packages arduino-language-server || warn "could not install arduino-language-server"
                ;;
            *)
                if has_cmd go; then
                    if ! GOBIN="$HOME/.local/bin" go install github.com/arduino/arduino-language-server@v0.7.7; then
                        warn "could not install arduino-language-server"
                    fi
                else
                    warn "go is unavailable; install arduino-language-server manually"
                fi
                ;;
        esac
    fi

    if ! has_cmd clangd; then
        case $PLATFORM in
            arch)
                install_packages clang || warn "could not install clangd"
                ;;
            debian)
                install_packages clangd || warn "could not install clangd"
                ;;
            *)
                warn "clangd is missing; install Xcode CLT or LLVM for Arduino LSP"
                ;;
        esac
    fi

    if has_cmd arduino-cli && has_cmd arduino-language-server && has_cmd clangd; then
        ok "Arduino-Nvim dependencies present"
    else
        warn "Arduino-Nvim is configured; finish the dependencies listed in README.md"
    fi
}

# ── neovim post-install ──────────────────────────────────────
setup_neovim() {
    # lazy.nvim auto-installs plugins on first launch
    info "neovim config ready — plugins will auto-install on first :Lazy sync or launch"
}


# ── machine-specific agent config ──────────────────────────
setup_machine_specific() {
    info "Applying machine-specific agent config..."

    # Claude Code deploy is a full-install step: claude is not a stow package,
    # so --only narrows away from it.
    if selection_is_full && [[ -f "$DOTFILES_REPO/claude/install.sh" ]]; then
        bash "$DOTFILES_REPO/claude/install.sh" || warn "claude MCP merge had errors (non-fatal)"
    fi

    # Config that lives outside this repo (a service on one host, an app's own
    # settings tree) is named in LOCAL-CONFIG.md, not linked into the tree.

    # RTK ships the harness extension files itself. A full selection refreshes
    # every installed harness; --only narrows the refresh to the selected
    # harnesses so a pulled tree matches the installed binary (scripts/rtk.sh).
    local rtk_agents=()
    if selection_is_full; then
        refresh_rtk_harnesses
    else
        selection_includes omp && rtk_agents+=(omp)
        selection_includes pi && rtk_agents+=(pi)
        if [[ ${#rtk_agents[@]} -gt 0 ]]; then
            refresh_rtk_harnesses "${rtk_agents[@]}"
        fi
    fi

    ok "Machine-specific config applied"

}

# ── post-stow checks ────────────────────────────────────────
post_install_checks() {
    info "running post-install checks"

    # Backup any existing files that would conflict
    # (stow will refuse if files already exist)

    # Ensure .zshenv.local exists (sourced by .zshenv) when zsh is selected
    if selection_includes zsh && [[ ! -f "$HOME/.zshenv.local" ]]; then
        info "creating ~/.zshenv.local from the tracked example"
        cp "$DOTFILES_REPO/zsh/.zshenv.local.example" "$HOME/.zshenv.local"
    fi

    # Fold hazard: tracked stow packages whose target dir also holds app state
    # must stay real directories, never symlinks into the repo — otherwise the
    # app writes state (sessions, tokens) into git. Mirrors STOW_NO_FOLDING.
    local folded=()
    local state_dirs=()
    selection_includes omp && state_dirs+=("$HOME/.omp")
    selection_includes pi && state_dirs+=("$HOME/.pi")
    for d in ${state_dirs[@]+"${state_dirs[@]}"}; do
        [[ -L "$d" ]] && folded+=("$d")
    done
    if [[ ${#folded[@]} -gt 0 ]]; then
        warn "state dir(s) folded into the repo: ${folded[*]}"
        warn "  fix: rm the symlink, mkdir -p it, then stow --no-folding <pkg>"
    fi

    # Validate YAML for the selected harness
    if selection_includes omp && has_cmd python3; then
        python3 -c "
import yaml, sys
for f in ['omp/.omp/agent/config.yml', 'omp/.omp/agent/models.yml']:
    try:
        yaml.safe_load(open(f))
        print(f'OK: {f}')
    except Exception as e:
        print(f'FAIL: {f} — {e}')
        sys.exit(1)
" 2>/dev/null && ok "OMP YAML configs valid" || warn "YAML validation skipped (missing pyyaml?)"
    fi
}

# ── main ────────────────────────────────────────────────────
main() {
    info "dotfiles bootstrap — platform: $PLATFORM"

    if [[ "$PLATFORM" == "unsupported" ]]; then
        err "unsupported platform: $(uname -s)"
        exit 1
    fi

    # Stow must own symlinks as the real user, and yay/paru refuse to run as
    # root. Package installation gets sudo on demand from ensure_sudo instead.
    if [[ $EUID -eq 0 ]]; then
        err "do not run bootstrap.sh with sudo/root"
        err "Run it as your normal user; it asks for sudo only when installing system packages."
        exit 1
    fi

    # 1. Clone / pull repo
    ensure_repo

    # Package lists and helpers now that the repo exists.
    load_packages
    # Resolve the selection before dependency installation so only the tools
    # the chosen packages need are pulled in.
    resolve_packages
    # shellcheck source=scripts/rtk.sh
    source "$DOTFILES_REPO/scripts/rtk.sh"

    if ! $SKIP_DEPS; then
        # 2. Install GNU Stow and the tools the selected packages need
        install_system_deps

        # 3. Platform extras
        case $PLATFORM in
            macos) setup_macos_extras ;;
            arch)  setup_arch_extras ;;
        esac

        # Lightpanda headless browser (optional; wired into no tracked config)
        if selection_is_full && ! has_cmd lightpanda; then
            info "installing Lightpanda"
            curl -fsSL https://pkg.lightpanda.io/install.sh | bash
        fi

        # rtk: the binary harness hooks shell out to
        if selection_includes omp || selection_includes pi; then
            install_rtk
        fi
    else
        info "skipping system package and tool installation (--skip-deps)"
    fi

    # Steps 4-6 install toolchains (mise, zsh stack incl. login shell). --sync-only
    # promises "only restow symlinks, skip everything else", so it must skip
    # these too — running them here used to upgrade tools under a plain restow.
    if $SYNC_ONLY; then
        info "skipping toolchain setup (--sync-only)"
    else
        # 4. mise (node, yarn, make, neovim, vim, pi)
        setup_mise

        # 4a. OpenDesign MCP wrappers and unit (server off in omp's mcp.json)
        if selection_includes omp; then
            setup_opendesign_mcp
        fi

        # 4b. Optional editor toolchain for .ino files
        if ! $SKIP_DEPS && selection_includes nvim; then
            setup_arduino
        fi

        # 5-6. Zsh stack (Oh My Zsh, login shell, Powerlevel10k)
        if selection_includes zsh; then
            setup_ohmyzsh
            setup_zsh_shell
            setup_powerlevel10k
        fi
    fi

    # 8. Stow the selected packages (all of them unless --only/--harness was given)
    stow_packages

    if $SYNC_ONLY; then
        ok "symlinks synced"
        return 0
    fi

    # 9. Machine-specific agent config (extensions, hooks, trust)
    setup_machine_specific

    if selection_includes nvim; then
        setup_neovim
    fi

    # 10. Validation
    post_install_checks

    # 11. Summary
    cat <<-'EOF'

    ─────────────────────────────────────────────
    ✓ Dotfiles bootstrap complete!

    Next steps:
      • Restart your shell or exec zsh:
          exec zsh

      • Launch Neovim to auto-install plugins:
          nvim +Lazy sync

      • Install platform-specific agents:
          macOS:  brew install omp
          Arch:   yay -S omp-bin
          Debian: install from respective package managers

      • For OMP, the config assumes the OpenCode Go endpoint.
        Set OPENCODE_API_KEY either in ~/.zshenv.local or in `pass`:
          pass insert <group>/OPENCODE_API_KEY
        zsh/.zsh-pass-env exports any pass entry whose filename is an
        uppercase env name, so the group is yours to choose.

      • On macOS, the login Keychain works too: list the names in
        DOTFILES_KEYCHAIN_KEYS (in ~/.zshenv.local) and add one item each:
          security add-generic-password -U -a "$USER" -s OPENCODE_API_KEY -w
        zsh/.zsh-keychain-env fills only what the other sources left empty.

    See ~/dotfiles/AGENTS.md for more details.
    ─────────────────────────────────────────────
EOF
}

main "$@"