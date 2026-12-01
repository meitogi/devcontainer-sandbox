#!/usr/bin/env bash
# @name ll-router
# @phase post-start
# @required false
# @description Start the model router (bin/ll-router, supervised, one per container) so one Claude Code session can switch between Claude models and the Ollama models of LL_HOST:LL_PORT. Opt-in : runs only with LL_ROUTER=1 in .devcontainer/.env (read from the file, so a Reopen is enough). Once it listens, the supervisor points ~/.claude/settings.json env.ANTHROPIC_BASE_URL at it ; when it stops or gives up, that key is removed again. Disabled : a leftover pointing of the router's own is removed, nothing else is touched. Log: /tmp/ll-router.log.

set -eE

PIDFILE="${LL_ROUTER_PIDFILE:-/tmp/ll-router.pid}"
LOG="${LL_ROUTER_LOG:-/tmp/ll-router.log}"
ENV_FILE="${DEVC_ENV_FILE:-/workspace/.devcontainer/.env}"
BIN=$(command -v ll-router 2>/dev/null || true)

# The last active KEY=value line of .env, quotes and trailing blanks dropped.
env_val() {
  sed -n "s/^$1=//p" "$ENV_FILE" 2>/dev/null | tail -n 1 | sed -E 's/[[:space:]]+$//; s/^"(.*)"$/\1/; s/^'"'"'(.*)'"'"'$/\1/'
}

# A supervisor holds a flock on its pidfile for its whole life.
running() { [ -f "$PIDFILE" ] && ! flock -n "$PIDFILE" true 2>/dev/null; }

stop_and_unpoint() {
  if running; then
    kill "$(cat "$PIDFILE")" 2>/dev/null || true    # its TERM handler un-points
    for _ in $(seq 50); do running || break; sleep 0.1; done
  fi
  [ -n "$BIN" ] && "$BIN" unpoint >>"$LOG" 2>&1 || true
}

# From the file, not the environment : compose's env_file is read at container
# create only, and this key is flipped between Reopens.
if [ "$(env_val LL_ROUTER)" != 1 ]; then
  stop_and_unpoint
  echo "ll-router skipped (LL_ROUTER=1 not in .env)"; exit 0
fi
if grep -qE '^ANTHROPIC_BASE_URL=' "$ENV_FILE" 2>/dev/null; then
  stop_and_unpoint
  echo "⚠ ll-router not started: ANTHROPIC_BASE_URL is set in .env (local Ollama mode) — one or the other"; exit 0
fi
[ -n "$BIN" ] || { echo "⚠ ll-router not installed — skipping."; exit 0; }
if running; then
  echo "✓ ll-router already running (pid $(cat "$PIDFILE" 2>/dev/null)) — a config change needs a container restart"; exit 0
fi

for k in LL_ROUTER_PORT LL_HOST LL_PORT LL_MAX_MEMORY_GB LL_MODEL_GB; do
  v=$(env_val "$k")
  [ -n "$v" ] && export "$k=$v"
done
export LL_ROUTER_LOG="$LOG"

# Strict mode : the upstream to api.anthropic.com goes through mitmproxy. Its
# variables live in /etc/profile.d, which a lifecycle fragment does not source.
if [ -z "${HTTPS_PROXY:-}${https_proxy:-}" ] && [ -r /etc/profile.d/devcontainer-proxy.sh ]; then
  # shellcheck disable=SC1091
  . /etc/profile.d/devcontainer-proxy.sh
  export HTTP_PROXY HTTPS_PROXY NO_PROXY 2>/dev/null || true
fi
if [ -z "${SSL_CERT_FILE:-}" ] && [ -f /var/lib/mitmproxy/mitmproxy-ca-cert.pem ]; then
  export SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
fi

# Every fd redirected: devc-hook waits for EOF on this fragment's stdout, so a
# daemon still holding it would hang the post-start phase. 3 (devc-hook's saved
# terminal) and 19 (its xtrace under DEBUG=1) are closed too: no use to a daemon.
setsid nohup "$BIN" supervise </dev/null >>"$LOG" 2>&1 3>&- 19>&- &
echo "✓ ll-router started (127.0.0.1:${LL_ROUTER_PORT:-25010} → Ollama ${LL_HOST:-host.docker.internal}:${LL_PORT:-11435}, log $LOG)"
