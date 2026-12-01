#!/usr/bin/env bash
# Tests for bin/ll-router (the model router : Claude models to Anthropic
# untouched, every other model to Ollama without the subscription token), its
# /ll/status endpoint, its supervisor, and the launcher post-start.d/87-ll-router.sh.
# Standalone — no root, no network, no Docker, no real token.
# Usage: bash test/ll-router.test.sh
#
# Three mocks, one python script : a mock Ollama (native /api/* + the
# Anthropic-compatible /v1/messages), a mock Anthropic (plain HTTP, and a TLS
# one with its own CA reached through a CONNECT proxy — strict mode's shape).
# Every request a mock receives is logged as one JSON line, headers and body
# verbatim : the assertions read what ARRIVED, never what the router says it sent.
# settings.json lives in a tmp CLAUDE_CONFIG_DIR ; the real ~/.claude is never read.

set -uo pipefail

THIS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$THIS_DIR/.." && pwd)"
RT="$REPO/bin/ll-router"
HOOK87="$REPO/assets/opt/hooks/post-start.d/87-ll-router.sh"

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ✔ $1"; }
ko()   { FAIL=$((FAIL+1)); echo "  ❌ $1"; echo "      expected: $3"; echo "      actual:   $2"; }
eq()   { [ "$2" = "$3" ] && ok "$1" || ko "$1" "$2" "$3"; }

for t in jq curl python3 flock openssl; do
  command -v "$t" >/dev/null || { echo "❌ $t missing — this suite needs it"; exit 1; }
done

