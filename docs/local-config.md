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

## How a surface splits in two

Every harness here splits the same way: the *declarative* files are tracked
(omp's `config.yml`/`models.yml`/`mcp.json`, pi's `mcp.json`, dsh's home patch
and units, the shell's rc files) and the *runtime* files are not (credentials,
sessions, logs, plugin trees, `node_modules`). The exact paths are in
[`../LOCAL-CONFIG.md`](../LOCAL-CONFIG.md); that file is the inventory, and this
page does not restate it.

Two cases need more than a list entry:

- **Claude Code** tracks *templates*, not the live files. The CLI rewrites
  `~/.claude/settings.json` and `~/.claude.json` in place, so `claude/install.sh`
  merges the tracked copies into them instead of linking.
- **The 9router gateway** is outside entirely, not just untracked. The repo
  reaches it by URL only (`models.yml` points at
  `https://ai.workofekajaya.com/v1`); no copy of its listener config, service
  units, or settings snapshot is tracked, because those apply to exactly one
  machine and a public repo is the wrong place for them.

## The one store two harnesses share

omp and pi keep separate `mcp.json`, settings and model stores, but both read
the same **skill collection** at `~/.agents/skills` (a symlink to
`~/skills`). omp reads it directly (`skills.enableAgentsUser: true` in
`omp/.omp/agent/config.yml`, one skill catalog for every harness that opts in);
pi reaches it through the per-skill symlinks the skills CLI writes into
`~/.pi/agent/skills/`.

So installing a skill is visible in both, and in OpenCode too — that is the
collection working as designed, not config leaking between harnesses. The
harness-*private* pieces stay private: `enablePiUser: false` and
`enableClaudeUser: false` keep pi's and Claude's own skill trees out of omp's
prompt, and each harness's `mcp.json` is read only by that harness.

## Why directories need `--no-folding`

`stow` folds a package into a single symlink when every file in a destination
directory belongs to the package. For `omp`, `pi` and `dsh` that is fatal: the
destination (`~/.omp/agent`, `~/.pi/agent`, `~/.dsh`) also holds app state, so a
folded directory means the app writes its database into the repo. Those
packages are listed in `STOW_NO_FOLDING` in `scripts/packages.sh`. The validator
reads that list to pass `--no-folding` to `stow --simulate`, but a simulation of
a folded package still succeeds — folding is legal. The actual guard is
`bootstrap.sh`'s fold-hazard check, which warns when `~/.omp`, `~/.dsh` or
`~/.pi` is a symlink.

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
