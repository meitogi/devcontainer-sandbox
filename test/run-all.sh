#!/usr/bin/env bash
# Single entry point for every base-image suite. Figures out what this machine
# can run, runs exactly that, and names what it could not.
#
#   bash test/run-all.sh          # from anywhere, host or container
#   wtf image test                # same thing, from the monorepo
#   IMG=ghcr.io/…:TAG bash test/run-all.sh
#
# No suite runs in both contexts, and that is by design:
#
#   in the container: manifest, firewall, overlay layer 1 (need GNU coreutils,
#                      bash 4+, the image's own python3)
#   on the host:      overlay layer 2, image suites (need Docker)
#
# So a full pass is TWO runs of this script, one per side. The summary says
# which side you just did and what the other one still owes.

set -u

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"

IMG="${IMG:-devcontainer-sandbox:local}"

# Running against a nested daemon (the dind sidecar) means every `-v` this
# suite passes is resolved on THAT daemon's filesystem, not ours. Our /tmp is
# invisible to it; the bind-mounted workspace is not. Suites that mktemp a
# fake project would silently mount an empty directory and fail for a reason
# that has nothing to do with the code under test.
case "${DOCKER_HOST:-}" in
  tcp://dind:*)
    if [ -z "${TMPDIR:-}" ] || [ "${TMPDIR#/workspace}" = "${TMPDIR}" ]; then
      TMPDIR=/workspace/.tmp/devc-test
      mkdir -p "$TMPDIR" 2>/dev/null || true
      export TMPDIR
      echo "note: nested daemon detected — TMPDIR=$TMPDIR so it can mount what we create"
    fi
    ;;
esac

# The "as published" assertion needs an unpacked VSIX to compare against. If a
# vendored snapshot sits next to this repo, use it rather than making the
# caller remember a variable; without one the assertion skips, loudly.
if [ -z "${VENDOR_DIR:-}" ]; then
  for _c in "$REPO/../claude-ext-patchs/vendor/anthropic.claude-code" \
            "$REPO/../../vendor/anthropic.claude-code"; do
    [ -d "$_c" ] && { VENDOR_DIR="$(cd "$_c" && pwd)"; export VENDOR_DIR; break; }
  done
fi
export IMG

# --no-inner: do not replay the container half inside a throwaway container.
# Set automatically by the nested call below - a human only needs it to run
# the host half in isolation.
INNER=1
[ "${1:-}" = "--no-inner" ] && INNER=0

HAS_GNU=1
stat -c '%a' package.json >/dev/null 2>&1 || HAS_GNU=0
[ "${BASH_VERSINFO[0]}" -ge 4 ] || HAS_GNU=0
HAS_DOCKER=0
command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1 && HAS_DOCKER=1

# Four suites need $IMG and each discovers its absence on its own, which is
# four identical failures and no idea what to do about them. Say it once,
# up front, and say the actionable thing.
if [ "$HAS_DOCKER" -eq 1 ] && ! docker image inspect "$IMG" >/dev/null 2>&1; then
  printf '\n\033[1;33m⚠ image %s is not on this daemon.\033[0m\n' "$IMG" >&2
  printf '  The four suites that need it will fail; the rest still run.\n' >&2
  printf '  Build it:  docker build -t %s %s\n' "$IMG" "$REPO" >&2
  # A stale pre-rename tag is the likeliest reason on a machine that had one,
  # and retagging it would be worse than useless: that image bakes patchers,
  # so the compliance assertions would pass against the wrong bytes.
  if docker image inspect devcontainer-base:local >/dev/null 2>&1; then
    printf '\n  You still have \033[1mdevcontainer-base:local\033[0m — the pre-rename tag.\n' >&2
    printf '  Do NOT retag it: it bakes the extension patchers, so the\n' >&2
    printf '  "ships no patcher" and "as published" assertions would go green\n' >&2
    printf '  against an image that fails both. Rebuild instead.\n' >&2
  fi
  printf '\n' >&2
fi

