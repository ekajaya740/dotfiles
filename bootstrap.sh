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
STOW_ONLY=false
ADOPT=false
PLAN=false
ASSUME_YES=false
NO_INPUT=false
NO_UI=false
WITH_EXTRAS=()
WITHOUT_EXTRAS=()

# Package selection. Collected here as raw tokens because packages.sh is only
# available once the repo is in place; resolve_selection() runs after ensure_repo.
SELECTION=()

# Each arm consumes exactly the arguments it needs; the loop must not also shift,
# or a single flag would run the body off the end of argv and die under set -u.
while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-deps) SKIP_DEPS=true; shift ;;
        --stow-only) STOW_ONLY=true; shift ;;
        --plan) PLAN=true; shift ;;
        --no-ui) NO_UI=true; shift ;;
        --yes|-y) ASSUME_YES=true; shift ;;
        --no-input) NO_INPUT=true; shift ;;
        --with)
            [[ -n "${2:-}" ]] || { err "--with needs a value, e.g. --with claude,arduino"; exit 1; }
            IFS=', ' read -r -a _with <<< "$2"
            for _e in ${_with[@]+"${_with[@]}"}; do [[ -n "$_e" ]] && WITH_EXTRAS+=("$_e"); done
            shift 2
            ;;
        --without)
            [[ -n "${2:-}" ]] || { err "--without needs a value, e.g. --without zsh-stack"; exit 1; }
            IFS=', ' read -r -a _without <<< "$2"
            for _e in ${_without[@]+"${_without[@]}"}; do [[ -n "$_e" ]] && WITHOUT_EXTRAS+=("$_e"); done
            shift 2
            ;;
        --adopt) ADOPT=true; shift ;;
        --only)
            [[ -n "${2:-}" ]] || { err "--only needs a value, e.g. --only omp,pi"; exit 1; }
            # Split on commas and whitespace so both --only a,b and --only "a b" work.
            IFS=', ' read -r -a _only <<< "$2"
            for _p in ${_only[@]+"${_only[@]}"}; do [[ -n "$_p" ]] && SELECTION+=("$_p"); done
            shift 2
            ;;
        --help|-h)
            echo "Usage: bootstrap.sh [options]"
            echo ""
            echo "  (no flag)      Open the installer UI and pick packages and extras."
            echo "                 Needs Bash 5 + DABT on a terminal; missing pieces"
            echo "                 are offered once."
            echo "  --no-ui        Skip the UI and run the line flow"
            echo "  --plan         Print the phases and extras it would run, change nothing"
            echo "  --stow-only    Only restow symlinks, skip everything else"
            echo "  --skip-deps    Skip package and toolchain installs (stow and checks only)"
            echo "  --adopt        Replace conflicting files with the repo's versions"
            echo ""
            echo "Scripted runs. The UI itself calls this form, and these flags never"
            echo "open it:"
            echo "  --only LIST    Restow only these packages, comma-separated"
            echo "                 e.g. --only omp,pi (the default is every package)"
            echo ""
            echo "Optional extras (the UI asks; non-interactive defaults to off):"
            echo "  --with LIST    Enable extras: claude opendesign codebase-memory"
            echo "                 arduino zsh-stack lightpanda (or 'all')"
            echo "  --without LIST Disable extras even when applicable"
            echo "  --yes          Accept every applicable extra without asking"
            echo "  --no-input     Never prompt; leave extras off unless --with names them"
            echo ""
            echo "rtk is not an extra: it installs and refreshes whenever a harness is"
            echo "selected, and Claude's hooks are initialized with the claude extra."
            echo ""
            echo "Available packages and groups are defined in scripts/packages.sh;"
            echo "extras in scripts/extras.sh."
            exit 0
            ;;
        --ui)
            err "--ui is gone: the UI is the default; --no-ui gives the line flow"
            exit 1
            ;;
        --harness|--editor|--shell)
            err "$1 is gone: the UI toggles groups; scripted runs use --only"
            exit 1
            ;;
        --all)
            err "--all is gone: every package is already the default"
            exit 1
            ;;
        --sync-only)
            err "--sync-only is now --stow-only"
            exit 1
            ;;
        --dry-run)
            err "--dry-run is now --plan"
            exit 1
            ;;
        -f|--force)
            err "$1 is gone: use --adopt to replace conflicting files"
            exit 1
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

