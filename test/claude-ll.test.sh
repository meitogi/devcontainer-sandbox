#!/usr/bin/env bash
# Tests for bin/claude-ll (Claude Code on a local Ollama model, in its own
# profile : env, profile settings, the pre-launch unload question, fits false).
# Standalone — no root, no network, no Docker, no real token.
# Usage: bash test/claude-ll.test.sh
#
# Two mocks, one python script : a mock Ollama (native /api/*) and a mock
# router (GET /ll/status). The "claude" it would launch is a stub that records
# its argv and the env it received — the assertions read what ARRIVED at the
# fake claude, never what claude-ll says it would send. Profile and config dir
# live in a tmp dir ; the real ~/.claude-ll is never read or written.

set -uo pipefail

THIS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$THIS_DIR/.." && pwd)"
CL="$REPO/bin/claude-ll"

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ✔ $1"; }
ko()   { FAIL=$((FAIL+1)); echo "  ❌ $1"; echo "      expected: $3"; echo "      actual:   $2"; }
eq()   { [ "$2" = "$3" ] && ok "$1" || ko "$1" "$2" "$3"; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) ko "$1" "$2" "contains: $3" ;; esac; }
hasnt(){ case "$2" in *"$3"*) ko "$1" "$2" "does not contain: $3" ;; *) ok "$1" ;; esac; }

for t in jq python3; do
  command -v "$t" >/dev/null || { echo "❌ $t missing — this suite needs it"; exit 1; }
done

