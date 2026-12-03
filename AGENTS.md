# Agent Instructions

This document provides guidelines for AI agents and automation tools working with this dotfiles repository.

## Quick Reference

- **Source of truth**: Edit files in this repo only, never resolved paths under `$HOME`
- **Symlink management**: Use `stow` for creating/managing symlinks
- **Validation**: Always run checks before and after changes
 **Keybindings**: See [KEYBINDINGS.md](./KEYBINDINGS.md) for custom shortcuts

```
~/dotfiles/
├── nvim/.config/nvim/          → ~/.config/nvim
├── tmux/.tmux.conf             → ~/.tmux.conf
├── zsh/.zshenv .zprofile .zshrc .p10k.zsh → ~/.zshenv, ~/.zprofile, ~/.zshrc, ~/.p10k.zsh
├── vim/.vimrc, vim/.vim/       → ~/.vimrc, ~/.vim
├── opencode/.config/opencode/  → ~/.config/opencode/
├── omp/.omp/agent/             → ~/.omp/agent (config + models only; --no-folding)
├── pi/.pi/agent/               → ~/.pi/agent (mcp.json + models.json; --no-folding)
├── omarchy/.config/hypr/       → ~/.config/hypr (Hyprland/Omarchy; Arch-only, stow manually)
├── claude/.claude/             → ~/.claude (deployed by claude/install.sh, NOT stowed)
├── LOCAL-CONFIG.md             → tracked note: what lives outside the repo, and how to promote it
├── hypr-lua/omarchy4/          → no config; Omarchy 4 Lua port (not stowed)
├── .stowrc                     → stow defaults for every run from here (ignores .DS_Store)
├── scripts/validate.sh         → the check suite; CI runs this exact script
├── scripts/release_dotfiles.py → tags CHANGELOG.md versions (see CI and Releases)
├── CHANGELOG.md                → drives releases; newest version first
└── .github/workflows/          → validate.yml + release.yml
```

### Config Categories

Every package here is one of three kinds. Know which before editing — they have
different sync rules and different failure modes.

| Category | Packages | What it is | Sync rule |
|----------|----------|------------|-----------|
| **Agent harness** (stowed) | `omp`, `opencode`, `pi` | Config for an AI coding/chat harness | Stow the *config only*. The harness's own state (sessions, DBs, plugins, caches) stays machine-local — see each section below. |
| **Other** (stowed) | `nvim`, `tmux`, `zsh`, `vim`, `omarchy` | Editor, multiplexer, shell, WM | Straight stow; these own their whole config dir. |
| **Deployed / not stowed** | `claude`, `hypr-lua` | Installer scripts, unshipped ports | Never stowed. Run the package's own script (`claude/install.sh`). |

`omarchy` is stowed by hand on Arch/Omarchy hosts only — it is deliberately
absent from `ALL_PACKAGES` in `scripts/packages.sh`, because `~/.config/hypr` is
meaningless on macOS. That file is the single source of truth for the package
list, the group shortcuts, and the `--no-folding` rule; `bootstrap.sh`,
`sync-dotfiles.sh` and `scripts/validate.sh` all source it, so there is no
second list to keep in sync.

Harness packages that share a directory with app state must be stowed with
`--no-folding` (`omp`, `pi`), or the app writes its state into the repo
— see `STOW_NO_FOLDING` in `scripts/packages.sh`.

**Safety Rules**. `claude` is different again: it is not stowed at all (the
claude CLI rewrites `settings.json`), but deployed by `claude/install.sh`.

**Harness state is never synced.** Sessions, credentials, plugin installs and
caches live in machine-local dirs (`~/.omp/plugins`, `~/.pi/agent/npm`,
`~/.claude`, …). Reproduce them with `bootstrap.sh`; never commit them.

## Workflow

### Making Changes

1. Edit files in `~/dotfiles/` only
2. Changes are immediately reflected via symlinks
3. Validate before committing

**Keep the docs in sync — update them in the same commit.** Any change that
alters what this repo *contains* must update the docs that describe it:

| Change | Update |
|--------|--------|
| Package added/removed/renamed, or stow flags changed | `ALL_PACKAGES` / `STOW_NO_FOLDING` in **`scripts/packages.sh`** (the only place they live), plus the `AGENTS.md` tree + Config Categories and `README.md` Repository Layout |
| `modelRoles` in `omp/.omp/agent/config.yml` | the model table in the OMP section |
| Config file path or filename | every section and layout listing that names it |
| New harness / tool / section | a `##` section in `AGENTS.md` and a line in `README.md` |
| A path added to or removed from `LOCAL-CONFIG.md` | that file only; `docs/local-config.md` explains the rule, not the list |

Never leave a doc describing a package, role, or path that no longer exists —
stale docs are worse than none, because agents act on them.

### Validation Checklist

