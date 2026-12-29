# ─────────────────────────────────────────────────────────────
# rtk.sh — the rtk binary and its harness files, shared by the installers
#
# Sourced by bootstrap.sh (fresh machine) and sync-dotfiles.sh (daily pull +
# restow) so both behave identically. Keep the two callers consistent: they must
# never grow their own copy of these steps.
#
# rtk ships its harness extension files itself (`rtk init`), so the tracked
# copies in omp/ and pi/ are refreshed from the installed binary
# rather than hand-maintained. Those paths are symlinks into the stow packages,
# so an upstream change lands as a dotfiles diff to commit instead of drifting
# silently. Every other harness rtk can hook user-globally is initialized too
# when the harness is present on the host; its hook config stays machine-local.
# ─────────────────────────────────────────────────────────────

# Output helpers: bootstrap.sh defines info/ok/warn, sync-dotfiles.sh does not.
# Use them when present so the callers keep their own formatting.
_rtk_ok()   { if declare -F ok   >/dev/null; then ok "$*";   else echo "OK: $*"; fi; }
_rtk_warn() { if declare -F warn >/dev/null; then warn "$*"; else echo "WARN: $*" >&2; fi; }
_rtk_info() { if declare -F info >/dev/null; then info "$*"; else echo "$*"; fi; }

# install_rtk — install through rtk's own installer, never a copied release
# asset: the script resolves the latest tag, verifies the SHA-256 and writes
# ~/.local/bin. rtk has no self-updater, so DOTFILES_RTK_UPDATE=1 is the upgrade
# path. Idempotent and non-fatal: agent hooks fail open without the binary.
install_rtk() {
    if command -v rtk >/dev/null 2>&1 && [[ "${DOTFILES_RTK_UPDATE:-0}" != "1" ]]; then
        _rtk_ok "rtk already installed ($(rtk --version 2>/dev/null | awk '{print $2}'))"
        return 0
    fi
    _rtk_info "installing rtk with its own installer"
    if curl -fsSL https://raw.githubusercontent.com/rtk-ai/rtk/refs/heads/master/install.sh | sh; then
        _rtk_ok "rtk $(rtk --version 2>/dev/null | awk '{print $2}') installed"
    else
        _rtk_warn "rtk install failed; agent hooks stay inert until the binary exists"
    fi
    return 0
}

# Harnesses rtk can initialize user-globally. Project-scoped targets (windsurf,
# cline, kilocode, kimi) write rules into the current project even with
# --global, so they are not refreshed here.
RTK_GLOBAL_HARNESSES=(omp pi claude opencode gemini codex copilot hermes cursor trae antigravity droid vibe)

# _rtk_harness_present <command> [path...] — true when the harness CLI is on
# PATH or in bun's global bin, or one of its config paths exists. Detection
# keeps refresh from creating config trees for harnesses this host does not use.
_rtk_harness_present() {
    local cmd="$1" path
    shift
    if command -v "$cmd" >/dev/null 2>&1 || [[ -x "$HOME/.bun/bin/$cmd" ]]; then
        return 0
    fi
    for path in "$@"; do
        if [[ -e "$path" ]]; then
            return 0
        fi
    done
    return 1
}

# _rtk_bounded <seconds> <command...> — cap a child that may wait on a
# network registry. macOS has no `timeout`; gtimeout comes with coreutils.
_rtk_bounded() {
    local secs="$1"
    shift
    if command -v timeout >/dev/null 2>&1; then
        timeout "$secs" "$@"
    elif command -v gtimeout >/dev/null 2>&1; then
        gtimeout "$secs" "$@"
    else
        "$@"
    fi
}

# _rtk_init_harness <agent> — run `rtk init` for one user-global harness from
# $HOME. Codex rejects --auto-patch and its global init is non-interactive
# without it. stdin is /dev/null: rtk reads the terminal when it has one, and
# under the installer that terminal is the app's PTY, where it waits forever.
_rtk_init_harness() {
    local agent="$1"
    case "$agent" in
        opencode) (cd "$HOME" && _rtk_bounded 120 rtk init --opencode --global --auto-patch) ;;
        gemini)   (cd "$HOME" && _rtk_bounded 120 rtk init --gemini --global --auto-patch) ;;
        codex)    (cd "$HOME" && _rtk_bounded 120 rtk init --codex --global) ;;
        copilot)  (cd "$HOME" && _rtk_bounded 120 rtk init --copilot --global --auto-patch) ;;
        *)        (cd "$HOME" && _rtk_bounded 120 rtk init --agent "$agent" --global --auto-patch) ;;
    esac </dev/null >/dev/null 2>&1
}

# refresh_rtk_harnesses [agent...] — initialize rtk for the named harnesses
# (bootstrap --only scopes the selection), or with no arguments for every
# global harness present on the host. omp and pi carry tracked files this repo
# ships; the rest (claude, opencode, gemini, codex, copilot, hermes, cursor,
# trae, antigravity, droid, vibe) keep their hook config machine-local. Without
# arguments only harnesses whose CLI or config dir exists are touched, so no
# stray config trees are created.
refresh_rtk_harnesses() {
    if ! command -v rtk >/dev/null 2>&1; then
        _rtk_warn "rtk missing; harness hooks not refreshed"
        return 0
    fi
    local agent
    if [[ $# -gt 0 ]]; then
        for agent in "$@"; do
            if _rtk_init_harness "$agent"; then
                _rtk_ok "rtk $agent hooks synced"
            else
                _rtk_warn "rtk $agent hooks not synced"
            fi
        done
        return 0
    fi
    for agent in "${RTK_GLOBAL_HARNESSES[@]}"; do
        case "$agent" in
            omp)         _rtk_harness_present omp "$HOME/.omp" || continue ;;
            pi)          _rtk_harness_present pi "$HOME/.pi" || continue ;;
            claude)      _rtk_harness_present claude "$HOME/.claude" || continue ;;
            opencode)    _rtk_harness_present opencode "${XDG_CONFIG_HOME:-$HOME/.config}/opencode" || continue ;;
            gemini)      _rtk_harness_present gemini "$HOME/.gemini" || continue ;;
            codex)       _rtk_harness_present codex "$HOME/.codex" || continue ;;
            copilot)     _rtk_harness_present copilot "$HOME/.copilot" || continue ;;
            hermes)      _rtk_harness_present hermes "$HOME/.hermes" || continue ;;
            cursor)      _rtk_harness_present cursor "$HOME/.cursor" || _rtk_harness_present cursor-agent "$HOME/.cursor" || continue ;;
            trae)        _rtk_harness_present trae "$HOME/.trae" || continue ;;
            antigravity) _rtk_harness_present antigravity "$HOME/.gemini/antigravity-cli" || continue ;;
            droid)       _rtk_harness_present droid "$HOME/.factory" || continue ;;
            vibe)        _rtk_harness_present vibe "$HOME/.vibe" || continue ;;
        esac
        if _rtk_init_harness "$agent"; then
            _rtk_ok "rtk $agent hooks synced"
        else
            _rtk_warn "rtk $agent hooks not synced"
        fi
    done
    return 0
}