# --- Capture ----------------------------------------------------------------
# The host half of this suite runs on the Mac, where nothing can read its
# output back. The repo is bind-mounted into the devcontainer, so the run
# writes itself into the tree at a DETERMINISTIC path - one file per side,
# overwritten each run. That is what makes "I ran it on the host" checkable
# instead of pasted. `*.log` is already gitignored here.
SIDE=$([ -f /.dockerenv ] && echo container || echo host)
RESULTS="$REPO/test/results"
LOG="$RESULTS/$SIDE.log"
# The nested call runs as `node` (the Dockerfile USER) on a host bind mount:
# Docker Desktop maps ownership, a Linux host would not. If the write is
# refused, fall back instead of dying on the exec.
if ! mkdir -p "$RESULTS" 2>/dev/null || ! : > "$LOG" 2>/dev/null; then
  LOG="$(mktemp -t run-all-XXXX)"
  echo "⚠ $RESULTS not writable - output redirected to $LOG" >&2
fi
exec > >(tee -a "$LOG") 2>&1
echo "# run-all.sh - $SIDE - $(date '+%Y-%m-%d %H:%M:%S %Z')"

RAN=(); SKIPPED=(); BROKEN=()

run() {                    # run <label> <condition> <why-not> <cmd...>
  local label="$1" cond="$2" why="$3"; shift 3
  if [ "$cond" -eq 0 ]; then
    SKIPPED+=("$label - $why")
    return 0
  fi
  echo
  echo "┌── $label"
  if "$@"; then
    RAN+=("$label")
  else
    BROKEN+=("$label")
  fi
  echo "└── $label"
}

echo "═══════════════════════════════════════════════════"
echo " base image - suites"
echo "   side   : $([ -f /.dockerenv ] && echo 'container' || echo 'host') / $(uname -s) $(uname -m)"
echo "   image  : $IMG"
echo "═══════════════════════════════════════════════════"

run "conf (the shared .txt line format)" "$HAS_GNU" \
    "needs bash 4 -> run it in the container" \
    bash test/conf.test.sh

run "manifest (tree = COPY manifest)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/manifest.test.sh

run "firewall (parse, split, bake, fastpath, reload, addons)" "$HAS_GNU" \
    "needs GNU coreutils -> run it in the container" \
    bash test/run-firewall-suites.sh

# The patch toolkit's contract, driven with probe patchers against a throwaway
# extension dir — this repo ships no patcher of its own. The baked half (the
# toolkit really in the image, pristine copies, nothing live) is in the image
# and extend suites.
run "toolkit (PATCH_DIR, selection, refusals)" "$HAS_GNU" \
    "needs bash 4 -> run it in the container" \
    bash test/toolkit.test.sh

# The account switch, against a fake HOME (never the real creds volume),
# including v1.9.4's sync-creds read back from git on the new layout.
run "claude-account (switch, slots, 1.9.x layout)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/claude-account.test.sh

# The token-propagation daemon, its launcher, the sync-creds lock and the
# StopFailure hook, on fake HOMEs. Its inotify cases skip without inotifywait
# (this devcontainer on a pre-1.10 image) and run in the replay inside $IMG.
run "creds-watch (inotify/poll sync, slot switch, lock, StopFailure)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/creds-watch.test.sh

# The login keeper (every slot refreshed before its token ends, under the
# sync-creds lock), its launcher and `claude-account keeper`, on fake HOMEs,
# with a stub `claude` that rotates refresh tokens as upstream does.
run "creds-keeper (refresh once, recover, never blank, dry-run, lock)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/creds-keeper.test.sh

# The VS Code server logs mirror (the loop, its prune, its singleton) and the
# post-start launcher that reads the opt-in from .env, on a tmp tree.
run "vscode-logs-mirror (rsync pass, prune, singleton, hook 58)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/vscode-logs-mirror.test.sh

# The two session signals, against the BAKED skills rather than a project's
# copy of them. It needs GNU `date -d` for its relative fixtures, plus node and
# jq, which is why it sits with the GNU-gated half.
run "session-signals (rollout-debt + session-gap)" "$HAS_GNU" \
    "needs GNU date + bash 4 -> run it in the container" \
    bash test/session-signals.test.sh

# The disk sweep, against a scratch /tmp, CLAUDE_TMP and ~/.claude — never the
# real ones. It needs /proc (open-file check) and GNU touch -d for its fixtures.
run "devc-sweep (tmp, session scratch, transcript archive)" "$HAS_GNU" \
    "needs GNU coreutils + /proc -> run it in the container" \
    bash test/devc-sweep.test.sh

