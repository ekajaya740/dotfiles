# Changelog

Releases of these dotfiles are cut from this file: the top `## [x.y.z]` section
below is what the next release announces. Pushing a new version heading to
`main` makes CI tag `vX.Y.Z` and publish a GitHub release from that section's
notes — see [AGENTS.md](./AGENTS.md#releases).

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.23.0] - 2026-12-31

### Changed

- **The 1214 chat model falls back to the rolling V4.1 Flash alias.**
  `omp/.omp/agent/models.yml` also declares `deepseek/deepseek-v4.1-flash`
  (same 1M window and $0.15/$0.60/$0.003 per-million prices as the pinned
  1214 snapshot), and `retry.fallbackChains` maps
  `orcarouter/deepseek/deepseek-v4.1-flash-1214` onto it. The key is a model
  selector, so the judge stays outside the chain. `scripts/validate.sh` pins
  the fallback and the OMP section of `AGENTS.md` documents it.

## [1.22.1] - 2026-12-30

### Fixed

- **The advisor runs on DeepSeek again.** OrcaRouter answers
  `404 model_not_found` for `google/gemini-4-neon`, so `modelRoles.advisor`
  points at `deepseek/deepseek-v4.1-flash-1214` and the Neon entry is removed.
  Every chat role now shares that one id, pinned by `scripts/validate.sh`.

## [1.22.0] - 2026-12-30

### Changed

- **OrcaRouter is the only chat provider.** `omp/.omp/agent/models.yml`
  declares `orcarouter` (`https://api.orcarouter.ai/v1`,
  `ORCAROUTER_API_KEY`) and nothing else for chat: `console-ollama-cloud`, the
  `opencode` provider and `retry.fallbackChains` are gone. The upstream provider
  key is attached to the OrcaRouter workspace at `/console/byok`, so the harness
  holds only the OrcaRouter personal key. Every chat role rides
  `deepseek/deepseek-v4.1-flash-1214`, whose window (1,048,576) and prices
  ($0.15/$0.60/$0.003 per million) are the public catalog's.
- **The advisor rides Gemini 4 Neon.** `orcarouter/google/gemini-4-neon`
  ($3/$15/$0.15 per million, 1M window) is declared and
  `modelRoles.advisor` points at it. Neon is not in OrcaRouter's public
  catalog, so it resolves only when a BYOK connection imports it; omp declares
  it because a custom provider has no catalog to fetch.
- **The judge rides OpenRouter alone.** `modelRoles.judge` is
  `openrouter/liquid/d1.3-ultra`; the `opencode/jev-1.14` fallback and its
  `typesafe` model entry are gone, and OrcaRouter carries no
  `liquid/d1.3-ultra`, so a decision call that fails must not be answered by a
  chat model.
- **Docs, validation and the install hint follow.** `scripts/validate.sh` pins
  every chat role to one DeepSeek id, the OMP section of `AGENTS.md`
  documents the OrcaRouter BYOK flow, `README.md` and `LOCAL-CONFIG.md` name
  the gateway, and the bootstrap next-steps message asks for
  `ORCAROUTER_API_KEY`.

## [1.21.0] - 2026-12-29

### Added

