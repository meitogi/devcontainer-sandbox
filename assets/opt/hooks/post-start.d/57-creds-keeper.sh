#!/usr/bin/env bash
# @name creds-keeper
# @phase post-start
# @required false
# @description Start the creds-keeper daemon (detached, one per container) so every account slot on the shared creds volume is refreshed well before its token ends, once for all containers. Opt-in: runs only with CREDS_KEEPER=1 (in the environment or .devcontainer/.env), and is skipped when the shared creds volume is absent and in local Ollama mode. Log: /tmp/creds-keeper.log.

set -eE

SHARED_DIR="${SHARED_DIR:-/home/node/.claude-creds}"
ENV_FILE="${DEVC_ENV_FILE:-/workspace/.devcontainer/.env}"
export CREDS_KEEPER_PIDFILE="${CREDS_KEEPER_PIDFILE:-/tmp/creds-keeper.pid}"
export CREDS_KEEPER_LOG="${CREDS_KEEPER_LOG:-/tmp/creds-keeper.log}"

# Opt-in, so a project that says nothing starts no daemon (as before 1.18).
# Read from the environment, else from the file, so a Reopen is enough.
KEEP="${CREDS_KEEPER:-$(sed -n 's/^CREDS_KEEPER=//p' "$ENV_FILE" 2>/dev/null | tail -n 1 | tr -d "\"' \t\r")}"
if [ "$KEEP" != 1 ]; then
  echo "creds-keeper off (opt-in: CREDS_KEEPER=1 in .devcontainer/.env)"; exit 0
fi
if [ ! -d "$SHARED_DIR" ]; then
  echo "creds-keeper skipped (no shared creds volume at $SHARED_DIR)"; exit 0
fi
if grep -qE '^ANTHROPIC_BASE_URL=http://ollama\.(internal|local)' "$ENV_FILE" 2>/dev/null; then
  echo "creds-keeper skipped (local Ollama mode)"; exit 0
fi
BIN=$(command -v creds-keeper 2>/dev/null) || { echo "⚠ creds-keeper not installed — skipping."; exit 0; }

# A slot that needs a login again is said through the image's notifier, when it is there.
if [ -z "${CREDS_KEEPER_NOTIFY:-}" ] && command -v notify >/dev/null 2>&1; then
  export CREDS_KEEPER_NOTIFY="notify send"
fi

# `start` detaches the daemon itself (its own session, every fd closed or sent
# to the log), so devc-hook's wait for EOF on this fragment's stdout ends here.
SHARED_DIR="$SHARED_DIR" "$BIN" start 3>&- 19>&-
