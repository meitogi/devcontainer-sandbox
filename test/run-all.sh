#!/usr/bin/env bash
# Single entry point for every base-image suite. Figures out what this machine
# can run, runs exactly that, and names what it could not.
#
#   bash test/run-all.sh          # from anywhere, host or container
#   wtf image test                # same thing, from the monorepo
#   IMG=ghcr.io/…:TAG bash test/run-all.sh
#
#   bash test/run-all.sh --changed <base>   # only the suites the files changed
#                                           # since <base> concern (test/suites.map)
#   bash test/run-all.sh --suites a,b       # exactly those suites
#
# A targeted run starts its container-side suites in parallel, each with its
# own TMPDIR, and prints one summary. It is never a full pass: the full run
# (no flag) on both sides is due before a release.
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
usage() {
  echo "usage: run-all.sh [--changed <base> | --suites a,b] [--no-inner]" >&2
  exit 64
}
INNER=1; MODE=all; BASE=""; ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --no-inner) INNER=0 ;;
    --changed)  [ -n "${2:-}" ] || usage; MODE=changed; BASE="$2"; shift ;;
    --suites)   [ -n "${2:-}" ] || usage; MODE=suites;  ONLY="$2"; shift ;;
    -h|--help)  usage ;;
    *) echo "run-all.sh: unknown option '$1'" >&2; usage ;;
  esac
  shift
done

# The selection, decided before anything runs. SIDES holds "name:side" for
# every suite of test/suites.map; SELECTED the chosen names, comma-wrapped.
SIDES=" $(bash test/select-suites.sh --list | awk '{printf "%s:%s ", $1, $2}')"
SELECTED=","; WHY=""
case "$MODE" in
  changed)
    WHY="$(mktemp -t run-all-why-XXXX)"
    NAMES=$(bash test/select-suites.sh --changed "$BASE" 2>"$WHY") || { cat "$WHY" >&2; exit 2; }
    SELECTED=",$(printf '%s\n' "$NAMES" | paste -sd, -),"
    ;;
  suites)
    for n in $(printf '%s' "$ONLY" | tr ',' ' '); do
      case "$SIDES" in *" $n:"*) ;; *)
        echo "run-all.sh: unknown suite '$n' — the names are those of test/suites.map:" >&2
        echo "  $(bash test/select-suites.sh --list | cut -d' ' -f1 | paste -sd' ' -)" >&2
        exit 2 ;;
      esac
    done
    SELECTED=",$ONLY,"
    ;;
esac
selected() { [ "$MODE" = all ] || case "$SELECTED" in *",$1,"*) ;; *) return 1 ;; esac; }
side_of()  { local r="${SIDES#* $1:}"; echo "${r%% *}"; }
# The selected suites of one side, comma-separated.
selected_on() {
  local out="" e n
  for e in $SIDES; do
    n="${e%%:*}"
    [ "${e#*:}" = "$1" ] && selected "$n" && out="${out:+$out,}$n"
  done
  echo "$out"
}

HAS_GNU=1
stat -c '%a' package.json >/dev/null 2>&1 || HAS_GNU=0
[ "${BASH_VERSINFO[0]}" -ge 4 ] || HAS_GNU=0
HAS_DOCKER=0
command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1 && HAS_DOCKER=1

# Four suites need $IMG and each discovers its absence on its own, which is
# four identical failures and no idea what to do about them. Say it once,
# up front, and say the actionable thing.
NEEDS_IMG=1
[ "$MODE" != all ] && [ -z "$(selected_on host)$(selected_on both)" ] && NEEDS_IMG=0
if [ "$HAS_DOCKER" -eq 1 ] && [ "$NEEDS_IMG" -eq 1 ] && ! docker image inspect "$IMG" >/dev/null 2>&1; then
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
# A targeted run writes beside the full one, never over it: the other half
# reads $SIDE.log back as proof of a FULL pass.
LOG="$RESULTS/$SIDE.log"
[ "$MODE" != all ] && LOG="$RESULTS/$SIDE-targeted.log"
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
P_PID=(); P_LABEL=(); P_DIR=()     # the suites started in parallel
T0=$SECONDS