- **Installer UI on DABT.** The UI is the default: a bare `./bootstrap.sh`
  opens a TUI on a terminal with Bash 5 and offers to install
  [DABT](https://github.com/DinosaursAreCute/DinosAmazingBashTui) once if it is
  missing. It shows package and extra checkboxes, the resolved plan, then the
  install running in a PTY pane with Cancel and Save Output. It offers to
  install Bash 5 or DABT when missing; `--no-ui` is the only UI flag and asks
  for the line flow. `--plan`, `--stow-only`, `--skip-deps`, `--no-input` and
  `--yes` stay line-only. The UI only selects — it runs the normal
  `bootstrap.sh --no-input --no-ui` — so installs still have one
  implementation. On Debian and Arch it primes `sudo -v` in the pane first,
  because the engine's `require_sudo` refuses a non-cached credential.
- **Neovim install checks.** With `nvim` selected, `bootstrap.sh` now runs a
  headless `:Lazy! install` — the pins in `lazy-lock.json`, never an update, and
  skipped under `--skip-deps` — reports the pinned plugin count, and audits
  Mason's `ensure_installed` list against the packages on disk, naming each
  missing LSP/DAP/linter and the `:MasonInstall` command. The list is read with
  `nvim -u NONE`, so the audit loads no plugin and downloads nothing. The list is
  inert under `mason.nvim` itself; the audit reports that gap.
- **The `claude` extra verifies the omp ACP bridge.** After deploying Claude it
  checks that the live `agents.json` carries the `claude-code` provider and that
  `npx` can launch the adapter, instead of assuming the omp side is wired.
- **One dependency manifest: `scripts/deps.sh`.** Every OS package and mise
  toolchain entry is a row with a category (`required`, `ui`, `system`, `mise`),
  a trigger naming the packages that need it, and the package name for
  Homebrew, apt and pacman. `selection_system_deps` and the mise list are gone from
  `bootstrap.sh`, and `scripts/validate.sh` fails when a row has an unknown
  category, a trigger that names no package, or a missing platform. Package
  descriptions for the UI live in `scripts/packages.sh`. Optional packages
  (`pi-roam`) start unchecked, matching the line default.

### Removed

- **`pi-roam` left the dotfiles.** Its config, pinned-Node installer, package
  entry and `--only pi-roam` selection are gone; Pi Roam lives outside this
  repo now. `OPTIONAL_PACKAGES` went with it, since nothing else was optional.
- **Confusing bootstrap flags.** The UI is the default picker, so `--ui` is
  gone (drop it; `--no-ui` asks for the line flow). The `--harness`/`--editor`/
  `--shell` shortcuts and `--all` are gone too: the UI has group toggles, and
  `--only` accepts the same group names. `--sync-only` is only `--stow-only`,
  `--dry-run` is only `--plan`, and `-f`/`--force` (an `--adopt` alias that read
  like "force installs") is only `--adopt`. `sync-dotfiles.sh` drops the same
  spellings: `--only harness` replaces the group shortcuts, and `--all` is
  gone. Each removed spelling fails with a one-line pointer instead of being
  ignored.

### Fixed

- **The UI's output pane follows the install.** `tui.exec` appends to the pane
  but leaves the scroll offset at the top, so a run showed the first screen and
  never appeared to progress. The run page now pins the pane to the newest
  lines while the engine works (and for a few seconds after it exits, since the
  framework resets the offset on completion).
- **`--stow-only` installs `stow` when it is missing.** The stow phase used to
  abort on a host without GNU Stow even though nothing else was skipped.

## [1.20.0] - 2026-12-29

### Changed

- **Bootstrap runs named phases.** `main` is `repo → install → stow → machine →
  verify`, each announced by a `phase` line; the ad-hoc `4a/4b/4c`, `8`, `9`
  numbering is gone.
- **Optional installs are consent-gated extras.** OpenDesign, codebase-memory,
  Arduino, the zsh stack (Oh My Zsh, login shell, p10k), Lightpanda, and Claude
  deploy no longer run implicitly. Bootstrap asks once per applicable extra
  (default no), `--with`/`--without` decide silently, `--yes` accepts all,
  `--no-input` leaves them off, and `--plan` prints the outcome without
  changing anything. Definitions live in `scripts/extras.sh`.
- **Claude gets RTK with its deploy.** The `claude` extra runs
  `claude/install.sh` and then `rtk init claude`; an unselected Claude install
  is never touched. RTK itself stays core: it installs and refreshes for every
  selected harness.
- **`--sync-only` is now `--stow-only`.** The old flag still works with a
  warning. `--stow-only` restows and stops; `--skip-deps` skips installs but
  keeps the post-stow checks.
- **One stow implementation.** `scripts/stow.sh` owns unstow/stow for both
  bootstrap and `sync-dotfiles.sh`; sync no longer deploys Claude as a side
  effect of a pull.

## [1.19.0] - 2026-12-29

### Added

- **Pi Roam as an optional package (`--only pi-roam`).** Stows
  `~/.config/pi/server/default/models.json` with the same provider omp uses
  (`console-ollama-cloud`, `$OPENCODE_API_KEY`), installs
  `@earendil-works/pi-roam` with a pinned Node 26.15.1 from mise, and writes
  `~/.local/bin/pi-roam` as a wrapper. Pi Roam is Node-only (it rejects Bun and
  any Node below 26.15.1), so the wrapper names the Node binary instead of
  relying on PATH. Never part of `--all`.

## [1.18.1] - 2026-12-24

### Fixed

- **`--only` now installs only the selected packages' dependencies.** System
  tools (`zsh` → zsh/fzf/fd, `nvim` → ripgrep/shellcheck/jq, `vim` →
  ripgrep/fzf/jq, `tmux` → tmux) and mise tools (`omp` → node+bun, `pi` →
  node+pi, `nvim` → node+go+make+neovim, `vim` → node+go+vim) follow the
  selection; `zsh` still installs the mise binary because `.zshrc` activates it.
  OpenDesign wrappers and `codebase-memory-mcp` run only for `omp`; RTK install
  and harness refresh only for selected `omp`/`pi`; Oh My Zsh, powerlevel10k,
  and Arduino only for `zsh`/`nvim`. Claude Code deployment and Lightpanda are
  full-install steps; `sync-dotfiles.sh` applies the same selection to the
  Claude merge and RTK refresh. `--only omp` on Ubuntu no longer pulls tmux,
  zsh, fzf, ripgrep, or the unavailable `lazygit`.
- **Deleted `lazygit` from bootstrap and fixed Debian package installs.** The
  Debian package list no longer stops at a blank continuation line, so `fzf` is
  actually installed by apt, and package probes use the installed binary names
  (`rg`, `fdfind`) so they do not reinstall every run.
- **Dead `~/.fzf.zsh` generator removed.** zsh key bindings and completion come
  from oh-my-zsh's fzf plugin, which also supports pre-0.48 fzf such as Ubuntu
  apt's. `setup_fzf` was never sourced and wrote an empty file there.
- **`lazygit` is no longer a bootstrap requirement.** Nothing in the tracked
  configs uses it and Ubuntu has no apt package for it.

## [1.18.0] - 2026-12-23

### Removed

- **DeepSeek Harness (dsh).** `dsh/`, its bootstrap mise pin and installer hook,
  web/archive systemd units, tracked profile seeds, and documentation are gone.
  The machine install is removed too: no `dsh` command, mise version, service,
  token URL, `~/.dsh`, `~/.config/dsh*`, or launcher remains.
- **GenOffice from every coding agent.** The omp and Claude MCP entries,
  Claude template, GenOffice manual, README setup, and remaining documentation
  references are removed. The live Claude user-scope MCP entry is removed; omp
  picks the changed tracked `mcp.json` up on restart.
- **dsh session archive tooling.** `ai-session-archive.{service,timer}` and its
  installed scripts are gone. Previously archived snapshots under
  `~/.local/share/ai-session-archive/` are left untouched.

## [1.17.9] - 2026-12-22

### Fixed

- **Separate autonomous ACP background messages.** Background text chunks
  carry `messageId`; a change between IDs now inserts a paragraph break, so
  two Claude follow-up messages no longer run together in one custom message.

## [1.17.8] - 2026-12-22

### Fixed

- **ACP background work stays visible in omp.** Claude's background Bash and
  Monitor notifications arrive after the ACP prompt returns. The bridge now
  keeps a background sink and forwards the follow-up text and tool status as a
  display-only `acp-background` custom message instead of dropping it.
- **Cleaner ACP tool status.** Streamed tool titles are debounced, Bash
  descriptions are preferred, and status-less updates no longer flap between
  `pending`, `running`, and `completed`. Internal `ToolSearch` calls are hidden.
  Completing a background Bash or Monitor no longer reads as the work ending:
  it reports `Background command started · … · ID …` or
  `Monitor armed · task … · expires in …` instead.

## [1.17.7] - 2026-12-22

### Changed

- **ACP progress heartbeats every 5 seconds.** The default tool heartbeat and
  no-tool `waiting for response` interval dropped from 30 seconds to 5 seconds,
  so a foreground command or silent model wait visibly ticks instead of looking
  frozen. `ACP_TOOL_HEARTBEAT_MS` still overrides the interval.

## [1.17.6] - 2026-12-22

### Fixed

- **Global ACP compaction threshold.** Move
  `compaction.modelThresholds: {"claude-code/haiku": "f400000"}` to the global
  config so every MIPS worktree uses it even when its project config overrides
  `thresholdTokens` to 200k. Remove the per-worktree uncommitted config change.

## [1.17.5] - 2026-12-22

### Fixed

- **Correct Claude Haiku ACP context window.** The adapter reports
  `usage_update.size: 1000000`; the bridge declared 200k, so omp compacted at
  170k and its 136k recovery band sat below the native ACP context. Haiku now
  declares 1M. MIPS keeps its 200k default for other models and uses
  `compaction.modelThresholds: {"claude-code/haiku": "f400000"}`.
- **Reset loaded ACP sessions at a new compaction epoch.** A loaded host now
  records the history boundary it was opened at. A later `historyRewriteAt`
  resets and seeds instead of reusing the pre-compaction native context.

## [1.17.4] - 2026-12-22

### Fixed

- **ACP image chunks reach omp.** Convert ACP `agent_message_chunk` images to
  omp `ImageContent` and emit them as `image_end` events, preserving the base64
  payload and MIME type. URL-only images, which carry no base64 payload, emit a
  visible `[ACP image not embedded: …]` note instead of disappearing.

## [1.17.3] - 2026-12-22

### Fixed

- **ACP compaction no longer looks stopped.** Soft compaction and the
  post-compaction context seed now emit `Compacting context` and
  `Restoring context` heartbeats with elapsed time, so the quiet reset does not
  look like a dead process.

## [1.17.2] - 2026-12-22

### Documentation

- **Neovim configuration refresh.** Record the treesitter, LSP, keymap, and
  formatting setup shipped in `0dbc459` during 1.17.1.

## [1.17.1] - 2026-12-22

### Fixed

- **ACP long tools stay alive and visible.** ACP reports a tool when it starts
  and when it finishes, with no heartbeat in between. The prompt watchdog is now
  paused while a tool is `pending`/`in_progress`, so a long build is not killed,
  and a status line with elapsed time is emitted every 30 seconds
  (`ACP_TOOL_HEARTBEAT_MS`) so the UI does not look idle. When no tool is active
  and the model has not emitted an update, the line says `waiting for response`
  with the elapsed wait.
- **Resumed ACP sessions keep their native context.** The bridge persists each
  ACP session id and calls `session/load` on resume, so Claude replays its own
  history instead of receiving a serialized copy. A missing session falls back
  to a seeded transcript with tool calls and results. A cancelled prompt drops
  its host, so the next message is not queued behind the abandoned turn.
- **omp owns ACP compaction.** The Claude adapter runs with
  `DISABLE_AUTO_COMPACT=1`, and the compaction methods are pinned to `soft` so
  the text-only restore seed cannot lose a snapcompact image archive.

## [1.17.0] - 2026-12-22

### Changed

- **dsh is web-only by default.** `bootstrap.sh` now runs
   `dsh/install.sh --web-only`, so a fresh machine gets the web profile,
   daemon, and session archive without the optional Tauri desktop app. Run
   `dsh/install.sh` without `--web-only` to install the desktop app.
- **Claude Code runs without permission prompts.** Its managed settings set
  `permissions.defaultMode = bypassPermissions`, matching omp's ungated tool
  loop, and explicitly allow `tools/agent-stack/agent-stack.sh` so the rule
  survives a return to a prompting mode.

### Fixed

- **Title generation no longer spends a Claude Haiku turn.** omp's default
  title generator forks the session model, so a Claude session tried
  `claude-code/haiku`, usually returned an invalid title, and fell through to
  DeepSeek. `title.generator: tiny` keeps titles on the DeepSeek tiny role.
- **ACP sessions start in bypass mode.** After `session/new`, the bridge sends
  `session/set_mode` with `bypassPermissions`, so Claude's `auto` classifier
  cannot deny a destructive tool before the adapter asks the bridge. Adapters
  without session modes keep their default.
- **ACP work no longer looks idle.** `tool_call` and `tool_call_update`
  notifications are forwarded as thinking snippets, and a prompt now fails after
  15 minutes without a stream update (`ACP_PROMPT_IDLE_MS`), closing the host so
  the turn fails clearly instead of showing an indefinite wait.

## [1.16.0] - 2026-12-22

### Fixed

- **ACP context survives omp compaction.** The ACP bridge now reads the
  adapter's `usage_update` as live context occupancy instead of the prompt
  response's turn-aggregate usage, and when omp rewrites history it restarts
  the ACP session and seeds the compacted transcript before the live prompt.
  Summarization calls run in an ephemeral ACP session, so they no longer
  pollute the live conversation; ACP stop reasons and aborts are mapped back
  to omp.

## [1.15.0] - 2026-12-11

### Added

- **omp's judge role is Jev 1.14 on OpenCode Go.** `modelRoles.judge` now
  points at `opencode/jev-1.14`; the model is declared in `models.yml` with the
  `typesafe` judgment API and a `/go/systemone` base URL, so the wire posts
  `/inference/go/systemone/v1/systemone`. It replaces the implicit tiny/smol
  fallback that made judge calls use a chat model.
- **DeepSeek Harness is tracked again, as a deployed package.** `dsh/` ships
  the profile config for the `desktop` profile (the Tauri and official desktop
  apps) and the `web` profile (`dsh web`), plus `dsh/install.sh`, which installs
  the desktop app per platform: the community Tauri AppImage on Linux (pinned
  `0.35.3`, sha256-verified, launcher that sources `~/.config/dsh/env`) and the
  official Apple Silicon `.dmg` on macOS. Config is copied, never symlinked:
  dsh writes `cordis.patch.yml` with an atomic rename, which would sever a stow
  link.
- **The browser daemon is tracked too.** `dsh/systemd/dsh-web.service` runs the
  mise-pinned CLI (`npm:@deepseek-ai/dsh@0.2.2-rc.5`) on 3080 with the `web`
  profile; `install.sh` deploys it but does not enable it, and
  `dsh/bin/dsh-web-url` prints the per-boot token URL. The unit and the desktop
  app share `~/.dsh`, so run one at a time.

### Changed

- **dsh rides the Console/Ollama Cloud connection like every other harness.**
  Both profiles declare `console-ollama-cloud` through `llm-pi-ai`
  (`deepseek-v4.1-flash`, `max` reasoning, `OPENCODE_API_KEY`) instead of the
  retired OrcaRouter route; the shared endpoint comes from
  `omp/.omp/agent/models.yml`.

## [1.14.0] - 2026-12-10

### Changed

- **Every harness rides the Ollama Cloud Console connection first; the
  OrcaRouter and 9router configs are gone.** omp's `modelRoles` and
  `models.yml` providers, OpenCode's `model`/`small_model` and its `provider`
  block, the per-agent models in `oh-my-openagent.json`, the rate-limit fallback
  and Pi's model declarations all use the Console connection
  `https://opencode.ai/inference/custom/conn_...`, keyed from
  `OPENCODE_API_KEY`; Console stores the Ollama credential. OpenCode Go
  (`https://opencode.ai/inference/go/openai/v1`) is the wired fallback: omp's
  `retry.fallbackChains` maps `console-ollama-cloud/*` to `opencode/*`, and
  OpenCode's rate-limit plugin uses `opencode-go/deepseek-v4.1-flash`.
- **All omp roles point at `console-ollama-cloud/deepseek-v4.1-flash`.** The
  workspace returns `403 Model access is disabled` for GLM 5.3 Flash and Kimi
  K3, so every `modelRoles` slot (including the vision fallback) and OpenCode's
  `model`/`small_model` use the one model the connection serves and the account
  can call. `scripts/validate.sh` pins every role, not just `smol`/`tiny`, to it.
- **The 9router/OrcaRouter model catalogs are removed** from `models.yml`,
  `opencode.json` and `pi/.pi/agent/models.json`; ids are the provider's flat
  names, and windows, prices and modalities follow the provider metadata OpenCode
  ships.
- **The Jev MCP row is disabled.** It speaks OrcaRouter's SystemOne endpoint,
  which the OpenCode Go endpoint does not serve; the row and its recipe stay
  tracked (off) for anyone who re-enables a SystemOne backend.
- **No second model path remains.** `opencode-openai-codex-auth` is dropped from
  OpenCode's plugin list (it routed OpenAI calls on OAuth, around the endpoint),
  and `pi/.pi/agent/models.json` declares only `opencode-go` — its `ollama` and
  `jatevo` providers are removed.

### Added

- **Secrets can come from `pass`.** `zsh/.zsh-pass-env` (sourced after
  `~/.zshenv.local`) exports any `pass` entry whose filename is an uppercase
  shell identifier, but only when the variable is unset or empty and only in
  interactive shells by default (`DOTFILES_PASS_ENV` overrides). `gpg` is
  called with `--batch --pinentry-mode error` so a locked keyring fails in
  milliseconds instead of blocking every shell.
- **Secrets can also come from the macOS Keychain.** `zsh/.zsh-keychain-env`
  (sourced after `pass`) exports one Keychain generic-password item per name in
  `DOTFILES_KEYCHAIN_KEYS`, skipping any variable the local file or `pass`
  already set. Keychains cannot be enumerated without per-item access prompts,
  so the names are listed rather than discovered. macOS only; interactive-only
  by default (`DOTFILES_KEYCHAIN_ENV` overrides). The full guide, including
  moving a key off the plaintext file, is `docs/secrets.md`.
- **Console BYOK reaches omp and pi.** A provider connection for Ollama Cloud,
  served by the OpenCode Console at
  `https://opencode.ai/inference/custom/conn_...`, is declared as
  `console-ollama-cloud` in `omp/.omp/agent/models.yml` and
  `pi/.pi/agent/models.json` with its nine enabled chat models. The gateway
  holds the provider key, so both harnesses authenticate with
  `OPENCODE_API_KEY` alone; model defaults stay on `opencode-go`. The name
  avoids omp's built-in `ollama-cloud` provider, whose catalog a `models.yml`
  override would otherwise redirect wholesale. The connection's decision model
  is omitted, and cost blocks are zero because Console prices are estimates.
- **A per-host local-config pointer.** `local-config.example.md` is the tracked
  template; a host copies it to `~/local-config.md` and links it in as
  `local-config.local` (gitignored). `scripts/validate.sh` rejects a pointer
  that resolves inside the repo, dangles, or is a regular file.

### Fixed

- **The harness invariant walks every provider and no longer pins a 9router
  window.** It asserts a positive `contextWindow`, a complete four-key `cost`
  block, and — in `opencode.json` — `input + output <= context`. A new check
  fails if any `modelRoles` entry names a provider `models.yml` does not
  declare.

## [1.13.1] - 2026-12-09

### Changed

- **The 1.13.0 removal note pointed at a deleted path.** It named
  `~/.dsh-removal-backup/20261204-001203` as the pre-removal copy; that
  directory is gone. The copy was never load-bearing — the tree is in this
  repo's own history, so `git archive 8a598b3^ dsh | tar -x -C <dir>` restores
  it. The 1.13.0 section stays as published.

## [1.13.0] - 2026-12-04

### Removed

- **The `dsh` package.** DeepSeek Harness is gone from this repo: `dsh/` is
  deleted, `dsh` leaves `ALL_PACKAGES`/`STOW_NO_FOLDING`, `bootstrap.sh` no
  longer pins `@deepseek-ai/dsh` or runs its installers, and `DSH_TELEMETRY_DISABLED`
  leaves `zsh/.zshenv`. The `cordis.patch.yml` shape check, the telemetry
  opt-out assertions and the `stow dsh` profile assertion leave `validate.sh`
  with it, so the YAML section is back to a plain `safe_load` with no `!!js`
  loader.
- **The local install too.** All three mise versions are uninstalled (`dsh` is
  off `PATH`, its shim and the pin in `~/.config/mise/config.toml` gone), and
  `~/.dsh`, `~/.dsh-superagent-personal` and `~/.config/dsh` are deleted. A
  pre-removal copy of the repo tree and both harness homes is at
  `~/.dsh-removal-backup/20261204-001203`.

### Fixed

- **`validate.sh` printed two `command not found` lines on every run.** The
  comment above the opencode limit check used backticks around `limit.input`
  and `limit.context` inside a double-quoted `python3 -c "…"` string, so bash
  ran them as command substitution before Python saw them. Comment-only, so the
  check itself was never wrong.

## [1.12.13] - 2026-12-03

### Fixed

- **The invariant docs described the old, narrower check.** `AGENTS.md` listed
  the harness invariants without the per-provider window/cost rule and without
  the OpenCode `limit.input + limit.output <= limit.context` arithmetic, and
  claimed the cost/window rule was "for 9router" only. Both now match
  `scripts/validate.sh`. The 1.12.12 note also said six over-budget model
  entries; it was five (`grok-4.6` and `deepseek-v4-pro` on orcarouter, plus
  `glm-5.3-flash`, `qwen-3.8-flash`, `kimi-k3`) - Sonnet, Opus, GPT-5.6 and
  Gemini only had their inputs widened, never overflowed.

## [1.12.12] - 2026-12-03

### Fixed

- **OpenCode model budgets were impossible splits.** `limit.input + limit.output`
  exceeded `limit.context` on five entries: orcarouter's `grok-4.6` (input
  400000 + output 500000 against a 500000 context) and `deepseek-v4-pro`
  (800000 + 384000 against 1000000), plus the pre-existing
  `9router/ollama-cloud/glm-5.3-flash`, `shiteru/qwen-3.8-flash` and
  `shiteru/kimi-k3`. OpenCode derives the usable prompt budget from
  `limit.input`, so each over-admitted. Every input is now `context - output`,
  and `grok-4.6`'s published output-equals-context split is halved first.
