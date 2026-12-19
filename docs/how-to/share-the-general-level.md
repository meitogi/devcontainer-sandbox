# Share the general level

**Goal.** Keep in one place what is true in all your projects — a short
CLAUDE.md, rules, skills, a memory — and have every devcontainer of this
machine load it. And give each project's auto memory a volume of its own, so
it can be saved and carried to another machine.

*Every command in a code block on this page runs in a terminal **inside the
container**, unless the step says otherwise.*

---

Nothing of this is on by default. A project that does not write the
`CLAUDE_GENERAL` line below is in `classic` mode: the image plugs nothing,
creates no volume, merges no new hook into `~/.claude/settings.json` and leaves
auto memory in `~/.claude/projects/` — the same as before 1.18.

## Steps

### 1. Declare the two mounts

A project created with `devc init` 0.17 or later already has these lines. In
an older one, add them to `.devcontainer/docker-compose.yml`:

```yaml
services:
  app:
    volumes:
      - type: ${CLAUDE_GENERAL_MOUNT:-tmpfs}
        source: ${CLAUDE_GENERAL_MOUNT:+claude-general}
        target: /opt/claude-general
        read_only: ${CLAUDE_GENERAL_READ_ONLY:-true}
      - type: ${CLAUDE_GENERAL_MOUNT:-tmpfs}
        source: ${CLAUDE_GENERAL_MOUNT:+claude-memory}
        target: /opt/claude-memory

volumes:
  claude-general:
    name: ${CLAUDE_GENERAL_VOLUME:-claude-general}
  claude-memory:
    name: claude-memory-${DC_PROJECT:-my-project}
```

Without the two variables (classic), each line mounts an empty tmpfs and the
volumes are not used, so Docker creates neither. With them, neither volume is
`external`: Docker creates a missing one, and a new `claude-general` starts
with the image's neutral skeleton.

### 2. Choose what this project may do

In `.devcontainer/.env`:

```
CLAUDE_GENERAL=rw
```

| Value | The project |
|---|---|
| `classic` (and unset, and `off`) | does not see it: nothing plugged, no volume, auto memory stays in `~/.claude/projects/` — as before 1.18 |
| `ro` | reads the general level ; a write fails ; auto memory in its own volume |
| `rw` | reads the general level and may write to it ; auto memory in its own volume |

`devc initialize` turns that key into the two variables the mounts read
(`CLAUDE_GENERAL_MOUNT=volume` for `ro` and `rw`, `CLAUDE_GENERAL_READ_ONLY=false`
for `rw`) each time the window opens, and removes them in classic. For a
project that must never write, hard-code `read_only: true` in the compose file
instead, so that no edit of `.env` can widen it.

`claude-general mode` (`wtf general mode`) shows the switch, what it means and
the mount the container really has ; `claude-general mode classic|ro|rw` writes
the key and the two variables itself, for a CLI that does not derive them yet.
The links follow at the next start ; the mount only at the next Rebuild
Container.

### 3. Rebuild the container

*Dev Containers: Rebuild Container.* A mount only changes when the container
is created again ; `~/.claude` and every other volume are kept.

## Check it worked

```
claude-general status
claude-memory status
```

The first names the switch, the mount, the links in `~/.claude` and the git
state ; the second lists each linked repository and its memory count. In a
Claude Code session, `/memory` lists `/opt/claude-general/CLAUDE.md` among the
loaded files.

## Save it, bring it back

Both volumes are git repositories, committed when a session ends. To get the
general level's history out of Docker, name a folder of the workspace in
`.env` :

```
CLAUDE_GENERAL_MIRROR=../claude-general
```

(relative to `.devcontainer/` ; keep it out of the project's own git). Each
commit is pushed into that clone, which your git client on the host can push
to a private repository. On another machine: clone that repository to the same
place on the host, then

```
claude-general restore
```

What the volume held is archived under `~/.claude/backups/` before it is
replaced.

## Turn it off

`CLAUDE_GENERAL=classic` in `.env` (or `claude-general mode classic`), then
reopen the window: the links, the right to write, the two skills' hooks and
each repository's `autoMemoryDirectory` are removed at once — auto memory is
read from `~/.claude/projects/` again ; what was written in the memory volume
meanwhile stays there. Rebuild to drop the mounts as well.