run() {                    # run <suite> <label> <condition> <why-not> <cmd...>
  local id="$1" label="$2" cond="$3" why="$4"; shift 4
  selected "$id" || return 0
  if [ "$cond" -eq 0 ]; then
    SKIPPED+=("$label - $why")
    return 0
  fi
  # Targeted: a container-side suite runs in the background, in a TMPDIR of
  # its own (under the current one, so the nested-daemon rule above holds).
  if [ "$MODE" != all ] && [ "$(side_of "$id")" = container ]; then
    local d
    d="$(mktemp -d "${TMPDIR:-/tmp}/run-all-$id.XXXXXX")"
    ( export TMPDIR="$d/tmp"; mkdir -p "$TMPDIR"; s=$SECONDS
      "$@" > "$d/out" 2>&1; rc=$?
      echo "$((SECONDS - s))" > "$d/secs"; exit $rc ) &
    P_PID+=($!); P_LABEL+=("$label"); P_DIR+=("$d")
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

# The parallel suites, waited for and printed whole, in the order they started.
collect() {
  local i rc
  [ "${#P_PID[@]}" -eq 0 ] && return 0
  for i in "${!P_PID[@]}"; do
    wait "${P_PID[$i]}"; rc=$?
    echo
    echo "┌── ${P_LABEL[$i]}"
    cat "${P_DIR[$i]}/out"
    if [ "$rc" -eq 0 ]; then
      RAN+=("${P_LABEL[$i]}")
      echo "└── ${P_LABEL[$i]} ($(cat "${P_DIR[$i]}/secs" 2>/dev/null)s)"
      rm -rf "${P_DIR[$i]}"
    else
      BROKEN+=("${P_LABEL[$i]}")
      echo "└── ${P_LABEL[$i]} ($(cat "${P_DIR[$i]}/secs" 2>/dev/null)s, rc $rc, kept: ${P_DIR[$i]})"
    fi
  done
}

echo "═══════════════════════════════════════════════════"
echo " base image - suites"
echo "   side   : $([ -f /.dockerenv ] && echo 'container' || echo 'host') / $(uname -s) $(uname -m)"
echo "   image  : $IMG"
case "$MODE" in
  changed) echo "   scope  : the files changed since $BASE" ;;
  suites)  echo "   scope  : --suites $ONLY" ;;
esac
echo "═══════════════════════════════════════════════════"
if [ "$MODE" = changed ]; then
  cat "$WHY"; rm -f "$WHY"
  [ "$SELECTED" = ",," ] && echo "  -> no suite to run"
fi

run "conf" "conf (the shared .txt line format)" "$HAS_GNU" \
    "needs bash 4 -> run it in the container" \
    bash test/conf.test.sh

run "manifest" "manifest (tree = COPY manifest)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/manifest.test.sh

run "firewall" "firewall (parse, split, bake, fastpath, reload, addons)" "$HAS_GNU" \
    "needs GNU coreutils -> run it in the container" \
    bash test/run-firewall-suites.sh

# The patch toolkit's contract, driven with probe patchers against a throwaway
# extension dir — this repo ships no patcher of its own. The baked half (the
# toolkit really in the image, pristine copies, nothing live) is in the image
# and extend suites.
run "toolkit" "toolkit (PATCH_DIR, selection, refusals)" "$HAS_GNU" \
    "needs bash 4 -> run it in the container" \
    bash test/toolkit.test.sh

# The account switch, against a fake HOME (never the real creds volume),
# including v1.9.4's sync-creds read back from git on the new layout.
run "claude-account" "claude-account (switch, slots, 1.9.x layout)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/claude-account.test.sh

# The token-propagation daemon, its launcher, the sync-creds lock and the
# StopFailure hook, on fake HOMEs. Its inotify cases skip without inotifywait
# (this devcontainer on a pre-1.10 image) and run in the replay inside $IMG.
run "creds-watch" "creds-watch (inotify/poll sync, slot switch, lock, StopFailure)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/creds-watch.test.sh

# The login keeper (every slot refreshed before its token ends, under the
# sync-creds lock), its launcher and `claude-account keeper`, on fake HOMEs,
# with a stub `claude` that rotates refresh tokens as upstream does.
run "creds-keeper" "creds-keeper (refresh once, recover, never blank, dry-run, lock)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/creds-keeper.test.sh

