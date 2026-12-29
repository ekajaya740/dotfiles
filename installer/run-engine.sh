#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# installer/run-engine.sh — the UI's one command line
#
# Deliberately tiny: tui.exec prints the whole command in its control row and
# DABT sizes that pane from the widest widget, so a long inline command
# collapses the layout. Arguments arrive in DOTFILES_UI_ARGS, the exit code
# goes to DOTFILES_UI_STATUS (the run page polls it).
# ─────────────────────────────────────────────────────────────
set -uo pipefail

REPO="${DOTFILES_REPO:?run-engine.sh: DOTFILES_REPO is unset}"
STATUS="${DOTFILES_UI_STATUS:?run-engine.sh: DOTFILES_UI_STATUS is unset}"

# apt/pacman installs and the fdfind symlink need sudo, and the engine's
# require_sudo() refuses a non-cached credential (`sudo -n true`). Prime it
# here, inside the PTY: the prompt shows in the output pane and the password
# goes through the control pane's input line. Root and macOS need no priming.
if [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1 &&
    { command -v apt-get >/dev/null 2>&1 || command -v pacman >/dev/null 2>&1; }; then
    sudo -v || true
fi

argv=()
if [ -n "${DOTFILES_UI_ARGS:-}" ]; then
    read -r -a argv <<< "$DOTFILES_UI_ARGS"
fi

bash "$REPO/bootstrap.sh" "${argv[@]}"
rc=$?
printf '%s' "$rc" > "$STATUS"
exit "$rc"
