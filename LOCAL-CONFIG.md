# Local config

A tracked note, not config. It records what this machine keeps **outside** the
repo, where it lives, and what it takes to promote a piece into a tracked
package. Nothing here is a symlink, nothing reads it, and no host-specific value
belongs in it — this file ships to every clone.

## Why this exists

Most config belongs in `~/dotfiles` and is stowed. Some does not, because it is
single-host, app-owned, or contains credentials the app rewrites in place. Those
paths are still real config, and someone starting in this repo should be able to
find them without guessing. Enumerating them here is the whole mechanism: a
file to read, nothing to create.

## Live outside the repo

| What | Where on a running host | Why not tracked |
|---|---|---|
| Harness credentials | `~/.omp/agent/agent.db`, `~/.claude/.credentials.json`, `~/.pi/agent/auth.json` | Secrets; apps rewrite them |
| Harness state | `~/.omp/agent/{sessions,memories,logs}/`, `~/.pi/agent/{sessions,npm}/` | Machine-local, large, churns |
| dsh provider keys | `~/.config/dsh/env` (mode 600; sourced by the Linux desktop launcher) | Secrets; never tracked |
| dsh state | `~/.dsh/{profiles,sessions,storages}`, `~/.dsh/.credentials.yaml` | Machine-local, churns; the desktop app owns its runtime |
| Shell secrets | `~/.zshenv.local` (e.g. `OPENCODE_API_KEY`, `DEEPSEEK_API_KEY`); `pass` and the macOS login Keychain are read by the zsh loaders | Credentials; gitignored |
| GSC MCP credentials | `~/.config/mcp-gsc/{profill,work-of-ekajaya}/` (`client_secrets.json`, `token.json`) | OAuth client secrets and refresh tokens; mode 600, machine-local |
| OpenCode Go | hosted BYOK endpoint; settings live in the OpenCode console, not here | External service, not part of these dotfiles |

How the shell reaches these stores is covered in
[`docs/secrets.md`](./docs/secrets.md).
| Claude Code settings | `~/.claude/settings.json`, `~/.claude.json` | Rewritten by the CLI; deployed by `claude/install.sh` |

The repo reaches the gateway only by URL (`models.yml`), and only through that
URL — there is no tracked copy of its config.

## Per-host promotion backlog

The table above is what is outside the repo in general. What is outside it **on
one machine** belongs in that machine's own list, linked in without ever being
committed:

```bash
cp local-config.example.md ~/local-config.md   # edit there
ln -sfn ~/local-config.md local-config.local   # gitignored (/*.local)
```

Read `local-config.example.md` for the row shape. The link and its target are
both outside tracking; `scripts/validate.sh` fails if the link resolves inside
the repo, dangles, or is a regular file.

## Promoting a piece

When something on this list stabilises and is worth syncing:

1. Move the host-specific parts out — into a globbed snippet, a template with
   placeholders, or an env var reference.
2. Add the remaining file under the owning package, so `stow` maps it.
3. Add it to `STOW_NO_FOLDING` in `scripts/packages.sh` if the destination
   directory also holds app state.
4. Delete its row here in the same commit.

Never list a path that no longer exists, and never put a secret, hostname, or
address in this file — the row names the path, not its contents.