# The VS Code server logs mirror (the loop, its prune, its singleton) and the
# post-start launcher that reads the opt-in from .env, on a tmp tree.
run "vscode-logs-mirror" "vscode-logs-mirror (rsync pass, prune, singleton, hook 58)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/vscode-logs-mirror.test.sh

# The two session signals, against the BAKED skills rather than a project's
# copy of them. It needs GNU `date -d` for its relative fixtures, plus node and
# jq, which is why it sits with the GNU-gated half.
run "session-signals" "session-signals (rollout-debt + session-gap)" "$HAS_GNU" \
    "needs GNU date + bash 4 -> run it in the container" \
    bash test/session-signals.test.sh

# The disk sweep, against a scratch /tmp, CLAUDE_TMP and ~/.claude — never the
# real ones. It needs /proc (open-file check) and GNU touch -d for its fixtures.
run "devc-sweep" "devc-sweep (tmp, session scratch, transcript archive)" "$HAS_GNU" \
    "needs GNU coreutils + /proc -> run it in the container" \
    bash test/devc-sweep.test.sh

# The session sleep wrapper, against a fake CLI speaking stream-json. It needs
# /proc to tell a stopped CLI from a running one.
run "session-hibernate" "session-hibernate (sleep, wake, keep-awake rules, low memory)" "$HAS_GNU" \
    "needs /proc -> run it in the container" \
    bash test/session-hibernate.test.sh

# The model router against a mock Ollama and a mock Anthropic (plain, and TLS
# behind a CONNECT proxy), its supervisor and post-start.d/87, on a tmp
# CLAUDE_CONFIG_DIR. Needs openssl for the mock CA, curl and jq.
run "ll-router" "ll-router (routing, token strip, thinking strip, streaming, status, supervisor, hook 87)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/ll-router.test.sh

# The agent browser's control channel: the container command, the host and
# sidecar supervisors against a fake Chromium, then the proxy's node tests.
run "agent-browser" "agent-browser (channel, routing, supervisors, proxy policy)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 + node -> run it in the container" \
    bash test/agent-browser.test.sh

# The PreToolUse hook that keeps `git worktree add` under .claude/worktrees/,
# fed fabricated payloads against a throwaway repository.
run "worktree-guard" "worktree-guard (git worktree add location)" 1 "" \
    bash test/worktree-guard.test.sh

# The two memory volumes: seed, links, the rw/ro/off switch, mirror, restore,
# per-repository autoMemoryDirectory. Throwaway trees, git and python3 only.
run "claude-general" "claude-general (general level + auto-memory volume: seed, link, switch, restore)" "$HAS_GNU" \
    "needs GNU coreutils + bash 4 -> run it in the container" \
    bash test/claude-general.test.sh

# The general level's write guard and its monthly sort, spawned as Claude
# Code does on throwaway trees. node only.
run "scope-guard" "scope-guard (general-level write guard + monthly memory sort)" 1 "" \
    bash test/scope-guard.test.sh

# The selection behind --changed: test/suites.map read by select-suites.sh,
# and the check that no suite is missing from it.
run "suite-map" "suite-map (--changed selection, every suite in the map)" 1 "" \
    bash test/suite-map.test.sh

# `notify send`, the real binary on a throwaway queue directory.
run "notify-cli" "notify-cli (notify send: exact queue line, refusals)" 1 "" \
    bash test/notify-cli.test.sh

# Self-dispatching: layer 1 here, layer 2 on the host. Always worth calling.
run "overlay" "overlay (skills/hooks: add, replace, disable)" 1 "" \
    bash test/overlay.test.sh

run "image" "image (layout, labels, live firewall, project bake)" "$HAS_DOCKER" \
    "needs Docker -> run it on the host" \
    bash test/run-image-suites.sh

# The packet-filter half of the firewall contract: opening a host port opens
# THAT PORT, not the host. Spawns a sibling container and two host mini-servers
# and measures all four endpoints through the live ruleset. Separate from the
# image suites because it builds its own network topology.
run "port-gate-basic" "port-gate basic (E2E: reload + host/sibling port contract)" "$HAS_DOCKER" \
    "needs Docker -> run it on the host" \
    bash test/reload-basic-isolated.sh

# Same port contract, plus the L7 layer that only exists in strict. The packet
# filter is mode-independent by construction, so this is the measurement that
# turns that reading of the code into a fact.
run "port-gate-strict" "port-gate strict (E2E: reload + L7 + host/sibling port contract)" "$HAS_DOCKER" \
    "needs Docker -> run it on the host" \
    bash test/reload-strict-isolated.sh

