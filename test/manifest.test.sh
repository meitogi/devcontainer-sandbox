#!/usr/bin/env bash
# Tree invariants for the base-image repo. The directory layout IS the COPY
# manifest (assets/opt → /opt/devcontainer/base, assets/etc-firewall →
# /etc/devcontainer-firewall, bin → /usr/local/bin), so a stray file here
# fails a test instead of shipping.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"

# Container-side suite. On macOS it would emit a wall of `stat: illegal
# option -- c` and `declare: -A: invalid option` instead of a verdict —
# refuse up front and name the working alternative.
require_gnu_env() {
  local why=""
  stat -c '%a' "$REPO/package.json" >/dev/null 2>&1 || why="GNU stat"
  [ "${BASH_VERSINFO[0]}" -ge 4 ] || why="${why:+$why + }bash 4+ (found $BASH_VERSION)"
  [ -z "$why" ] && return 0
  echo "✗ $(basename "$0") needs $why — run it INSIDE the devcontainer." >&2
  echo "  Host-side, the docker-dependent checks live in test/run-image-suites.sh." >&2
  exit 2
}
require_gnu_env

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); printf '  ✔ %s\n' "$1"; }
ko()   { FAIL=$((FAIL+1)); printf '  ✘ %s\n' "$1" >&2; }
check(){ if eval "$2"; then ok "$1"; else ko "$1"; fi }

echo "== top-level layout =="
EXPECTED_TOP=".dockerignore .github .gitignore AGENTS.md CLAUDE.md Dockerfile EXTENDING.md LICENSE NEXT-UPDATE.md README.md RELEASING.md TESTING.md assets bin cc-versions.json docs keeper package.json stacks test"
# .claude/ and .worktrees/ are local tooling — worktree-guard puts worktrees
# under .claude/worktrees/ — and the Dockerfile COPYs named paths only, so they
# never reach the image. Any other stray entry still fails.
ACTUAL_TOP="$(ls -A | grep -vxE '\.git|\.claude|\.worktrees' | sort | tr '\n' ' ' | sed 's/ $//')"
check "top-level entries are exactly the manifest" \
  "[ \"\$ACTUAL_TOP\" = \"\$(printf '%s' \"\$EXPECTED_TOP\")\" ]" \
  || { echo "    expected: $EXPECTED_TOP"; echo "    actual:   $ACTUAL_TOP"; }