- **`scripts/validate.sh` now covers every provider, not just 9router.** The
  window/cost invariant walked `providers.9router.models` only, so the newer
  `orcarouter` and `shiteru` blocks could ship an entry with no `cost` (priced at
  $0) or no window (compacts on a fiction) and CI stayed green. Cost is now
  checked for all four keys, and the same run asserts the OpenCode limit
  arithmetic that was wrong above.

### Changed

- **The dsh pin matches the host.** `bootstrap.sh` defaulted `DSH_VERSION` to
  `0.2.0-rc.2` and `AGENTS.md` documented `0.2.2-rc.1` while the machine runs
  `0.2.3-alpha.2`. Both now say `0.2.3-alpha.2`; the row-id list and the two
  telemetry opt-outs were re-verified against that bundle and are unchanged.

## [1.12.11] - 2026-12-03

### Fixed

- **Pi sent the key's *name* as the key.** `models.json`'s `apiKey` field is a
  value, not an env-var name: bare `"ORCAROUTER_API_KEY"` ships the literal
  `Authorization: Bearer ORCAROUTER_API_KEY` and gets a 401. Pi interpolates
  `$NAME`/`${NAME}` (its own `docs/models.md`), so both OrcaRouter and the
  pre-existing Jatevo entry now use `$NAME`. omp's `apiKey:` and dsh's
  `apiKeyEnv:` are unaffected - those fields take the env-var name by design.