# as_root <command...> — run with privilege: direct when already root (a
# root container often has no sudo at all), sudo otherwise.
as_root() {
    if [[ $EUID -eq 0 ]]; then
        "$@"
    else
        sudo "$@"
    fi
}

# ── clone or update repo ────────────────────────────────────
ensure_repo() {
    if [[ -d "$DOTFILES_REPO/.git" ]]; then
        if $PLAN; then
            # --plan promises "change nothing": no pull, no clone.
            info "plan: using the local repo, not pulling"
        else
            info "dotfiles repo exists — pulling latest"
            git -C "$DOTFILES_REPO" pull --ff-only 2>&1 || \
                warn "pull failed (uncommitted or diverged) — continuing with local repo"
        fi
    else
        if $PLAN; then
            err "no dotfiles repo at $DOTFILES_REPO — clone it, then run --plan"
            exit 1
        fi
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
    local force=false missing=() pkg
    # --force installs even when the probe succeeds: `bash` resolves to the
    # 3.2 that macOS ships, so the probe cannot tell us the version is too old.
    if [[ "${1:-}" == "--force" ]]; then
        force=true
        shift
    fi
    for pkg in "$@"; do
        if $force || ! has_cmd "$(pkg_probe_cmd "$pkg")"; then
            missing+=("$pkg")
        fi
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
                as_root pacman -S --noconfirm --needed "${missing[@]}"
            fi
            ;;

        debian)
            if ! ensure_sudo; then
                exit 1
            fi
            as_root apt-get update -qq
            as_root apt-get install -y -qq "${missing[@]}"
            ;;
    esac
}

# ── dependencies ─────────────────────────────────────────────
# Every package this repo installs is one row in scripts/deps.sh; the UI reads
# the same rows to show the plan. There is no second list.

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
        # shellcheck source=scripts/extras.sh
        source "$DOTFILES_REPO/scripts/extras.sh"
        # shellcheck source=scripts/stow.sh
        source "$DOTFILES_REPO/scripts/stow.sh"
        # shellcheck source=scripts/deps.sh
        source "$DOTFILES_REPO/scripts/deps.sh"
        # shellcheck source=scripts/ui.sh
        source "$DOTFILES_REPO/scripts/ui.sh"
    else
        err "scripts/packages.sh not found in $DOTFILES_REPO"
        exit 1
    fi
}

# `claude/` is NOT stowed: the claude CLI rewrites ~/.claude/settings.json in
# place (destroying a symlink), and a plugin assembled from per-file symlinks is
# rejected. It is deployed by claude/install.sh instead.

