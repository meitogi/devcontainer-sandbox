# General level

<!--
Loaded in every project of every devcontainer that mounts this volume, through
the import block `claude-general boot` writes in ~/.claude/CLAUDE.md.
This is the neutral skeleton an empty volume starts from: replace it with what
is true in all your projects. Never a project name, a path or data here.
-->

- This level lives in `/opt/claude-general/` : `rules/` (by theme ;
  `rules/stacks/*.md` carry `paths:`), `skills/`, `memory/` (one file per
  memory, indexed by `memory/MEMORY.md`).
- A lesson about how the user works — true in a project that does not exist
  yet — goes to `/opt/claude-general/memory/`, with its line in `MEMORY.md`.
  When that write is refused (the volume is read-only in this project), say
  the lesson in the reply instead.
- Everything about one project stays in that project's own memory.
