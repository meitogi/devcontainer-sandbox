# Pending the next release

Content changes that are **committed on `master` but not published**. Anything
listed here reaches no container until a release carries it.

This file exists because the repo has no CHANGELOG and nothing else tracks the
gap between "committed" and "shipped". `RELEASING.md` step 2 points here.

## How to check this file is complete

Do not trust the list — derive it. Everything under the paths below is baked
into the image, so a commit touching them since the last tag is unreleased:

```
git fetch --tags
LAST=$(git describe --tags --abbrev=0)
echo "last tag: $LAST  (package.json: $(python3 -c 'import json;print(json.load(open("package.json"))["version"])'))"
git log --oneline "$LAST"..HEAD -- assets/ bin/ keeper/ stacks/ Dockerfile cc-versions.json
```

An empty log means nothing is pending and this file should hold only the
heading. A non-empty log with nothing listed below means the list rotted —
believe the log.

Paths that do NOT require a bump, per `RELEASING.md` step 2: docs (`*.md`),
`.github/`, `test/`.

## Pending

Everything up to the `v1.17.5` tag shipped in 1.17.5; its annotation lists
what that release carried. Since then:

- **General level and auto-memory volumes (inert without their mounts)** —
  `bin/claude-general` + `post-start.d/77-claude-general.sh`,
  `bin/claude-memory` + `post-start.d/78-claude-memory.sh`, the hooks-only
  skill `claude-general` (a `SessionEnd` commit), the skeleton
  `assets/opt/claude-general/`, and two mount points owned by `node`
  (`/opt/claude-general`, `/opt/claude-memory`). With
  `claude-general:/opt/claude-general` mounted, one volume shared by every
  devcontainer of a host is plugged into Claude Code's user level (imports in
  `~/.claude/CLAUDE.md`, `~/.claude/rules/general`, one link per skill),
  following `CLAUDE_GENERAL=rw|ro|off` in `.env` (unset = `ro`). With
  `claude-memory:/opt/claude-memory` mounted, each repository's auto memory
  moves there through `autoMemoryDirectory` (copied, the original kept).
  Both volumes are git repositories committed at `SessionEnd`. A project
  without the mounts sees two log lines and no change. How-to :
  `docs/how-to/share-the-general-level.md`. Needs
  `@meitogi/devcontainer-cli` ≥ 0.17.0 for the mount to follow the switch
  — or `claude-general mode rw|ro|off` (`wtf general mode`), which writes the
  switch and the two mount variables itself and says that the mount changes
  only at the next Rebuild Container. A volume Docker pre-filled with the
  skeleton is seeded from the project's `.devcontainer/claude-general/` at its
  first `rw` boot (no repository yet = never seeded ; the staged files win).
- **scope-guard (new hooks-only skill)** — `assets/opt/skills/scope-guard/`.
  A `PreToolUse` hook on Write / Edit / MultiEdit / NotebookEdit / Bash
  refuses a write to `/opt/claude-general` that lacks the `scope: general`
  label or names a project, a workspace path, an e-mail, a token, an IP or a
  private host (names known as sha256 in the volume, fed by `--sync-names` at
  each `rw` boot). A `SessionStart` hook, `memory-sort.mjs --due`, proposes a
  monthly sort of the general memory as one card in `MEMORY_SORT_DIR`
  (default `/workspace/plans/memory-sort/questions`), silent where that
  folder's parent does not exist. Suite : `test/scope-guard.test.sh`.
- **Shorter skill descriptions and signals** — the listed `description:` of
  prepare-plan, agent-browser, diagram, visual-loop, watch-log and
  prepare-stack shortened (e.g. agent-browser 944 → 448 chars) ; the
  `model-availability` context (~225 → ~95 chars) and the session-gap message
  (544 → ~150 chars) say the same in fewer words. `rollout-debt.js` is no
  longer wired in prepare-plan's `hooks.json` (≈ 900 tokens at every session
  start) : it still ships, to run by hand. An existing `settings.json` keeps
  its entry until removed (sync-skills never removes).
- **agent-browser / visual-loop guidance** — « stopped » is not « absent »
  (wake it with `agent-browser up`), never steal the user's focus, check
  `status` before `up` ; a ✓ capture is not proof until it is Read.
