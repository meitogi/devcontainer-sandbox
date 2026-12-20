#!/usr/bin/env bash
# Tests for test/select-suites.sh and test/suites.map — what
# `run-all.sh --changed <base>` decides to run. Standalone: git and bash only,
# no Docker. Usage: bash test/suite-map.test.sh
#
# The map is only worth something if it cannot quietly forget a suite, so half
# of this is bookkeeping: every test/*.test.sh is a suite, every suite is run
# by run-all.sh, every id run-all.sh runs is a suite.

set -uo pipefail

THIS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$THIS_DIR/.." && pwd)"
SEL="$REPO/test/select-suites.sh"

PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); echo "  ✔ $1"; }
ko() { FAIL=$((FAIL+1)); echo "  ❌ $1"; echo "      expected: $3"; echo "      actual:   $2"; }
eq() { [ "$2" = "$3" ] && ok "$1" || ko "$1" "$2" "$3"; }

TMP=$(mktemp -d) && [ -d "$TMP" ] || { echo "$(basename "$0"): mktemp failed" >&2; exit 2; }
export GIT_CEILING_DIRECTORIES="$(dirname "$TMP")"
trap 'rm -rf "$TMP"' EXIT

# pick <files...> — the selection, one line, comma-separated; stderr in $TMP/err
pick() { bash "$SEL" --files "$@" 2>"$TMP/err" | paste -sd, -; }
ALL=$(bash "$SEL" --list | cut -d' ' -f1 | paste -sd, -)
NSUITES=$(bash "$SEL" --list | wc -l | tr -d ' ')

echo "== a file -> the suites it concerns =="
eq "bin/claude-general -> claude-general + manifest (+ image, host)" \
   "$(pick bin/claude-general)" "manifest,claude-general,image"
grep -q '^  bin/claude-general -> manifest, claude-general, image$' "$TMP/err" \
  && ok "the reason line names the file and its suites" \
  || ko "the reason line names the file and its suites" "$(cat "$TMP/err")" "  bin/claude-general -> manifest, claude-general, image"
eq "bin/notify -> notify-cli + manifest (+ image)" \
   "$(pick bin/notify)" "manifest,notify-cli,image"
eq "a suite's own file -> that suite" "$(pick test/worktree-guard.test.sh)" "worktree-guard"
eq "a firewall sub-suite -> firewall (derived from run-firewall-suites.sh)" \
   "$(pick assets/etc-firewall/tests/parse-ports.sh)" \
   "manifest,firewall,image,port-gate-basic,port-gate-strict,extend"

echo "== shared files -> every suite =="
for f in test/lib/portgate-common.sh test/lib/a-new-helper.sh Dockerfile test/run-all.sh; do
  eq "$f -> all $NSUITES suites" "$(pick "$f")" "$ALL"
done

echo "== never silent =="
OUT=$(pick nowhere/new-file.txt)
eq "an unmapped file selects nothing" "$OUT" ""
grep -qx '  ⚠ no suite covers nowhere/new-file.txt' "$TMP/err" \
  && ok "an unmapped file is named: « no suite covers <file> »" \
  || ko "an unmapped file is named: « no suite covers <file> »" "$(cat "$TMP/err")" "  ⚠ no suite covers nowhere/new-file.txt"
OUT=$(pick TESTING.md)
eq "a declared doc selects nothing" "$OUT" ""
grep -qx '  TESTING.md -> nothing to run (declared in suites.map)' "$TMP/err" \
  && ok "…and says it was declared, not forgotten" \
  || ko "…and says it was declared, not forgotten" "$(cat "$TMP/err")" "nothing to run (declared in suites.map)"

printf 'suite a container test/conf.test.sh\nbin/x  a,typo\n' > "$TMP/bad.map"
OUT=$(SUITES_MAP="$TMP/bad.map" bash "$SEL" --files bin/x 2>&1); RC=$?
[ "$RC" -eq 2 ] && grep -q "unknown suite 'typo'" <<<"$OUT" \
  && ok "a row naming an unknown suite stops the selection (exit 2)" \
  || ko "a row naming an unknown suite stops the selection (exit 2)" "rc=$RC $OUT" "rc=2 unknown suite 'typo'"

echo "== --changed: committed, uncommitted and untracked =="
R="$TMP/repo"
mkdir -p "$R"
# From the filesystem, not from git: the tree under test may have no usable
# .git (a worktree seen from the Mac names a container path; the image replay
# has none at all).
tar -C "$REPO" --exclude=.git --exclude=test/results --exclude=.claude/worktrees -cf - . | tar -xf - -C "$R"
g() { git -C "$R" -c user.email=t@t -c user.name=t "$@"; }
git init -q "$R" && g add -A && g commit -qm base
echo '# touched' >> "$R/bin/notify"; g commit -qam 'touch notify'
echo '# touched' >> "$R/bin/claude-general"
echo new > "$R/untracked-note.txt"
OUT=$(bash "$R/test/select-suites.sh" --changed HEAD~1 2>"$TMP/err" | paste -sd, -)
eq "--changed HEAD~1 = the commit + the edit (notify-cli, claude-general, manifest, image)" \
   "$OUT" "manifest,claude-general,notify-cli,image"
