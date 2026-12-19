# Share the general level

**Goal.** Keep in one place what is true in all your projects — a short
CLAUDE.md, rules, skills, a memory — and have every devcontainer of this
machine load it. And give each project's auto memory a volume of its own, so
it can be saved and carried to another machine.

*Every command in a code block on this page runs in a terminal **inside the
container**, unless the step says otherwise.*

---

## Steps

### 1. Mount the two volumes

A project created with `devc init` 0.17 or later already has these lines. In
an older one, add them to `.devcontainer/docker-compose.yml`:

```yaml
services:
  app:
    volumes:
      - claude-general:/opt/claude-general:${CLAUDE_GENERAL_MODE:-ro}
      - claude-memory:/opt/claude-memory

volumes:
  claude-general:
    name: ${CLAUDE_GENERAL_VOLUME:-claude-general}
  claude-memory:
    name: claude-memory-${DC_PROJECT:-my-project}
```

Neither is `external`: Docker creates a missing volume, and a new
`claude-general` starts with the image's neutral skeleton.

### 2. Choose what this project may do

In `.devcontainer/.env`:

```
CLAUDE_GENERAL=rw
```

| Value | The project |
|---|---|
| `rw` | reads the general level and may write to it |
| `ro` (and unset) | reads it ; a write fails |
| `off` | does not see it at all — a private, empty volume is mounted instead |

`devc initialize` turns that key into the two variables the mount reads
(`CLAUDE_GENERAL_MODE`, `CLAUDE_GENERAL_VOLUME`) each time the window opens.
For a project that must never write, hard-code the mode in the compose file
instead — `claude-general:/opt/claude-general:ro` — so that no edit of `.env`
can widen it.

`claude-general mode` (`wtf general mode`) shows the switch and the mount the
container really has ; `claude-general mode rw|ro|off` writes the key and the
two variables itself, for a CLI that does not derive them yet. The links follow
at the next start ; the mount mode only at the next Rebuild Container.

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

`CLAUDE_GENERAL=off` in `.env`, then reopen the window: the links are removed
at once. Rebuild to drop the shared mount as well.
