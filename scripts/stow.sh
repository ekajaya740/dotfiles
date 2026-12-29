# ─────────────────────────────────────────────────────────────
# stow.sh — the stow pass shared by bootstrap.sh and sync-dotfiles.sh
#
# Both installers had their own copy of unstow-then-stow, which drifted in
# error handling. This is the only copy: they set STOW_ADOPT and call.
#
# Output falls back to plain text when the caller defines no info/ok/warn
# (sync-dotfiles.sh), the same way scripts/rtk.sh does.
# ─────────────────────────────────────────────────────────────

_stow_ok()   { if declare -F ok   >/dev/null; then ok "$*";   else echo "OK: $*"; fi; }
_stow_warn() { if declare -F warn >/dev/null; then warn "$*" >&2; else echo "WARN: $*" >&2; fi; }
_stow_info() { if declare -F info >/dev/null; then info "$*"; else echo "$*"; fi; }

# stow_selection <package>... — unstow exactly these, then stow them.
# STOW_ADOPT=1 replaces conflicting files; otherwise a conflict warns and skips
# the package instead of aborting the run.
stow_selection() {
    local pkg flags out target="${STOW_TARGET:-$HOME}"
    _stow_info "stowing packages: $(IFS=' '; echo "$*")"
    [[ "${STOW_ADOPT:-0}" == "1" ]] && _stow_info "  --adopt mode: existing files will be replaced"

    # Unstow the SAME set that is stowed below. Unstowing everything and stowing
    # a subset would silently unlink packages the caller did not ask for.
    for pkg in "$@"; do
        if [[ -d "$DOTFILES_REPO/$pkg" ]]; then
            stow -D -t "$target" "$pkg" 2>/dev/null || true
        fi
    done

    for pkg in "$@"; do
        if [[ ! -d "$DOTFILES_REPO/$pkg" ]]; then
            _stow_warn "skipping $pkg — directory not found"
            continue
        fi
        flags=()
        while IFS= read -r f; do
            [[ -n "$f" ]] && flags+=("$f")
        done < <(stow_flags_for "$pkg")

        if [[ "${STOW_ADOPT:-0}" == "1" ]]; then
            stow ${flags[@]+"${flags[@]}"} -t "$target" --adopt "$pkg" 2>&1 || _stow_warn "failed to stow $pkg"
        else
            out=$(stow ${flags[@]+"${flags[@]}"} -t "$target" "$pkg" 2>&1) && _stow_ok "stowed $pkg" || {
                _stow_warn "skipping $pkg — existing files conflict (use --adopt to replace)"
                _stow_warn "  $out"
            }
        fi
    done
}
