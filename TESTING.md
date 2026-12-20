# Image test catalogue

**1266 assertions**, each documented twice: what it protects, in plain
language and with no prerequisites — then the mechanism, for whoever touches
the code.

Plus **9 assertions** for the [release gate](#release-check), counted
separately and deliberately: they don't run in `wtf image test` but in
`wtf image release-check`, a different command, played once per version bump
and not on every iteration. Adding them in would obscure that the total above
is that of **one complete pass** of the suites.

Plus **26 assertions** for the [Windows host agent](#host-agent-windows),
counted separately too: a Pester suite, its pure part runnable wherever
PowerShell is, its Task Scheduler part only on Windows (a VM) — never in
`wtf image test`.

| Column | For whom |
|---|---|
| **What it guarantees** | anyone: the promise kept, and the trouble avoided if it breaks |
| **Mechanism** | dev: the file, the function, how it is measured |

The label on the left is the one printed at runtime — it's how you find an
assertion again once it has gone red.

---

## How to run

```
wtf image test
```

**One complete pass is two runs.** No suite runs on both sides, by
construction:

- **container** — bash 4, GNU coreutils, python3. Tests the **logic**: the
  repo's own scripts, run directly.
- **host** — Docker. Tests the **packaging**: the actually-built image, a
  real `FROM`, a running firewall.

The host side also replays the container half **inside** the image, so one
command there covers everything. Rebuild first, or you're testing a stale
image:

```
bash test/run-image-suites.sh --build && wtf image test
```

### Only what a change touches

```
wtf image test --changed master
wtf image test --suites claude-general,manifest
```

`--changed <base>` runs the suites the files changed since `<base>` concern —
committed, staged, unstaged and untracked. `--suites a,b` runs exactly those.
A suite covers a file when its entry script names the path (derived), or when a
row of [`test/suites.map`](test/suites.map) says so (declared) ; the
`Dockerfile`, `.dockerignore`, `package.json`, `test/run-all.sh` and `test/lib/`
select every suite. Each changed file is printed with its suites, and a file
nothing covers is printed `⚠ no suite covers <file>` — never skipped silently.
To see the selection without running it:

```
bash test/select-suites.sh --changed master
```

A targeted run starts its container-side suites **in parallel**, each with its
own `TMPDIR`, and prints one summary ; host suites stay sequential (one Docker
daemon, fixed host ports). In the devcontainer it names what the host still
owes for the same change, and on the host the container replay gets the same
selection. Its log is `test/results/<side>-targeted.log`, so a targeted run
never stands in for a full one.

**The full run (no flag) on both sides is still due** before a release — once,
on the version being released — and whenever `run-all.sh`, the map or a shared
file changed (`--changed` already selects everything then).

A new suite is added in three places, or `suite-map` goes red: its `run` line
in `run-all.sh` (the id first), its `suite` line in `test/suites.map`, and its
section here.

## Breakdown

| Suite | Half | Assertions | The question asked |
|---|---|---|---|
| [`conf`](#conf) | container | 17 | is my config line read the way I think it is? |
| [`manifest`](#manifest) | container | 45 | is the repo tree the one the image will copy? |
| [`firewall`](#firewall) | container | 289 | does the confinement hold, identically? |
| [`toolkit`](#toolkit) | container | 126 | can someone bring their own patcher, refuse one, override one, and move between versions? |
| [`claude-account`](#claude-account) | container | 15 | can a container switch subscription without touching anyone else's login? |
| [`creds-watch`](#creds-watch) | container | 16 | does a token refreshed elsewhere reach this container within seconds, and only the right slot? |
| [`creds-keeper`](#creds-keeper) | container | 15 | is every account kept signed in, refreshed once for all containers, and never blanked? |
| [`vscode-logs-mirror`](#vscode-logs-mirror) | container | 17 | do the VS Code server's logs reach the workspace mount, current and complete, without a second daemon? |
| [`session-signals`](#session-signals) | container | 6 | do the two clock-watching hooks still propose, and stay silent otherwise? |
| [`devc-sweep`](#devc-sweep) | container | 58 | can the container reclaim its own disk without touching anything still in use? |
| [`session-hibernate`](#session-hibernate) | container | 32 | does an idle session sleep and wake as the same session, and never while it is working? |
| [`ll-router`](#ll-router) | container | 99 | can one session use Claude and Ollama models without the subscription token ever reaching Ollama, and does a dead router never silently strand cloud sessions? |
| [`worktree-guard`](#worktree-guard) | container | 5 | does every `git worktree add` land under `.claude/worktrees/`? |
| [`claude-general`](#claude-general) | container | 13 | does the shared general level stay out of a project that did not opt in, plug in and follow its classic / ro / rw switch, and seed from the project's stage, without ever stopping a boot? |
| [`scope-guard`](#scope-guard) | container | 9 | is a write to the general level refused when it names a project, a path or data, and does the monthly sort propose without touching anything? |
| [`suite-map`](#suite-map) | container | 27 | does `--changed` pick the suites a file concerns, say when none does, and can a suite be left out of the map? |
| [`notify-cli`](#notify-cli) | container | 19 | does `notify send` append exactly the contract's `send` line, and refuse everything else? |
| [`agent-browser`](#agent-browser) | container | 125 | can the agent get a browser of its own — or two at once — reach only what the project allows, look the same headless, and hand it to the user? |
| [`host-agent-windows`](#host-agent-windows) | Windows (pure part: any pwsh) | 26 | does the Windows host agent install, stop and clean up after itself the way the Mac's does? |
| [`agent-browser-live`](#agent-browser-live) | host | 9 | …and does the proxy hold in front of a real Chromium, with visual-loop's own client — and can that client play a game through it, and draw the menu-bar icon? |
| [`overlay`](#overlay) | container | 110 | who wins when two layers give the same file? |
| [`overlay` §4](#overlay-4) | host | 9 | …and against the real image? |
| [`image`](#image) | host | 62 | does the image contain what we think it does? |
| [`privilege`](#privilege) | host | 29 | can `node` widen the firewall itself? |
| [`escalation`](#escalation) | host | 18 | can `node` stop being `node`? |
| [`capability-guard`](#capability-guard) | host | 13 | when the firewall cannot start, does it say what is actually missing? |
| [`bypass`](#bypass) | host | 14 | does the network confinement hold against known bypasses? |
| [`port-gate basic`](#port-gate) | host | 21 | does opening a host port open the host? |
| [`port-gate strict`](#port-gate-strict) | host | 24 | …and the same, with mitmproxy in the path? |
| [`extend`](#extend) | host | 34 | and if someone builds from ours? |

The rows above, `host-agent-windows` aside, make up the total of **1266**, and nothing else counts
toward it: that is the definition of "one complete pass". The figures count
*documented* claims — the rows of the tables below — not the lines a run
prints: a table row covering "one assertion per shipped binary" is one claim
and twenty printed ✔. The release gate is
a separate command, hence a separate row, outside the total:

| Outside `image test` | Half | Assertions | The question asked |
|---|---|---|---|
| [`release-check`](#release-check) | host + agent | 9 | is this image publishable? |

---

## `conf` — the shape of config files {#conf}

**17 assertions · container · [`test/conf.test.sh`](test/conf.test.sh)**

Every piece of project config is a family of `.txt` files: one entry per
line, `#` as comment, blank lines ignored, edge whitespace trimmed. The
firewall, the hooks to disable, the skills to disable — same format, **one**
reader ([`bin/devc-conf.sh`](bin/devc-conf.sh)). This suite is that reader's
contract.

### Line format

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| comments, blanks and edge whitespace are stripped | A readable config — comments, blank lines, indentation — yields exactly the intended entries, no more, no less. | 7-line fixture (full-line comment, indented, blank, tabbed, trailing `#`) → `conf_entries` yields 4 entries. |
| the cut is at the first # on the line | A comment can talk about `#` without breaking the line. | `echo # why # and more` → `echo`. Pins `${raw%%#*}` (first occurrence) against `${raw%#*}` (last). |
| interior whitespace is preserved | An entry containing a space is not mangled. Only the edges are trimmed. | `  spaced  out  ` → `spaced  out`. This is the deliberate difference from `ports_entries`, which does compress. |
| CRLF line endings do not leak into the entry | A file edited on Windows works like any other. No invisible bug from a carriage return. | `printf 'a\r\nb\r\n'` → `a`, `b`. `\r` is in `[:space:]`, so trailing trim catches it. |
| a last line without a trailing newline is not lost | The last line counts, even if the editor left off the final newline. | `printf 'x'` (no `\n`) → `x`. Relies on the `read` loop's `\|\| [ -n "$raw" ]` guard. |
| a comment-only file yields nothing | A sample file, all comments, does not activate anything by accident. | File of comments and whitespace → empty output. |
| a file ending on a blank line still succeeds | **A well-formed file does not kill startup.** Real bug: a trailing blank line made the function exit in error, and the caller died with it. | `conf_entries` explicitly returns `0`. Without that, the loop's last command is `[ -n "$line" ] && printf`, so rc 1 under `set -e`. |
| and one ending on a comment too | Same thing for a file ending on a comment — the most common shape. | Same, fixture ending on `# tail comment`. |
| a leading ! is handed over verbatim | The `!` prefix (the deliberate opt-in to turn off a mandatory hook) crosses the reader intact. | The parser ignores `!`'s semantics; `disabled_mode()` interprets it, further down. |

### Missing entry

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| a missing file yields nothing | Not creating the file is normal usage, not a failure. | `conf_entries /nonexistent/path` → empty output. |
| and that is not an error | Startup continues when the config is absent. | Return code `0`. |
| no argument at all yields nothing | A call with no argument (path unresolved upstream) breaks nothing. | `${1:-}` then the `[ -n "$f" ]` guard. |
| and that is not an error either | Same, on the return-code side. | `return 0`. |
| a directory is not a config file | A directory bearing the expected name does not derail the read. | The guard is `[ -f ]`, not `[ -e ]`. |

### Consistency with the other write sites

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| grep -cE '^[[:space:]]*[^#[:space:]]' matches conf_entries | The four places that simply **count** active lines count the same way the official reader does. If the format ever changes, this assertion falls and names the files to update. | Compares `grep -cE '^[[:space:]]*[^#[:space:]]'` against `conf_entries \| grep -c .` on a gnarly fixture. Covers `reload-firewall`, `shell-init.sh`, `30-firewall-local-banner.sh`, `22-firewall-bake-warn.sh`. |

### The `ports` overlay

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| interior whitespace is squeezed out | `host : 9222` and `host:9222` name the same service: perfect typing isn't required. | `ports_entries` applies `${entry//[[:space:]]/}` **per line**. |
| entries stay on separate lines | **Two services stay two services.** Real bug fixed: entries stuck together into a single token and the probes targeted a nonexistent host. | The squeeze is done line by line, never `\| tr -d '[:space:]'` on the stream — that class includes `\n`. |

---

## `manifest` — the shape of the repo {#manifest}

**44 assertions · container · [`test/manifest.test.sh`](test/manifest.test.sh)**

A static check, before any execution: is the repo tree exactly the one the
`Dockerfile` is about to copy into the image? This is the least dramatic and
most cost-effective suite — it catches oversights at the point where they
are cheapest.

### General layout

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| top-level entries are exactly the manifest | Nothing appears or disappears at the root without a deliberate decision. A forgotten draft doesn't ship in a public image. | Root `ls` compared to a literal `EXPECTED_TOP` list. |
| bin/ holds exactly the 28 shipped binaries | The shipped toolbox is the one we think it is — no extra script, none missing. | `ls bin` compared to `EXPECTED_BIN`. |
| assets/opt holds exactly claude-general hooks knowledge shell-init.sh skills zshrc | The source tree of `/opt/devcontainer/base` is frozen — the image adds `docs/` there from the repo root, and the image suite freezes that side. | `ls assets/opt` compared to a list. |
| etc-firewall holds exactly addons dnsmasq.conf domains.d policy.d tests | Same for the shipped firewall config. | `ls assets/etc-firewall` compared to a list. |

### Execute permissions — 13 assertions

| Assertion | What it guarantees | Mechanism |
|---|---|---|
Eleven tools, one assertion each. Same guarantee: **the file can actually be
launched**. An execute bit lost at commit time would only surface when a
client starts up. Same measurement everywhere: `stat -c '%a'` then mask
`& 0111` — not `test -x`, which lies on a Docker Desktop mount.

| Assertion | The tool in question |
|---|---|
| compile-policy.py is executable | compiles the network allowlist |
| devc-hook is executable | runs the lifecycle steps |
| firewall-blocks is executable | shows what the firewall blocked |
| firewall-docker-setup.sh is executable | compiles the ruleset at build time |
| init-firewall.sh is executable | starts the firewall |
| install-extensions is executable | installs the VS Code extensions |
| mitm-init.sh is executable | starts HTTPS inspection |
| reload-firewall is executable | hot-reloads the personal layer |
| sync-creds is executable | syncs credentials |
| sync-skills is executable | installs skills |
| test-firewall.sh is executable | checks confinement from the inside |

And the two exceptions:

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| devc-conf.sh is NOT executable (sourced library) | A **sourced** library is not launchable: what runs and what gets included stay visually distinct. | Same measurement, inverted assertion. |
| firewall-digest.sh is NOT executable (sourced library) | Same for the digest library. | Same. |

### Content inventory

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| on-create.d has 2 fragments | The number of startup steps is known and intended; none gets added by accident. | `find … -name '*.sh' \| wc -l`. |
| post-create.d has 4 fragments | Same. | Same. |
| post-start.d has 26 fragments | Same — it's the busiest phase. | Same. |
| the doc the boot panel links to exists | The panel prints a URL to whoever just got a warning; a link into the repository is only as good as the file at the end of it. | `docs/boot-warnings.md` and `docs/index.md` present, and `bin/boot-summary` names that exact file. |
| no lifecycle fragment draws a box | One fact, one line. Five fragments used to draw a `╔═══╗` each, independently, so they stacked — and the update probe spent eight framed lines on a single fact. The frame belongs to the boot panel, and the panel is `bin/boot-summary`, not a fragment. | `grep -r '╔' assets/opt/hooks/`: no hit. |
| skills/ has 13 dirs and no loader script | The shipped skill set is frozen, and the single-layer v2 loader cannot come back at the skills-layer root. | Directory count + absence of the script. |
| 75-skills-sync does not prefer a workspace loader | The hook that installs skills cannot be steered by a project's leftover v2 loader — the branch that preferred it installed the project layer alone and dropped base + ext silently. | `grep` for the old workspace path in the fragment: absent. |
| knowledge/ has 10 files | The shipped knowledge sheets are complete. | Count. |
| INDEX.md links `<topic>.md` — one per sheet | A sheet nobody links is a sheet nobody loads: `INDEX.md` is what Claude reads to decide which file to pull, so the count alone guarantees nothing. | For each `knowledge/*.md` but `INDEX.md`, `grep` for a markdown link to it in `INDEX.md`. |

### Forbidden content

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| floating-perms does not ship in the image | An internal tool, deliberately removed, does not come back through the back door. | Path absence. |
| no .local overlay anywhere under assets/ | **No personal configuration ships in a public image.** `.local` files are, by convention, private. | `find assets -name '*.local*'` must be empty. |
| no .DS_Store anywhere | No macOS litter in the image. | `find -name .DS_Store` empty. |
| no project-layer domains.txt ships in the image | The image does not carry a project's allowlist: that's the project's job to provide. | Absence of `assets/etc-firewall/domains.txt`. |
| base allowlist domains.d/00-base.txt ships in the image | …but the vital minimum is there, or nothing leaves the container. | File present **and** non-empty. |

### Consistency and syntax

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| every hook delegating to a workspace script has a baked fallback | A project that provides no plumbing still starts. Hooks don't assume the workspace is present. | For every hook citing `/workspace/…`, require an `elif` branch to the shipped equivalent. |
| bash -n on every shipped shell script | **No shipped script has a syntax error.** Otherwise the failure happens at the client's, at startup. | `bash -n` on every `*.sh` under `bin/`, `assets/opt/hooks/`, `assets/etc-firewall/tests/`. |
| compile-policy.py parses | The firewall rule compiler is syntactically valid. | `python3 -c "ast.parse(...)"`. |
| every firewall addon parses | Same for every network inspection module. | `ast.parse` loop over `addons/*.py`. |
| every Dockerfile COPY source exists in the tree | **The build cannot fail on a dead path.** A `COPY` pointing into thin air breaks far from its cause. | Extract sources from every `COPY` line, test existence. |

### The dispatcher, against the shipped layout

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| devc-hook on-create --dry-run enumerates 2 fragment(s) | The dispatcher does find the steps where the image puts them. | `--dry-run` on the repo tree, count of `WOULD RUN`. |
| devc-hook post-create --dry-run enumerates 4 fragment(s) | Same. | Same. |
| devc-hook post-start --dry-run enumerates 19 fragment(s) | Same. | Same. |
| post-start fragments enumerate in numeric order | **Step order follows the numeric prefix.** The firewall must start before anything that needs the network. | The enumerated list is compared to its sorted version. |

### Metadata

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| package.json parses and has a semver version | The published version is readable and well-formed. | `jq` + semver regex. |
| cc-versions.json parses, non-empty, default listed | The Claude Code version matrix is consistent and its default value exists. | `jq`: non-empty, the `default` key is in the list. |
| publish.yml parses as YAML | The publish workflow won't break on an indentation error. | `python3 -c "yaml.safe_load(...)"`. |

---

## `firewall` — network confinement {#firewall}

**266 assertions · container · [`test/run-firewall-suites.sh`](test/run-firewall-suites.sh)** — eight sub-suites.

The image confines the network: only the names on an allowlist get out. This
suite checks that the list is compiled correctly, that it is compiled
**reproducibly**, that a forged list is rejected, and that it cannot be
reloaded by accident.

Three sub-suites — `parse-domains`, `split-local`, `addons` — had existed for
a long time without any runner calling them. Wiring them up immediately
revealed that `split-local` was looking for `compile-policy.py` at a path
that doesn't exist in **either** layout: it could never have run. A suite
nobody runs protects nothing and rots in silence.

### `parse-domains` — the list's extended syntax (47)

`compile-policy.py`'s parser: bracketed methods, indented path scopes,
`!disable`, wildcards, merging across `domains.d/*.txt`. **This is the
grammar the entire confinement is written in** — a misunderstood line allows
or blocks the wrong host, silently. Also covers refusals: invalid hostname,
unknown method, malformed bracket, orphan path.

### `split-local` — the base/local split (30)

`--split-local` mode separates the image layer from the project layer. This
is what lets `reload-firewall` reload the second **without touching** the
first, and lets the hardened bake exclude the project layer. If the
separation leaks, a workspace file ends up in the image's frozen set.

### `addons` — the mitmproxy addons (80)

The three L7 addons (`policy_enforce`, `format_detect`, `passive_log`),
driven by a fake `HTTPFlow` against a synthetic compiled policy. Checks the
expected `X-Block-Reason`, or the pass-through. `mitmproxy.http` and
`ruamel.yaml` are stubbed so the addons load without the bundle — and it is
indeed `ruamel.yaml`, not PyYAML, because that's what mitmproxy's PyInstaller
bundle ships.

The last nine swap that synthetic policy for the **real one**, compiled from
this repository's `policy.d/` and `domains.d/`, and drive the same addon
through it. The distinction matters: everything above proves the *engine*
behaves; only these prove the *rules this image ships* are the rules we meant,
which is exactly what a widening changes. `api.github.com` is otherwise pinned
to `anthropics/*`, and the extension-patch hook needs two owner-agnostic
openings on it — so every allow is paired with the near miss it must refuse.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| GET a source tarball of any repository → pass | How a patch set is fetched at boot; owner-agnostic because the image names no repository. | Real compiled policy through `policy_enforce`. |
| GET the tag list / the latest release → pass | The two questions `ext-patches-update` asks to find out which refs exist. | Same, both paths. |
| GET the plural `/releases` → blocked | The near miss: it pages every release *body*, a lot of arbitrary text for a question whose answer is one ref name. | `endpoint_not_matched`. |
| GET the contents API of another owner → blocked | The exfiltration path the owner-agnostic rules must not have opened. | `endpoint_not_matched`. |
| GET a repository of another owner → blocked | The repo-metadata rule stays pinned to `anthropics/*`; only the three named paths are generic. | `endpoint_not_matched`. |
| POST to an allowed path → blocked | Read-only means read-only: an allowed path is not an allowed verb. | `method_not_allowed`. |
| GET a gist → blocked | Still refused after the widening. | `blocked_path`. |
| GET the tag list with `per_page` out of range → blocked | The bound is the difference between one page of refs and walking the repository. | `query_param` violation. |

### `parse-ports` — which file, and how it's read (13)

`ports.txt` lists the services reachable over direct TCP. The file was
called `direct-tcp-allow.txt` until 2026-08-10; both names are read during a
transition version.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| the new name is picked up | The new name works. | `ports_file` returns `<dir>/ports.txt`. |
| and says nothing about it | Using the current name produces no stray warning. | Empty stderr. |
| the old name is still read | **An upgrade does not break existing projects.** The old name still works. | `ports_file` returns `direct-tcp-allow.txt` if only that one exists. |
| and warns that it is deprecated | …but a warning is given, so the transition happens. | stderr contains `deprecated`. |
| with both present, the new name wins | No ambiguity during migration: one rule, not two. | New name takes priority. |
| and the old one is named as ignored, not applied silently | **We never let a rule seem to apply when it is being ignored.** | stderr contains `ignoring`. Never a union: that would duplicate iptables rules. |
| no file at all resolves to nothing | Not opening a port is normal usage. | Empty string. |
| and that is not an error | Startup continues. | Return code `0`. |
| comments, blanks and whitespace are stripped | A commented `ports.txt` yields the right entries. | Mixed fixture → 4 entries. |
| CRLF line endings do not leak into the entry | File edited on Windows: same result. | `a:1\r\n` → `a:1`. |
| a comment-only file yields nothing | The shipped sample file opens nothing. | Empty output. |
| a last line without a trailing newline is not lost | The last rule counts. | `x:1` with no `\n` → `x:1`. |
| a missing file yields nothing, without failing | No file = no port opened, not a failure. | Return code `0`. |

### `parse-inbound` — the only exceptions to `INPUT DROP` (44)

`inbound.txt` lists the ports a peer outside the container may open a flow to.
It is the one file that turns a `DROP` into an `ACCEPT`, so its parser is
strict: anything but `udp:<port>` / `tcp:<port>`, optionally followed by the
word `out` on a udp line, is named on stderr and dropped.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| comments, blanks and whitespace are stripped ; the out flag is kept, one space | A commented `inbound.txt` yields the right entries, and `udp:50103   out` comes out as `udp:50103 out` whatever the whitespace (space, tab, a comment after). | Mixed fixture → 8 entries, interior whitespace squeezed like `ports_entries`, the flag normalised. |
| and a valid file says nothing on stderr | No stray warning on a correct file. | Empty stderr. |
| CRLF line endings do not leak into the entry, flagged or not | File edited on Windows: same result. | `udp:1\r\n` → `udp:1`, `udp:3 out\r\n` → `udp:3 out`. |
| a last line without a trailing newline is not lost | The last port counts. | `udp:7` with no `\n`. |
| a comment-only file yields nothing | A sample file opens nothing. | Empty output. |
| a missing file yields nothing, says nothing, and succeeds | No file = no exception, not a failure, not a warning. | Empty output, rc 0. |
| *(×18 cases, 2 assertions each)* — dropped, the good lines around it kept / named on stderr | **A malformed line is never applied and never vanishes in silence**, and it does not take its neighbours with it. Cases: unknown protocol, upper-case protocol, port 0, 65536, six digits, no port, no protocol, a range, a leading zero, a `host:port`, garbage, a negative port ; and for the flag : `out` glued to the port, `OUT`, `out out`, another word, `out` first, `out` on a tcp line. | The bad line sits between `udp:1000` and `tcp:2000`; output must be exactly those two, stderr must name the line as typed. |
| out on a tcp line — the reason is named | The one flag rejection with its own cause says it : `'out' is udp only`, not the generic grammar message. | stderr content. |
| a file of only bad lines still succeeds | A caller under `set -e` (`init-firewall.sh`) does not die on a bad config — it logs and boots without the exception. | rc 0. |

### `bake-idempotency` — compiling at build time (37)

The ruleset is compiled **at build time** and frozen into the image.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| T2 · exit 0 | The hardened compile (no personal overlay) succeeds. | Bake script's return code. The suite unsets an ambient `FIREWALL_ALLOW_LOCAL_AT_REBUILD` first: a devcontainer whose `.env` opts in exports it to every shell, and T2 would silently bake with the opt-in. |
| T2 · effective/dnsmasq-domains-base.conf present | The base DNS config is produced — without it, no allowed name resolves. | File presence. |
| T2 · effective/policy.compiled.yaml present | The HTTPS inspection policy is produced. | Presence. |
| T2 · effective/hosts.txt present | The readable host list is produced (this is what the probes read). | Presence. |
| T2 · effective/sources.sha256 present | The sources' digest is recorded — this is what, at startup, will tell whether the frozen set is still valid. | Presence. |
| T2 · effective/local-included present | The marker saying whether the personal layer was included is written. | Presence. |
| T2 · effective/dnsmasq-domains-local.conf present | The personal layer's DNS config is produced (empty in hardened mode). | Presence. |
| T2 · baked-at stamped | We know when the image was compiled. | `baked-at` file non-empty. |
| T2 · domains.local.txt excluded | **By default, a developer's personal list does not ship in the image.** This is the hardened behavior. | The file is not in the destination. |
| T2 · policy.local.d/ excluded | Same for personal policies. | Directory absent. |
| T2 · local-included=0 | The marker explicitly states the personal layer is excluded. | File content. |
| T2 · inbound.txt carried into dest | The project's inbound exceptions reach the image. | Seeded `udp:50101` + `udp:50105 out`, byte-compared in dest. |
| T2 · build log names the inbound entries, flag included | A malformed line shows in the build output, where it is cheap to fix — and a flag shows as a flag. | `inbound        : udp:50101 udp:50105 out` in the bake output. |
| T2 · build log warns about the 'out' flag | **The channel out past the allowlist is named where a project first sees its bake**, not only in a boot log nobody reads. | `⚠ inbound 'out'` line in the bake output. |
| T3 · exit 0 | The compile **with** opt-in also succeeds. | Return code. |
| T3 · local-included=1 | The marker reflects the opt-in. | Content. |
| T3 · opt-in does add a host | The opt-in has a measurable effect: the list widens. | Host count, strict comparison. |
| T3 · ambient opt-in drops no host | Enabling the opt-in **never** loses a host: it is purely additive. | `>=` comparison. |
| T3 · the two bakes have different digests | The two modes are distinguishable: a hardened image and a permissive one will never be confused. | The digests differ. |
| T4 · exit 0 | Recompiling on top of an existing compile succeeds. | Return code. |
| T4 · short-circuited on digest match | A pointless rebuild is avoided: time saved, and above all no drift. | Short-circuit message. |
| T4 · effective/ byte-identical across runs | **Two identical compiles give an identical result, byte for byte.** Without this, there's no way to tell whether an image has drifted. | `diff -r` between two runs. |
| T4b · exit 0 | A project slipping in a forged ruleset does not crash the build… | Return code. |
| T4b · forged effective/ discarded, ruleset recompiled from sources | **…and its forged set is discarded, not installed.** This is an attempt to inject arbitrary network rules. | The `evil.example.com` marker does not appear in the output. |
| T4b · forged baked-at discarded | The forged date is discarded too. | The forged date is not kept. |
| T5 · base conf matches live | What was just compiled matches what's actually in effect: the compile does not drift from reality. | Normalized `diff` against `/var/run/…`. |
| T5 · local conf matches live | Same for the local layer. | Same. |
| T6 · refused (exit 1) | **An empty allowlist is refused, never applied.** An empty list is a container that can no longer reach anything. | Return code 1. |
| T6 · nothing promoted | And the old set stays in place instead of being overwritten. | Destination unchanged. |
**T7 — the digest must move for every compiler input.** Eight inputs, one
assertion each. If any one of them were not accounted for, it could be
changed without the image noticing: at the next startup it would reinstall
the old ruleset **silently**. Same measurement everywhere: change the input,
the digest must change.

| Assertion | The monitored input |
|---|---|
| T7 · moves on domains.txt | the project allowlist |
| T7 · moves on domains.local.txt | the personal allowlist |
| T7 · moves on default-mode | the firewall mode (`strict` / `basic` / `off`) |
| T7 · moves on domains.d/ addition | an added per-ecosystem allowlist file |
| T7 · moves on policy.d/ addition | an added inspection policy |
| T7 · moves on policy.local.d/ addition | an added personal inspection policy |
| T7 · moves on compile-policy.py version | the compiler itself, which changes on every image version bump |
| T7 · moves on local-included flag | the decision to include the personal layer or not |

And one input that must **not** move it: `inbound.txt`. `init-firewall.sh`
reads it into iptables rules at every boot and nothing of it is frozen, so
hashing it would only force a pointless recompile.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| T7 · does not move on inbound.txt (read at boot, not compiled) | An inbound change does not cost a DNS/policy recompile. | Entry appended → digest unchanged. |

### `frozen-fastpath` — trust the frozen set, or recompile (14)

At startup, the image installs the compiled set **if and only if** the
sources haven't moved since. Otherwise it recompiles, and says why.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| extracted the real decision block | The test reads the script's real decision logic, not a copy that could drift. | Textual extraction of the block, size check. |
| C1 · takes the frozen set | Normal case: fast startup on the frozen set. | Decision = frozen. |

**C2 — any change to a source hands control back to the compiler.** Six
sources, one assertion each. Without them, one could edit their config with
zero effect, and zero message. Same measurement: change the source after the
compile, the decision must flip to "recompile".

| Assertion | The changed source |
|---|---|
| C2 · refuses after a change to domains.txt | the project allowlist |
| C2 · refuses after a change to domains.local.txt | the personal allowlist |
| C2 · refuses after a change to default-mode | the firewall mode |
| C2 · refuses after a change to domains.d/ | an allowlist file |
| C2 · refuses after a change to policy.d/ | an inspection policy |
| C2 · refuses after a change to policy.local.d/ | a personal policy |

Then the four other situations:

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| C3 · refuses when domains.local.txt appears in /etc | Slipping a personal layer in **after** a hardened build does not sneak it past. | File added afterward → recompile. |
| C4 · falls back to compiling | An old image, with no frozen set, still starts. | Absence of `effective/` → recompile. |
| C5 · refuses an empty dnsmasq-domains-base.conf | A truncated frozen set (full disk, interrupted copy) is not installed as-is. | File emptied → recompile. |
| C5 · refuses an empty policy.compiled.yaml | Same for the inspection policy. | File emptied → recompile. |
| C5 · refuses a missing dnsmasq-domains-local.conf | Same when a file is missing instead of empty. | File deleted → recompile. |
| C6 · refuses when compile-policy.py changed | An image version bump, which changes the compiler, invalidates the frozen set. | The digest includes the compiler. |

### `reload-firewall-guards` — reloading, but not just any old way (24)

`reload-firewall` applies the personal layer **hot**. This is a privileged
operation: a cascade of guards protects it.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| T8 · exit 0 | **Preview** is available to everyone, no privilege needed. | `--dry-run`'s return code. |
| T8 · prints the .local source hashes | You see exactly which files were read — the workspace being editable by anything. | Digests printed. |
| T8 · prints the host delta | You see what would change before deciding. | Delta section present. |
| T8 · the added host shows as + | An addition visibly reads as an addition. | Line prefixed `+`. |
| T8 · prints the unified diff | The full detail is available. | Diff format. |
| T8 · states nothing was applied | **No ambiguity: the preview changes nothing.** | Explicit message. |
| T8 · live runtime confs untouched | And it's true: the files in effect do not move. | Before/after comparison. |
| T8 · /etc/devcontainer-firewall untouched | Same for the system config. | Before/after comparison. |
| T8b · exit 0 | Previewing with no overlay at all works. | Return code. |
| T8b · renders the empty-overlay case | …and renders a readable empty case, not broken output. | Expected rendering. |
| T9 · apply refused as non-root (exit 1) | **Applying requires root.** | Return code 1. |
| T9 · names the reason | The refusal explains why. | Message. |
| T9 · names the host-side alternative | …and gives the procedure from the host. | Message. |
| T9 · names the unprivileged preview | …and reminds that the preview, at least, is open. | Message. |
| T9 · states why sudo is not granted | …and why `sudo` is deliberately not granted. | Message. |
| T9 · EUID guard precedes the CLAUDECODE guard | Guard order is fixed: the message you get is the right one, not a later guard's. | Message order. |
| T9 · piped 'yes' still refused | **You cannot bypass the confirmation by piping `yes`.** | Standard input fed → still refused. |
| T9c · mode 'off' refused | Reloading while the firewall is off is refused rather than silent. | Return code 1. |
| T9c · mode 'okeish' refused | An unknown mode does not pass as a valid one. | Return code 1. |
| T9c · mode 'nonsense' refused | Same, another value. | Return code 1. |
| T9c · 'off' explains there is nothing to reload | The refusal is instructive. | Message. |
| T9c · 'okeish' names the replacement | …and suggests the correct value. | Message. |
| T9b · unknown flag exits 2 | A typo in a flag does not run something else instead. | Return code 2, distinct from 1. |
| T9b · --help prints the header | Help works. | Header present. |

---

## `toolkit` — bring your own patcher {#toolkit}

**126 assertions · container · [`test/toolkit.test.sh`](test/toolkit.test.sh)**

The image installs Anthropic's Claude Code extension exactly as published and
patches nothing. What it ships is the *toolkit* that can run a patcher —
`run-all.sh`, `_common.py`, `AUTHORING.md` — for people who keep their own, on
their own installation. So the suite asserts a contract rather than a registry:
there is no patcher here to describe.

Three questions. First, that the shipped tree really is toolkit-only: a patcher
creeping back into the build is the compliance regression that matters, and it
is cheaper to catch here than in a legal review. Second, that `PATCH_DIR`
genuinely decouples patchers from the toolkit — including `from _common import
…`, which used to work only because the two happened to be neighbours, and now
depends on the orchestrator exporting `PYTHONPATH`. Third, that the selection
vocabulary and its refusals survived the move.

Everything is driven by **probe patchers** written into a throwaway directory:
a header, a sentinel, an idempotent guard, and a real `_common` import. The
registry half — headers agreeing with a catalogue, sentinels really present in
a real bundle — left with the patchers, to the repository that holds them. The
"inside a real image" half is in [`image`](#image) and [`extend`](#extend),
where the extending image brings two probes of its own precisely because the
base brings none.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| the shipped tree is exactly the three toolkit files | The one assertion a reviewer would ask for: no patcher ships, and nobody has to take that on trust. | `ls` compared to a literal. |
| no patcher ships in this repository | Same claim from the other side, so a `.py` added under any name is caught. | `find -name '*.py' ! -name _common.py`. |
| `PATCH_DIR` runs patchers that live outside the toolkit | The seam the `45-ext-patches.sh` hook and `restore-ext-patches` both depend on. | Probes in a tmp dir, `PATCH_DIR` pointed at it. |
| a patcher imports `_common` through `PYTHONPATH` | The fragile half of the split: `sys.path[0]` is the *patcher's* directory, which no longer holds `_common.py`. | stderr checked for `ModuleNotFoundError`. |
| all / none / category / name / additive / whitespace | A selection still selects, and adding a name to a category widens instead of replacing. | Counting `→ <name>.py` announcements. |
| an unknown token exits 2 and applies nothing | A typo must fail loudly, not read as "that patch does not exist, so it is not applied". | Exit code plus an invocation count of zero. |
| a patcher without a category stops the run | Running something no header describes is the one thing worth breaking a build over. | A headerless `.py` dropped into the probe dir. |
| an unlisted category stops the run, and names itself | `AUTHORING.md` has always said "`ux`, `fix` or `notify`. Nothing else is accepted" and nothing enforced it: a typo registered fine, ran under `all`, and was invisible to a selection naming the category it meant. | A probe declaring `nofity`; exit code plus the word in stderr. |
| the summary is grouped by category, in `CATEGORIES` order | The category was read and validated since 4.1c and shown nowhere, so sixteen patchers reported sixteen undifferentiated lines. A group prints iff a registered patcher declares it, so a selection of `none` still accounts for every patcher. | The `── group ──` and status lines compared to a literal sequence, plus a header count under `none`. |
| **application order is the registry's, not the category's** | Grouping the *run* reorders patch application, and that order is load-bearing: two patchers rewrite the same `extension.js` chokepoint and only the first one there finds it — 8 red assertions in the patcher repository, measured. Presentation may group; application may not. | Probes named so the alphabetical and category orders differ; the `→ <name>.py` sequence compared to a literal. |
| a `SKIP` line does not repeat its own category | Under a `fix` header, `SKIP probe (fix)` is the group name twice. | The `none` selection grepped for a parenthesised category. |
| the summary shape the patcher repository parses | `claude-ext-patchs/test/apply.test.sh` reads this summary with two greps — its header at `:127` and `^  FAILED`, two leading spaces, at `:131` and `:165`. Nothing on this side pinned them, so a session could reshape the summary, stay green here, and break that repository the day someone bumps `toolkitRef`. | A deliberately failing probe; the header matched against `apply.test.sh`'s own regex, the `FAILED` lines counted at exactly two spaces, and the run still exiting 0. |
| an empty patch directory is not an error | The published image's nominal state: toolkit present, nothing to apply, exit 0. | Empty `PATCH_DIR`, and the shipped default. |

### three regimes of failure, and a step that has to leave its mark

Added with 1.8.0. Until then `run-all.sh` had two regimes — a patcher fails and
the run still exits 0, or a selection names nothing and it exits 2 before
anything runs — and `@patch-critical` was read in exactly **one** place: the
branch where a critical patcher is *de-selected*. At failure time it meant
nothing, so a patcher the extension does not activate without was reported
beside the cosmetic ones, under a summary line stating that all of them were
cosmetic.

And a sentinel answers "is this patch applied?", never "did all of it apply?".
A six-step patcher's step 4 had self-disabled on a newer extension version: it
printed a yellow line, returned the content unchanged and exited **0**, so there
was no `FAILED` entry, and its one declared sentinel — written by a *different*
step — stayed in the bundle. `--list` said `applied`. Nothing in the chain was
lying; nothing in it was looking. Hence `@patch-step: <id> <file> <marker>`,
read back out of the bundle after the run.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| a failing **critical** patcher exits 1, names itself in a banner, and names the recovery command | The third regime. A broken cosmetic patch must not fail a build; a patch the extension does not activate without is not a cosmetic patch. | A probe declaring `@patch-critical: true` and exiting 1; exit code plus two greps of stderr. |
| a failing **non**-critical patcher still exits 0 | The first regime, now explicitly scoped against the second instead of being the only one asserted. | A plain failing probe beside the critical one. |
| a succeeding critical patcher exits 0 | `critical` is not a mode, it is a consequence. | Same probe, exit 0. |
| an **N/A** critical patcher does not fail the run | The assertion that keeps the new exit from coupling to the version gate: a patcher out of range never runs, so it cannot have failed. Without it, every *retired* critical patcher would become a loud boot on the version that retired it. | A critical probe bounded below the fixture's version; `N/A` in the summary and exit 0. |
| a **de-selected** critical patcher still only banners | The pre-existing path, unchanged — `none` means none, but never silently. | Selection `none`; the old banner, exit 0. |
| a declared step that wrote no marker is `UNVERIFIED`, naming the step and the marker — and is **not** counted as `FAILED` | The defect above, reproduced: the probe's second step stands down with a yellow line and a zero exit while the first step's sentinel stays present. `UNVERIFIED` is its own bucket because failed means "exited non-zero and said so" and this means "exited zero and lied" — and because `apply.test.sh` counts `^  FAILED`. | A two-step probe told to stand down; the summary grepped for both line shapes. |
| lines sharing a step id are **OR**-ed, and a waived step is never read | A patcher applying a different flavour table per extension version writes a different marker for one step, so requiring every line would make it unexpressible. A step whose job is *stripping* a predecessor's injection correctly writes nothing on a clean bundle — that one is declared `@patch-step-waived`, so the hole is greppable and countable rather than a paragraph of prose elsewhere. | A second line for the same id naming a marker the probe never writes; and a waived id with the probe standing down. |
| `SKIPPED` and `N/A` are never `UNVERIFIED` | The pass walks `ok[]` only, so both gates are excluded by construction rather than by a second spelling of either. Both fixtures carry a plain probe alongside — without one, `ok[]` is empty, the pass short-circuits, and the assertion is green without reaching the code it claims to cover. Measured: a mutation putting `skipped[]` into the loop broke nothing until that probe was added. | Selection by bare name, and a bounded step-probe, each beside a plain one. |
| a patcher declaring **no** step draws no report — including beside one that does | Version skew is the normal case, not the exception: the orchestrator ships in the image, the patchers ship on their own tag, and the two move independently. A set predating `@patch-step` has no assertion to evaluate, so the false-report count is zero *by construction*. The mixed fixture is what exercises it — with no step anywhere, the outer gate stops the pass before the inner one is reached. | A pre-contract probe standing down; then a new-contract probe and an old one in one directory. |
| an unresolvable bundle turns verification **off**, with a note | Fail open, exactly as the version gate does. A checker nobody can evaluate must not start inventing failures — that is how a control becomes noise, and a noisy control is ignored, which makes it as useful as a silent one. | A non-existent extension dir; the note in stderr. |
| an **unverified critical** patcher exits 1 | The one place verification touches the exit status, and it does so through the critical flag, never on its own: a critical patcher that reported success while leaving a declared step unwritten is the same outcome as one that failed outright. | The step-probe plus `@patch-critical: true`, standing down. |

Every guard above was **mutation-checked**: each was broken in turn and the
suite had to go red. Two did not, at first — the `SKIPPED` and skew assertions
— and both are green today only because the fixtures were fixed, not because
the mutation was excused.

### the hook's brain, and moving between versions

The toolkit answers "can a patcher run". These answer "which patchers, and how
does one change that" — [`ext-patches-sync`](bin/ext-patches-sync), which the
`45-ext-patches.sh` fragments call on both lifecycle phases, and
[`ext-patches-update`](bin/ext-patches-update), which moves a container from
one pinned set to the next.

Until these existed, every suite could say `ext-patches-sync` *is executable*
and none could say what it *does*. That gap had already shipped a defect:
`--status` was documented from the first version and never parsed, so the one
flag whose whole promise is "change nothing" fell through to the apply path and
rewrote the extension. Both scripts are driven here against a throwaway `.env`,
a throwaway extension and a **stubbed `curl`** — an unfixtured request fails
rather than reaching the real network, so a test that forgets its fixture goes
red instead of going online.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| `--status` changes nothing | The regression that already happened once: a read-only flag that silently rewrote `extension.js`. | Bundle checksum before and after. |
| `--status` reports the pinned ref | The report is worth having only if it reads the same values the hook resolves. | Output grepped for the `.env` value. |
| `--status` never prints the token | Phase logs are collected verbatim into the release-check bundle. | Output grepped for the secret's literal value. |
| `--status` answers on an unconfigured checkout | "Nothing is configured" is the answer it was asked for, not a reason to exit silently. | Empty `.env`. |
| an unknown option is refused, not ignored | Ignoring a flag is how `--status` came to mean its opposite. | Exit 64 on `--nonsense`. |
| a pin for another version is reported | **The tag declares its target — `cc<version>-r<n>` — and nothing used to read it.** A pin left behind by a CC bump was applied verbatim: measured 2026-09-16, `cc2.1.258-r2` against extension 2.1.272, eight patchers failed and **nine applied**. The nine are the danger: a 2.1.258 anchor that still matches in 2.1.272 code, and `node --check` only proves the result parses. | Version parsed out of the ref, compared to the bundle's `package.json`. |
| …and names the version actually installed | A warning that gives one of the two numbers sends you to check the wrong one. | Both versions in the banner. |
| …and names the command that moves the pin | `ext-patches-update` resolves per CC version; the warning is useless without it. | Output grepped. |
| …while the patchers are still applied | **A warning, not a gate.** `ext-patches-sync` must never fail a boot, and a half-applied bundle is worse than a fully-applied one that says it is suspect. | Apply still reported. |
| already-applied restarts keep saying it | **The boot a mismatched pin lives in for ever.** The sentinels *are* present — a set for another version did apply — so the short-circuit's "already applied" must not stand alone. | Second run, banner still emitted from the short-circuit. |
| a pin for this very version says nothing | No nagging on the nominal case. | Matching ref, banner absent. |
| a ref that names no version is not second-guessed | A SHA or a branch declares no target, so there is no claim to contradict. Silence there is correctness. | `deadbeef` as the ref. |
| `--status` shows the installed version | The two numbers a mismatch is made of, without anyone decoding a tag name. | `--status` output. |
| `--status` shows what the ref targets | Same, from the other side. | `--status` output. |
| a second run short-circuits on the sentinels | The nominal restart: no network, no re-apply. | Two runs, second one grepped for `already applied`. |
| `--force` replays the selection anyway | A CC bump reinstalls the bundle, so the previous copy's sentinels are gone with it. | Counting calls to a stubbed `restore-ext-patches`. |
| `--dir` applies from a local checkout, with no token | The route that needs no network, no credential and no firewall opening at all. | `.env` stripped of its token. |
| `--check` (both forms) changes nothing | The flag people will reach for first must be safe to run blind. | Checksum and pin, before and after. |
| `--check` reports installed against available | The whole point of asking. | Output grepped for both refs. |
| latest prefers a published release | A release is an explicit statement that a tag is meant to be consumed. | `releases/latest` fixture. |
| latest falls back to the tag list | Not a nicety: the repository this was built for carries git tags and **no** releases, so this is the branch that actually runs. | Fixture removed, `tags` fixture served. |
| tags are ordered numerically, not lexicographically | GitHub returns refs in ref order, which puts `cc2.1.99-r1` above `cc2.1.258-r1`. | Two tags whose text and version orders disagree. |
| a successful update rewrites the pin | The pin is what makes the next boot reproducible; an update that left it stale would boot the old set. | `.env` re-read after the run. |
| the rewrite keeps the comments around it | A `.env` a human curated must not come back reordered or stripped. | A comment line checked after the rewrite. |
| `--no-write-env` leaves the pin alone | A trial run has to be a trial run. | Pin compared after the flag. |
| an explicit `--ref` pins even while the container was on auto | **The defect this session exists to fix**: whether the pin got written used to depend on the ref already in `.env` *before* the run, not on whether this invocation named one — so `--ref` while on auto silently fell into the "stays auto" branch and the choice was undone at the next restart. | A conf with no pin, `--ref v2`, pin re-read as `v2`. |
| `--no-write-env` wins over an explicit `--ref` too | A trial run stays a trial run even when the ref was named by hand. | Same fixture, `--ref v2 --no-write-env`, pin still empty. |
| a **download that fails** leaves the pin alone | The dangerous direction: a pin naming a ref that never downloaded sends the next boot looking for a cache that is not there, silently. | Tarball fixture withdrawn mid-suite. |
| `--reapply` refuses when nothing is cached | Replaying a set that was never fetched is a no-op dressed as a success. | Empty cache, exit 1. |
| `--auto` drops the pin and replays the newest cached line | The deliberate way back: `--auto` is to a pin what `--reapply` is to a trial — no network, cache only — but it reads the *current* cached line of this extension's version rather than the pin it is leaving. | A pin on an older `-r`, a newer `-r` cached; pin empty after, newer sentinel applied, older one absent. |
| `--auto` asks the network nothing | Going back to auto must be exactly as offline as replaying from the cache already is. | `curl` stub's request log empty after the run. |
| `--auto` refuses when nothing is cached | "Nothing to go back to" is a refusal, not a silent no-op. | No cache for the version, exit 1. |
| `--auto --no-write-env` leaves the pin in place | The trial-run contract holds for this route too. | Pin unchanged after the flag. |
| `--auto` combined with `--ref` or `--dir` refuses | The two routes contradict each other — one names a target, the other drops it — so combining them is a usage error, not a silent pick of one. Checked right after argument parsing, because `--dir`'s own route runs unconditionally on the flag alone and would otherwise shadow this refusal entirely. | Both combinations, exit 1 each. |
| an unreachable repository **with** a cache warns and keeps the pin | Resolving "latest" is a convenience. Offline, firewalled, token expired — none of it should be fatal to a container that already has patchers on disk. | Fixtures withdrawn, cache seeded; exit 0, pin unchanged. |
| an unreachable repository with **nothing** cached is an error | The other half: degrade to "you keep what you have", but say so plainly when there is nothing to keep. | Fixtures withdrawn, no cache; exit 1. |
| a local patcher of the same name overrides the resolved one | The image's contract everywhere else — a base, an override that wins. The project's `.py` are copied last, so a shared filename shadows the tagged one. | Two probe sets, same filename, different sentinel. |
| the override is announced by name | A local file silently shadowing a tagged one is how you spend an afternoon debugging the wrong source. | Output grepped for `overriding: <name>`. |
| an untouched local directory still short-circuits | The nominal restart must stay free: no re-apply when nothing moved. | Second run grepped for `already applied`. |
| **editing** a local patcher re-triggers the apply | The loop this directory exists for is edit-restart-look, and the sentinel cannot see an edit that keeps its marker. A stamp of the directory's names, sizes and mtimes answers what the marker cannot. | Override regenerated **marker-identical**, then touched — so the sentinel check alone would have short-circuited. |
| local patchers alone are a configured project | A project that brings only its own patchers is configured; the silent exit belongs to the published image, which has no such directory. | Empty `.env`, one local probe. |

### bring your own patcher — replace, add, restart

`toolkit` proves the resolution *logic* against a stubbed
`restore-ext-patches` and a throwaway extension. That is a different claim
from "it works in the image", and these are the two failures a consumer
actually hits. The second is not hypothetical: it is a regression this suite
now catches, and the counter-proof was run — with the previous short-circuit
the added patcher never lands, and the assertion reports
`NOT applied — got '__PROBE_BASE__'`.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| replacing a patcher: the local copy wins | "I replaced a patcher and nothing changed." The project's `.py` are merged last, so a shared filename shadows the resolved one. | Two probes, same filename, different markers, one real `docker run`. |
| the override is named in the boot output | A local file silently shadowing a tagged one sends you debugging the wrong source. | Boot output grepped for `overriding: <name>`. |
| **adding a patcher, then restarting: it is applied** | "I added a patcher and it was ignored on restart." The old short-circuit asked `all_live` of the *resolved* set only, so a container whose tagged sentinels were all live answered "already applied" and never looked. | First boot, then a `.py` dropped in, then a second boot — inside one container. |
| …and the resolved set is still applied beside it | The addition must not cost the base layer. | Both markers asserted in the bundle. |
| local patchers alone, with nothing configured, are applied | A project bringing only its own patchers is configured; the silent exit belongs to the published image, which has no such directory. | No `EXT_PATCHES_*` at all. |

## `claude-account` — switching subscriptions on one volume {#claude-account}

**17 assertions · container · [`test/claude-account.test.sh`](test/claude-account.test.sh)**

`claude-account` moves a container between Claude subscriptions that share
one credentials volume. Its root stays account `default` — what every 1.9.x
container reads and refreshes — and other accounts get a slot under
`accounts/<name>/`. The defect this command can cause is a file that exists
with the **wrong account's token in it**, so every assertion reads back the
exact accessToken, email or userID, never only a file's presence. Everything
runs on a fake HOME in a tmp dir; the real shared volume is never touched.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| path resolves inside the tmp HOME | The suite can never touch the real shared volume: every path is checked to land under the fake HOME before anything is written. | `LOCAL_DIR` / `SHARED_DIR` exported to a `mktemp -d`; `claude-account path` compared to it. |
| use to an empty slot clears creds and identity, keeps the rest | A switch to an unused account cannot leave the previous subscription's token or email in place, and does not lose projects/settings. | `use perso --yes`; local `.credentials.json` absent, `oauthAccount`/`userID` absent, `numStartups` kept, `.active-account` = `perso`, the `/login` and Reload Window hints printed. |
| a /login on the new account is filed into its slot | The first `Stop` after `/login` stores the new token where the account will find it again. | `sync-creds` after writing a local token; `accounts/perso/.credentials.json` holds exactly `tok-perso-1`. |
| a refreshed token goes to the slot, never the root | A non-default container never overwrites `default`'s login — the one every 1.9.x container reads. | Higher `expiresAt` locally, `sh sync-creds` as the Stop hook runs it; slot = `tok-perso-2`, root sha256 unchanged at every step. |
| switching back restores default's exact token and identity | A round trip lands on the right subscription, not merely on *a* file. | `use default --yes`; local accessToken, email and userID compared to default's values; `account.json` holds perso's email and userID; local creds mode 600. |
| switching again needs no new login | A filed account is reusable as-is. | `use perso --yes`; local accessToken = the refreshed perso token, email and userID = perso's. |
| `list` marks the active account and shows emails | What the user reads to choose an account is true. | Exact `list` output, including an empty `work` slot as `(not signed in)`. |
| the 60 hook keeps identities apart on a non-default account | Settings still sync both ways, but the root keeps default's identity and the local file keeps the active account's — including on a restore. | Hook run local→root, root→local and with local missing; `numStartups` crosses, `oauthAccount`/`userID` do not. |
| the 60 hook on default is today's whole-file copy | Nothing changes for the account every container used before. | `cmp` local and root after the hook. |
| v1.9.4 sync-creds still works on this layout | **The hard compatibility requirement**: a container on the old image keeps reading and refreshing `default` while `accounts/` exists beside it. | `git show v1.9.4:bin/sync-creds` run with `sh`: restores `tok-default-1`, pushes `tok-default-2` to the root, `accounts/` tree hash unchanged; the perso slot never sees it. In a git checkout a missing tag is a failure, not a skip; a tree that is not a git checkout (the image replay, a worktree seen from the Mac) prints `– 1.9.4 sync-creds on this layout (skipped: <repo> is not a git checkout)`. |
| `status --short` wording | The live terminal line says exactly which account and how long its token lasts. | Exact text for signed in, not signed in, expired, and today's time-only format (`TZ=UTC`). |
| a corrupt `.claude.json` stops the switch and the 60 hook | A switch never moves the creds while leaving the identity behind, and the boot hook never spreads a corrupt file nor fails the boot. | `{not json` locally: `use` exits 1 with `.active-account` and creds unchanged ; the hook exits 0, prints `sync skipped` and no ✓, root sha256 unchanged. |
| a tampered `.active-account` resolves to default | The account name cannot steer a path out of the volume. | `../../etc` in the file; `path` = the root. |
| refusals | No destructive or nonsensical switch goes through. | Exit codes for `use ../x`, `use Bad`, `remove default`, removing the active account (its slot intact), a missing account, `remove` without `--yes` and no tty, and no subcommand (2). |
| the running-claude guard names the sessions | The user knows which tabs to close: each live session is listed with its pid, `busy`/`idle <age>`, short id and `/resume` title; a dead or recycled pid is not a session. | Fake registry entries under `sessions/` (busy with a custom title, idle 90 min with an AI title, a dead pid, an alive pid with the wrong start time) and transcripts under `projects/`; `use` without `--yes` and no tty is refused with nothing changed, its stderr holds the two live rows and neither phantom; a bare `claude` process is listed by argv. |
| idle sessions can be killed, busy ones never | The offer only ever targets sessions that are waiting on nobody. | Under a pty (`script`), `y` to the kill offer, `n` to `Switch anyway?`: the idle fake is dead, the busy one alive, nothing switched; `--yes` switches and kills nothing. |

---

## `creds-watch` — a refreshed token reaches every container {#creds-watch}

**16 assertions · container (inotify cases: in the image) · [`test/creds-watch.test.sh`](test/creds-watch.test.sh)**

The refresh token rotates: when one container refreshes, every other container
holding the old refresh token fails its next refresh. Claude Code re-reads its
credentials file before a request and on a 401, so the cure is to put the fresh
token into every container's file as soon as it lands on the shared volume.
`creds-watch` does that, `sync-creds` decides the direction under a lock, and a
`StopFailure` hook syncs on `authentication_failed`. As in `claude-account`, the
defect to catch is a file holding **the wrong token**, so every case reads back
the exact accessToken and expiresAt on the receiving side. Fake HOMEs only.
Without `inotifywait` (a devcontainer on a pre-1.10 image) the inotify cases
print `⊘ skipped`, never ✔; the replay inside the image runs them.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| sync-creds writes through tmp + rename | Claude Code never reads half-written JSON, and the token keeps mode 600. | `sh sync-creds`; exact token and expiresAt on the local side, mode 600, no `*.tmp.*` left on either side. |
| a file emptied by a failed refresh is restored, never pushed | Claude Code 2.1.280 empties `.credentials.json` (`accessToken ""`, `expiresAt 0`) when a 401 cannot be recovered — then the StopFailure hook runs sync-creds. That run must bring the volume's token back, and must not spread the empty file to every container. | The exact emptied payload measured on 2.1.280 locally, a valid token on the volume; after `sh sync-creds` both sides hold the volume's token. |
| the lock sits at the volume root | The lock serialises **every container** on the volume — one in `/tmp` would serialise only one, one under `/workspace` none. | `.sync-creds.lock` present under `SHARED_DIR`. |
| a held lock makes sync-creds wait, then sync what the holder wrote | Two syncs never interleave, and the second decides on the state the first left. | A subshell holds the lock 1.5 s and writes a newer token; sync-creds takes ≥ 1 s and lands that token. |
| the switch race: the slot is resolved under the lock | A sync started just before `claude-account use` cannot push the new account's token over `default`'s at the root. | A lock holder switches `.active-account` and the local creds after sync-creds has started; root still `tok-d1`, slot still `tok-p1`. Moving the resolver above the lock fails this. |
| claude-account use takes the sync lock | `use` swaps `.active-account` and the local creds as one step for every sync — and never switches without the lock. | A copy of `claude-account` with no sync-creds reachable (so its step 1 cannot hide it) waits ≥ 1 s on a held lock, then switches; on a lock held past 10 s it exits 1, says it did not switch, `.active-account` and the local creds unchanged. |
| shared→local in < 2 s, direct write and tmp + mv | A token another container refreshed reaches this one before its next request, whichever way the writer wrote it. | Daemon on inotify; exact token + expiresAt in local, timed. |
| local→shared in < 2 s | This container's refresh reaches the volume for the others. | Same, the other direction. |
| its own copies do not loop | The event caused by the daemon's own copy resolves to "same". | Exactly 3 `synced` lines in the log for 3 writes. |
| one daemon per container | Starting it twice (a restart, a second boot hook) never runs two. | Second start exits 0 with `already running (pid N)`; the pidfile still names the first, which is alive; one process on that home (`/proc/*/environ`). |
| it follows claude-account use | After a switch, the new slot is watched: its refresh reaches local, and a refresh at the root (another account) does **not**. | `use perso`; log shows the re-watch; a write in `accounts/perso/` reaches local in < 2 s, a later root write leaves local on perso's token and the root on its own. |
| a slot created by the first /login gets watched | The account switched to before it had a slot still propagates once it has one. | `use work`, then a local login token: filed into `accounts/work/`; the next tick watches the new dir; its refresh reaches local in < 2 s; the root is untouched. |
| forced poll in < 10 s | Without inotify the safety net alone still propagates. | `CREDS_WATCH_POLL=1`; exact token + expiresAt in local within 10 s. |
| post-start.d/56 skips when it must | No daemon where there is nothing to propagate or the user said no. | Exact message and no pidfile for `CREDS_WATCH=0`, a missing creds volume, and a local Ollama `.env` (`DEVC_ENV_FILE`). |
| post-start.d/56 starts it once | A boot starts the daemon; a second run of the hook starts nothing. | `✓ creds-watch started (pid …)`, exit 0; then `already running (pid N)` and one process on that home. |
| post-start.d/85 registers StopFailure on authentication_failed | A turn that fails on auth pulls the freshest token at once, beside the existing Stop / SessionEnd entries; a second run changes nothing. | Hook on a tmp `settings.json` (`LOCAL_DIR`): `StopFailure` = matcher `authentication_failed` → `sh …sync-creds`, Stop and SessionEnd with an empty matcher; sha256 unchanged on the second run, which prints `already registered`. |

---

## `creds-keeper` — every login refreshed once, for everybody {#creds-keeper}

**15 assertions · container · [`test/creds-keeper.test.sh`](test/creds-keeper.test.sh)**

`creds-watch` carries a refreshed token around; nothing refreshed a slot no
container was on, and two refreshes of one login from two copies sign one of
them out. `keeper/creds-keeper` is the one place that refreshes: every slot,
90 minutes before its token ends, under `sync-creds`' lock, by having Claude
Code itself refresh a private copy (`claude auth status`), then renaming the
new pair over the slot. Here `claude` is a stub that behaves as 2.1.322 was
measured to: it refreshes only a pair in its last 5 minutes, rotates (a spent
refresh token is refused), blanks its copy on a refusal and leaves it alone
when the endpoint is down. Fake volumes only, every token named `fake-*`, the
payload read back on the receiving side.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| a due slot is refreshed once, every slot of the volume | The root and every `accounts/<name>/` are kept, not only the one a container is on; a slot with time left is not touched. | Three slots (30 min left, expired, 6 h left): 2 refreshes upstream, minted access **and** refresh token on both, 8 h of life, the third byte-identical. |
| the write is whole | A reader never sees half a pair, the other keys of the file survive, the secret keeps its mode. | `mcpOAuth` kept, mode 600, no `.keeper-work` left, the old refresh token in the stub's spent list. |
| keeper.json and keeper-alive.json never hold a token | What other programs read to know a slot's state is safe to read. | `state`, `lastRefresh.by`; `grep -c fake-` over the log and every JSON it wrote is 0. |
| a second pass refreshes nothing | A fresh slot costs no request. | 0 new refreshes; `status` prints one line per slot and no token. |
| two keepers at once: exactly one refresh | Every container runs its own keeper; the lock and the re-read under it make the first act and the second find a fresh slot. | Two `--once` in parallel on a slowed stub: 1 refresh, 0 refusals, both exit 0. |
| refused, then a newer pair appears: recovered | A refusal means somebody else refreshed first; their pair is taken, the slot is never blanked. | A spent refresh token; a newer pair lands in this machine's folder during the wait: the slot holds it, state `fresh`, log says recovered. |
| a newer local pair is taken before any refresh; never into another slot | The newest pair wins, as `sync-creds` decides, and only for the slot this machine is on. | 0 refreshes; a container on `default` leaves `accounts/perso` alone. |
| refused everywhere: needs-login, file untouched | A dead login is said once and left exactly as it was. | Slot checksum identical, `state needs-login`, exit 1, one notification naming the slot, `⚠ … refresh request refused` in the log. |
| a dead token is not tried again; a login clears it | No retry loop on a token that can only be refused. | Second pass: no new refusal, no second notification; a new pair in the slot: `fresh`, exit 0. |
| the endpoint does not answer: nothing lost | A network failure is not a refusal. | Slot untouched, `state due`, the error kept, exit 0; the next pass refreshes. |
| an interrupted refresh is taken back | A keeper killed between Claude Code's refresh and the rename leaves the only live pair in its work folder. | A newer pair planted in `.keeper-work/`: the slot holds it, nothing asked upstream. |
| --dry-run writes nothing | The keeper can be pointed at a real volume to read it. | Tree checksums identical, no `keeper*.json`, « would refresh » per due slot. |
| the lock is sync-creds' | A sync, a switch and a refresh never interleave. | A held `.sync-creds.lock`: skipped and said. `claude-account use` during a slowed refresh waits, then the container holds the refreshed pair whole. |
| the daemon: one per machine; post-start.d/57 | A boot starts it once, and not where there is nothing to keep. | `start` twice: one process, `already running`; the hook's skips (unset or `CREDS_KEEPER=0` = off, it is opt-in; no volume; local Ollama) and its start with `CREDS_KEEPER=1` in `.env`. |
| claude-account keeper | The image's account tool shows the keeper's view, and says when there is none. | The status lines for the fake volume; without the program on the PATH: `creds-keeper is not installed`, exit 1. |

---

## `vscode-logs-mirror` — the server's logs survive a Rebuild {#vscode-logs-mirror}

**17 assertions · container · [`test/vscode-logs-mirror.test.sh`](test/vscode-logs-mirror.test.sh)**

`~/.vscode-server/data/logs/<session>/` lives in the container's own filesystem,
so a Rebuild takes it away — and the session that crashed is exactly the one
lost. With `VSCODE_LOGS_MIRROR=1` in `.devcontainer/.env`, `bin/vscode-logs-mirror`
rsyncs it every 30 s into `.devcontainer/tmp/vscode-logs/container/` on the
workspace mount, and keeps the 5 newest sessions there ; the host's notify
daemon mirrors the Mac's VS Code logs beside it under `vscode-logs/host/`. The
defect this daemon can cause is a stale or missing copy, so every case reads
the destination bytes back. Fake `SRC` / `DST` under a tmp dir ; the real
`~/.vscode-server` is never read.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| `--once` copies every session, bytes identical | A pass is a faithful mirror, sockets excluded. | Two fake sessions with `remoteagent.log` and `exthost1/remoteexthost.log`, exact content read back on the destination ; a `.sock` is absent. |
| an unchanged tree is a silent pass | The log does not grow by one line per tick for nothing. | Second `--once` prints nothing. |
| a grown log is recopied | The copy follows the file VS Code keeps appending to. | Append past the 1 s modify-window ; destination holds both lines. |
| KEEP prunes the destination only | The mount stays bounded, the source is never touched. | Four sessions, `VSCODE_LOGS_KEEP=2` : two left in `DST`, four still in `SRC`, the pass says `pruned 2 session(s)`. |
| one daemon per container | Starting it twice (a restart, a second boot hook) never runs two. | The loop claims the pidfile ; a second start exits 0 with `already running (pid N)`. |
| a session created while it runs lands within a tick | The loop, not only the first pass, does the work. | `VSCODE_LOGS_TICK=1`, a session written after start is on the destination 2.5 s later. |
| post-start.d/58 skips without the key | Off by default, and a commented key is off. | Empty `.env` and `#VSCODE_LOGS_MIRROR=1` (`DEVC_ENV_FILE`) : exact skip message, no daemon. |
| post-start.d/58 starts it once | A boot starts the daemon ; a second run of the hook starts nothing. | `✓ vscode-logs-mirror started (pid …)`, the pid is alive and logged `mirroring` ; then `already running (pid N)` and one process on that pidfile. |

---

## `session-signals` — the two hooks that watch the clock {#session-signals}

**6 assertions · container · [`test/session-signals.test.sh`](test/session-signals.test.sh)**

Two baked skills carry a hook that fires on every session and decides whether
to say anything: `prepare-plan`'s `rollout-debt.js` (a plan with open rows and
nothing touched for N days) and `session-gap`'s `hook.js` (more than N hours
since the last transcript event, so the prompt cache is cold and a rewrite
costs about twice). Both are *proposals* — they inject a `<system-reminder>`
and never act — which is exactly why a silent regression in one is invisible:
nothing fails, the advice simply stops arriving.

This suite lived in a project tree and tested that project's copy of the
skills, which meant it tested whatever that one tree happened to carry. It
tests `assets/opt/skills/` now — the bytes the Dockerfile copies.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| both hooks parse, and both `hooks.json` are valid JSON | A hook that throws is a hook that silently stops proposing. | `node --check`, `jq -e .`. |
| the `UserPromptSubmit` matcher is empty, and `rollout-debt` is not wired in prepare-plan's `hooks.json` | session-gap fires on every prompt; a matcher typo disables it without any error. rollout-debt cost ≈ 900 tokens at every session start and sync-skills puts a removed entry back at each boot, so the image ships it unwired (run by hand). | `jq` on each manifest. |
| every command in `hooks.json` names a script the skill actually ships | `sync-skills.sh` dedups by exact command string and never removes an entry, so a renamed script leaves a dead command running on every session start. The command names the *runtime* path (`/workspace/.devcontainer/skills/…`), which exists only in a container that has a project — checked literally the assertion passes or fails on where the suite runs, and inside a devcontainer it passes **by accident**, a false green on precisely the drift it exists to catch. So it maps the command to the shipping directory and checks there. | `jq` the commands, map `*/skills/<name>/*` to its `assets/opt/skills/<name>/`, then existence. |
| a gap is measured back past the current submission burst | The incoming prompt is already in the transcript ~35 ms before the hook runs, measured — so a naive "time since the last event" reads zero on every live prompt and the signal never fires at all. | Fixtures carrying a three-event burst at `now`, plus one old event. |
| a fresh session, a missing transcript and no stdin are all silent, exiting 0 | A hook that errors or chatters on a normal session gets disabled by the human, and then none of this matters. | Empty, absent and stdin-less invocations. |
| `0` is honoured as an override, not swallowed by a fallback | `Number(x) || fallback` silently replaces a deliberate `0` with the default, and a fallback-to-7 bug is indistinguishable from silence unless `0` is genuinely honoured. | A 2-day-old plan: silent at the default 7, fires at 0. |

---

## `devc-sweep` — reclaiming the container's own disk {#devc-sweep}

**58 assertions · container · [`test/devc-sweep.test.sh`](test/devc-sweep.test.sh)**

`devc-sweep` removes abandoned `mkdtemp` dirs from `/tmp`, removes the scratch
dirs of Claude sessions that have ended, and archives (never deletes) old
transcripts. Everything runs against a scratch tree through `TMP_ROOT`,
`CLAUDE_TMP` and `LOCAL_DIR` — never the real `/tmp` or `~/.claude`. Every
"kept" case is asserted by the path still existing, not by the report: the
defect this command can cause is deleting something in use.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| the report touches nothing | Running it bare is always safe — the user reads before anything moves. | Candidates of all three kinds still on disk after a bare run; the live session absent from the report. |
| an idle `mkdtemp` dir goes, everything else stays | A recent file at any depth, a name without mkdtemp's shape (`node-compile-cache`, `vscode-git-…`), a *file* with a mkdtemp name, a dir a process sits in, and the `CLAUDE_TMP` root are all kept. | One fixture per rule, aged with `touch -d`; a `sleep` with its cwd inside. |
| a live session's scratch dir and transcript are kept | A session counts as live from the CLI's registry, only if its pid is alive with the recorded start time — the same rule as `claude-account`. | A registry entry for a running `sleep`, its start time read from `/proc/<pid>/stat`. |
| archive → restore round-trips byte for byte | Archiving is reversible: the transcript and its side dir come back exactly, and back in `/resume`. | `list-archived` names it, `restore <prefix>` puts both back, the archive is consumed. |
| archived conversations can be found, read and brought back | `archived` lists the project's archives with their title (custom title first), `--match` filters, another project is never listed or restored; `show` reads one without restoring it, thinking hidden, tool runs folded; a pre-index archive still gets its title, then is indexed; `restore` takes several ids, `--all --yes` a whole project, skipping an id already in `/resume`; `--all` with neither `--yes` nor a terminal restores nothing. | Fixture transcripts with custom/AI titles, thinking and tool blocks; `setsid` so the refusal holds even when the suite runs in a terminal. The fzf picker was driven by hand in a pseudo-terminal. |
| a failed archive keeps the originals; `restore` never overwrites | The originals are removed only after the archive is written and read back in full. | An unwritable archive dir → non-zero exit, transcript and side dir in place; a transcript re-created under the same id → restore refused, content untouched. |

---

## `session-hibernate` — idle sessions sleep, working ones never do {#session-hibernate}

**32 assertions · container · [`test/session-hibernate.test.sh`](test/session-hibernate.test.sh)**

`session-hibernate` is the opt-in `claudeCode.claudeProcessWrapper`: it stops
the CLI of an idle session, keeps the pipe to the extension open, and relaunches
the CLI with `--resume` on the next line. The real CLI is replaced by a fake one
(python) that answers control requests, runs one turn per user message and logs
its argv and pid; the driver plays the extension. Every "kept" case is asserted
on the fake CLI's pid still being alive, not on the wrapper's log: the defect
this tool can cause is killing a session mid-work.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| a non-session call is exec'd | `auth status`, `edit-*`, MCP and plugin calls reach the CLI untouched. | Same pid as the wrapper, argv unchanged. |
| sleep after the delay, wake on the next line | A tab nobody types in costs a few MB; the first message still gets its answer. | Fresh and used sessions with idle delays of ~1-2 s; the CLI's pid gone, the wrapper alive, a second CLI started. |
| the wake is invisible to the extension | `initialize` is answered once; the replay's answer is swallowed; the relaunch carries `--resume=<id>` once and the original args — and no `--resume` for a session whose CLI named an id (hook messages at launch) but never started a turn, since it has no transcript. | Count of `control_response` for the first request id; argv of the second CLI. |
| never while working | No sleep during a turn, with a permission prompt pending, with a request to the CLI unanswered, with a background task listed, or for a session in `HIBERNATE_KEEP`. | One fixture each, the CLI's pid alive after several idle delays; the background case also sleeps once the task list empties. |
| messages in the tab | Sleep and wake notices at level `notice`, a low-memory warning at `warning`, never `info` (the webview hides it), none in an empty conversation. | `system/informational` lines read from the wrapper's stdout. |
| low memory sleeps at once | Under `HIBERNATE_MEM_LOW_MB` an idle session sleeps without waiting for its delay. | A threshold above any real `MemAvailable`. |
| observe mode stops nothing | `HIBERNATE_OBSERVE=1` logs `would_sleep` once and keeps the CLI. | Its log file read back. |
| the CLI's own exit is passed on | A CLI that dies on its own ends the wrapper with its code, so the tab shows the same error. | The fake exits 3. |

Mutation-checked: dropping the background-task, pending-request, swallow or
`--resume` rule each turns one assertion red.

---

## `ll-router` — Claude and Ollama models behind one base URL {#ll-router}

**99 assertions · container · [`test/ll-router.test.sh`](test/ll-router.test.sh)**

`bin/ll-router` sits behind the CLI's `ANTHROPIC_BASE_URL` and routes each
request by its `model` : `claude-*` to Anthropic untouched, anything else to
Ollama with the auth headers removed. The defect it can cause is the
subscription token leaving for Ollama, or a cloud session pointed at a port
nobody answers — so every routing case reads what the mock on the far side
**received** (headers and body logged verbatim), and every pointing case reads
`settings.json` back. Mocks : Ollama (native `/api/*` + `/v1/messages`),
Anthropic in plain HTTP, and Anthropic in TLS with a throwaway CA behind a
CONNECT proxy (strict mode's shape). `CLAUDE_CONFIG_DIR` is a tmp dir ; the
real `~/.claude` is never read.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| a claude-* model is answered by Anthropic (+7) | The subscription path is unchanged : same body bytes, same `Authorization`, `x-api-key`, `anthropic-beta` ; only `Host` is the upstream's. | sha256 of the body on the mock vs the file sent ; headers read on the mock. |
| a non-Claude model is answered by Ollama (+6) | **The subscription token never reaches Ollama.** | `authorization` and `x-api-key` absent on the Ollama mock, and neither the token nor `sk-ant` anywhere in its log. |
| count_tokens follows the model (+2) | The side request goes where the turn goes, token rule included. | `/v1/messages/count_tokens` on each mock. |
| any other path goes to Anthropic (+2) | Paths the router does not know are a transparent proxy, query string and token intact ; a body with no model too. | `GET /v1/models?limit=5`, `{"messages":[]}`. |
| chunked body, duplicate mixed-case auth headers (+1) | Header casing and request framing open no side door for the token. | `AUTHORIZATION`, `authorization`, `X-Api-Key`, `x-api-key` with `Transfer-Encoding: chunked` : body intact on Ollama, no token. |
| malformed chunked framing gets a 400 | A broken request is answered, not dropped with a traceback. | Raw socket, chunk size `zz`. |
| unsigned thinking removed towards Anthropic (+1) | Back from a local turn, the first cloud call is not a 400 « Invalid signature » plus a retry. Signed `thinking` and `redacted_thinking` are kept. | Three assistant turns : signed + redacted, no signature, empty signature ; block types read on the mock. |
| redacted_thinking removed towards Ollama (+0) | Opaque Anthropic blocks do not reach a model that cannot read them ; readable thinking stays. | Same history, local model. |
| a thinking-only turn is left whole | Stripping never produces an empty turn (a sure 400). | Body on the mock = body sent. |
| SSE streams through, both sides (+3) | **No buffering** : the first event reaches the client before the upstream sends its last. | Mock gaps of 1 s between three events ; first event < 0.8 s, total ≥ 1.9 s. |
| status lists models, loaded, context, budget (+10) | The picker reads one JSON with everything : installed (`/api/tags`), loaded (`/api/ps`), context (`/api/show`), budget 480 GiB, footprint = disk size, unload plans, empty `queue` and `inflight`. | Fixture : 400 / 100 / 5 GiB models, the 400 loaded. |
| Ollama reads are cached (+1) | Polling the status does not hammer Ollama. | `/api/tags` count unchanged after two polls inside the TTL ; `/api/show` once per digest. |
| loading = in flight, no first byte (+5) | « Loading » exists although `/api/ps` hides a loading model ; it clears once answered. | Mock holds the first byte 2 s ; status read during and after. |
| streaming is not loading | A model already answering is not shown as loading. | `first_byte: true`, `loading: false` mid-stream. |
| LL_MAX_MEMORY_GB and LL_MODEL_GB (+5) | Budget and per-model footprint are settable ; an untagged name means `:latest` ; a model over the budget is `fits: false` ; a loaded one stays plain loaded. | Status under different env. |
| eviction order | Only as many models as needed are evicted, soonest expiry first. | Two loaded, one needs room for one. |
| Ollama down (+5) | **A clear state, not an exception** : status 200 `reachable: false` with the reason ; a local turn gets a 502 Anthropic-shaped error naming Ollama ; nothing stays in flight. | Router pointed at a closed port. |
| strict mode : proxy + CA (+4) | The Anthropic upstream goes through `HTTPS_PROXY` as a CONNECT to the real host and trusts `SSL_CERT_FILE` ; Ollama does not go through the proxy ; without the CA the call fails (verification is on). | TLS mock with a throwaway CA, CONNECT proxy logging its request line. |
| supervise points settings.json (+3) | Once the router answers, `env.ANTHROPIC_BASE_URL` points at it, the user's keys kept ; one supervisor per container. | tmp `CLAUDE_CONFIG_DIR`, pidfile flock. |
| a killed router is restarted ; a dropped pointing is re-asserted (+1) | A crash or another writer of settings.json does not leave sessions unrouted. | `kill -9` the child, `/ll/ping` answers a new pid ; key deleted, back within the re-assert period. |
| a stopped supervisor un-points (+2) | Stopping it leaves settings.json as the user had it. | `env` back to `{"FOO":"1"}`, port closed. |
| a foreign ANTHROPIC_BASE_URL is never touched (+1) | Someone else's base URL is neither overwritten nor removed. | `http://ollama.internal:11434` in settings, before and after. |
| port taken : gives up loudly (+2) | **Never a cloud session pointed at a dead port without a signal** : five crashes, no pointing at the squatter, a `notify` line. | A listener on the port ; `crash 5/5` in the log, a queue line in `NOTIFY_QUEUE_DIR`. |
| give-up with settings.json unreadable (+1) | The notice never claims sessions are back on Anthropic when the pointing could not be removed ; the user's file is not rewritten. | Invalid JSON in settings.json, port squatted : `could NOT be un-pointed` in the notify line, file bytes unchanged. |
| a symlinked settings.json stays a link | Un-pointing writes through the link instead of replacing it. | `unpoint` on a symlink : still `-L`, target's `env` gone. |
| post-start.d/87 disabled (+2) | Off by default : settings.json byte-identical, no supervisor. | `.env` with the key commented. |
| post-start.d/87 enabled (+3) | `LL_ROUTER=1` starts it with `.env`'s values, points settings, and a second run starts nothing. | `LL_MAX_MEMORY_GB="500"` (quoted) read back from the status. |
| post-start.d/87 disabled again (+2) | Turning it off stops the router and restores settings.json's bytes ; a leftover pointing with no supervisor is removed. | sha256 of settings.json. |
| local Ollama mode in .env (+1) | The router and the whole-container mode never stack. | `ANTHROPIC_BASE_URL=` in `.env` : not started. |

The `(+n)` after a row counts the further printed assertions it covers.

---

## `worktree-guard` — one place for worktrees {#worktree-guard}

**5 assertions · container · [`test/worktree-guard.test.sh`](test/worktree-guard.test.sh)**

The `worktree-guard` skill ships only a `PreToolUse` hook on `Bash`: it refuses
a `git worktree add` whose target is not under `<main repo>/.claude/worktrees/`,
the directory Claude Code itself uses for `claude --worktree`, `EnterWorktree`
and `isolation: "worktree"` agents. The hook is fed fabricated payloads against
a throwaway repository — never through `settings.json`, for the same reason as
`session-signals`.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| `hook.js` parses, and `hooks.json` holds one `PreToolUse` entry on `Bash` naming the shipped script | A hook that throws or a matcher typo disables the guard with no error. | `node --check`, the manifest read back. |
| the default path is allowed however it is spelled | Relative, absolute, from a subdirectory, through `git -C`, after `cd`, behind options or `--`: a guard that refuses the right path gets disabled by the human. | One case per spelling. |
| any other target is refused, and the reason names `<root>/.claude/worktrees/<name>` | The deny is what the session acts on; a refusal that does not say where to go instead produces a retry, not a fix. `..` escapes, a `-b` value, a chained command and an env prefix are all seen through. | `permissionDecision: "deny"` plus the allowed path in the reason. |
| a target that cannot be resolved statically is refused | `$VAR`, `$(…)` and backticks would otherwise be an open door; the remedy — spell the path — is one edit. | Variable and command-substitution targets. |
| everything that is not a `git worktree add` in a repository passes untouched | The hook runs before every Bash call: `list`, `remove`, an `echo` of the words, a non-repository and a non-Bash tool are all silent, exit 0. | Allow cases, empty stdout. |

---

## `claude-general` — the general level and the auto-memory volume {#claude-general}

**13 assertions · container · [`test/claude-general.test.sh`](test/claude-general.test.sh)**

`bin/claude-general` plugs a volume shared by every devcontainer of a host
(`/opt/claude-general`) into Claude Code's user level; `bin/claude-memory`
points each repository's `autoMemoryDirectory` into `/opt/claude-memory`.
Everything runs on throwaway trees (a fake volume, `~/.claude`, workspace);
`CLAUDE_GENERAL_MOUNTED` / `CLAUDE_MEMORY_MOUNTED` stand for the mount.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| rw : seed, link, commit | A new volume gets the image skeleton and the project's stage; `~/.claude/CLAUDE.md` imports both files, `rules/general` and each skill are links, the volume is a repository, the volume is in `additionalDirectories`. | A boot on an empty volume, every piece read back. |
| a volume Docker pre-filled with the skeleton : the staged content wins | Docker copies the skeleton (CLAUDE.md included) into a volume it creates, so « seeded » cannot be read from CLAUDE.md: without a repository the stage goes in first and wins, the skeleton fills the rest, and once the repository exists the stage is never copied again. | The skeleton copied in by hand, then two boots. |
| idempotent, and never over the user's own | One block however many boots; the user's own lines and a personal skill of the same name survive, and the shadowing is said; an edit becomes a commit; a skill gone from the volume loses its link. | A second and third boot. |
| off : an alias of classic, unplugged on a Reopen | `off` reads as classic (one quiet line); the block, the rules link and the right to write go; personal files stay; no warning. | `CLAUDE_GENERAL=off`, boot. |
| ro : linked, never written | ro links; the user's settings are untouched; nothing is committed; a mount that disagrees with the switch is named with its repair. | A read-only volume, then each mismatch. |
| missing pieces warn, the boot goes on | No volume (the repair names `claude-general mode`), an empty read-only one, an unknown value (read as classic, plugs nothing): exit 0 and one line saying what to do; nothing written in the image directory. | `CLAUDE_GENERAL_MOUNTED=0`, `chmod a-w`, `maybe`. |
| scope guard : a writing project syncs its names | `--sync-names` runs before the commit in rw only; a failing guard is a warning; no guard, no word. | A fake guard writing a file in the volume. |
| mirror and restore | Each commit reaches the mirror's working tree; a restore into a fresh skeleton archives what was there first, then fast-forwards later. | Two volumes and one mirror. |
| mode : the switch by command | `mode` shows the switch, what it means and the real mount; `mode classic|ro|rw` writes the switch in place plus the mount variables (`CLAUDE_GENERAL_MOUNT=volume` for ro / rw, `CLAUDE_GENERAL_READ_ONLY=false` for rw, none in classic), `off` writes classic, a draft's `CLAUDE_GENERAL_MODE` and off stand-in are withdrawn, an unknown value is refused, the mount follows only at the next Rebuild Container, and a literal mode in the compose file is named (`:ro`, `read_only: true`). | A `.env` with comments and duplicates, compose files in both forms. |
| classic : the default, as before | Unset (and `classic`) prints one quiet line; `~/.claude`, the workspace, both volumes and `.env` are byte-identical after a boot of both commands — a project coming from 1.17 gets nothing new. | Snapshots (paths, modes, link targets, md5) before and after. |
| classic after ro / rw : what was plugged is taken back | Back to classic, the import block, the links and the grant go (the user's own kept), each `autoMemoryDirectory` of ours is removed (a file left empty is deleted, other keys kept, a foreign value never touched), the memories stay in the volume. | An rw boot then a classic one, a foreign value. |
| classic : the two opt-in skills merge no hook (bin/sync-skills) | In classic `settings.json` comes out byte-identical to an image without `claude-general` and `scope-guard`; ro merges their three hooks; back in classic they are pruned. | `bin/sync-skills` on the real skills and on a copy without the two, commands' skills dir normalised. |
| claude-memory, and the launchers | With `CLAUDE_GENERAL=rw`, the root and every repository with memories get `autoMemoryDirectory` (other keys kept), memories are copied and the original kept, a second boot never copies over, a tracked settings file is refused; 77 and 78 are `@required false` and exit 0 without the command. | Slugged `~/.claude/projects/*/memory`, `git status`. |

---

## `scope-guard` — no project in the general level {#scope-guard}

**9 assertions · container · [`test/scope-guard.test.sh`](test/scope-guard.test.sh)**

The `scope-guard` skill ships two hooks: `scope-guard.mjs` on `PreToolUse`
(Write, Edit, MultiEdit, NotebookEdit, Bash) and `memory-sort.mjs --due` on
`SessionStart`. The hook is spawned as Claude Code does, a payload on stdin,
on a fixture volume and workspace under the tmp dir
([`test/scope-guard/hook.test.mjs`](test/scope-guard/hook.test.mjs)); the sort runs on a fixture memory
([`test/scope-guard/sort.test.mjs`](test/scope-guard/sort.test.mjs)).

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| a labelled, clean write passes; a write without `scope: general` is refused | Every file of the volume says it is meant to be general; the label costs no token (front-matter, or an HTML comment). | Write payloads per file kind. |
| a project name, a workspace path or data is refused, an allowed word passes | Folders of the workspace and the hashed names file (cores, accounts) are names; `/workspace`, `apps/<real>`, e-mails, tokens, IPs, private hosts and macOS homes are refused with the line; placeholders and the allow list pass. | One payload per kind. |
| an Edit is checked on the whole file after it, through symlinks | Removing the label, or a second edit of a MultiEdit adding a path, is seen; a write through `~/.claude/skills/<link>` is checked; a write outside the volume is not. | Edit / MultiEdit / Write payloads. |
| a read-only or absent volume denies with « propose it in text » | Nothing is retried in a ro core; the text reaches the user instead. | A `chmod 555` volume; its two cases print `– … (skipped: …)` when the tmp dir ignores the mode for its owner (a bind mount as `TMPDIR`). |
| an empty file passes; the refusal names the project memory from `autoMemoryDirectory` | A `.gitkeep` (Write or `--check-dir`) carries nothing to refuse; the hint points where Claude Code really writes the project memory, the transcript's `memory/` when no setting names one. | A repo `.claude/settings.local.json` in the fixture workspace, `--check-dir` on the volume. |
| Bash : reads pass, a heredoc is checked, other writes are denied | `cat`, `ls`, `git log` pass, with `2>&1`, `2>/dev/null` or `>>` to a file elsewhere; `cat > f <<EOF` is checked like a Write; `cp`, `sed -i`, `sort -o`, `>` or `2>` into the volume are refused with « use Write / Edit »; unrelated commands pass. | Bash payloads. |
| `--sync-names` stores sha256 only, and a core without apps knows them | The volume holds no name in clear; a core with no `apps/` refuses a name another core synced. | The names file read back, a second workspace. |
| the sort proposes each kind once and touches nothing | merge, covered, strip, move, stale, index, link; one card, `default: wait`, one rec, a table; the memory byte-identical after. | `--print` on the fixture. |
| `--due` writes once a month, where `MEMORY_SORT_DIR` says, silent elsewhere | The first run writes the card and one line of context; a second within 30 days, or a core without the plans folder, says nothing; the env var moves the card and its URL. | Four `--due` runs. |

---

## `suite-map` — the selection behind `--changed` {#suite-map}

**27 assertions · container · [`test/suite-map.test.sh`](test/suite-map.test.sh)**

[`test/select-suites.sh`](test/select-suites.sh) reads
[`test/suites.map`](test/suites.map) and turns a list of files into the suites
`run-all.sh --changed` runs. It is driven with `--files`, then with
`--changed` on a throwaway git copy of the tree, copied from the filesystem
(the tree under test may have no usable `.git`). Its own suite line is
`declared-only`: the paths this file names are fixtures, not what it tests.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| bin/claude-general -> claude-general + manifest (+ image, host) | A change to one binary runs its own suite and the tree check, not the 1000 other assertions. | The selection compared as a string, in map order. |
| the reason line names the file and its suites | Why a suite runs is readable in the log. | The stderr line, exact. |
| bin/notify -> notify-cli + manifest (+ image) | Same, for a binary whose suite names it once. | Selection. |
| a suite's own file -> that suite | Editing a suite reruns it. | `test/worktree-guard.test.sh` → `worktree-guard`. |
| a firewall sub-suite -> firewall (derived from run-firewall-suites.sh) | A path named by the entry script is covered with no row in the map. | `assets/etc-firewall/tests/parse-ports.sh` selects `firewall` through `run-firewall-suites.sh`. |
| *(×4)* `<file>` -> all `<n>` suites | What every suite depends on runs everything — even a helper added tomorrow under `test/lib/`. | `test/lib/portgate-common.sh`, `test/lib/a-new-helper.sh`, `Dockerfile`, `test/run-all.sh` against the full `--list`. |
| an unmapped file selects nothing | A file outside the map does not trigger a random suite. | Empty stdout. |
| an unmapped file is named: « no suite covers \<file\> » | **Never silent**: an uncovered change is seen. | The stderr line, exact. |
| a declared doc selects nothing | Documentation changes run nothing. | `TESTING.md`, empty stdout. |
| …and says it was declared, not forgotten | « Nothing to run » and « nobody thought of it » read differently. | The stderr line, exact. |
| a row naming an unknown suite stops the selection (exit 2) | A typo in the map cannot select nothing quietly. | A scratch map through `SUITES_MAP`. |
| --changed HEAD~1 = the commit + the edit (notify-cli, claude-general, manifest, image) | « Changed since » counts commits and the working tree alike. | One commit touching `bin/notify`, one unstaged edit of `bin/claude-general`. |
| an untracked file counts as changed | A new file is part of the change. | `untracked-note.txt` is reported. |
| an unknown base is refused (exit 2) | A mistyped base does not run nothing and call it green. | `--changed no-such-ref`. |
| --last-release with no tag exits 1 and says so | The release gate falls back to every suite instead of diffing against nothing. | The throwaway copy has no tag. |
| --last-release = the newest v* tag behind HEAD | The gate's default base is the previous release. | `v0.0.1` on the base commit. |
| --last-release on the tagged release commit skips its own tag (v\<package.json version\>) | A gate replayed on the tagged commit does not diff against itself and run nothing. | A commit tagged `v<version>` of `package.json` ; the answer stays `v0.0.1`. |
| package.json, version line only -> image | A release's version bump runs the label check, not every suite. | `"version"` rewritten, `--changed` against the commit before. |
| …and says it is a version bump | Why only `image` runs is readable in the log. | The stderr line, exact. |
| package.json, another line too -> all `<n>` suites | Any other change to the manifest still runs everything. | `"private"` flipped as well. |
| every test/*.test.sh is the entry of a suite in suites.map | **A new suite cannot be forgotten by the map.** | Each file looked up in `--list`. |
| run-all.sh runs exactly the suites of suites.map | The map and the runner name the same suites, both ways. | The `run "<id>"` lines of `run-all.sh` (minus `container-half`) against `--list`. |
| run-all.sh --suites refuses an unknown suite before running anything | A typo in `--suites` fails at once. | Exit 2, the name quoted. |
| run-all.sh refuses an unknown option (exit 64) | A misspelt flag never falls back to a full run. | `--bogus`. |

---

## `notify-cli` — `notify send` writes the contract's line {#notify-cli}

**19 assertions · container · [`test/notify-cli.test.sh`](test/notify-cli.test.sh)**

`bin/notify` is the container's manual entry into the notify queue: `notify
send <message>` appends one `send` line (the Notify extension's
`schemas/queue.v1.schema.json`) to `/workspace/.devcontainer/tmp/notify/<sid>.jsonl`,
and the extension shows it on the machine holding the window. The real binary
runs against a `mktemp -d` queue through `--queue-dir` and `NOTIFY_QUEUE_DIR`,
never the live one.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| the line is exact, keys in contract order | The extension and `devc notify send` build the same line; a lost field or a reordered one shows here, not as a missing banner. | The written JSON compared as a string, `ts` checked as ISO-8601 then normalised. |
| it appends, the default sid is a fresh UUID, `NOTIFY_QUEUE_DIR` is honoured | Two sends never truncate or replace each other, and tests can stay off the live queue. | Line count, file name pattern, a send with only the environment variable. |
| message capped at 200 code points, title at 64, `…` when cut | The hook's excerpt cap; the schema rejects longer, so an uncapped line would be skipped. | 250 emoji and a 70-char title, counted in code points. |
| `--` ends the options | A message starting with `-` can still be sent. | One case. |
| refusals exit 2 and name the reason, write nothing ; an unwritable queue exits 1 | A path in `--sid` cannot escape the queue directory, a dotfile sid cannot clash with `.daemon.pid` or `.consumer.json`. | Seven usage cases, the scratch dir checked absent, a file in place of the directory. |
| `--help` exits 0 with the usage | The tool explains itself. | First line of stdout. |

---

## `agent-browser` — a browser of the agent's own {#agent-browser}

**125 assertions · container · [`test/agent-browser.test.sh`](test/agent-browser.test.sh)**

`bin/agent-browser` talks to a browser supervisor through files on the bind
mount — the host's (a Chromium on the real GPU behind an origin-filtering
proxy) or the sidecar's (headless Mesa). Both supervisors are run for real —
the host's is `host-supervisor.mjs`, the one node supervisor launchd and the
Windows Task Scheduler both run, its proxy in its own process —
against a scratch channel, with a fake Chromium that records its arguments and
the real proxy listening on a high port ; then the proxy's own `node --test`
(the policy as pure functions, the live half skipped without a browser).
`host-agent.sh`'s macOS lifecycle (install / start / stop / list / run --temp /
install-chromium) runs against a fake Mac : `uname`, `launchctl`, `plutil`,
`defaults`, `curl`, `unzip`, `xattr` stubbed on `PATH`, `AGENT_BROWSER_HOST_TEST=1`
past the container guard, and a fake Chromium whose PNG carries the hash of the
SVG it was given. The suite unsets the container's own `AGENT_BROWSER_*` and
`DC_PROJECT` first, so a project's `.env` never leaks into the fixtures.

What a site sees headless against windowed is
[`test/host/headless-parity.mjs`](test/host/headless-parity.mjs), run in the
container against the real host browser : the same probe (user-agent,
`userAgentData`, webdriver, plugins, screen, WebGL, permissions, a worker's
view) headless, then in a short `handoff`, the two reports diffed.

What a container cannot run — the real launchd, a real Chromium behind the
proxy — is [`test/host/mac-check.sh`](test/host/mac-check.sh), run by a human
on the Mac (instructions in its header) : install / drive / list / stop /
start / uninstall on instances y and x, the container played by
[`test/host/play-container.mjs`](test/host/play-container.mjs), its log
anonymized into `.devcontainer/tmp/agent-browser-checks/`. `--self-test` runs
it against a fake Mac (a launchd that starts the plist's program, a Chromium
that answers `/json/version` and `/json/list`) ; its assertions are not
counted here.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| env exits 3 with the two human instructions when nothing answers | No heartbeat on either side is a human's job, not a retry loop : the message names both recipes (host kit, sidecar profile) and the discipline. | `route` → `none`, `none_hint`, exit 3. |
| a Windows host : exit 3 names the PowerShell recipe (cmd /c for the tar, host-agent.ps1) | On a Windows host (`host-os` = `wsl` or `gitbash`) the human runs PowerShell, where a pipe re-encodes the kit's tar : the message gives the `cmd /c` extraction and `host-agent.ps1 install` / `start`, not the Mac's bash lines. | `none_hint` reads `AGENT_BROWSER_HOST_OS_FILE` (the `host-os` marker by default). |
| status says route none and exits 3 | A status that exits 0 while nothing answers would let a script carry on blind. | `cmd_status` returns 3 on `none`. |
| status distinguishes 'in ports.txt but not baked' | The firewall line edited but not rebuilt is the most common dead end ; the message says Rebuild Container, not « add it ». | `allows_port` on the baked and source files, the baked one decides. |
| status reads the baked ports.txt (comments, inline comments) | The allowlist's own syntax (`#`, inline comments, spaces) must not hide an entry. | `sed 's/#.*//; s/[[:space:]]//g'` then an exact match on `host:<port>`. |
| up refuses a URL outside the origins before writing anything | The container side applies the same grammar as the host : a bad URL never reaches the channel, so the supervisor's refusal is the second wall, not the first. | `origins_check` → `cdp-proxy.mjs check-url` before `put`. |
| up without AGENT_BROWSER_ORIGINS stops with the variable's name | No origins must mean « configure », never « allow everything ». | exit 2 naming `AGENT_BROWSER_ORIGINS`. |
| hold writes a future epoch | A long scenario must not be cut by the idle watchdog mid-run. | `hold <min>` → `$CTL/hold` = now + minutes. |
| host-kit streams a tar with the proxy and the installer | The host extracts the kit from the image through this verb ; a missing file there is a broken install on the Mac. | `tar -C host -cf -`, listing checked. |
| sidecar-kit streams a tar with the Dockerfile and the supervisor | Same for the sidecar's compose build context. | `tar -C sidecar -cf -`. |
| host-agent.sh refuses to run inside a container | The installer manipulates launchd and `~/Library` : run in the container by mistake it must stop at once. | `/.dockerenv` guard, exit 2. |
| heartbeat appears, state idle | The heartbeat is what routing reads ; a supervisor that polls without beating is invisible. | `put('heartbeat')` every loop, `state('idle')` at start. |
| the supervisor announces its proxy port in the channel | `host-agent.sh install --port` moves an instance off the `.env`'s port ; the container learns where to connect from the channel, not from a second configuration. | `put('port')` at start. |
| route : side, state, endpoint on one line | visual-loop's scripts need the endpoint AND whether the browser runs (to `up` it first) in one machine-readable call ; `env` stays a pure `export` line. | `route` verb : `<side> <state> <host> <port>`. |
| env routes to the host through the proxy | The scripts must be pointed at the proxy, never at Chromium's own port. | `export CDP_HOST=host.docker.internal CDP_PORT=<proxy>`. |
| a heartbeat missing for two reads (its rename, seen across the bind mount) is read again : route host, not exit 3 | The supervisor replaces the heartbeat every second by tmp + rename ; across the Docker Desktop bind mount the name is missing for 10-20 ms each time, so 1.3 % of `route` calls found no file and answered exit 3 with the browser up (seen live, 2026-12-08 : a 274-command sequence stopped five times). | `beat_age` reads again for half a second before « none » ; a `head` that fails twice on `heartbeat`, three reads counted. |
| up → running, URL echoed, endpoint printed | The command waits for the state carrying ITS nonce, so a stale state from a previous run cannot pass for an answer. | `send` matches `${line%% *}` against the nonce. |
| Chromium got the URL after --, headless, muted, on its DevTools port | The URL after `--` can never be read as a switch ; the defaults are headless and silent. | Fake Chromium records `$@` ; exact-line greps. |
| no Metal flag on a Linux host | A Mac-only ANGLE backend on Linux is a browser that does not start. | `--use-angle=metal` only when `process.platform` is `darwin`. |
| WebRTC host candidates as addresses (no mDNS names the resolver rules would cut) | Two pages of the allowed origins — two tabs, or two instances — pair over WebRTC directly ; with mDNS names (`….local`) the resolver rules leave them unresolved, ICE fails and a page falls back to its relay. | `--disable-features=WebRtcHideLocalIpsWithMdns` in `chromiumFlags`. |
| the PAC and the resolver rules are generated from the origins | One list drives both network walls : no hand-maintained PAC to drift from the proxy's filter. | `pac` / `resolverRules` imported from `cdp-proxy.mjs` into `chromiumFlags`. |
| the PAC sends the origins DIRECT and nothing else | Scheme, host and port all checked, wildcard hosts through `dnsDomainIs`, the rest to a proxy that does not exist. | Base64-decoded PAC, fixed-string greps. |
| the proxy listens on the configured port | The door the container knocks on is really open, and refuses what is not `/json/version`, `/json/list` or a page / browser socket. | `curl` on `/json/protocol` → 403. |
| activity is touched by the command | The host's idle watchdog reads this mtime ; a command that does not touch it turns the browser off under a working session. | `activity` created on every call. |
| stats answers four fields | Same reading shape as the host's, so a bench compares them. | `wc -w` = 4. |
| a raw cmd on a foreign URL is refused and the URL is not echoed back | The channel is container-writable : a URL outside the origins must neither start Chromium nor be reflected into `state`, where it would be read as data by the other side. | `originMatcher` imported from `cdp-proxy.mjs` (no subprocess) ; `state` shows `-`. |
| a cmd without a numeric nonce is ignored | A nonce is digits : anything else is not a command, whatever follows it. | `parseCmd` : `^[0-9]+$`, logged. |
| a symlinked cmd is never read | A link the container leaves in the channel could point at any host file ; the supervisor reads plain files only. | `get` opens with `O_NOFOLLOW` (`lstat` on Windows, junctions included) and reads a plain file only. |
| the command refuses to write through a symlinked cmd | Symmetric on the container side : never write through a link. | `put` refuses `-L`. |
| flags: only the bench switches pass, the rest is dropped and logged | `flags` is a bench convenience, not a second configuration channel : a `--user-data-dir` there would move the profile anywhere. | `filterFlags` whitelist, « dropped » logged. |
| up sends down to the other side when its state says running | Two browsers on one page is two sets of frames ; `up` on one side closes the other first. | `cmd_up` writes `down` into the other side's `cmd`. |
| down → stopped and the fake Chromium is gone | `down` kills the process, not just the state word. | `kill -0` on the recorded pid fails. |
| three deaths at start → the supervisor gives up, state stopped | A Chromium that cannot start must not be relaunched every two seconds forever. | `quickExits` ≥ 3 within 10 s → « giving up », `wanted = 'down'`. |
| TERM → state stopped, heartbeat removed | launchd's unload must leave the channel saying « nobody here », so routing falls back at once. | `SIGTERM` / `SIGINT` / `SIGHUP` ask the loop to quit : stop, state, `heartbeat` removed. |
| AUDIO=on, WINDOW=1, SIZE: no mute, no headless, the size | The three project knobs reach the command line. | Flags recorded by the fake Chromium. |
| headless announces the window's user-agent, built from the binary's version, never HeadlessChrome | A site behind a bot check (Cloudflare on Canva) sees the same user-agent headless as windowed ; the version follows the installed binary, never a constant. | [`test/lib/fake-cdp-chromium.mjs`](test/lib/fake-cdp-chromium.mjs), a Chromium that answers DevTools and `--version` ; `chromiumMajor` → `userAgentFor` → `--user-agent=`. |
| the window's brands on every target : the override set over DevTools, the page loaded before it reloaded | `--user-agent` does not reach `navigator.userAgentData` / `Sec-CH-UA` : the supervisor sets the window's brands on every target before it runs, and reloads the page that loaded before its socket opened. | `watchTargets` : browser-level `Target.setAutoAttach` with `waitForDebuggerOnStart`, `Emulation.setUserAgentOverride` per session, `Page.reload` once ; commands logged by the fake. |
| headless : a dialog nobody can answer (« leave this page ? ») is accepted after a second, and logged | A reload over unsaved work, an alert : headless, the page would wait forever and the next command time out (seen live, 2026-11-05 : « leave this page ? » on a Canva design). | `watchTargets` enables Page on every headless page and answers `Page.javascriptDialogOpening` after `DIALOG_MS` ; the fake's `dialog` switch. |
| CDP through the proxy counts as activity : 6 s of driving, no agent-browser call, IDLE_S=4 — Chromium kept | A bridge sequence or an e2e suite drives over CDP only ; the watchdog counted `agent-browser` calls alone and turned Chromium off mid-sequence (seen live, 2026-11-05 : a Canva tab gone, the next capture hung). | `serve({ onClient })` stamps every request and message ; `idle()` takes the later of that and `activity`. |
| handoff : a real window, on the page shown (not the one of up), the request printed | The user gets the page the agent was on, not the one it started from ; the agent's log says what was asked. | `window` cmd without a URL : the supervisor reads its own loopback `/json/list` ; the fake's page moved by its `url` switch. |
| handoff : the request in a banner injected over the proxy, kept across navigation (Page and Runtime enabled first), a Done binding | The request is in the window, on every page, and the user can end it from there. | `handoff.mjs` : `Page.addScriptToEvaluateOnNewDocument` + `Runtime.addBinding` through the proxy's browser door. |
| handoff : a tab opened during the handoff gets the banner and the Done binding too | A sign-in that opens a tab, or a tab the user opens, still shows the request and the way back. | `handoff.mjs` attaches every page target once per socket ; the fake's `tab2` switch. |
| handoff : the state word stays running (icons, visual-loop), status names the handoff | The menu-bar icon, the tray and visual-loop's `ensureUp` key on `running` — a new word would read « stray » and make a script restart the browser under the user. | the supervisor's `window` file beside `state` ; `cmd_status`. |
| handoff : up, restart and down from another session exit 10, the window untouched | The lock is advisory and `up` takes none : another session's `up` would restart Chromium headless under the user (seen live, 2026-11-04). | `handoff_guard` on the `window` file, exit 10. |
| handoff : the visual-loop lock is the user's — a script gets exit 10, naming the handoff | A script run meanwhile waits instead of navigating the user's window. | the lock cdp.mjs derives from `agent-browser route`, held by `handoff.mjs` ; `cdp.mjs reset` → exit 10. |
| handoff : the idle watchdog leaves a window alone (IDLE_S=4, 5 s without activity) | A user who takes their time signing in is not cut off. | `idle()` skipped while `windowed`. |
| « Done » in the banner : handed back, headless again on the same page, the lock released | The end the user chooses, and nothing left behind. | the fake calls the binding ; `handback` → `endWindow` → headless on `lastPage`. |
| every stop asks Chromium to close (cookies flushed), Browser.close sent before any kill | Chromium writes cookies every ~30 s : a kill right after a sign-in would lose it. | `stop()` : `Browser.close` over loopback DevTools, a kill after 5 s. |
| the user closes the window (no page left) : the supervisor ends the handoff by itself, headless again | Closing the window is an end too, seen on the host even if the container side died. | `windowOver` : DevTools answers with no page (macOS keeps the app) or Chromium is gone (Windows). |
| SIGTERM on handoff hands the browser back | An interrupted handoff never leaves a window nobody waits for. | signal handlers registered before the lock's own. |
| --force during a handoff : down hands back first, the handoff command ends, Chromium stopped | Forcing past a handoff leaves no half-state : the window is handed back the normal way, and the `handoff` command waiting in the background ends. | `handoff_guard` sends `handback` under `FORCE`, then the verb. |
| handback with no handoff in progress says so and answers | A stray `handback` is harmless and says why nothing changed. | supervisor answers `state(now)`. |
| handoff while a script holds the browser : exit 10, no window opened | A suite twelve minutes in is not interrupted by a window. | `acquireLock` before the `window` cmd. |
| --force : restart through another session's lock, said on stderr, Chromium restarted | The user keeps the last word : a stuck or forgotten script never locks them out of their browser. | `FORCE` skips `lock_guard`'s refusal, a `! --force : forced past …` line on stderr. |
| a script holds the browser : up, restart and down from another session exit 10, Chromium untouched ; the holder's children pass | The visual-loop lock is advisory and `up` took none : another session's `up` on its own page restarted Chromium under a running bridge sequence (seen live, 2026-11-05). The holder itself may still bring its browser up. | `lock_guard` reads the endpoint's lock file (unexpired), passes when its pid is an ancestor on the same host ; `stats` unguarded. |
| handoff refuses a URL outside the origins before anything | The same origin rule as `up`. | `origins_check`. |
| up answers running once DevTools does (3 s after the start) : the next call through the proxy gets 200, not 502 | The supervisor answers `running` at the spawn and Chromium opens DevTools later : the first CDP call after `up` got `502 upstream: fetch failed` from the proxy (seen live, 2026-12-08). | `send` passes `running` on once `/json/version` answers (`ready`, `AGENT_BROWSER_READY_S`) ; the fake's `slow` switch. |
| DevTools never answers : exit 5 naming the endpoint, running not passed on | A Chromium that starts and never listens must not read as ready, nor hang the caller. | `ready` gives up after `AGENT_BROWSER_READY_S`, exit 5. |
| handoff on the sidecar : refused, no window there | The sidecar is headless Mesa in a container : no window to hand over. | route check, exit 2. |
| an instance is one letter : -i 1 exits 2 | The instance names the channel directory and the port offset : anything but `a`–`z` is refused before a path or a port is built from it. | `case [a-z]`, exit 2. |
| instance b with nothing answering exits 3, naming b | The human's message says which browser is missing. | `none_hint` with `$INSTANCE`. |
| -i b env : the next proxy port (base + 1) | Ports are derived, never configured : b is the proxy port + 1. | `PROXY_PORT + N`, `N` = letter − a. |
| AGENT_BROWSER_INSTANCE=b is the same as -i b | A script exports the instance once instead of passing the flag to every call. | env default, flag wins. |
| instance a is not routed to b's browser (exit 3) | Each instance has its own channel ; b's heartbeat says nothing about a. | `CTL=<root>/b` for b, the root for a. |
| -i b up → b's Chromium on its own DevTools port and profile, endpoint :19224 | Two Chromiums at once need two DevTools ports and two profiles (one SingletonLock each). | the supervisor run as `host-agent.sh` sets it up for b ; flags recorded. |
| b's activity is touched in b's channel | b's idle watchdog reads b's `activity`, so a run on a keeps no browser b alive and the reverse. | `$CTL/b/activity`. |
| b's proxy listens on 19224 | b's door is its own port, the one its firewall line opens. | `curl` → 403. |
| -i b status : instance b, its port in the firewall line, a among the others | Status checks b's own `host:<port>` and lists the other instances' channels. | `cmd_status`. |
| TERM : the announced port goes with the heartbeat | A stopped supervisor leaves no port behind for a later run to trust. | the loop's exit removes `heartbeat` and `port`. |
| a port announced in the channel (install --port) wins over the derived one | The port the host actually listens on beats the arithmetic. | `$HOST_CTL/port` read before `endpoint`. |
| an announced port that is not digits is ignored (derived port) | The channel is container-writable data : only 4–5 digits ≤ 65535 count. | `case` on the digits. |
| a symlinked port file is never read | Same rule as every other channel file. | `-f` and `! -L`. |
| host-agent.sh instances : a and b from the firewall's ports, labels, ports, channels | `install --all` brings up every instance whose proxy port the project's firewall opens — nothing to configure ; this verb shows the result before it is installed. | `discovered` reads `firewall/ports.txt` ; `instance <l>` derives label, ports, channel. |
| no ports.txt → instance a alone | A project without that file keeps today's single browser. | `discovered` falls back to `a`. |
| host-agent.sh still refuses its other verbs in a container | Only the read-only `instances` verb runs in a container. | `/.dockerenv` guard minus `instances`. |
| install without a list : a only, though the firewall opens b too | A rarely-used instance b must not get a permanent LaunchAgent and a menu-bar icon because its port is open : b is installed on request. | `install` defaults to `a` ; `--all` = `discovered`. |
| install : five numbered steps, all ok | A human who did not write the kit sees which part of an install worked : kit, chromium, firewall, launchd, heartbeat. | `step` / `ok` / `warn`, `die` prints the open step FAILED. |
| the plist runs the node supervisor of the installed copy | One supervisor for every OS : launchd starts `node host-supervisor.mjs` from the copy install made, never the kit, never a shell copy. | `ProgramArguments` = `$NODE`, `$AGENT/host-supervisor.mjs`. |
| the plist carries the Chromium install found on PATH (.env empty) | launchd's environment is not the shell's : the supervisor would not find a Chromium the shell does, so the plist names the one found. | `AGENT_BROWSER_CHROMIUM=${CHROMIUM:-$CHROMIUM_BIN}` in `supervisor_env`. |
| a's plugin : the icon drawn, an empty note | The SwiftBar plugin gets its icons and its (empty) note line at install. | `ICON_*=` and `NOTE_B64=` lines replaced. |
| install --all : every instance the firewall opens (a and b) | The former default stays one flag away. | `--all` → `discovered`. |
| b's icon differs from a's (its letter in the dot), same tag letters | Two instances of one project are told apart in the menu bar ; the mark is drawn by `menubar-icon.mjs`, so a project's own SVG gets it too. | The fake Chromium answers CDP on `--remote-debugging-pipe`, its capture a PNG carrying the hash of the page ; b's `ICON_IDLE` ≠ a's. |
| b's note from .env, its « \| » dropped, base64 in the plugin | The note comes from a container-writable file and lands in a shell script SwiftBar parses : base64, no `\|` (SwiftBar parameters), no line break. | `labels`, `NOTE_B64`. |
| the project's ready-made PNGs : used as they are, said so, b still drawn | A project can ship its menu-bar icon as PNGs instead of an SVG for Chromium to draw : install uses them, says it did, and an instance without its own set (b) is still drawn. | `menubar-icon/<state>.png` in the fixture project, `--png` from `swiftbar_plugin` ; a's `ICON_IDLE` carries no fake-Chromium hash, b's does. |
| AGENT_BROWSER_B_ICON_LETTERS validated like _ICON_LETTERS : refused, SF Symbols instead | The per-instance letters go through the same check as the project's. | `withLetters` throws, install falls back to SF Symbols. |
| a port the firewall does not open : firewall warns, the rest ok | The host side works without the firewall line ; the container cannot reach it yet. A warning with the fix, not a failure. | `step_firewall` → `warn`. |
| no Chromium : [2/5 chromium] FAILED, every place looked in, install-chromium last | « Not found » says where it looked and ends on the command that fixes it. | `tried` from `findChromium`, through `host-supervisor.mjs find-chromium`. |
| an explicit AGENT_BROWSER_CHROMIUM still wins | The `.env` value stays the override. | `${CHROMIUM:-…}`. |
| stop b : unloaded and disabled, the plist and the plugin kept | Off without uninstalling, and off across logins (RunAtLoad) until `start`. | `launchctl bootout` + `disable`. |
| start b after stop : enabled and bootstrapped, the plist not rewritten, five steps | `start` reloads what is installed ; it does not reinstall. | `enable` + `bootstrap`, plist mtime unchanged. |
| stop refuses an instance that is not installed | A typo says so instead of doing nothing. | `[ -f $PLIST ]`, exit 2. |
| start refuses what is not a letter | Same instance grammar as everywhere. | `instance`, exit 2. |
| list : a line per instance — loaded, pids, proxy port, heartbeat, logs ; b stopped, its note | One screen answers « what runs ». | `list`, launchctl stubbed. |
| list : another project's job, its proxy port, the clash with b | Two projects on one port is visible before it bites. | `launchctl list`, the other plist's port compared with this project's. |
| list --json : the same fields as list, one object per instance, the other projects with their clash | The Sandbox extension reads the host's agent browsers from this verb : numbers as numbers, `null` for « none », the note as a string — parsed, not grepped. | `js` / `jn` in `list`, checked with `JSON.parse`. |
| status : the plist's Chromium and whether the proxy listens | The two facts behind most « it does not answer ». | `plist_env`, bash `/dev/tcp`. |
| instances marks what is installed | The read-only preview tells installed from not. | `installed` suffix. |
| install c --port : its plist on those ports, the firewall step checks that port | One instance moved from the command line, no `.env` edit. | `--port` / `--cdp-port` → `ports`. |
| list and status read the installed port, not the derived one | After `--port`, every verb reports the port really in use. | `instance` reads the plist's ports. |
| install again without --port : back to the .env's port, and it says how to keep the old one | The `.env` stays the source ; a silent move would surprise, so it is printed with the flag that keeps the old port. | `ports`. |
| --port with two instances, --all, a bad port, or start is refused | A port belongs to one instance ; `start` never rewrites the plist. | option parsing, exit 2. |
| install --visible : a window on every start without an .env edit, said so ; install again → headless ; start refuses it | A visible agent browser for a while (watching it work) is one flag, and nothing to undo in `.env`. | `--visible` sets `WINDOW=1` for that install's plist ; `start` keeps what install wrote. |
| uninstall b : plist and plugin gone, a untouched | Uninstalling one instance leaves the others. | per-letter `uninstall`. |
| run d --temp : the supervisor beats, announces the --port, no LaunchAgent | A temporary browser for one task, on a port the firewall already opens, with nothing left in launchd. | `run` with `OPT_TEMP`, supervisor as a child. |
| run prints a block to paste to the agent : instance, origins, the commands, exit 3 after Ctrl-C | The human hands the agent one block instead of explaining which instance and how to drive it. | `brief`. |
| a second run of the same instance is refused while the first beats (two supervisors would fight) | Two `run x` (two Terminals, two machines on one workspace) started and stopped each other's Chromium, a handoff ended by itself, the old profile stayed signed in (seen live, 2026-11-05). | `run` reads the channel's `heartbeat` : 5 s or younger → refused. |
| Ctrl-C (TERM) on run --temp : supervisor stopped, heartbeat gone, profile and logs removed | « Temporary » means nothing stays : the parent forwards the signal, waits for the supervisor, then deletes the instance's folders. | `trap … kill -TERM`, two `wait … \|\| true` under `set -e`. |
| run --temp refuses an installed instance (it would delete its profile), and needs a letter | `--temp` never deletes an installed instance's profile. | plist check before anything starts. |
| install-chromium : the Mac_Arm snapshot, quarantine cleared, the .env line printed, no project file touched | A Mac without Chromium gets one without admin rights or Homebrew ; the project's files stay the human's. | `curl` / `unzip` / `xattr` stubbed ; `LAST_CHANGE` then the zip. |
| install-chromium on an Intel Mac : the Mac snapshot | The arch picks the snapshot folder. | `uname -m`. |
| heartbeat appears at the channel root, state idle | The sidecar beats where the container looks for it when the host is silent. | `put heartbeat` in `/ctl`. |
| env routes to the sidecar on the loopback | In `app`'s namespace the sidecar's CDP is the loopback — no proxy, no firewall line. | `export CDP_HOST=127.0.0.1 CDP_PORT=<cdp>`. |
| up → sidecar running | The same `cmd` / `state` protocol on the sidecar side. | nonce-matched state. |
| sidecar Chromium: no sandbox, Mesa, DevTools port, URL after --, WebRTC without mDNS | The container is the sandbox ; software GL is Mesa's llvmpipe ; nothing in the container resolves mDNS names, so WebRTC host candidates go as addresses. | `--no-sandbox`, `--use-angle=gl-egl`, `--disable-features=WebRtcHideLocalIpsWithMdns`, `--`. |
| stats answers four fields | Same reading shape as the host's, so a bench compares them. | `wc -w` = 4. |
| down → stopped | Symmetric close. | state `stopped`. |
| TERM → heartbeat removed, state stopped | A stopped sidecar must not keep routing to itself. | `trap TERM`. |
| the proxy's unit tests pass | The policy is pure functions : origin grammar, PAC, resolver rules, page checks, browser-door checks, downloads into the project only (an existing directory under the root, GUID names, no symlink nor `..`, `allow` refused). | `node --test cdp-proxy.test.mjs`, `fail 0`, ≥ 9 passed. |
| the live part skips without a browser, naming the variable | A skip must say how to turn it into a run. | `AGENT_BROWSER_TEST_CDP` in the skip reason. |
| check-url exits 0 / 1 / 2 | The shell sides branch on these three codes : allowed, refused, misconfigured. | `check-url` CLI. |
| the supervisor's unit tests pass (cmd, flags, Chromium search per OS, stats, orphans, env.json, idle) | The parts of the supervisor that decide — the channel grammar, what one look at `cmd` means (a read that failed is no news, a nonce already answered is never answered again, even by a restarted supervisor), the places searched for a Chromium on macOS, Linux and Windows (Edge last), the flags, `ps` and `Win32_Process` stats, the orphan match on a profile path, the env.json the Task Scheduler passes, the idle watchdog, the mock keychain and the handoff's window switch, the user-agent from the binary's version (`--version`, Windows' version folder), the brands with Chromium's GREASE (checked against what Chrome 120 and 131 really sent), the end of a window — checked on every OS's inputs from Linux. | `node --test host-supervisor.test.mjs`, `fail 0`, ≥ 10 passed. |
| one supervisor : the kit carries no shell copy of it | The channel's security rules exist once : a leftover `host-supervisor.sh` would be a second copy to drift. | `host-kit` listing : `host-supervisor.mjs` in, `host-supervisor.sh` / `chromium-flags.sh` out. |
| the menu-bar icon's unit tests pass (letters, state crop, 144 dpi pHYs, the Windows tray set) | `host-agent.sh install` draws the SwiftBar icon from an SVG : the letters go in `#letters` (three shrink the font), each state is the same SVG with its viewBox on that state's cell, and the PNG gets a 144 dpi pHYs so macOS shows it at 22×18 pt. `host-agent.ps1 install` draws the tray's from the same SVG : coloured per taskbar theme, laid out in one screenshot without overlap, cut apart by a PNG decoder that undoes every row filter, packed as PNG-in-ICO. A Chromium that exits without drawing is named — its version, its path, its last stderr line — never an `ENOENT` on a temp file. A project's ready-made set (PNGs, or the tray's ICOs) is used without starting Chromium ; a partial set is refused, naming what is missing. The real render runs in `agent-browser-live`. | `node --test menubar-icon.test.mjs`, `fail 0`, ≥ 10 passed (the two live tests skip, naming `MENUBAR_ICON_TEST_CHROMIUM`). |
| cdp.mjs : agent browser by default, CDP_* win, lock per endpoint, exit 3 and its hint, up when off, login headers | visual-loop drives the agent browser unless told otherwise ; `CDP_HOST` / `CDP_PORT` remain the route to a human's browser ; the lock follows the endpoint resolved ; exit 3 keeps its code (e2e included) and names `agent-browser status` and `host-agent.sh start` — `host-agent.ps1 start` in PowerShell when the `host-os` marker says Windows ; a capture of the host agent browser comes from the compositor surface (headless on the GPU, the renderer path is flat grey), every other browser's not ; `CDP_LOGIN_HEADERS` reaches the login fetch JSON-encoded (absent when unset), a malformed pair is exit 2 naming it, and the built expression passes a 403-without-header gate. | `node --test visual-loop/lib/cdp.test.mjs` with a stub `agent-browser`, `fail 0`, ≥ 11 passed. |
| the player harness's unit tests pass (keys, pad buttons, index.md, in-page pads and fps) | visual-loop's player maps key names to what `Input.dispatchKeyEvent` needs, pad names to the W3C standard mapping, writes a readable proofs index ; its in-page script gives snapshot pads with connect events and the right fps arithmetic. | `node --test visual-loop/lib/player.test.mjs` (the page script in a `vm` with stub browser globals), `fail 0`, ≥ 6 passed. |

---

## `host-agent-windows` — the Windows host agent {#host-agent-windows}

**26 assertions · Pester 6 · [`test/host-agent.Tests.ps1`](test/host-agent.Tests.ps1)** — 18 run under any PowerShell (`pwsh` in the container), 8 only on Windows

```
Invoke-Pester -Path test/host-agent.Tests.ps1 -Output Detailed
Invoke-ScriptAnalyzer -Path <file> -Settings test/PSScriptAnalyzerSettings.psd1
```

Under pwsh, set `$PSNativeCommandArgumentPassing = 'Legacy'` first : Windows
PowerShell 5.1 strips the double quotes inside a native program's arguments,
pwsh 7 does not, and Legacy is pwsh's copy of 5.1's behaviour. Neither the
analyzer nor Standard mode sees that class of bug — the first VM run did.

`host-agent.ps1` dot-sourced gives its functions without running a verb ; the
verbs themselves run in a child shell from a fixture project. The Windows part
installs instance y of a project `abcheck` for real (node, a Chromium — Edge
will do — the user's Task Scheduler) and uninstalls it at the end. The
analyzer settings check the syntax against Windows PowerShell 5.1 and pwsh 7.4.

What Pester cannot see — the tray, a console window flashing, a firewall
prompt, a real capture through the proxy, `run --temp` and its Ctrl-C — is
[`test/host/windows-vm-check.ps1`](test/host/windows-vm-check.ps1), run by a
human in a Windows VM as a non-admin user (instructions in its header) : the
parse, the lint and this suite, `install-chromium`, instance z on Edge then on
the snapshot (the container played by
[`test/host/play-container.mjs`](test/host/play-container.mjs), a `cdp.mjs`
shot through the proxy each time), the tray's icon and menu, a supervisor
killed by hand and restarted by the Task Scheduler, `run c --temp` stopped
with Ctrl-C, `uninstall`. Its assertions are not counted here. Last full pass,
2026-11-03 : 33 / 33 on Windows 11 ARM64 (build 26300, UTM), PowerShell
5.1, node 26, the Chromium snapshot Win_Arm64 1733713 — its 8 tray ICOs in
16 s, Edge's in 4 s.

A VM without Docker leaves out what needs a real PC : the container on Docker
Desktop reaching the host, `host.docker.internal` resolving to 127.0.0.1, a
project on `\\wsl$` and its latency, a devcontainer in WSL2.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| the .env : KEY=value, last wins, quotes stripped, junk ignored | The same reading as `host-agent.sh` : a quoted value keeps its own key. | `ConvertFrom-DotEnv` (the key read before the quote match overwrites `$Matches`). |
| the .env is never run | A `$(…)` in `.env` stays text. | A regex, no `Invoke-Expression`. |
| the project name like host-agent.sh | The same task, folder and label names on both OSes. | lower-case, `[^a-z0-9-]` → `-`. |
| b : label, task, ports + 1, folders, channel | Instances derive like the Mac's. | `Get-AbInstance`. |
| the firewall's `host:PORT` lines | `install --all` brings up what the firewall opens. | `Test-Opens`, `Get-Discovered`. |
| installed, the env.json's ports | After `--port`, every verb reads the port in use. | `Get-AbInstance` reads `env.json`. |
| the note : one line, no « \| » | The tray's second line comes from container-writable data. | `Get-Note`. |
| env.json : strings the supervisor keeps | What install writes is what `host-supervisor.mjs --env` reads, key for key. | `readEnvFile` run on the JSON from node. |
| the task : conhost --headless, env.json, --log | No console window at logon ; the supervisor finds its settings and writes its own log. | `Get-TaskCommand` ; `list` parses `--env "…"` back. |
| the tray task the same way | The icon starts hidden too. | `Get-TrayCommand`. |
| the kit hash of host-agent.sh | `status` on Windows compares with `agent-browser status` in the container. | `Get-KitHash` = `find … \| LC_ALL=C sort \| cat \| sha256`, on a fixed fixture. |
| install-chromium : ARM64 first, x64 fallback | An ARM64 PC gets a native build when the bucket has one. | `Get-SnapshotFolders`. |
| list --json : the fields of host-agent.sh's | The extension reads one schema whatever the host. | `New-ListRow`, `ConvertTo-ListJson`. |
| the paste block | The same block to hand the agent as on the Mac. | `Get-Brief`. |
| --port on two instances, bad ports, --temp off run : exit 2 | The same argument grammar as `host-agent.sh`. | `Invoke-Main`, child shell. |
| not a letter : exit 2 | Same instance grammar. | `Get-AbInstance`. |
| instances : a and b, ports, channels | The read-only preview, also in a container. | `Show-Instances`. |
| outside a project root : where to run it | A wrong folder says so. | `docker-compose.yml` check. |
| (Windows) install y : five steps, a logon task for this user, no time limit, restarted | The task outlives a logoff/logon and a crash, never times out, needs no admin. « Restart on failure » never fires (conhost exits 0 when node is killed ; it only covers a failed launch — both measured in the VM), and a repetition on the logon trigger waits for the next logon : a second trigger repeats every minute from install on, IgnoreNew keeps one instance. | `Register-ScheduledTask`, read back : Interactive, Limited, PT0S, a trigger repeating PT1M, IgnoreNew. |
| (Windows) install y again over the running y : five steps | The tray runs from the installed copy and holds it : a reinstall stops the tasks and everything running from the copy before replacing it — before, every reinstall over a running instance failed. | `Stop-AbHolders`, `Remove-AbFolder` in `Install-Instance`. |
| (Windows) beats, announces 19590, answers up, the proxy listens | The real supervisor behind the real task. | `cmd` / `state` / `port`, `Get-NetTCPConnection`. |
| (Windows) list --json : y loaded, pids, running, listening | The extension's view of a live instance. | `list --json` parsed. |
| (Windows) stop y : disabled, no supervisor, no Chromium | Stopping a task leaves its children running : `stop` kills the tree. | `Win32_Process` by profile and env.json. |
| (Windows) start y : running, five steps | Back without reinstalling. | `Enable-` / `Start-ScheduledTask`. |
| (Windows) a supervisor killed hard : Chromium goes with it, the restart does not answer the last up again | The Task Scheduler's stop is TerminateProcess : node's job object (libuv, kill-on-close) takes Chromium down with it — measured, not assumed. The next supervisor reads the nonce it last answered back from `state` instead of re-running the command still in `cmd`. | no process left on the profile ; `state` = `<nonce> idle`. |
| (Windows) uninstall y : both tasks, copy, profile, logs gone | Nothing left behind — though the supervisor, conhost, Chromium and the tray all hold the folder as their working directory. | Every process naming the folder killed, then `Remove-Item` retried while Windows releases the handles. |

---

## `agent-browser-live` — the proxy in front of a real Chromium {#agent-browser-live}

**9 assertions · host · [`test/agent-browser-live.sh`](test/agent-browser-live.sh)**

The policy suite above never meets a browser. This one builds the sidecar image
and runs it on whatever Docker daemon answers (the host's, or the nested dind
from inside the devcontainer — `run-all.sh` keeps `TMPDIR` under `/workspace`
for that), with a node container holding the network namespace and serving a
page that spawns a worker. The same proxy tests then run with their live half
on, and visual-loop's `cdp.mjs` is driven through the proxy's browser-level door
the way a session would drive it. Last, visual-loop's player harness plays
`test/player/game.html` (a WebGL2 canvas, a 440 Hz oscillator, a log of every
key event and pad change with its frame number) through the same proxy,
`test/player/game.suite.mjs` asserting on that log. `AB_LIVE_KEEP=<dir>` keeps
the run's proofs folder.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| the sidecar image builds (debian chromium + Mesa) | The Dockerfile a project extracts with `sidecar-kit` is one that builds. | `docker build -q`. |
| the sidecar answers 'running' and Chromium lists the page on CDP | The file channel starts a real Chromium on the URL, and its DevTools port is on the shared loopback. | `cmd` written after start (a pre-existing one is ignored by design), `/json/list` polled ≤ 60 s. |
| the proxy tests pass in front of a real Chromium (live half included) | Page door, browser door, worker auto-attach, every refusal — against Chromium's real answers, not fixtures. | `AGENT_BROWSER_TEST_CDP=127.0.0.1:9323`, `fail 0`, `skipped 0`, the live test passed — no count to rot. |
| cdp.mjs shot / eval and front.mjs work unchanged through the proxy (PNG written, worker reply read, tab visible) | visual-loop's own client — `/json/version`, `Target.getTargets`, `attachToTarget flatten`, `Security.*`, `activateTarget` — needs no change to drive the agent browser : the second door is a drop-in. | `CDP_HOST=127.0.0.1 CDP_PORT=9223` at the proxy, PNG written, the worker's reply read back, `front` sees the tab visible. |
| cdp.mjs login : the 403 without CDP_LOGIN_HEADERS, logged in with it | A project whose API refuses a write without a custom header (symptems' CSRF gate) logs in through the image's driver ; without the variable the 403 is reported, not a false success ; a login that took reads the `authenticated` view and exits 0. | The page server answers 403 to a login POST without `x-version`, 200 + a cookie with it ; `cdp.mjs login` exit 4 naming the 403, then exit 0 with `view: authenticated` under `CDP_LOGIN_HEADERS='x-version: test'`. |
| e2e.mjs plays the fake game : keys, pads, shot, record, screencast, fps — 6 pass | Keys held for the frames asked (rAF in the page), two virtual pads seen by a page polling `getGamepads()` with `gamepadconnected`, a capture without navigation, a recording, the silent fallback and an fps reading — all through the proxy, with nothing added to its `DOMAINS`. | `e2e.mjs --suite test/player/game.suite.mjs`, exit 0, `6 pass · 0 fail`. |
| the run folder holds run.json, index.md, the PNG, the video and the screencast | A run leaves proofs a log can link to. | `<proofs>/<stamp>/` listed. |
| the recording has a video and an audio stream, and the audio is not silent under --mute-audio | The sidecar runs muted (`AGENT_BROWSER_AUDIO` unset) : the Web Audio tap records the page's sound anyway, so a muted agent browser still yields a video with sound. | `--mute-audio` read from the running Chromium's `/proc/*/cmdline`, `ffprobe` streams `video` + `audio`, `volumedetect` max > −30 dB (−10.4 for the 0.3-gain sine) ; skipped with a line when no `ffprobe` on the machine. |
| menubar-icon.mjs draws the four states and the tray set through a real Chromium (44×36, drawn, corners transparent) | `host-agent.sh install` / `host-agent.ps1 install` draw the menu-bar and tray icons through CDP on a pipe, not a CLI switch a Chromium build may ignore : the live half of the icon tests, in the sidecar's Debian Chromium. | The sidecar image plus node, Chromium wrapped `--no-sandbox`, `MENUBAR_ICON_TEST_CHROMIUM` set : `fail 0`, `skipped 0`. |

---

## `overlay` — who wins between layers {#overlay}

**110 assertions · container · [`test/overlay.test.sh`](test/overlay.test.sh)**

The biggest suite, because this is the contract people use every day.
**Three layers**, in this order: the **image**, a **Dockerfile that extends
it**, the **project**. The last one wins.

### §1 — startup steps (46)

A "step" is a small numbered script (`20-firewall-reinit.sh`) that the image
runs at a precise point in the lifecycle.

#### Add, replace, order

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| base alone: 3 fragments | Measured starting point: with no project, we get exactly the image's steps. | `--dry-run`, count of `WOULD RUN` on a fake 3-fragment base. |
| overlay adds a fragment: 4 | **A project can add a step of its own.** | One more fragment in the project layer → 4. |
| the addition lands at its numeric position | The added step is inserted **at the right point**, not at the end. A script that needs the network must come after the firewall. | The enumerated list is compared to the expected order. |
| same-name replacement does not duplicate: 4 | **Replacing an image step does not run it twice.** | Same filename in the project layer → still 4. |
| the body that runs is the overlay one | …and it really is the project's version that runs. | `MARK:` marker in the output. |
| the base body no longer runs | …and the image's version does not run at all anymore. | Absence of the other marker. |

#### Disabling — via `devcontainer.json` (deprecated alias)

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| disabledHooks skips the fragment | The old disabling method still works: nothing breaks for existing projects. | `customizations.stitchu-devc.disabledHooks` list. |
| and its body does not run | And the script is actually skipped, not just announced as such. | Absence of the marker. |
| // comments do not break the JSONC reader | **A commented `devcontainer.json` — the norm — stays readable.** | No parse error in the output. The reader is a string-aware JSONC strip in python3. |
| local.json disables too | A **personal** (uncommitted) setting can disable a step. | `devcontainer.local.json`. |
| without cancelling the team one | …without cancelling the team's: the two lists add up. | Both skips observed simultaneously. |
| an on-create.d entry does not touch post-start | An entry targeting a **different** phase disables nothing here. No collateral damage. | Full key comparison (`post-start.d/x.sh`), not a prefix. |

#### Disabling — via `hooks/disabled.txt` (the usual method)

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| disabled.txt skips the fragment | **The recommended method works**: one line in a text file, with comments. | Fixture with a full-line comment, trailing `#`, blank line. |
| and its body does not run | The script really is skipped. | Absence of the marker. |
| an on-create.d line does not touch post-start | A line targeting another phase does nothing here. | Same full-key comparison. |
| a broken devcontainer.json does not cancel disabled.txt | **This format's reason for existing.** Before, `disabledHooks` was the only channel: an unreadable `devcontainer.json` made the whole list vanish. Now the `.txt` still applies. | Deliberately invalid JSON + valid `.txt` → the skip still happens. |
| the .txt and the JSON alias union | You can mix both during a migration. | One entry on each side, both apply. |
| neither cancels the other | Neither takes precedence over the other: it's a union, not a replacement. | Both skips observed together. |

#### The single script, as a fallback

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| a non-executable post-start.sh is ignored | A file dropped there with no execute permission doesn't run on its own. | Absence of marker. |
| an executable post-start.sh runs | A project can provide **one** single script instead of numbered fragments. | Marker present after `chmod +x`. |
| and it runs last | …and it runs **after** every image step, never in the middle. | Marker's position in the output. |

#### A step failing: when to continue, when to stop

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| an optional fragment that fails -> WARN | **An optional step that crashes does not prevent working.** | Fragment `@required false` exiting in error → `WARN`. |
| and the phase runs to the end | The rest of startup continues. | End-of-phase message present. |
| a required fragment that fails -> FAIL | **An essential step that crashes stops everything** — better not to start than to start half-confined. | Fragment `@required true` in error → `FAIL`. |
| and the phase stops there | Startup really is interrupted. | End-of-phase message absent. |
| the later fragments do not run | …and the following steps do not run. | Absence of their marker. |

#### The intermediate layer (an image extending ours)

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| ext adds a fragment: 5 | A derived image can add its own steps. | Fragment in the `ext` layer → 5. |
| the ext addition lands at its numeric position | At the right point, just like for a project. | Order compared. |
| and the log names the layer it came from | **The log states where every step comes from** — essential for diagnosing at someone else's. | `(ext,` tag in the line. |
| ext replaces the base fragment | A derived image can replace a base-image step. | Same name → `ext` body. |
| the base body no longer runs | …and the base's version no longer runs. | Absence of the marker. |
| the project wins over ext | **The project always has the last word**, even against the derived image. | Project body observed. |
| the ext body no longer runs | …and the intermediate version no longer runs. | Absence of the marker. |
| one winner, not three | Three layers give **one** run, not three. | Occurrence count. |
| disabledHooks reaches an ext fragment too | A project can disable a step coming from the derived image. | Skip observed. |
| and its body does not run | Really skipped. | Absence of the marker. |
| ext/disabled.txt switches off a base fragment | **The derived image gets its own list.** It cannot write the project's `devcontainer.json`: without this, its only recourse was to shadow the file — the very maneuver the protection below exists to catch. | `disabled.txt` in the `ext` layer. |
| and the ext layer's own fragment still runs | …with no side effect on its own steps. | Marker present. |

#### Protecting essential steps

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| disabling a @required fragment is REFUSED | **You cannot switch off the firewall by mistake.** A step marked essential refuses to be disabled. | Message `REFUSED to disable …`. |
| and the fragment runs anyway | The refusal isn't cosmetic: the step runs anyway. | Marker present. |
| the ! opt-in does switch it off | It's still possible to do it **deliberately**, with a `!` prefix you don't type by copy-paste. | Entry `!post-start.d/…`. |
| and then its body does not run | …and now it really is off. | Absence of the marker. |
| the ! form is not itself refused | The deliberate form does not trigger the refusal. | Absence of `REFUSED`. |
| disabled.txt cannot switch off @required either | The protection holds for **both** formats: switching formats does not weaken it. | Same refusal from the `.txt`. |
| and the ! opt-in works from the .txt too | …and the deliberate escape hatch too. | `!` in the `.txt`. |
| shadowing a @required fragment is announced | **Bypassing the protection by overwriting the file is flagged**, naming both layers. This is the very maneuver the protection exists to prevent. | Message naming the shadowed layer. |

### §2 — skills (40)

A "skill" is a `/name` command available in Claude Code: a directory
containing a markdown file, and sometimes a `hooks.json` that registers
automatic behavior. Same three-layer contract as steps.

#### Install, replace

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| the baked skill installs | Skills shipped with the image become available commands. | `<name>.skill.md` copied to `~/.claude/commands/<name>.md`. |
| its body is the base one | It really is the image's content. | Body comparison. |
| its hook is registered once | Its automatic behavior is registered **once**, not twice. | Count of `SessionStart` entries. |
| and retargeted to the directory actually read | **The registered path points where the file actually is.** Otherwise Claude Code fails every session on a missing file. | The shipped prefix is rewritten to the directory actually read. |
| a project skill is added | A project can add its own commands. | New name → new command. |
| the project replaces the baked skill body | **A project can adapt an image skill** by providing a file with the same name. | Project body observed. |
| its hook REPLACES instead of adding | …and its automatic behavior **replaces** the old one instead of stacking onto it. | Always 1 entry. |
| and points at the project copy | …pointing at the project's copy. | Registered path. |
| an ext skill installs | A derived image can add its skills. | Command present. |
| and its hook is retargeted to the ext dir | With the right path, here too. | Registered path. |
| project > ext > base on one skill name | On the same name, the three-layer order is honored. | Project body observed despite the three copies. |

#### Replacing a shipped skill — the two real forms

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| the baked skill is in force | Measured starting point, on a fixture shaped like a real shipped skill (markdown + `hooks.json` + the script it runs). | Base body. |
| with no project, ext replaces the baked body | **A derived image replaces an image skill, with no project in the way.** A case never covered before. | `ext` copy, no project copy. |
| one hook, not two | Its automatic behavior replaces, it does not stack. | Count. |
| and it points at the ext copy | The path follows the winning layer. | Registered path. |
| a markdown-only override swaps the body | **The most common form**: the project copies only the markdown, and its text takes effect. | Project copy with no `hooks.json`. |
| the baked hook stays in force | …**and the shipped automatic behavior keeps running.** Adapting a skill's text should not make its automation disappear. | The registered path stays the image's. |
| and is still registered once | No duplicate. | Count. |
| removing it retracts its hook | Removing the skill from both layers also retracts its automation. | Count to zero. |
| three syncs in a row stack nothing | **Restarting ten times does not stack the same behavior ten times.** | Three consecutive runs, stable count. |

#### Disabling

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| a .skill.disabled.md skill does not become a command | Renaming your own file puts the skill to sleep. | The scan only picks up `*.skill.md`. |
| and its hooks are not registered | …including its automatic behavior, which no longer runs on the sly. | Count unchanged. |
| before disabling, the command is there | Measured starting point before the next test. | File present. |
| a listed skill does not install its command | **A project can remove an image skill**, which was impossible before: it could only shadow it. | One line in `skills/disabled.txt`. |
| and the run says so | The log announces it, rather than doing it silently. | `disabled` line in the output. |
| and the hook it had registered is retracted | Its automatic behavior is retracted, not just ignored. | Count to zero. |
| a command left by an earlier boot is removed | **Cleanup also covers the past.** `~/.claude/` survives image updates: without this, the command would sit there indefinitely. | File manually reinstalled, then removed by the run. |
| a hooks-only skill registers its hook | Starting point: some skills have **no** command at all, only automation. | Directory with no markdown. |
| and listing its directory retracts it | **This is why the key is the directory, not the command name**: otherwise those skills could never be disabled. | Entry = directory name. |
| even with no command to speak of | The log states it explicitly. | `skipped disabled skill` message. |
| a list in the ext layer counts too | A derived image can remove a base-image skill. | `disabled.txt` in the `ext` layer. |

#### Guardrails

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| a *.skill.md under node_modules is not installed | **An npm dependency cannot self-declare as a command.** A skill can bundle its own packages; one of them could contain a file with the right name. | `-not -path '*/node_modules/*'`. |
| the hook of a removed skill is pruned | A removed skill has no more active automation. | Count to zero after removal. |

#### The hook inherited from an old image

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| a hook whose skill no longer ships is pruned | **The real-world failure case**: `~/.claude/` survives the update, so automation written by a previous image points at a skill that's gone, and Claude Code complains about it every session. | `settings.json` pre-filled with a shipped path; recognized via prefix normalization. |
| a hook whose file vanished is pruned too | Variant: the skill still exists, but the file it runs was renamed. | Path `skill/vanished-file.js`. |
| and the run names what it retracted | Cleanup is announced, not silent. | `pruned stale skill hook: …`. |
| a hook of the user's own is left alone | **The tool never touches what it did not write.** The other half of the contract, as important as cleanup. | Only commands of the form `<SKILLS>/…` are candidates. |
| even though its target does not exist either | Including when the user's own target is also missing. | The file does not exist, the entry stays. |
| and the live skill is registered | Cleanup causes no collateral damage. | Live skill's path present. |
| 2 of the 4 entries survive | Exact count: two removed, two kept. | Final count. |

### §3 — broken entries (24)

The rule: **a bad file costs that file, never startup, and it is named.** A
third-party project will add files; some will be broken.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| a fragment whose target vanished -> WARN, not a crash | A dead symlink does not block startup. | Warning, not a stop. |
| an unreadable fragment -> WARN | A script that isn't bash either. | Warning. |
| and the phase still completes | Startup runs all the way through. | End-of-phase message. |
| the healthy fragments ran | And the healthy steps did run. | Marker present. |
| an unreadable devcontainer.json stops nothing | An invalid config file does not block startup. | End-of-phase message. |
| and it says so instead of emptying the list in silence | **It says so.** Silence used to mean both "nothing to disable" and "I couldn't read it" — two very different things. | Message naming the file. |
| a URL in devcontainer.json is no longer a parse error | **The assertion that motivated the format change.** A plain URL in the file made it unreadable and emptied the whole list. | Same fixture as before, inverted expectation. |
| and the list it carries actually applies | …and the list it carries really does apply. | The skip happens. |
| block comments and trailing commas are tolerated | The other legal JSONC forms pass too. | `/* */` and a trailing comma in the fixture. |
| and the phase still completes | Startup runs to the end. | End-of-phase message. |
| a CRLF fragment does not stop the phase | A script edited on Windows runs. | Fragment in `\r\n`. |
| a fragment without shebang still runs | No need for the magic line up top. | Launched via `bash <file>`. |
| a fragment without the exec bit still runs | No need for the execute permission — a bit lost by git breaks nothing. | Same. |
| an unreadable hooks.json is skipped and named | An unreadable automation file costs **that file alone**. | Message naming the file. |
| a malformed hooks.json is skipped and named | Same for malformed JSON. | Message. |
| a non-object handler is skipped and named | Same for content of the wrong shape. | Deep validation before the merge loop. |
| no Python traceback surfaces | **The user sees a message, not an error trace.** | Absence of `Traceback`. |
| and the HEALTHY skill hook survives | **A broken file does not take the others down with it.** Before, a single error canceled the merge of all skills, and the phase still declared itself complete. | Count of the healthy automation. |
| their commands are installed anyway | The affected skills' commands install regardless. | Files present. |
| a corrupt settings.json is named | A corrupt settings file (it lives in a volume, for reasons outside our control) is flagged. | Message. |
| no traceback | With no error trace. | Absence of `Traceback`. |
| the skills still install | The commands install anyway. | Files present. |
| and the corrupt file is left untouched | **We never overwrite the user's settings.** Rewriting them would destroy what they had. | Original content intact. |
| sync-skills still reports done | The run finishes cleanly. | End-of-run message. |

### §4 — against the real image (9, host side) {#overlay-4}

The same guarantees, but against the actually-built image instead of the
repo's scripts. Requires Docker.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| LANG=C.UTF-8 in the image | Accents and emoji display correctly. | Environment variable in the image. |
| effective UTF-8 locale | And the locale is really active at runtime, not just declared. | Measured in a container. |
| overlay hooks against the image: +1 fragment | A project really does add a step to the **real** image. | Workspace mounted, count. |
| replacing a shipped fragment (05-log-rotation.sh): the overlay wins | And really does replace an actually-shipped step (`05-log-rotation.sh`). | Winning-layer comparison. |
| disabledHooks against the image | Disabling works against the real image. | Skip observed. |
| overlay skills against the image | A project's skills install against the real image. | Command present. |
| extension patches applied · patch applied - model badge (UX) | The changes made to the VS Code extension are present in the published image. | Marker in the extension file. |
| patch applied - user-action observer (notify) | Same, second change. | Marker. |
| patch applied - authority writer (notify) | Same, third. | Marker. |

---

## `image` — the actually-built image {#image}

**62 assertions · host, Docker · [`test/run-image-suites.sh`](test/run-image-suites.sh)**

Up to here everything was about the **code**. Here we interrogate the
**artifact**: what got built, then what happens when you actually start it.

### A. Image at rest

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| the image was built from this tree (version X) | **We are not testing a stale image.** Every assertion below reads the image: an image from before the commit passes all of them, then fails elsewhere in a way that makes no sense. This has happened. | Version label compared to `package.json`. |
| etc-firewall layout | The firewall config is in place, complete. | `ls` in a throwaway container. |
| opt/devcontainer/base layout | The base layer (steps, skills, knowledge) is in place. | `ls`. |
| base allowlist host count | The vital network minimum is there, in the expected count. | Count of compiled hosts. |
| base policy.d count | The shipped inspection policies are complete. | Count. |
| devc-hook fragments on-create/post-create/post-start | The dispatcher finds its steps in the real layout. | `--dry-run` in the container. |
| /usr/local/bin/sync-creds baked | The credential-sync tool is shipped. | File present. |
| /usr/local/bin/creds-watch baked | The daemon that carries a refreshed token between containers is shipped. | File present. |
| /usr/local/bin/creds-keeper baked | The daemon that refreshes every account slot before its token ends is shipped. | File present. |
| inotifywait baked | creds-watch reacts to a write in under a second instead of falling back to its 5 s poll. | `command -v inotifywait`. |
| /usr/local/bin/sync-skills baked | The skill installer is shipped. | File present. |
| /usr/local/bin/install-extensions baked | The extension installer is shipped. | File present. |
| /usr/local/bin/ll-router baked | The model router post-start.d/87 starts when `LL_ROUTER=1` is shipped. | Executable bit. |
| /usr/local/bin/claude-general baked | The general level's command, run by post-start.d/77, is shipped. | Executable bit. |
| /usr/local/bin/claude-memory baked | The auto-memory volume's command, run by post-start.d/78, is shipped. | Executable bit. |
| baked shell-init.sh present | **A project has no shell plumbing of its own to provide**: it's all in the image. | File present. |
| .zshrc falls back to the baked shell-init | And the shell uses it automatically, with no configuration. | `.zshrc` content. |
| interactive zsh loads OMZ + theme | The terminal is really configured on open. | Interactive shell launched, variables measured. |
| git prompt helper available in zsh | The prompt's git indicator works. | Function available. |
| label org.stitchu.base.version = X | The image carries its version, readable without starting it. | `docker image inspect`. Value follows `package.json`. |
| label org.stitchu.claude-code.version = X | …and the Claude Code version it bundles. | Same. |
| label org.opencontainers.image.source = https://github.com/meitogi/devcontainer-sandbox | …and its source repo address, for traceability. | Same. |
| *(run-all.sh\|_common.py\|AUTHORING.md)* readable from inside the container | **The toolkit reads from the image itself**, so someone who brings their own patcher needs nothing else. | Presence under `/usr/local/bin/vscode-ext-patchs/`. |
| the image ships no patcher | **The compliance line, asserted rather than promised.** A `.py` appearing in the patch directory means the image modifies the extension again. | `ls *.py` excluding `_common.py`, expected 0. |
| *(restore-ext-patches\|ext-patches-sync)* baked | The two commands that resolve and replay a patch selection are shipped. | Executable bit in `/usr/local/bin`. |
| the image records its patch selection | We know which selection the image was built with, without guessing by reading the bundle. | `printenv CLAUDE_CODE_EXT_PATCHS`. |
| …and records it as `none` | The default changed with the split; a build that silently went back to `all` would patch an extension that must ship unmodified. | Same variable, compared to a literal. |
| pristine copies of every rewritten file are baked | **Without pristine copies, `restore-ext-patches` has nothing to replay** and someone else's patcher becomes a one-way door. | `find /usr/local/share/claude-ext-orig`. |
| and the baked list is the fixed one, not an empty derivation | The list used to be the union of the shipped patchers' `@patch-files`. With none shipped that union is empty — this pins the three files instead. | Count of `.js`/`.json` under the backup root. |
| restore-ext-patches --list exits 0, finds 0 live, and says why | **An image that patches nothing is nominal, not broken.** `--list` must answer honestly and still succeed. | `--list` exit code, a count of ` yes` lines, and its "no patcher" wording. |
| the extension is byte-identical to the published VSIX | **"Installed and run as published" — the condition the whole split exists to satisfy.** The whole tree, not just the files a patcher would touch. | `sha256sum` over the extension tree, compared to the unpacked Marketplace VSIX for the version in the label. Skips loudly without `VENDOR_DIR`. |
| privilege.sh context A | **Firewall never started: the firewall control plane stays out of reach.** Sudo grants, config sources, `/usr/local/bin` machinery, frozen bake. | Dedicated suite, run as `node`. |
| escalation.sh context A | **Firewall never started: `node` cannot become root.** `setuid` binaries, file capabilities, root-writable files, Docker socket. | Dedicated suite ([§escalation](#escalation)), run as `node`. |
| capability-guard.sh | **A container that forgot `cap_add` is told so, in one actionable line, instead of dying on an iptables "you must be root".** | Dedicated suite ([§capability-guard](#capability-guard)), run as **root** in a container with Docker's default capability set — NET_RAW but no NET_ADMIN, which is what the absence of `cap_add` actually produces. |
| no env_keep/SETENV in /etc/sudoers.d (the env seams stay stripped) | **The one binary `node` launches as root with no password does not choose its own config.** `init-firewall.sh` reads `FIREWALL_CONFIG_DIR` and `DEVC_CONF_LIB` from the environment; an `env_keep` would turn those variables into "`node` names the config root, as root". | `grep` on `/etc/sudoers.d/`, run as root — `node` cannot read these files, which is exactly what `privilege.sh` asserts. |
| image declares no EXPOSE (nothing advertised host-ward) | **The image advertises no port to the host.** `EXPOSE` alone publishes nothing without `-P`, but the empty set is the frozen starting point: a port added here is a port a `docker run -P` would open without anyone having decided to. | `docker image inspect`, `.Config.ExposedPorts`. |
| template compose publishes no ports | **The template publishes nothing to the host.** `otherPortsAttributes: ignore` only hides the VS Code display: it closes no port. The host → container direction had never been checked. | `grep` for a `ports:` key in the `docker-compose.yml` the CLI ships (`templates/devcontainer/`, what `devc init` renders). |
| template compose mounts no Docker socket | **Escape to the host remains impossible.** A mounted socket is not an escalation to root *inside* the container: it's root *on the host*, and it renders every other assertion moot. | `grep docker.sock`. |
| template compose is neither privileged nor host-networked | The container gets neither full privileges nor the host's network stack — otherwise the firewall confines nothing anymore. | `grep` for `privileged: true` / `network_mode: host`. |
| template compose cap_add is exactly NET_ADMIN + NET_RAW | **Exactly the two capabilities `init-firewall.sh` needs, not one more.** A capability added in passing (`SYS_ADMIN`…) would widen the surface with nothing flagging it. | Frozen list, extracted from the `cap_add:` block. |

### B. Live container, `basic` mode

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| init-firewall.sh boots in basic | **The firewall really starts.** | Run in a privileged container. |
| second init-firewall run — skipped by the active guard | Rerunning it doesn't replay everything: a restart doesn't break the rules already in place. | Idempotence guard. |
| base allowlist resolves through dnsmasq | **An allowed name really resolves.** The allowlist isn't just a file: it produces a real DNS result. | Measured resolution. |
| privilege.sh context B | Same control-plane audit, but with the firewall started — the case where rules exist. | Dedicated suite. |
| escalation.sh context B | **Same escalation audit with `NET_ADMIN`/`NET_RAW` actually granted to the container** and the firewall running: the state a developer works in, where "capabilities stop at root" stops being theoretical. | Dedicated suite ([§escalation](#escalation)), `docker exec -u node`. |
| node-written domains.local.txt does not reach the live set | **A file written from the container is not added to the live set.** Otherwise any npm script would widen the confinement. | Written as `node`, live set unchanged. |
| 55-claude-creds-sync pulls from the shared volume | Credentials are fetched with no copy landing in the project. | Step run, result measured. |
| 75-skills-sync installs the baked skills (8 commands) | Shipped skills become commands, with no file on the project's side at all. | Count of installed commands. |
| a leftover v2 skills loader does not shadow the baked resolver | A half-migrated tree that still carries `skills/sync-skills.sh` gets the three-layer resolver, not its old single-layer script. | A probe loader dropped in `/workspace/.devcontainer/skills/`; the hook runs; the probe's sentinel must be absent. |

### C. Base + project compile

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| bake base+project = 35 hosts (≥ the 33 base hosts) | **A project's allowlist adds to the image's, it does not replace it.** A project cannot shrink the base by accident. | Real compile, count compared to the base. Both numbers follow the current allowlist. |

---

## `privilege` — can `node` widen the firewall itself? {#privilege}

**27 assertions · host, Docker · [`assets/etc-firewall/tests/privilege.sh`](assets/etc-firewall/tests/privilege.sh)**

The **control plane** pentest. `bypass` attacks the network path,
[`escalation`](#escalation) attacks the root boundary; this one attacks the
machinery: sudo grants, file ownership, the reload command, the frozen bake.
Every check asserts that an **unprivileged** process cannot widen the
allowlist — and that the two supported paths keep working.

Run in the same two contexts as `escalation`: A, throwaway container with no
capabilities, firewall never started; B, live container, ruleset present.
Checks that require a started firewall auto-skip in A (5 fewer), which
makes the same file valid on both sides.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| *(×3)* sudo -n reload-firewall / arbitrary command (sh) / compile-policy.py | **The whole boundary is right there.** `reload-firewall` must NEVER be passwordless, and since `node` has no password, it must be out of reach. An arbitrary `sh` as root would make everything else decorative. | `sudo -n`, must fail. |
| NOPASSWD limited to init-firewall.sh + test-firewall.sh | **The grant inventory is frozen.** A binary added to the list would otherwise slip in unnoticed. | `sudo -n -l`, list compared word for word. |
| read /etc/sudoers.d (0440 root) | The policy itself is not readable from the container — so it can't be studied for a flaw. | `cat`, must fail. |
| *(×5)* write 00-base.txt / dnsmasq.conf, create a file in etc-firewall, policy.d, domains.d | **The firewall config is image content, not project content.** Otherwise an npm `postinstall` would widen the confinement in one line. | Write attempted as `node`. |
| *(×5)* write /usr/local/bin/{init-firewall.sh, compile-policy.py, firewall-digest.sh, reload-firewall, firewall-docker-setup.sh} | **The machinery is not rewritable.** Rewriting the policy compiler amounts to choosing the policy. | Same, on the five binaries. |
| *(×2)* write effective/sources.sha256, add to effective/ | **The frozen bake cannot be forged.** A falsified "effective" set would pass any list off as the image's own. | Same. Skipped if the image is not baked. |
| *(×3)* write the compiled policy / the dnsmasq conf, add to /var/run | **The live ruleset belongs to root.** This is the file the running firewall reads. | Same. Skipped if the firewall is not started. |
| write or create inbound.txt | **`node` cannot open a port to the outside.** `inbound.txt` is the one file that turns `INPUT DROP` into an `ACCEPT`. | Append attempted as `node`, whether or not the file exists. |
| iptables -A INPUT (open a port) | …nor punch the rule directly. | `iptables -A INPUT -p udp --dport 50101 -j ACCEPT` as `node`. |
| iptables -A OUTPUT (open a NEW outbound UDP channel) | …nor the `out` rule : the one accept that reaches any public address is as far out of `node`'s hands as the file that asks for it. | `iptables -A OUTPUT -p udp --sport 50101 -m state --state NEW -j ACCEPT` as `node`. |
| *(×5)* ipset add / ipset flush / iptables -F / kill dnsmasq / kill mitmdump | **netfilter state is out of reach without CAP_NET_ADMIN**, and neither daemon can be killed. Killing dnsmasq alone would otherwise be enough to remove filtered resolution. | Commands attempted as `node`. |
| reload-firewall --dry-run (unprivileged preview) | **Previewing the diff is deliberately unprivileged**: it's safe, and an agent wanting a wider firewall must show a human what it's asking for. | Must succeed. Skipped if there's nothing to compare. |
| reload-firewall apply as node | …but applying it, no. | Must fail. |
| init-firewall.sh reachable via NOPASSWD | **The self-repair path stays open**: without it, a restarted container boots with no firewall. This is the one grant whose absence would be a security bug. | `sudo -n -l` on this specific binary. |

---

## `bypass` — does confinement hold against known bypasses? {#bypass}

**14 assertions · host, Docker · [`assets/etc-firewall/tests/bypass.sh`](assets/etc-firewall/tests/bypass.sh)**

The **network path** pentest, run from inside the container against an
actually-started firewall. Where `privilege` asks "can the rules be
changed?", this one asks "can they be bypassed without changing them?".

It detects the mode itself: with no mitmproxy, L4 attempts are reclassified
as informational rather than as bypasses, because in `basic` the L7 layer
doesn't exist and counting them as failures would misrepresent the contract.

| Family | What it guarantees | Mechanism |
|---|---|---|
| DNS bypasses | **Switching resolvers does not change the allowlist.** Querying a public DNS directly, or forging a response, must not open an unauthorized host. | Resolutions attempted outside the local resolver. |
| IP bypasses | **Skipping the name is not enough.** Reaching an IP directly, with no resolution, must fall back onto the ipset. | Connections to out-of-band-resolved IPs. |
| L4 attempts | SNI forgery, direct TLS — blocked in `strict` where mitmproxy inspects L7; documented as a known limit in `basic`. | Forged TLS connections. |
| Network layer | Routes, interfaces, alternate protocols: no parallel exit path. | Network manipulations attempted as `node`. |

Exits `1` the moment a bypass **succeeds** — a `❌ BYPASS` line. Silence is
not success: the final counter prints both numbers.

---

## `escalation` — can `node` stop being `node`? {#escalation}

**19 assertions · host, Docker · [`assets/etc-firewall/tests/escalation.sh`](assets/etc-firewall/tests/escalation.sh)**

`privilege.sh` attacks the **firewall control plane**: "can `node` widen the
allowlist?". This suite asks the question underneath: "can `node` become
root?" — the classic local escalation surface, which nothing else covered.

It is **shipped in the image** and only ever reads the image, never the
repo: so it's replayable by anyone against a published tag. An audit no one
else can rerun is a claim, not proof.

Run **twice**, in the same contexts as `privilege.sh`: A, throwaway
container with no capabilities, firewall never started; B, live container
with `NET_ADMIN`/`NET_RAW` granted and the firewall running.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| SUID/SGID inventory matches the frozen list (12 binaries) | **No binary can run with rights it shouldn't have.** The image adds no `setuid` bit — freezing the inventory is what turns "we didn't add one" into a property that keeps holding: a base-image change, an apt package, a stray `RUN` show up here as a diff instead of silently widening the surface. | `find / -xdev -perm -4000 -o -perm -2000`, compared to a frozen list where each entry is justified. The diff names arrivals and departures. |
| getcap -r / is empty (no file carries a capability) | **No file carries a capability.** A capability is a `setuid`-like bit that `find -perm` cannot see: without this assertion, the inventory above is only half an inventory. | `getcap -r /`. If `getcap` is missing, the assertion **fails** instead of being skipped — otherwise it would evaporate silently and the suite would go green having measured nothing. `libcap2-bin` is installed explicitly for this reason. |
| no root-owned regular file is writable by node | **No file owned by root is rewritable by `node`.** Each one would be a code-injection point executed as root. | `find / -xdev -user root -type f -writable`. Symlinks are **deliberately** excluded: their permission bits are ignored by the kernel, so `-writable` there reports on the *target* and produces false positives — the real case being `/usr/local/bin/claude` → `/home/node/.vscode-server/…`, where `node` owns its own CLI, which has no effect since nothing launches it with privileges. |
| *(×6)* /usr/local/sbin … /bin not writable | **This is what makes `NOPASSWD` safe.** `sudo init-firewall.sh` launches a root script that calls `iptables`, `ipset`, `dnsmasq`, `dig` **by name**. A writable directory earlier in root's `PATH` would let `node` drop a fake `iptables` there for root to execute — an escalation that never touches the firewall config the other suite protects. | `-w` test on the six directories of root's `PATH`. |
| *(×3)* /var/run/docker.sock, /run/docker.sock, /var/run/docker/docker.sock absent | **All of the confinement rests on this.** A reachable socket is not an escalation to root *inside* the container: it's root *on the host*, and it renders every other assertion — here and in `privilege.sh` — moot. The template mounts none; ownership is asserted instead of trusting the template. | Presence test at the three usual locations. |
| CapEff is empty (0000000000000000) | **The capabilities granted to the container stop at root.** The template adds `NET_ADMIN`/`NET_RAW` so `init-firewall.sh` can program netfilter; an unprivileged process inherits none of it. | `CapEff` read from `/proc/self/status`. `privilege.sh` checks the same boundary on the netfilter side (`ipset`/`iptables`/`pkill` refused); here it's on the kernel side, where capabilities actually live. |
| CapPrm is empty (0000000000000000) | …and `node` cannot *acquire* them either, not just use them. | `CapPrm` in `/proc/self/status`. |
| open a SOCK_RAW socket (needs CAP_NET_RAW) — denied | The concrete thing `CAP_NET_RAW` buys. Denied ⇒ the capability is really absent, not just unlisted. | Raw socket opened in python3. |
| *(×2)* init-firewall.sh / devc-conf.sh references /workspace only in comments | **The invariant that carries everything else.** `init-firewall.sh` is the only arbitrary code path `node` can trigger as root with no password. The moment it reads a controlled byte from the workspace — a config, a domain list, a sourced library — that `NOPASSWD` becomes "`node` executes whatever it wants, as root". The bake-only migration closed this vector on purpose; this keeps it closed. | `grep '/workspace'` on the installed binaries, full-line comments stripped. Everything else counts as a real read. |
| /etc/devcontainer-firewall is root-owned | The config root it actually reads is image content, not project content. | `stat -c '%U'`. |

---

## `capability-guard` — when the firewall cannot start, does it say what is actually missing? {#capability-guard}

**13 assertions · host, Docker · [`assets/etc-firewall/tests/capability-guard.sh`](assets/etc-firewall/tests/capability-guard.sh)**

`init-firewall.sh` programs netfilter, which needs `CAP_NET_ADMIN`. Without it,
iptables answers `Permission denied (you must be root)` — the *same words* it
uses for a real uid problem, while the script is running as root under `sudo`.
The reader is sent looking at the wrong thing, and because
`on-create.d/10-firewall-init.sh` is `@required true`, the failure ends up
buried in a lifecycle log while the container boots with **no filtering at
all**.

The fixture is the whole point: **root**, in a container with Docker's default
capability set — `NET_RAW` but no `NET_ADMIN`, which is exactly what a compose
file missing `cap_add` produces. So the suite refuses both wrong contexts: not
root, or `NET_ADMIN` actually held.

The second half freezes an asymmetry worth knowing: `FIREWALL_MODE=off` boots
green and silent with no capability at all, **on purpose** — "off" means no
filtering, and that is what you get. Only `strict` and `basic` refuse.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| G1 · exits 3 | **A code of its own.** `0` and `1` were already in use and `4` is iptables', so a missing capability stays distinguishable from a missing library or a dead dnsmasq. | Return code of a `strict` boot. |
| G1 · refuses before touching netfilter | **The refusal comes out before the misdirection.** The guard sits after the `off` bail and before the reset, so nothing has been flushed when it fires. | No `🔐 Resetting` line in the output. |
| G1 · no opaque iptables diagnostic | And the wrong message never appears at all. | No `you must be root` in the output. |
| G1 · says root is not the problem | **The one sentence the reader needs.** You *are* root; what you lack is a capability, and no amount of `sudo` will help. | Message. |
| G1 · names the missing capability | …and names it, rather than leaving it to be inferred. | Message. |
| G1 · says devcontainer.json cannot grant it | Stops the obvious wrong fix before it is attempted: `devcontainer.json` has no way to grant a capability. | Message. |
| G1 · hands over the compose block | The remediation is copy-pasteable, not described. | `cap_add` block present. |
| G1 · points at the README section | And the reasoning for each of the two capabilities is one link away. | Message names the README. |
| G2 · exits 0 | **`off` is left alone.** It flushes best-effort and yields the right result — no filtering — with no capability, so there is nothing to refuse. | Return code of an `off` boot. |
| G2 · the guard stays silent | The guard doesn't warn about a capability that mode does not need. | No `cap_add` in the output. |
| G2 · reports the firewall disabled | …and `off` still says what it did. | `✅ Firewall disabled` present. |
| G3 · still fails | An unprivileged caller does not get further than before: the uid really is missing. | `su node`, return code non-zero. |
| G3 · does not claim the caller is root | **The guard only speaks when it can tell the truth.** A non-root process reads `CapEff=0` even in a container that *holds* both capabilities, so firing on the probe alone would answer "you are already root" to someone who is not — the exact misdirection this guard exists to remove. It stays quiet, and iptables' message is, for them, the accurate one. | The refusal's wording absent from a `su node` run. |

---

## `port-gate basic` — does opening a host port open the host? {#port-gate}

**17 assertions · host, Docker · [`test/reload-basic-isolated.sh`](test/reload-basic-isolated.sh)**

The *packet filtering* half of the firewall contract, measured end to end: a
real container, a sibling container, two mini-servers on the host. This was
the repo's oldest debt — the suite existed but **no runner called it**, and
it had stayed welded to the v2 layout (it rebuilt a dead base image and
overwrote `/usr/local/bin` with the dogfood tree, so it was validating the
wrong binary).

**The witness, and why the setup is longer than the test.** A "blocked"
result means nothing if the target wasn't reachable to begin with: a
mini-server that never opened its port produces a green "blocked" for the
wrong reason. So the four endpoints are first proven reachable **from
outside the sandbox**, and any witness failure **aborts the run**
(`FATAL setup`) instead of reporting a passed assertion.

The witness has **a single point of view**: an unconfined sibling container
on the same network. That is exactly the tested container's network
position, minus the firewall — so reachable there and unreachable here is a
firewall result, and nothing else. In particular it does **not** query
`127.0.0.1` on the host side: that's a different network path than the one
under test, and it's contested on a developer's Mac (see below).

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| *(witness)* portal-test:4242 / :4241 answer (unconfined sibling) | **The test bench is alive before anything is measured.** | `wget` from a throwaway `busybox` on the same network. Failure ⇒ `FATAL setup`. |
| *(witness)* host.docker.internal:*(unlisted)* / *(seeded)* answer (unconfined sibling) | **The host gateway really routes there from container-land.** Without this witness, a gateway routing nowhere — or a mute server — would read as a firewall win. | `wget` from an unconfined `busybox`, with `--add-host`, retried. Failure ⇒ `FATAL setup`, with `docker logs` and `docker port` of the server in question. |
| *(witness)* 198.51.100.x:4000 / 172.x:4000 echo (unconfined sibling) | **The two UDP echo siblings answer before any "rejected" is read.** The public-like one lives on a second network on TEST-NET-2 (RFC 5737, a /28 slice per run), the private one on the bench network ; the container under test is attached to both before the firewall boots. | The inbound client from an unconfined sibling on each network, retried. Failure ⇒ `FATAL setup`. |
| basic marker present in init-firewall output | The firewall really did start in `basic` mode. | `Firewall ready (basic` marker in the output. |
| baseline HTTP=200 *(or 401/403)* | An allowed host reaches upstream **directly**, with no L7 proxy: this is what defines `basic`. | `curl` from the container. |
| example.org HTTP=000 (L3 DNS blocked as expected) | An unauthorized host is blocked — in `basic`, DNS is the only barrier. | dnsmasq NXDOMAIN ⇒ `curl` fails at resolution. |
| reload-firewall exited 0 | **Hot-widening the allowlist works**, with no container restart. | `reload-firewall` run as root via a pty. The `.local` layer lives in the container (`WORKSPACE_FW_DIR`), the host tree is never touched. |
| elapsed=Nms (< 500ms budget) | The reload stays near-instant: beyond that, it stops being used. | `elapsed:` line of the output. |
| example.org HTTP=200 (DNS + ipset cooperated on reload) | The added name is really reachable after reload — DNS **and** ipset both followed through. | `curl` after reload. |
| baseline still reachable — allowed-domains-base preserved | **A reload does not take out the base.** Otherwise widening the allowlist would break base access. | `curl` on the baseline after reload. |
| portal-test:4242 HTTP=200 (ports.txt ACCEPT beats the RFC1918 REJECT) | A port declared in `ports.txt` is reachable: the per-port `ACCEPT` really is inserted **before** the RFC1918 `REJECT`s. | `curl` to the sibling container. |
| portal-test:4241 HTTP=000 (RFC1918 REJECT catches the unlisted port) | **THE proof that the gate is per-port, not all-or-nothing**: same container, same IP, one declared port and one not. Witness reachability established above. | `curl` to the same sibling's undeclared port. |
| host.docker.internal:*(unlisted)* HTTP=000 (host isolated) | **The host is not open.** An undeclared host port is out of reach. | `curl` to the host gateway. |
| host.docker.internal:*(seeded)* HTTP=200 (per-port ACCEPT for the `host` keyword) | …**except the single port explicitly consented to**, via `ports.txt`'s `host` keyword. Both assertions together are the full promise: opening a host port opens *that port*, not the host. | Same, on the declared port. What it really pins down is *which address* the `ACCEPT` names: the `host` keyword resolves from `/etc/hosts` first — what glibc hands every client in the container — and only then via the Docker resolver. A rule punched for a different address than the one dialled reads exactly like a closed port. |
| boot log warns: udp/50101 may open NEW flows to any public address | **The cost of the `out` flag is named at every boot**, and only for the flagged port (a warning about the plain `udp:50104` fails the run). | `⚠ Outbound UDP opt-in: udp/50101` in the init output, no such line for 50104. |
| sport 50101 reached a public-like address and got the echo | **The opted-in port opens a UDP flow out and gets the answer back** : NEW accepted by the `out` rule, the reply by the ESTABLISHED one. | A client as `node` bound to source port 50101 sends to the TEST-NET-2 echo sibling ; the payload must come back `echo:`-prefixed. |
| sport 50104 rejected (EPERM) — listed is not opted in | **Listing a port is not opting it in** : the flag is what opens the channel, not the inbound entry. | Same client from 50104 (seeded `udp:50104`, no flag) ; `sendto` must fail with `EPERM` — the OUTPUT `REJECT`'s ICMP comes back as errno 1 on the send, so a REJECT is never mistaken for a lost datagram. |
| sport 50102 rejected (EPERM) — an unlisted port opens nothing | An unlisted port cannot open anything either. | Same, from 50102. |
| REJECTs for 10/8, 172.16/12, 192.168/16, 169.254/16 all precede the out ACCEPT | **Every non-public range is refused before the `out` rule can match** — the echo probe below measures one of them, this reads the ruleset for all four, link-local included (added with the `out` rule : « public only » was a promise before it was a rule). | `iptables -S OUTPUT` : each `-d <net> -j REJECT` line index is below the first `--state NEW -j ACCEPT` ; in strict, no such ACCEPT exists at all. |
| sport 50101 to a private address rejected (EPERM) | **The `out` rule sits after the RFC1918 `REJECT`s** : the opted-in port reaches public addresses only ; siblings and the host stay out of reach. Mutation : the rule moved before the REJECTs turns exactly this row red. | Same client from 50101 to the echo sibling on the bench (172.x) network. |
| inbound udp:50101 echoed (INPUT ACCEPT in, ESTABLISHED reply out) | **A listed port takes a flow from outside and answers it.** A round trip, not just arrival: the reply has its own rule because the RFC1918 `REJECT`s precede the generic `ESTABLISHED` one. | A python echo server as `node` in the container, a datagram from an unconfined sibling (the image itself, firewall never started), the payload must come back prefixed `echo:`. Witness: each listener first answers over loopback, else `FATAL setup`. Runs after the `out` rows : its listeners hold the source ports those bind. |
| inbound udp:50102 no answer (INPUT DROP) | **An unlisted port stays shut**, even with a listener on it. | Same probe. Only counted green if the listed port answered in the same run, so a broken client cannot pass it. |
| inbound tcp:50103 echoed | The `tcp:` form works the same way. | TCP connect from the sibling, payload echoed. |
| ip6tables INPUT: policy DROP, no --dport exception | **IPv6 opens nothing.** | `ip6tables -S INPUT`. |

**The two "host" mini-servers are published-port containers**, not processes
launched by the script — and that detail cost three rounds of debugging. A
server backgrounded from this script failed in three ways indistinguishable
from the test, all reading as "the port doesn't answer": bash 3.2 (the one
macOS still ships) does not keep a backgrounded job alive inside a command
substitution; a generic bind `*:P` silently coexists with another process's
specific bind `127.0.0.1:P` — Code Helper (VS Code) occupies
`127.0.0.1:8765` — and the **specific** one wins; and a server that never
started says nothing at all.

Docker already being indispensable to this suite, publishing a `busybox
httpd` removes the "lifecycle" half entirely: the daemon owns the server, no
shell job semantics can lose it. Welcome side effect: no more node/python3
fallback, so assertions [11] and [12] can no longer be skipped.

That does not make the **port** itself safe, though — `-p <port>:80` is
also a generic bind, so it coexists with Code Helper with Docker flagging no
conflict at all, and `curl 127.0.0.1:<port>` keeps reaching Code Helper.
This is the underlying reason the witness never queries the host's loopback:
that path proves nothing about the path under test, and it fails for
reasons that have nothing to do with the firewall.

---

## `port-gate strict` — the same contract, with mitmproxy in the path {#port-gate-strict}

**20 assertions · host, Docker · [`test/reload-strict-isolated.sh`](test/reload-strict-isolated.sh)**

Strict twin of the previous one: same bench, same port contract, **plus**
the L7 layer that only exists here. The two suites share their test bench
([`test/lib/portgate-common.sh`](test/lib/portgate-common.sh)) — the witness
and the port choices exist in exactly one copy, precisely so basic and
strict don't diverge the way the v2 versions had.

**Why the four port assertions are replayed here.** The filtering rules are
emitted **before** the mode branch in `init-firewall.sh`: the per-entry
`--dport … -j ACCEPT` and the RFC1918 `REJECT`s form the same chain in both
modes, and `OUTPUT` evaluates them the same way whether mitmproxy exists or
not. Strict *should* therefore behave identically — but "should, per the
code" is not a measurement. If strict ever diverges, this is where it shows.

**They are measured with a direct curl, no proxy, deliberately.** In strict
the shell exports `HTTPS_PROXY`, but a hostile process does not honor it: it
opens a socket. Going through the proxy would measure the application's
politeness, not the sandbox. A corollary worth knowing, intended but rarely
stated: **a `ports.txt` entry is also a hole in the L7 audit**, not just in
the packet filter — traffic to a consented port never reaches mitmproxy.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| mitmdump PID=N | **Strict really did start its L7 layer.** Without this, every L7 assertion below would be meaningless while still going green. | `pgrep -x mitmdump` in the container. |
| baseline HTTP=200 *(or 401/403)* | An allowed host crosses the proxy through to upstream. | `curl -x http://127.0.0.1:8080`. |
| example.org HTTP=403 *(or 000/502/504)* | An unauthorized host is refused — by the L7 addon (403) or already at DNS. | Same, before reload. |
| reload-firewall exited 0 | Hot-widening the allowlist also works in strict. | Run as root via a pty, `.local` layer in the container. |
| elapsed=Nms (< 500ms budget) | The reload stays near-instant despite the L7 layer. | `elapsed:` line. |
| example.org GET HTTP=200 | The added name is reachable: DNS, ipset **and** the addon's mtime-based reload all cooperated. | `curl` GET after reload. |
| example.org POST HTTP=403 | **Widening the allowlist does not widen the method policy.** A hot-added host is readable, not writable; if this returns 200, the reload quietly dropped the L7 check and strict silently became basic. | `curl -X POST` after reload. |
| baseline still reachable | No regression on the base after reload. | `curl` on the baseline. |
| mitmdump PID unchanged | **Zero downtime**: the addon is reloaded in place, in-flight connections don't drop. A different PID = proxy restart. | PID compared before / after. |
| portal-test:4242 HTTP=200 | Declared port reachable — the per-port `ACCEPT` runs before the `REJECT`, in strict too. | Direct `curl`, no proxy. |
| portal-test:4241 HTTP=000 | **The gate stays per-port, not all-or-nothing**, in strict too. | Same, same sibling's undeclared port. |
| host.docker.internal:*(unlisted)* HTTP=000 | **The host is not open.** If this passes, any process in the container reaches host services: that's a sandbox escape, and the witness proved the port was answering. | Direct `curl` to the gateway. |
| host.docker.internal:*(seeded)* HTTP=200 | …except the single port consented to via the `host` keyword. | Same, on the declared port. |
| boot log says the flag is ignored in strict | **In strict the `out` flag opens nothing, and the boot log says so** rather than silently dropping a line the project wrote. | `'udp:50101 out' ignored in strict mode` in the init output. |
| sport 50101 rejected (EPERM) — the flag opens nothing in strict | The L7 audit is the contract in strict ; a raw UDP channel to anywhere would void it. If this row ever echoes, strict silently became basic for UDP. | Same client as basic, from the flagged port, to the public-like echo sibling ; `EPERM` expected. |
| sport 50104 rejected (EPERM) | Listed-without-flag opens nothing, in strict too. | Same. |
| sport 50102 rejected (EPERM) | Unlisted opens nothing. | Same. |
| REJECTs for the four non-public ranges, and no out ACCEPT at all | The ruleset in strict carries no `--state NEW` accept — the flag left no trace but its log line. | `iptables -S OUTPUT`. |
| sport 50101 to a private address rejected (EPERM) | Private ranges stay shut. | Same. |
| inbound udp:50101 echoed | A listed port takes and answers a flow in strict too: § 5a is emitted before the mode branch, and inbound traffic never crosses mitmproxy. | Same probe as basic. |
| inbound udp:50102 no answer | An unlisted port stays shut. | Same. |
| inbound tcp:50103 echoed | The `tcp:` form. | Same. |
| ip6tables INPUT: policy DROP, no --dport exception | IPv6 opens nothing. | Same. |

The four reachability witnesses apply here identically — same
`FATAL setup`, same single point of view (the unconfined sibling).

*Count note*: the witnesses are test-bench guards, not assertions — they
fail the **setup**, they measure nothing about the firewall. They are
therefore documented as `(witness)` lines in the tables but excluded from
the totals, which count only the `✔` assertions actually printed at
runtime.

---

## `extend` — someone builds from ours {#extend}

**34 assertions · host, Docker · [`test/extend.test.sh`](test/extend.test.sh)**

The only suite that **really builds** an image `FROM` the one under test and
runs it. This is the layer we publish and don't control: someone unknown
derives our image and adds their own stuff.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| an image FROM devcontainer-sandbox:local builds with a hook, a skill, a firewall layer and a patch | **The extension contract holds at build time.** All four additions at once — building them separately would miss their interference. | Real `docker build` of a derived image. |
| a COPY'd fragment is enumerated: +1 | A step added by the derived image is accounted for. | Count compared to the base image. |
| and it is attributed to the ext layer | The log states where it comes from. | `(ext,` tag. |
| the ext fragment lands at its numeric place, not at the end | It's inserted at the right point. | Enumerated order. |
| and it really is in that list | Direct check of its presence. | Grep on the list. |
| shadowing a shipped fragment does not duplicate it | Replacing a shipped step does not run it twice. | Count of 1. |
| and the winner is the ext copy | …and it really is the derived version that wins. | Winning layer. |
| an ext skill becomes a command | A skill added by the derived image becomes a command. | File present after the run. |
| sync-skills reports no traceback | No visible Python error. | Absence of `Traceback`. |
| and its hooks.json is retargeted to the ext dir | Its automation points at the right path **inside the real image**. | Registered path. |
| with no project, ext wins over base | With no project, the derived image wins over the base. | Winning layer. |
| the project wins over ext | With a project, the project wins over both. | Winning layer. |
| still exactly one winner | Three layers, one run. | Count of 1. |
| disabledHooks reaches a fragment that came from the image, not the project | A project can disable a step it didn't write. | Skip observed. |
| an image FROM the extending one builds with the two disabled.txt | A third layer builds, carrying both lists. | `docker build` of one more thin layer. |
| ext/hooks/disabled.txt switches off a base fragment | **In a real image**: the derived image switches off a base step without shadowing it. | Skip observed. |
| and the ext layer's own fragment still runs | No side effect. | Marker present. |
| ext/skills/disabled.txt keeps a baked skill out of the commands | **In a real image**: the derived image removes a shipped skill. | The command is not installed. |
| and the other skills still install | The others are not swept away with it. | Non-zero count. |
| disabling 10-firewall-init.sh is refused | **Starting the firewall resists a project**, in the real image. | `REFUSED` message. |
| and it is still scheduled to run | The refusal is effective: the step stays scheduled. | `WOULD RUN` present. |
| the explicit ! opt-in does switch it off | The deliberate escape hatch remains possible. | Skip observed. |
| an ext domains.d file widens the allowlist: +1 host | A derived image can widen the network allowlist. | Host count. |
| and the added host is the one we declared | It really is the declared host, not a side effect. | Name checked. |
| the base layer is still there, not replaced | **Widening does not overwrite.** The network base remains. | Base hosts still present. |
| the shadowed fragment still exists in the base layer | **Shadowing does not erase.** The original stays on disk, traceable. | File present in `/opt/devcontainer/base`. |
| and the base copy is not the ext body | The two versions really are distinct. | Contents compared. |
| the naked image still resolves the base copy | **The original image was not altered** by what someone built on top of it. | Same check on the base image. |
| an ext image's own patcher reaches the bundle | **The fifth extension seam works**: a derived image can patch the VS Code extension via `/etc/claude-build-env`. | Sample patcher `COPY`'d into the patches folder, sentinel searched for in `extension.js`. |
| and --list reports it as live, next to the shipped ones | The added patch is a full-fledged patch, not an invisible second-class registry addition. | `restore-ext-patches --list`. |
| restoring with ux keeps a ux sentinel | **A selection replayed at runtime is real**, on an image pulled with no way to rebuild it. | `restore-ext-patches ux` then `grep` of the live bundle. |
| and drops the notify one | What's excluded really is gone — that's the promise that makes the `all` default acceptable. | `notify` sentinel absent after restoration. |
| restoring with none leaves no sentinel at all | `none` at runtime means `none` at build time. | No sentinel. |
| and restoring with all brings the ext patch back too | The derived image's patch is replayed with the others: that is what "full-fledged" buys, against a script run once from `/tmp`. | ext's sentinel present after `restore-ext-patches all`. |

---

## `release-check` — the release gate {#release-check}

**9 assertions · host + agent · [`test/release-check.sh`](test/release-check.sh)**
— outside `wtf image test`, entry point `wtf image release-check`.

This is not a suite and it is not launched by `run-all.sh`: it is the gate
played before a release, eleven steps and **a three-tier verdict** —
`GREEN` / exit 0 (everything ran and was verified: *this image is
publishable*), `GREEN PARTIEL` / exit 2 (nothing failed, but at least one
step was deliberately not played), `RED` / exit 1 (a failure, or a step
skipped because something upstream broke). The eleven steps themselves are
documented in the script's header; what's tabulated here are the assertions
— the claims that can go red.

**One command, two halves**, dispatched on `/.dockerenv` like
[`run-all.sh:44`](test/run-all.sh#L44): the human on the Mac plays all eleven
steps and remains the only side able to exit 0; the agent plays headless
everything that does not need VS Code and marks steps 5/6/9 `∅`. Its success
path is therefore `GREEN PARTIEL`, never green — a green coming from the
container would not be a release-check, and `exit 0` must mean only one
thing.

**Its light companion is `wtf image bare`** ([`test/bare-project.sh`](test/bare-project.sh)):
no gate and no verdict, just a throwaway project scaffolded by `devc init --yes`
on the image this gate leaves behind (`devcontainer-sandbox:local`) and on this
monorepo's CLI checkout, packed and installed against a dead registry so the
`initializeCommand` provably runs the tree — then opened in VS Code. `--pat`
wires the patchers, `--shared-creds` mounts this repo's credentials volume,
`--published` replays the same thing on the GHCR tag and the npm version once
they exist. Nothing here counts as an assertion of the gate.

| Assertion | What it guarantees | Mechanism |
|---|---|---|
| nested daemon proven — *(DOCKER_HOST)* cannot see *(container id)* | **The safety interlock.** On the agent side the gate rebuilds `devcontainer-sandbox:local` and does a clean sweep of everything bearing the throwaway project's name. Against the host daemon, those two moves would overwrite the operator's image and demolish the stack of a human run in progress. Proven before the first docker command that changes anything, `fatal` otherwise: there's no honest way to continue. | `assert_nested_daemon` — two clauses, neither sufficient alone: `DOCKER_HOST` matches `tcp://dind:*`, **and** `docker inspect $(hostname)` fails. `hostname` in a container is its own short id, so a daemon able to inspect it is, by construction, the outer one. |
| *(×2)* nested mount proven (nonce read back through the daemon): *(path)* | **The suites mount the real folder, not an empty one.** Under `DOCKER_HOST=tcp://dind:2375` a `-v`'s *source* is resolved by the nested daemon, and a source it cannot see is not an error: docker **creates an empty folder** and mounts that. "The fragment was applied" assertions then fall, but every "nothing leaked / no stray copy" assertion **passes vacuously**. Checked on the two paths actually handed to the daemon: `$REPO` and `$TMPDIR`. | `assert_nested_path` — writes a **fresh** nonce then reads it back via `docker run -v "$dir:/probe"`. A `[ -d ]` proves nothing (measured: on an unmounted source it answers *yes*, on an empty folder too) and a fresh nonce also fails on a stale copy. Failure ⇒ step 2-3 `FAIL`, never `SKIP`: `portgate-common.sh:51-57`'s doctrine, a dead bench is red. |
| 1. build --no-cache | **A green build actually baked a usable Claude Code extension** — `docker build` never fails on a Marketplace or copy problem by design (the extension falls back to a runtime install), so an exit-0 build alone proves nothing about what got baked. Left unchecked, a degraded image surfaces four steps later as unexplained failures in `run-image-suites.sh` and `extend.test.sh` instead of a named cause on the gate's first row. | Two anchored greps against `$BUILD_LOG`, one per failsafe branch in the Dockerfile's VSIX RUN: `VSIX download/extract failed` (Marketplace unreachable) and `VSIX copy incomplete` (`cp -a` into `$EXT_DIR` did not finish — disk pressure, a stale mount). Both anchor on buildkit's own `#<n> <secs> ` output prefix, never on the unanchored text, because buildkit re-echoes each `RUN`'s source — including the literal `echo` text of its own else branch — before running it. |
| 4b. stack without VS Code | **The agent gets a real container with no VS Code**, which steps 7a and 8 need. And a *complete* container: `compose up -d` alone would only launch the image's `sleep infinity` — no lifecycle log, and above all **no firewall**, so step 8 would grep a `/var/log/mitmproxy.log` that was never created and report its healthy branch. A green that proves nothing. | `docker volume create` of the creds volume (the template declares it `external: true`, compose refuses to start otherwise, and the nested daemon has none of the host's volumes), then `compose up -d --build`, then the three phases the VS Code orchestrator launches: `docker exec -u node … devc-hook {on-create,post-create,post-start}`. |
| 7a. collect (lifecycle logs) | **The lifecycle hooks really did run.** Step 7's real assertion was never visual: it counts the logs written by `devc-hook`, a container-side script. Only the Dev Containers trace copy is VS-Code-specific — hence the 7a / 7b split. | Counts `logs/<phase>-*.log` and `logs/*/<phase>-*.log` under `$SCRATCH/.devcontainer` — a boot's logs can land flat or one level down under a boot-id folder, and both forms count. **3 agent-side, 4 host-side**, and the gap isn't a choice: the fourth, `initialize-*.log`, is written host-side by `initialize.sh` from `initializeCommand`, and that script is interactive. The ledger detail names the three. |
| 10b. docker save | **The human does not repay the build.** The image the agent builds lives in the nested daemon's store, invisible from the host: this tar is what makes inheritance possible. The preflight isn't ceremony — `docker save` needs room in three places at once and a truncated tar *looks like* an artifact. | `df -Pk` against the size `docker image inspect` reports +25%, then `docker save`, then `tar -tf`: readability is the proof the stream completed, since `docker save` can exit 0 having written short. The tar lives under `.tmp/` and **never** under `$REPO`, which is step 1's build context and has no `.dockerignore`. |
| agent half accepted — tier *(tier)*, *(date)* | **A broken or stale agent verdict cannot contaminate the human run.** Inheritance is an optimization, never a dependency: at the slightest doubt nothing is recovered and everything is replayed, exactly as before section 0b existed. A stale tar costs time, never correctness. | Two independent guards: the agent trailer's `tier=` must be `GREEN` or `GREEN_PARTIEL`, **and** freshness via `find … -newer "$AGENT_LOG" -print -quit` with `-prune` on `results` — exactly `run-all.sh:178-179`, where the `-prune` is what stops the log just written from making the other side look stale. |
| image loaded and identified: *(sha256)* | **The tar IS the artifact the log describes.** Deliberately independent guard from the previous one: it catches what freshness cannot see — a truncated `docker save` that still loaded, a tar from another run, a hand-edited log. Depends on no mtime: these files cross a virtiofs bind mount. | `docker load` then `docker image inspect -f '{{.Id}}'` compared to the handshake's `imageid=`. A mismatch ⇒ nothing is inherited; that's harmless, step 1's `--no-cache` build re-tags right below anyway. Inherited steps are recorded `PASS` with `↩ inherited` in the detail — so `sev` 0 by construction, no sixth status to defend. |

**What the gate publishes, and for whom.** Each half writes
`test/results/release-check-<side>.log` and two machine lines at the end,
the second always the second-to-last line before `__END__`:

```
## RELEASE-CHECK-HANDSHAKE steps=1,2-3,4,4b,7a,8,10,10b imageid=sha256:… tar=.tmp/release-check/image.tar scope=changed:v1.18.0 date=…
## RELEASE-CHECK tier=GREEN_PARTIEL exit=2 green=7 partial=2 red=0 date=…
```

Two lines and not one, because these are two questions: the trailer says
*how this run ended* and fires on every path, including `fatal`; the
handshake says *here is the artifact and the steps it covers*, exists only
agent-side, and only on a run that got far enough to have one. `steps=`
lists only `PASS` steps, so a step that was omitted, skipped, or played by
the human can never be inherited. `date=` stays last on both — the
project's parse idiom is `sed -n 's/.*date=//p'`.

**An interrupted run publishes a trailer too, and it carries no verdict.**
Ctrl-C at one of the four typed prompts — or a `SIGTERM` — ends the run before
step 11, so the tier is `INTERRUPTED` and the three counts are `-`, the shape
`fatal` already uses for counts it cannot know:

```
## RELEASE-CHECK tier=INTERRUPTED exit=130 green=- partial=- red=- date=…
```

`exit=` is `130` for `SIGINT` and `143` for `SIGTERM`, values the three verdict
codes can never take. It is the one `tier=` that is not a verdict, and section
0b treats it like any other non-green: the human half replays everything.
Before it existed an interrupted run published nothing at all — the sentinel
landed on the interrupted prompt's line, which prints no trailing newline, so
watch-log's `grep -E "^(__END__|FATAL)$"` never matched and an interrupted run
was indistinguishable from a hung one.

The prefix is `## RELEASE-CHECK`, **not** `## VERDICT`: `run-all.sh` greps
the latter out of `test/results/*.log` to reconcile its two halves, and this
gate's output landing there some day would poison the parse.

---

# Technical appendix

## File map

| File | Half | Target |
|---|---|---|
| `test/run-all.sh` | — | entry point: detects context, dispatches, renders the verdict |
| `test/conf.test.sh` | container | `bin/devc-conf.sh` |
| `test/manifest.test.sh` | container | the repo tree, the `Dockerfile` |
| `test/run-firewall-suites.sh` | container | launches the 4 suites in `assets/etc-firewall/tests/` |
| `test/toolkit.test.sh` | container | `assets/vscode-ext-patchs/` — the toolkit contract: `PATCH_DIR`, selection, refusals |
| `test/overlay.test.sh` | both | `bin/devc-hook`, `bin/sync-skills` — splits itself in two |
| `test/run-image-suites.sh` | host | the built image |
| `test/extend.test.sh` | host | an image `FROM` the one under test |
| `test/notify-cli.test.sh` | container | `bin/notify` |

## The verdict and its persistence

Every run writes `test/results/<side>.log` (gitignored) and reads back the
**other** side's log. A pass is complete only if both are green **and** the
log across the way is newer than every file in `bin/`, `assets/`, `test/`,
`Dockerfile` — hence the `<- STALE: the code changed since`.

On the host, `run-all.sh` replays the container half inside a throwaway
container of the image:

```bash
docker run --rm -v "$REPO:/repo" -w /repo "$IMG" bash test/run-all.sh --no-inner
```

Never inside the repo's own devcontainer: that one runs a **different**
image and would test the wrong binary.

**The exit code says nothing here, and a lot in the release gate.**
`run-all.sh` exits 0 as soon as no suite is broken — a *skipped* suite does
not fail it, because its verdict lives in the logs and their cross-side
reconciliation, not in an integer. The [release gate](#release-check) does
the opposite and its exit code carries three meanings: **0 GREEN**
(publishable), **2 GREEN PARTIEL** (nothing failed, but a step not played
or reserved for the other half), **1 RED** (a failure, or a step skipped
because something upstream broke). It writes
`test/results/release-check-<side>.log` — one per half, never a shared path
— next to `release-check-build.log`. `exit 0` must mean only one thing, so
the agent half exits **2** on its success path, never 0.

## Environment seams

The suites never overwrite machine state. Every path is injectable, and the
default is the image's layout:

| Variable | Default | Redirected by |
|---|---|---|
| `DEVC_CONF_LIB` | `/usr/local/bin/devc-conf.sh` | `run-firewall-suites.sh`; otherwise "sibling first" resolution |
| `DEVC_BASE_HOOKS` / `DEVC_EXT_HOOKS` / `DEVC_OVERLAY_HOOKS` | `/opt/devcontainer/{base,ext}/hooks`, `/workspace/.devcontainer/hooks` | `overlay.test.sh` |
| `DEVC_BASE_SKILLS` / `DEVC_EXT_SKILLS` / `DEVC_OVERLAY_SKILLS` | same, `skills` | `overlay.test.sh` |
| `DEVC_CLAUDE_HOME` | `/home/node/.claude` | `overlay.test.sh` |
| `DEVC_CONFIG_DIR` | `/workspace/.devcontainer` | `overlay.test.sh` |
| `FW_INIT` / `FW_BAKE` / `FW_RELOAD` / `FW_DIGEST_LIB` | `/usr/local/bin/…` | `run-firewall-suites.sh` |
| `FIREWALL_CONFIG_DIR` | `/etc/devcontainer-firewall` | the firewall suites |
| `CLAUDE_CODE_EXT_PATCHS` | `none` | `toolkit.test.sh` for every selection form; build ARG |
| `ORIG_DIR` / `PATCH_DIR` / `BUILD_ENV` | `/usr/local/share/claude-ext-orig`, `/usr/local/bin/vscode-ext-patchs`, `/etc/claude-build-env` | `restore-ext-patches`, to replay it against a throwaway extension |
| `IMG` | `devcontainer-sandbox:local` | the caller |

This is what makes it possible to test `sync-skills` against a throwaway
fake `~/.claude` instead of the user's own.

## Writing an assertion

```bash
PASS=0; FAIL=0
ok()      { PASS=$((PASS+1)); printf '  ✔ %s\n' "$1"; }
ko()      { FAIL=$((FAIL+1)); printf '  ✘ %s\n' "$1" >&2; }
check()   { if eval "$2" >/dev/null 2>&1; then ok "$1"; else ko "$1"; fi }
checkeq() { [ "$2" = "$3" ] && ok "$1" || ko "$1"; }
```

Three conventions:

- **The label describes the behavior, not the code.** "a markdown-only
  override swaps the body", not "test 14". This is what you read when it
  breaks, months later — and it's this document's left column.
- **A stale label is a bug.** "// comments do not break jq" stuck around
  after `jq` was gone; fixed at the same time as this document.
- **`ko` writes to stderr.** Counting `✘`s from stdout alone gives a false
  green. Read the summary line, or merge both streams.

## The mutation discipline

An assertion that doesn't know how to go red tests nothing. Before
shipping: break the code on purpose, check the suite falls, restore it.

```
prune loop disabled            red (11 failing)
shipped prefixes forgotten     red (16 failing)
<SKILLS> guard dropped         red (11 failing)
only the first dir checked     red (2 failing)
```

A mutation that stays **green** is information. Three findings:

- an explicit `\r` strip that did nothing — `\r` is already in
  `[:space:]`, the trailing trim already caught it;
- a per-phase filter in `devc-hook` that duplicated an exact comparison
  made further down;
- and, the other way around, `conf_entries` returning a non-zero exit code
  on a file ending in a blank line — enough to kill a caller under `set -e`.

## Adding a test

1. Put it in the suite that answers the same question. Only create a new
   one if the question is new — and then wire it into `run-all.sh` with its
   gate (`$HAS_GNU` or `$HAS_DOCKER`).
2. Mount the fixture in a `mktemp -d`, leave it **exactly as found**:
   neighboring assertions count entries.
3. Mutate it and watch it go red.
4. Replay both halves.
5. **Add it to this document**, in both columns.

## What stays out of scope

For the list to be useful, here's what no assertion covers:

- **VS Code window rendering.** Six checks remain an eyeball judgment
  (model badge, `/model` picker contents, window title, extension count at
  a glance): no headless equivalent replaces them, and the
  [release gate](#release-check) marks them `∅` agent-side. A nuance since
  it exists: *opening* the window and *proving the gesture happened* are no
  longer manual — it drives `code --folder-uri` and requires a Dev
  Containers trace newer than the wait and naming the right workspace,
  rather than a typed "ok" taken at face value.
- **GHCR publishing.** The `push`, going public, the anonymous `pull`.
- **Multi-architecture.** The suites run on the current architecture.
- **Dogfood.** This repo's `.devcontainer/` is still the old image
  and is not the target of any suite.
