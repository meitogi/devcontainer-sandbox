#!/usr/bin/env bash
# Tests for keeper/creds-keeper (the daemon that refreshes every account slot
# of the shared creds volume before its token ends), its launcher
# post-start.d/57-creds-keeper.sh and `claude-account keeper`.
# Standalone — no root, no network, no Docker.
# Usage: bash test/creds-keeper.test.sh
#
# Everything runs against fake HOMEs in a tmp dir (CREDS_KEEPER_ROOT /
# CREDS_KEEPER_LOCAL); the real /home/node/.claude-creds volume is never read
# or written. The keeper refreshes by running `claude auth status` on a private
# copy: here `claude` is a stub that behaves as Claude Code 2.1.322 was measured
# to — it refreshes only a pair in its last 5 minutes, ROTATES (a refresh token
# used once is refused after), blanks the copy on a refusal, and leaves it alone
# when the endpoint is down. Its ledger ($TMP/stub) is the « upstream ».
# Payloads are asserted on the RECEIVING side (accessToken + expiresAt).
# Every token is made up and named fake-*.

set -uo pipefail

THIS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$THIS_DIR/.." && pwd)"
KEEPER="${KEEPER_UNDER_TEST:-$REPO/keeper/creds-keeper}"
HOOK57="$REPO/assets/opt/hooks/post-start.d/57-creds-keeper.sh"
CA="$REPO/bin/claude-account"

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ✔ $1"; }
ko()   { FAIL=$((FAIL+1)); echo "  ❌ $1"; echo "      expected: $3"; echo "      actual:   $2"; }
eq()   { [ "$2" = "$3" ] && ok "$1" || ko "$1" "$2" "$3"; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) ko "$1" "$2" "…$3…" ;; esac; }