## [1.12.10] - 2026-12-03

### Added

- **OrcaRouter in omp, OpenCode and Pi (not Claude Code).** The
  OpenAI-compatible gateway at `https://api.orcarouter.ai/v1` is now a declared
  provider in all three harnesses, keyed from `ORCAROUTER_API_KEY`, with six
  representative models (Claude Sonnet/Opus 5, GPT-5.6 Sol, Gemini 3.1 Pro,
  DeepSeek V4 Pro, Grok 4.6). It is a route, not a default: omp's `modelRoles`,
  OpenCode's `model`/`small_model` and dsh's `agent-default-model` all still
  select 9router combos, so nothing changes until a model is named explicitly.
  Every entry carries a real `cost` block and a positive `contextWindow`, which
  is what keeps omp from compacting on a fictional ceiling.
- **`pi/.pi/agent/models.json` is tracked now.** Pi reads that file and keeps
  its own UI state in `models-store.json` beside it, so the symlink is safe -
  the previous `mcp.json`-only rule was an assumption, not a constraint.
- **OrcaRouter in dsh's home patch.** One `llm-pi-ai` row registers the route
  for every profile under `~/.dsh`; `llm-pi-ai` was mounted dormant (zero
  routes) until a `providers` map supplied one.

### Fixed

- **`pi` aborted on every invocation.** `settings.json` still listed
  `extensions/pi-notify-pp`, which this repo deleted upstream, so the CLI died
  with `Cannot find module .../extensions/pi-notify-pp`. The dead entry is gone
  from the machine-local settings file.

## [1.12.9] - 2026-12-03

### Changed

- **The no-probe rule now forbids the sweep it was meant to stop.** 1.12.8
  allowed "one small request" per check, which reads as a licence to bracket a
  limit with a series of payloads — and that is what happened while sizing the
  400k window, a dozen large calls to learn numbers the gateway's own metadata
  already exposed. `AGENTS.md` now says: read the value first (`/v1/models`,
  `omp models`, provider docs), and if a live call is genuinely unavoidable it
  is exactly one, at the size that must work — no sweep, no bisect, no call per
  candidate model — with the cost stated before anything larger.

## [1.12.8] - 2026-12-03

### Changed

- **omp gets a 400k window on the three combos its roles ride.** `coder`,
  `smol` and `advisor` were declared at `contextWindow: 200000`, which is the
  number the 9router gateway advertises for those ids — but the backends behind
  them keep serving requests past 380k, and omp clamps sessions to the declared
  window, so that headroom was being spent on compaction instead of context. The
  three entries now carry `contextWindow: 400000` plus
  `contextWindowAuthoritative: true`, which tells the catalog resolver to keep
  the configured value instead of re-deriving it from gateway metadata. The
  remaining 9router entries keep their advertised windows, and `validate.sh`
  now asserts both the pin and the flag, so dropping either one turns the build
  red.

### Added

- **A cost guardrail in `AGENTS.md`.** Probing a model with real requests spends
  the owner's credit, so a context window, gateway route or model id is read
  from metadata where possible and confirmed with at most one small request;
  anything larger is asked for first.

## [1.12.7] - 2026-12-03

### Fixed

- **One Finder browse could block every restow.** macOS drops a `.DS_Store` into
  any package directory you open, and `stow` then aborts the whole package —
  `cannot stow dotfiles/dsh/.DS_Store over existing target .DS_Store` — which
  `sync-dotfiles.sh` reported as `WARN: stow dsh failed`. `validate.sh` could
  not catch it before: it simulated into an empty temp directory, so no package
  shipped the file the conflict needs and CI stayed green while the real restow
  failed. A tracked `.stowrc` at the repo root now sets `--ignore=\\.DS_Store`
  for every `stow` run from here (both installers and the validator already `cd`
  into the repo, which is where stow looks for it), and the validator plants
  that file in each package before simulating, so deleting the ignore turns the
  build red.

## [1.12.6] - 2026-12-03

### Changed

- **Tags are now `vX.Y.Z`.** The `dotfiles-` prefix only restated the repo name
  inside the URL, and it made the tag differ from the version heading it is cut
  from. Existing `dotfiles-vX.Y.Z` tags are left as they are and still count as
  released, so no version is tagged twice under the two schemes.

## [1.12.5] - 2026-12-03

### Fixed

- **`lightpanda` belongs in the MCP table after all.** 1.12.4 dropped it as
  "registered nowhere", but `bootstrap.sh` still installs it and its row names a
  server an operator can wire up; the row is back with an explicit
  "registered in no tracked config" harness column instead of being deleted.
- **The GenOffice flip instruction named this host's paths.** 1.12.4 told the
  reader to point the command at `~/.local/bin/genoffice` →
  `/usr/lib/genoffice/cli/genoffice`; the tracked files keep the macOS bundle
  path and the note now says "the `genoffice` on `PATH`", so no host's install
  layout is baked into a public repo.

## [1.12.4] - 2026-12-03

### Fixed

- **The MCP server table described servers that are not configured.** It listed
  `lightpanda` (registered nowhere since its package went) and implied
  `grep_app` was everywhere. It now lists what the tracked files actually
  register, per harness, including `context7`, `expect` and `jev`, which were
  missing. The GenOffice note also stopped claiming the whole app bundle is
  required: the tracked command is macOS-only, but `genoffice install-cli` puts a
  usable binary on Linux, so the entry is a command swap rather than a
  non-starter.
- `README.md` says `pi/.pi/agent/mcp.json` registers two servers, not just
  GenOffice.

### Added

- **`docs/local-config.md` records the one store omp and pi share.** Both load
  the skill collection at `~/.agents/skills` (omp via
  `skills.enableAgentsUser: true`, pi through the per-skill symlinks in
  `~/.pi/agent/skills/`), so installing a skill shows up in both harnesses.
  Their own `mcp.json` and `config.yml` stay private.

## [1.12.3] - 2026-12-03

### Changed

- **`docs/local-config.md` no longer duplicates the inventory.** `LOCAL-CONFIG.md`
  is the only list of paths; the docs page keeps the reasoning and links to it,
  so a promotion touches one table. It also corrects how the `--no-folding` rule
  is enforced: `scripts/validate.sh` only passes the flag through to
  `stow --simulate`, where a folded package still simulates clean — the real
  check is `bootstrap.sh`'s fold-hazard warning.

## [1.12.2] - 2026-12-03

### Changed

- **Local config is documented, not linked.** The `*.local` symlink convention
  is gone: nothing about it survived a fresh clone, and a dangling link is worse
  than no breadcrumb. `LOCAL-CONFIG.md` is now a tracked note listing the
  config that lives outside this repo, where each piece lives on a running
  host, and the checklist for promoting one into a tracked package.
  `docs/local-config.md` carries the reasoning (secrets, app-owned files, and
  machine state are the three reasons a path stays out), and the `/*.local`
  gitignore rule and its `bootstrap.sh` comment are removed.

## [1.12.1] - 2026-12-03

### Changed

- **The `9router` pointer is gone too.** 1.12.0 introduced `9router.local`
  targeting an extracted copy of the retired tree; the gateway is an external
  service, so even that copy stays out of scope. `~/9router-config` and the
  link are deleted, and *Local config pointers* now documents the `*.local`
  convention with no entries instead of a gateway-specific subsection.
- **The pointer docs moved out of the OMP section.** They are a repo-wide
  convention, so they are a top-level `## Local config pointers` section
  rather than a subsection splitting OMP's model configuration from its
  model-role table.