grep -qx '  ⚠ no suite covers untracked-note.txt' "$TMP/err" \
  && ok "an untracked file counts as changed" \
  || ko "an untracked file counts as changed" "$(cat "$TMP/err")" "  ⚠ no suite covers untracked-note.txt"
OUT=$(bash "$R/test/select-suites.sh" --changed no-such-ref 2>&1); RC=$?
[ "$RC" -eq 2 ] && grep -q "not a commit" <<<"$OUT" \
  && ok "an unknown base is refused (exit 2)" \
  || ko "an unknown base is refused (exit 2)" "rc=$RC $OUT" "rc=2 not a commit"

echo "== --last-release: the release before this one =="
OUT=$(bash "$R/test/select-suites.sh" --last-release 2>&1); RC=$?
[ "$RC" -eq 1 ] && grep -q "no release tag" <<<"$OUT" \
  && ok "--last-release with no tag exits 1 and says so" \
  || ko "--last-release with no tag exits 1 and says so" "rc=$RC $OUT" "rc=1 no release tag"
VER=$(sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' "$R/package.json" | sed -n 1p)
g tag v0.0.1 HEAD~1
eq "--last-release = the newest v* tag behind HEAD" "$(bash "$R/test/select-suites.sh" --last-release 2>/dev/null)" "v0.0.1"
g commit -qam 'release' && g tag "v$VER"
eq "--last-release on the tagged release commit skips its own tag (v<package.json version>)" \
   "$(bash "$R/test/select-suites.sh" --last-release 2>/dev/null)" "v0.0.1"

echo "== --changed: a version bump is not a shared change =="
g tag bump-base
sed -i.bak 's/^\( *"version": *"\)[^"]*"/\19.9.9"/' "$R/package.json" && rm -f "$R/package.json.bak"
eq "package.json, version line only -> image" \
   "$(bash "$R/test/select-suites.sh" --changed bump-base 2>"$TMP/err" | paste -sd, -)" "image"
grep -qx '  package.json -> image (version bump only)' "$TMP/err" \
  && ok "…and says it is a version bump" \
  || ko "…and says it is a version bump" "$(cat "$TMP/err")" "  package.json -> image (version bump only)"
sed -i.bak 's/^\( *"private": *\)true/\1false/' "$R/package.json" && rm -f "$R/package.json.bak"
eq "package.json, another line too -> all $NSUITES suites" \
   "$(bash "$R/test/select-suites.sh" --changed bump-base 2>/dev/null | paste -sd, -)" "$ALL"

echo "== no suite can be forgotten =="
MISSING=""
for f in "$REPO"/test/*.test.sh; do
  rel="test/$(basename "$f")"
  bash "$SEL" --list | awk '{print $3}' | grep -qx "$rel" || MISSING="$MISSING $rel"
done
eq "every test/*.test.sh is the entry of a suite in suites.map" "${MISSING# }" ""

RUN_IDS=$(grep -oE '^ *run "[a-z0-9-]+"' "$REPO/test/run-all.sh" | sed 's/.*"\(.*\)"/\1/' | grep -vx container-half | sort -u)
MAP_IDS=$(bash "$SEL" --list | cut -d' ' -f1 | sort -u)
eq "run-all.sh runs exactly the suites of suites.map" \
   "$(printf '%s\n' "$RUN_IDS" | paste -sd, -)" "$(printf '%s\n' "$MAP_IDS" | paste -sd, -)"

OUT=$(bash "$REPO/test/run-all.sh" --suites conf,no-such-suite 2>&1); RC=$?
[ "$RC" -eq 2 ] && grep -q "unknown suite 'no-such-suite'" <<<"$OUT" \
  && ok "run-all.sh --suites refuses an unknown suite before running anything" \
  || ko "run-all.sh --suites refuses an unknown suite before running anything" "rc=$RC $OUT" "rc=2 unknown suite"
OUT=$(bash "$REPO/test/run-all.sh" --bogus 2>&1); RC=$?
eq "run-all.sh refuses an unknown option (exit 64)" "$RC" "64"

echo
echo "suite-map : $((PASS+FAIL)) run | ✔ $PASS | ❌ $FAIL"
[ "$FAIL" -eq 0 ]