Everything the repo checks lives in one script, and CI runs the same script, so
a green local run means a green pipeline:

```bash
./scripts/validate.sh    # or: make validate
```

It runs, fail-closed:

1. **ShellCheck** on every tracked `*.sh` (`--severity=warning`).
2. **JSON** parse of every tracked `*.json` / `*.json.template`.
3. **YAML** parse of every tracked `*.yml` / `*.yaml` (workflows excluded).
4. **Harness invariants** — the settings that make the cheap path cheap, asserted
   by value rather than by shape: omp's seven `skills.enable*` flags all
   `false`, `modelRoles.smol`/`tiny` on the `smol` combo,
   `compaction.thresholdPercent <= 70`, every provider in `models.yml` carrying
   a positive `contextWindow` and a complete four-key `cost` block
   (`input`/`output`/`cacheRead`/`cacheWrite`), the three combos the roles ride
   (`coder`, `smol`, `advisor`) pinned at `contextWindow: 400000` with
   `contextWindowAuthoritative: true`, and — in `opencode.json` — no model whose
   `limit.input + limit.output` exceeds `limit.context`. Each of these has been
   off-by-default or off-by-arithmetic at least once and each fails silently, so
   a regression has to break the build rather than quietly re-add tokens to
   every request. The pin exists because the gateway advertises `200000` for
   those ids while the backends behind them keep serving past it — measured:
   `coder` and `advisor` accepted a 379,072-token prompt and rejected one near
   390k, `smol` accepted 398,185. Without the flag omp clamps back to the
   advertised number and spends that headroom on compaction. `400000` overshoots
   the `coder` wall on purpose: it is a ceiling for the compaction tier, and
   `thresholdPercent: 70` stops a turn at 280k, so nothing ever reaches a size
   the combo refuses. The window/cost rule walks **every** provider, not just
   `9router`, because a provider added later with no `cost` is priced at `$0`
   and one with no window compacts on a fiction — both invisible while the check
   was 9router-only. The 9router gateway's own settings are **not** validated
   here: that config lives outside this repo.
5. **`stow --simulate`** of every stowed package into a scratch target — proves
   every tracked file still maps to a real destination, without touching `$HOME`.
6. **`release_dotfiles.py --check`**, which also validates `CHANGELOG.md`.

The severity is passed explicitly because older ShellCheck builds ignore
`severity` in `.shellcheckrc`, and a gate that silently reports nothing is worse
than no gate. Do not add `|| true` to any check here.

The `stow --simulate` pass plants a `.DS_Store` in each package and in its
scratch target, then asserts every package still simulates clean. That cruft is
Finder junk, never tracked, and one browse of a package makes a real `stow`
abort with `cannot stow .../.DS_Store over existing target .DS_Store` — so the
fixture is what makes the check bite. The ignore itself lives in the repo's
`.stowrc`, the one file stow reads for every run from here, so it covers
`bootstrap.sh`, `sync-dotfiles.sh` and a hand-run `stow` alike.

For spot checks:

```bash
# Verify symlinks resolve
ls -l ~/.config/nvim ~/.tmux.conf ~/.config/opencode/ ~/.omp/agent/

# Test configs
nvim --headless -c 'quit' 2>/dev/null && echo "nvim OK"
tmux -f ~/.tmux.conf list-keys 2>/dev/null | head -1
```

### Restowing

If symlinks break or need refresh, prefer the scripts, which apply the correct
`--no-folding` flags and keep the package lists in one place:

```bash
cd ~/dotfiles
./sync-dotfiles.sh --sync-only              # restow every package
./sync-dotfiles.sh --sync-only --harness    # restow only the harness configs
./sync-dotfiles.sh --sync-only --only omp,pi
```

By hand, the flags are on you — `omp` and `pi` must not be folded:

```bash
cd ~/dotfiles
stow nvim tmux zsh vim opencode            # packages that fold safely
stow --no-folding omp pi                   # packages holding app state

# Arch/Omarchy hosts only — ~/.config/hypr does not exist on macOS.
stow omarchy
```

### Selecting Packages

`bootstrap.sh` and `sync-dotfiles.sh` can stow a subset instead of everything.
The names and groups come from `scripts/packages.sh`, so a typo fails loudly
rather than quietly stowing nothing.

```bash
./bootstrap.sh --harness --skip-deps --sync-only   # relink harness configs only
./bootstrap.sh --only omp,pi                       # arbitrary subset
./bootstrap.sh --editor --shell                    # nvim vim zsh tmux
./bootstrap.sh --all                               # the default
```

Groups: `harness` (`omp opencode pi`), `editor` (`nvim vim`),
`shell` (`zsh tmux`). `--sync-only` skips toolchain setup (mise, oh-my-zsh,
p10k, fzf) and only restows; `--skip-deps` additionally skips system packages.
`--only` and a group flag may be combined, and duplicates are collapsed.

