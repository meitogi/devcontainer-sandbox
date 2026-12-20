#!/usr/bin/env bash
# Which suites a change concerns — the selection behind `run-all.sh --changed`.
#
#   bash test/select-suites.sh --changed <base>   # files changed since <base>
#   bash test/select-suites.sh --files <f>...     # these repo-relative paths
#   bash test/select-suites.sh --list             # every suite: name side entry
#   bash test/select-suites.sh --last-release     # the release before this one
#
# stdout : the selected suites, one name per line, in test/suites.map order.
# stderr : why — one line per file, and « no suite covers <file> » for a file
#          nothing maps (never silent).
#
# A suite covers a file in two ways, unioned :
#   derived  — its entry script names the path (`bin/notify`, a directory such
#              as `assets/opt/skills/scope-guard/`, or a glob such as `bin/*`),
#              unless its suite line ends `declared-only` ;
#   declared — a row of test/suites.map, for what no script names.
# « Changed since <base> » is committed + staged + unstaged + untracked : what
# the working tree holds that <base> does not.
#
# bash 3.2 on purpose: the host half runs it on macOS.

set -u

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MAP="${SUITES_MAP:-$REPO/test/suites.map}"

die() { echo "select-suites: $*" >&2; exit 2; }
[ -f "$MAP" ] || die "no map at $MAP"

S_NAME=(); S_SIDE=(); S_ENTRY=(); S_TOK=()
P_PAT=(); P_SUITES=()

S_DERIVE=()
while read -r a b c d e _; do
  case "$a" in ''|'#'*) continue ;; esac
  if [ "$a" = suite ]; then
    [ -n "$d" ] || die "suite line needs <name> <side> <entry>: suite $b $c"
    S_NAME+=("$b"); S_SIDE+=("$c"); S_ENTRY+=("$d")
    S_DERIVE+=("$([ "$e" = declared-only ] && echo 0 || echo 1)")
  else
    [ -n "$b" ] || die "row needs <pattern> <suites>: $a"
    P_PAT+=("$a"); P_SUITES+=("$b")
  fi
done < "$MAP"

suite_index() {            # suite_index <name> -> index on stdout, 1 if unknown
  local i
  for i in "${!S_NAME[@]}"; do
    [ "${S_NAME[$i]}" = "$1" ] && { echo "$i"; return 0; }
  done
  return 1
}

# Every name a row uses must be a suite: a typo would select nothing, silently.
for i in "${!P_SUITES[@]}"; do
  case "${P_SUITES[$i]}" in '*'|'-') continue ;; esac
  for n in $(printf '%s' "${P_SUITES[$i]}" | tr ',' ' '); do
    suite_index "$n" >/dev/null || die "unknown suite '$n' in row '${P_PAT[$i]}'"
  done
done

