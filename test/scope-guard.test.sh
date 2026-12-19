#!/usr/bin/env bash
# Tests for assets/opt/skills/scope-guard/ — the PreToolUse hook that keeps
# project names, paths and data out of the general level (scope-guard.mjs),
# and the monthly sort of the general memory (memory-sort.mjs).
# Standalone — no root, no network, no Docker; needs node.
# Usage: bash test/scope-guard.test.sh
#
# The hook is spawned as Claude Code does (a PreToolUse payload on stdin) on a
# throwaway volume and workspace under the tmp dir; the sort runs on a fixture
# memory and must leave it untouched.

set -uo pipefail

THIS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAIL=0

echo "== scope-guard hook =="
node "$THIS_DIR/scope-guard/hook.test.mjs" || FAIL=1
echo "== memory-sort =="
node "$THIS_DIR/scope-guard/sort.test.mjs" || FAIL=1

echo
[ "$FAIL" -eq 0 ] && echo "scope-guard: all pass" || echo "scope-guard: FAIL"
[ "$FAIL" -eq 0 ]
