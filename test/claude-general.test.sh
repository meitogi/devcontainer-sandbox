#!/usr/bin/env bash
# Tests for bin/claude-general and bin/claude-memory (the two memory volumes)
# and their launchers post-start.d/77 and 78.
# Standalone — no root, no network, no Docker. Needs git and python3.
# Usage: bash test/claude-general.test.sh
#
# Everything runs against throwaway trees under a tmp dir: a fake volume, a
# fake ~/.claude, a fake workspace. The real ~/.claude is never read. There is
# no mount in here, so CLAUDE_GENERAL_MOUNTED / CLAUDE_MEMORY_MOUNTED say
# whether one is; the /proc/mounts read itself is covered by release-check.

set -uo pipefail

THIS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$THIS_DIR/.." && pwd)"
GEN="$REPO/bin/claude-general"
MEM="$REPO/bin/claude-memory"

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ✔ $1"; }
ko()   { FAIL=$((FAIL+1)); echo "  ❌ $1"; echo "      expected: $3"; echo "      actual:   $2"; }
eq()   { [ "$2" = "$3" ] && ok "$1" || ko "$1" "$2" "$3"; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) ko "$1" "$2" "…$3…" ;; esac; }
hasnt(){ case "$2" in *"$3"*) ko "$1" "$2" "no $3" ;; *) ok "$1" ;; esac; }

TMP=$(mktemp -d /tmp/claude-general-test.XXXXXX)
trap 'chmod -R u+w "${TMP:?}" 2>/dev/null; rm -rf "${TMP:?}"' EXIT

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@localhost GIT_CONFIG_GLOBAL=/dev/null
unset DC_PROJECT CLAUDE_GENERAL CLAUDE_GENERAL_MIRROR

N=0
fresh() {   # a new world: volume, home, env file
  N=$((N+1)); W="$TMP/w$N"
  mkdir -p "$W/vol" "$W/home" "$W/dc"
  export CLAUDE_GENERAL_DIR="$W/vol" CLAUDE_GENERAL_BASE="$REPO/assets/opt/claude-general" \
         CLAUDE_GENERAL_OVERLAY="$W/dc/claude-general" DEVC_CLAUDE_HOME="$W/home" \
         DEVC_ENV_FILE="$W/dc/.env" CLAUDE_GENERAL_MOUNTED=1 \
         DEVC_BASE_SKILLS="$W/no-skills" DEVC_EXT_SKILLS="$W/no-skills" DEVC_OVERLAY_SKILLS="$W/no-skills"
  : > "$W/dc/.env"
}
skill() { mkdir -p "$1/skills/$2"; printf -- '---\nname: %s\ndescription: d\n---\n' "$2" > "$1/skills/$2/SKILL.md"; }

echo "== rw : seed, link, commit =="
fresh; echo 'CLAUDE_GENERAL=rw' > "$W/dc/.env"
skill "$W/dc/claude-general" staged
out=$("$GEN" boot 2>&1); rc=$?
eq  "boot exits 0" "$rc" 0
has "an empty volume is seeded" "$out" "new volume seeded"
eq  "the image skeleton is there" "$(test -f "$W/vol/CLAUDE.md" && test -f "$W/vol/memory/MEMORY.md" && echo y)" y
eq  "the project's staged seed is there too" "$(test -f "$W/vol/skills/staged/SKILL.md" && echo y)" y
eq  "~/.claude/CLAUDE.md imports both files" "$(grep '^@' "$W/home/CLAUDE.md")" "@$W/vol/CLAUDE.md
@$W/vol/memory/MEMORY.md"
eq  "rules/general points at the volume" "$(readlink "$W/home/rules/general")" "$W/vol/rules"
eq  "each skill is a link" "$(readlink "$W/home/skills/staged")" "$W/vol/skills/staged"
eq  "the volume is a git repository with one commit" "$(git -C "$W/vol" rev-list --count HEAD)" 1
has "the verdict names the switch" "$out" "✓ claude-general: rw"
dirs() { python3 -c 'import json,sys;print(",".join(json.load(open(sys.argv[1])).get("permissions",{}).get("additionalDirectories",[])))' "$DEVC_CLAUDE_HOME/settings.json" 2>/dev/null; }
eq  "rw: the volume is a directory Claude may write" "$(dirs)" "$W/vol"

