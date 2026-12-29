# ─────────────────────────────────────────────────────────────
# deps.sh — the single manifest of everything bootstrap installs
#
# One row per dependency, one category per row. bootstrap.sh, the installer UI
# and scripts/validate.sh all read this file; there is no second list.
#
#   name|category|trigger|brew|apt|pacman|probe
#
# category
#   required  every normal run needs it, whatever the selection
#   ui        only the installer UI needs it (bash 5)
#   system    OS package for the packages named in `trigger`
#   mise      toolchain entry for the packages named in `trigger`
#
# trigger
#   a comma-separated list of package names from scripts/packages.sh, plus
#   `full` (selection_is_full) and `always`. `ui` marks a ui-only row.
#
# platform cells: the package name for that manager; empty means the platform
# has no package for it and bootstrap warns instead of guessing.
# probe: commands that prove it is installed, comma-separated alternatives
# (`fd,fdfind` covers Debian's fd-find binary).
#
# Optional steps that are more than a package (Oh My Zsh, p10k, Arduino,
# Lightpanda, Claude deploy) stay in scripts/extras.sh: they are consent-gated
# functions, not rows, and the UI reads their names and descriptions there.
# ─────────────────────────────────────────────────────────────

_deps_table() {
    cat <<'EOF'
stow|required|always|stow|stow|stow|stow
git|required|always|git|git|git|git
curl|required|always|curl|curl|curl|curl
bash|ui|ui|bash|bash|bash|bash
zsh|system|zsh|zsh|zsh|zsh|zsh
fzf|system|zsh,vim|fzf|fzf|fzf|fzf
fd|system|zsh|fd|fd-find|fd|fd,fdfind
tmux|system|tmux|tmux|tmux|tmux|tmux
rg|system|nvim,vim|ripgrep|ripgrep|ripgrep|rg
shellcheck|system|nvim|shellcheck|shellcheck|shellcheck|shellcheck
jq|system|nvim,vim|jq|jq|jq|jq
node@lts|mise|omp,pi,nvim,vim,full
yarn@latest|mise|full
pnpm@12.29.0|mise|full
bun@1.4.5|mise|omp,full
go@1.26|mise|nvim,vim,full
claude@2.1.339|mise|full
make@latest|mise|nvim,vim,full
neovim@stable|mise|nvim,full
vim@latest|mise|vim,full
pi@latest|mise|pi,full
EOF
}

# _dep_row NAME — the manifest row for NAME, or non-zero.
_dep_row() {
    local line name
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        name="${line%%|*}"
        [ "$name" = "$1" ] && { printf '%s\n' "$line"; return 0; }
    done < <(_deps_table)
    return 1
}

# _dep_platform_col [PLATFORM] — the numeric column for the platform's package.
_dep_platform_col() {
    case "${1:-${PLATFORM:-}}" in
        macos)                            echo 4 ;;
        debian|ubuntu|pop|linuxmint)      echo 5 ;;
        arch|archlinux|omarchy)           echo 6 ;;
        *)                                echo 0 ;;
    esac
}

# dep_platform_pkg NAME [PLATFORM] — the package name for this platform.
dep_platform_pkg() {
    local row col
    local -a f
    row="$(_dep_row "$1")" || return 0
    col="$(_dep_platform_col "${2:-}")"
    [ "$col" -gt 0 ] || return 0
    IFS='|' read -r -a f <<< "$row"
    printf '%s\n' "${f[$((col - 1))]:-}"
}

# dep_probe NAME — installed-check commands, comma-separated (may be empty).
dep_probe() {
    local row
    local -a f
    row="$(_dep_row "$1")" || return 0
    IFS='|' read -r -a f <<< "$row"
    printf '%s\n' "${f[6]:-}"
}

# _dep_installed NAME — true when any probe command resolves.
_dep_installed() {
    local probes p
    probes="$(dep_probe "$1")"
    [ -n "$probes" ] || return 1
    local IFS=','
    for p in $probes; do
        [ -n "$p" ] || continue
        command -v "$p" >/dev/null 2>&1 && return 0
    done
    return 1
}

# _dep_trigger_hit TRIGGER — true when the trigger list matches this selection.
_dep_trigger_hit() {
    local t
    local IFS=','
    for t in $1; do
        case "$t" in
            always|ui) return 0 ;;
            full)      selection_is_full && return 0 ;;
            *)         selection_includes "$t" && return 0 ;;
        esac
    done
    return 1
}

# _deps_names CATEGORY — names in that category that match the selection.
_deps_names() {
    local line name category trigger rest
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        IFS='|' read -r name category trigger rest <<< "$line"
        [ "$category" = "$1" ] || continue
        _dep_trigger_hit "$trigger" || continue
        printf '%s\n' "$name"
    done < <(_deps_table)
}

# deps_required — installed on every normal run (--skip-deps/--stow-only skip).
deps_required() { _deps_names required; }

# deps_for_selection — OS packages the selected stow packages need.
deps_for_selection() { _deps_names system; }

# deps_mise_for_selection — mise toolchain entries for the selection.
deps_mise_for_selection() { _deps_names mise; }
