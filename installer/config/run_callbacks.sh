# run_callbacks.sh — runs bootstrap.sh in a PTY pane and watches for its exit.
#
# tui.exec streams the process and gives Cancel/Save/stdin controls, but no
# completion callback, so the command writes its exit code to UI_STATUS and a
# timer polls that file.

run_visit() {
    # tui.start_cached pre-warms this page behind the logo, which runs on_visit
    # on app start. Only an explicit Install on the home page arms a run.
    if [ "${UI_ARMED:-0}" != 1 ]; then
        tui.update lbl_status "not started — pick packages, then Install"
        return 0
    fi
    UI_ARMED=0
    FOLLOW_LEFT=""

    tui.update lbl_status "starting bootstrap.sh…"
    : > "$UI_STATUS"

    # tui.exec's control row prints this command, so it stays short: the
    # wrapper reads the arguments and the status path from the environment.
    # Run the app's OWN wrapper (APP_DIR), not one under DOTFILES_REPO: the
    # repo being installed is not necessarily the repo this UI lives in.
    local cmd
    cmd="$(printf '%q ' "$BASH" "$APP_DIR/run-engine.sh")"

    if declare -F tui.exec.cancel_pane >/dev/null; then
        tui.exec.cancel_pane out 2>/dev/null || true
    fi
    tui.exec "$cmd" out ctl
    tui.every 0.5 poll_done poll_done
    tui.every 0.5 follow_tail follow_tail
    return 0
}

# follow_tail — keep the Output pane on the newest lines while the engine runs.
# DABT has no follow mode: tui.exec appends to the pane but leaves the offset
# at 0, so the pane would show the first screen forever. This writes the same
# offset its scrollbar writes and lets it render. A finished run resets the
# offset to the top, so the follow keeps ticking a few seconds past the exit
# and then stops, leaving the user free to scroll.
follow_tail() {
    declare -F _tui_scroll.apply >/dev/null 2>&1 || return 0
    if [ -n "${FOLLOW_LEFT:-}" ]; then
        if [ "$FOLLOW_LEFT" -le 0 ]; then
            tui.every.cancel follow_tail
            return 0
        fi
        FOLLOW_LEFT=$((FOLLOW_LEFT - 1))
    fi
    local pane=out voff total rows want
    # scroll-mode, vertical offset, horizontal offset, line count, widest line
    read -r _ voff _ total _ < <(tui.get.scroll "$pane") || return 0
    tui.pane_size "$pane" || return 0
    rows=$TUI_PANE_ROWS
    [ "$total" -gt "$rows" ] || return 0
    want=$((total - rows))
    [ "$voff" = "$want" ] && return 0
    _TUI_P_SOFF_V[$pane]=$want
    _tui_scroll.apply "$pane"
    return 0
}

poll_done() {
    [ -s "$UI_STATUS" ] || return 0
    tui.every.cancel poll_done
    # Keep pointing at the newest lines for ~10 more seconds: the framework
    # resets the pane's offset when the process finishes.
    FOLLOW_LEFT=20

    local rc
    rc="$(<"$UI_STATUS")"
    if [ "$rc" = 0 ]; then
        tui.update lbl_status "✓ bootstrap finished — review the output, then go back"
        tui.notify "bootstrap finished" success 3
    else
        tui.update lbl_status "✗ bootstrap failed (exit $rc) — output kept below"
        tui.notify "bootstrap failed (exit $rc)" error 4
    fi
    return 0
}

on_back() {
    if [ -s "$UI_STATUS" ]; then
        rm -f "$UI_STATUS"
        tui.goto home.xml
    else
        tui.notify "bootstrap is still running — use Cancel in the process pane" warn 2
    fi
    return 0
}