## [1.12.0] - 2026-12-03

### Removed

- **Four unused trees are gone: `.agents/`, `.expect/`, `jev/` and `pen/`.**
  `.agents/` was an empty untracked directory (the real skill store is
  `~/.agents/skills`, a symlink into `~/skills`, outside this repo), and
  `.expect/` was expect-cli scratch that ignored itself with a `*` rule.
  `jev/install.sh` installed `omp-jev`/`omp-jev-compaction`, which were never
  in use, so `bootstrap.sh` no longer runs it.
  `pen/.pencil/models.json` targeted a macOS-only app; unstowing it leaves
  `~/.pencil` an empty directory, now removed.
- **The package list drops to eight**: `nvim tmux zsh vim opencode omp pi dsh`.
  `ALL_PACKAGES`, `STOW_NO_FOLDING` and the `harness` group in
  `scripts/packages.sh` no longer name `pen`; `bootstrap.sh`,
  `sync-dotfiles.sh`, `.gitignore` and the docs drop their pen and jev wiring.
  `bootstrap.sh`'s fold-hazard check now covers `~/.omp`, `~/.dsh` and `~/.pi`
  instead of the removed `~/.pencil`.
- **The `9router/` tree is gone.** Its vhosts, firewall unit, settings snapshot
  and export/enforcement scripts were host-side config for the one box that
  runs the gateway, so they are no longer tracked. `bootstrap.sh` stops
  enforcing the gateway settings, and `scripts/validate.sh` no longer asserts
  `rtkEnabled`/`comboStrategy`/combo names out of the removed snapshot.
- **A `*.local` pointer convention replaces per-service tracked backups.** A
  root-level `<thing>.local` symlink (gitignored) points at config that lives
  outside this repo and is a candidate for promotion into a tracked package.
  `9router.local` is the first one; its target is `~/9router-config`, the
  retired tree extracted locally. See *Local config pointers* in `AGENTS.md`.
- **`pi-notify-pp` is removed.** The vendored extension under
  `pi/.pi/agent/extensions/` is gone, and so is its `extensions:` entry in
  `omp/.omp/agent/config.yml` and the `bun` note in `bootstrap.sh`'s summary.
  Pi still gets `mcp.json`; extensions are machine-local now.

### Changed

- **`jev-mcp` survives the `jev/` removal.** The MCP server opencode registers
  (`@jkudish/jev-mcp`, `JEV_MCP_MODEL: judge`) is separate machinery from the
  deleted installer, and it still resolves through the gateway's `judge` alias
  in the gateway's own config (behind the `9router.local` pointer). `AGENTS.md`
  documents exactly that much and no longer promises an `omp-jev` install step.

## [1.11.0] - 2026-11-11

### Added

- **The `superagent-personal` instance is now synced.** It is the second dsh
  instance this repo owns (`DSH_HOME=~/.dsh-superagent-personal`, profile
  `superagent-personal`, port 3091). New: its home patch
  (`dsh/.dsh-superagent-personal/cordis.patch.yml`, stowed with `--no-folding`),
  its instance + hourly health-check units, and its profile seed. `install.sh
  --profiles` now walks **two** DSH_HOMEs (`SEED_HOMES`) instead of assuming
  `~/.dsh`; `--capture` pulls both back.
- **Five first-party plugins are vendored** at `dsh/local-plugins/`
  (`dsh-auto-archive`, `dsh-pwa`, `dsh-system-monitor`, `dsh-hevy-training`,
  `dsh-open-access`). The `web` profile depends on them as relative
  `link:../../../.dsh-local-plugins/<name>` deps, and a new
  `install.sh --local-plugins` symlinks each into `~/.dsh-local-plugins/`. This
  replaces five absolute `link:/home/<user>/...` deps that made the seed
  unusable anywhere else.

### Changed

- **The `web` profile seed was re-captured from live** — it had drifted to 14
  dependencies while the running profile has 29. The seed now carries the same
  bundles in the same order, the same rows, and the arXiv row uses
  `!!js process.env.HOME` instead of a hardcoded `/home/<user>` path.
- **`dsh/plugins.txt` regenerated** from the live manifest: the media desk,
  歸藏设计, Agentero, dsh-context, mnemon, skins, `@xmanrui/dsh-im` and
  `billion-context` were all missing; `dsh-continual-evolve` and `dsh-taskboard`
  were listed but no longer installed.
- `scripts/validate.sh` now scans **both** seeded homes for host-specific paths,
  and only **tracked** seeds (the untracked PROFILL mirror legitimately names its
  workspace).
- `dsh/.stow-local-ignore` adds `^/local-plugins(/|$)`, so the vendored sources
  no longer also appear at `~/local-plugins/`.

## [1.10.0] - 2026-11-05

### Changed

- **dsh 0.2.1-rc.5 → 0.2.2-rc.1**, and the same bump for both instances' plugin
  sets: `dsh-better-sidebar` 0.28.2→0.30.1, `dsh-mnemon` →0.5.40,
  `dsh-free-search` →0.9.31, `dsh-context` →0.81.2, `dsh-mcp-panel` →0.6.30,
  `dsh-rewind-plugin` →0.20.0 (requires dsh `>=0.2.2-rc.1`), `dsh-update-checker`
  →1.7.3, `@xmanrui/dsh-im` →5.10.0. `bootstrap.sh`'s `DSH_VERSION` pin moves
  to the same version. Verified: both profiles compose to 225 rows with identical
  row sets, and both instances boot with zero warnings on the new release.

### Added

- **`dsh/bin/dsh-backup-prune` plus `dsh-backup-prune.{service,timer}`** — the
  upgrade backup `~/.dsh-upgrade-backup/<label>-<stamp>/` now expires on a
  clock instead of on someone's memory: daily, anything whose name stamp is
  older than `DSH_BACKUP_RETENTION_DAYS` (7) is removed. The age comes from the
  name, not the mtime, so a `cp -a` restore does not reset the schedule; an
  entry without a `YYYYMMDD-HHMMSS` stamp is reported and never auto-deleted;
  the root must be named `*dsh-upgrade-backup`; `--dry-run` lists, deletes
  nothing. Verified against a fixture (old kept, 7d and 8d removed, stray file
  and unstamped dir untouched) before being pointed at the real backup.
- **A tracked seed for the PROFILL profile** (`dsh/.dsh/profiles/profill/`:
  `package.json`, `cordis.patch.yml`, `pnpm-workspace.yaml`), so a second
  harness instance can be reproduced instead of rebuilt by hand. `link:`
  dependencies are seeded as `<link-on-host>` placeholders and the PROFILL
  paths as `<PROFILL-checkout>`, because both resolve on exactly one box —
  the seed carries the shape, the host carries the absolute paths.
- **A tailnet-only vhost template for the PROFILL instance**
  (`dsh/etc/nginx/sites-available/dsh-profill.workofekajaya.com`), upstream
  `127.0.0.1:3082`, own authority-bound cookie snippet, no `auth_basic`, no
  public listener — the instance keeps its loopback bind and is reached only
  from the tailnet, never through Tailscale Serve.
- `dsh-profill.service` (untracked, machine-local) now starts dsh with
  `--trusted-host dsh-profill.workofekajaya.com` and `--trusted-host
  127.0.0.1:3082`, since the `/api` browser-trust fence answers 403 to an
  unlisted Host before auth is checked.

### Changed

- **`dsh-web-cookie-refresh` mints per instance, not per authority in one
  `DSH_HOME`.** Each entry now carries the credentials file that signs it, and
  two new variables (`DSH_PROFILL_AUTHORITY`, `DSH_PROFILL_CREDS`) add the
  PROFILL instance's snippet. A second instance has its own signing secret, so
  reusing the main snippet there would only produce 401s.
- `dsh/.config/dsh/web.env.example` documents those two variables.
- **The PROFILL profile now matches the `web` profile's plugin setup** — same
  bundles in the same order, same rows, same `patchReload: live` (previously
  six bundles). Four rows stay different on purpose: the model catalog (no
  `personal-chat`), `sandbox-policy.workspaceRoot`, `xmanrui-dsh-im.workspace`,
  and the explicit `approval`/`permission` rows.
- AGENTS.md's Multi-Profile section now separates *profiles* from *instances*
  and records the parity rule plus its one-command check.
- The Hevy MCP row defaults its key to the empty string, because an `undefined`
  env value fails the row's schema and the row then never activates. Applied to
  the `web` seed (`dsh/.dsh/profiles/web/cordis.patch.yml`) and to the PROFILL
  profile; the live `~/.dsh/profiles/web` copy is untouched, since that profile
  is owned elsewhere. A profile whose `env` EnvironmentFile lacks
  `HEVY_API_KEY` hits the same failure — set it in `~/.config/dsh/env` (or
  `env-profill`) to make the row live.