# The session sleep wrapper, against a fake CLI speaking stream-json. It needs
# /proc to tell a stopped CLI from a running one.
run "session-hibernate (sleep, wake, keep-awake rules, low memory)" "$HAS_GNU" \
    "needs /proc -> run it in the container" \
    bash test/session-hibernate.test.sh

# The model router against a mock Ollama and a mock Anthropic (plain, and TLS
# behind a CONNECT proxy), its supervisor and post-start.d/87, on a tmp
# CLAUDE_CONFIG_DIR. Needs openssl for the mock CA, curl and jq.
run "ll-router (routing, token strip, thinking strip, streaming, status, supervisor, hook 87)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/ll-router.test.sh

# claude-ll, the local-model launcher, against a mock Ollama and a mock
# router, with a stub claude on a tmp PATH. jq and python3 only.
run "claude-ll (env, profile, unload question, fits false, router second source)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/claude-ll.test.sh

# The agent browser's control channel: the container command, the host and
# sidecar supervisors against a fake Chromium, then the proxy's node tests.
run "agent-browser (channel, routing, supervisors, proxy policy)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 + node -> run it in the container" \
    bash test/agent-browser.test.sh

# The PreToolUse hook that keeps `git worktree add` under .claude/worktrees/,
# fed fabricated payloads against a throwaway repository.
run "worktree-guard (git worktree add location)" 1 "" \
    bash test/worktree-guard.test.sh

# The two memory volumes: seed, links, the rw/ro/off switch, mirror, restore,
# per-repository autoMemoryDirectory. Throwaway trees, git and python3 only.
run "claude-general (general level + auto-memory volume: seed, link, switch, restore)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/claude-general.test.sh

# The general level's write guard and its monthly sort, spawned as Claude
# Code does on throwaway trees. node only.
run "scope-guard (general-level write guard + monthly memory sort)" 1 "" \
    bash test/scope-guard.test.sh

# `notify send`, the real binary on a throwaway queue directory.
run "notify-cli (notify send: exact queue line, refusals)" 1 "" \
    bash test/notify-cli.test.sh

# Self-dispatching: layer 1 here, layer 2 on the host. Always worth calling.
run "overlay (skills/hooks: add, replace, disable)" 1 "" \
    bash test/overlay.test.sh

run "image (layout, labels, live firewall, project bake)" "$HAS_DOCKER" \
    "needs Docker -> run it on the host" \
    bash test/run-image-suites.sh

# The packet-filter half of the firewall contract: opening a host port opens
# THAT PORT, not the host. Spawns a sibling container and two host mini-servers
# and measures all four endpoints through the live ruleset. Separate from the
# image suites because it builds its own network topology.
run "port-gate basic (E2E: reload + host/sibling port contract)" "$HAS_DOCKER" \
    "needs Docker -> run it on the host" \
    bash test/reload-basic-isolated.sh

# Same port contract, plus the L7 layer that only exists in strict. The packet
# filter is mode-independent by construction, so this is the measurement that
# turns that reading of the code into a fact.
run "port-gate strict (E2E: reload + L7 + host/sibling port contract)" "$HAS_DOCKER" \
    "needs Docker -> run it on the host" \
    bash test/reload-strict-isolated.sh

# The agent browser's proxy in front of a real Chromium: the sidecar image
# built and run on the daemon, visual-loop's cdp.mjs driven through the proxy.
run "agent-browser-live (sidecar image, proxy and cdp.mjs against a real Chromium)" "$HAS_DOCKER" \
    "needs Docker -> run it on the host (or against dind)" \
    bash test/agent-browser-live.sh

# Level 2 of the extension contract. Builds an image FROM the one under test,
# so it has no unit half: a directory is not a layer.
run "extend (level 2: hook, skill, firewall from an extending Dockerfile)" "$HAS_DOCKER" \
    "needs Docker -> run it on the host" \
    bash test/extend.test.sh

# --- The container half, driven from the host -------------------------------
# It needs bash 4 and GNU coreutils, which the Mac does not have - but the
# image under test does. So replay it INSIDE a throwaway container of that
# image, and never in the dogfood devcontainer: that one runs a DIFFERENT
# image and would test the wrong binary. Result: on the host, a single
# command covers both halves and nothing needs to be started first.
if [ "$HAS_DOCKER" -eq 1 ] && [ "$INNER" -eq 1 ]; then
  run "container half (run INSIDE $IMG)" 1 "" \
      docker run --rm -v "$REPO:/repo" -w /repo "$IMG" bash test/run-all.sh --no-inner
