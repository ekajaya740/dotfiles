# ─────────────────────────────────────────────────────────────
# extras.sh — optional, per-host steps bootstrap can run
#
# Everything here installs or changes something outside the stowed config, so
# none of it runs without consent: --with NAME, --yes, or an interactive yes.
# `--plan` prints the decisions and changes nothing.
#
# rtk is NOT here: every harness hook shells out to it, so it is installed and
# refreshed whenever a harness package is selected. Only the Claude *deploy*
# (claude/install.sh + its rtk hooks) is optional, because Claude Code is.
# ─────────────────────────────────────────────────────────────

# Stable order; `--plan`, the prompts and the UI checkboxes follow it. Read by
# bootstrap.sh and installer/, which is why it is not "unused" here.
# shellcheck disable=SC2034
EXTRA_NAMES=(claude opendesign codebase-memory arduino zsh-stack lightpanda)

# extra_applies <name> — false when the selection makes the step meaningless.
extra_applies() {
    case "$1" in
        claude)           has_cmd claude || [[ -d "$HOME/.claude" ]] ;;
        opendesign)       selection_includes omp ;;
        codebase-memory)  selection_includes omp ;;
        arduino)          selection_includes nvim ;;
        zsh-stack)        selection_includes zsh ;;
        # Lightpanda is a full-install extra: a partial run is usually a
        # focused harness fix, not a browser install.
        lightpanda)       selection_is_full ;;
        *)                return 1 ;;
    esac
}

# extra_description <name> — one line for prompts and --plan.
# Short on purpose: the same line is a checkbox label in the UI pane, and DABT
# sizes a pane from its widest widget.
extra_description() {
    case "$1" in
        claude)          echo "Claude config + rtk" ;;
        opendesign)      echo "OpenDesign MCP" ;;
        codebase-memory) echo "codebase-memory-mcp" ;;
        arduino)         echo "Arduino-Nvim" ;;
        zsh-stack)       echo "OMZ + login shell + p10k" ;;
        lightpanda)      echo "Lightpanda browser" ;;
        *)               echo "$1" ;;
    esac
}

# extra_enabled <name> — true when resolve_extras turned it on.
extra_enabled() {
    local extra
    for extra in ${EXTRAS_ENABLED[@]+"${EXTRAS_ENABLED[@]}"}; do
        [[ "$extra" == "$1" ]] && return 0
    done
    return 1
}
