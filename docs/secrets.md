# Secrets

Where the shell looks for a secret, in order, and how to put one there. The
running example file is [`../zsh/.zshenv.local.example`](../zsh/.zshenv.local.example);
nothing in this repo holds a value.

## Precedence

`~/.zshenv` sources three layers, each after the previous:

1. **`~/.zshenv.local`** — plaintext, gitignored. Anything it sets wins.
2. **`pass`** — [`zsh/.zsh-pass-env`](../zsh/.zsh-pass-env).
3. **macOS Keychain** — [`zsh/.zsh-keychain-env`](../zsh/.zsh-keychain-env).

A store fills only variables that are still unset or empty, checked per
variable, so the three can be mixed: keep one key in the local file and the rest
in a store, or move everything off the file.

## pass

One entry per variable. The entry's **filename** is the variable name, and it
must be an uppercase shell identifier; the group is yours to choose.

```bash
pass insert agents/ORCAROUTER_API_KEY
```

- `login/gpg/github` style groups work; `agents/GITHUB_TOKEN` exports
  `GITHUB_TOKEN`.
- Lowercase basenames and names with anything but `A-Z0-9_` are skipped, so a
  `wifi/home.gpg` entry cannot clobber `$home`.
- Each call runs `pass` with `PASSWORD_STORE_GPG_OPTS='--batch
  --pinentry-mode error'`: a locked gpg-agent fails in milliseconds instead of
  blocking the shell on pinentry. The load aborts at the first failure rather
  than retrying per variable.

Gate — interactive shells only by default, so `zsh -c` shells spawned by agents
never pay the cost:

```bash
export DOTFILES_PASS_ENV=always   # every shell, agents included
export DOTFILES_PASS_ENV=never    # never load
export DOTFILES_PASS_ENV=auto     # default: interactive shells only
```

Force one load past the gate in the current shell: `zsh-pass-env`.

## macOS Keychain

Keychains cannot be enumerated without per-item access prompts, so the names are
listed explicitly and one generic-password **item per variable** is read, with
the item's **service** equal to the variable name:

```bash
security add-generic-password -U -a "$USER" -s ORCAROUTER_API_KEY -w

# ~/.zshenv.local
export DOTFILES_KEYCHAIN_KEYS=(ORCAROUTER_API_KEY DEEPSEEK_API_KEY)
```

Pass `-T /usr/bin/security` to pin the `security` binary in the item's ACL.
It is belt-and-suspenders, not a requirement: the app that creates an item is
trusted to read it without warning, so an item created by
`security add-generic-password` is already readable from a non-interactive
shell. `-T` makes that explicit so the item keeps working if its ACL was
written by another app (Keychain Access, a browser) — where the first read from
a `zsh -c` with no tty could otherwise block on an access prompt with nothing
to answer it.

To move every `export NAME=value` line of `~/.zshenv.local` at once, use
[`../scripts/keychain-migrate.sh`](../scripts/keychain-migrate.sh). It inserts
one item per name (skipping names already in the Keychain), verifies each value
round-trips, and rewrites the file to keep only non-secret lines plus
`DOTFILES_KEYCHAIN_KEYS`. Values are never printed.

Gate, same shape as `pass`:

```bash
export DOTFILES_KEYCHAIN_ENV=always   # every shell
export DOTFILES_KEYCHAIN_ENV=never    # never load
export DOTFILES_KEYCHAIN_ENV=auto     # default: interactive shells only
```

Force a load: `zsh-keychain-env`. The loader is a no-op when `OSTYPE` is not
`darwin*` or `security` is missing, so it is safe in the stowed zsh package on
Linux.

A host that wants the store in every shell, agents included, sets the gate as a
default rather than a plain value, so an environment override still wins:

```bash
: "${DOTFILES_KEYCHAIN_ENV:=always}"
```

## Moving a key out of `~/.zshenv.local`

1. Insert it into the store (commands above).
2. Delete its `export` line from `~/.zshenv.local`.
3. Start a fresh shell with `exec zsh -l` (or open a new terminal).
4. Confirm the shell sees it: `print -r -- ${ORCAROUTER_API_KEY:+set}`.

Keep the local file for host-specific non-secrets (`PATH`, model URLs) and for
the store gates.

## Verify a store without printing a secret

```bash
# pass: bypass the interactive gate, print "set" or nothing
DOTFILES_PASS_ENV=always zsh -c \
  'source ~/.zsh-pass-env; print -r -- ${MY_VAR:+set}'

# Keychain (macOS): read one item, count characters only
security find-generic-password -s MY_VAR -w | wc -c
```

## Troubleshooting

- **`401 Invalid credential` from the OrcaRouter gateway.** The harness
  sent the literal string `ORCAROUTER_API_KEY` as the bearer: the variable was
  missing from the process environment. A running process cannot gain the
  variable afterwards — a shell reads `.zshenv.local` once at startup, and a
  harness daemon inherits its launcher's environment. `exec zsh -l`, open a new
  terminal, or restart the harness/daemon.
- **`A credential is required`.** Nothing was provided at all — the store
  lookup missed or the variable name differs.
- **`pass` loads nothing.** A locked gpg-agent fails fast by design; unlock it
  once with `pass show <entry>`. A non-zero exit aborts the whole load.
- **Keychain prompts on the first read.** That is the item's access control, and
  why the load defaults to interactive shells only.

## What stays out of git

No store contents, no `~/.zshenv.local` (it is in `.gitignore`), no keychain
names beyond the example file. [`LOCAL-CONFIG.md`](../LOCAL-CONFIG.md) lists the
paths that live outside the repo; this page explains how the shell reaches them.
