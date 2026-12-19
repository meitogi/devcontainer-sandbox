#!/usr/bin/env bash
# @name claude-general
# @phase post-start
# @required false
# @description The general level — the volume shared by every devcontainer of this host (/opt/claude-general: CLAUDE.md, rules/, skills/, memory/) plugged into Claude Code's user level: an import block in ~/.claude/CLAUDE.md, ~/.claude/rules/general, one link per skill. Follows CLAUDE_GENERAL=rw|ro|off in .devcontainer/.env (read from the file, so a Reopen is enough to unplug ; unset = ro). An empty volume is seeded from the image's skeleton, then from .devcontainer/claude-general/. A missing piece is a warning, never a failed boot.

set -eE

command -v claude-general >/dev/null 2>&1 || { echo "⚠ claude-general not installed — skipping."; exit 0; }
claude-general boot