echo "== idempotent, and never over the user's own =="
echo 'mine' > "$W/vol/CLAUDE.md"; printf 'my own line\n' | cat - "$W/home/CLAUDE.md" > "$W/home/c" && mv "$W/home/c" "$W/home/CLAUDE.md"
mkdir -p "$W/home/skills/own" && echo own > "$W/home/skills/own/SKILL.md"
skill "$W/vol" own
out=$("$GEN" boot 2>&1)
eq  "a second boot does not reseed over an edited file" "$(cat "$W/vol/CLAUDE.md")" mine
eq  "the block is written once" "$(grep -c 'claude-general:begin' "$W/home/CLAUDE.md")" 1
eq  "the user's own line survives" "$(sed -n 1p "$W/home/CLAUDE.md")" "my own line"
eq  "a personal skill of the same name is not replaced" "$(cat "$W/home/skills/own/SKILL.md")" own
has "and the shadowing is said" "$out" "wins over the volume's: own"
eq  "the edit became a commit" "$(git -C "$W/vol" rev-list --count HEAD)" 2
rm -rf "${W:?}/vol/skills/staged"; "$GEN" boot >/dev/null 2>&1
eq  "a skill removed from the volume loses its link" "$(test -e "$W/home/skills/staged" || test -L "$W/home/skills/staged" || echo gone)" gone

echo "== off : an alias of classic, unplugged on a Reopen =="
echo 'CLAUDE_GENERAL=off' > "$W/dc/.env"
out=$("$GEN" boot 2>&1)
eq  "off reads as classic, one quiet line" "$out" "claude-general: general level : classic (as before)"
eq  "the import block is gone, the user's line stays" "$(cat "$W/home/CLAUDE.md")" "my own line"
eq  "rules/general is gone" "$(test -e "$W/home/rules/general" || echo gone)" gone
eq  "the personal skill stays" "$(cat "$W/home/skills/own/SKILL.md")" own
eq  "off: the right to write is withdrawn" "$(dirs)" ""
hasnt "off is not a warning" "$out" "⚠"

echo "== a volume Docker pre-filled with the skeleton : the staged content wins =="
fresh; echo 'CLAUDE_GENERAL=rw' > "$W/dc/.env"
cp -R "$REPO/assets/opt/claude-general/." "$W/vol/"          # what Docker copies into a new volume
mkdir -p "$W/dc/claude-general/memory"
echo 'staged rules' > "$W/dc/claude-general/CLAUDE.md"
printf -- '- [a](a.md)\n- [b](b.md)\n' > "$W/dc/claude-general/memory/MEMORY.md"
out=$("$GEN" boot 2>&1)
has "a pre-filled volume without a repository is seeded" "$out" "new volume seeded (with $W/dc/claude-general)"
eq  "the staged CLAUDE.md wins over the skeleton's" "$(cat "$W/vol/CLAUDE.md")" "staged rules"
eq  "the staged MEMORY.md wins over the skeleton's" "$(cat "$W/vol/memory/MEMORY.md")" "- [a](a.md)
- [b](b.md)"
eq  "the skeleton still fills what was not staged" "$(test -f "$W/vol/rules/.gitkeep" && echo y)" y
echo 'staged again' > "$W/dc/claude-general/CLAUDE.md"; echo 'edited' > "$W/vol/CLAUDE.md"; "$GEN" boot >/dev/null 2>&1
eq  "once the repository exists, the stage is never copied again" "$(cat "$W/vol/CLAUDE.md")" edited

