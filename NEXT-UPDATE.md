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
git log --oneline "$LAST"..HEAD -- assets/ bin/ stacks/ Dockerfile cc-versions.json
```

An empty log means nothing is pending and this file should hold only the
heading. A non-empty log with nothing listed below means the list rotted —
believe the log.

Paths that do NOT require a bump, per `RELEASING.md` step 2: docs (`*.md`),
`.github/`, `test/`.

## Pending

Everything up to the `v1.17.5` tag shipped in 1.17.5; its annotation lists
what that release carried. Since then:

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
