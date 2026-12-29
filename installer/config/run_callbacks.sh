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
    return 0
}

poll_done() {
    [ -s "$UI_STATUS" ] || return 0
    tui.every.cancel poll_done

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