echo "== ro : linked, never written =="
fresh; echo 'CLAUDE_GENERAL=rw' > "$W/dc/.env"; "$GEN" boot >/dev/null 2>&1
commits=$(git -C "$W/vol" rev-list --count HEAD)
export DEVC_CLAUDE_HOME="$W/home2"; mkdir "$W/home2"; echo 'CLAUDE_GENERAL=ro' > "$W/dc/.env"      # another project, read-only
echo extra > "$W/vol/memory/x.md"; chmod -R a-w "$W/vol"
out=$("$GEN" boot 2>&1)
echo '{"model":"opus","permissions":{"allow":["Bash(ls:*)"],"additionalDirectories":["/elsewhere"]}}' > "$W/home2/settings.json"; out=$("$GEN" boot 2>&1)
has "ro links" "$out" "✓ claude-general: ro"
eq  "ro: no right to write, the user's own settings untouched" "$(dirs) $(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print(d["model"],d["permissions"]["allow"][0])' "$W/home2/settings.json")" "/elsewhere opus Bash(ls:*)"
eq  "CLAUDE.md is imported" "$(grep -c '^@' "$W/home2/CLAUDE.md")" 2
eq  "nothing was committed from a read-only project" "$(git -C "$W/vol" rev-list --count HEAD)" "$commits"
"$GEN" commit --hook; eq "commit --hook exits 0 on a read-only volume" "$?" 0
echo 'CLAUDE_GENERAL=rw' > "$W/dc/.env"
has "rw on a read-only mount is named with its repair" "$("$GEN" boot 2>&1)" "CLAUDE_GENERAL=rw but the volume is mounted read-only"
chmod -R u+w "$W/vol"; echo 'CLAUDE_GENERAL=ro' > "$W/dc/.env"
out=$("$GEN" boot 2>&1)
has "ro on a writable mount is named with its repair" "$out" "CLAUDE_GENERAL=ro but the volume is mounted writable"
eq  "and still nothing is committed" "$(git -C "$W/vol" rev-list --count HEAD)" "$commits"

echo "== missing pieces warn, the boot goes on =="
fresh; echo 'CLAUDE_GENERAL=rw' > "$W/dc/.env"
out=$(CLAUDE_GENERAL_MOUNTED=0 "$GEN" boot 2>&1); rc=$?
eq  "no volume: exit 0" "$rc" 0
has "no volume with the key set: a warning" "$out" "⚠ claude-general: CLAUDE_GENERAL=rw but no volume is mounted"
eq  "no volume: nothing written in the image directory" "$(ls -A "$W/vol" | wc -l | tr -d ' ')" 0
echo 'CLAUDE_GENERAL=ro' > "$W/dc/.env"
has "no volume: the repair names the mount's variables" "$(CLAUDE_GENERAL_MOUNTED=0 "$GEN" boot 2>&1)" "claude-general mode ro (or devc initialize"
: > "$W/dc/.env"
hasnt "no volume and no key: silence" "$(CLAUDE_GENERAL_MOUNTED=0 "$GEN" boot 2>&1)" "⚠"
echo 'CLAUDE_GENERAL=ro' > "$W/dc/.env"; chmod a-w "$W/vol"
has "empty and read-only: named" "$("$GEN" boot 2>&1)" "the volume is empty and read-only here"
chmod u+w "$W/vol"; echo 'CLAUDE_GENERAL=maybe' > "$W/dc/.env"
out=$("$GEN" boot 2>&1)
has "an unknown value reads as classic, said" "$out" "is not classic, ro or rw — read as classic"
eq  "…and plugs nothing" "$(test -e "$W/home/rules/general" || test -e "$W/home/CLAUDE.md" || echo none)" none

echo "== scope guard : a writing project syncs its names =="
fresh; echo 'CLAUDE_GENERAL=rw' > "$W/dc/.env"
printf 'require("fs").appendFileSync(process.env.CLAUDE_GENERAL_DIR + "/.names", process.argv[2] + "\\n")\n' > "$W/guard.cjs"
CLAUDE_GENERAL_SCOPE_GUARD="$W/guard.cjs" "$GEN" boot >/dev/null 2>&1
eq  "rw: scope-guard --sync-names ran, before the commit" "$(git -C "$W/vol" show HEAD:.names 2>/dev/null)" "--sync-names"
echo 'CLAUDE_GENERAL=ro' > "$W/dc/.env"; chmod -R a-w "$W/vol"
CLAUDE_GENERAL_SCOPE_GUARD="$W/guard.cjs" "$GEN" boot >/dev/null 2>&1; chmod -R u+w "$W/vol"
eq  "ro: it does not run" "$(wc -l < "$W/vol/.names" | tr -d ' ')" 1
echo 'process.exit(3)' > "$W/guard.cjs"; echo 'CLAUDE_GENERAL=rw' > "$W/dc/.env"
has "a failing guard is a warning, the boot goes on" "$(CLAUDE_GENERAL_SCOPE_GUARD="$W/guard.cjs" "$GEN" boot 2>&1)" "scope-guard --sync-names failed"
hasnt "no guard installed: nothing said" "$("$GEN" boot 2>&1)" "scope-guard"