# Install the required rows plus the OS packages the selected stow packages
# need — never the full set, so --only omp on Ubuntu does not pull tmux or zsh.
# Names and platform mappings come from scripts/deps.sh.
install_system_deps() {
    local name pkg pkgs=() need_fd=false

    case $PLATFORM in
        macos|arch|debian) ;;
        *) warn "no package manager mapping for platform: $PLATFORM" ;;
    esac

    while IFS= read -r name; do
        [[ -n "$name" ]] || continue
        [[ "$name" == fd ]] && need_fd=true
        _dep_installed "$name" && continue
        pkg="$(dep_platform_pkg "$name")"
        if [[ -z "$pkg" ]]; then
            warn "$name: no package for $PLATFORM — install it by hand"
            continue
        fi
        pkgs+=("$pkg")
    done < <(deps_required; deps_for_selection)

    if [[ ${#pkgs[@]} -eq 0 ]]; then
        ok "all required packages already installed"
    else
        install_packages "${pkgs[@]}"
    fi

    # Debian ships fd as `fdfind`; the shell config and the probe expect `fd`.
    if $need_fd && [[ "$PLATFORM" == debian ]] && has_cmd fdfind && ! has_cmd fd; then
        as_root ln -sf "$(command -v fdfind)" /usr/local/bin/fd 2>/dev/null \
            || warn "could not link fdfind to fd"
    fi
}

# stow is the one dependency the stow phase cannot skip, so --stow-only still
# installs it when the host has none.
ensure_stow() {
    has_cmd stow && return 0
    info "stow is required for the stow phase — installing it"
    install_packages stow
}

# Which packages this run should touch. Empty SELECTION means every
# package; otherwise resolve_selection validates the names and expands groups.
resolve_packages() {
    if [[ ${#SELECTION[@]} -eq 0 ]]; then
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
    if $ADOPT; then export STOW_ADOPT=1; else export STOW_ADOPT=0; fi
    stow_selection "${STOW_SELECTION[@]}"
}

# ── phases ───────────────────────────────────────────────────
phase() {
    printf '\n\033[1;35m▸ %s\033[0m\n' "$*"
}

# _list_has <needle> <item>... — comma/space flags already split by the parser.
_list_has() {
    local needle="$1" item
    shift
    for item in "$@"; do
        [[ "$item" == "$needle" ]] && return 0
    done
    return 1
}

# interactive — can we ask a question? /dev/tty covers `curl | bash`, where
# stdin is the script and a bare read would consume it.
interactive() {
    if [[ -t 0 ]]; then
        return 0
    fi
    # Opening /dev/tty is the only honest test: -r alone is true on some
    # sandboxes where the open later fails ("Device not configured").
    ( : </dev/tty ) 2>/dev/null
}

ask_yes() {
    local reply=""
    if [[ -r /dev/tty ]]; then
        read -r -p "  $1 [y/N] " reply </dev/tty || reply=""
    else
        read -r -p "  $1 [y/N] " reply || reply=""
    fi
    [[ "$reply" == [yY]* ]]
}

# resolve_extras — decide which optional steps run, in EXTRA_NAMES order.
# Explicit --with/--without win; --yes accepts everything applicable; piped or
# --no-input runs leave extras off. --plan never prompts.
resolve_extras() {
    local extra want
    EXTRAS_ENABLED=()
    for extra in "${EXTRA_NAMES[@]}"; do
        extra_applies "$extra" || continue
        if _list_has "$extra" "${WITHOUT_EXTRAS[@]+"${WITHOUT_EXTRAS[@]}"}"; then
            want=false
        elif _list_has "$extra" "${WITH_EXTRAS[@]+"${WITH_EXTRAS[@]}"}" || _list_has all "${WITH_EXTRAS[@]+"${WITH_EXTRAS[@]}"}"; then
            want=true
        elif $ASSUME_YES; then
            want=true
        elif $PLAN || $NO_INPUT || ! interactive; then
            want=false
        else
            if ask_yes "$(extra_description "$extra")?"; then want=true; else want=false; fi
        fi
        if $want; then EXTRAS_ENABLED+=("$extra"); fi
    done
    return 0
}

print_plan() {
    local pkg extra status
    echo "  packages: $(IFS=' '; echo "${STOW_SELECTION[*]}")"
    echo "  extras:"
    for extra in "${EXTRA_NAMES[@]}"; do
        status=off
        extra_enabled "$extra" && status=on
        if extra_applies "$extra"; then
            printf '    %-13s %s — %s\n' "$extra" "$status" "$(extra_description "$extra")"
        else
            printf '    %-13s n/a — does not apply to this selection\n' "$extra"
        fi
    done
    echo "  phases:"
    if $STOW_ONLY; then
        echo "    repo → selection → plan → stow"
    elif $SKIP_DEPS; then
        echo "    repo → selection → plan → stow → machine → verify"
    else
        echo "    repo → selection → plan → install → stow → machine → verify"
    fi
}

# ── optional installs ────────────────────────────────────────
install_optionals() {
    local extra
    for extra in ${EXTRAS_ENABLED[@]+"${EXTRAS_ENABLED[@]}"}; do
        case "$extra" in
            claude)          deploy_claude ;;
            opendesign)      setup_opendesign_mcp ;;
            codebase-memory) setup_codebase_memory_mcp ;;
            arduino)         setup_arduino ;;
            zsh-stack)       setup_ohmyzsh; setup_zsh_shell; setup_powerlevel10k ;;
            lightpanda)      install_lightpanda ;;
        esac
    done
}