# Under /tmp whatever TMPDIR says.
W=$(mktemp -d /tmp/claude-ll-test.XXXXXX) && [ -d "$W" ] || { echo "mktemp failed" >&2; exit 2; }
cleanup() {
  local f
  for f in "$W"/*.pid; do [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null; done
  pkill -f "$W" 2>/dev/null
  sleep 0.2
  rm -rf "$W"
}
trap cleanup EXIT

export TZ=UTC
unset LL_HOST LL_PORT LL_ROUTER_PORT LL_MAX_MEMORY_GB LL_MODEL_GB LL_MODEL CLAUDE_LL_PROFILE \
      CLAUDE_LL_CLAUDE CLAUDE_LL_TIMEOUT ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN \
      CLAUDE_CONFIG_DIR CLAUDE_CODE_MAX_CONTEXT_TOKENS

free_port() { python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])'; }
wait_port() { for _ in $(seq 100); do (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null && return 0; sleep 0.05; done; return 1; }

# ------------------------------------------------------------------ the mocks
cat > "$W/mock.py" <<'PY'
import http.server, json, os, sys
role, port, state_file, log_file = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
def state():
    try: return json.load(open(state_file))
    except Exception: return {}
def js(h, code, obj):
    b = json.dumps(obj).encode()
    h.send_response(code); h.send_header("content-type", "application/json")
    h.send_header("content-length", str(len(b))); h.end_headers(); h.wfile.write(b)
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def log_request(self, *a): pass
    def do_GET(self):  self.go(b"")
    def do_POST(self): self.go(self.rfile.read(int(self.headers.get("content-length") or 0)))
    def go(self, body):
        with open(log_file, "a") as f:
            f.write(json.dumps({"pid": os.getpid(), "method": self.command, "path": self.path,
                                "body": body.decode("utf-8", "replace")}) + "\n")
        st = state()
        if role == "ollama":
            if st.get("down"): return js(self, 503, {"error": "down"})
            if self.path == "/api/tags": return js(self, 200, {"models": st.get("tags", [])})
            if self.path == "/api/ps":   return js(self, 200, {"models": st.get("ps", [])})
            if self.path == "/api/show":
                m = json.loads(body)["model"]
                return js(self, 200, {"parameters": "num_ctx %d\nstop \"x\"" % st.get("ctx", {}).get(m, 0) if st.get("ctx", {}).get(m) else ""})
            return js(self, 404, {"error": "no"})
        if self.path == "/ll/status": return js(self, 200, st.get("status", {}))
        return js(self, 404, {"error": "no"})
class S(http.server.ThreadingHTTPServer):
    daemon_threads = True
S(("127.0.0.1", port), H).serve_forever()
PY

# A bin/ of our own, first on PATH, holding the fake `claude` : otherwise a
# `claude` shim on this machine's PATH (the personal claude-ll npx alias) runs.
mkdir -p "$W/bin"
cat > "$W/bin/claude" <<'PY'
#!/bin/sh
exec python3 - "$@" <<'ENDPY'
import json, os, sys
keep = ("CLAUDE_CONFIG_DIR", "ANTHROPIC_BASE_URL", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_MODEL",
        "ANTHROPIC_DEFAULT_OPUS_MODEL", "ANTHROPIC_DEFAULT_SONNET_MODEL", "ANTHROPIC_DEFAULT_HAIKU_MODEL",
        "CLAUDE_CODE_SUBAGENT_MODEL", "CLAUDE_CODE_MAX_CONTEXT_TOKENS")
with open(os.environ["FAKE_LOG"], "w") as f:
    f.write(json.dumps({"argv": sys.argv[1:], "env": {k: os.environ.get(k) for k in keep}}) + "\n")
sys.exit(3)
ENDPY
PY
chmod +x "$W/bin/claude"

GIB=$((1<<30))
OP=$(free_port); RP=$(free_port)
OST="$W/ollama.json"; RST="$W/router.json"; OLOG="$W/ollama.log"
echo '{}' > "$RST"; : > "$OLOG"
# big (400 GiB, loaded) + qwen3:8b (5 GiB, not loaded) on a 480 GiB budget :
# loading qwen3:8b fits beside big ; loading huge (600 GiB) does not fit.
write_state() {   # $1 = jq filter applied to the base state
  jq -n --argjson g "$GIB" '{
    tags: [ {name:"big:latest", size:(400*$g)},
            {name:"qwen3:8b",   size:(5*$g)},
            {name:"huge:latest", size:(600*$g)} ],
    ps:   [ {name:"big:latest", size_vram:(3*$g), expires_at:"2319-01-01T00:00:00Z"} ],
    ctx:  {"big:latest":131072, "qwen3:8b":40960} } | '"${1:-.}" > "$OST"
}
write_state
python3 "$W/mock.py" ollama "$OP" "$OST" "$OLOG" & echo $! > "$W/mock-ollama.pid"
python3 "$W/mock.py" router "$RP" "$RST" "$W/router.log" & echo $! > "$W/mock-router.pid"
# python, not curl : curl honours a proxy variable and would "reach" the old router.
wait_for_ping() { for _ in $(seq 100); do python3 -c 'import socket,sys;socket.create_connection(("127.0.0.1",int(sys.argv[1])),0.2)' "$1" 2>/dev/null && return 0; sleep 0.05; done; return 1; }
wait_port "$OP" && wait_for_ping "$RP" || { echo "❌ mocks did not start"; exit 1; }

# claude-ll with the mocks' env. stdin : /dev/null unless a caller pipes.
# The router must be read on a port of its own : claude-ll fixes LL_ROUTER_PORT
# when it loads, and a later LL_ROUTER_PORT=… in the command's ENVIRONMENT can
# be replaced by an earlier key (here CLENV's, on the dead first router) — the
# run would then read the dead one. So it goes in CLENV's own env list, last.
CLENV=(env LL_HOST=127.0.0.1 LL_PORT="$OP" LL_MAX_MEMORY_GB=480 \
       CLAUDE_LL_PROFILE="$W/profile" CLAUDE_LL_CLAUDE=claude \
       CLAUDE_LL_TIMEOUT=2 FAKE_LOG="$W/fake.log" PATH="$W/bin:$PATH" LL_ROUTER_PORT="$RP")
run() { "${CLENV[@]}" "$CL" "$@" </dev/null 2>"$W/err"; _rc=$?; ERRTXT=$(cat "$W/err"); return $_rc; }
ran() { [ -f "$W/fake.log" ]; }

# ------------------------------------------------------------------ models list
echo "— models —"
OUT=$("${CLENV[@]}" "$CL" models 2>/dev/null) </dev/null
has "models lists the installed models" "$OUT" "qwen3:8b"
has "  with sizes" "$OUT" "400.0 GiB"
has "  marking the loaded one" "$OUT" "big:latest	400.0 GiB	loaded"

# ------------------------------------------------------------------ no unload : launches straight
echo "— the env and the profile —"
rm -f "$W/fake.log"
run --model qwen3:8b
eq "an installed model with nothing to unload launches claude" "$?" "3"
eq "  at the configured claude" "$(ran && echo yes)" "yes"
eq "  as argv 0 with no extra args" "$(jq -c .argv "$W/fake.log")" "[]"
eq "  CLAUDE_CONFIG_DIR is the profile" "$(jq -r .env.CLAUDE_CONFIG_DIR "$W/fake.log")" "$W/profile"
eq "  ANTHROPIC_BASE_URL is the tunnel address" "$(jq -r .env.ANTHROPIC_BASE_URL "$W/fake.log")" "http://127.0.0.1:$OP"
eq "  ANTHROPIC_AUTH_TOKEN is the placeholder" "$(jq -r .env.ANTHROPIC_AUTH_TOKEN "$W/fake.log")" "claude-ll"
eq "  the model reaches every model slot" \
   "$(jq -r '[.env.ANTHROPIC_MODEL,.env.ANTHROPIC_DEFAULT_OPUS_MODEL,.env.ANTHROPIC_DEFAULT_SONNET_MODEL,.env.ANTHROPIC_DEFAULT_HAIKU_MODEL,.env.CLAUDE_CODE_SUBAGENT_MODEL] | unique | join(",")' "$W/fake.log")" "qwen3:8b"
eq "  the context comes from num_ctx (/api/show)" "$(jq -r .env.CLAUDE_CODE_MAX_CONTEXT_TOKENS "$W/fake.log")" "40960"
rm -f "$W/fake.log"
run --model big
eq "  --model big resolves to big:latest for /api/show" "$(jq -r 'select(.path=="/api/show") | .body | fromjson | .model' "$OLOG" | tail -n 1)" "big:latest"
hasnt "  a loaded model launches with no question" "$ERRTXT" "unloads"
eq "  and with no fits warning" "$(grep -c 'does not fit' "$W/err")" "0"
eq "  the profile's settings.json carries the pointing" \
   "$(jq -r .env.ANTHROPIC_BASE_URL "$W/profile/settings.json")" "http://127.0.0.1:$OP"
eq "  and the token, which gateway discovery needs" "$(jq -r .env.ANTHROPIC_AUTH_TOKEN "$W/profile/settings.json")" "claude-ll"
eq "  and a sandboxed, acceptEdits session" "$(jq -c '[.permissions.defaultMode,.sandbox.enabled,.sandbox.autoAllowBashIfSandboxed]' "$W/profile/settings.json")" '["acceptEdits",true,true]'
echo '{"env":{"ANTHROPIC_BASE_URL":"http://127.0.0.1:1"},"x":1}' > "$W/profile/settings.json"; chmod 444 "$W/profile/settings.json"
run --model qwen3:8b
eq "an existing settings.json keeps its other keys" "$(jq -r .x "$W/profile/settings.json")" "1"
eq "  and its base URL is left alone" "$(jq -r .env.ANTHROPIC_BASE_URL "$W/profile/settings.json")" "http://127.0.0.1:1"
eq "  the env still points at the tunnel" "$(jq -r .env.ANTHROPIC_BASE_URL "$W/fake.log")" "http://127.0.0.1:$OP"
chmod 644 "$W/profile/settings.json"; rm -f "$W/profile/settings.json"
"${CLENV[@]}" "$CL" --print-env --model qwen3:8b </dev/null 2>/dev/null >"$W/env.txt"
eq "--print-env names the config dir" "$(grep -c "^CLAUDE_CONFIG_DIR=$W/profile$" "$W/env.txt")" "1"
rm -f "$W/fake.log"
"${CLENV[@]}" "$CL" --model qwen3:8b -- --resume </dev/null 2>/dev/null
eq "args after -- go to claude untouched" "$(jq -c .argv "$W/fake.log")" '["--resume"]'
LL_MODEL=big "${CLENV[@]}" "$CL" </dev/null 2>/dev/null
eq "LL_MODEL is --model's default" "$(jq -r .env.ANTHROPIC_MODEL "$W/fake.log")" "big"

# ------------------------------------------------------------------ the unload question
echo "— the unload question —"
# mid : 300 GiB loaded, so qwen3:8b + small would push past 480 and evict mid.
write_state '.tags += [{name:"mid:latest", size:(100*$g)}] | .ps += [{name:"mid:latest", size_vram:(3*$g), expires_at:"2320-01-01T00:00:00Z"}]'
rm -f "$W/fake.log"
run --model qwen3:8b
eq "non-interactive stdin does not hang and refuses (exit 1)" "$?" "1"
eq "  claude was not started" "$(ran && echo yes || echo no)" "no"
has "  it names the model that would be unloaded" "$ERRTXT" "unloads big:latest"
has "  with its footprint" "$ERRTXT" "400.0 GiB"
has "  and says the refusal" "$ERRTXT" "refusing"
run --yes --model qwen3:8b
eq "--yes accepts non-interactively" "$?" "3"
eq "  claude started" "$(ran && echo yes || echo no)" "yes"
has "  the question was still shown" "$ERRTXT" "unloads"
echo n | "${CLENV[@]}" "$CL" --model qwen3:8b 2>"$W/err"
eq "an interactive 'n' refuses (exit 1)" "$?" "1"
# The unloaded model is the soonest-expiring idle one : big (2319) before mid (2320).
has "  eviction order : soonest expiry first" "$(echo n | "${CLENV[@]}" "$CL" --model qwen3:8b 2>&1 >/dev/null | grep unloads)" "unloads big:latest"
echo y | "${CLENV[@]}" "$CL" --model qwen3:8b 2>"$W/err"
eq "an interactive 'y' launches" "$?" "3"

# ------------------------------------------------------------------ fits false
echo "— a model larger than the budget —"
rm -f "$W/fake.log"
run --model huge
eq "a model bigger than the budget refuses without --yes" "$?" "1"
has "  and says it does not fit the budget" "$ERRTXT" "does not fit"
has "  naming the model and its size" "$ERRTXT" "huge"
has "  and every loaded model it would evict" "$ERRTXT" "big:latest"
run --yes --model huge
eq "  --yes launches it anyway" "$?" "3"
run --model nope
eq "a model not installed is refused" "$?" "1"
has "  and says so, with how to list" "$ERRTXT" "not installed"
has "  and how to pick" "$ERRTXT" "claude-ll models"
rm -f "$W/fake.log"; run
eq "no model is refused (exit 2)" "$?" "2"
eq "  claude not started" "$(ran && echo yes || echo no)" "no"

# ------------------------------------------------------------------ router off / second source
echo "— the router as a second source —"
R1PID=$(cat "$W/mock-router.pid"); kill "$R1PID" 2>/dev/null; wait "$R1PID" 2>/dev/null; rm -f "$W/mock-router.pid"
rm -f "$W/fake.log"
# Router off : a port nothing listens on, in place of the last key.
NOPORT=$(free_port)
ROUTER_OFF=("${CLENV[@]}"); ROUTER_OFF[-1]="LL_ROUTER_PORT=$NOPORT"
"${ROUTER_OFF[@]}" "$CL" --yes --model qwen3:8b </dev/null 2>"$W/err"
eq "router off : the launch still happens" "$?" "3"
has "  the unload question came from Ollama direct" "$(cat "$W/err")" "unloads big:latest"
# A fresh router on a fresh port (the old one is dead : a stray holder must not answer).
RP2=$(free_port)
jq -n '{status: {ollama:{url:"http://10.0.0.9:11500", reachable:true}, models:[{name:"ghost:latest"}], loaded:[], inflight:[], budget_gib:480}}' > "$RST"
python3 "$W/mock.py" router "$RP2" "$RST" "$W/router2.log" & echo $! > "$W/mock-router.pid"
wait_for_ping "$RP2"
rm -f "$W/fake.log"
ROUTER2=("${CLENV[@]}"); ROUTER2[-1]="LL_ROUTER_PORT=$RP2"
"${ROUTER2[@]}" "$CL" --model ghost </dev/null 2>"$W/err"
eq "a model only the router lists is still 'not installed'" "$?" "1"
has "  but the message names the router" "$(cat "$W/err")" "the router lists it"
has "  with that Ollama's URL" "$(cat "$W/err")" "http://10.0.0.9:11500"
eq "  the router mock was asked for /ll/status" "$(grep -c '"/ll/status"' "$W/router2.log")" "1"

# ------------------------------------------------------------------ Ollama down
echo "— Ollama down —"
write_state '.down = true'
rm -f "$W/fake.log"
run --model qwen3:8b
eq "Ollama down is a clear failure, not a launch" "$?" "1"
has "  naming the address" "$ERRTXT" "127.0.0.1:$OP"
eq "  claude not started" "$(ran && echo yes || echo no)" "no"

echo
echo "claude-ll : $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