### Fixed

- Two `dsh` instances on different `DSH_HOME`s were silently divergent: the
  home-level patch reaches only `~/.dsh`, so the GenOffice MCP row and the two
  telemetry opt-outs are now restated in the PROFILL profile patch.

## [1.9.0] - 2026-10-31

### Removed

- **The `jev-router` Claude Code plugin, and the `jev` CLI it needed.**
  `~/.local/bin/jev` and `~/.hermes/bin/jev` were dangling symlinks into a
  deleted `/private/tmp/hjs`, so the plugin's `PreToolUse` hook and its `/jev`
  MCP server could not work. Deleted: the six tracked files under
  `claude/.claude/skills/jev-router/`, the `statusLine` that ran its
  `statusline.mjs`, and the install step in `claude/install.sh` that symlinked
  the plugin. `settings.json` now carries only `enabledPlugins`,
  `extraKnownMarketplaces`, `skipDangerousModePermissionPrompt` and `$schema`.

### Changed

- `claude/install.sh` deploys two things instead of three: it merges
  `settings.json` and the MCP template, and no longer links a plugin. A plugin
  installed by the `claude` CLI lands in `~/.claude/plugins`, which stays
  machine-local and untracked.
- `jev/install.sh` keeps wiring `omp-jev` and `omp-jev-compaction`, which do not
  need the CLI; only its closing verify hint changed.

## [1.8.1] - 2026-10-27

### Fixed

- **The dsh profile seeds no longer carry one host's absolute paths.**
  `web/package.json` pinned three `link:` dependencies under a host's home directory
  (`dsh-auto-archive`, `dsh-hevy-training`, `dsh-image-preview`) and the arXiv
  MCP row named an absolute path under a host's `~/.local/bin`. A `link:` to a
  missing directory makes `pnpm install` fail outright, so seeding those files
  on any other machine broke the profile — and the repo is shared. They are now
  installed per host with `dsh plugin --profile web add <spec>` instead, the
  arXiv command resolves from `PATH` (the unit already puts `~/.local/bin` on
  it), and `scripts/validate.sh` fails on any absolute home path in a seed.
- **The vhost install order and its sudoers rule are documented.**
  `dsh.workofekajaya.com` `include`s the per-authority cookie snippets, so
  `nginx -t` fails until `~/bin/dsh-web-cookie-refresh` has written them — the
  documented handoff validated the vhost first. `dsh-web-cookie.service` is a
  user unit that shells out to `sudo -n install` / `nginx -t` / `nginx -s
  reload`, and nothing granted it those commands: a missing rule makes the timer
  exit on the first call (`set -e`), so the URL silently fell back to `?token=`
  once the 25-day cookie aged out. The rule itself is written per host with
  `sudo visudo -f /etc/sudoers.d/dsh-web-cookie` — it is not tracked here.

## [1.8.0] - 2026-10-27

### Added

- **The dsh Web UI is reachable passwordless on the MagicDNS name**:
  `https://<magicdns-name>:8444`. A third listener on the existing
  `dsh.workofekajaya.com` vhost binds the tailnet address on `:8444` with the tailscale
  cert, forwards `$http_host` and includes a per-authority cookie snippet, so
  opening the URL lands in the harness with no prompt and no `?token=` exchange.
  `tailscale serve` cannot be used instead: dsh answers `401` to any request
  without its authority-bound cookie and `403` to any `/api` request whose Host
  is not in `trustedHosts`, and Tailscale's proxy injects neither (measured
  through it: html `401`, api `403`). Port `:8444` rather than `:443` because
  MagicDNS `:443` already selects the `nine-router-tailscale` vhost and nginx
  matches the listen address+port before `server_name`. The port is also
  load-bearing in two other places: `$http_host` (not `$host`) keeps `:8444` in
  the proxied Host because the fence compares `new URL(Origin).host` verbatim,
  and `dsh web --trusted-host <magicdns-name>:8444` now declares the
  same authority on the service.

### Changed

- **`dsh-web-cookie-refresh` mints one snippet per authority.** The cookie name
  is `dsh-auth-<sha256(authority)>`, so a single shared snippet would break
  whichever authority was minted last — and the second authority
  (`<magicdns-name>:8444`) would have overwritten the snippet the
  working `dsh.workofekajaya.com` listener includes. Both files
  (`dsh-web-cookie.conf`, `dsh-web-cookie-tailnet.conf`) are now written in one
  run behind a single `nginx -t` and reload.

## [1.7.0] - 2026-10-26

### Changed

- **9Router combo strategy back to `fallback`**, and the smart router retired
  from all 54 combo rows. The judge was being asked to rank combo members via
  `buildChoiceCriteria()`, which maps every model to a bare `null` — it saw no
  price, latency, or cache rate, only vendor names. Measured confidence across
  20 recorded calls was 0.07–0.58 (p50 ≈ 0.13), so the 0.8 default rejected the
  answer and the request fell through to the cheapest-first order anyway, after
  paying a ~500 ms round trip on every first turn. A rejection also never writes
  a sticky entry, so the `strict` lock could never engage and the judge was
  re-consulted on every turn rather than once per session.

  None of the four heterogeneous combos could be improved by a router: `coder`,
  `advisor` and `personal-chat` differ only by which provider serves the same
  `deepseek-v4.1-flash`, and `smol`'s members are a free 31B and a paid flash.
  Member order already encodes the policy, so the router only added latency and
  a failover-into-`minimax` class of failure mode.
- **`refuseless/deepseek-v4.1-flash-fast` dropped** from `coder`, `advisor` and
  `personal-chat`. It answers `HTTP 503` wrapping `402 insufficient_credits`,
  so it was a third fallback that could only ever fail.
- `9router/ensure-settings.py` now enforces `comboStrategy: "fallback"`,
  downgrades any leftover `smart` combo row (dropping its dead `smartPolicy`,
  `routerModel`, `confidenceThreshold`, `judgeModel` keys), and fails the
  read-back check if a smart row survives.
- `scripts/validate.sh` asserts the new policy and rejects any combo row still
  on `fallbackStrategy: "smart"`.

### Fixed

- **`/dashboard/combos` rendered `This page couldn't load`.** The page chunk
  used `<Link href=...>` for the *Configure* link to `/dashboard/media-providers`
  without importing it — `next/link` appears nowhere in the original bundle — so
  the route threw on first render and hit the error boundary. Added
  `import Link from "next/link";` and rebuilt the served chunk.

## [1.6.0] - 2026-10-26

### Added

- **The dsh profile config is versioned, as a seed rather than a symlink.**
  `~/.dsh/profiles/{web,headless,tui}/` held real config that existed nowhere
  else: the MCP rows for Hevy and arXiv, the `dsh-auto-archive` schedule, the
  `hmr` row that `patchReload: "live"` requires, and the 9router
  `llm-deepseek`/`agent-default-model` pair. Rebuilding them by hand was the
  only recovery path. They are now tracked at
  `dsh/.dsh/profiles/<name>/{cordis.patch.yml,package.json,pnpm-workspace.yaml,compatibility.json}`
  and copied in by `dsh/install.sh --profiles`; `--capture` copies live edits
  back after a settings change in the dashboard. Seeding rather than stowing is
  forced by dsh itself: it writes config with `writeFileAtomic`, whose
  `rename()` replaces a symlink instead of writing through it, so a stowed link
  would be silently severed on the first save or `dsh plugin add`.

- **The web UI's cookie is re-minted on a timer instead of by hand.**
  `dsh/bin/dsh-web-cookie-refresh` reads the durable browser-session secret from
  `~/.dsh/.credentials.yaml`, signs a 25-day cookie for
  `dsh.workofekajaya.com`, writes it as `/etc/nginx/snippets/dsh-web-cookie.conf`
  (a `proxy_set_header Cookie` the vhost `include`s) and reloads nginx.
  `dsh-web-cookie.timer` runs it `OnBootSec=2min` and daily, well inside the
  cookie's own window — so a restart no longer means opening a fresh `?token=`
  URL. Tracked alongside it: `dsh-web-cookie.{service,timer}` and the
  `dsh.workofekajaya.com` nginx vhost (a tracked copy; `/etc/nginx` is
  root-owned, so installing it stays a manual `cp`).

### Changed

- **`validate.sh` asserts that the dsh profiles are *not* stowed.** The
  exclusion lives in `dsh/.stow-local-ignore`, whose patterns match against a
  `"/"`-prefixed package-relative path — get that wrong and the pattern silently
  matches nothing, re-arming the `rename()` bug above. The gate runs
  `stow --simulate -v dsh` and fails if any `LINK: .dsh/profiles` line appears,
  so the outcome is asserted rather than the pattern trusted.

