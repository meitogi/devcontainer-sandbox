# creds-keeper

Signed in to Claude Code on several machines or containers, and one of them
keeps asking you to `/login` again ? This keeps every login alive, for all of
them, by itself.

```
curl -fsSL https://raw.githubusercontent.com/meitogi/devcontainer-sandbox/master/keeper/install.sh | sh
```

That installs one file (`~/.local/bin/creds-keeper`), starts it, and prints what
it found :

```
keeper : running here (pid 4242) · last pass 0 min ago by my-laptop
  default      fresh       expires in 7 h 12 · sign-in ends in 23 d
  work         fresh       expires in 3 h 40 · sign-in ends in 16 d
```

It needs `python3` (3.8 or later, standard library only) and Claude Code itself.
Linux is what it is tested on. On macOS it runs, but Claude Code keeps its login
in the Keychain there, not in a file : there is nothing for it to keep yet.

## What it does, in a minute

A Claude Code login is a pair : an access token that lasts a few hours, and a
refresh token that **rotates** — once used, it is dead. When two programs
refresh the same login from two copies, one of them ends up signed out.

The keeper is the one place that refreshes :

- every 5 minutes it looks at each login it keeps ;
- one with less than 90 minutes left is refreshed — by Claude Code itself
  (`claude auth status` on a private copy : no model call, nothing spent), under
  a lock, and the new pair is renamed over the old one, so a reader never sees
  half a file ;
- Claude Code only refreshes in a login's last 5 minutes, so with the keeper
  running it never has to, and nobody races ;
- if the refresh is refused, somebody else got there first : it waits a moment
  for their newer pair and takes it. Only when there is none does it mark the
  login `needs-login`, tell you once, and leave the file exactly as it was. It
  never blanks a login.

## Where the logins are

| Layout | What the keeper keeps |
|---|---|
| a plain install — `~/.claude/.credentials.json` | that one login, as slot `default` |
| a shared folder — `~/.claude-creds/` (the Sandbox devcontainers) | the root as slot `default`, and every `accounts/<name>/` |

The root is `~/.claude-creds` when it exists, else your Claude folder ; set
`CREDS_KEEPER_ROOT` for anything else. When the root is not your own Claude
folder, the keeper also carries the newest pair between the two, for the slot
named in `<your Claude folder>/.active-account` (absent : `default`).

Several machines on one shared root each run their own keeper : the lock is in
the root (`.sync-creds.lock`), the first one refreshes and the others find a
fresh login.

## Commands

| | |
|---|---|
| `creds-keeper start` · `stop` | the daemon, detached ; a second `start` starts nothing |
| `creds-keeper status` | the lines above — never a token |
| `creds-keeper --once` | one pass now ; exit 1 when a login needs you |
| `creds-keeper --dry-run` | what one pass would do ; writes nothing |
| `creds-keeper` | the daemon in the foreground (for a service manager) |

## What it writes

Beside each login, `keeper.json` : `{v, state, expiresAt, signInEndsAt,
lastRefresh: {at, by}, lastError: {at, what}, refused}` — `state` is `fresh`,
`due`, `refreshing`, `needs-login` or `no-login`. In the root,
`keeper-alive.json` : `{v, keepers: {<host>: {at, atMs, pid, tickS, marginMin}}}`,
one entry per machine that keeps this root — what another program reads to know
a keeper is alive. Neither file ever holds a token.

`signInEndsAt` is the date Claude gives the refresh token itself : past it, no
keeper can help and you sign in again.

## Settings

Environment variables, all optional — the list is at the top of the program
(`CREDS_KEEPER_MARGIN_MIN`, `CREDS_KEEPER_TICK`, `CREDS_KEEPER_NOTIFY`…).
`CREDS_KEEPER_NOTIFY` is a command run with one argument, the message, when a
login needs you.

## Remove it

```
creds-keeper stop
rm ~/.local/bin/creds-keeper
```

The `keeper.json` files can stay or go ; nothing reads them once the keeper is
gone.
