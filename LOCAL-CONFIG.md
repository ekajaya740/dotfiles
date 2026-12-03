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
| Harness credentials | `~/.omp/agent/agent.db`, `~/.dsh/.credentials.yaml`, `~/.claude/.credentials.json`, `~/.pi/agent/auth.json` | Secrets; apps rewrite them |
| Harness state | `~/.omp/agent/{sessions,memories,logs}/`, `~/.dsh/{logs,sessions,state,storages}/`, `~/.dsh/profiles/*/node_modules/`, `~/.pi/agent/{sessions,npm}/` | Machine-local, large, churns |
| Shell secrets | `~/.zshenv.local` (e.g. `NINEROUTER_API_KEY`, `DEEPSEEK_API_KEY`) | Credentials; gitignored |
| dsh service env | `~/.config/dsh/env`, `~/.config/dsh/web.env` | Keys and per-host authority lists |
| 9router gateway | its own host: install dir, nginx vhosts, firewall unit, settings blob | External service, not part of these dotfiles |
| Stow destinations the skills CLI writes | `~/.config/opencode/skills/` | Links into another repo |
| Claude Code settings | `~/.claude/settings.json`, `~/.claude.json` | Rewritten by the CLI; deployed by `claude/install.sh` |

The repo reaches the gateway only by URL (`models.yml`), and only through that
URL — there is no tracked copy of its config.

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