- **The YAML check loads `!!js` tags.** The profile seeds carry
  `HEVY_API_KEY: !!js process.env.HEVY_API_KEY`, which PyYAML rejects with
  `could not determine a constructor for the tag` — a permissive loader now
  registers it so the file is still syntax-checked.

- **`AGENTS.md` is back under the 65,536-byte instruction budget.** It had grown
  to 68,739 bytes, at which point the harness truncates the tail and the last
  sections stop reaching the agent. The rest.nvim manual (3.3 KB) and the
  GenOffice manual (6.9 KB) moved to `docs/rest-nvim.md` and `docs/genoffice.md`
  behind short pointers, and a duplicated `llm-deepseek` YAML block was
  collapsed. 68,739 → 59,172 bytes.

## [1.5.0] - 2026-10-26

### Changed

- **The skill catalogue is trimmed to what this host can actually run.** omp
  was injecting all 66 skill blocks into the system prefix of every request —
  23,449 bytes ≈ 5,862 tokens, measured against omp's own template. 25 of those
  skills cannot work here: the 10 `jev-*` ones shell out to a `jev` CLI that is
  not on PATH, the 8 `loopx*` ones need a `loopx` binary that is not on this
  filesystem at all, and `apple-apps`/`gws-*`/`gif-search`/`linear`/`spotify`/
  `kanban-operations` are macOS-only or need absent tooling. They are now listed
  under `skills.ignoredSkills`, which drops them by glob so new skills in those
  families are covered without editing the list. The catalogue is 41 skills /
  14,233 bytes ≈ 3,558 tokens — **39% smaller, ~2,304 tokens saved per request**.
  `skills.enableAgentsUser` goes back to `true`: 1.4.0's blanket "disable every
  source" dropped the utility skills too, which was further than intended.

- **`bootstrap.sh` now enforces the 9router settings instead of assuming them.**
  `settingsRepo.js` defaults `rtkEnabled` to true, but `chat.js` reads the
  *stored* blob and `mergeWithDefaults` never writes defaults back — so a
  settings row older than RTK runs with tool-output compression silently OFF,
  and the only symptom is a larger bill. `comboStrategy` is the same shape of
  bug: absent means `fallback`, which gives up the sticky session and re-pays
  the prompt cache on every failover. The new `9router/ensure-settings.py`
  PATCHes `rtkEnabled: true` and `comboStrategy: "smart"`, reads them back, and
  is idempotent; `bootstrap.sh` runs it and warns (never aborts) when the
  gateway is not up yet. This closes the gap where `validate.sh` could assert
  the values in the snapshot while a fresh machine still booted without them.

### Fixed

- **`validate.sh` asserted a skill policy nobody wanted.** Its invariants gate
  required all seven `enable*` flags to be false, which is exactly the
  over-prune described above. It now requires `enableAgentsUser: true`, the
  remaining sources false, and `jev-*`/`loopx*` present in `ignoredSkills`.
  Negative-tested: clearing `ignoredSkills` or flipping `enableAgentsUser` both
  fail the gate.

## [1.4.0] - 2026-10-26

### Changed

- **Claude Code is back on Anthropic's own API.** 1.3.0 pointed
  `ANTHROPIC_BASE_URL` at the 9router gateway and mapped `coder`/`advisor`/`smol`
  onto the Sonnet/Opus/Haiku aliases. That replaced an existing Claude
  subscription with gateway spend, so it is reverted: `settings.json` no longer
  sets `env`, `apiKeyHelper`, or any `ANTHROPIC_*` model alias, and `claude`
  authenticates from its own `~/.claude/.credentials.json` again. Claude Code is
  now the one harness here that does not ride 9router. The `jev-router` plugin
  still uses 9router SystemOne — it is a routing hook, not the model path.

- **`claude/install.sh` deletes retired managed keys instead of unioning them.**
  The merge was `{**live, **template}`, so a setting dropped from the template
  stayed alive in `~/.claude/settings.json` forever — which is exactly how the
  `ANTHROPIC_BASE_URL` above would have outlived its own removal. The script now
  pops `env` (narrowed to a `RETIRED_ENV` list, so hand-added vars survive),
  `apiKeyHelper`, and `statusLine` when the template does not define them.

## [1.3.0] - 2026-10-26

### Added

- **Dedicated `smol` combo for the cheap roles.** omp's `smol` and `tiny` roles
  were pointed at `9router/coder` — a 500k-context combo that reached
  `ollama-cloud/minimax-m3.1-flash:cloud` first. The new `smol` combo is
  `[ollama-cloud/gemma4:31b, ollama-cloud/deepseek-v4.1-flash:1017-cloud]`.
  `ollama-cloud/gemma4:31b` is the only candidate measured to pass 66/66 skill
  description compressions at 0.7 s p50 and $0.00. Both roles now point at
  `9router/smol`. OpenRouter's `google/gemma-4-31b-it:free` was tried first and
  dropped: the workspace guardrail had to be widened from `typesafe` to admit
  Google AI Studio, and the free pool then answered 429 upstream on every probe
  over ~4 minutes, adding a cooldown wait to each cold call.

### Changed

- **`ollama-cloud/*` models lead every combo.** `coder`, `advisor`,
  `personal-chat`, `designer`, `sfw-coder` and `sfw-advisor` were reordered so
  the `ollama-cloud` member comes first. `coder` previously opened on
  `shiteru-deepseek-v4.1-flash` and fell through to
  `ollama-cloud/minimax-m3.1-flash:cloud` ($0.274/M prompt tokens) whenever
  Shiteru was down — which is what turned 2026-10-20→10-23 into $1,534 of
  minimax spend. The new first member,
  `ollama-cloud/deepseek-v4.1-flash:1017-cloud`, costs $0.0054/M prompt tokens
  at a 98.6% cache rate.

- **Every harness now points its cheap/auxiliary slots at `smol`.** The combo
  was only wired into omp at first; the same traffic was still leaving
  `coder`-class models in the other four harnesses. Now: OpenCode
  (`small_model`), Claude Code (`ANTHROPIC_DEFAULT_HAIKU_MODEL`,
  `ANTHROPIC_SMALL_FAST_MODEL`), Hermes (`auxiliary.{skills_hub,approval,mcp,title_generation}`)
  and Pen (a `smol` entry in the model list). Hermes `auxiliary.vision` moved
  to `ollama-cloud/gemma4:31b` directly — it is the one vision model that is
  free and text+image capable.

### Removed

- **Dead combo entries in `omp/.omp/agent/models.yml`.** `cost-efficient`,
  `combo-profill-fast` and `combo-profill-smart` were declared as models but
  exist in no 9router `combos` row (and never appear once in `usageHistory`),
  so selecting one returned `No active credentials for provider: openai`.
  `cost-efficient` was OpenCode's *default* model, which meant a fresh OpenCode
  session failed outright — it is now `coder`, with `smol` as `small_model`.

- **`trade-agent-deep` and `trade-agent-fast` combos.** Both were unused and
  fronted by the most expensive models in the catalog (`qwen-3.8-max`,
  `glm-5.3`, `kimi-k3`).

## [1.2.0] - 2026-10-25

### Added

- **GenOffice wired to 9router and to every agent as an MCP server.** The
  desktop document suite now runs its in-app agent on the `coder` combo, and
  its 32-command CLI is registered as a stdio MCP server — `genoffice mcp` — in
  omp, OpenCode, Hermes, Claude Code, Pi and dsh. In the app this means
  `ai-settings.json` selects `provider: custom` (the default `genspark` is a
  signed-out account, and `activeProvider()` silently falls back to it when a
  custom entry is missing a model, base URL or key). The key is stored in that
  file because the app resolves `profile.apiKeyEnv` from its own `process.env`,
  which a Finder-launched app does not inherit — so the file stays
  machine-local, like `~/.pencil/agent-auth`. Verified end to end: one
  streaming turn through the app's `aiOffice.aiStream` bridge returns from
  `coder`.
  The app is a prerequisite, not a dependency the repo can install: the CLI,
  the MCP server and the agent skill all run the copy inside
  `/Applications/GenOffice.app`, so `AGENTS.md` now opens the section with the
  install steps (`brew install --cask genoffice` or the `.dmg`, first launch,
  `genoffice install-cli`) and the headless caveat for `render`/PDF conversion.

### Changed

- **`pi` is now a `--no-folding` package.** `pi/.pi/agent/mcp.json` is tracked,
  so `~/.pi/agent` must not fold into a single symlink — otherwise Pi writes
  `auth.json`, `sessions/` and `npm/` into the repo. `STOW_NO_FOLDING` gains
  `pi`, and the hand-stow instructions, package counts and layout lines in
  `AGENTS.md`/`README.md` follow.
