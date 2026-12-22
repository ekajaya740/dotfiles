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
├── omp/.omp/agent/             → ~/.omp/agent (config, models, mcp, extensions/rtk.ts; --no-folding)
├── pi/.pi/agent/               → ~/.pi/agent (mcp.json, models.json, extensions/rtk.ts; --no-folding)
├── omarchy/.config/hypr/       → ~/.config/hypr (Hyprland/Omarchy; Arch-only, stow manually)
├── claude/.claude/             → ~/.claude (deployed by claude/install.sh, NOT stowed)
├── dsh/                        → DeepSeek Harness config + desktop install.sh (NOT stowed)
├── LOCAL-CONFIG.md             → tracked note: what lives outside the repo, and how to promote it
├── local-config.example.md     → template for the per-host pointer (local-config.local, gitignored)
├── hypr-lua/omarchy4/          → no config; Omarchy 4 Lua port (not stowed)
├── .stowrc                     → stow defaults for every run from here (ignores .DS_Store)
├── scripts/validate.sh         → the check suite; CI runs this exact script
├── scripts/rtk.sh              → rtk install + harness-file refresh, shared by both installers
├── scripts/release_dotfiles.py → tags CHANGELOG.md versions (see CI and Releases)
├── CHANGELOG.md                → drives releases; newest version first
└── .github/workflows/          → validate.yml + release.yml
```

### Config Categories

Every package here is one of three kinds. Know which before editing — they have
different sync rules and different failure modes.

| Category | Packages | What it is | Sync rule |
|----------|----------|------------|-----------|
| **Agent harness** (stowed) | `omp`, `pi` | Config for an AI coding/chat harness | Stow the *config only*. The harness's own state (sessions, DBs, plugins, caches) stays machine-local — see each section below. |
| **Other** (stowed) | `nvim`, `tmux`, `zsh`, `vim`, `omarchy` | Editor, multiplexer, shell, WM | Straight stow; these own their whole config dir. |
| **Deployed / not stowed** | `claude`, `hypr-lua`, `dsh` | Installer scripts, unshipped ports | Never stowed. Run the package's own script (`claude/install.sh`, `dsh/install.sh`). |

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
   `false`, every `modelRoles` entry on `console-ollama-cloud/deepseek-v4.1-flash`,
   `compaction.thresholdTokens = 400000`, `title.generator = tiny`, every
   provider in `models.yml` carrying a positive `contextWindow` and a complete
   four-key `cost` block (`input`/`output`/`cacheRead`/`cacheWrite`). The
   compaction pin is a fixed trigger, so the budget stays 400k whichever model
   a role rides; omp caps it to window minus reserve on a model that declares
   less. Title generation is metadata, so it stays on the DeepSeek tiny role
   instead of forking a Claude session and spending a Haiku turn. Each of
   these has been off-by-default or off-by-arithmetic at least once and each
   fails silently, so a regression has to break the build rather than quietly
   re-add tokens to every request. The window/cost rule walks **every**
   provider, not just one: a provider added later with no `cost` is priced at
   `$0` and one with no window compacts on a fiction — both invisible while the
   check was single-provider. Every `modelRoles` entry must also name a
   provider `models.yml` declares, so a stale name or a typo is a build failure
   instead of a 404 on a real turn. OrcaRouter's own settings are **not**
   validated here: it is a hosted service with no tracked config.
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
ls -l ~/.config/nvim ~/.tmux.conf ~/.omp/agent/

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
stow nvim tmux zsh vim                     # packages that fold safely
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

Groups: `harness` (`omp pi`), `editor` (`nvim vim`),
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

### The local pointer (per host, gitignored)

`LOCAL-CONFIG.md` is the generic list. Each host can add **its own** promotion
backlog with one link that is never committed:

```
local-config.example.md   ->  tracked template (the shape)
local-config.local        ->  per-host symlink, GITIGNORED (/*.local)
~/local-config.md         ->  the real file, OUTSIDE the repo
```

```bash
cp local-config.example.md ~/local-config.md   # then edit it
ln -sfn ~/local-config.md local-config.local   # from the repo root
```

The convention is what makes it safe: the link is ignored, its target is
outside the repo, and nothing sources or stows either. Its only job is to hold
host-specific config that *could* graduate into a tracked package, so
configuration thinking stays centralised here while the host-specific values do
not. When a row graduates, it moves under the owning package, gets stowed, and
the row is deleted.

`scripts/validate.sh` guards the shape, all four cases exercised: no link is
fine (a fresh clone has none); a link resolving **inside** the repo fails
(edits through it would hit tracked files); a **dangling** link fails (a stale
pointer); a regular file fails (it must be a symlink, or its contents would be
committed). Never point it at a tracked file, and never commit the target — if
`git status` shows it, the ignore rule has been lost.

## Common Tasks

### Add an ACP agent to omp

```bash
# Edit the registry, then confirm the provider registered
vim ~/dotfiles/omp/.omp/agent/extensions/acp/agents.json
omp models <provider>          # e.g. omp models claude-code
```

An entry is `provider`, `command` (the ACP adapter argv), and `models`; optional
`commandEnv`/`approveEnv`/`startupEnv` name per-agent overrides. Nothing else
needs a new extension — the bridge registers every entry.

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
- `omp/.omp/agent/extensions/rtk.ts` → `~/.omp/agent/extensions/rtk.ts` (RTK command rewrite; written by `rtk init`, refreshed by `refresh_rtk_harnesses`)
- `omp/.omp/agent/extensions/acp/agents.json` → `~/.omp/agent/extensions/acp/agents.json` (ACP agent registry)
- `omp/.omp/agent/extensions/acp/index.js` → `~/.omp/agent/extensions/acp/index.js` (ACP provider bridge)

### NOT Managed (machine-local state)

- `~/.omp/agent/agent.db` (credentials DB)
- `~/.omp/agent/sessions/` (session history)
- `~/.omp/agent/memories/` (autonomous memory)
- `~/.omp/logs/` (debug logs)

### ACP Agents

omp is the machine's ACP hub. `extensions/acp/` registers every agent in
`agents.json` as a command-backed provider, so Claude Code — and any Codex,
Antigravity, or other ACP adapter added later — is selectable as
`<provider>/<model>` inside omp. The agent keeps its own login and tool loop;
omp only sends prompts over ACP and streams the answer back. No other harness
gets an ACP bridge.

Each `agents.json` entry is `{ provider, command, models }`, plus optional
`commandEnv`/`approveEnv`/`startupEnv` overrides and an `env` map for the adapter
process; `ACP_APPROVE=0` and `ACP_STARTUP_MS` apply globally. A provider whose
adapter is not installed is still registered and fails at request time, so an
entry for a tool you do not have costs nothing until used. Claude Code gets
`DISABLE_AUTO_COMPACT=1`, so omp owns compaction and Claude cannot rewrite the
same session first.

After `session/new`, the bridge switches the ACP session to
`bypassPermissions`. Claude Code otherwise starts in `auto`, whose classifier
can deny a destructive tool before the adapter's `requestPermission` reaches
the bridge. Adapters without session modes keep their default after the
`session/set_mode` error is ignored.

ACP tool calls and subagents run inside the adapter, so the bridge forwards
their `tool_call`/`tool_call_update` statuses as thinking snippets; otherwise
omp's stream looks idle while Claude works. A prompt is failed after 15 minutes
without any stream update (`ACP_PROMPT_IDLE_MS` overrides it); the host is then
closed so the turn fails clearly instead of waiting forever. The watchdog is
paused while any ACP tool reports `pending`/`in_progress`, because ACP sends no
heartbeat between a tool's start and its completion; it re-arms when the last
tool finishes, so a long build survives while a silent model call still fails.
While a tool is active, the bridge emits a status line every 5 seconds
(`ACP_TOOL_HEARTBEAT_MS`) so the UI shows elapsed progress instead of going
silent. If no tool is active and the model has not sent an update, it emits a
`waiting for response` line with the elapsed time. The 10-minute idle stop is
paused for the duration of a prompt as well.

Tool status is debounced (250ms, 700ms for generic titles) so streamed input
updates settle into one line; `rawInput.description` is preferred over the raw
command, `ToolSearch` is suppressed, and only explicit ACP status changes emit
lines. A `Monitor` tool call completes immediately after arming a watch, and a
background Bash call completes immediately after spawning; label those
`Monitor armed · task … · expires in …` and `Background command started · … ·
ID …` rather than `completed`.

ACP sends autonomous follow-up updates after the prompt returns when a
background Bash or Monitor fires. The host keeps a background sink after
`out.done` and forwards those updates as display-only `acp-background` custom
messages through `pi.sendMessage(..., { triggerTurn: false })`, debounced into
one message per quiet window. ACP text chunks carry `messageId`; when the ID
changes inside one window, insert a paragraph break so separate autonomous
messages stay separate. Never drop them by clearing `host.sink` at prompt end,
and do not trigger a second model turn — Claude has already processed the event
inside its own session.

The bridge persists each ACP `sessionId` under the omp session id in
`~/.omp/agent/acp-sessions.json` (`ACP_SESSION_STORE` overrides the path). A
resumed omp session calls ACP `session/load`, so Claude replays its own history
instead of receiving a serialized copy. If the stored session is gone, the
bridge falls back to `session/new` and seeds the prior transcript (text, tool
results, and tool-call names/arguments). Compaction resets use that seed; a
loaded host records the `historyRewriteAt` epoch it was opened at, so a later
compaction cannot reuse the stale native transcript.
A cancelled prompt drops the host instead of leaving it busy; the next user
message loads the saved session or seeds a fresh one, so it is not queued behind
the abandoned turn. Compaction methods are pinned to `soft`, because that seed
is text-only and cannot replay snapcompact's image archive. Soft compaction and
the seed emit `Compacting context`/`Restoring context` heartbeats with elapsed
time; the reset is quiet by nature, but it no longer looks like a dead process.
ACP `agent_message_chunk` images are converted to omp `ImageContent`
(`{type:"image", data, mimeType}`) and emitted as `image_end`; text-only chunks
would silently drop them. ACP images that carry only a URL (`data` and
`mimeType` empty) are not fetched; they emit a visible
`[ACP image not embedded: <uri>]` note so the omission is not silent.
Claude Code ACP reports its context window in `usage_update.size`; the Haiku row
now declares the reported 1M window. Do not lower it to 200k: that makes omp
compact at 170k with a 136k recovery band while the native ACP context is
already larger. Use `compaction.modelThresholds` for a smaller per-model trigger
instead of shrinking the declared window. Keep that ACP entry in the global
config: a project `.omp/config.yml` that sets `thresholdTokens: 200000` still
overrides the global threshold, so a project-local model entry would have to be
repeated in every worktree.

### Model Configuration

All chat traffic rides the **Ollama Cloud Console connection** first: the
OpenAI-compatible endpoint `https://opencode.ai/inference/custom/conn_...`,
declared as `console-ollama-cloud`, with **OpenCode Go**
(`https://opencode.ai/inference/go/openai/v1`) kept as the fallback provider.
The fallback is wired, not just documented: omp's `retry.fallbackChains` maps
`console-ollama-cloud/*` to `opencode/*` (same model id, another provider).
Both use `OPENCODE_API_KEY`; Console holds the Ollama credential and injects it
per request. Models are declared in `omp/.omp/agent/models.yml` and referenced
as `<provider>/<model-id>`; ids are flat on the wire.

| Role | Model | Purpose |
|------|-------|---------|
| default | `console-ollama-cloud/deepseek-v4.1-flash` | Primary agent |
| smol | `console-ollama-cloud/deepseek-v4.1-flash` | Quick/light tasks |
| tiny | `console-ollama-cloud/deepseek-v4.1-flash` | Smallest/cheapest jobs |
| plan | `console-ollama-cloud/deepseek-v4.1-flash` | Planning & architecture |
| commit | `console-ollama-cloud/deepseek-v4.1-flash` | Commit generation |
| slow | `console-ollama-cloud/deepseek-v4.1-flash` | Deep reasoning |
| task | `console-ollama-cloud/deepseek-v4.1-flash` | Subagent dispatch |
| advisor | `console-ollama-cloud/deepseek-v4.1-flash` | Advice / review |
| vision | `console-ollama-cloud/deepseek-v4.1-flash` | Image-capable fallback |
| judge | `openrouter/liquid/d1.3-ultra` | Typed decisions (eval judge, TTSR, find) |

**DeepSeek runs at max reasoning by default.** `defaultThinkingLevel: max` in
`omp/.omp/agent/config.yml`; every chat role in the table is a DeepSeek model,
so every agent turn requests the maximum thinking level the model supports.
`judge` is the exception: d1.3-ultra decides, it does not chat. It is a
Decisions-API model on OpenRouter (`/api/alpha/decisions`), which omp reaches
through the built-in `openrouter` provider and its `openrouter-decisions` wire;
`models.yml` declares the provider, and omp loads the model from OpenRouter's
`?output_modalities=decisions` catalog. The key is `OPENROUTER_API_KEY` — in
`~/.zshenv.local`, a `pass` entry, or a macOS Keychain item of that name. When
the OpenRouter call fails, `retry.fallbackChains.judge` retries on
`opencode/jev-1.14` over the `typesafe` wire.

**This table mirrors `modelRoles` in `omp/.omp/agent/config.yml` — that file is the
source of truth.** Update this table in the same commit as any `modelRoles`
change, or it drifts. `scripts/validate.sh` now fails if a role names a provider
that `models.yml` does not declare, which is what a stale provider name
would do.

Set `OPENCODE_API_KEY` either in `~/.zshenv.local`, as a `pass` entry named
`OPENCODE_API_KEY`, or — on macOS — as a Keychain item whose service is
`OPENCODE_API_KEY`. `zsh/.zsh-pass-env` and `zsh/.zsh-keychain-env` fill any
unset variable from those stores; precedence is `~/.zshenv.local`, then `pass`,
then the Keychain.

Pi is a playground harness: it carries no tracked model or MCP config, only the
RTK throughput extension. Claude Code keeps Anthropic's own API and login.

### Console BYOK

`console-ollama-cloud` in `omp/.omp/agent/models.yml` routes through an
OpenCode Console **provider connection** (`https://opencode.ai/inference/custom/conn_...`), not the Go
endpoint. Console stores the Ollama Cloud credential and adds it per request, so
the harnesses only send `OPENCODE_API_KEY`; no `OLLAMA_API_KEY` is needed. The
provider id is not `ollama-cloud` on purpose — omp ships a built-in provider by
that name, and a `models.yml` entry for it overrides the base URL for its whole
catalog, including models the connection has disabled.

The connection's enabled chat models are listed by hand because Console exposes
no catalog file; `clef:27b` is a decision model and is omitted. Every omp role
points at `console-ollama-cloud/deepseek-v4.1-flash`; `opencode-go` remains the
declared fallback. The gateway reports an *estimated* per-request price, so the `cost`
blocks are zero rather than a list price this repo cannot know.

A key added to `~/.zshenv.local` reaches only processes started afterwards.
A shell reads the file once at startup, so a terminal opened before the edit
keeps the old environment: launching omp from it — even as a new session —
resolves the `apiKey: OPENCODE_API_KEY` entry to the literal name, and the
gateway answers `401 Invalid credential` (a missing key would say
`A credential is required`). Run `exec zsh -l` in that terminal, or open a new
one, before starting omp. GUI launches read the compositor's environment, so
export the key there if they must see it too.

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

Configured in `omp/.omp/agent/mcp.json` (omp) and `claude/.claude/mcp.json.template` (Claude Code — merged into `~/.claude.json` by `claude/install.sh`). Pi is a playground with no tracked MCP config. The `jev` MCP server used to be registered by the `jev-router` Claude plugin; that plugin went with the jev CLI, so no Claude-side plugin is wired from this repo.

| Server | Harnesses | Command | Purpose |
|---|---|---|---|
| codebase-memory-mcp | omp, claude | `codebase-memory-mcp` (PATH; `mise use -g npm:codebase-memory-mcp`) | Code intelligence knowledge graph — search, trace, architecture, impact analysis |
| context7 | omp, claude | `npx -y @upstash/context7-mcp` | Library documentation lookup |
| firecrawl | omp, claude (both `enabled: false`) | `https://mcp.firecrawl.dev/v2/mcp` | Web scraping; off because it needs an account key |
| lightpanda | **none** — installed by `bootstrap.sh`, registered in no tracked config | `lightpanda mcp` (installed to `~/.local/bin`) | Native headless browser MCP — markdown, semantic tree, structured data, JS eval |
| genoffice | omp, claude | `/Applications/GenOffice.app/Contents/Resources/cli/genoffice mcp` | GenOffice documents — 32 tools to read/write docx, xlsx, pptx and pdf, render pages, merge templates |

**codebase-memory-mcp** is a high-performance code intelligence MCP server. It indexes codebases into a persistent knowledge graph for fast structural queries. It is a plain npm package, so `bootstrap.sh` installs it with `mise use -g npm:codebase-memory-mcp@latest` and every harness calls it by bare name off PATH — no absolute path, no `npx -y` wrapper. Hard-coding a path (the old `~/.local/bin/...` / `/Users/...` forms) was the bug: the binary lives wherever mise's node install puts it, so a pinned path silently became a spawn failure.

**Enabled by default, opt-in per machine.** `codebase-memory-mcp` and
`context7` are `enabled: true` because `bootstrap.sh` (or `npx`) guarantees the
command exists. `genoffice` is off everywhere — `enabled: false` in omp and the
Claude template — because the tracked command is a macOS app-bundle path. On any host
where `genoffice install-cli` ran, change the command to the `genoffice` on
`PATH` and flip it on; the tracked files keep the bundle path so no host's
install location leaks into a public repo. `pencil` is **not** configured
anywhere: it is a macOS-only app-bundle binary (`/Applications/Pen.app/...`), so
every non-macOS host paid a failed spawn per launch for a tool it could never
run.

**GSC is project-scoped, one server per Google account.** The Search Console
servers for the two portfolios live in each repo's `.mcp.json`, not in this
repo's user-level config: `gsc-work-of-ekajaya` in the Work of Ekajaya portfolio
repo and `gsc-profill` in the Profill monorepo. Each uses its own
`GSC_CONFIG_DIR` under `~/.config/mcp-gsc/<portfolio>/` (mode 600) and the
read-only `webmasters.readonly` scope; the credentials are listed in
[`LOCAL-CONFIG.md`](./LOCAL-CONFIG.md) and never enter git. omp reads project
MCP only from the current directory, so the tools appear in those two repos and
nowhere else. The work entry uses the Google account that holds
`sc-domain:workofekajaya.com`; the old `work-of-ekajaya` OAuth client was deleted
upstream, so both servers share the `profill-link` desktop client.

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

**Backend: OrcaRouter SystemOne, currently dormant.** OrcaRouter exposes Jev
1.14 as the model id `typesafe/jev-1.14` on
`POST https://api.orcarouter.ai/v1/systemone`. The tracked row keeps that
recipe but ships `enabled: false`, because every chat call now goes to the
OpenCode Go endpoint and that endpoint does not serve SystemOne; re-enable it
only with an OrcaRouter key and `JEV_PROVIDER=compatible`,
`JEV_API_BASE_URL` as listed there, `JEV_MCP_MODEL=typesafe/jev-1.14`, and
`JEV_API_KEY={env:ORCAROUTER_API_KEY}`.

**Every client sends `typesafe/jev-1.14`, the vendor id.** The old gateway hid
Jev behind a `judge` alias resolved inside the gateway; OrcaRouter requires the
real id, and a client that still sends `judge` gets a model-not-found error.

**A quota, not a schema error, is the common failure.** Verified 2026-12-03
against a key with no credits: the endpoint answers
`{"error":{"message":"You're out of credits","type":"insufficient_user_quota"}}`
for a well-formed `choice` question. So a `4xx` here can mean the request was
fine and the account is unfunded; check the body before changing the payload.

Jev was removed as a **smart-router `routerModel`** for every combo: the judge
ranked on vendor names with no price or latency input, and a below-threshold
answer writes no sticky entry — so it cost a round trip per turn to reproduce an
order that member sequencing already encodes. It remains an MCP/decision tool;
it is not in the request path.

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
| `judge` model alias | the gateway's own config (not in this repo) | ❌ gateway-side |

There is no tracked Jev MCP entry: omp carries its own Jev integration, and a
second entry would duplicate the same decision endpoint. `omp-jev` and `omp-jev-compaction` are no longer installed by this
repo — reproduce them by hand with `omp plugin install` if wanted.

## Claude Code

[Claude Code](https://code.claude.com) — Anthropic's terminal coding agent. CLI command: `claude`.

### Config Files Managed in This Repo

- `claude/.claude/settings.json` → merged into `~/.claude/settings.json` by `claude/install.sh`
- `claude/.claude/mcp.json.template` → merged into `~/.claude.json` by `claude/install.sh` (user-scope MCP servers)

`settings.json` also sets `permissions.defaultMode = bypassPermissions` and
allows `tools/agent-stack/agent-stack.sh` (with or without `bash`/`./`), so
Claude Code runs tools the way omp does: without a permission prompt. The
explicit allow rules survive a future switch back to a prompting mode.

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
does *not* ride the gateway: no `ANTHROPIC_BASE_URL`, no `apiKeyHelper`, no model
aliases. Auth comes from `~/.claude/.credentials.json` (the normal `claude`
login), and the model is whatever the user last picked in `/model`.

This was tried the other way and reverted — pointing `ANTHROPIC_BASE_URL` at
the self-hosted gateway with per-role aliases as the Sonnet/Opus/Haiku models
worked, but it silently replaced the user's own Claude
subscription with gateway spend and dropped the `unrecognized_model` notice
that `CLAUDE_CODE_MAX_CONTEXT_TOKENS` used to hide. Keep a gateway base URL out
of this file unless the user asks for it explicitly.

`settings.json` therefore carries only non-model keys: `enabledPlugins`,
`extraKnownMarketplaces`, `skipDangerousModePermissionPrompt`, `attribution`,
and `$schema`. `attribution` is blank for commits and PRs and disables the
session link, so Claude adds no byline or trailer to git output.
(`statusLine` went with the `jev-router` statusline hook.) `claude/install.sh`
**deletes** the retired model keys rather
than unioning them in, so a stale `env`/`apiKeyHelper` cannot survive a
template that no longer defines it (see the `RETIRED_ENV` list in that script).

**No Claude-side plugin is wired from this repo.** `jev-router` was one, and it
was removed with the jev CLI: its `PreToolUse` hook and `/jev` MCP server both
depended on a binary that had become a dangling symlink. Plugins installed by
the `claude` CLI live in `~/.claude/plugins` (machine-local, untracked).

**omp consumes Claude Code over ACP.** `omp/.omp/agent/extensions/acp/agents.json`
registers the `claude-code` provider; Claude keeps its own login and tool loop,
and omp only exchanges prompts with it. That bridge is the default path for
Claude inside this setup — do not add a second one to another harness.

## Pi Coding Agent

Pi is kept deliberately plain: a playground with **one tracked file**, the RTK
command-rewrite extension (`pi/.pi/agent/extensions/rtk.ts`). There is no
tracked `models.json` or `mcp.json`; provider choices and MCP servers are
whatever the host sets up locally. The throughput plugin is separate and
machine-local: `npm:omp-throughput`, listed under `packages` in
`~/.pi/agent/settings.json`. It is app-managed state, not dotfiles, and stays.

`--no-folding` is still required, not cosmetic: `~/.pi/agent` also holds
`auth.json`, `sessions/` and `npm/`, so a plain `stow pi` on a host without an
existing `~/.pi/agent` folds the directory into one symlink and Pi writes that
state into this repo. `pi` is in `STOW_NO_FOLDING`.

## DeepSeek Harness (dsh)

DeepSeek's agent, `dsh`. The package is tracked here but **not stowed**: dsh
rewrites `~/.dsh/profiles/<name>/cordis.patch.yml` with an atomic rename, which
replaces a symlink instead of writing through it, so `dsh/install.sh` copies the
config and optionally installs the desktop app.

This machine is **web-only**: `bootstrap.sh` calls `dsh/install.sh --web-only`,
so the Tauri app is not installed and only the web profile is deployed. The
desktop install remains available with `./dsh/install.sh` or
`./dsh/install.sh --update`.

DeepSeek ships a desktop app for macOS (Apple Silicon) and Windows only, so the
desktop app is per platform:

- **Linux**: the community Tauri build
  (`dsh-tauri/deepseek-harness-desktop`), pinned AppImage `0.35.3`,
  sha256-verified by the script. It lands in
  `~/.local/opt/deepseek-harness-desktop/`; the script writes the launcher
  `~/.local/bin/deepseek-harness-desktop` (sources `~/.config/dsh/env`) and the
  desktop entry. Third-party code with agent access.
- **macOS**: the official `.dmg` from
  <https://www.deepseek.com/en/download/>, copied into `/Applications`. No Intel
  or Linux desktop build exists.

Tracked config, copied by the script:

- `dsh/.dsh/profiles/desktop/cordis.patch.yml` → `~/.dsh/profiles/desktop/`
  (the desktop apps boot the `desktop` profile)
- `dsh/.dsh/profiles/web/cordis.patch.yml` → `~/.dsh/profiles/web/` (`dsh web`)
- `dsh/.config/dsh/env.example` → `~/.config/dsh/env.example` (the live
  `~/.config/dsh/env` is machine-local, mode 600, never tracked)

Both profiles use the same connection every harness here uses:
Console/Ollama Cloud through `llm-pi-ai`, `deepseek-v4.1-flash` (displayed as
`DeepSeek V4.1 Flash 1214`) at `max` reasoning, keyed by `OPENCODE_API_KEY`.
The live env file supplies that key to desktop launches on Linux; the zsh pass
loader supplies it in a terminal.

```sh
./dsh/install.sh --check     # what would change
./dsh/install.sh --web-only  # web config + daemon only; no desktop app
./dsh/install.sh             # install app if missing, deploy config if absent
./dsh/install.sh --update    # re-download app, replace config (backs up first)
```

If the optional Linux app is installed, keep XWayland enabled (`force_xwayland`)
and its CLI PATH integration off (`cli_link_enabled`): XWayland is the app's
documented Linux rendering remedy (the onboarding page overlapped without it),
and its PATH blocks would dirty the stowed `~/.zshrc`. See `dsh/README.md`.

The package also tracks a browser daemon: `dsh/systemd/dsh-web.service` runs
the mise-pinned CLI (`npm:@deepseek-ai/dsh@0.3.0-rc.4`, installed by
`setup_mise`) on 3080 with profile `web`; `install.sh` deploys it but does not
enable it, and `dsh/bin/dsh-web-url` prints the per-boot token URL (needed once
per browser until the 30-day cookie expires). The daemon serves the same web UI
the optional desktop app embeds; the app keeps its own core and falls back to a
higher port when the daemon owns 3080. Both use `~/.dsh`, so run one at a time.

A companion timer, `dsh/systemd/ai-session-archive.{service,timer}`, snapshots
local assistant sessions daily at 16:00 into `~/.local/share/ai-session-archive/`
via `dsh/bin/ai-session-archive`. Each run keeps only conversations started that
day, appends unseen ones to the day's archive, and rebuilds the combined corpus
from the per-source files; the newest 30 days are kept. It writes one portable
transcript note per harness to Notion (AI Distill) through
`dsh/bin/ai-session-notion.py`; each note carries one harness's conversations in
full as code blocks and never the local corpus path. The first batch is the
`Initial notes — YYYY-MM-DD` index; later batches are new notes, never updates.
`install.sh` deploys it but does not enable it.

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

## Lazy Senior Dev Mode

The ponytail add-on used to inject these rules into harness sessions; it was
removed from the harness on 2026-12-14. They stay here as this repo's coding
stance, including the `ponytail:` comment convention.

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
# Set the OpenCode Go key (all AI model traffic)
export OPENCODE_API_KEY="your-key"   # add to ~/.zshenv.local
```

Or skip the plaintext file entirely: `zsh/.zsh-pass-env` fills every variable
the local file did not set from `pass`, so a
`pass insert <group>/OPENCODE_API_KEY` is enough.

On macOS the Keychain works the same way: list the variable names in
`DOTFILES_KEYCHAIN_KEYS` (in `~/.zshenv.local`) and add one item per name:

```bash
security add-generic-password -U -a "$USER" -s OPENCODE_API_KEY -w
export DOTFILES_KEYCHAIN_KEYS=(OPENCODE_API_KEY)   # ~/.zshenv.local
```

`zsh/.zsh-keychain-env` reads them only where the local file and `pass` left a
variable empty. Both stores are interactive-shell-only by default
(`DOTFILES_PASS_ENV` / `DOTFILES_KEYCHAIN_ENV` override) so agent-spawned
`zsh -c` shells stay free.

The full guide — precedence, store naming rules, moving a key off the plaintext
file, verification and troubleshooting — is [`docs/secrets.md`](./docs/secrets.md).

The gateway's own config is not tracked here; see *Local config*.

Or run `bootstrap.sh` which handles all of the above automatically.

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

### Notes

- Claude Code gets the same upstream skills through the
  `mattpocock-skills@mattpocock` plugin (`~/.claude/plugins/cache/`), pinned by
  `gitCommitSha` in `~/.claude/plugins/installed_plugins.json`. Installing both
  the plugin and the vendored copies leaves every skill duplicated — prefer one.
- `~/skills` also holds symlinks into Omarchy's package-owned skills
  (`/usr/share/omarchy/default/agents/skills/…`); those are not content, so do
  not expect them to carry a license file of their own.

## Agent skills

### Issue tracker

Issues live in GitHub Issues. See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical roles map 1:1 to labels. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout: `GLOSSARY.md` and `docs/adr/`. See `docs/agents/domain.md`.

