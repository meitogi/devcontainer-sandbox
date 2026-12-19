---
description: 'The agent''s own Chromium (host GPU, or headless sidecar), driven over CDP by `agent-browser`. Read before opening a page in a browser you drive, before frame-rate/video measurement, or when agent-browser / visual-loop exits 3. Triggers : "agent-browser up", "open the game in the agent browser", "full frame rate", "the sidecar browser", "hand me the browser", "let me sign in", "captcha in the agent browser", "ouvre-moi la fenêtre du navigateur".'
argument-hint: "[-i <instance>] [up <url> | down | status | env | handoff [url] --say … | handback]"
---

# Agent browser

A browser that is **yours**, never the human's tab : a dedicated Chromium with
its own profile, reaching only the project's origins, driven over CDP. Two
places it can run ; `agent-browser` picks by heartbeat :

| Side | What | Reached at | When |
|---|---|---|---|
| **host** | Chromium on the real GPU, kept by a macOS LaunchAgent (`host-agent.sh install`), a Windows scheduled task (`host-agent.ps1 install`) or a foreground supervisor (`run`, Linux) ; headless on Metal by default | `host.docker.internal:9223` — an origin-filtering proxy, never Chromium's own port | its heartbeat is under 5 s old |
| **sidecar** | headless Chromium on Mesa (software GL) in a cap-dropped container sharing `app`'s network namespace | `127.0.0.1:9323` | no host heartbeat, sidecar heartbeat under 5 s |
| neither | — | — | **exit 3** : a HUMAN action (below). Relay the message, wait, never retry in a loop |

Frame-rate numbers come from the host side only ; the sidecar gives correct
pixels, not speed.

## Commands

```
agent-browser up [url]      # the page (default AGENT_BROWSER_URL, else the first origin) → "host: running <pid> <url>" + the CDP endpoint
agent-browser down | restart [--force] | stats | logs | hold <min>
agent-browser handoff [url] [--say "<what to do>"]   # a real window for the user, until they give it back (below)
agent-browser handback      # headless again, on the page the window showed
agent-browser status        # which side answers, last state, firewall entry, kit hash
agent-browser env           # export CDP_HOST=… CDP_PORT=… — for a CDP client of your own ; never needed before cdp.mjs
agent-browser route         # one line for scripts : <host|sidecar> <state> <CDP host> <CDP port>
agent-browser -i b <verb>   # the same, on a second browser (instance b)
```

**The visual-loop scripts drive it by default** — with `CDP_HOST` / `CDP_PORT`
unset, `cdp.mjs`, `e2e.mjs` and the rest ask `agent-browser route` for the
endpoint and run `agent-browser up <url>` first when it is not running
(`CDP_INSTANCE=b` for instance b). The proxy answers `/json/version` with its
own browser-level door, so nothing else changes :

```
node /opt/devcontainer/base/skills/visual-loop/scripts/cdp.mjs shot --url "$AGENT_BROWSER_URL" --out .tmp/shots/boot.png
```

`CDP_HOST` / `CDP_PORT` set to **another** endpoint win : that is how a
script drives the human's browser on 9222 instead. Set to the agent browser's
own endpoint (what `eval "$(agent-browser env)"` exports), they still mean the
agent browser — cdp.mjs asks `agent-browser route` and keeps its side. Before
2026-12-18 they did not : the host agent browser lost its compositor captures
and every shot came back as a flat grey frame, reported ✓. **A capture is not
proof until you have `Read` it** : an empty frame is a few KB of one colour. The lock file
is keyed by the endpoint resolved, so the agent browser and the human's
browser have independent locks (**exit 10** = another session holds *this*
browser ; wait and re-run). **Exit 9** (tab not frontmost) does not happen
headless ; windowed, keep the window unminimised.

**« stopped » is not « absent ».** When `agent-browser status` says the host
side is stopped but the supervisor is installed and loaded (heartbeat 0s),
Chromium was only turned off by the idle watchdog (`AGENT_BROWSER_IDLE_S`) :
run `agent-browser up <url>` from the container, the bridge answers a few
seconds later. Only a supervisor that is not installed / not loaded (no
heartbeat) needs the Mac's Terminal — never send the user to the Mac for a
sleeping browser.