- **Login keeper** — `keeper/creds-keeper` (baked as `/usr/local/bin/creds-keeper`)
  + `post-start.d/57-creds-keeper.sh`. Every account slot on the shared creds
  volume is refreshed 90 minutes before its token ends, by one keeper per
  container under `sync-creds`' lock : the first one refreshes, the others find
  a fresh slot, and a slot no container is on stays signed in. A refused refresh
  takes another container's newer pair, else marks the slot `needs-login` and
  notifies once ; a slot file is never blanked. `claude-account keeper` shows
  each slot's state ; `CREDS_KEEPER=0` turns it off. The keeper is one
  self-contained file, installable outside the image (`keeper/README.md`).
  Knowledge sheet : `claude-accounts.md`, « The keeper ».
- **Model router (opt-in)** — `bin/ll-router` + `post-start.d/87-ll-router.sh`.
  With `LL_ROUTER=1` in `.devcontainer/.env`, one Claude Code session can use
  Claude models (to Anthropic, untouched) and Ollama models (auth headers
  removed) side by side ; `GET /ll/status` reports installed, loaded and loading
  models and what a load would evict. Off by default : nothing changes without
  the key. Knowledge sheet : `ollama-local.md`, « Model router ».
- **`claude-ll` (local models, own profile)** — `bin/claude-ll`. Starts a
  Claude Code session on one Ollama model reached at `LL_HOST:LL_PORT`,
  reading Ollama directly ; says what loading it would unload and asks first
  (refuses without a terminal unless `--yes`), and writes its own profile
  (`~/.claude-ll`) pointing at the tunnel. Knowledge sheet :
  `ollama-local.md`, `claude-ll`.
- **`/prepare-plan` local-model profile** — a model that is not a Claude
  model (Ollama through `claude-ll`, local mode or the router) is no longer
  « below the ladder » : the skill applies a local profile instead (no tiers,
  sessions ≤ 50k tokens and ~15 min with the files to read named, no
  sub-agents ; an execution session's Model line names `<id>-nothink`, the
  same model with reasoning off, selectable in the model picker), measured on
  `deepseek-v41-flash`. `MODELS.md` § Local models, `model-rendering.md`
  § Local profile ; `session.md` DoD item 4 names the next-prompt author
  from the sub-agents block.
- **`/prepare-plan` tier B ladder fixed** — since the Sonnet 5.5 change the
  skill's table read `opus-5 → opus-4.7 → opus-4.7` (and `opus-4.7 →
  opus-4.7` under `*`), dropping `opus-4.8` ; it matches `MODELS.md` again.

- **agent-browser : false exit 3, and `up` ahead of DevTools** —
  `bin/agent-browser`. The host supervisor replaces `heartbeat` every second
  (tmp + rename) and across the Docker Desktop bind mount the name is missing
  for 10-20 ms each time : 1.3 % of `route` calls read no heartbeat and
  answered exit 3 « no agent browser answers » with the browser up (a
  274-command sequence stopped five times). A read that finds no epoch is now
  made again for half a second. And `running` is passed on once
  `/json/version` answers (20 s, `AGENT_BROWSER_READY_S`, else exit 5) : the
  first CDP call after `up` no longer gets the proxy's 502.

## Known defects a release should carry, not yet committed

Listed here so a release does not go out without them being a deliberate
choice. These are **not** in the `git log` check above — nothing is committed
for them yet.

- **agent-browser, headless** : a tab left by a previous run can read
  `visibilityState` hidden until `agent-browser down` + `up`. Seen with a WebGL2
  game (ctr-native-web T3, 2026-10-21). Weighs more from 1.15.0, where
  visual-loop drives the agent browser by default.
- **agent-browser, Windows tray** : « Stop the agent browser » once brought up
  a Windows error dialog (Windows 11 ARM64 VM, 2026-11-02) ; its title and
  text were not kept, so which process it reports is unknown. The stop itself
  is `host-agent.ps1 stop` in a hidden PowerShell, which shows no dialog of its
  own : the supervisor or Chromium it kills is the likely source.