# Under /tmp whatever TMPDIR says : flock is a no-op on the workspace mount.
W=$(mktemp -d /tmp/ll-router-test.XXXXXX) && [ -d "$W" ] || { echo "mktemp failed" >&2; exit 2; }
cleanup() {
  local f
  for f in "$W"/*.pid; do [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null; done
  pkill -f "$W" 2>/dev/null
  sleep 0.2
  rm -rf "$W"
}
trap cleanup EXIT; [ -n "${KEEP:-}" ] && trap - EXIT

export TZ=UTC
unset HTTP_PROXY HTTPS_PROXY http_proxy https_proxy NO_PROXY no_proxy SSL_CERT_FILE REQUESTS_CA_BUNDLE \
      LL_ROUTER LL_ROUTER_PORT LL_HOST LL_PORT LL_MAX_MEMORY_GB LL_MODEL_GB LL_ANTHROPIC_URL
export CLAUDE_CONFIG_DIR="$W/claude"
mkdir -p "$CLAUDE_CONFIG_DIR"

free_port() { python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])'; }
wait_for() { for _ in $(seq 100); do eval "$1" && return 0; sleep 0.05; done; return 1; }
wait_port() { for _ in $(seq 100); do curl -s -o /dev/null "http://127.0.0.1:$1/" 2>/dev/null && return 0; (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null && return 0; sleep 0.05; done; return 1; }

# ------------------------------------------------------------------ the mocks
cat > "$W/mock.py" <<'PY'
import http.server, json, os, socket, ssl, sys, threading, time
role, port, state_file, log_file = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
def state():
    try: return json.load(open(state_file))
    except Exception: return {}
LOG = threading.Lock()
def rec(h, body):
    with LOG, open(log_file, "a") as f:
        f.write(json.dumps({"role": role, "method": h.command, "path": h.path,
            "headers": {k.lower(): v for k, v in h.headers.items()},
            "body": body.decode("utf-8", "replace")}) + "\n")
def sse(h, events, gap):
    h.send_response(200); h.send_header("content-type", "text/event-stream")
    h.send_header("transfer-encoding", "chunked"); h.end_headers()
    for i, ev in enumerate(events):
        if i: time.sleep(gap)
        data = ("event: %s\ndata: %s\n\n" % (ev["type"], json.dumps(ev))).encode()
        h.wfile.write(b"%x\r\n%s\r\n" % (len(data), data)); h.wfile.flush()
    h.wfile.write(b"0\r\n\r\n"); h.wfile.flush()
def js(h, code, obj):
    b = json.dumps(obj).encode()
    h.send_response(code); h.send_header("content-type", "application/json")
    h.send_header("content-length", str(len(b))); h.end_headers(); h.wfile.write(b)
EVENTS = [{"type": "message_start"}, {"type": "content_block_delta"}, {"type": "message_stop"}]
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_GET(self):  self.go(b"")
    def do_POST(self): self.go(self.rfile.read(int(self.headers.get("content-length") or 0)))
    def go(self, body):
        rec(self, body); st = state()
        if role == "ollama":
            if self.path == "/api/tags": return js(self, 200, {"models": st.get("tags", [])})
            if self.path == "/api/ps":   return js(self, 200, {"models": st.get("ps", [])})
            if self.path == "/api/show":
                m = json.loads(body)["model"]
                return js(self, 200, {"model_info": {"general.architecture": "x", "x.context_length": st.get("ctx", {}).get(m)}})
            if self.path.startswith("/v1/messages"):
                time.sleep(st.get("delay", 0))
                return sse(self, EVENTS, st.get("gap", 0))
            return js(self, 404, {"error": "no"})
        if self.path.startswith("/v1/messages") and b'"stream":true' in body.replace(b" ", b""):
            return sse(self, EVENTS, st.get("gap", 0))
        return js(self, 200, {"echo": self.path})
class S(http.server.ThreadingHTTPServer):
    daemon_threads = True
if role == "proxy":
    srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", port)); srv.listen(16)
    def pipe(a, b):
        try:
            while (d := a.recv(65536)): b.sendall(d)
        except OSError: pass
        finally:
            for s in (a, b):
                try: s.shutdown(socket.SHUT_RDWR)
                except OSError: pass
    def handle(c):
        req = b""
        while b"\r\n\r\n" not in req: req += c.recv(4096)
        line = req.split(b"\r\n")[0].decode()
        with LOG, open(log_file, "a") as f: f.write(json.dumps({"role": "proxy", "line": line}) + "\n")
        up = socket.create_connection(("127.0.0.1", state()["target"]))
        c.sendall(b"HTTP/1.1 200 Connection established\r\n\r\n")
        threading.Thread(target=pipe, args=(c, up), daemon=True).start(); pipe(up, c)
    while True:
        c, _ = srv.accept(); threading.Thread(target=handle, args=(c,), daemon=True).start()
srv = S(("127.0.0.1", port), H)
if role == "anthropic-tls":
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(sys.argv[5], sys.argv[6])
    srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
srv.serve_forever()
PY

# Streams a request through the router ; prints "<status> <first-event s> <total s> <events>".
cat > "$W/stream.py" <<'PY'
import http.client, json, sys, time
port, model = int(sys.argv[1]), sys.argv[2]
c = http.client.HTTPConnection("127.0.0.1", port, timeout=30)
t0 = time.time()
c.request("POST", "/v1/messages", body=json.dumps({"model": model, "stream": True, "messages": []}),
          headers={"content-type": "application/json"})
r = c.getresponse(); first = None; n = 0
while (ch := r.read1(65536)):
    if first is None: first = time.time() - t0
    n += ch.count(b"event: ")
print(r.status, "%.2f" % (first or -1), "%.2f" % (time.time() - t0), n)
PY

GIB=$((1<<30))
OP=$(free_port); AP=$(free_port); RP=$(free_port)
OST="$W/ollama.json"; AST="$W/anthropic.json"; OLOG="$W/ollama.log"; ALOG="$W/anthropic.log"
echo '{}' > "$AST"
write_ollama_state() {   # $1 = jq filter applied to the base state
  jq -n --argjson g "$GIB" '{
    tags: [ {name:"big:latest",   size:(400*$g), digest:"d-big"},
            {name:"mid:latest",   size:(100*$g), digest:"d-mid"},
            {name:"qwen3:8b",     size:(5*$g),   digest:"d-qwen"} ],
    ps:   [ {name:"big:latest", size_vram:(3*$g), expires_at:"2319-01-01T00:00:00Z"} ],
    ctx:  {"big:latest":131072, "mid:latest":32768, "qwen3:8b":40960} } | '"${1:-.}" > "$OST"
}
write_ollama_state
python3 "$W/mock.py" ollama "$OP" "$OST" "$OLOG" & echo $! > "$W/mock-ollama.pid"
python3 "$W/mock.py" anthropic "$AP" "$AST" "$ALOG" & echo $! > "$W/mock-anthropic.pid"
wait_port "$OP" && wait_port "$AP" || { echo "❌ mocks did not start"; exit 1; }

start_router() {   # extra env as args ; pid in $W/router.pid
  env LL_ROUTER_PORT="$RP" LL_HOST=127.0.0.1 LL_PORT="$OP" LL_ANTHROPIC_URL="http://127.0.0.1:$AP" \
      LL_STATUS_TTL=0.5 "$@" python3 "$RT" serve >>"$W/router.log" 2>&1 &
  echo $! > "$W/router.pid"
  wait_for 'curl -sf "http://127.0.0.1:$RP/ll/ping" >/dev/null' || { echo "❌ router did not start"; cat "$W/router.log"; exit 1; }
}
stop_router() { kill "$(cat "$W/router.pid")" 2>/dev/null; wait "$(cat "$W/router.pid")" 2>/dev/null; rm -f "$W/router.pid"; }

TOKEN="sk-ant-oat01-FAKE-SUBSCRIPTION-TOKEN-0123456789"
post() {   # $1 path, $2 body file ; prints the HTTP status, body in $W/out
  curl -s -o "$W/out" -w '%{http_code}' -X POST "http://127.0.0.1:$RP$1" \
    -H "Authorization: Bearer $TOKEN" -H "x-api-key: $TOKEN" -H 'anthropic-version: 2023-06-01' \
    -H 'anthropic-beta: oauth-2025-04-20,claude-code-20250219' -H 'content-type: application/json' \
    --data-binary @"$2"
}
last() { tail -n 1 "$1"; }

start_router

# ------------------------------------------------------------------ routing
echo "— routing by model —"
cat > "$W/claude.json" <<'J'
{"model":"claude-opus-5-5","max_tokens":10,"messages":[{"role":"user","content":"hi"}]}
J
: > "$ALOG"; : > "$OLOG"
eq "a claude-* model is answered by Anthropic" "$(post /v1/messages "$W/claude.json")" "200"
eq "  and reaches the Anthropic side" "$(jq -r .path "$ALOG")" "/v1/messages"
eq "  and never the Ollama side" "$(grep -c '"/v1/messages' "$OLOG")" "0"
eq "  with the body byte-for-byte" "$(last "$ALOG" | jq -j .body | sha256sum)" "$(sha256sum < "$W/claude.json")"
eq "  with Authorization untouched" "$(last "$ALOG" | jq -r '.headers.authorization')" "Bearer $TOKEN"
eq "  with x-api-key untouched" "$(last "$ALOG" | jq -r '.headers["x-api-key"]')" "$TOKEN"
eq "  with anthropic-beta untouched" "$(last "$ALOG" | jq -r '.headers["anthropic-beta"]')" "oauth-2025-04-20,claude-code-20250219"
eq "  with Host rewritten to the upstream" "$(last "$ALOG" | jq -r .headers.host)" "127.0.0.1:$AP"

sed 's/claude-opus-5-5/qwen3:8b/' "$W/claude.json" > "$W/local.json"
: > "$ALOG"; : > "$OLOG"
eq "a non-Claude model is answered by Ollama" "$(post /v1/messages "$W/local.json")" "200"
eq "  and reaches the Ollama side" "$(jq -r 'select(.path=="/v1/messages") | .path' "$OLOG")" "/v1/messages"
eq "  and never the Anthropic side" "$(wc -l < "$ALOG")" "0"
eq "  the body arrives intact" "$(jq -r 'select(.path=="/v1/messages") | .body' "$OLOG" | jq -c .)" "$(jq -c . "$W/local.json")"
eq "  without Authorization" "$(jq -r 'select(.path=="/v1/messages") | .headers | has("authorization")' "$OLOG")" "false"
eq "  without x-api-key" "$(jq -r 'select(.path=="/v1/messages") | .headers | has("x-api-key")' "$OLOG")" "false"
eq "  the token appears nowhere on the Ollama side" "$(grep -c "$TOKEN\|sk-ant" "$OLOG")" "0"

: > "$ALOG"; : > "$OLOG"
post /v1/messages/count_tokens "$W/local.json" >/dev/null
eq "count_tokens of a local model goes to Ollama" "$(jq -r .path "$OLOG")" "/v1/messages/count_tokens"
eq "  still without the token" "$(grep -c "$TOKEN" "$OLOG")" "0"
post /v1/messages/count_tokens "$W/claude.json" >/dev/null
eq "count_tokens of a Claude model goes to Anthropic" "$(jq -r .path "$ALOG")" "/v1/messages/count_tokens"

: > "$ALOG"
curl -s -o /dev/null -H "Authorization: Bearer $TOKEN" "http://127.0.0.1:$RP/v1/models?limit=5"
eq "any other path goes to Anthropic, query intact" "$(jq -r .path "$ALOG")" "/v1/models?limit=5"
eq "  with its token" "$(jq -r .headers.authorization "$ALOG")" "Bearer $TOKEN"
: > "$ALOG"
printf '{"messages":[]}' > "$W/nomodel.json"
post /v1/messages "$W/nomodel.json" >/dev/null
eq "a body with no model goes to Anthropic" "$(jq -r .path "$ALOG")" "/v1/messages"

: > "$OLOG"
curl -s -o /dev/null -X POST "http://127.0.0.1:$RP/v1/messages?x=1" -H 'Transfer-Encoding: chunked' \
  -H "AUTHORIZATION: Bearer $TOKEN" -H "authorization: Bearer $TOKEN" -H "X-Api-Key: $TOKEN" -H "x-api-key: $TOKEN" \
  -H 'content-type: application/json' --data-binary @"$W/local.json"
eq "chunked body + duplicate mixed-case auth headers : body intact on Ollama" \
   "$(jq -r 'select(.path=="/v1/messages?x=1") | .body' "$OLOG" | jq -c .)" "$(jq -c . "$W/local.json")"
eq "  and still no token there" "$(grep -c "$TOKEN" "$OLOG")" "0"
eq "malformed chunked framing gets a 400, not a dropped connection" "$(python3 - "$RP" <<'PY'
import socket, sys
s = socket.create_connection(("127.0.0.1", int(sys.argv[1])))
s.sendall(b"POST /v1/messages HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\n")
print(s.recv(100).split(b" ")[1].decode())
PY
)" "400"

# ------------------------------------------------------------------ thinking blocks
echo "— thinking blocks in the history —"
cat > "$W/hist.json" <<'J'
{"model":"MODEL","messages":[
 {"role":"user","content":"q1"},
 {"role":"assistant","content":[{"type":"thinking","thinking":"claude thinks","signature":"EqQBCkYIBxgCKkB"},{"type":"redacted_thinking","data":"EmwKAhgB"},{"type":"text","text":"a1"}]},
 {"role":"user","content":"q2"},
 {"role":"assistant","content":[{"type":"thinking","thinking":"qwen thinks"},{"type":"text","text":"a2"}]},
 {"role":"user","content":"q3"},
 {"role":"assistant","content":[{"type":"thinking","thinking":"empty sig","signature":""},{"type":"text","text":"a3"}]},
 {"role":"user","content":"q4"}]}
J
types() { jq -c '[.messages[] | select(.role=="assistant") | [.content[].type]]'; }
sed 's/MODEL/claude-opus-5-5/' "$W/hist.json" > "$W/hist-c.json"
: > "$ALOG"; post /v1/messages "$W/hist-c.json" >/dev/null
eq "to Anthropic : unsigned thinking removed, signed and redacted kept" \
   "$(jq -r .body "$ALOG" | types)" '[["thinking","redacted_thinking","text"],["text"],["text"]]'
eq "  the signed block arrives with its signature" "$(jq -r .body "$ALOG" | jq -r '.messages[1].content[0].signature')" "EqQBCkYIBxgCKkB"
sed 's/MODEL/qwen3:8b/' "$W/hist.json" > "$W/hist-l.json"
: > "$OLOG"; post /v1/messages "$W/hist-l.json" >/dev/null
eq "to Ollama : redacted_thinking removed, readable thinking kept" \
   "$(jq -r 'select(.path=="/v1/messages") | .body' "$OLOG" | types)" '[["thinking","text"],["thinking","text"],["thinking","text"]]'
printf '{"model":"claude-opus-5-5","messages":[{"role":"assistant","content":[{"type":"thinking","thinking":"only"}]}]}' > "$W/only.json"
: > "$ALOG"; post /v1/messages "$W/only.json" >/dev/null
eq "a turn made only of unsigned thinking is left whole (never an empty turn)" "$(jq -r .body "$ALOG")" "$(cat "$W/only.json")"

# ------------------------------------------------------------------ streaming
echo "— streaming —"
jq '.gap=1' "$AST" > "$AST.t" && mv "$AST.t" "$AST"
read -r st first total n < <(python3 "$W/stream.py" "$RP" claude-opus-5-5)
eq "Anthropic SSE : all events arrive" "$st $n" "200 3"
eq "  the first event before the upstream finished (no buffering)" \
   "$(python3 -c "print($first < 0.8 and $total >= 1.9)")" "True"
write_ollama_state '.gap=1'
read -r st first total n < <(python3 "$W/stream.py" "$RP" qwen3:8b)
eq "Ollama SSE : all events arrive" "$st $n" "200 3"
eq "  the first event before the upstream finished (no buffering)" \
   "$(python3 -c "print($first < 0.8 and $total >= 1.9)")" "True"
echo '{}' > "$AST"; write_ollama_state

# ------------------------------------------------------------------ /ll/status
echo "— /ll/status —"
status() { curl -s "http://127.0.0.1:$RP/ll/status"; }
sleep 0.6
S=$(status)
eq "status : Ollama reachable" "$(jq -r .ollama.reachable <<<"$S")" "true"
eq "  installed models listed" "$(jq -c '[.models[].name]' <<<"$S")" '["big:latest","mid:latest","qwen3:8b"]'
eq "  context from /api/show" "$(jq -c '[.models[].context]' <<<"$S")" '[131072,32768,40960]'
eq "  loaded models from /api/ps" "$(jq -c '[.loaded[].name]' <<<"$S")" '["big:latest"]'
eq "  budget defaults to 480 GiB" "$(jq -r .budget_gib <<<"$S")" "480"
eq "  footprint = disk size, not size_vram" "$(jq -r '.models[0].footprint_bytes' <<<"$S")" "$((400*GIB))"
eq "  a model that fits beside the loaded one unloads nothing" "$(jq -c '.models[2] | [.fits, .unloads]' <<<"$S")" '[true,[]]'
eq "  a model that does not fit unloads the loaded one" "$(jq -c '.models[1] | [.fits, .unloads]' <<<"$S")" '[true,["big:latest"]]'
eq "  the loaded model itself unloads nothing" "$(jq -c '.models[0] | [.loaded, .unloads]' <<<"$S")" '[true,[]]'
eq "  queue reserved, empty" "$(jq -c .queue <<<"$S")" '[]'
eq "  nothing in flight" "$(jq -c .inflight <<<"$S")" '[]'

grep -c '"/api/tags"' "$OLOG" > "$W/n1"; status >/dev/null; status >/dev/null
eq "Ollama reads are cached (two quick polls, no new /api/tags)" "$(grep -c '"/api/tags"' "$OLOG")" "$(cat "$W/n1")"
eq "/api/show is asked once per model digest" "$(grep -c '"/api/show"' "$OLOG")" "3"

# Loading : qwen is not in /api/ps and Ollama holds the first byte for 2 s.
write_ollama_state '.delay=2'
python3 "$W/stream.py" "$RP" qwen3:8b > "$W/bg.out" &
BG=$!
sleep 0.8
S=$(status)
eq "loading : the in-flight request is listed, no first byte yet" "$(jq -c '[.inflight[] | [.model, .first_byte]]' <<<"$S")" '[["qwen3:8b",false]]'
eq "  with its start time" "$(jq -r '.inflight[0].started_at | test("^20[0-9-]+T[0-9:]+Z$")' <<<"$S")" "true"
eq "  and the model reads as loading" "$(jq -r '.models[] | select(.name=="qwen3:8b") | .loading' <<<"$S")" "true"
eq "  and its unload plan still computed" "$(jq -c '.models[] | select(.name=="qwen3:8b") | .unloads' <<<"$S")" '[]'
wait "$BG"
S=$(status)
eq "  once answered, nothing in flight any more" "$(jq -c .inflight <<<"$S")" '[]'
eq "  and the model no longer loading" "$(jq -r '.models[] | select(.name=="qwen3:8b") | .loading' <<<"$S")" "false"

# First byte arrived but the answer still streams : not loading.
write_ollama_state '.gap=1.5'
python3 "$W/stream.py" "$RP" qwen3:8b > /dev/null &
BG=$!
sleep 0.7
eq "streaming : first_byte true, not loading" \
   "$(status | jq -c '[.inflight[0].first_byte, (.models[] | select(.name=="qwen3:8b") | .loading)]')" '[true,false]'
wait "$BG"
write_ollama_state
stop_router

# Budget and overrides.
start_router LL_MAX_MEMORY_GB=600 LL_MODEL_GB="qwen3:8b=300,mid=50"
sleep 0.1; S=$(status)
eq "LL_MAX_MEMORY_GB sets the budget" "$(jq -r .budget_gib <<<"$S")" "600"
eq "LL_MODEL_GB overrides a footprint (GiB)" "$(jq -c '.models[] | select(.name=="qwen3:8b") | [.footprint_bytes, .footprint_source, .size_bytes]' <<<"$S")" "[$((300*GIB)),\"override\",$((5*GIB))]"
eq "  an untagged name matches :latest" "$(jq -r '.models[] | select(.name=="mid:latest") | .footprint_source' <<<"$S")" "override"
eq "  and the unload plan follows the override" "$(jq -c '.models[] | select(.name=="qwen3:8b") | .unloads' <<<"$S")" '["big:latest"]'
stop_router
start_router LL_MAX_MEMORY_GB=350 LL_MODEL_GB="qwen3:8b=360"
S=$(status)
eq "a model bigger than the budget : fits=false, unloads everything loaded" "$(jq -c '.models[] | select(.name=="qwen3:8b") | [.fits, .unloads]' <<<"$S")" '[false,["big:latest"]]'
eq "  a loaded model over a shrunk budget is still just loaded" "$(jq -c '.models[] | select(.name=="big:latest") | [.loaded, .fits, .unloads]' <<<"$S")" '[true,true,[]]'
stop_router

# Eviction order : idle before busy, then soonest expiry.
write_ollama_state '.ps = [ {name:"big:latest", size_vram:1, expires_at:"2319-01-01T00:00:00Z"},
                            {name:"mid:latest", size_vram:1, expires_at:"2026-01-01T00:00:00Z"} ]
                    | .tags += [{name:"huge:latest", size:(420*1073741824), digest:"d-h"}]'
start_router LL_MAX_MEMORY_GB=900
S=$(status)
eq "eviction order : soonest expiry first, only as many as needed" "$(jq -c '.models[] | select(.name=="huge:latest") | .unloads' <<<"$S")" '["mid:latest"]'
stop_router; write_ollama_state

# Ollama down.
start_router LL_PORT="$(free_port)"
S=$(status)
eq "Ollama down : status still answers 200" "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$RP/ll/status")" "200"
eq "  reachable=false with the reason" "$(jq -c '[.ollama.reachable, (.ollama.error|length>0)]' <<<"$S")" '[false,true]'
eq "  no models, no loaded" "$(jq -c '[.models, .loaded]' <<<"$S")" '[[],[]]'
eq "a local request gets a 502 Anthropic-shaped error" "$(post /v1/messages "$W/local.json") $(jq -r '.type + "/" + .error.type' "$W/out")" "502 error/api_error"
eq "  that names Ollama" "$(jq -r '.error.message | test("Ollama at 127.0.0.1")' "$W/out")" "true"
eq "  and nothing stays in flight" "$(status | jq -c .inflight)" '[]'
stop_router

# ------------------------------------------------------------------ strict mode : proxy + CA
echo "— strict mode : proxy + CA —"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=anthropic.test" \
  -addext "subjectAltName=DNS:anthropic.test" -keyout "$W/key.pem" -out "$W/cert.pem" 2>/dev/null
TP=$(free_port); PP=$(free_port); PLOG="$W/proxy.log"
echo "{\"target\": $TP}" > "$W/proxy.json"
python3 "$W/mock.py" anthropic-tls "$TP" "$AST" "$ALOG" "$W/cert.pem" "$W/key.pem" & echo $! > "$W/mock-tls.pid"
python3 "$W/mock.py" proxy "$PP" "$W/proxy.json" "$PLOG" & echo $! > "$W/mock-proxy.pid"
sleep 0.3
start_router LL_ANTHROPIC_URL="https://anthropic.test:443" HTTPS_PROXY="http://127.0.0.1:$PP" \
  NO_PROXY="localhost,127.0.0.0/8,host.docker.internal,.local" SSL_CERT_FILE="$W/cert.pem"
: > "$ALOG"
eq "through HTTPS_PROXY with the mitm CA : Anthropic answers" "$(post /v1/messages "$W/claude.json")" "200"
eq "  the proxy saw a CONNECT to the real host" "$(jq -r .line "$PLOG" | cut -d" " -f1-2)" "CONNECT anthropic.test:443"
eq "  the token crossed the tunnel to Anthropic" "$(jq -r .headers.authorization "$ALOG")" "Bearer $TOKEN"
: > "$OLOG"; post /v1/messages "$W/local.json" >/dev/null
eq "  Ollama is reached directly, not through the proxy" "$(wc -l < "$PLOG") $(jq -r 'select(.path=="/v1/messages") | .path' "$OLOG")" "1 /v1/messages"
stop_router
start_router LL_ANTHROPIC_URL="https://anthropic.test:443" HTTPS_PROXY="http://127.0.0.1:$PP"
eq "without the CA the TLS check fails (verification is on)" "$(post /v1/messages "$W/claude.json")" "502"
stop_router

# ------------------------------------------------------------------ supervisor + settings.json
echo "— supervisor and settings.json —"
SET="$CLAUDE_CONFIG_DIR/settings.json"
SPID="$W/sup.pid"
printf '{\n  "model": "opus",\n  "env": {\n    "FOO": "1"\n  }\n}\n' > "$SET"
sup() { env LL_ROUTER_PORT="$RP" LL_HOST=127.0.0.1 LL_PORT="$OP" LL_ANTHROPIC_URL="http://127.0.0.1:$AP" \
          LL_ROUTER_PIDFILE="$SPID" LL_ROUTER_BACKOFF=0.05 LL_ROUTER_REASSERT=0.3 NOTIFY_QUEUE_DIR="$W/notify" \
          PATH="$REPO/bin:$PATH" "$@" python3 "$RT" supervise >>"$W/sup.log" 2>&1 & echo $! > "$W/sup-proc.pid"; }
url_in_settings() { jq -r '.env.ANTHROPIC_BASE_URL // "none"' "$SET"; }

sup
wait_for '[ "$(url_in_settings)" != none ]'
eq "supervise : settings.json points at the router once it listens" "$(url_in_settings)" "http://127.0.0.1:$RP"
eq "  the user's other keys are kept" "$(jq -c '[.model, .env.FOO]' "$SET")" '["opus","1"]'
eq "  status answers through it" "$(curl -s "http://127.0.0.1:$RP/ll/status" | jq -r .ollama.reachable)" "true"
eq "  a second supervisor exits at once" "$(env LL_ROUTER_PIDFILE="$SPID" timeout 5 python3 "$RT" supervise | grep -c 'already running')" "1"
CHILD=$(curl -s "http://127.0.0.1:$RP/ll/ping" | jq -r .pid)
kill -9 "$CHILD"
wait_for '[ "$(curl -s "http://127.0.0.1:$RP/ll/ping" | jq -r .pid 2>/dev/null)" != "$CHILD" ] && curl -s "http://127.0.0.1:$RP/ll/ping" >/dev/null'
eq "a killed router is restarted" "$(curl -s "http://127.0.0.1:$RP/ll/ping" | jq -r '.pid != '"$CHILD")" "true"
jq 'del(.env.ANTHROPIC_BASE_URL)' "$SET" > "$SET.t" && mv "$SET.t" "$SET"
wait_for '[ "$(url_in_settings)" != none ]'
eq "a pointing dropped by another writer is re-asserted" "$(url_in_settings)" "http://127.0.0.1:$RP"
kill "$(cat "$W/sup-proc.pid")"; wait "$(cat "$W/sup-proc.pid")" 2>/dev/null
eq "a stopped supervisor un-points settings.json" "$(url_in_settings)" "none"
eq "  and leaves the user's env intact" "$(jq -c .env "$SET")" '{"FOO":"1"}'
eq "  and its router is gone" "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$RP/ll/ping")" "000"

# A foreign base URL is never overwritten.
jq '.env.ANTHROPIC_BASE_URL="http://ollama.internal:11434"' "$SET" > "$SET.t" && mv "$SET.t" "$SET"
sup; wait_for 'curl -sf "http://127.0.0.1:$RP/ll/ping" >/dev/null'; sleep 0.5
eq "a foreign ANTHROPIC_BASE_URL is never overwritten" "$(url_in_settings)" "http://ollama.internal:11434"
kill "$(cat "$W/sup-proc.pid")"; wait "$(cat "$W/sup-proc.pid")" 2>/dev/null
eq "  nor removed when the supervisor stops" "$(url_in_settings)" "http://ollama.internal:11434"
jq 'del(.env.ANTHROPIC_BASE_URL)' "$SET" > "$SET.t" && mv "$SET.t" "$SET"

# The port is taken by someone else : five crashes, then give up loudly.
python3 -c 'import socket,time;s=socket.socket();s.bind(("127.0.0.1",'"$RP"'));s.listen();time.sleep(60)' & echo $! > "$W/squat.pid"
sleep 0.2
sup
for _ in $(seq 300); do kill -0 "$(cat "$W/sup-proc.pid")" 2>/dev/null || break; sleep 0.1; done
eq "port taken : the supervisor gives up" "$(grep -c 'crash 5/5' "$W/sup.log")" "1"
eq "  without ever pointing at the squatter" "$(url_in_settings)" "none"
eq "  and says so through notify" "$(cat "$W"/notify/*.jsonl 2>/dev/null | grep -c 'll-router stopped')" "1"

# Same, with settings.json unreadable at that moment : the notice must not claim it was un-pointed.
rm -rf "$W/notify"; : > "$W/sup.log"
jq --arg u "http://127.0.0.1:$RP" '.env={ANTHROPIC_BASE_URL:$u, LL_ROUTER_URL:$u}' "$SET" > "$SET.ok"
printf '{ "broken": ' > "$SET"
sup
for _ in $(seq 300); do kill -0 "$(cat "$W/sup-proc.pid")" 2>/dev/null || break; sleep 0.1; done
eq "give-up with settings.json unreadable : notify says it could NOT un-point" "$(cat "$W"/notify/*.jsonl 2>/dev/null | grep -c 'could NOT be un-pointed')" "1"
eq "  and the unreadable file is left as it was" "$(cat "$SET")" '{ "broken": '
kill "$(cat "$W/squat.pid")"; rm -f "$W/squat.pid"

# A symlinked settings.json stays a symlink.
mv "$SET.ok" "$W/real-settings.json"; ln -sf "$W/real-settings.json" "$SET"
env LL_ROUTER_PORT="$RP" python3 "$RT" unpoint >/dev/null
eq "a symlinked settings.json stays a link, its target un-pointed" "$([ -L "$SET" ] && jq -c .env "$W/real-settings.json")" "null"
rm -f "$SET"; echo '{}' > "$SET"

# ------------------------------------------------------------------ the post-start hook
echo "— post-start hook 87 —"
export DEVC_ENV_FILE="$W/.env" LL_ROUTER_PIDFILE="$SPID" LL_ROUTER_LOG="$W/hook-router.log"
hook() { env PATH="$REPO/bin:$PATH" LL_ROUTER_BACKOFF=0.05 NOTIFY_QUEUE_DIR="$W/notify" bash "$HOOK87"; }
printf '{\n  "model": "opus"\n}\n' > "$SET"
sha_before=$(sha256sum < "$SET")
printf 'FOO=1\n# LL_ROUTER=1\n' > "$DEVC_ENV_FILE"
eq "disabled : the hook says skipped" "$(hook)" "ll-router skipped (LL_ROUTER=1 not in .env)"
eq "  settings.json is byte-identical" "$(sha256sum < "$SET")" "$sha_before"
eq "  no supervisor runs" "$( [ -f "$SPID" ] && ! flock -n "$SPID" true && echo running || echo none)" "none"

printf 'LL_ROUTER=1\nLL_ROUTER_PORT=%s\nLL_HOST=127.0.0.1\nLL_PORT=%s\nLL_MAX_MEMORY_GB="500"\n' "$RP" "$OP" > "$DEVC_ENV_FILE"
out=$(hook)
eq "enabled : the hook starts it" "$(grep -c '✓ ll-router started (127.0.0.1:'"$RP" <<<"$out")" "1"
wait_for '[ "$(url_in_settings)" != none ]'
eq "  .env's settings reach the router" "$(curl -s "http://127.0.0.1:$RP/ll/status" | jq -c '[.ollama.reachable, .budget_gib]')" '[true,500]'
eq "  settings.json points at it" "$(url_in_settings)" "http://127.0.0.1:$RP"
eq "  a second run does not start another" "$(hook | grep -c 'already running')" "1"

printf 'LL_ROUTER=0\n' > "$DEVC_ENV_FILE"
hook >/dev/null
eq "disabled again : the router stops" "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$RP/ll/ping")" "000"
eq "  settings.json is back to its bytes" "$(sha256sum < "$SET")" "$sha_before"

# A leftover pointing with no supervisor (a crash, a killed container).
jq --arg u "http://127.0.0.1:$RP" '.env={ANTHROPIC_BASE_URL:$u, LL_ROUTER_URL:$u}' "$SET" > "$SET.t" && mv "$SET.t" "$SET"
hook >/dev/null
eq "disabled : a leftover router pointing is removed" "$(jq -c . "$SET")" '{"model":"opus"}'

printf 'LL_ROUTER=1\nANTHROPIC_BASE_URL=http://ollama.internal:11434\n' > "$DEVC_ENV_FILE"
eq "local Ollama mode in .env : not started" "$(hook | grep -c 'not started')" "1"
eq "  no supervisor runs" "$( [ -f "$SPID" ] && ! flock -n "$SPID" true && echo running || echo none)" "none"

echo
echo "ll-router: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