# The agent browser's proxy in front of a real Chromium: the sidecar image
# built and run on the daemon, visual-loop's cdp.mjs driven through the proxy.
run "agent-browser-live" "agent-browser-live (sidecar image, proxy and cdp.mjs against a real Chromium)" "$HAS_DOCKER" \
    "needs Docker -> run it on the host (or against dind)" \
    bash test/agent-browser-live.sh

# Level 2 of the extension contract. Builds an image FROM the one under test,
# so it has no unit half: a directory is not a layer.
run "extend" "extend (level 2: hook, skill, firewall from an extending Dockerfile)" "$HAS_DOCKER" \
    "needs Docker -> run it on the host" \
    bash test/extend.test.sh

# --- The container half, driven from the host -------------------------------
# It needs bash 4 and GNU coreutils, which the Mac does not have - but the
# image under test does. So replay it INSIDE a throwaway container of that
# image, and never in the dogfood devcontainer: that one runs a DIFFERENT
# image and would test the wrong binary. Result: on the host, a single
# command covers both halves and nothing needs to be started first.
# A targeted run replays only its selected container-side suites (overlay,
# on both sides, included: its layer 1 needs the image's bash 4).
INNER_ARGS=(--no-inner)
if [ "$MODE" != all ]; then
  INNER_SEL="$(selected_on container)"
  B="$(selected_on both)"; INNER_SEL="${INNER_SEL}${B:+${INNER_SEL:+,}$B}"
  INNER_ARGS+=(--suites "$INNER_SEL")
  [ -z "$INNER_SEL" ] && INNER=0
fi
if [ "$HAS_DOCKER" -eq 1 ] && [ "$INNER" -eq 1 ]; then
  MODE_SAVED=$MODE; MODE=all
  run "container-half" "container half (run INSIDE $IMG)" 1 "" \
      docker run --rm -v "$REPO:/repo" -w /repo "$IMG" bash test/run-all.sh "${INNER_ARGS[@]}"
  MODE=$MODE_SAVED
fi

collect

echo
echo "═══════════════════════════════════════════════════"
for l in "${RAN[@]:-}";     do [ -n "$l" ] && echo "  ✔ $l"; done
for l in "${BROKEN[@]:-}";  do [ -n "$l" ] && echo "  ✘ $l"; done
for l in "${SKIPPED[@]:-}"; do [ -n "$l" ] && echo "  – $l"; done
echo "  took $((SECONDS - T0))s"
echo "═══════════════════════════════════════════════════"

# Machine-readable trailer - this is what the other half reads back.
SCOPE=all
case "$MODE" in changed) SCOPE="changed:$BASE" ;; suites) SCOPE="suites:$ONLY" ;; esac
echo "## VERDICT side=$SIDE ran=${#RAN[@]} broken=${#BROKEN[@]} skipped=${#SKIPPED[@]} scope=$SCOPE date=$(date '+%Y-%m-%d %H:%M:%S')"

# A targeted run claims nothing about coverage: it says what it ran and what
# the other side still owes for this change, then stops.
if [ "$MODE" != all ]; then
  OWED=""
  for l in "${SKIPPED[@]:-}"; do [ -n "$l" ] && OWED="${OWED:+$OWED, }${l%% (*}"; done
  echo
  echo "-> TARGETED RUN ($SCOPE): ${#RAN[@]} suite(s) ran, ${#BROKEN[@]} failed. Not a full pass:"
  echo "   wtf image release-check plays the same selection; --full plays every suite."
  # On the host the container suites are replayed inside the image; what the
  # container skips is what the host owes.
  if [ -n "$OWED" ] && [ "$SIDE" = container ]; then
    echo "   The host still owes: $OWED"
    if [ "$MODE" = changed ]; then
      echo "   on the Mac: wtf image test --changed $BASE"
    else
      echo "   on the Mac: wtf image test --suites $ONLY"
    fi
  fi
  echo
  echo "Output written to: packages/devcontainer-sandbox/test/results/$SIDE-targeted.log"
  exec 1>&- 2>&-
  wait
  [ "${#BROKEN[@]}" -eq 0 ]
  exit
fi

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