echo "== mirror and restore =="
fresh; printf 'CLAUDE_GENERAL=rw\nCLAUDE_GENERAL_MIRROR=%s\n' "$W/mirror" > "$W/dc/.env"
"$GEN" boot >/dev/null 2>&1
eq  "the first commit creates the mirror" "$(git -C "$W/mirror" rev-list --count HEAD)" 1
echo one > "$W/vol/memory/one.md"; "$GEN" commit >/dev/null 2>&1
eq  "a commit reaches the mirror's working tree" "$(cat "$W/mirror/memory/one.md" 2>/dev/null)" one
# the other machine: the mirror has the history, this volume is a fresh skeleton
export CLAUDE_GENERAL_DIR="$W/vol2"; mkdir "$W/vol2"; echo local > "$W/vol2/CLAUDE.md"
out=$("$GEN" restore 2>&1); rc=$?
eq  "restore exits 0" "$rc" 0
eq  "the volume holds the mirror's files" "$(cat "$W/vol2/memory/one.md" 2>/dev/null)" one
eq  "what was there is archived first" "$(tar -xzOf "$W"/home/backups/claude-general-*.tgz ./CLAUDE.md 2>/dev/null)" local
echo two > "$W/mirror/memory/two.md"; git -C "$W/mirror" add -A; git -C "$W/mirror" -c user.name=t -c user.email=t@t commit -qm two
"$GEN" restore >/dev/null 2>&1
eq  "a later restore fast-forwards" "$(cat "$W/vol2/memory/two.md" 2>/dev/null)" two
eq  "status is read-only and exits 0" "$("$GEN" status >/dev/null 2>&1; echo $?)" 0

echo "== mode : the switch by command =="
fresh; printf '# keep me\nDC_PROJECT=demo\nCLAUDE_GENERAL=ro\nOTHER=1\nCLAUDE_GENERAL=ro\n' > "$W/dc/.env"
out=$("$GEN" mode 2>&1); rc=$?
eq  "mode with no value exits 0" "$rc" 0
has "mode shows the switch" "$out" "CLAUDE_GENERAL=ro"
has "mode says what the value means" "$out" "means    the general level is read, a write fails"
has "mode shows the real mount" "$out" "mount    writable"
has "a mount that disagrees with the switch is named" "$out" "changes at the next Rebuild Container"
out=$("$GEN" mode rw 2>&1); rc=$?
eq  "mode rw exits 0" "$rc" 0
eq  "mode rw: one active CLAUDE_GENERAL line, in place, the rest kept" "$(cat "$W/dc/.env")" "# keep me
DC_PROJECT=demo
CLAUDE_GENERAL=rw
OTHER=1
CLAUDE_GENERAL_MODE=rw
CLAUDE_GENERAL_MOUNT=volume
CLAUDE_GENERAL_READ_ONLY=false"
has "mode says the mount follows at the next recreate" "$out" "at the next Rebuild Container"
out=$("$GEN" mode off 2>&1)
eq  "mode off writes classic and no mount variable" "$(grep -E '^CLAUDE_GENERAL' "$W/dc/.env" | tr '\n' ' ')" "CLAUDE_GENERAL=classic "
has "mode classic prints what it means" "$out" "classic: nothing general is plugged, auto memory stays in"
has "…and that the mount goes at the next Rebuild" "$out" "none (an empty tmpfs) at the next Rebuild Container"
"$GEN" mode ro >/dev/null 2>&1
eq  "mode ro: the volume, read-only" "$(grep -E '^CLAUDE_GENERAL' "$W/dc/.env" | tr '\n' ' ')" "CLAUDE_GENERAL=ro CLAUDE_GENERAL_MODE=ro CLAUDE_GENERAL_MOUNT=volume "
printf 'CLAUDE_GENERAL_VOLUME=claude-general-off-demo\n' >> "$W/dc/.env"; "$GEN" mode rw >/dev/null 2>&1
eq  "the old off's stand-in is withdrawn, the short form's MODE follows" "$(grep -E '^CLAUDE_GENERAL_(MODE|VOLUME)=' "$W/dc/.env")" "CLAUDE_GENERAL_MODE=rw"
"$GEN" mode maybe >/dev/null 2>&1; rc=$?
eq  "an unknown mode is refused, .env untouched" "$rc $(grep '^CLAUDE_GENERAL=' "$W/dc/.env")" "2 CLAUDE_GENERAL=rw"
printf '    volumes:\n      - claude-general:%s:ro\n' "$W/vol" > "$W/dc/docker-compose.yml"
has "a literal mode in the compose file is named: .env cannot widen it" "$("$GEN" mode rw 2>&1)" "the compose file fixes it to :ro"
printf '    volumes:\n      - type: ${CLAUDE_GENERAL_MOUNT:-tmpfs}\n        source: ${CLAUDE_GENERAL_MOUNT:+claude-general}\n        target: %s\n        read_only: true\n      - other:/x\n' "$W/vol" > "$W/dc/docker-compose.yml"
has "…in the long form too (read_only: true)" "$("$GEN" mode rw 2>&1)" "the compose file fixes it to :ro"
sed -i 's/read_only: true/read_only: ${CLAUDE_GENERAL_READ_ONLY:-true}/' "$W/dc/docker-compose.yml"
hasnt "…and a variable is no literal" "$("$GEN" mode rw 2>&1)" "fixes it"

