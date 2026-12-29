# home_callbacks.sh — selection and plan for the installer UI.
#
# DABT re-sources this file on every page load, so state is initialized once
# (UI_READY) and widgets are rebuilt in on_visit from that state.

# _ui_init — seed the selection from bootstrap's own flags, once.
_ui_init() {
    [ "${UI_READY:-0}" = 1 ] && return 0

    UI_PKGS=("${ALL_PACKAGES[@]}" "${OPTIONAL_PACKAGES[@]}")
    UI_EXTRAS=("${EXTRA_NAMES[@]}")
    declare -gA PKG_ON=()
    declare -gA EX_ON=()

    local pkg ex resolved
    local -a pre=()

    if [ -n "${DOTFILES_PRESELECT// /}" ]; then
        read -r -a pre <<< "${DOTFILES_PRESELECT//,/ }"
        resolved="$(resolve_selection "${pre[@]}" 2>/dev/null || true)"
        while IFS= read -r pkg; do
            [ -n "$pkg" ] && PKG_ON[$pkg]=1
        done <<< "$resolved"
    else
        # Match the line default: ALL_PACKAGES only. OPTIONAL_PACKAGES
        # (pi-roam) is opt-in, so its checkbox starts clear.
        for pkg in "${ALL_PACKAGES[@]}"; do PKG_ON[$pkg]=1; done
    fi

    if [ -n "${DOTFILES_PREWITH// /}" ]; then
        local -a prex=()
        read -r -a prex <<< "${DOTFILES_PREWITH//,/ }"
        for ex in "${prex[@]}"; do EX_ON["$ex"]=1; done
    fi
    if [ -n "${DOTFILES_PREWITHOUT// /}" ]; then
        local -a off=()
        read -r -a off <<< "${DOTFILES_PREWITHOUT//,/ }"
        for ex in "${off[@]}"; do unset 'EX_ON[$ex]'; done
    fi

    UI_READY=1
    return 0
}

# sync_selection — mirror the checkboxes into STOW_SELECTION, the variable the
# shared scripts (packages.sh, deps.sh, extras.sh) read.
sync_selection() {
    STOW_SELECTION=()
    local pkg
    for pkg in "${UI_PKGS[@]}"; do
        [ "${PKG_ON[$pkg]:-0}" = 1 ] && STOW_SELECTION+=("$pkg")
    done
    return 0
}

home_visit() {
    _ui_init
    local i row=1

    for i in "${!UI_PKGS[@]}"; do
        tui.checkbox "chk_p${i}" pkgs "$row" "${UI_PKGS[$i]} — $(package_description "${UI_PKGS[$i]}")" \
            "${PKG_ON[${UI_PKGS[$i]}]:-0}" on_pkg
        row=$((row + 1))
    done

    row=1
    for i in "${!UI_EXTRAS[@]}"; do
        tui.checkbox "chk_x${i}" extras "$row" "${UI_EXTRAS[$i]} — $(extra_description "${UI_EXTRAS[$i]}")" \
            "${EX_ON[${UI_EXTRAS[$i]}]:-0}" on_extra
        row=$((row + 1))
    done

    update_plan
    return 0
}

# on_pkg ID VALUE / on_extra ID VALUE — checkbox toggles, ids carry the index.
on_pkg() {
    local idx="${1#chk_p}"
    PKG_ON["${UI_PKGS[$idx]}"]="$2"
    update_plan
    return 0
}

on_extra() {
    local idx="${1#chk_x}" ex="${UI_EXTRAS[${1#chk_x}]}"
    if [ "$2" = 1 ]; then EX_ON["$ex"]=1; else unset 'EX_ON[$ex]'; fi
    update_plan
    return 0
}

update_plan() {
    sync_selection
    local -a lines=() on=() sys=() mise=()
    local pkg ex name

    for pkg in "${UI_PKGS[@]}"; do
        [ "${PKG_ON[$pkg]:-0}" = 1 ] && on+=("$pkg")
    done
    lines+=("packages (${#on[@]}): $(IFS=' '; echo "${on[*]-}")")

    on=()
    for ex in "${UI_EXTRAS[@]}"; do
        [ "${EX_ON[$ex]:-0}" = 1 ] && on+=("$ex")
    done
    lines+=("extras (${#on[@]}): $(IFS=' '; echo "${on[*]-}")")

    local nvim_sel=0
    for pkg in "${STOW_SELECTION[@]}"; do
        [ "$pkg" = nvim ] && nvim_sel=1
    done

    if [ "${#STOW_SELECTION[@]}" -eq 0 ]; then
        lines+=("")
        lines+=("select at least one package")
    else
        while IFS= read -r name; do [ -n "$name" ] && sys+=("$name"); done \
            < <(deps_required; deps_for_selection)
        while IFS= read -r name; do [ -n "$name" ] && mise+=("$name"); done \
            < <(deps_mise_for_selection)
        lines+=("")
        lines+=("os: $(IFS=' '; echo "${sys[*]-}")")
        lines+=("mise: $(IFS=' '; echo "${mise[*]-}")")
        if [ "${nvim_sel:-0}" = 1 ]; then
            lines+=("nvim: Lazy sync + Mason audit")
        fi
        lines+=("repo → install → stow → machine → verify")
    fi

    tui.list.set lst_plan "${lines[@]}"
    return 0
}

on_run() {
    sync_selection
    if [ "${#STOW_SELECTION[@]}" -eq 0 ]; then
        tui.notify "Select at least one package" warn 2
        return 0
    fi

    local ex
    local -a extras=()
    for ex in "${UI_EXTRAS[@]}"; do
        [ "${EX_ON[$ex]:-0}" = 1 ] && extras+=("$ex")
    done

    # One string, read by installer/run-engine.sh. Keeping the command short is
    # what keeps tui.exec's control pane narrow enough to lay out.
    local args only with=""
    only="$(IFS=,; echo "${STOW_SELECTION[*]}")"
    [ "${#extras[@]}" -gt 0 ] && with="$(IFS=,; echo "${extras[*]}")"
    args="--no-input --no-ui --only $only"
    [ -n "$with" ] && args+=" --with $with"
    [ "${DOTFILES_UI_ADOPT:-0}" = 1 ] && args+=" --adopt"
    export DOTFILES_UI_ARGS="$args"

    # The run page must not start a process just because the page cache
    # pre-warmed it: only an explicit Install arms it.
    # shellcheck disable=SC2034  # read by run_callbacks.sh
    UI_ARMED=1
    tui.goto run.xml
    return 0
}

on_quit() { tui.action.quit; }
