# ─────────────────────────────────────────────────────────────
# rtk.sh — the rtk binary and its harness files, shared by the installers
#
# Sourced by bootstrap.sh (fresh machine) and sync-dotfiles.sh (daily pull +
# restow) so both behave identically. Keep the two callers consistent: they must
# never grow their own copy of these steps.
#
# rtk ships its harness extension files itself (`rtk init`), so the tracked
# copies in omp/, pi/ and opencode/ are refreshed from the installed binary
# rather than hand-maintained. Those paths are symlinks into the stow packages,
# so an upstream change lands as a dotfiles diff to commit instead of drifting
# silently.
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

# refresh_rtk_harnesses — rewrite the tracked extension files from the installed
# binary. Only omp, pi and opencode carry a file this repo tracks; Claude reads
# its hook from the settings template instead, and cursor/hermes keep their hook
# config machine-local, so neither is refreshed here.
refresh_rtk_harnesses() {
    if ! command -v rtk >/dev/null 2>&1; then
        _rtk_warn "rtk missing; harness extensions not refreshed"
        return 0
    fi
    local agent
    for agent in omp pi; do
        if rtk init --agent "$agent" --global --auto-patch >/dev/null 2>&1; then
            _rtk_ok "rtk $agent extension synced"
        else
            _rtk_warn "rtk $agent extension not synced"
        fi
    done
    if rtk init --opencode --global --auto-patch >/dev/null 2>&1; then
        _rtk_ok "rtk opencode plugin synced"
    else
        _rtk_warn "rtk opencode plugin not synced"
    fi
    return 0
}