# Under /tmp whatever TMPDIR says: flock is a no-op under /workspace
# (knowledge/workspace-mount.md) and every lock case would pass by accident.
TMP=$(mktemp -d /tmp/creds-keeper-test.XXXXXX)
cleanup() {
  local f
  for f in "$TMP"/*.pid; do [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null; done
  pkill -f "$TMP" 2>/dev/null
  sleep 0.2
  rm -rf "$TMP"
}
trap cleanup EXIT
( flock -n 9 && ! flock -n "$TMP/.probe" true ) 9>"$TMP/.probe" \
  || { echo "❌ flock does not exclude under $TMP — the lock cases cannot be measured here"; exit 1; }

export TZ=UTC
unset LOCAL_DIR SHARED_DIR CLAUDE_CONFIG_DIR CREDS_KEEPER CREDS_KEEPER_NOTIFY CREDS_KEEPER_MARGIN_MIN

# --- the stub `claude` : the measured behaviour of `claude auth status` -------
mkdir -p "$TMP/bin" "$TMP/stub"
cat > "$TMP/bin/claude" <<'STUB'
#!/usr/bin/env python3
import fcntl, json, os, sys, time
stub = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'stub')
if sys.argv[1:] != ['auth', 'status']:
    sys.exit(2)
path = os.path.join(os.environ['CLAUDE_CONFIG_DIR'], '.credentials.json')
whole = json.load(open(path)); pair = whole['claudeAiOauth']
print('{"loggedIn": true}')
if pair['expiresAt'] > time.time() * 1000 + 300000 or os.path.exists(stub + '/down'):
    sys.exit(0)
if os.path.exists(stub + '/slow'):
    time.sleep(float(open(stub + '/slow').read() or 1))
with open(stub + '/lock', 'a') as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    spent = open(stub + '/spent').read().split() if os.path.exists(stub + '/spent') else []
    asked = pair.get('refreshToken') or ''
    if not asked or asked in spent:
        open(stub + '/refused', 'a').write(asked + '\n')
        pair.update(accessToken='', refreshToken='', expiresAt=0)
    else:
        n = len(spent) + 1
        open(stub + '/spent', 'a').write(asked + '\n')
        pair.update(accessToken='fake-access-minted-%d' % n, refreshToken='fake-refresh-minted-%d' % n,
                    expiresAt=int(time.time() * 1000) + 8 * 3600000)
tmp = path + '.tmp.stub'
json.dump(whole, open(tmp, 'w')); os.chmod(tmp, 0o600); os.replace(tmp, path)
STUB
chmod +x "$TMP/bin/claude"
minted()  { [ -f "$TMP/stub/spent" ] && wc -l < "$TMP/stub/spent" || echo 0; }
refusals() { [ -f "$TMP/stub/refused" ] && wc -l < "$TMP/stub/refused" || echo 0; }

NOWMS=$(( $(date +%s) * 1000 )); H=3600000; M=60000

jget() {
  python3 - "$1" "$2" <<'PY'
import json, sys
try:
    v = json.load(open(sys.argv[1]))
except Exception:
    print('<unreadable>'); sys.exit()
for k in sys.argv[2].split('.'):
    if not isinstance(v, dict) or k not in v:
        print('<absent>'); sys.exit()
    v = v[k]
print(v)
PY
}
# cred <file> <tag> <expiresAt ms> [refresh token]
cred() {
  mkdir -p "$(dirname "$1")"
  printf '{"claudeAiOauth":{"accessToken":"fake-access-%s","refreshToken":"%s","expiresAt":%s,"scopes":["user:inference"],"subscriptionType":"max"},"mcpOAuth":{"kept":"as-it-was"}}' \
    "$2" "${4-fake-refresh-$2}" "$3" > "$1"
  chmod 600 "$1"
}
payload() { echo "$(jget "$1" claudeAiOauth.accessToken) $(jget "$1" claudeAiOauth.refreshToken)"; }
left_h()  { python3 -c "import json,sys,time; print(round((json.load(open(sys.argv[1]))['claudeAiOauth']['expiresAt']/1000-time.time())/3600))" "$1"; }
sum_tree() { (cd "$1" && find . -type f ! -name '.sync-creds.lock' -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1); }

# A fresh volume + local folder per case. keeper <case> [args] runs it there.
new() { C="$TMP/$1"; R="$C/creds"; L="$C/claude"; mkdir -p "$R" "$L"; LOGF="$C/log"; : > "$LOGF"; }
keeper() {
  env PATH="$TMP/bin:$PATH" CREDS_KEEPER_ROOT="$R" CREDS_KEEPER_LOCAL="$L" CREDS_KEEPER_PIDFILE="$C/keeper.pid" \
      CREDS_KEEPER_LOG="$C/daemon.log" CREDS_KEEPER_RESYNC="${RESYNC:-1}" CREDS_KEEPER_LOCK_WAIT="${LOCK_WAIT:-30}" \
      CREDS_KEEPER_NOTIFY="${NOTIFY:-}" "$KEEPER" "$@" >> "$LOGF" 2>&1
}

echo "== a slot that is due is refreshed once, every slot of the volume =="
new due
cred "$R/.credentials.json" def $((NOWMS + 30*M))
cred "$R/accounts/perso/.credentials.json" perso $((NOWMS - 5*H))
cred "$R/accounts/work/.credentials.json" work $((NOWMS + 6*H))
work_before=$(sha256sum < "$R/accounts/work/.credentials.json")
n0=$(minted); keeper --once; rc=$?
eq "exit 0" "$rc" "0"
eq "two refreshes : default (30 min left) and perso (expired), not work (6 h left)" "$(( $(minted) - n0 ))" "2"
has "default holds a minted pair" "$(payload "$R/.credentials.json")" "fake-access-minted-"
has "…its refresh token too" "$(payload "$R/.credentials.json")" " fake-refresh-minted-"
eq "…8 h of life" "$(left_h "$R/.credentials.json")" "8"
has "perso (accounts/perso) holds a minted pair" "$(payload "$R/accounts/perso/.credentials.json")" "fake-access-minted-"
eq "work is untouched, byte for byte" "$(sha256sum < "$R/accounts/work/.credentials.json")" "$work_before"
eq "the rest of the file is kept" "$(jget "$R/.credentials.json" mcpOAuth.kept)" "as-it-was"
eq "mode 600" "$(stat -c %a "$R/.credentials.json")" "600"
eq "the old refresh token is spent upstream" "$(grep -c '^fake-refresh-def$' "$TMP/stub/spent")" "1"
eq "keeper.json : fresh" "$(jget "$R/keeper.json" state)" "fresh"
eq "keeper.json : who refreshed" "$(jget "$R/keeper.json" lastRefresh.by)" "$(hostname)"
eq "keeper.json of perso : fresh" "$(jget "$R/accounts/perso/keeper.json" state)" "fresh"
eq "keeper.json of work : fresh, never refreshed" "$(jget "$R/accounts/work/keeper.json" state) $(jget "$R/accounts/work/keeper.json" lastRefresh)" "fresh None"
eq "no work folder left behind" "$(find "$R" -name '.keeper-work' | wc -l)" "0"
eq "no token in the log, keeper.json or keeper-alive.json" "$(cat "$LOGF" "$R/keeper.json" "$R/accounts"/*/keeper.json "$R/keeper-alive.json" | grep -c 'fake-')" "0"
has "the log says it, the mark at column 0" "$(grep '^✓' "$LOGF" | head -1)" "default: refreshed"
has "keeper-alive.json names this machine" "$(cat "$R/keeper-alive.json")" "\"$(hostname)\""
n1=$(minted); keeper --once
eq "a second pass refreshes nothing" "$(( $(minted) - n1 ))" "0"
st=$(env PATH="$TMP/bin:$PATH" CREDS_KEEPER_ROOT="$R" CREDS_KEEPER_LOCAL="$L" CREDS_KEEPER_PIDFILE="$C/keeper.pid" "$KEEPER" status)
has "status : one line per slot" "$st" "perso        fresh"
has "status : when the keeper last passed" "$st" "last pass 0 min ago by $(hostname)"
eq "status prints no token" "$(echo "$st" | grep -c 'fake-')" "0"

