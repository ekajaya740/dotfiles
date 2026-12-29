#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# installer/dotfiles-tui.sh — DABT front-end for bootstrap.sh
#
# Collects packages, extras and the plan in a TUI, then runs the normal engine
# (`bootstrap.sh --no-input --no-ui …`) in a PTY pane, so there is one
# implementation of installs and the line flow stays the fallback.
#
# Started by `bootstrap.sh --ui` (or automatically when the host has Bash 5 and
# DABT). Runs directly too:
#   TUI_ROOT=/path/to/DinosAmazingBashTui bash installer/dotfiles-tui.sh
# ─────────────────────────────────────────────────────────────
APP_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO="${DOTFILES_REPO:-$HOME/dotfiles}"

if [ "${BASH_VERSINFO[0]:-0}" -lt 5 ]; then
    printf 'dotfiles UI needs Bash 5+ (this is %s). Use bootstrap.sh for the line flow.\n' \
        "${BASH_VERSION:-unknown}" >&2
    exit 1
fi
if [ ! -r "$REPO/scripts/packages.sh" ]; then
    printf 'dotfiles UI: no dotfiles repo at %s (set DOTFILES_REPO)\n' "$REPO" >&2
    exit 1
fi

# Identity must be set before sourcing tui.sh: it names the state folder and
# is read by the framework, not by this script.
# shellcheck disable=SC2034
TUI_APP_NAME="dotfiles-installer"
# shellcheck disable=SC2034
TUI_APP_TITLE="Dotfiles installer"
# shellcheck disable=SC2034
TUI_APP_DESC="Pick stow packages and extras, then run bootstrap.sh"
# shellcheck disable=SC2034
TUI_APP_ENTRY="dotfiles-tui.sh"

# shellcheck source=../scripts/ui.sh
source "$REPO/scripts/ui.sh"
if ! TUI_ROOT="$(dabt_root)"; then
    printf 'dotfiles UI: DABT not found. Install it with: %s\n' "$(dabt_install_hint)" >&2
    exit 1
fi
export TUI_ROOT

source "$TUI_ROOT/lib/tui.sh"

# The engine's own data. bootstrap.sh reads the same three files, so the UI
# cannot offer a package or an extra the installer does not know. Exported so
# installer/run-engine.sh finds bootstrap.sh when the app is started directly.
export DOTFILES_REPO="$REPO"
# shellcheck source=../scripts/packages.sh
source "$REPO/scripts/packages.sh"
# shellcheck source=../scripts/extras.sh
source "$REPO/scripts/extras.sh"
# shellcheck source=../scripts/deps.sh
source "$REPO/scripts/deps.sh"

# Status file the run page polls; removed on any exit path.
UI_STATUS="${TMPDIR:-/tmp}/dotfiles-ui-status.$$"
export DOTFILES_UI_STATUS="$UI_STATUS"
cleanup_ui_tmp() { rm -f "$UI_STATUS"; return 0; }
tui.hook.on exit cleanup_ui_tmp

tui.start_cached "$APP_DIR/config/home.xml"