echo "== claude-memory =="
fresh
export CLAUDE_MEMORY_DIR="$W/mem" CLAUDE_MEMORY_WORKSPACE="$W/ws" CLAUDE_MEMORY_MOUNTED=1
mkdir -p "$W/mem" "$W/ws/apps/my.site" "$W/ws/apps/quiet"
git init -q "$W/ws"; git init -q "$W/ws/apps/my.site"; git init -q "$W/ws/apps/quiet"
slug() { printf '%s' "$1" | sed 's/[^A-Za-z0-9]/-/g'; }
old_root="$W/home/projects/$(slug "$W/ws")/memory"; old_site="$W/home/projects/$(slug "$W/ws/apps/my.site")/memory"
mkdir -p "$old_root" "$old_site" "$W/home/projects/$(slug "$W/ws/apps/quiet")/memory"
echo '- [a](a.md)' > "$old_root/MEMORY.md"; echo a > "$old_root/a.md"; echo '- [s](s.md)' > "$old_site/MEMORY.md"
mkdir -p "$W/ws/.claude"; echo '{"permissions":{"allow":["Bash(ls:*)"]}}' > "$W/ws/.claude/settings.local.json"
echo 'CLAUDE_GENERAL=rw' > "$W/dc/.env"
out=$("$MEM" boot 2>&1); rc=$?
eq  "boot exits 0" "$rc" 0
eq  "the workspace root points at _root, its other keys kept" \
    "$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print(d["autoMemoryDirectory"],d["permissions"]["allow"][0])' "$W/ws/.claude/settings.local.json")" "$W/mem/_root Bash(ls:*)"
eq  "its memories are copied" "$(cat "$W/mem/_root/a.md")" a
eq  "and the original is still there" "$(cat "$old_root/a.md")" a
eq  "a repository with memories is found from its slug" \
    "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["autoMemoryDirectory"])' "$W/ws/apps/my.site/.claude/settings.local.json")" "$W/mem/apps/my.site"
eq  "a repository without memories is left alone" "$(test -e "$W/ws/apps/quiet/.claude" || echo untouched)" untouched
eq  "the settings file stays out of git status" "$(git -C "$W/ws/apps/my.site" status --porcelain | wc -l | tr -d ' ')" 0
eq  "the volume is a git repository" "$(git -C "$W/mem" rev-list --count HEAD)" 1
echo newer > "$W/mem/_root/a.md"; "$MEM" boot >/dev/null 2>&1
eq  "a second boot never copies over the volume" "$(cat "$W/mem/_root/a.md")" newer
( cd "$W/ws/apps/quiet" && "$MEM" link >/dev/null 2>&1 )
eq  "link takes the current repository" "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["autoMemoryDirectory"])' "$W/ws/apps/quiet/.claude/settings.local.json")" "$W/mem/apps/quiet"
git -C "$W/ws/apps/quiet" add -f .claude/settings.local.json; echo '{}' > "$W/ws/apps/quiet/.claude/settings.local.json"
has "a tracked settings file is refused, said" "$("$MEM" link "$W/ws/apps/quiet" 2>&1)" "is tracked by git"
out=$(CLAUDE_MEMORY_MOUNTED=0 "$MEM" boot 2>&1)
hasnt "no volume: nothing changes, no warning" "$out" "⚠"

