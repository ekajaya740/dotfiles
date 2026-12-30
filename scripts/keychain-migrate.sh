#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# keychain-migrate.sh — move `export NAME=value` lines out of
# ~/.zshenv.local into the macOS login Keychain.
#
# One generic-password item per variable, the item's SERVICE being the
# variable name, which is exactly what zsh/.zsh-keychain-env reads. The
# rewritten file keeps only non-secret lines plus the names and the gate:
#
#   export DOTFILES_KEYCHAIN_KEYS=(ORCAROUTER_API_KEY DEEPSEEK_API_KEY)
#   export DOTFILES_KEYCHAIN_ENV=always
#
#   ./scripts/keychain-migrate.sh            # move every export line
#   ./scripts/keychain-migrate.sh --dry-run  # list what would move
#   ./scripts/keychain-migrate.sh --force    # overwrite existing items
#
# Values are never printed. Each item is written with
# `-T /usr/bin/security` so a read from a non-interactive shell (an
# agent's `zsh -c`) cannot block on the keychain's access prompt.
# ─────────────────────────────────────────────────────────────
set -euo pipefail

SRC="${DOTFILES_ZSHENV_LOCAL:-$HOME/.zshenv.local}"
FORCE=0
DRY_RUN=0

usage() {
    sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --force) FORCE=1; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "ERROR: unknown argument: $1" >&2; exit 2 ;;
    esac
done

[[ "$(uname -s)" == Darwin ]] || { echo "ERROR: macOS only (needs the Keychain)" >&2; exit 1; }
command -v security >/dev/null || { echo "ERROR: security(1) not found" >&2; exit 1; }
command -v zsh >/dev/null || { echo "ERROR: zsh not found" >&2; exit 1; }
[[ -r "$SRC" ]] || { echo "ERROR: $SRC is not readable" >&2; exit 1; }

names=()
while IFS= read -r _n; do
    [[ -n "$_n" ]] && names+=("$_n")
done < <(sed -nE 's/^[[:space:]]*export ([A-Z_][A-Z0-9_]*)=.*/\1/p' "$SRC")

if [[ ${#names[@]} -eq 0 ]]; then
    echo "nothing to do: no export lines in $SRC"
    exit 0
fi

migrated=()
for name in "${names[@]}"; do
    # A name already in the Keychain may hold a newer value than the file;
    # never clobber it without --force.
    if [[ "$FORCE" -eq 0 ]] && security find-generic-password -s "$name" >/dev/null 2>&1; then
        printf 'skip  %s (already in Keychain)\n' "$name"
        continue
    fi
    if [[ "$DRY_RUN" -eq 1 ]]; then
        printf 'move  %s\n' "$name"
        continue
    fi

    # Read through zsh so quoting and expansion match the real shell. The
    # value stays in this variable and is never printed.
    value="$(zsh -c 'source "$1" >/dev/null 2>&1; print -r -- "${(P)2}"' _ "$SRC" "$name")"
    if [[ -z "$value" ]]; then
        printf 'skip  %s (empty in %s)\n' "$name" "$SRC"
        continue
    fi

    # Note: the value is an argv word for the lifetime of the call, so it is
    # briefly visible to `ps` for other local users. The alternative,
    # prompting on the tty, cannot run unattended for N keys.
    security add-generic-password -U -a "$USER" -s "$name" -w "$value" \
        -T /usr/bin/security >/dev/null

    if [[ "$(security find-generic-password -s "$name" -w)" != "$value" ]]; then
        printf 'FAIL  %s (stored value does not round-trip)\n' "$name" >&2
        exit 1
    fi
    migrated+=("$name")
    printf 'moved %s (%d chars)\n' "$name" "${#value}"
done

if [[ "$DRY_RUN" -eq 1 || ${#migrated[@]} -eq 0 ]]; then
    exit 0
fi

# ── rewrite ~/.zshenv.local ─────────────────────────────────
# Keep every line that is not a migrated export, drop any previous names/gate
# line, and re-emit both with the union of the old and the new names.
tmp="$(mktemp "${SRC}.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
chmod 600 "$tmp"

old_keys="$(sed -nE 's/^[[:space:]]*export DOTFILES_KEYCHAIN_KEYS=\((.*)\).*/\1/p' "$SRC" | tr -s ' \t' ' ')"

{
    cat <<'EOF'
# ~/.zshenv.local — machine-local zsh env, sourced first by ~/.zshenv.
#
# Secrets live in the macOS login Keychain, one generic-password item per
# variable whose SERVICE is the variable name. This file carries the names
# and the gate only; no value belongs here.
#
#   security add-generic-password -U -a "$USER" -s NAME -w
EOF
    # shellcheck disable=SC2086  # names are validated identifiers
    keys_line="$(printf '%s\n' $old_keys ${migrated[@]+"${migrated[@]}"} |
        awk 'NF && !seen[$0]++' | paste -sd' ' -)"
    printf 'export DOTFILES_KEYCHAIN_KEYS=(%s)\n' "$keys_line"
    printf ': "${DOTFILES_KEYCHAIN_ENV:=always}"   # default; an env var or a later line still wins\n'
} > "$tmp"

# Leftover lines: everything except migrated exports (active or commented,
# since a commented key still holds a value) and the two gate lines.
awk -v names="${migrated[*]}" '
    BEGIN { n = split(names, a, " "); for (i = 1; i <= n; i++) drop[a[i]] = 1 }
    {
        if ($0 ~ /^[[:space:]]*export DOTFILES_KEYCHAIN_(KEYS|ENV)=/) next
        line = $0
        sub(/^[[:space:]]*#?[[:space:]]*/, "", line)
        if (line ~ /^export [A-Z_][A-Z0-9_]*=/) {
            sub(/^export /, "", line)
            sub(/=.*/, "", line)
            if (line in drop) next
        }
        print
    }' "$SRC" > "$tmp.leftover"

if [[ -s "$tmp.leftover" ]]; then
    printf '\n' >> "$tmp"
    cat "$tmp.leftover" >> "$tmp"
fi
rm -f "$tmp.leftover"
mv "$tmp" "$SRC"
trap - EXIT
chmod 600 "$SRC"

printf '\nrewrote %s: %d name(s) moved to the Keychain\n' "$SRC" "${#migrated[@]}"
echo "next: stow zsh (or ./sync-dotfiles.sh --only zsh), then exec zsh -l"