echo "== two keepers on one volume at once : exactly one refresh =="
new pair
cred "$R/.credentials.json" two $((NOWMS + 10*M))
echo 1 > "$TMP/stub/slow"; n0=$(minted); r0=$(refusals)
keeper --once & k1=$!; keeper --once & k2=$!; wait $k1; rc1=$?; wait $k2; rc2=$?
rm -f "$TMP/stub/slow"
eq "one refresh upstream" "$(( $(minted) - n0 ))" "1"
eq "nothing refused upstream" "$(( $(refusals) - r0 ))" "0"
eq "both end well" "$rc1 $rc2" "0 0"
eq "the slot is fresh" "$(jget "$R/keeper.json" state) $(left_h "$R/.credentials.json")" "fresh 8"

echo "== refused, but this machine holds a newer pair : recovered, never blanked =="
new recover
cred "$R/.credentials.json" stale $((NOWMS + 10*M)) fake-refresh-def       # spent above
before=$(payload "$R/.credentials.json")
n0=$(minted); r0=$(refusals)
( sleep 1.5; cred "$L/.credentials.json.new" elsewhere $((NOWMS + 7*H)); mv "$L/.credentials.json.new" "$L/.credentials.json" ) &
RESYNC=6 keeper --once; rc=$?; wait
eq "one refusal upstream, nothing minted" "$(( $(refusals) - r0 )) $(( $(minted) - n0 ))" "1 0"
eq "the slot holds the newer pair" "$(payload "$R/.credentials.json")" "fake-access-elsewhere fake-refresh-elsewhere"
eq "…state fresh, exit 0" "$(jget "$R/keeper.json" state) $rc" "fresh 0"
has "the log says recovered" "$(cat "$LOGF")" "recovered"
new newer
cred "$R/.credentials.json" old $((NOWMS + 10*M))
cred "$L/.credentials.json" mine $((NOWMS + 7*H))
n0=$(minted); keeper --once
eq "a newer pair on this machine is taken before any refresh" "$(payload "$R/.credentials.json") $(( $(minted) - n0 ))" "fake-access-mine fake-refresh-mine 0"
new other
cred "$R/accounts/perso/.credentials.json" perso $((NOWMS + 6*H))
cred "$L/.credentials.json" mine $((NOWMS + 7*H))                           # this machine is on default
keeper --once
eq "this machine's pair never goes to a slot it is not on" "$(payload "$R/accounts/perso/.credentials.json")" "fake-access-perso fake-refresh-perso"

echo "== refused everywhere : needs-login, the slot file untouched =="
new dead
cat > "$C/notify" <<N
#!/bin/sh
echo "\$1" >> "$C/notified"
N
chmod +x "$C/notify"
cred "$R/.credentials.json" dead $((NOWMS + 10*M)) fake-refresh-def
before=$(sha256sum < "$R/.credentials.json")
r0=$(refusals); NOTIFY="$C/notify" keeper --once; rc=$?
eq "exit 1 with --once" "$rc" "1"
eq "the slot file is byte-identical" "$(sha256sum < "$R/.credentials.json")" "$before"
eq "state needs-login, the error kept" "$(jget "$R/keeper.json" state) $(jget "$R/keeper.json" lastError.what)" "needs-login refresh refused"
eq "one notification" "$(wc -l < "$C/notified")" "1"
has "…naming the slot" "$(cat "$C/notified")" "« default »"
has "the log says refused" "$(grep '^⚠' "$LOGF")" "refresh request refused"
NOTIFY="$C/notify" keeper --once
eq "the dead token is not tried again, nobody notified twice" "$(( $(refusals) - r0 )) $(wc -l < "$C/notified")" "1 1"
cred "$R/.credentials.json" relogged $((NOWMS + 8*H))
keeper --once; rc=$?
eq "after a login the slot is fresh again" "$(jget "$R/keeper.json" state) $(jget "$R/keeper.json" lastError) $rc" "fresh None 0"