**Never steal the user's focus.** A browser driven for tests stays headless /
in the background : the user works on the same Mac while suites run. When the
image does not ship the agent browser yet, say so up front ; the local route is
`wtf base dev` on the Mac (builds `devcontainer-sandbox:dev`), Rebuild
Container, `host-agent.sh install` — never wait for a published tag.

**Before `up`, `agent-browser status`** : a URL that is not yours is another
session's tab ; then queue behind the lock instead of `up` (`up` takes no
visual-loop lock).

**Play it** — `e2e.mjs` with a suite declaring `meta.player` : keyboard,
virtual gamepads, shots, video with sound, fps, a proofs folder per run.
visual-loop's skill, « Playing a page ».

**Two browsers at once — instances.** One letter each, `a` (the default,
everything above) to `z` : `agent-browser -i b up <url>` or
`AGENT_BROWSER_INSTANCE=b`. Each is a Chromium of its own — own profile,
own DevTools proxy, own channel (`<CTL>/b/`), own visual-loop lock (keyed by
host:port) — on the same origins. Two things open it, both human :
`host:9224` in `firewall/ports.txt` then **Rebuild Container** ; then
`host-agent.sh start b` on the host (`install --all` brings up every instance
whose port that file opens ; `host-agent.sh instances` shows them first).