# A tree's state: every path, its type, mode, link target and content hash.
snap() { (cd "$1" && find . -printf '%p %y %m %l\n' | sort && find . -type f -print0 | sort -z | xargs -0r md5sum); }

echo "== classic : the default, as before =="
fresh; unset CLAUDE_MEMORY_DIR CLAUDE_MEMORY_WORKSPACE CLAUDE_MEMORY_MOUNTED
export CLAUDE_MEMORY_DIR="$W/mem" CLAUDE_MEMORY_WORKSPACE="$W/ws" CLAUDE_MEMORY_MOUNTED=1
mkdir -p "$W/mem" "$W/ws/apps/site" "$W/home/skills/own" "$W/home/projects/$(slug "$W/ws")/memory"
git init -q "$W/ws"; git init -q "$W/ws/apps/site"
echo '- [a](a.md)' > "$W/home/projects/$(slug "$W/ws")/memory/MEMORY.md"
echo 'my own line' > "$W/home/CLAUDE.md"; echo own > "$W/home/skills/own/SKILL.md"
echo '{"model":"opus","permissions":{"additionalDirectories":["/elsewhere"]}}' > "$W/home/settings.json"
skill "$W/vol" shared; echo general > "$W/vol/CLAUDE.md"; printf 'DC_PROJECT=demo\nOTHER=1\n' > "$W/dc/.env"
before_home=$(snap "$W/home"); before_ws=$(snap "$W/ws"); before_vol=$(snap "$W/vol"); before_env=$(cat "$W/dc/.env")
out=$("$GEN" boot 2>&1; "$MEM" boot 2>&1)
eq  "unset is classic: one quiet line, nothing from claude-memory" "$out" "claude-general: general level : classic (as before)"
eq  "classic: ~/.claude byte-identical (CLAUDE.md, settings.json, skills, memory)" "$(snap "$W/home")" "$before_home"
eq  "classic: the workspace byte-identical (no settings.local.json)" "$(snap "$W/ws")" "$before_ws"
eq  "classic: the volumes untouched — no seed, no repository" "$(snap "$W/vol") $(ls -A "$W/mem" | wc -l)" "$before_vol 0"
eq  "classic: .env untouched" "$(cat "$W/dc/.env")" "$before_env"
echo 'CLAUDE_GENERAL=classic' >> "$W/dc/.env"
eq  "CLAUDE_GENERAL=classic: the same line" "$("$GEN" boot 2>&1)" "claude-general: general level : classic (as before)"

echo "== classic after ro / rw : what was plugged is taken back =="
sed -i 's/^CLAUDE_GENERAL=.*/CLAUDE_GENERAL=rw/' "$W/dc/.env"
mkdir -p "$W/ws/apps/site/.claude"; echo '{"permissions":{"allow":["Bash(ls:*)"]}}' > "$W/ws/apps/site/.claude/settings.local.json"
"$GEN" boot >/dev/null 2>&1; "$MEM" boot >/dev/null 2>&1; "$MEM" link "$W/ws/apps/site" >/dev/null 2>&1
eq  "rw plugged it all (block, rules, skill, grant, two autoMemoryDirectory)" \
    "$(grep -c '^@' "$W/home/CLAUDE.md") $(readlink "$W/home/skills/shared") $(dirs) $(grep -l autoMemoryDirectory "$W/ws/.claude/settings.local.json" "$W/ws/apps/site/.claude/settings.local.json" | wc -l)" \
    "2 $W/vol/skills/shared /elsewhere,$W/vol 2"