deploy_claude() {
    if [[ ! -f "$DOTFILES_REPO/claude/install.sh" ]]; then
        warn "claude/install.sh missing; skipping Claude deploy"
        return 0
    fi
    bash "$DOTFILES_REPO/claude/install.sh" || warn "Claude config merge had errors (non-fatal)"
    refresh_rtk_harnesses claude
    setup_omp_acp
}

# Claude is consumed inside omp over ACP, from the registry stowed with omp
# (~/.omp/agent/extensions/acp/agents.json). This verifies the live file
# instead of writing a second copy, and names what is missing when it is not
# usable: the provider entry, or the npx that launches the adapter.
setup_omp_acp() {
    local registry="$HOME/.omp/agent/extensions/acp/agents.json"

    if ! selection_includes omp; then
        info "omp not selected — ACP bridge not deployed; Claude works standalone"
        return 0
    fi
    if [[ ! -f "$registry" ]]; then
        warn "omp ACP registry missing: $registry (run: stow --no-folding omp)"
        return 0
    fi

    if has_cmd python3 && python3 - "$registry" <<'PY'
import json, sys
try:
    doc = json.load(open(sys.argv[1]))
except Exception as exc:
    sys.exit(f"registry is not valid JSON: {exc}")
agents = doc.get("agents") or []
sys.exit(0 if any(a.get("provider") == "claude-code" for a in agents) else 1)
PY
    then
        ok "omp ACP: claude-code provider registered"
    else
        warn "omp ACP: no claude-code provider in $registry"
    fi

    if has_cmd npx; then
        ok "omp ACP: adapter launches through npx"
    else
        warn "omp ACP: npx missing — install node (mise) or the adapter cannot start"
    fi
}

