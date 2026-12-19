#!/usr/bin/env bash
# @name claude-memory
# @phase post-start
# @required false
# @description Auto memory in its own volume — with a volume mounted at /opt/claude-memory, the workspace root and every repository that already has memories get `autoMemoryDirectory` in their untracked .claude/settings.local.json, and what the default directory held is copied over (the original stays). No volume: nothing changes.

set -eE

command -v claude-memory >/dev/null 2>&1 || { echo "⚠ claude-memory not installed — skipping."; exit 0; }
claude-memory boot
