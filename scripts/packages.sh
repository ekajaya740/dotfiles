# ─────────────────────────────────────────────────────────────
# packages.sh — the single source of truth for stow packages
#
# Sourced by bootstrap.sh, sync-dotfiles.sh and scripts/validate.sh. The lists
# used to be copy-pasted into each script, which let them drift (omp was
# documented as --no-folding but missing from both installers). Keep them here
# only.
#
# Not stow packages: omarchy is stowed by hand on Arch/Omarchy hosts, because
# ~/.config/hypr is meaningless on macOS. claude/hypr-lua are deployed by
# their own scripts, never stowed.
# ─────────────────────────────────────────────────────────────

# Every package the scripts may stow, in a stable order. resolve_selection()
# emits in this order so output is deterministic.
ALL_PACKAGES=(nvim tmux zsh vim omp pi)

# Packages that are never stowed by a default install: opt in with
# `--only <name>` (or add it to a group). Kept separate so `--all` and the
# full-install extras stay the same on machines that do not want them.
OPTIONAL_PACKAGES=(pi-roam)

# Packages whose target directory also holds app-managed state. These must be
# stowed with --no-folding, or stow folds the whole directory into a single
# symlink pointing into the repo and the app writes its state into git.
#   omp:  ~/.omp holds agent/ (DBs, sessions), cache/, plugins/, logs/
#   (pen was removed: Pen only ships on macOS and is unused here)
#   pi:   ~/.pi/agent holds auth.json, sessions/ and npm/ (packages)
STOW_NO_FOLDING=(omp pi pi-roam)

# Named groups: `--only harness` expands them, and the UI shows one toggle each.
PACKAGE_GROUPS=(harness editor shell)

group_packages() {
    case "$1" in
        harness) printf '%s\n' omp pi ;;
        editor)  printf '%s\n' nvim vim ;;
        shell)   printf '%s\n' zsh tmux ;;
        *) return 1 ;;
    esac
}

# package_description <package> — a short tag for the installer UI. Keep the
# whole "name — tag" label under ~22 characters: DABT sizes a pane from its
# widest widget, and the checkbox pane is 40% of the terminal (80 columns is
# the smallest size the UI is expected to fit).
package_description() {
    case "$1" in
        nvim)    echo "LazyVim" ;;
        vim)     echo ".vimrc" ;;
        tmux)    echo "multiplexer" ;;
        zsh)     echo "shell + p10k" ;;
        omp)     echo "agent config" ;;
        pi)      echo "harness" ;;
        pi-roam) echo "optional" ;;
        *)       echo "$1" ;;
    esac
}

# resolve_selection <token>... — expand group names to packages, validate every
# name, de-duplicate, and print the result in ALL_PACKAGES order.
#
# An unknown name is a hard error (message on stderr, non-zero exit) rather than
# a silent no-op, so a typo cannot quietly stow nothing.
resolve_selection() {
    local wanted=() tok p w known expanded

    for tok in "$@"; do
        [ -n "$tok" ] || continue
        if expanded="$(group_packages "$tok")"; then
            for p in $expanded; do wanted+=("$p"); done
            continue
        fi

        known=false
        for p in "${ALL_PACKAGES[@]}" "${OPTIONAL_PACKAGES[@]}"; do
            if [ "$tok" = "$p" ]; then known=true; fi
        done
        if [ "$known" = false ]; then
            echo "unknown package or group: $tok" >&2
            # ${arr[*]} honours the caller's IFS, which bootstrap.sh sets to
            # newline/tab; join explicitly so the lists read on one line.
            echo "  packages: $(IFS=' '; echo "${ALL_PACKAGES[*]}")" >&2
            echo "  optional: $(IFS=' '; echo "${OPTIONAL_PACKAGES[*]}")" >&2
            echo "  groups:   $(IFS=' '; echo "${PACKAGE_GROUPS[*]}")" >&2
            return 1
        fi
        wanted+=("$tok")
    done

    for p in "${ALL_PACKAGES[@]}" "${OPTIONAL_PACKAGES[@]}"; do
        for w in "${wanted[@]}"; do
            if [ "$p" = "$w" ]; then
                printf '%s\n' "$p"
                break
            fi
        done
    done
}

# selection_includes <package> — true when the resolved STOW_SELECTION contains it.
selection_includes() {
    local pkg
    for pkg in ${STOW_SELECTION[@]+"${STOW_SELECTION[@]}"}; do
        [[ "$pkg" == "$1" ]] && return 0
    done
    return 1
}

# selection_is_full — true when every default package is selected. Membership,
# not length: opting into an OPTIONAL_PACKAGES entry must not turn a full
# install into a partial one and drop its full-install-only steps.
selection_is_full() {
    local pkg
    for pkg in "${ALL_PACKAGES[@]}"; do
        selection_includes "$pkg" || return 1
    done
    return 0
}

# stow_flags_for <package> — print the stow flags that package needs.
stow_flags_for() {
    local pkg="$1" nf
    for nf in "${STOW_NO_FOLDING[@]}"; do
        if [ "$pkg" = "$nf" ]; then
            printf '%s\n' --no-folding
            return 0
        fi
    done
    return 0
}