echo "== the endpoint does not answer : nothing lost, tried again =="
new down
cred "$R/.credentials.json" down $((NOWMS + 10*M))
before=$(sha256sum < "$R/.credentials.json")
touch "$TMP/stub/down"; keeper --once; rc=$?
eq "slot untouched, state due, exit 0" "$(sha256sum < "$R/.credentials.json") $(jget "$R/keeper.json" state) $rc" "$before due 0"
has "the error is kept" "$(jget "$R/keeper.json" lastError.what)" "did not answer"
rm -f "$TMP/stub/down"; keeper --once
has "the next pass refreshes" "$(payload "$R/.credentials.json")" "fake-access-minted-"

echo "== an interrupted refresh : the pair left in the work folder is taken back =="
new left
cred "$R/.credentials.json" before $((NOWMS + 10*M)) fake-refresh-def       # dead : the lost refresh spent it
cred "$R/.keeper-work/cfg/.credentials.json" rescued $((NOWMS + 8*H))
r0=$(refusals); keeper --once
eq "the slot holds the rescued pair, nothing asked upstream" "$(payload "$R/.credentials.json") $(( $(refusals) - r0 ))" "fake-access-rescued fake-refresh-rescued 0"

echo "== --dry-run writes nothing =="
new dry
cred "$R/.credentials.json" dry $((NOWMS + 10*M))
cred "$R/accounts/perso/.credentials.json" dryp $((NOWMS + 6*H))
cred "$L/.credentials.json" mine $((NOWMS + 7*H))
before="$(sum_tree "$R") $(sum_tree "$L")"; n0=$(minted)
keeper --dry-run
eq "no file changed, nothing asked upstream" "$(sum_tree "$R") $(sum_tree "$L") $(( $(minted) - n0 ))" "$before 0"
eq "no keeper.json, no keeper-alive.json" "$(ls "$R" | grep -c keeper)" "0"
has "it says what it would do" "$(cat "$LOGF")" "default: due, 9 min left — would refresh"
has "…for every slot" "$(cat "$LOGF")" "perso: fresh, 5 h 59 left"

echo "== the lock is the one sync-creds and claude-account take =="
new lock
cred "$R/.credentials.json" locked $((NOWMS + 10*M))
before=$(sha256sum < "$R/.credentials.json"); n0=$(minted)
( flock 9; sleep 3 ) 9>>"$R/.sync-creds.lock" & sleep 0.3
LOCK_WAIT=1 keeper --once; wait
eq "busy lock : slot untouched, nothing asked" "$(sha256sum < "$R/.credentials.json") $(( $(minted) - n0 ))" "$before 0"
has "…and said" "$(cat "$LOGF")" "the lock stayed busy"
new use
cred "$R/.credentials.json" udef $((NOWMS + 6*H))
cred "$L/.credentials.json" udef $((NOWMS + 6*H))
cred "$R/accounts/perso/.credentials.json" uperso $((NOWMS + 10*M))
echo 2 > "$TMP/stub/slow"
keeper --once & k=$!; sleep 0.8
LOCAL_DIR="$L" SHARED_DIR="$R" PATH="$REPO/bin:$PATH" "$CA" use perso --yes > "$C/use.out" 2>&1 < /dev/null; urc=$?
wait $k; rm -f "$TMP/stub/slow"
eq "claude-account use during a refresh : it waits, then switches" "$urc $(cat "$L/.active-account")" "0 perso"
eq "…and the container holds the refreshed pair, whole" "$(payload "$L/.credentials.json")" "$(payload "$R/accounts/perso/.credentials.json")"
has "…a minted one" "$(payload "$L/.credentials.json")" "fake-access-minted-"