**Which instance — propose it, the user starts it.** Never queue for long
behind another session, never `--force` past it, never share one browser
between two jobs that each need it whole :
- **A need for a while** (instance a is busy with another session's run — exit
  10 —, a check on a clean profile, a second account for one task) : propose a
  **temporary instance**. Give the user the full command for the Mac's
  Terminal, on a free letter and a port the firewall already opens (read
  `.devcontainer/firewall/ports.txt` ; a port no installed instance and no
  human browser uses), so no Rebuild is needed :
  `bash "$KIT/host-agent.sh" run x --temp --port <port>` (`$KIT` as in
  « The human's part » below). It prints a block for the user to paste back ;
  drive it with `-i x` (`CDP_INSTANCE=x` for the visual-loop scripts).
  Ctrl-C stops it and deletes its profile — a sign-in there is lost with it.
- **A need that comes back** (the project's tests or a recurring task use two
  browsers — host and guest, two accounts, two doctors) : propose a
  **permanent second instance** instead : `host:<port>` in
  `firewall/ports.txt`, one Rebuild Container, `host-agent.sh install b`
  (with `AGENT_BROWSER_B_NOTE` to say what it is for). A temporary instance
  started again and again is the sign it should be installed.

**Ports.** Set once, in `.devcontainer/.env` : `AGENT_BROWSER_PROXY_PORT`
(default 9223, what the container connects to) and `AGENT_BROWSER_CDP_PORT`
(default 9323, Chromium's own, host loopback). Instance n letters after `a` is
on base + n for both, so **b = `host:9224`** / 9324 — the container and the
host derive the same numbers, nothing else to keep in sync. Change the base
there, then `host-agent.sh install` again (and the firewall line, then Rebuild
Container). One instance elsewhere, from the command : `host-agent.sh install
b --port 55440 [--cdp-port 55540]` — written into its plist ; the supervisor
announces its proxy port in the channel (`host/port`) and `agent-browser`
follows it, no `.env` edit. The firewall must still open `host:55440`
(`install` warns). A later `install b` without `--port` goes back to the
`.env`'s port and prints the one to keep. `host-agent.sh list` shows every
instance's port, and other projects' agent browsers on a clashing one.
Use : a game's host and guest in two separate browsers, each filmed by its own
recorder ; `eval "$(agent-browser -i b env)"` gives b's endpoint. A sidecar
instance needs its own compose service (the fragment's, with `/ctl` on
`./tmp/agent-browser/b` and `AGENT_BROWSER_CDP_PORT` + 1) — not shipped.

**WebRTC between pages** works : the Chromium flags turn off mDNS host
candidates (`WebRtcHideLocalIpsWithMdns`), which the resolver rules would
leave unresolved — two tabs, or two instances, pair directly.

Exit codes of `agent-browser` : 0 ok · 1 the supervisor refused (URL outside
the origins, Chromium missing — `logs`) · 2 usage / configuration · **3 no
browser answers** · 5 no answer within 20 s (the supervisor's, or DevTools
after it answered `running` : `up` returns once `/json/version` answers) · 10 (`handoff`) another session
holds the browser ; (`up` / `restart` / `down`) the user has it through a
handoff, or another session's script holds its visual-loop lock — wait and
re-run, or propose a temporary instance (« Which instance » above) ; never
delete the lock to get through. `--force` on `up` / `restart` /
`down` goes through anyway (the user's handoff is handed back first ; the
other script's run may break) : **only when the user asks for it**.

## Handing the browser to the user

The browser is headless — yours. When the user has to see it or act in it,
**hand it over** : the host browser restarts as a real window on the host,
same profile, same origins, same proxy, on the page it was showing (or `url`),
and comes back headless when they are done. Three uses, one command :

- **ask them to do something** — sign in, accept a consent dialog, solve a
  captcha : `--say "Sign in to Canva with the course account, then click Done"` ;
- **show them something** — the state you reached, a bug on screen ;
- **look at the same tab together** — they point, you read the DOM afterwards.

```
agent-browser handoff --say "Sign in to Canva, then click Done"     # run it in the BACKGROUND
```

- It **blocks until the end** : run it as a background command and wait for
  its completion — that is the user being done. Exit 0 : headless again, on
  the page the window showed last ; the profile keeps what they did (cookies,
  logins).
- The request shows **in the window**, in a banner at the top of every page
  (injected over CDP, so it survives navigation ; the window title would not —
  every page sets its own), with **Done** and **Hide** ; a desktop notification
  (`notify send`) says the window is waiting, since it may open behind other
  windows. Relay the request in the conversation too.
- It ends on **Done**, on **closing the window** (the supervisor sees it : no
  page left on macOS, Chromium gone on Windows), on `agent-browser handback`,
  or when the command is interrupted (SIGINT / SIGTERM hand back too).
- Meanwhile the instance's **visual-loop lock is the user's** : any script
  (`cdp.mjs`, `e2e.mjs`, a bridge built on them) gets **exit 10** naming the
  handoff — wait for the end, do not fight for the window. A handoff asked
  while a script holds the lock gets exit 10 too. So do `agent-browser up` /
  `restart` / `down` — from any session — while the window is open : nothing
  restarts Chromium under the user (`--force` : the user's call, it hands back
  first). The idle watchdog never stops a window.
- Every tab of the window carries the banner, on every page it loads (a
  sign-in's redirects included), those the user or a sign-in opens too ; a
  page outside the origins does not load in the window either (same PAC).
- The host browser only : on the sidecar there is no window (exit 2). Windows :
  the same supervisor ; the live handoff was measured on a Mac, not yet on a
  Windows PC.

**One account per instance.** Two accounts on the same site (a teacher and a
student, two Canva teams) are two instances, each its own profile : `b` signs
in once through `agent-browser -i b handoff --say "Sign in as …"` and keeps it.
A new instance costs what it always does — its `host:<port>` in
`firewall/ports.txt` (b = 9224), **one Rebuild Container**, then
`host-agent.sh start b` on the host. No other mechanism : the profile is the
account.

## Headless looks like the window

Everything you do windowed must work the same headless — the window is for the
user's eyes and hands only. What a site can tell apart is held equal :

- **user-agent** : `--user-agent` with Chrome's own string for that OS and the
  binary's major version (read from `<binary> --version`, or the version folder
  beside `chrome.exe` on Windows — it follows upgrades), on every start, so
  never `HeadlessChrome` ; Edge keeps its `Edg/` token ;
- **`navigator.userAgentData` / `Sec-CH-UA`** : `--user-agent` does not reach
  them, so the supervisor keeps a DevTools socket on Chromium's own loopback
  port that sets the window's brands (Chromium, the binary's own brand, the
  GREASE brand Chromium derives from the version) on every page, frame and
  worker before it runs, both modes ; the page of the command line is reloaded
  once under it. `AGENT_BROWSER_UA_OVERRIDE=off` turns both off — to measure
  Chromium's own values, never to run with ;
- **the keychain** : `--use-mock-keychain` on every Mac start, so no « Chromium
  Safe Storage » prompt, ever. The cookies are then encrypted with Chromium's
  fixed mock key : at rest the profile is protected by its file permissions
  only. Switching a profile to it once loses its existing logins — sign in
  again through `handoff`.
- **dialogs** : headless, nobody can answer an alert, a confirm or « leave
  this page ? » (a reload over unsaved work), and the page would wait on it
  forever — the supervisor accepts it after a second (a script that handles
  its own dialogs has that second) and logs it on the host. In a handoff's
  window the user answers them ;
- **keys** : on a Mac, a key event carrying `nativeVirtualKeyCode` (an Escape
  as much as any) turns a headless tab hidden and stops its rendering — the
  proxy drops that field headless, the page's key events are the same ;
- **Cloudflare's challenge** (Turnstile) loads from `challenges.cloudflare.com` :
  a site behind it needs that host in the project's `AGENT_BROWSER_REACH`
  (reachable, never navigable).

Out of parity by design : nothing. Downloads follow the same rule both ways
(below).

**Every stop closes Chromium first** (`Browser.close`, then a kill after 5 s) :
Chromium writes its cookies every ~30 s, and a kill right after a sign-in would
lose it.

## What the browser may reach

Everything comes from `.devcontainer/.env` — flag > env > hard stop, no silent
default for the origins :

| Variable | Default | Meaning |
|---|---|---|
| `AGENT_BROWSER_ORIGINS` | **required** | space-separated `scheme://host[:port]`, host may start with `*.` — the pages the browser may load and the proxy lets you drive / navigate to |
| `AGENT_BROWSER_REACH` | empty | extra `host[:port]` the page may connect to but never be navigated to (a relay, a STUN server) |
| `AGENT_BROWSER_URL` | first origin + `/` | what `up` opens without an argument |
| `AGENT_BROWSER_SIZE` | `1280,800` | window size, CSS px at scale 1 |
| `AGENT_BROWSER_AUDIO` | `off` | `on` drops `--mute-audio`, for a human listening to the host's browser. A video recorded by visual-loop's player harness has its sound either way — it taps the page's Web Audio graph, not the speakers |
| `AGENT_BROWSER_WINDOW` | `0` | `1` = a real window on the host on every start instead of `--headless=new` ; `host-agent.sh install --visible` does the same for one install, no `.env` edit — `handoff` does it for one start, no install |
| `AGENT_BROWSER_UA_OVERRIDE` | `on` | `off` = Chromium's own user-agent and brands (« Headless looks like the window ») — a measurement switch |
| `AGENT_BROWSER_PROXY_PORT` | `9223` | the proxy's port — `host:9223` goes in `firewall/ports.txt`, then Rebuild Container ; instance b uses + 1, c + 2… (« Ports » above, and `install <i> --port`) |
| `AGENT_BROWSER_CDP_PORT` | `9323` | Chromium's own DevTools port (host loopback ; the sidecar's) ; + 1 per instance letter |
| `AGENT_BROWSER_INSTANCE` | `a` | which instance the container command drives when `-i` is not given |
| `AGENT_BROWSER_PROXY_BIND` | `127.0.0.1` | what the proxy binds — see Linux below |
| `AGENT_BROWSER_HOST` | `host.docker.internal` | the name the container reaches the host by (`agent-browser env` → `CDP_HOST`) — a Linux Docker Engine without that name takes the `docker0` address |
| `AGENT_BROWSER_CERT` | empty | a dev cert (path, repo-relative) whose key alone is trusted |
| `AGENT_BROWSER_CHROMIUM` | auto | the Chromium / Chrome binary on the host |
| `AGENT_BROWSER_ICON_LETTERS` | first two letters of `DC_PROJECT` | 1 to 3 letters or digits in the SwiftBar icon's tag (upper-cased by default, taken as written when set) |
| `AGENT_BROWSER_<X>_ICON_LETTERS` | `AGENT_BROWSER_ICON_LETTERS` | the same for instance x (`X` its letter upper-cased, `_B_` for b) ; b, c… also carry their letter in the icon's dot |
| `AGENT_BROWSER_<X>_NOTE` | empty | the menu's second line for instance x — what it is for, e.g. « two-doctor sync suite only — stop b after » |
| `AGENT_BROWSER_IDLE_S` | `360` | the host turns Chromium off after that many idle seconds — no `agent-browser` call and no CDP traffic through the proxy (`hold <min>` postpones) |

One grammar, one implementation : `cdp-proxy.mjs check-url | pac |
resolver-rules` generate the PAC, the `--host-resolver-rules` and the proxy's
own filter from that list. The proxy refuses `Browser.*`, file inputs,
navigation elsewhere, `Target.*` on other targets, and workers of other
origins ; refusals are logged on the host (`cdp-proxy.log`) and answered as a
CDP error `refused by cdp-proxy: <why>`.

**Downloads land in the project only.** `Page.` / `Browser.setDownloadBehavior`
pass with `behavior: "allowAndName"` and a `downloadPath` that is a **host**
path to an existing directory of the project (the tree `install` ran from —
the container's `/workspace/…` under `HOST_WORKSPACE_PATH`), with no `..` and
no symlink below the project root ; `deny` and `default` (the profile's own
`downloads/`) pass too. Refused : any other directory, a symlink on the way,
and `allow`, which keeps the name the page suggests — `allowAndName` names the
file by its GUID, no extension. When a download begins the proxy checks the
directory again and cancels it if it moved. Left open, and accepted : the
container owns that tree, so between that check and Chromium's write a swapped
directory can still receive one new GUID-named, extension-less file elsewhere
on the host — never an overwrite.

## The human's part (exit 3)

**macOS — the LaunchAgent.** The kit comes out of the **image**, never out of
the tree : nothing the container writes runs on the Mac. In the Mac's Terminal,
from the project root :

```
KIT="$HOME/Library/Application Support/agent-browser/$(sed -n 's/^DC_PROJECT=//p' .devcontainer/.env)/kit"; mkdir -p "$KIT"
docker compose -f .devcontainer/docker-compose.yml run --rm --no-deps -T app agent-browser host-kit | tar -x -C "$KIT"
bash "$KIT/host-agent.sh" install
```

`install` loads `io.meitogi.agent-browser.<project>` — instance a alone ;
`install b` for b (`….<project>.b`), `install --all` for every instance the
firewall opens. It prints five numbered steps — `[1/5 kit]` (node, origins,
the kit copied), `[2/5 chromium]`, `[3/5 firewall]` (a **warning** when
`host:<port>` is not in `firewall/ports.txt` : add it, Rebuild Container),
`[4/5 launchd]`, `[5/5 heartbeat]` (the container can route to it) — each `ok`,
`warn` or `FAILED` with the cause and the command to run next.

| on the host | does |
|---|---|
| `host-agent.sh list` | every instance : installed / loaded / stopped, supervisor and Chromium pids, Chromium's state, proxy port and whether it listens, heartbeat age, log folder ; other projects' agent browsers with their ports ; `list --json` the same as one object (`instances[]`, `others[]`), for tools |
| `host-agent.sh stop [b]` | off without uninstalling (every installed one by default) : Chromium and the proxy gone, plist and menu-bar plugin kept (« not loaded »), stays off across logins |
| `host-agent.sh start [b]` | back on (a by default), the same five steps ; installs it when it is not |
| `host-agent.sh status [b]` | launchd state, the Chromium the plist carries, proxy listening, heartbeat, kit hash (compare with `agent-browser status` in the container) |
| `host-agent.sh logs [b]` | follows the three logs |
| `host-agent.sh uninstall [b]` | removes everything |
| `host-agent.sh run c --temp` | a temporary instance in the Terminal : no LaunchAgent, no icon ; Ctrl-C stops it and removes its profile and logs. Prints a block to paste to the agent (instance, origins, the commands, « exit 3 after Ctrl-C ») ; `--port` puts it on a port the firewall already opens. Refused on an installed instance, and while another run of that instance beats (another Terminal, another machine on the workspace) ; closing the Terminal instead of Ctrl-C leaves the profile behind. `run` without `--temp` prints the same block |
| `host-agent.sh install --visible` | the same install, a real window on every start (watching the agent work) without touching `AGENT_BROWSER_WINDOW` ; a later `install` is headless again |
| `host-agent.sh install-chromium` | no Chromium on the Mac : downloads the latest snapshot into `~/Library/Application Support/agent-browser/chromium/`, clears the quarantine, prints the `AGENT_BROWSER_CHROMIUM=…` line to add to `.env` (it edits nothing) |

Chromium is looked for in `AGENT_BROWSER_CHROMIUM`, `install-chromium`'s
download, then Chromium builds (`/Applications`, `~/Applications`, Playwright's
cache, Puppeteer's `~/.cache/puppeteer`), then Google Chrome, Chrome for
Testing, Edge, `PATH`, then Spotlight — so `npx @puppeteer/browsers install
chromium@latest --path ~/.cache/puppeteer` is found with no `.env` line ; not
found, both `install` and the supervisor's log list every place tried. The plist carries the one `install` found. A new image → extract
again, re-run install. With SwiftBar installed, a menu-bar icon shows the state : a
globe, the project's letters in a tag, a dot for running / idle / not loaded /
stray Chromium ; b, c… carry their letter in the dot, and the menu shows the
instance's note under its name. install draws it from the kit's `menubar-icon.svg` with the
host's Chromium (falls back to SF Symbols if that fails) ; a project's own icon
is a copy of that SVG as `.devcontainer/agent-browser/menubar-icon.svg`, the
four state ids kept. Or ready-made, no Chromium involved : the four
`running` / `idle` / `unloaded` / `stray` `.png` (44×36 RGBA, shown at 22×18 pt)
in `.devcontainer/agent-browser/menubar-icon/`, `<state>.b.png` for b's (an
instance without its own set is drawn) ; for the Windows tray the eight
`<state>-<light|dark>.ico` there, `<state>-<theme>.b.ico` for b. A partial set
is refused, naming the missing files. Re-run install after changing any of them.

**Linux — TODO, with a working fallback.** No launchd : run the same supervisor
in a terminal, `bash "$KIT/host-agent.sh" run` (Ctrl-C stops it and the
browser). Docker Engine reaches the host as the `docker0` address, not
`127.0.0.1`, so set `AGENT_BROWSER_PROXY_BIND=0.0.0.0` (or that address) in
`.env` ; without a `host.docker.internal` entry (`--add-host
host.docker.internal:host-gateway`), set `AGENT_BROWSER_HOST` to the
`docker0` address as well. A systemd user unit would make it permanent — not shipped yet.

**Windows — the Task Scheduler.** The same supervisor (`host-supervisor.mjs`),
installed by `host-agent.ps1` : Windows PowerShell 5.1, no admin rights, node
22+ on the PC. Chromium is looked for in `AGENT_BROWSER_CHROMIUM`, the kit's
own download (`install-chromium`), Chrome (stable, Beta, Dev, Canary),
Chromium (installers, Scoop), Playwright's and Puppeteer's caches, Brave, then
**Edge** — always there, so a PC without Chrome still works — then `PATH` and
the registry's App Paths. In PowerShell, from the project root
(on the Windows disk, or `\\wsl$\…` when the project lives in WSL2) :

```
$KIT = "$env:LOCALAPPDATA\agent-browser\<project>\kit" ; New-Item -ItemType Directory -Force $KIT
cmd /c "docker compose -f .devcontainer/docker-compose.yml run --rm --no-deps -T app agent-browser host-kit | tar -x -C `"$KIT`""
powershell -ExecutionPolicy Bypass -File "$KIT\host-agent.ps1" install
```

`cmd /c`, not a PowerShell pipe : Windows PowerShell 5.1 re-encodes what it
pipes or redirects, and the tar arrives broken (`tar` ships with Windows 10
and later). The verbs and the five steps are `host-agent.sh`'s, `[4/5
scheduler]` in place of launchd : `install [b|--all] [--port n]`, `start`,
`stop`, `uninstall`, `list [--json]`, `status`, `logs`, `run [c] [--temp]`,
`install-chromium`, `instances`. What differs :

- the task is `\meitogi\agent-browser\<project>[.x]`, for the current user, at
  logon, and every minute from install on (one instance at a time : a
  supervisor that died is back within a minute ; the Task Scheduler's own
  « restart on failure » never fires for it), no time limit ; it starts the supervisor through
  `conhost.exe --headless`, so no console window opens ; its settings are in
  `%LOCALAPPDATA%\agent-browser\<project>[.x]\env.json`, beside the installed
  copy, the profile and the logs ;
- a task's own stop kills its process and nothing under it ; node's job
  object takes Chromium down with the supervisor anyway (measured on Windows
  11), and `stop` / `uninstall` still kill whatever names the instance as a
  tree — the tray and conhost included — while the supervisor kills a
  Chromium it finds on its profile when it starts ;
- the notification-area icon is `tray.ps1` (a second task) : the same four
  states and menu as the Mac's, drawn by `install` as ICOs for a light and a
  dark taskbar ;
- `install-chromium` takes the ARM64 snapshot on an ARM64 PC when there is
  one, the x64 build otherwise (Windows runs it emulated) ;
- the proxy binds `127.0.0.1` : no Windows Firewall prompt. `0.0.0.0` would
  prompt.

Not verified on a real PC yet : that Docker Desktop's `host.docker.internal`
reaches a proxy bound to `127.0.0.1` (it does on the Mac), and how fast the
channel answers when the project lives in WSL2 (`\\wsl$`). Without host-agent.ps1,
`host-agent.sh run` from the WSL2 shell remains a fallback. The `host-os`
marker (`wsl`, `gitbash`) makes `cdp.mjs`'s and `agent-browser`'s exit-3
hints name the PowerShell commands.

**Sidecar (no host browser at all).** `agent-browser sidecar-kit` is a tar of
a Dockerfile, its supervisor and a compose fragment. On the host, from the
project root :

```
mkdir -p .devcontainer/agent-browser-sidecar
docker compose -f .devcontainer/docker-compose.yml run --rm --no-deps -T app agent-browser sidecar-kit | tar -x -C .devcontainer/agent-browser-sidecar
```

Merge `agent-browser.yml`'s service into `.devcontainer/docker-compose.yml`
(commit both — a Dockerfile the project reviews), then `docker compose -f
.devcontainer/docker-compose.yml --profile agent-browser up -d agent-browser`.
No firewall entry : the sidecar is on `app`'s loopback.

## `wtf` integration

The command is on PATH in any container built from the image ; a project that
wants `wtf browser …` adds these entries to its `.wtfcmd.yaml` (the host side
runs on the Mac, where `wtf` exists too) :

```yaml
- group: browser
  name: [up, u]
  desc: Open the project's page in the agent browser (host GPU if its agent answers, else the sidecar).
  args: [{ name: url, desc: "Page to open ; default AGENT_BROWSER_URL" }]
  cmd: agent-browser up {{ if .url }}{{ esc .url }}{{ end }}
- group: browser
  name: [down, d]
  cmd: agent-browser down
- group: browser
  name: status
  cmd: agent-browser status
- group: browser
  name: env
  desc: 'CDP_HOST / CDP_PORT for a CDP client of your own. The visual-loop scripts need nothing.'
  cmd: agent-browser env
- group: browser
  name: host
  desc: |
    HOST ONLY (the Mac's Terminal). install | start | stop | list | status | logs | uninstall | install-chromium | run :
    extracts the kit from the image into ~/Library/Application Support/agent-browser/<project>/kit, then runs host-agent.sh <sub>.
  args: [{ name: sub, default: status }]
  cmd: |
    KIT="$HOME/Library/Application Support/agent-browser/$(sed -n 's/^DC_PROJECT=//p' .devcontainer/.env)/kit"
    mkdir -p "$KIT"
    docker compose -f .devcontainer/docker-compose.yml run --rm --no-deps -T app agent-browser host-kit | tar -x -C "$KIT"
    bash "$KIT/host-agent.sh" {{ esc .sub }}
```

## The channel, for whoever debugs it

Files under `.devcontainer/tmp/agent-browser/` (`host/` for the host side) :
`cmd` = `<nonce> up <url> | restart | down | stats | window [<url>] | handback`,
written by the container ;
`state` = `<nonce> <running|stopped|idle> <pid> <url>`, `heartbeat` (an
epoch, every second), `port` (its proxy port, read by `agent-browser` when
digits) and `window` (the nonce of the `window` cmd, while the user has a
window — the state word stays `running` for the icons and visual-loop),
written by the supervisor ; `stats`, `flags` (bench
switches only : `--disable-frame-rate-limit`, `--disable-gpu-vsync`,
`--window-size=W,H`), `activity`, `hold`. Polled, not inotify (the bind mount
crosses the VM boundary). The supervisor is `host-supervisor.mjs` — one node
script for every OS, its DevTools proxy in the same process, so a stopped
supervisor never leaves a proxy holding the port. It never reads nor writes through a
symlink the container could leave there, takes the URL after `--`, and never
echoes a refused URL. Tests : `bash test/agent-browser.test.sh` in the
sandbox repository, and `node --test
/opt/devcontainer/base/skills/agent-browser/host/cdp-proxy.test.mjs` anywhere
(the live part runs when `AGENT_BROWSER_TEST_CDP=host:port` names a browser
showing a page on the test origins).
