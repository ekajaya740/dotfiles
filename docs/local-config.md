# Local config outside the repo

Most of what makes these dotfiles work is tracked and stowed. This page covers
the rest: the config that is deliberately **not** in the repo, why each piece
cannot be synced, where it lives on a running host, and how a piece graduates
into a tracked package.

The running inventory is [`../LOCAL-CONFIG.md`](../LOCAL-CONFIG.md). That file is
the short, agent-facing note — a table of paths. This page is the reasoning
behind it; read this one to decide *whether* something belongs outside.

## The three reasons a path stays out

1. **It is a secret.** Credentials, API keys, session cookies. Even a masked
   snapshot goes stale and tempts someone to fill in the blank.
2. **The app owns it.** These harnesses rewrite their config atomically —
   `writeFileAtomic` writes a temp sibling and `rename()`s it over the target,
   and `rename()` *replaces* a symlink instead of writing through it. A tracked
   file at such a path is silently severed on the first settings save, after
   which the repo copy is a decoy and the live copy is untracked.
3. **It is machine state.** Sessions, logs, installed plugins, `node_modules`,
   lockfiles, databases. Large, churning, and worthless on another host.

Anything outside those three is a candidate for tracking, and its absence is
usually a bug rather than a design decision.

## How each surface handles it

| Surface | Tracked | Stays out |
|---|---|---|
| omp | `config.yml`, `models.yml`, `mcp.json` | `agent.db` (credentials), `sessions/`, `memories/`, `logs/` |
| pi | `mcp.json` | `auth.json`, `sessions/`, `npm/` (plugins) |
| dsh | home patch, units, profile seeds, `local-plugins/` | `.credentials.yaml`, `logs/`, `sessions/`, `state/`, `storages/`, `profiles/*/node_modules/`, `profiles/*/pnpm-lock.yaml` |
| opencode | config JSONs | `skills/` (written by the skills CLI; links point into another repo) |
| Claude Code | `settings.json` and `mcp.json.template` as *templates* | `~/.claude/settings.json` and `~/.claude.json` themselves (the CLI rewrites them; `claude/install.sh` merges) |
| shell | `.zshenv`, `.zprofile`, `.zshrc`, `.p10k.zsh` | `.zshenv.local` (keys) |
| 9router gateway | nothing — it is an external service | its whole config: install tree, nginx vhosts, firewall unit, settings blob |

The gateway is the clearest case of *outside entirely*. The repo reaches it by
URL only (`models.yml` points at `https://ai.workofekajaya.com/v1`); no copy of
its listener config, service units, or settings snapshot is tracked, and none
should be — those apply to exactly one machine and a public repo is the wrong
place for them.

## Why directories need `--no-folding`

`stow` folds a package into a single symlink when every file in a destination
directory belongs to the package. For `omp`, `pi` and `dsh` that is fatal: the
destination (`~/.omp/agent`, `~/.pi/agent`, `~/.dsh`) also holds app state, so a
folded directory means the app writes its database into the repo. Those
packages are listed in `STOW_NO_FOLDING` in `scripts/packages.sh`, and the
validator asserts the flag is applied.

## Promotion checklist

To bring a piece in from `LOCAL-CONFIG.md`:

1. **De-host it.** Move host-specific values into a globbed snippet (nginx), a
   template with placeholders (`mcp.json.template`), or an env var reference
   (`apiKeyEnv: NINEROUTER_API_KEY`). A literal secret, address, or absolute
   home path is the blocker, not the file itself.
2. **Pick the owner.** Add the file under the package whose destination it maps
   to; if a new package, add it to `ALL_PACKAGES` in `scripts/packages.sh`.
3. **Check the folder rule.** If the destination directory also holds app state,
   add the package to `STOW_NO_FOLDING`.
4. **Let the check suite prove it.** `./scripts/validate.sh` runs
   `stow --simulate` for every package, so a file that maps nowhere fails the
   build.
5. **Delete the row** from `LOCAL-CONFIG.md` in the same commit, and update
   [AGENTS.md](../AGENTS.md) if a section describes the old path.

## What not to do

- Do not add a symlink for "the rest" and call it documented. A link into a
  machine-specific tree dangles for every other clone and rots without a
  failure. A list of paths in a tracked note cannot dangle.
- Do not list a path here that no longer exists, and do not list a secret's
  *contents* — name the file, never the value.
- Do not copy a live file back with `--capture`-style tooling without checking
  which side is newer. A stripped live copy overwrites a fuller tracked one and
  the deletion looks like an intentional edit.