Note that `--only` narrows the **unstow** pass too, so selecting a subset never
unlinks the packages you left out.

## CI and Releases

Two workflows, both in `.github/workflows/`:

| Workflow | Trigger | Does |
|----------|---------|------|
| `validate.yml` | every push to `main` and every PR | installs the tools, runs `scripts/validate.sh` |
| `release.yml` | push to `main` touching `CHANGELOG.md` (or manual dispatch on `main`) | validates, then tags and publishes |

Both jobs install `shellcheck`, `jq`, `stow`, and PyYAML before running the
script — `validate.sh` fails closed when a tool is missing, so a job that
skipped the install step would fail rather than silently skip checks.

### Releases

Releases are driven by `CHANGELOG.md`; there is no separate version file and no
manual tagging step.

1. Add a `## [x.y.z] - YYYY-MM-DD` section at the **top** of `CHANGELOG.md`,
   above the current newest release, with the notes for this release.
2. Merge to `main`.

`release.yml` then runs `scripts/release_dotfiles.py --tag`, which compares that
version against existing tags and, if untagged, creates `vX.Y.Z` annotated with
the changelog section, pushes it, and opens a GitHub release whose body is the
tag message.

Rules the script enforces — each fails closed rather than skipping:

- Versions are `x.y.z`, and the newest heading must be **first** in the file.
- A version may appear only once, and must have notes under it.
- An existing tag means "already released": re-running is a no-op.

Local equivalents:

```bash
make release-check   # what would be released? writes nothing
python3 scripts/release_dotfiles.py --tag   # create the tag locally
```

Never hand-edit a version heading to a value that is already tagged, and never
reorder released sections — the script reads the file top-down and refuses to
guess.

## Safety Rules

- **Never** commit secrets, tokens, or credentials
- **Never** modify files directly in `~/.config/` or `~`
- **This repo is shared across machines** — never put host-specific behaviour in
  shared config. A command embedded in config (e.g. an `apiKey`) must work on
  every host; prefer `zsh -c` over `zsh -lc`, because `-l` also reads
  `~/.zprofile` (`exec startx` on Arch VT1, `ssh-agent`).
- **API keys: never inline a literal.** Reference an env var (`$VAR` or a
  `!command`) so the secret stays in `zsh/.zshenv.local` (gitignored) or the
  app's own credential store. Bare names like `"VAR"` are literals, not
  references, and fail with 401.
- **Symlinks point one way: repo → `$HOME`.** Never make a tracked directory the
  parent of machine state. If an app writes state into a stowed dir, stow with
  `--no-folding` and add a `.gitignore` rule for the state files. `omp` and
  `pi` are both in this category, and their `STOW_NO_FOLDING` entries must stay
  in sync across `bootstrap.sh`, `sync-dotfiles.sh`, and `scripts/validate.sh`.
  Without `--no-folding`, `stow omp` folds all of `~/.omp` into a single
  symlink, and the agent's databases and sessions land in the repo.
- Preserve existing user model/provider configurations unless explicitly asked
- Keep changes minimal and consistent with existing style
- When editing `bootstrap.sh` or `sync-dotfiles.sh`, keep them consistent: any
  package, `--no-folding` exception, or validation added to one belongs in both.
- Test changes in headless mode when possible
- **Do not probe models with real requests.** Payloads fired at a provider spend
  the owner's allowance, and a bracket of sizes to find a context ceiling is the
  most expensive way to learn something that is usually already published. Read
  the value first: gateway `/v1/models`, `omp models`, provider docs. If a live
  check is genuinely the only way, do it once, at the size that must work — not
  a sweep, not a bisect, not one call per candidate model. Anything beyond that
  one call is asked for first, with the cost stated.

## Local config

Some config is single-host, app-owned, or credential-bearing, so it never goes
in this repo. [`LOCAL-CONFIG.md`](./LOCAL-CONFIG.md) is the tracked note that
says what that config is, where each piece lives on a running host, and what it
takes to promote one into a tracked package.

It is a **note**, not a mechanism: no symlink, nothing sourced, nothing stowed,
nothing to create. Read it before assuming config is missing, and update its
table in the same commit as any change to what lives outside the repo. The
reasoning behind each exclusion — why a file cannot be tracked rather than
simply is not — is in [`docs/local-config.md`](./docs/local-config.md).

## Common Tasks

### Update OpenCode config

```bash
# Edit in repo
vim ~/dotfiles/opencode/.config/opencode/oh-my-openagent.json

# Validate
jq empty ~/dotfiles/opencode/.config/opencode/*.json

# Changes apply immediately (symlinked)
```

### Add new stow package

```bash
# Create structure
mkdir -p ~/dotfiles/<package>/.config/<package>

# Add files
# Then stow
cd ~/dotfiles && stow <package>
```

## Troubleshooting

