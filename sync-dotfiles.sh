#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# sync-dotfiles.sh — daily pull + restow for dotfiles
# ─────────────────────────────────────────────────────────────
set -euo pipefail

DOTFILES="${HOME}/dotfiles"

# Fail loudly up front. `stow` is invoked below under `set -e`, so a bare
# `cd`/missing tool would abort mid-run with a confusing exit code.
[[ -d "$DOTFILES/.git" ]] || { echo "ERROR: no dotfiles repo at $DOTFILES"; exit 1; }
command -v stow >/dev/null || { echo "ERROR: stow is not installed"; exit 1; }

# ── package selection ────────────────────────────────────────
# Same flags as bootstrap.sh. Names and groups come from scripts/packages.sh.
SELECTION=()
SELECT_ALL=false

usage() {
    cat <<'EOF'
Usage: sync-dotfiles.sh [options]

  --only LIST    Restow only these packages, comma-separated
                 e.g. --only omp,pi
  --harness      Shortcut for the agent harness configs
  --editor       Shortcut for nvim vim
  --shell        Shortcut for zsh tmux
  --all          Restow every package (the default)
  --stow-only    Accepted for symmetry with bootstrap.sh; this script only
                 restows, so the flag changes nothing
  -h, --help     Show this help

Packages and groups are defined in scripts/packages.sh.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --only)
            [[ -n "${2:-}" ]] || { echo "ERROR: --only needs a value, e.g. --only omp,pi"; exit 1; }
            IFS=', ' read -r -a _only <<< "$2"
            for _p in ${_only[@]+"${_only[@]}"}; do [[ -n "$_p" ]] && SELECTION+=("$_p"); done
            shift 2
            ;;
        --harness|--editor|--shell) SELECTION+=("${1#--}"); shift ;;
        --all) SELECT_ALL=true; shift ;;
        # This script only restows; --stow-only is accepted so the same command
        # line works for bootstrap.sh and sync-dotfiles.sh alike.
        --stow-only) shift ;;
        --sync-only) echo "WARN: --sync-only is now --stow-only" >&2; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "ERROR: unknown flag: $1"; usage >&2; exit 1 ;;
    esac
done

# Run git/stow from the repo: stow uses CWD as its source dir and looks for
# .stowrc relative to it, so a wrong CWD would stow the wrong tree.
cd "$DOTFILES"

# Package lists and the --no-folding rule live in scripts/packages.sh, shared
# with bootstrap.sh and the CI validator so the three cannot drift apart.
# shellcheck source=scripts/packages.sh
source "$DOTFILES/scripts/packages.sh"
# shellcheck source=scripts/rtk.sh
source "$DOTFILES/scripts/rtk.sh"
# shellcheck source=scripts/stow.sh
source "$DOTFILES/scripts/stow.sh"
export STOW_ADOPT=0

# Which packages this run should touch.
if $SELECT_ALL || [[ ${#SELECTION[@]} -eq 0 ]]; then
    STOW_SELECTION=("${ALL_PACKAGES[@]}")
else
    resolved="$(resolve_selection ${SELECTION[@]+"${SELECTION[@]}"})" \
        || { echo "ERROR: invalid package selection"; exit 1; }
    [[ -n "$resolved" ]] || { echo "ERROR: no packages selected"; exit 1; }
    STOW_SELECTION=()
    while IFS= read -r _pkg; do STOW_SELECTION+=("$_pkg"); done <<< "$resolved"
fi

# Pull latest (ff-only to avoid merge commits)
git pull --ff-only origin main 2>&1 || echo "WARN: pull failed (uncommitted changes?)"

echo "restowing: $(IFS=' '; echo "${STOW_SELECTION[*]}")"

# Restow to catch any new/changed packages. The unstow/stow pair lives in
# scripts/stow.sh so bootstrap.sh and this script cannot drift apart.
DOTFILES_REPO="$DOTFILES" stow_selection "${STOW_SELECTION[@]}"

# Guard against secrets that surfaced from an app writing state into a stowed
# dir (see the omp and pi --no-folding notes above). Tracked files only, and
# this script is excluded so the pattern below cannot match itself.
secret_re='sk_live_[A-Za-z0-9]{16}|sk-ant-[A-Za-z0-9_-]{20}|ghp_[A-Za-z0-9]{36}|BEGIN [A-Z ]*PRIVATE KEY'
secret_hits=$(git ls-files -z -- . ':!sync-dotfiles.sh' | xargs -0 grep -lIE "$secret_re" 2>/dev/null || true)
if [[ -n "$secret_hits" ]]; then
    echo "ERROR: possible secret in tracked files — review before committing"
    echo "$secret_hits" | sed 's/^/  /'
fi

# Validate key configs
if command -v jq &>/dev/null; then
    jq empty "$DOTFILES/claude/.claude/settings.json" 2>/dev/null && echo "OK: claude settings.json"
fi

# Claude is an optional deploy (bootstrap --with claude), not a sync side
# effect: a pull must never merge config the user did not ask for.

# rtk: the binary every harness hook shells out to, and the extension files it
# ships. A pull can bump the binary; refreshing rewrites the tracked copies in
# omp/ and pi/ through their symlinks, so the change shows up as a
# dotfiles diff instead of drifting silently. Same helper as bootstrap.sh.
# A full selection refreshes every installed harness; --only narrows to the
# selected harnesses.
rtk_agents=()
selection_includes omp && rtk_agents+=(omp)
selection_includes pi && rtk_agents+=(pi)
if [[ ${#rtk_agents[@]} -gt 0 ]]; then
    install_rtk
    refresh_rtk_harnesses "${rtk_agents[@]}"
fi


echo "sync complete: $(date)"