- **Pi gains MCP support.** Pi 0.87 ships no built-in MCP, so
  `pi-mcp-extension` is installed and reads the new tracked `mcp.json`. The
  GenOffice entry sets `"lifecycle": "eager"`: the default lazy mode registers
  nothing until `/mcp:start`, which reads as "wired but dead".
- **dsh mounts exactly one MCP server.** The home patch gains an
  `mcp-genoffice` row on the bundled `@deepseek-ai/dsh-mcp-client`, so the
  document tools reach the model as `mcp__genoffice__<name>`.

### Fixed

- **`claude/install.sh` created a self-referential `jev-router` symlink.** On a
  host where `~/.claude` is itself a symlink into this repo, `PLUGIN_LINK` and
  `PLUGIN_SRC` are the same directory; the old `elif` treated the real source
  as "not a symlink", moved it to `.bak` and linked it to itself, which broke
  every read under `claude/.claude/skills/` (ELOOP) and turned `validate.sh`
  red on every sync. The same-directory case is now detected by canonicalised
  parents and is a no-op that also repairs an existing loop.
## [1.1.0] - 2026-10-23

### Added

- **Max reasoning effort selectable for Refuseless models.** Refuseless
  advertises `reasoning_efforts: [low, high, max]` per model and honors `max`
  on the wire, but 9router classifies `glm-5.3*` as `zai` and `minimax-m3.1*`
  as `minimax`, whose level lists never offer `max`. Four
  `provider/model(max)` custom-model rows (`glm-5.3-abliterated`,
  `glm-5.3-flash-abliterated`, `deepseek-v4.1-flash-fast`,
  `deepseek-v4.1-flash-abliterated`) make the level pickable in the combo
  builder; the suffix needs no source change and survives combo resolution
  (`combo.js` passes the model string through verbatim). `minimax-m3.1-flash`
  is excluded because its `minimax` format branch never emits
  `reasoning_effort`. Documented in `9router/README.md`, and the refreshed
  `config-export.json` carries the new rows.

### Fixed

- **dsh 9router routing: the route row is not the selection.** The
  `llm-deepseek` recipe in `AGENTS.md` was incomplete. A patch row registers a
  provider route; it does not make that route the one agents call. The
  selection lives in the `agent-default-model` row, which ships pointing at
  `model: deepseek-flash` — an id 9router does not serve, so a turn failed
  with `INVALID_REQUEST: [400]: deepseek-flash is not a valid model ID`. The
  documented recipe now carries both rows, and the section states that the
  `deepseek-official` route name is a fixed constant.
- **dsh 9router: the `[DONE]` sentinel is not a constraint.** `9router/README.md`
  records that 9router's translated `/v1/messages` streams close without
  `data: [DONE]`, and that the pinned dsh release's `llm-deepseek` parser
  would fail on it. It does not: the parser terminates on `message_stop` and
  throws `STREAM_CLOSED` only when that event is missing, and the string
  `without [DONE]` appears nowhere in the installed dsh. Verified 2026-10-23
  against the live gateway — a tool-calling turn completes on both the
  `coder` and `advisor` combos, and an Anthropic `tool_use` → `tool_result`
  round trip returns an answer. The section now says so, so the sentinel
  bug is not mistaken for a reason to switch adapters.

### Changed

- **dsh adapter guidance.** `@deepseek-ai/dsh-llm-pi-ai` is documented as
  shipping in `dsh-base` as row id `llm-pi-ai`, mounted dormant with zero
  routes until a `providers` map supplies them — and as the right choice for
  several providers or a chat-completions-only gateway, not for a single
  OpenAI-compatible gateway such as 9router.


## [1.0.0] - 2026-10-06

First tagged snapshot of the dotfiles.

### Added

- **Release automation.** `CHANGELOG.md` plus `.github/workflows/release.yml`
  tag `dotfiles-vX.Y.Z` and publish a GitHub release whenever a new version
  heading lands on `main`, with `scripts/release_dotfiles.py` doing the
  comparison against existing tags.
- **Validation workflow.** `.github/workflows/validate.yml` checks the tree on
  every push and pull request: ShellCheck on the shell scripts, JSON parsing of
  every config, YAML parsing of the harness configs, and a `stow --simulate`
  dry run of all packages against a scratch target.
- **Selective stowing.** `bootstrap.sh` and `sync-dotfiles.sh` accept
  `--only a,b,c` plus the `--harness` / `--editor` / `--shell` group shortcuts,
  so a machine can take just the harness configs. `scripts/packages.sh` is now
  the single source of truth for the package lists and the `--no-folding` rule,
  shared by both installers and the CI validator.
- **DeepSeek Harness (`dsh`) package.** Syncs only the home-level
  `~/.dsh/cordis.patch.yml`; `~/.dsh` also holds `profiles/`, `logs/` and
  `.credentials.yaml`, so the package is stowed with `--no-folding` and the
  root `.gitignore` excludes everything else under `dsh/.dsh/`. `dsh` is pinned
  in `bootstrap.sh` via the mise npm backend (`DSH_VERSION` overrides), pinned
  rather than `@latest` because it is a developer preview with declared
  compatibility-breaking changes.
- **In-process multi-agent swarm.** The `subagent` /
  `subagent-spawn-in-process` / `subagent-fork-in-process` providers and the
  `tool-subagent` / `tool-subagent-control` delegation tools ship in
  `dsh-base`, so the native swarm needs no extra packages. Per-subagent model
  selection is first-party too (`modelSelectionSettings` on the delegation
  tool), so mirroring omp's `modelRoles` needs no plugin. Codex and Claude Code
  backends are absent from the pinned release — the preset carries their tool
  rows as `disabled: true` — so nothing shells out to another harness.
- **Kanban.** `@dsh-suite/plugin-team-board` provides a shared board
  (`ctx.teamBoard`) with `task_create` / `task_claim` / `task_update` /
  `task_list` / `task_delete`, visible across sessions and subagents and
  persisted to `$DSH_HOME/team-board/board.json`, alongside first-party
  `dsh-tool-workflow` for orchestration — the two pieces that together cover
  hermes' board-plus-dispatcher behaviour. In `web`, model-facing tools are
  owned by the agent preset, so its tools must be verified in a real session
  before being relied on.
- **Multi-profile setup.** `web` (browser UI) and `headless` (one-shot CLI) are
  the two surfaces; dsh's native profiles are stronger than hermes' because
  plugins are per-profile. Profile trees are pnpm projects and stay
  machine-local, which is why only the home patch is tracked.
- **Telemetry opted out of all three egresses.** `session-log-deepseek`
  (the one carrying message text) and `plugin-package-inventory-deepseek` both
  default to `enabled: true` and are switched off with `enabled: false` in the
  home patch. The third, `session-telemetry-otel`, cannot be disabled from
  config — dsh documents that `enabled: false` does nothing for it — so it uses
  `DSH_TELEMETRY_DISABLED=1` in `zsh/.zshenv`.

### Changed

- Third-party agent skills are no longer vendored in this repository; they are
  managed in the separate [`ekajaya740/skills`](https://github.com/ekajaya740/skills)
  collection repo and installed into `~/.agents/skills`.
- Hermes config adopted the v49 schema.

### Fixed

- `omp` was missing from `STOW_NO_FOLDING` in `bootstrap.sh` and
  `sync-dotfiles.sh`, so on a machine without an existing `~/.omp` a plain
  `stow omp` folded the whole directory into one symlink into the repo and the
  agent wrote its databases and sessions into git. Both scripts now list
  `omp pen`, matching what `AGENTS.md` and `README.md` already documented.
- `bootstrap.sh` called `err` from its argument parser before `err` was
  defined, so an unknown flag printed `err: command not found` and exited 127
  instead of reporting the flag. The utilities are now defined first.
- `bootstrap.sh` parsed `--adopt`/`-f`/`--force` but never passed them to
  `stow_packages`, leaving the "use --adopt to replace" hint with no way to
  act on it; the flag is now wired through the CLI.
- `bootstrap.sh --sync-only` advertised "only restow symlinks" but still ran the
  toolchain setup first, so a plain restow could upgrade mise-managed tools. It
  now skips mise, oh-my-zsh, p10k and fzf.
- `bootstrap.sh` shifted twice per flag, so any single-flag run such as
  `--skip-deps` fell off the end of argv and died under `set -u` with no
  message. Each arm now consumes exactly its own arguments.
- `scripts/validate.sh` carried its own copy of the package lists, so its
  `stow --simulate` dry run silently stopped covering new packages. It now
  sources `scripts/packages.sh`.

[1.2.0]: https://github.com/ekajaya740/dotfiles/releases/tag/dotfiles-v1.2.0
[1.1.0]: https://github.com/ekajaya740/dotfiles/releases/tag/dotfiles-v1.1.0
[1.0.0]: https://github.com/ekajaya740/dotfiles/releases/tag/dotfiles-v1.0.0