echo "== the daemon : one per machine, start / stop =="
new daemon
cred "$R/.credentials.json" daemon $((NOWMS + 10*M))
out1=$(env PATH="$TMP/bin:$PATH" CREDS_KEEPER_ROOT="$R" CREDS_KEEPER_LOCAL="$L" CREDS_KEEPER_PIDFILE="$C/keeper.pid" CREDS_KEEPER_LOG="$C/daemon.log" CREDS_KEEPER_TICK=1 "$KEEPER" start)
has "start" "$out1" "✓ creds-keeper started (pid "
for _ in $(seq 1 50); do grep -q 'refreshed' "$C/daemon.log" 2>/dev/null && break; sleep 0.1; done
has "the daemon's first pass refreshed the slot" "$(payload "$R/.credentials.json")" "fake-access-minted-"
out2=$(env CREDS_KEEPER_ROOT="$R" CREDS_KEEPER_PIDFILE="$C/keeper.pid" CREDS_KEEPER_LOG="$C/daemon.log" "$KEEPER" start)
has "a second start starts nothing" "$out2" "already running (pid $(cat "$C/keeper.pid"))"
eq "one process" "$(pgrep -f "$KEEPER" | wc -l)" "1"
has "status says it runs here" "$(env CREDS_KEEPER_ROOT="$R" CREDS_KEEPER_PIDFILE="$C/keeper.pid" "$KEEPER" status | head -1)" "running here (pid $(cat "$C/keeper.pid"))"
env CREDS_KEEPER_ROOT="$R" CREDS_KEEPER_PIDFILE="$C/keeper.pid" "$KEEPER" stop > /dev/null; sleep 0.3
eq "stop" "$(pgrep -f "$KEEPER" | wc -l)" "0"

echo "== post-start.d/57 =="
new hook
h57() { env PATH="$TMP/hookbin:$TMP/bin:$PATH" SHARED_DIR="$R" LOCAL_DIR="$L" DEVC_ENV_FILE="$C/.env" CREDS_KEEPER_PIDFILE="$C/keeper.pid" CREDS_KEEPER_LOG="$C/daemon.log" "$@" bash "$HOOK57" 2>&1; }
mkdir -p "$TMP/hookbin"; ln -sf "$KEEPER" "$TMP/hookbin/creds-keeper"; : > "$C/.env"
eq "unset : off, opt-in (no daemon, as before 1.18)" "$(h57)" "creds-keeper off (opt-in: CREDS_KEEPER=1 in .devcontainer/.env)"
eq "CREDS_KEEPER=0 : off" "$(h57 CREDS_KEEPER=0)" "creds-keeper off (opt-in: CREDS_KEEPER=1 in .devcontainer/.env)"
eq "no volume : skipped" "$(h57 CREDS_KEEPER=1 SHARED_DIR="$C/none")" "creds-keeper skipped (no shared creds volume at $C/none)"
printf 'CREDS_KEEPER=1\nANTHROPIC_BASE_URL=http://ollama.internal:11434\n' > "$C/.env"
eq "local Ollama mode : skipped" "$(h57)" "creds-keeper skipped (local Ollama mode)"
: > "$C/.env"
eq "nothing started by a skip" "$(pgrep -f "$TMP/hookbin" | wc -l)" "0"
echo 'CREDS_KEEPER=1' > "$C/.env"
has "CREDS_KEEPER=1 in .env : a boot starts it" "$(h57)" "✓ creds-keeper started (pid "
sleep 0.5
has "a second run starts nothing" "$(h57)" "already running (pid "
eq "one process, on the hook's volume" "$(pgrep -f "$TMP/hookbin/creds-keeper" | wc -l) $(grep -c "keeping $R " "$C/daemon.log")" "1 1"
kill "$(cat "$C/keeper.pid")" 2>/dev/null

echo "== claude-account keeper =="
new verb
cred "$R/.credentials.json" verb $((NOWMS + 6*H))
out=$(LOCAL_DIR="$L" SHARED_DIR="$R" PATH="$TMP/hookbin:$PATH" "$CA" keeper 2>&1); rc=$?
has "prints the keeper's status" "$out" "default      unkept      expires in 5 h 59"
eq "…no token, exit 0" "$(echo "$out" | grep -c 'fake-') $rc" "0 0"
out=$(LOCAL_DIR="$L" SHARED_DIR="$R" PATH="/usr/bin:/bin" "$CA" keeper 2>&1); rc=$?
has "without the keeper installed it says so" "$out" "creds-keeper is not installed"
eq "…exit 1" "$rc" "1"

echo
echo "creds-keeper: $PASS pass / $FAIL fail"
[ "$FAIL" -eq 0 ]