# The release before this one: the newest v* tag reachable from HEAD that is
# not the version package.json is about to ship — a gate replayed on the tagged
# commit itself must not diff against its own tag. The default base of
# release-check. Exit 1, and why on stderr, when there is none (no tag, no
# usable .git — a worktree seen from the Mac names a container path).
if [ "${1:-}" = --last-release ]; then
  ver=$(sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' "$REPO/package.json" | sed -n 1p)
  [ -n "$ver" ] || { echo "select-suites: no version in $REPO/package.json" >&2; exit 1; }
  tag=$(git -C "$REPO" describe --tags --abbrev=0 --match 'v[0-9]*' --exclude "v$ver" HEAD 2>/dev/null) \
    || { echo "select-suites: no release tag before v$ver reachable from HEAD in $REPO" >&2; exit 1; }
  echo "$tag"
  exit 0
fi

if [ "${1:-}" = --list ]; then
  for i in "${!S_NAME[@]}"; do echo "${S_NAME[$i]} ${S_SIDE[$i]} ${S_ENTRY[$i]}"; done
  exit 0
fi

# Derived paths: every repo path an entry script spells out, itself included.
for i in "${!S_NAME[@]}"; do
  f="$REPO/${S_ENTRY[$i]}"
  [ -f "$f" ] || die "suite ${S_NAME[$i]}: entry ${S_ENTRY[$i]} not found"
  S_TOK[$i]="${S_ENTRY[$i]}"
  [ "${S_DERIVE[$i]}" = 1 ] || continue
  # A bare `bin/` would cover the whole directory: a token keeps a slash.
  S_TOK[$i]="${S_TOK[$i]}
$(grep -oE '(bin|assets|keeper|test|docs|stacks)/[A-Za-z0-9_.*/-]*' "$f" \
   | sed -e 's/[./]*$//' | grep / | sort -u)"
done

covers_token() {           # covers_token <file> <token>
  [ -n "$2" ] || return 1
  [ "$1" = "$2" ] && return 0
  case "$1" in "$2"/*) return 0 ;; esac
  case "$2" in *'*'*) [[ "$1" == $2 ]] && return 0 ;; esac
  return 1
}

FILES=(); VERSION_ONLY=0
case "${1:-}" in
  --changed)
    base="${2:-}"; [ -n "$base" ] || die "--changed needs a base (a commit, a branch, a tag)"
    git -C "$REPO" rev-parse --verify --quiet "$base^{commit}" >/dev/null \
      || die "'$base' is not a commit in $REPO"
    while IFS= read -r f; do [ -n "$f" ] && FILES+=("$f"); done < <(
      { git -C "$REPO" diff --name-only "$base" -- ;
        git -C "$REPO" ls-files --others --exclude-standard ; } | sort -u)
    # A release bumps package.json's version and nothing else in it: that is
    # the image label, which the image suite checks — not every suite. Any
    # other line changed there keeps the `*` row.
    pj=$(git -C "$REPO" diff -U0 "$base" -- package.json | grep -E '^[-+]' | grep -vE '^(\+\+\+|---) ')
    if [ -n "$pj" ] && ! printf '%s\n' "$pj" | grep -vqE '^[-+] *"version": *"[^"]*", *$'; then
      VERSION_ONLY=1
    fi
    ;;
  --files) shift; FILES=("$@") ;;
  *) die "usage: select-suites.sh --changed <base> | --files <f>... | --list | --last-release" ;;
esac

SEL=()                     # SEL[i]=1 when suite i is selected
for f in "${FILES[@]:-}"; do
  [ -n "$f" ] || continue
  hit=""; declared_none=0; all=0
  if [ "$f" = package.json ] && [ "$VERSION_ONLY" -eq 1 ]; then
    SEL[$(suite_index image)]=1
    echo "  $f -> image (version bump only)" >&2
    continue
  fi
  for i in "${!S_NAME[@]}"; do
    while IFS= read -r t; do
      if covers_token "$f" "$t"; then hit="$hit $i"; break; fi
    done <<EOF
${S_TOK[$i]}
EOF
  done
  for i in "${!P_PAT[@]}"; do
    [[ "$f" == ${P_PAT[$i]} ]] || continue
    case "${P_SUITES[$i]}" in
      '*') all=1 ;;
      '-') declared_none=1 ;;
      *) for n in $(printf '%s' "${P_SUITES[$i]}" | tr ',' ' '); do
           hit="$hit $(suite_index "$n")"
         done ;;
    esac
  done
  if [ "$all" -eq 1 ]; then
    for i in "${!S_NAME[@]}"; do SEL[$i]=1; done
    echo "  $f -> every suite" >&2
  elif [ -n "$hit" ]; then
    names=""
    for i in "${!S_NAME[@]}"; do
      case " $hit " in *" $i "*) SEL[$i]=1; names="${names:+$names, }${S_NAME[$i]}" ;; esac
    done
    echo "  $f -> $names" >&2
  elif [ "$declared_none" -eq 1 ]; then
    echo "  $f -> nothing to run (declared in suites.map)" >&2
  else
    echo "  ⚠ no suite covers $f" >&2
  fi
done

for i in "${!S_NAME[@]}"; do
  [ "${SEL[$i]:-0}" = 1 ] && echo "${S_NAME[$i]}"
done
exit 0
