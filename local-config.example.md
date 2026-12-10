# Local config candidates — <host>

Copy this file **outside** the repo, edit it there, then link it back so this
repo can point at it:

```bash
cp local-config.example.md ~/local-config.md
ln -sfn ~/local-config.md local-config.local
```

`local-config.local` is gitignored (`/*.local` in `.gitignore`), and so is the
file it points at, so neither the link nor its contents ever enter history. No
script reads it; [`LOCAL-CONFIG.md`](./LOCAL-CONFIG.md) is what a clone sees.
The link must point **outside** the repo — a target inside it would make edits
through the pointer land in tracked files, and `scripts/validate.sh` fails on
that shape.

## Why this file exists

`LOCAL-CONFIG.md` lists what is outside the repo *in general*. This file lists
what is outside it **on this machine**, which is the actual promotion backlog:
each row is config that already works here and could become a tracked package
once its host-specific parts are gone.

The point is centralisation — when something graduates, it moves from this list
into a package under `~/dotfiles`, and the row is deleted from here.

## Candidates

| Path on this host | Proposed package | Blocker to promoting it |
|---|---|---|
| e.g. `~/.config/foo/config.toml` | `foo` (new) | holds this host's API base URL |
| | | |

## Promoted (delete rows as they land)

| Path on this host | Now tracked as |
|---|---|
| | |
