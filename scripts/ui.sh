# ─────────────────────────────────────────────────────────────
# ui.sh — prerequisites for the DABT installer UI
#
# Shared by bootstrap.sh (line flow, finds the UI) and
# installer/dotfiles-tui.sh (the app, finds DABT). Kept Bash 3.2-safe: the
# whole point is to run before a Bash 5 exists.
#
# The UI is optional. bootstrap.sh launches it when it is asked for (--ui) or,
# with no flags, when it is both possible and interactive; every failure here
# is a reason to run the line flow, never a reason to abort.
# ─────────────────────────────────────────────────────────────

DABT_REPO="https://github.com/DinosaursAreCute/DinosAmazingBashTui"

# dabt_install_hint — the one-line install command, for error messages.
dabt_install_hint() {
    printf 'curl -fsSL %s/raw/main/install.sh | bash -s -- --yes\n' "$DABT_REPO"
}

# find_bash5 — print a Bash >= 5 binary. BASH5 overrides the search.
find_bash5() {
    local c
    for c in "${BASH5:-}" /opt/homebrew/bin/bash /usr/local/bin/bash \
             "$(command -v bash 2>/dev/null || true)" /bin/bash; do
        [ -n "$c" ] && [ -x "$c" ] || continue
        if "$c" -c '[ "${BASH_VERSINFO[0]}" -ge 5 ]' 2>/dev/null; then
            printf '%s\n' "$c"
            return 0
        fi
    done
    return 1
}

# dabt_root — print DABT's program folder (the one holding lib/tui.sh).
dabt_root() {
    local c p _
    if [ -n "${TUI_ROOT:-}" ] && [ -r "$TUI_ROOT/lib/tui.sh" ]; then
        printf '%s\n' "$TUI_ROOT"
        return 0
    fi
    if [ -n "${DABT_ROOT:-}" ] && [ -r "$DABT_ROOT/lib/tui.sh" ]; then
        printf '%s\n' "$DABT_ROOT"
        return 0
    fi
    c="$(command -v dabt 2>/dev/null || true)"
    if [ -z "$c" ]; then
        c="$HOME/.local/share/dabt/bin/dabt"
        [ -e "$c" ] || return 1
    fi
    # Resolve the bin/dabt symlink without GNU readlink -f (absent on macOS).
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        p="$(readlink "$c" 2>/dev/null || true)"
        [ -n "$p" ] || break
        case "$p" in
            /*) c="$p" ;;
            *)  c="$(dirname "$c")/$p" ;;
        esac
    done
    c="$(cd -P "$(dirname "$c")/.." 2>/dev/null && pwd -P)" || return 1
    [ -r "$c/lib/tui.sh" ] || return 1
    printf '%s\n' "$c"
}