fi

echo
echo "═══════════════════════════════════════════════════"
for l in "${RAN[@]:-}";     do [ -n "$l" ] && echo "  ✔ $l"; done
for l in "${BROKEN[@]:-}";  do [ -n "$l" ] && echo "  ✘ $l"; done
for l in "${SKIPPED[@]:-}"; do [ -n "$l" ] && echo "  – $l"; done
echo "═══════════════════════════════════════════════════"

# Machine-readable trailer - this is what the other half reads back.
echo "## VERDICT side=$SIDE ran=${#RAN[@]} broken=${#BROKEN[@]} skipped=${#SKIPPED[@]} date=$(date '+%Y-%m-%d %H:%M:%S')"

# --- Consolidated report ----------------------------------------------------
# A green half says nothing about the other one. This block reads the other
# side's file back and refuses to claim full coverage until both have run
# ON THE SAME version of the code.
OTHER_SIDE=$([ "$SIDE" = "host" ] && echo container || echo host)
OTHER="$RESULTS/$OTHER_SIDE.log"

verdict_line() {   # verdict_line <side> <ran> <broken> <date> <stale>
  local mark="✔"
  [ "$3" -gt 0 ] && mark="✘"
  [ "$5" = "stale" ] && mark="⚠"
  printf '  %s %-10s half  %s suite(s) ok, %s failed - %s%s\n' \
    "$mark" "$1" "$2" "$3" "$4" \
    "$([ "$5" = "stale" ] && echo '  <- STALE: the code changed since' || echo '')"
}

echo
echo "═══ coverage of both halves ═══"
verdict_line "$SIDE" "${#RAN[@]}" "${#BROKEN[@]}" "just now" fresh
COMPLETE=0
if [ -f "$OTHER" ] && grep -q '^## VERDICT' "$OTHER" 2>/dev/null; then
  V=$(grep '^## VERDICT' "$OTHER" | tail -1)
  O_RAN=$(printf '%s' "$V" | sed -n 's/.*ran=\([0-9]*\).*/\1/p')
  O_BROKEN=$(printf '%s' "$V" | sed -n 's/.*broken=\([0-9]*\).*/\1/p')
  O_DATE=$(printf '%s' "$V" | sed -n 's/.*date=//p')
  # Stale = some source file is newer than this result. `results` is pruned,
  # or the log we just wrote would always make the other side look stale.
  STALE=fresh
  [ -n "$(find "$REPO/bin" "$REPO/assets" "$REPO/test" "$REPO/Dockerfile" \
          -name results -prune -o -newer "$OTHER" -print -quit 2>/dev/null)" ] && STALE=stale
  verdict_line "$OTHER_SIDE" "${O_RAN:-0}" "${O_BROKEN:-0}" "$O_DATE" "$STALE"
  [ "${O_BROKEN:-1}" -eq 0 ] && [ "$STALE" = fresh ] && [ "${#BROKEN[@]}" -eq 0 ] && COMPLETE=1
else
  printf '  ✘ %-10s half  never run\n' "$OTHER_SIDE"
fi

echo
if [ "$COMPLETE" -eq 1 ]; then
  echo "-> FULL COVERAGE: both halves are green on this version."
else
  echo "-> INCOMPLETE COVERAGE. The $OTHER_SIDE half is missing:"
  if [ "$OTHER_SIDE" = "host" ]; then
    echo "     on the Mac, Docker running:  wtf image test"
  else
    echo "     in the devcontainer:        wtf image test"
    echo "     (or from the host: it replays itself inside the image)"
  fi
fi
echo
echo "Output written to: packages/devcontainer-sandbox/test/results/$SIDE.log"
echo "  -> the workspace is bind-mounted: Claude reads it from the container,"
echo "     just ask it to read the $SIDE result."

# The tee subprocess must flush before the shell exits, or the last lines
# reach the terminal but not the file - precisely the lines that carry the
# verdict.
exec 1>&- 2>&-
wait
[ "${#BROKEN[@]}" -eq 0 ]