echo "== bin/ (→ /usr/local/bin) =="
EXPECTED_BIN="agent-browser boot-summary claude-account claude-general claude-memory compile-policy.py creds-watch devc-conf.sh devc-hook devc-sweep ext-patches-sync ext-patches-update firewall-blocks firewall-digest.sh firewall-docker-setup.sh init-firewall.sh install-extensions ll-router mitm-init.sh notify outbound-tester reload-firewall restore-ext-patches session-hibernate sync-creds sync-skills test-firewall.sh vscode-logs-mirror"
ACTUAL_BIN="$(ls bin | sort | tr '\n' ' ' | sed 's/ $//')"
check "bin/ holds exactly the 28 shipped binaries" "[ \"\$ACTUAL_BIN\" = \"\$EXPECTED_BIN\" ]"
# Mode bits via stat, not `test -x` — /workspace can be a Docker Desktop
# `fakeowner` mount where access(2) reports every file executable. git and
# docker COPY both honour the real mode, which is what ships.
has_exec() { local m; m="$(stat -c '%a' "$1")"; [ $(( 8#$m & 8#111 )) -ne 0 ]; }
for f in bin/*; do
  base="$(basename "$f")"
  if [ "$base" = "firewall-digest.sh" ] || [ "$base" = "devc-conf.sh" ]; then
    check "$base is NOT executable (sourced library)" "! has_exec '$f'"
  else
    check "$base is executable" "has_exec '$f'"
  fi
done

echo "== assets/opt (→ /opt/devcontainer/base) =="
EXPECTED_OPT="claude-general hooks knowledge shell-init.sh skills zshrc"
ACTUAL_OPT="$(ls assets/opt | sort | tr '\n' ' ' | sed 's/ $//')"
check "assets/opt holds exactly claude-general hooks knowledge shell-init.sh skills zshrc" "[ \"\$ACTUAL_OPT\" = \"\$EXPECTED_OPT\" ]"
check "on-create.d has 2 fragments"   "[ \"\$(ls assets/opt/hooks/on-create.d/*.sh | wc -l)\" -eq 2 ]"
check "post-create.d has 4 fragments" "[ \"\$(ls assets/opt/hooks/post-create.d/*.sh | wc -l)\" -eq 4 ]"
check "post-start.d has 26 fragments" "[ \"\$(ls assets/opt/hooks/post-start.d/*.sh | wc -l)\" -eq 26 ]"
check "skills/ has 13 dirs and no loader script" \
  "[ \"\$(find assets/opt/skills -mindepth 1 -maxdepth 1 -type d | wc -l)\" -eq 13 ] && [ ! -e assets/opt/skills/sync-skills.sh ]"
# The hook that runs the resolver must not prefer a project's v2 loader: that
# branch installed the workspace layer alone and dropped base + ext silently.
check "75-skills-sync does not prefer a workspace loader" \
  "! grep -q '/workspace/.devcontainer/skills/sync-skills' assets/opt/hooks/post-start.d/75-skills-sync.sh"
# visual-loop ships its tools, rather than naming tools it does not ship. The
# skill used to spell `.devcontainer/claude/scripts/...` — a path only the repo
# it was authored in has — so for every consumer it described a toolbox that was
# not there. gate.mjs is deliberately excluded: it shells out to two project
# aggregators whose output shape the image cannot enforce.
check "visual-loop bakes its ten tools and their lib" \
  "[ \"\$(ls assets/opt/skills/visual-loop/scripts/*.mjs | wc -l)\" -eq 10 ] && [ -f assets/opt/skills/visual-loop/lib/colors.mjs ] && [ -f assets/opt/skills/visual-loop/package-lock.json ]"
# The defect itself, made unrepeatable. sync-skills copies only the .skill.md out
# to ~/.claude/commands/, and rewrites prefixes in hooks.json alone — never in
# prose — so a workspace path written in a skill body resolves nowhere.
check "no baked skill names a workspace script path" \
  "! grep -rq '\.devcontainer/claude/scripts' assets/opt/skills/"
# The skills tree is .mjs and was parsed by nothing: the bash -n sweep below
# covers *.sh only. --check parses without executing.
NODECHK_FAIL=0
while IFS= read -r -d '' f; do
  node --check "$f" || { NODECHK_FAIL=1; echo "    node --check failed: $f" >&2; }
done < <(find assets/opt/skills \( -name '*.mjs' -o -name '*.js' \) -not -path '*/node_modules/*' -print0)
check "node --check on every shipped skill script" "[ \$NODECHK_FAIL -eq 0 ]"
# Every /opt path a baked skill spells must exist in the tree that becomes /opt.
# This is what would have caught the dead figma-plugin/ link the skill shipped.
OPTREF_FAIL=0
while IFS= read -r ref; do
  rel="assets/opt/${ref#/opt/devcontainer/base/}"
  [ -e "$rel" ] || { OPTREF_FAIL=1; echo "    names a path the image does not ship: $ref" >&2; }
done < <(grep -rhoE '/opt/devcontainer/base/skills/visual-loop/[A-Za-z0-9_./-]+' assets/opt/skills/ | sed 's/[.,)]*$//' | sort -u)
check "every /opt path visual-loop names exists in the tree" "[ \$OPTREF_FAIL -eq 0 ]"

# floating-perms is deliberately NOT shipped: it drives the VS Code extension
# patches, so its hooks only make sense in the dogfood that carries them.
check "floating-perms does not ship in the image" "[ ! -d assets/opt/skills/floating-perms ]"
# One fact per line in a fragment. Five of them used to draw a `╔═══╗` each,
# independently, so they stacked — and the update probe spent eight framed
# lines on a single fact. The frame is now the boot panel's alone, and the
# panel is bin/boot-summary, not a fragment.
# The boot panel prints this URL to whoever just got a warning. A link into
# the repository is only as good as the file at the end of it.
check "the doc the boot panel links to exists" "[ -f docs/boot-warnings.md ] && [ -f docs/index.md ]"
check "boot-summary links both docs pages" \
  "grep -q 'blob/master/docs' bin/boot-summary && grep -q 'boot-warnings.md' bin/boot-summary && grep -q 'index.md' bin/boot-summary"
# Every boot, not only the ones that went wrong: a link nobody has seen is a
# link nobody finds when they finally need it.
check "the docs link is printed on a clean boot too" \
  "[ \"\$(grep -c 'DOCS_BASE' bin/boot-summary)\" -ge 3 ]"
# Nothing else in this repo validates a markdown link, in either direction, and
# the panel hands every container the entry point of this tree. A dead link here
# ships twice: once at the URL, once on disk.
# The second half is the price of baking docs/ into the image. Inside the image
# the tree sits at /opt/devcontainer/base/docs/ with no repository around it, so
# a relative link that climbs out of docs/ resolves to nothing there while
# looking correct on GitHub. Links leaving docs/ must be absolute URLs.
if python3 - <<'PY'
import os, re, sys
bad = []
for dirpath, _, files in os.walk('docs'):
    for name in sorted(files):
        if not name.endswith('.md'):
            continue
        path_md = os.path.join(dirpath, name)
        with open(path_md, encoding='utf-8') as fh:
            text = fh.read()
        if text.count('\n```') % 2 or text.startswith('```'):
            bad.append('odd number of code fences in %s' % path_md)
        for line_no, line in enumerate(text.split('\n'), 1):
            if line.startswith('```') and ' ' in line.rstrip():
                bad.append('text after a fence marker  %s:%d' % (path_md, line_no))
        for target in re.findall(r'\]\(([^)\s]+)', text):
            if re.match(r'^(https?:|mailto:|#)', target):
                continue
            rel = target.split('#', 1)[0]
            if not rel:
                continue
            resolved = os.path.normpath(os.path.join(dirpath, rel))
            if not os.path.exists(resolved):
                bad.append('dead link     %s -> %s' % (path_md, target))
            elif resolved != 'docs' and not resolved.startswith('docs' + os.sep):
                bad.append('escapes docs/ %s -> %s  (use an absolute URL)' % (path_md, target))
for line in bad:
    print('    ' + line, file=sys.stderr)
sys.exit(1 if bad else 0)
PY
then DOCLINKS=0; else DOCLINKS=1; fi
check "docs/: every link resolves, none escapes docs/, every fence closes" "[ $DOCLINKS -eq 0 ]"
# One tree, two surfaces: the same bytes serve the URL the panel prints and the
# agent reading from disk, so there is no second copy to drift.
check "the docs tree is baked into the image" \
  "grep -q '^COPY docs/ /opt/devcontainer/base/docs/$' Dockerfile"
check "no lifecycle fragment draws a box — the frame is bin/boot-summary's" \
  "! grep -rq '╔' assets/opt/hooks/"
# One vocabulary on the boot path: ✓ success, ⚠ warning, ✗ failure, → step, and
# the colour carries the state (bin/boot-summary's table, applied by devc-hook's
# router). Success used to be spelled three ways — ✅ in init-firewall, ✓ in six
# files, ✔ in test-firewall — and test-firewall grepped its own glyphs, so a
# spelling was load-bearing without anything saying so.
#
# Scoped to lines that PRINT: devc-hook's alias table names the legacy spellings
# on purpose (it normalises third-party fragments), and the suites under
# assets/etc-firewall/tests/ keep their own ✔/❌, which run-image-suites.sh greps.
check "the boot path speaks one vocabulary (✓ ⚠ ✗ →)" \
  "! grep -rqE '^[^#]*(echo|printf|print\\()[^#]*(✅|✔|❌|✘|⚠️|ℹ️)' bin/ assets/opt/hooks/"
check "knowledge/ has 10 files" "[ \"\$(find assets/opt/knowledge -type f | wc -l)\" -eq 10 ]"
# The count alone goes stale and says nothing about whether a new topic is
# reachable. INDEX.md is what Claude reads to decide which file to load, so a
# topic nobody links is a topic nobody loads — the split rule's whole point.
for k in assets/opt/knowledge/*.md; do
  [ "${k##*/}" = "INDEX.md" ] && continue
  check "INDEX.md links ${k##*/}" "grep -q '](${k##*/})' assets/opt/knowledge/INDEX.md"
done

echo "== forbidden content =="
check "no .local overlay anywhere under assets/" "[ -z \"\$(find assets -name '*.local' -o -name '*.local.*' -not -name '*.local.txt.example' -not -name '*.example' | head -1)\" ]"
check "no .DS_Store anywhere" "[ -z \"\$(find . -name .DS_Store -not -path './.git/*' | head -1)\" ]"
# A directory COPY takes what is on disk, tracked or not, so debris under a
# COPY source ships in the image. .dockerignore is the guard; this asserts the
# guard covers the one that actually appeared — __pycache__ from the patchers.
check ".dockerignore excludes __pycache__ from the build context" \
  "grep -q '__pycache__' .dockerignore"
# 3-level model : the image's own allowlist lives in domains.d/00-base.txt.
# domains.txt stays a PROJECT-layer filename — the bake overlays the project
# copy into /etc, so shipping one here would shadow-merge with every project.
check "no project-layer domains.txt ships in the image" "[ ! -f assets/etc-firewall/domains.txt ]"
check "base allowlist domains.d/00-base.txt ships in the image" "[ -s assets/etc-firewall/domains.d/00-base.txt ]"

echo "== assets/etc-firewall (→ /etc/devcontainer-firewall) =="
EXPECTED_ETC="addons dnsmasq.conf domains.d policy.d tests"
ACTUAL_ETC="$(ls assets/etc-firewall | sort | tr '\n' ' ' | sed 's/ $//')"
check "etc-firewall holds exactly addons dnsmasq.conf domains.d policy.d tests" "[ \"\$ACTUAL_ETC\" = \"\$EXPECTED_ETC\" ]"

echo "== no unguarded workspace dependency =="
# The regression this catches: a hook whose only implementation lives at a
# /workspace/.devcontainer/... path is dead on a project that ships nothing
# but the compose files — silently, because the hooks warn and exit 0. Every
# workspace reference must therefore be paired with a baked fallback (an
# /opt/devcontainer/base or /usr/local/bin path) in the same file.
WS_FAIL=""
while IFS= read -r -d '' f; do
  grep -q '/workspace/\.devcontainer/' "$f" || continue
  # Reading project *data* is fine (firewall overlay, .env, hooks dir, and
  # everything a machine writes under tmp/ : the lifecycle logs, the setup
  # markers, the notify queue, the patcher cache); it is delegating *behaviour*
  # that must have a fallback.
  grep -qE '/(opt/devcontainer/base|usr/local/bin)/' "$f" && continue
  grep -qE '/workspace/\.devcontainer/(firewall|tmp|hooks|pending|\.env)' "$f" && continue
  # Explicit opt-out for a hook whose fallback is inlined rather than baked.
  grep -q '# workspace-optional:' "$f" && continue
  WS_FAIL="$WS_FAIL ${f#assets/opt/hooks/}"
done < <(find assets/opt/hooks -name '*.sh' -print0)
check "every hook delegating to a workspace script has a baked fallback" "[ -z \"\$WS_FAIL\" ]" \
  || echo "    offending: $WS_FAIL"

echo "== syntax sweeps =="
BASHN_FAIL=0
while IFS= read -r -d '' f; do
  bash -n "$f" || { BASHN_FAIL=1; echo "    bash -n failed: $f" >&2; }
# test/ is swept too: the host-side suites there are never syntax-checked by
# running them (this half has no Docker), so without this a typo in one would
# only surface on the host, mid-run, after minutes of setup.
done < <(find bin assets/opt/hooks assets/etc-firewall/tests test -name '*.sh' -print0; printf '%s\0' bin/devc-hook bin/reload-firewall bin/firewall-blocks)
check "bash -n on every shipped shell script" "[ \$BASHN_FAIL -eq 0 ]"
check "compile-policy.py parses" "python3 -c \"import ast; ast.parse(open('bin/compile-policy.py').read())\""
PYADDON_FAIL=0
for f in assets/etc-firewall/addons/*.py; do
  python3 -c "import ast; ast.parse(open('$f').read())" || PYADDON_FAIL=1
done
check "every firewall addon parses" "[ \$PYADDON_FAIL -eq 0 ]"

echo "== init-firewall: the exit status is the firewall, not the debug dump =="
# Measured 2026-10-05 on symptems: the debug dump at the end of init-firewall.sh
# decided the script's exit status. A firewall that printed "✓ Firewall ready"
# failed the onCreate phase with rc=1, VS Code re-ran the whole flow, and every
# fragment after it was replayed at post-start. These three keep that shape.
check "init-firewall.sh ends on an explicit exit 0" \
  "[ \"\$(grep -vE '^[[:space:]]*(#|$)' bin/init-firewall.sh | tail -1 | tr -d '[:space:]')\" = 'exit0' ]"
# The logical line only — one continuation, no further lookahead. A plain
# `grep -A1 … | grep -q '||'` passed on an unguarded group, because the `chmod
# … || true` that follows it answered for it.
dump_group_guarded() {
  python3 - "$1" <<'PYDUMP'
import sys
lines = open(sys.argv[1]).read().split("\n")
for i, l in enumerate(lines):
    if "} > /tmp/iptables-dump.txt" not in l:
        continue
    logical = l
    while logical.rstrip().endswith("\\") and i + 1 < len(lines):
        i += 1
        logical += lines[i]
    sys.exit(0 if "||" in logical else 1)
sys.exit(1)
PYDUMP
}
check "the /tmp/iptables-dump.txt group cannot fail the script" \
  "dump_group_guarded bin/init-firewall.sh"
# `writer | head -n` under pipefail fails whenever the writer is still writing
# when head exits — measured in this image: `seq 1 200000 | head -30` 200/200,
# `seq 1 400 | head -30` 0/200 (the 64 KiB pipe buffer is the boundary). Every
# such pipeline here must sit on the left of a `||`.
HEAD_FAIL=""
while IFS= read -r l; do
  case "$l" in *'||'*) continue ;; esac
  HEAD_FAIL="$HEAD_FAIL $l"
done < <(grep -n '| head' bin/init-firewall.sh | grep -vE '^[0-9]+:[[:space:]]*#')
check "every '| head' in init-firewall.sh is guarded against SIGPIPE" "[ -z \"\$HEAD_FAIL\" ]" \
  || echo "    unguarded:$HEAD_FAIL"

echo "== Dockerfile COPY sources exist =="
COPY_FAIL=0
while IFS= read -r src; do
  [ -e "$src" ] || { COPY_FAIL=1; echo "    missing COPY source: $src" >&2; }
done < <(grep -E '^COPY ' Dockerfile | grep -v -- '--from=' | awk '{print $2}' | sed 's:/$::')
check "every Dockerfile COPY source exists in the tree" "[ \$COPY_FAIL -eq 0 ]"

echo "== dispatcher resolves the image layout =="
EMPTY="$(mktemp -d)"
for phase in on-create post-create post-start; do
  out="$(DEVC_BASE_HOOKS="$REPO/assets/opt/hooks" DEVC_OVERLAY_HOOKS="$EMPTY/hooks" DEVC_CONFIG_DIR="$EMPTY" bash bin/devc-hook "$phase" --dry-run)"
  case "$phase" in
    on-create)   want=2 ;;
    post-create) want=4 ;;
    post-start)  want=26 ;;
  esac
  n="$(printf '%s\n' "$out" | grep -c 'WOULD RUN' || true)"
  check "devc-hook $phase --dry-run enumerates $want fragment(s)" "[ \"$n\" -eq $want ]"
done
# Ordering: post-start must enumerate 05 before 10 before 90.
out="$(DEVC_BASE_HOOKS="$REPO/assets/opt/hooks" DEVC_OVERLAY_HOOKS="$EMPTY/hooks" DEVC_CONFIG_DIR="$EMPTY" bash bin/devc-hook post-start --dry-run | grep 'WOULD RUN' )"
check "post-start fragments enumerate in numeric order" \
  "[ \"\$(printf '%s\n' \"$out\" | sed 's/.*post-start.d\///;s/ .*//')\" = \"\$(printf '%s\n' \"$out\" | sed 's/.*post-start.d\///;s/ .*//' | sort)\" ]"
rm -rf "$EMPTY"

echo "== metadata =="
check "package.json parses and has a semver version" \
  "node -e \"const v=require('$REPO/package.json').version; if(!/^\d+\.\d+\.\d+$/.test(v)) process.exit(1)\""
check "cc-versions.json parses, non-empty, default listed" \
  "node -e \"const c=require('$REPO/cc-versions.json'); if(!Array.isArray(c.versions)||c.versions.length<1||!c.versions.includes(c.default)) process.exit(1)\""
check "publish.yml parses as YAML" \
  "python3 -c \"import yaml; yaml.safe_load(open('$REPO/.github/workflows/publish.yml'))\""

echo
echo "manifest: $PASS pass / $FAIL fail"
[ "$FAIL" -eq 0 ]