sed -i 's/^CLAUDE_GENERAL=.*/CLAUDE_GENERAL=classic/' "$W/dc/.env"
out=$("$GEN" boot 2>&1; "$MEM" boot 2>&1)
eq  "classic unplugs: the user's CLAUDE.md as it was" "$(cat "$W/home/CLAUDE.md")" "my own line"
eq  "…no rules link, no skill link, the personal skill kept" "$(test -e "$W/home/rules/general" || test -L "$W/home/skills/shared" || cat "$W/home/skills/own/SKILL.md")" own
eq  "…the grant withdrawn, the user's own entry kept" "$(dirs)" "/elsewhere"
has "…claude-memory says what it took back" "$out" "autoMemoryDirectory removed from 2 settings file(s)"
eq  "…a settings file we created is removed" "$(test -e "$W/ws/.claude/settings.local.json" || echo gone)" gone
eq  "…a file with other keys keeps them" "$(cat "$W/ws/apps/site/.claude/settings.local.json" | python3 -c 'import json,sys;d=json.load(sys.stdin);print(sorted(d), d["permissions"]["allow"][0])')" "['permissions'] Bash(ls:*)"
eq  "…the memories stay in the volume" "$(cat "$W/mem/_root/MEMORY.md")" "- [a](a.md)"
echo '{"autoMemoryDirectory":"/somewhere/else"}' > "$W/ws/.claude/settings.local.json"
"$MEM" boot >/dev/null 2>&1
eq  "…a value that is not ours is never removed" "$(cat "$W/ws/.claude/settings.local.json")" '{"autoMemoryDirectory":"/somewhere/else"}'

echo "== classic : the two opt-in skills merge no hook (bin/sync-skills) =="
SYNC="$REPO/bin/sync-skills"
sk() { DEVC_BASE_SKILLS="$1" DEVC_EXT_SKILLS="$W/no-skills" DEVC_OVERLAY_SKILLS="$W/no-skills" DEVC_CLAUDE_HOME="$2" "$SYNC" >/dev/null 2>&1; }
mkdir -p "$W/skills-without"; cp -R "$REPO/assets/opt/skills/." "$W/skills-without/"; rm -rf "$W/skills-without/claude-general" "$W/skills-without/scope-guard"
printf 'DC_PROJECT=demo\n' > "$W/dc/.env"
mkdir -p "$W/h-ref" "$W/h-classic"; echo '{"model":"opus"}' > "$W/h-ref/settings.json"; cp "$W/h-ref/settings.json" "$W/h-classic/settings.json"
sk "$W/skills-without" "$W/h-ref"; sk "$REPO/assets/opt/skills" "$W/h-classic"
# The hook commands carry the directory they were read from: the same in both.
ref=$(sed "s#$W/skills-without#<S>#g" "$W/h-ref/settings.json" | md5sum); cls() { sed "s#$REPO/assets/opt/skills#<S>#g" "$W/h-classic/settings.json" | md5sum; }
eq  "classic: settings.json byte-identical to an image without the two skills" "$(cls)" "$ref"
eq  "classic: no scope-guard, no claude-general command" "$(grep -c 'scope-guard\|claude-general' "$W/h-classic/settings.json")" 0
echo 'CLAUDE_GENERAL=ro' >> "$W/dc/.env"; sk "$REPO/assets/opt/skills" "$W/h-classic"
eq  "ro: the guard, the sort and the SessionEnd commit are merged" "$(grep -c 'scope-guard/\|claude-general/' "$W/h-classic/settings.json")" 3
sed -i 's/^CLAUDE_GENERAL=.*/CLAUDE_GENERAL=classic/' "$W/dc/.env"; sk "$REPO/assets/opt/skills" "$W/h-classic"
eq  "classic after ro: pruned, settings.json byte-identical again" "$(cls)" "$ref"

echo "== the launchers =="
for f in 77-claude-general 78-claude-memory; do
  eq "$f declares @required false" "$(awk '/^# @required/ { print $NF; exit }' "$REPO/assets/opt/hooks/post-start.d/$f.sh")" false
done
eq "77 exits 0 with the command missing" "$(PATH=/usr/bin:/bin bash "$REPO/assets/opt/hooks/post-start.d/77-claude-general.sh" >/dev/null 2>&1; echo $?)" 0

echo
echo "claude-general: $PASS pass / $FAIL fail"
[ "$FAIL" -eq 0 ]