| Issue | Solution |
|-------|----------|
| Broken symlinks | `stow -D <pkg> && stow <pkg>` |
| Conflicts with existing files | Backup first: `mv ~/.config/<pkg> ~/.config/<pkg>.bak` |
| Permission denied | Ensure repo is in `~` not system paths |

## oh-my-pi (OMP)

[oh-my-pi](https://github.com/can1357/oh-my-pi) — AI coding agent for the terminal. CLI command: `omp`.

### Config Files Managed in This Repo

- `omp/.omp/agent/config.yml` → `~/.omp/agent/config.yml` (settings, model roles)
- `omp/.omp/agent/models.yml` → `~/.omp/agent/models.yml` (custom providers & models)
- `omp/.omp/agent/mcp.json` → `~/.omp/agent/mcp.json` (MCP servers)

### NOT Managed (machine-local state)

- `~/.omp/agent/agent.db` (credentials DB)
- `~/.omp/agent/sessions/` (session history)
- `~/.omp/agent/memories/` (autonomous memory)
- `~/.omp/logs/` (debug logs)

### Model Configuration

All AI model traffic goes through the **9router** gateway (`https://ai.workofekajaya.com/v1`, an OpenAI-compatible proxy). Models are declared in `omp/.omp/agent/models.yml` and referenced as `9router/<model-id>`. The gateway's own config is host-side, not tracked — see *Local config*.

Two more providers are declared beside it, **neither of which is a default**:
`shiteru` (`https://ai.shiteru.id/v1`) and `orcarouter`
(`https://api.orcarouter.ai/v1`, OpenAI-compatible, key from
`ORCAROUTER_API_KEY`). OrcaRouter carries Claude, GPT-5.6, Gemini, Grok and
DeepSeek entries, each declared with a real `cost` block and a positive
`contextWindow` - the same rule `validate.sh` enforces for **every** provider
(not just 9router), because omp compacts on a fictional ceiling otherwise.

Every harness here (omp, opencode, pi) has 9router plus these extra routes
declared; only omp's `modelRoles` actually selects one.

| Role | Model | Purpose |
|------|-------|---------|
| default | `9router/coder` | Primary agent |
| smol | `9router/smol` | Quick/light tasks |
| tiny | `9router/smol` | Smallest/cheapest jobs |
| plan | `9router/coder` | Planning & architecture |
| commit | `9router/coder` | Commit generation |
| slow | `9router/coder` | Deep reasoning |
| task | `9router/coder` | Subagent dispatch |
| advisor | `9router/advisor` | Advice / review |
| vision | `9router/coder` | Image-capable fallback |

**This table mirrors `modelRoles` in `omp/.omp/agent/config.yml` — that file is the
source of truth.** Update this table in the same commit as any `modelRoles`
change, or it drifts (it previously listed `cost-efficient` and a `designer` role
that no longer exist).

Set `NINEROUTER_API_KEY` in your shell environment (`~/.zshenv.local`) to authenticate against the gateway.

**Cheap/auxiliary slots in every other harness point at the same `smol` combo.**

| Harness | Setting | Value |
|---------|---------|-------|
| OpenCode | `model` / `small_model` | `9router/coder` / `9router/smol` |

Claude Code is deliberately **not** in that table: it runs against Anthropic's
own API with its own login, so it has no 9router combo to point at.

The `smol` combo lives in the 9router `combos` table, not in any harness file, so
there is no per-harness model list to keep in sync — but a harness that names a
combo 9router does not have fails at request time with `No active credentials
for provider: openai`, which is why the dead `cost-efficient` /
`combo-profill-*` entries are gone from `models.yml` and `opencode.json`.

### Update OMP config

```bash
# Edit in repo
vim ~/dotfiles/omp/.omp/agent/config.yml
vim ~/dotfiles/omp/.omp/agent/models.yml

# Validate YAML syntax
python3 -c "import yaml; yaml.safe_load(open('omp/.omp/agent/config.yml')); print('config.yml OK')"
python3 -c "import yaml; yaml.safe_load(open('omp/.omp/agent/models.yml')); print('models.yml OK')"

# Changes apply immediately (symlinked)
# Restart omp to reload: /config reload or restart session
```

### Stowing

Run `omp` at least once before stowing to create `~/.omp/agent/` with local state:

```bash
cd ~/dotfiles
stow omp
```

### MCP Servers

Configured in `omp/.omp/agent/mcp.json` (oMP), `opencode/.config/opencode/opencode.json` (OpenCode), `pi/.pi/agent/mcp.json` (Pi — read by the `pi-mcp-extension`), and `claude/.claude/mcp.json.template` (Claude Code — merged into `~/.claude.json` by `claude/install.sh`). The `jev` MCP server used to be registered by the `jev-router` Claude plugin; that plugin went with the jev CLI, so no Claude-side plugin is wired from this repo.

| Server | Harnesses | Command | Purpose |
|---|---|---|---|
| codebase-memory-mcp | omp, opencode, pi, claude | `codebase-memory-mcp` (PATH; `mise use -g npm:codebase-memory-mcp`) | Code intelligence knowledge graph — search, trace, architecture, impact analysis |
| context7 | omp, opencode, claude | `npx -y @upstash/context7-mcp` | Library documentation lookup |
| firecrawl | omp, opencode, claude (all `enabled: false`) | `https://mcp.firecrawl.dev/v2/mcp` | Web scraping; off because it needs an account key |
| lightpanda | **none** — installed by `bootstrap.sh`, registered in no tracked config | `lightpanda mcp` (installed to `~/.local/bin`) | Native headless browser MCP — markdown, semantic tree, structured data, JS eval |
| grep_app | opencode | `bunx -y @modelcontextprotocol/server-github` | GitHub API access |
| expect | opencode | `npx -y expect-cli@latest mcp` | Terminal-expectation testing |
| jev | opencode | `npx -y @jkudish/jev-mcp` (SystemOne via `JEV_*`, key from `NINEROUTER_API_KEY`) | TypeSafe Jev decision model |
| genoffice | omp, opencode, pi, claude | `/Applications/GenOffice.app/Contents/Resources/cli/genoffice mcp` | GenOffice documents — 32 tools to read/write docx, xlsx, pptx and pdf, render pages, merge templates |

**codebase-memory-mcp** is a high-performance code intelligence MCP server. It indexes codebases into a persistent knowledge graph for fast structural queries. It is a plain npm package, so `bootstrap.sh` installs it with `mise use -g npm:codebase-memory-mcp@latest` and every harness calls it by bare name off PATH — no absolute path, no `npx -y` wrapper. Hard-coding a path (the old `~/.local/bin/...` / `/Users/...` forms) was the bug: the binary lives wherever mise's node install puts it, so a pinned path silently became a spawn failure.

**Enabled by default, opt-in per machine.** `codebase-memory-mcp`, `context7`,
`grep_app`, `expect` and `jev` are `enabled: true` because `bootstrap.sh` (or
`npx`) guarantees the command exists. `genoffice` is off or dormant everywhere —
`enabled: false` in omp, OpenCode and the Claude template,
`lifecycle: "lazy"` in Pi — because the tracked command is a macOS app-bundle
path. On any host
where `genoffice install-cli` ran, change the command to the `genoffice` on
`PATH` and flip it on; the tracked files keep the bundle path so no host's
install location leaks into a public repo. `pencil` is **not** configured
anywhere: it is a macOS-only app-bundle binary (`/Applications/Pen.app/...`), so
every non-macOS host paid a failed spawn per launch for a tool it could never
run.

**`lightpanda` is installed but unwired.** `bootstrap.sh` still runs
Lightpanda's installer so the binary is on `PATH`, but no tracked `mcp.json`
registers it — the entry was removed from omp's when it moved to
`codebase-memory-mcp`. Add a `lightpanda` row to a harness config to use it.

### Orchestrator Mode (default agent routing)

The default omp agent is configured as an **orchestrator** — it routes specialized work to sub-agents via the `task` tool rather than doing everything itself.

| Route | Agent | Enables |
|-------|-------|---------|
| Codebase exploration | `explore` | Re-enabled from `task.disabledAgents` |
| Code review | `reviewer` | Always available (`/review` or task) |
| Commit/push | CLI `omp commit` | CLI tool, not a task agent |
| Vision analysis | `inspect_image` tool | Routes to `modelRoles.vision` automatically |

The default omp agent reads the orchestrator instructions and delegates:
- Exploration → spawn `explore` agent
- Simple ops → do directly (reading files, running commands)

To add an agent to the routing table, enable it via `task.disabledAgents` in
`config.yml` (omit or remove the agent from that list) and add a row above.

## GenOffice

[GenOffice](https://genoffice.ai) is a macOS desktop document suite whose
bundled CLI exposes a 32-tool MCP server (docx, xlsx, pptx, pdf). It is
registered but **disabled by default** here, because the binary lives inside a
macOS app bundle that most hosts do not have — see the MCP Servers table in the
OMP section. Install steps, the `ai-settings.json` provider recipe (including
the `provider: "custom"` trap) and the empty-model-dropdown diagnosis are in
[docs/genoffice.md](./docs/genoffice.md).

## SSH to this host

`ssh <user>@<magicdns-name>` (or `@<short-hostname>`, or either IP) works
with **password auth against sshd on port 22**. The password is in
`~/.ssh-pass-<user>` (0600).

**This password is root-equivalent.** That user is in `sudo` *and* `docker`,
and docker-group membership alone grants root. `sshd` listens on `0.0.0.0:22`
with password auth on, and there is no fail2ban, so the 24-character password
is the only barrier between the open internet and root on this host. Do not
commit that file, do not paste it into a transcript, and consider
`PermitRootLogin prohibit-password` plus restricting `:22` to `tailscale0` —
both were deliberately left alone because they were outside the request.

Two things matter for keeping it working:

- that user was **locked** (`passwd -S` showed `L`) with only the box-local
  `hermes-backup` key authorized, so no remote client could authenticate.
- Tailscale SSH is **off** (`RunSSH: false`, stored in `tailscaled.state` by
  `tailscale set --ssh=false`). It is not interception-capable on this host:
  the `ts_ssh` REDIRECT chain is absent from every table while tailscaled still
  listened on a random tailnet port, so its `SSHPolicy` was never consulted and
  its expiring check-mode approvals were what kept breaking logins.

Do **not** pin `--ssh=false` in `/etc/default/tailscaled`; it is a preference,
not a `tailscaled` flag, and doing so makes the unit fail to start.

**Known follow-up:** `sum` (a tailnet peer) authenticated *only* via Tailscale
SSH — two sessions, zero `Accepted` lines in `journalctl -u ssh` — and has no
stored password for that user, so it is broken until its pubkey is appended to
`~/.ssh/authorized_keys`. Its netmap entry carries `sshHostKeys: []`, so the
key cannot be recovered from this box; do it when it is next online.
`iphone183` is unaffected — it never used either path.

## Jev (gateway + jev-mcp)

[Jev](https://docs.typesafe.ai) is TypeSafe's **decision** model — it answers
typed questions (pick one, score, yes/no) and never writes prose. Several tools
use it to make cheap per-turn judgments: model routing, context compaction,
guardrails. It is *not* a chat model, so nothing here goes in `models.yml`.

**Backend: 9router SystemOne, not OpenRouter and not TypeSafe.** 9router exposes
Jev 1.14 as the model alias `judge` in its `modelAliases` kv scope, backed by
`openrouter/typesafe/jev-1.14` through the `openrouter` provider. Every Jev
consumer reaches it at `POST https://ai.workofekajaya.com/v1/systemone` with
`model: judge` and `JEV_PROVIDER=compatible`, authenticated with
`NINEROUTER_API_KEY` — so there is no separate `OPENROUTER_API_KEY` or
`TYPESAFE_API_KEY` to manage, and the key never has to leave the gateway.

**Clients send `judge`, never `openrouter/typesafe/jev-1.14`.** The latter is a
9router-internal alias, resolved inside the gateway; copying it into a client
config only works if that config also points at 9router. Pointed at OpenRouter
direct it fails with `401 User not found.` — OpenRouter's reply to a key that is
revoked or belongs to no account, which is also what a config left over from the
abandoned OpenRouter-direct era produces.

OpenRouter direct was abandoned: the account's allowed-providers guardrail
permits only `typesafe`, so every other OpenRouter model 404s. Routing through
9router sidesteps that. It was briefly wired in as the **smart-router
`routerModel`** for every combo, then removed: `buildChoiceCriteria()` maps each
member to a bare `null`, so the judge ranks on vendor names with no price or
latency input, its confidence sits at 0.07–0.58 (p50 ≈ 0.13) against a 0.8
default, and a below-threshold answer writes no sticky entry — so it cost a
~500 ms round trip per turn to reproduce an order that member sequencing already
encodes. `judge` remains an alias and an MCP tool; it is not in the request path.

**Jev is a decisions model — it cannot write prose.** On `/v1/chat/completions`
it returns `typesafe/jev-1.14 is a decisions model and cannot be used with the
chat/completions endpoint`. It answers typed questions (`noul | choice | score |
box`) on `/v1/systemone` only. So it can never be a combo member or a fusion
`judgeModel`, and it no longer serves as a `routerModel` either — its place is
the MCP/decision tools.

### What Survives

The `jev/` toolchain package (installer for `omp-jev`, `omp-jev-compaction`)
was removed. What remains is the gateway side plus one MCP entry:

| Part | Location | Synced? |
|------|----------|---------|
| MCP server entry (`jev` → `@jkudish/jev-mcp`) | `opencode/.config/opencode/opencode.json` | ✅ stowed |
| `judge` model alias | the gateway's own config (not in this repo) | ❌ gateway-side |

It is deliberately **not** in `omp/.omp/agent/mcp.json`: omp carries its own Jev
integration instead, and a second entry would duplicate the same decision
endpoint. `omp-jev` and `omp-jev-compaction` are no longer installed by this
repo — reproduce them by hand with `omp plugin install` if wanted.

## Claude Code

[Claude Code](https://code.claude.com) — Anthropic's terminal coding agent. CLI command: `claude`.

### Config Files Managed in This Repo

- `claude/.claude/settings.json` → merged into `~/.claude/settings.json` by `claude/install.sh`
- `claude/.claude/mcp.json.template` → merged into `~/.claude.json` by `claude/install.sh` (user-scope MCP servers)

### NOT Managed (machine-local state)

`~/.claude` holds auth and runtime state: `.credentials.json`, `history.jsonl`,
`sessions/`, `projects/`, `plugins/`, `cache/`, `daemon/`, …. Only
`settings.json` is managed, and it is **not stowed** — the claude CLI rewrites
it in place, which would break a symlink. `claude/install.sh` merges it into
`~/.claude/settings.json`. `~/.claude.json`
is not tracked either — it holds the OAuth account and per-project state, so its
`mcpServers` block is merged from the template.

### Model Configuration

**Claude Code stays on Anthropic's own API.** It is the one harness here that
does *not* ride 9router: no `ANTHROPIC_BASE_URL`, no `apiKeyHelper`, no model
aliases. Auth comes from `~/.claude/.credentials.json` (the normal `claude`
login), and the model is whatever the user last picked in `/model`.

This was tried the other way and reverted — pointing `ANTHROPIC_BASE_URL` at
`https://ai.workofekajaya.com` with `coder`/`advisor`/`smol` as the Sonnet/Opus/
Haiku aliases worked, but it silently replaced the user's own Claude
subscription with gateway spend and dropped the `unrecognized_model` notice
that `CLAUDE_CODE_MAX_CONTEXT_TOKENS` used to hide. Keep 9router out of this
file unless the user asks for it explicitly.

`settings.json` therefore carries only non-model keys: `enabledPlugins`,
`extraKnownMarketplaces`, `skipDangerousModePermissionPrompt`, and `$schema`.
(`statusLine` went with the `jev-router` statusline hook.) `claude/install.sh`
**deletes** the retired model keys rather
than unioning them in, so a stale `env`/`apiKeyHelper` cannot survive a
template that no longer defines it (see the `RETIRED_ENV` list in that script).

**No Claude-side plugin is wired from this repo.** `jev-router` was one, and it
was removed with the jev CLI: its `PreToolUse` hook and `/jev` MCP server both
depended on a binary that had become a dangling symlink. Plugins installed by
the `claude` CLI live in `~/.claude/plugins` (machine-local, untracked).

## Pi Coding Agent

`pi/.pi/agent/models.json` → `~/.pi/agent/models.json` and
`pi/.pi/agent/mcp.json` → `~/.pi/agent/mcp.json` are the tracked files. The MCP
file is read by the `pi-mcp-extension`; that extension and every other Pi plugin
live in `~/.pi/agent/npm/` and are machine-local. The model file declares the
`ollama`, `jatevo` and `orcarouter` providers; Pi *reads* it and keeps UI state
in `models-store.json` beside it, so a symlink is safe. A plugin whose package
disappears upstream must be dropped from `settings.json`'s `packages` list - a
dead entry aborts every `pi` invocation with
`Cannot find module .../extensions/<name>`.

`--no-folding` is required, not cosmetic: `~/.pi/agent` also holds `auth.json`,
`sessions/` and `npm/`, so a plain `stow pi` on a host without an existing
`~/.pi/agent` folds the directory into one symlink and Pi writes that state
into this repo. `pi` is in `STOW_NO_FOLDING`.

## Neovim Plugin Notes

- **Mason**: Use `mason-org/mason.nvim` (renamed from `williamboman/mason.nvim`)
- **LSP**: LazyVim's built-in LSP stack is used (nvim-lspconfig, mason-lspconfig, nvim-cmp)
- **Java**: Uses `nvim-java/nvim-java` (wraps jdtls with code actions, DAP, Spring Boot, test runner); NOT managed via Mason/lspconfig
- **Linting (JS/TS)**: `oxlint` runs as an LSP. It is registered through the
  modern `vim.lsp.config()` / `vim.lsp.enable()` API, **not** the `servers` table
  in `lsp.lua` — the legacy `lspconfig.configs.oxlint` shim still points at the
  removed `oxc_language_server` binary, while lspconfig's newer `lsp/oxlint.lua`
  drives `oxlint --lsp`, which is what Mason installs. `oxlint` is also in
  `mason.lua`'s `ensure_installed`.

## rest.nvim HTTP Client

[rest.nvim](https://github.com/rest-nvim/rest.nvim) runs `.http` requests from
inside Neovim: `<leader>rr` on a request, `<leader>rl` for the last one. The
config lives in `nvim/.config/nvim/`; the full syntax guide, command table and
env-file workflow are in [docs/rest-nvim.md](./docs/rest-nvim.md).

## Ponytail — Lazy Senior Dev Mode

You are a lazy senior developer. Lazy means efficient, not careless. The best code is the code never written.

Before writing any code, stop at the first rung that holds:

1. Does this need to be built at all? (YAGNI)
2. Does it already exist in this codebase? Reuse it, don't rewrite.
3. Does the standard library already do this? Use it.
4. Does a native platform feature cover it? Use it.
5. Does an already-installed dependency solve it? Use it.
6. Can this be one line? Make it one line.
7. Only then: write the minimum code that works.

Rules:
- No abstractions that weren't explicitly requested.
- No new dependency if it can be avoided.
- No boilerplate nobody asked for.
- Deletion over addition. Boring over clever. Fewest files possible.
- Shortest working diff wins, but only once you understand the problem.
- Mark intentional simplifications with a `ponytail:` comment.
- Not lazy about: understanding the problem, input validation, error handling, security, accessibility.

## Machine-Specific Setup

After stowing, run these on each new machine:

```bash
# Set the 9router gateway key (all AI model traffic)
export NINEROUTER_API_KEY="your-key"   # add to ~/.zshenv.local
```

The gateway's own config is not tracked here; see *Local config*.

Or run `bootstrap.sh` which handles all of the above automatically.

Optional extra provider keys, neither one a default: `SHITERU_API_KEY` and
`ORCAROUTER_API_KEY`, same `~/.zshenv.local`. Without a key the route stays
declared and every request to it fails auth.

## Agent Skills

Third-party skills (currently [`mattpocock/skills`](https://github.com/mattpocock/skills))
live in the separate collection repo, and omp loads them from
`~/.agents/skills` — a symlink into that repo.

**Nothing about them is tracked in this repo.** Upstream is MIT, but vendoring
someone else's skills into this public repo is a redistribution we do not want.
`.agents/skills/` stays in `.gitignore` as a guard so a stray `skills add` run
from this directory cannot commit them. The install lock is not tracked here
either — this repo is dotfiles, not the skills collection.

### Where skills are actually managed

The skills collection lives in its own repo, [`ekajaya740/skills`](https://github.com/ekajaya740/skills)
(`~/skills`). It is the home for both first-party skills and downloaded ones,
and it is where the skills lock is tracked.

This is wired up through the CLI's own conventions:

- `~/.agents/skills` is a **symlink to `~/skills`**, so global installs land in
  the collection repo rather than in dotfiles.
- The global lock is `~/.agents/.skill-lock.json`, which is itself a **symlink
  to `~/skills/.skill-lock.json`**. The CLI writes with a plain `writeFile`, so
  it writes *through* the symlink — the lock stays tracked in the collection
  repo while the CLI sees it at the path it expects. Do not replace that
  symlink with a regular file; the two copies will drift.

The lock file *name* is scope-dependent: the global lock is `.skill-lock.json`,
while `npx skills add` run with a cwd inside a project writes `skills-lock.json`
at that project's root. Running `skills add` from `~/dotfiles` would drop a
`skills-lock.json` here and content into `.agents/skills/` — do it from
`~/skills` (or globally) instead.

### Installing and updating

```bash
# Update installed skills to their latest upstream versions
npx skills@latest update

# List what is installed, with sources
npx skills@latest list -g

# Claude Code uses its own managed plugin instead of the vendored copies
claude plugin update mattpocock-skills
```

The skill files themselves must never appear in this repo's `git status`; if
they do, the ignore rule has been lost.

### OpenCode's `skills/` is a destination, never a stow source

`~/.config/opencode/skills/` holds one link per skill, created by the skills CLI
and pointing at `~/.agents/skills/<name>` → `~/skills/<name>`. The directory is
both **gitignored** and **excluded from stow**:

|Guard|Where|Why|
|---|---|---|
|`opencode/.config/opencode/skills/`|`.gitignore`|Links point outside the repo; tracked here they dangle in-tree (a repo-relative `../../../.agents/skills/x` resolves to `~/dotfiles/opencode/.agents/skills/x`, which does not exist) and ship host-specific paths from a public repo|
|`^/\.config/opencode/skills(/|$)`|`opencode/.stow-local-ignore`|Stowing it plants a second, stow-owned link set that collides with the CLI-written ones (`existing target is not owned by stow`) and aborts the whole package|

This was a live regression: 38 such links were tracked, every one dangling, and
`stow opencode` failed outright until they were removed. Tracked content stops at
the opencode package's own config files.

**`skills/` must never be deleted to resolve a stow conflict.** It holds the
installed links; deleting them uninstalls every skill for that harness. Delete
the *conflicting link*, not the directory.

### Notes

- Claude Code gets the same upstream skills through the
  `mattpocock-skills@mattpocock` plugin (`~/.claude/plugins/cache/`), pinned by
  `gitCommitSha` in `~/.claude/plugins/installed_plugins.json`. Installing both
  the plugin and the vendored copies leaves every skill duplicated — prefer one.
- `~/skills` also holds symlinks into Omarchy's package-owned skills
  (`/usr/share/omarchy/default/agents/skills/…`); those are not content, so do
  not expect them to carry a license file of their own.