install_lightpanda() {
    if has_cmd lightpanda; then
        ok "lightpanda already installed"
        return 0
    fi
    info "installing Lightpanda"
    curl -fsSL https://pkg.lightpanda.io/install.sh | bash || warn "Lightpanda install failed (non-fatal)"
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
            printf '%s\n' "$zsh_path" | as_root tee -a /etc/shells >/dev/null 2>&1 \
                || warn "could not add $zsh_path to /etc/shells"
        else
            warn "$zsh_path is not in /etc/shells; add it before changing the shell"
        fi
    fi

    if require_sudo && as_root chsh -s "$zsh_path" "$USER" >/dev/null 2>&1; then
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
# The toolchain rows live in scripts/deps.sh next to the OS packages, so a
# package's needs are one file to read.
setup_mise() {
    local tools=() tool
    while IFS= read -r tool; do
        [[ -n "$tool" ]] && tools+=("$tool")
    done < <(deps_mise_for_selection)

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
        # Bounded: a registry that stalls mid-download otherwise hangs the whole
        # install with no output. The harness hooks fail open without omp.
        if has_cmd bun; then
            _bounded 300 bun install -g @oh-my-pi/pi-coding-agent \
                || warn "oh-my-pi install timed out or failed; retry: bun install -g @oh-my-pi/pi-coding-agent"
        else
            _bounded 300 bash -c 'curl -fsSL https://raw.githubusercontent.com/can1357/oh-my-pi/main/scripts/install.sh | sh' \
                || warn "oh-my-pi install timed out or failed"
        fi
    else
        ok "omp already installed"
    fi

}

# codebase-memory-mcp is enabled by default in omp's MCP config, so without it
# omp logs a spawn failure on startup. Optional because it is a separate npm
# package: install it with --with codebase-memory.
setup_codebase_memory_mcp() {
    if has_cmd codebase-memory-mcp; then
        ok "codebase-memory-mcp already installed"
        return 0
    fi
    info "installing codebase-memory-mcp"
    mise use -g npm:codebase-memory-mcp@latest || warn "codebase-memory-mcp install failed"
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
# timeout(1) is GNU/coreutils; macOS ships none. Bound the network-bound
# steps when a timeout exists so a hung fetch cannot wedge the installer.
_bounded() {
    local secs="$1"
    shift
    if has_cmd timeout; then
        timeout "$secs" "$@"
    elif has_cmd gtimeout; then
        gtimeout "$secs" "$@"
    else
        "$@"
    fi
}

# mason_configured_packages — the ensure_installed list from the nvim config.
# Read with `-u NONE`: plugins/mason.lua is a plain table, so this loads no
# plugin, starts no lazy bootstrap, and downloads nothing. Starting the full
# config here used to clone every plugin and drop that progress on stdout.
mason_configured_packages() {
    local nvim_bin
    nvim_bin="$(command -v nvim 2>/dev/null || true)"
    [[ -n "$nvim_bin" ]] || return 1
    _bounded 60 "$nvim_bin" -u NONE --headless -c 'lua
local path = vim.fn.stdpath("config") .. "/lua/plugins/mason.lua"
local ok, spec = pcall(dofile, path)
if not ok or type(spec) ~= "table" then return end
for _, entry in ipairs(spec) do
    local opts = type(entry) == "table" and entry.opts or nil
    if type(opts) == "table" and type(opts.ensure_installed) == "table" then
        for _, name in ipairs(opts.ensure_installed) do io.write(name, "\n") end
    end
end' -c qa 2>/dev/null
}

# mason_report — say which configured LSP/DAP/linter packages Mason has not
# installed. Installation stays explicit: opening nvim or :MasonInstall.
mason_report() {
    local dir="${XDG_DATA_HOME:-$HOME/.local/share}/nvim/mason/packages"
    local name configured=0 missing=()

    while IFS= read -r name; do
        [[ -n "$name" ]] || continue
        configured=$((configured + 1))
        [[ -d "$dir/$name" ]] || missing+=("$name")
    done < <(mason_configured_packages || true)

    if [[ $configured -eq 0 ]]; then
        info "Mason: no ensure_installed list read from the nvim config"
        return 0
    fi
    if [[ ${#missing[@]} -eq 0 ]]; then
        ok "Mason: all $configured configured packages installed"
    else
        # Join explicitly: bootstrap sets IFS to newline/tab, so ${arr[*]}
        # would print one name per line and wreck the message.
        local names
        names="$(IFS=' '; echo "${missing[*]}")"
        warn "Mason: ${#missing[@]}/$configured configured packages missing: $names"
        warn "  install them: nvim '+MasonInstall $names' +qa"
    fi
}

nvim_plugin_count() {
    python3 - "$DOTFILES_REPO/nvim/.config/nvim/lazy-lock.json" <<'PY' 2>/dev/null || true
import json, sys
print(len(json.load(open(sys.argv[1]))))
PY
}

setup_neovim() {
    local nvim_bin count
    nvim_bin="$(command -v nvim 2>/dev/null || true)"
    if [[ -z "$nvim_bin" ]]; then
        warn "nvim not on PATH — skipping plugin sync and the Mason audit"
        return 0
    fi

    # `Lazy install` fetches exactly what lazy-lock.json pins; `sync` would
    # also git-update every plugin (slow, and unpinned changes mid-install).
    # Updating stays the explicit `:Lazy sync`. --skip-deps promises no
    # installs, so it keeps the audit only.
    if $SKIP_DEPS; then
        info "skipping the plugin sync (--skip-deps); auditing Mason only"
    else
        info "installing pinned Neovim plugins (headless Lazy install)"
        if _bounded 900 "$nvim_bin" --headless "+Lazy! install" +qa >/dev/null 2>&1; then
            ok "Neovim plugins installed"
        else
            warn "Neovim plugin install failed or timed out; run :Lazy install inside nvim"
        fi
    fi

    count="$(nvim_plugin_count)"
    if [[ -n "$count" ]]; then
        ok "lazy-lock.json pins $count plugins"
    fi

    mason_report
}


# ── machine-specific agent config ──────────────────────────
setup_machine_specific() {
    info "Applying machine-specific agent config..."

    # rtk is core, not an extra: every harness hook shells out to it. Refresh
    # the harnesses this run stows; Claude's hooks come with its deploy extra
    # (deploy_claude) so an unselected Claude install is never initialized.
    local rtk_agents=()
    selection_includes omp && rtk_agents+=(omp)
    selection_includes pi && rtk_agents+=(pi)
    if [[ ${#rtk_agents[@]} -gt 0 ]]; then
        refresh_rtk_harnesses "${rtk_agents[@]}"
    fi

    # Config that lives outside this repo (a service on one host, an app's own
    # settings tree) is named in LOCAL-CONFIG.md, not linked into the tree.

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

# ── installer UI ────────────────────────────────────────────
# The UI is a DABT app (installer/) that collects the selection and runs this
# same script with explicit flags, so there is one implementation of installs.
# The UI is the default picker: a bare `./bootstrap.sh` on a terminal opens it.
# Flags never override the non-interactive contract: --no-input and --yes
# promise the run does not wait for a human, so they stay on the line flow.
ui_requested() {
    if $NO_UI || $STOW_ONLY || $SKIP_DEPS || $PLAN || $NO_INPUT || $ASSUME_YES; then
        return 1
    fi
    # A real terminal is the only requirement. Bash 5 and DABT are not gates:
    # launch_ui offers to install them once, and declining falls back here.
    interactive
}

ensure_bash5() {
    local bash5
    if bash5="$(find_bash5)"; then
        printf '%s\n' "$bash5"
        return 0
    fi

    # Homebrew is the only macOS path, and it is not installed silently here:
    # the UI is optional, so a missing brew is a message, not a side effect.
    if [[ "$PLATFORM" == macos ]] && ! has_cmd brew; then
        err "the installer UI needs Bash 5 and Homebrew is not installed; run 'brew install bash' or ./bootstrap.sh --no-ui"
        return 1
    fi
    case $PLATFORM in
        macos|arch|debian) ;;
        *)
            err "the installer UI needs Bash 5; no package manager mapping for $PLATFORM. Use ./bootstrap.sh --no-ui"
            return 1
            ;;
    esac

    if $ASSUME_YES || { interactive && ask_yes "Bash 5 is missing — install it with the platform package manager?"; }; then
        # --force: the probe finds the old bash, but the version is the problem.
        if [[ "$PLATFORM" == macos ]]; then
            brew install bash || { err "brew install bash failed"; return 1; }
        else
            install_packages --force bash
        fi
        if bash5="$(find_bash5)"; then
            printf '%s\n' "$bash5"
            return 0
        fi
        err "bash 5 is still missing after the install attempt; install it by hand and rerun"
        return 1
    fi

    err "the installer UI needs Bash 5 (macOS: brew install bash); then rerun, or use --no-ui"
    return 1
}

ensure_dabt() {
    if dabt_root >/dev/null; then
        dabt_root
        return 0
    fi
    if $ASSUME_YES || { interactive && ask_yes "DABT (the TUI framework) is not installed — install it now?"; }; then
        info "installing DABT"
        curl -fsSL "$DABT_REPO/raw/main/install.sh" | bash -s -- --yes \
            || { err "DABT install failed"; return 1; }
        dabt_root
        return
    fi
    err "DABT is required for the installer UI; install it with: $(dabt_install_hint)"
    return 1
}

# launch_ui — start the app, or return 1 so main can fall back to the line flow.
launch_ui() {
    local bash5 root
    bash5="$(find_bash5)" || bash5="$(ensure_bash5)" || return 1
    root="$(dabt_root)" || root="$(ensure_dabt)" || return 1
    export TUI_ROOT="$root"
    export DOTFILES_REPO
    # Prefill: the raw tokens this run was given; the UI expands groups.
    local preselect prewith prewithout
    preselect="$(IFS=' '; echo "${SELECTION[*]-}")"
    prewith="$(IFS=' '; echo "${WITH_EXTRAS[*]-}")"
    prewithout="$(IFS=' '; echo "${WITHOUT_EXTRAS[*]-}")"
    export DOTFILES_PRESELECT="$preselect"
    export DOTFILES_PREWITH="$prewith"
    export DOTFILES_PREWITHOUT="$prewithout"
    $ADOPT && export DOTFILES_UI_ADOPT=1
    local app="$DOTFILES_REPO/installer/dotfiles-tui.sh"
    # exec, so quitting the UI ends the run instead of falling into the line
    # flow; check the path first because a failed exec kills the shell and the
    # fallback would never run.
    [[ -r "$app" ]] || { err "installer UI app missing: $app"; return 1; }
    info "starting the installer UI (bash: $bash5)"
    exec "$bash5" "$app"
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
    load_packages
    resolve_packages

    if ui_requested && ! launch_ui; then
        warn "installer UI did not start — continuing with the line flow"
    fi

    resolve_extras
    # shellcheck source=scripts/rtk.sh
    source "$DOTFILES_REPO/scripts/rtk.sh"

    if $PLAN; then
        phase "plan"
        print_plan
        return 0
    fi

    phase "install"
    if $STOW_ONLY; then
        info "skipping install phases (--stow-only)"
    elif $SKIP_DEPS; then
        info "skipping install phases (--skip-deps)"
    else
        install_system_deps
        case $PLATFORM in
            macos) setup_macos_extras ;;
            arch)  setup_arch_extras ;;
        esac

        # Toolchains every harness needs.
        setup_mise
        if selection_includes omp || selection_includes pi || extra_enabled claude; then
            install_rtk
        fi

        # Everything optional, decided in resolve_extras.
        install_optionals
    fi

    phase "stow"
    ensure_stow
    stow_packages

    if $STOW_ONLY; then
        ok "symlinks synced"
        return 0
    fi

    phase "machine"
    setup_machine_specific
    if selection_includes nvim; then
        setup_neovim
    fi

    phase "verify"
    post_install_checks

    phase "done"
    cat <<-'EOF'

    ─────────────────────────────────────────────
    ✓ Dotfiles bootstrap complete!

    Next steps:
      • Restart your shell or exec zsh:
          exec zsh

      • Neovim plugins are installed from lazy-lock.json. To update them:
          nvim "+Lazy sync"

      • omp and pi were installed by this script (bun/mise). If an install
        phase was skipped, rerun without --skip-deps or --stow-only.

      • Re-run with --plan to see the packages, extras, and phases a run
        would use without changing anything.

      • For OMP, the config assumes the OrcaRouter gateway.
        Set ORCAROUTER_API_KEY either in ~/.zshenv.local or in `pass`:
          pass insert <group>/ORCAROUTER_API_KEY
        zsh/.zsh-pass-env exports any pass entry whose filename is an
        uppercase env name, so the group is yours to choose.

      • On macOS, the login Keychain works too: list the names in
        DOTFILES_KEYCHAIN_KEYS (in ~/.zshenv.local) and add one item each:
          security add-generic-password -U -a "$USER" -s ORCAROUTER_API_KEY -w
        zsh/.zsh-keychain-env fills only what the other sources left empty.

      • The installer UI needs Bash 5 and DABT; plain `./bootstrap.sh` opens
        it and picks packages and extras. `--no-ui` keeps this line flow;
        `--plan` previews a run.

    See ~/dotfiles/AGENTS.md for more details.
    ─────────────────────────────────────────────
EOF
}

main "$@"