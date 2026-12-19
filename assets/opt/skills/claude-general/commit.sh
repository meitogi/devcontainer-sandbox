#!/bin/sh
# SessionEnd : what the session wrote in the two memory volumes becomes a
# commit. Detached and silent — a hook must never hold the end of a session,
# and both commands exit 0 whatever happens. A session that was killed is
# caught up by the next boot (post-start.d/77 and 78 commit leftovers).
command -v claude-general >/dev/null 2>&1 && claude-general commit --hook </dev/null >/dev/null 2>&1 &
command -v claude-memory  >/dev/null 2>&1 && claude-memory  commit --hook </dev/null >/dev/null 2>&1 &
exit 0
