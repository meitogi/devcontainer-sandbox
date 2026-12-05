# Model tiers — machine reference

> Consumed by `prepare-plan.skill.md` §Model tiers. Terse on purpose.
> Snapshot 2026-11-20 ; local models 2026-12-05.

## Models

| Model | ID | Rank | $/MTok in/out | Cache read | Context | Min Claude Code |
|---|---|---|---|---|---|---|
| Fable 5.2 | `claude-fable-5-2` | 5 | 8 / 40 | 0.2 | 1M | **2.1.322** |
| Fable 5.1 | `claude-fable-5-1` | 5 | 10 / 50 | 0.25 | 1M | 2.1.258 |
| Fable 5 | `claude-fable-5` | 5 | 10 / 50 | 1 | 1M | — |
| Opus 5.5 | `claude-opus-5-5` | 4 | 4 / 20 | 0.2 | 1M | **2.1.280** |
| Opus 5 | `claude-opus-5` | 4 | 5 / 25 | 0.5 | 1M | — |
| Opus 4.8 | `claude-opus-4-8` | 4 | 5 / 25 | 0.5 | 1M | — |
| Opus 4.7 | `claude-opus-4-7` | 3 | 5 / 25 | 0.5 | 1M | — |
| Sonnet 5.5 | `claude-sonnet-5-5` | 2 | 2 / 10 | 0.1 | 1M | **2.1.284** |
| Sonnet 5 | `claude-sonnet-5` | 2 | 2 / 10 | 0.2 | 1M | — |
| Haiku 4.5 | `claude-haiku-4-5` | 1 | 1 / 5 | 0.1 | **200K** | — |

Cache write = 1.25× input everywhere (2× for the 1 h variant). `—` in
*Min Claude Code* = every version this repo supports. Prices read off
`platform.claude.com/docs/en/about-claude/pricing`, 2026-09-23 ; Fable
5.2 added 2026-11-11, Sonnet 5.5 2026-11-20.

Rank drives the gates. Two rank ties, same rule for both :

- **Fable 5.2 / Fable 5.1 / Fable 5 tie at rank 5** (same class). 5.2
  is the newest and the cheapest — $8/$40 against $10/$50, cache reads
  at $0.20 against $0.25 — so it leads ; as for Opus 5.5, recency and
  price are the argument, nothing here has measured its capability. 5.1
  sits behind it : quarter-price cache reads against Fable 5, and cyber
  safeguards that intervene ~60 % less often in Claude Code. The ladder
  token `fable` means *the newest Fable the running Claude Code can
  select* (see § Availability gate) ; rendered as `fable-5.2`,
  `fable-5.1` or `fable-5`, never as the bare token.
- **Opus 5.5 / Opus 5 / Opus 4.8 tie at rank 4.** 5.5 is the newest and
  the cheapest of the three — $4/$20 against $5/$25, and cache reads at
  0.05× base instead of 0.1× — so it leads : **tier B primary**, and tier
  A's first fallback behind Fable. Capability is NOT the argument here,
  because nothing in this repo has measured it ; recency and price are,
  and both are read off the published table. Opus 5 sits one rung below,
  4.8 below that, and 4.8 takes the primary slot back in A and B when the
  classifier gate fires — empirically 5 and both Fables refuse more often
  on offensive-framed prompts.

- **Sonnet 5.5 / Sonnet 5 tie at rank 2.** Same price ($2/$10), but 5.5
  is newer and its cache reads are half Sonnet 5's ($0.10 against $0.20,
  the same 0.05× multiplier as Opus 5.5) — it leads : **the Sonnet default**,
  wherever a ladder names Sonnet. Recency and price are the argument,
  not measured capability. It is the Sonnet the ladders write as
  `sonnet-5.5` ; below its minimum Claude Code, `sonnet-5` takes the slot.
  Sonnet 5 stays the Sonnet of the `*` ladders (see the gate below).

Rank equality is what the gates read, not the model ID : a session
running on 4.8 where the primary is opus-5.5, or on an older Fable where
the primary is fable-5.2, is a **match**, not a fallback — no degraded-mode
directives. The tie does not survive the `*` though : there the Opus 5.x
pair and the Fables are out on behaviour, not on rank, so none of them
matches an `A*` / `B*` primary.

## Availability gate — by Claude Code version

The `/model` picker is baked into the Claude Code build : a model the
build does not list cannot be selected, so recommending it is noise.
**First step of every run**, before any tier work :

1. Read the version : `$CLAUDE_CODE_EXECPATH` (the running binary's path,
   carries the semver in `claude-code-<semver>`) ; fallback `claude
   --version` ; last resort `$CLAUDE_CODE_VERSION` (a project `.env` can
   carry a stale value, the binary cannot). Unreadable → assume the
   oldest supported build (no model with a *Min Claude Code* value).
2. Every model whose *Min Claude Code* is above the running version is
   **absent** : never name it — not in the context message, the Model
   line, a ladder, a legend, or a STATUS cell. It drops out of every
   ladder and its rank-tied sibling takes the slot (`fable` → `fable-5.1`
   below 2.1.322, `fable-5` below 2.1.258 ; `sonnet-5.5` → `sonnet-5`
   below 2.1.284). Nothing else in this file changes.

Four models carry a minimum today. Fable 5.1 : 2.1.220 verified without
it, 2.1.258 verified with it. **Fable 5.2 : 2.1.322** — the same diff of
the vendored extension bundles : `claude-fable-5-2` is present in 2.1.322
and absent from 2.1.310 (`claude-mythos-5-2`, verified organizations
only and not in this table, is the other new id). **Opus 5.5 : 2.1.280** — measured by
diffing the model ids of the two vendored extension bundles,
`claude-opus-5-5` is present in 2.1.280 and absent from 2.1.272, and it
is the only id that differs between them (nothing was removed). Below
2.1.280, `opus-5.5` drops out of both ladders and Opus 5 takes the
primary slot back — the same mechanism as `fable` → `fable-5`. **Sonnet 5.5 : 2.1.284** — measured on the native
linux-arm64 binaries of `@anthropic-ai/claude-code` : `claude-sonnet-5-5`
is present in 2.1.284 and absent from 2.1.283 (and from 2.1.280 / 2.1.272),
found by bisecting 2.1.281 → 2.1.310. Below 2.1.284, `sonnet-5.5` drops
out of every ladder and Sonnet 5 takes its slot. Add a
value to the column when a new model ships ; the ladders never need
editing for it.

## Classifier-sensitive gate — by framing, not by topic

The gate fires on **offensive framing**, not on the topic. Same code
read to *understand* it (Fable OK) versus to *exploit* it (gate fires).

**Signal words in the session description** — case-insensitive :

```
exploit, shellcode, bypass, crack, jailbreak, adversarial, attack,
PoC CVE-, circumvent, keylog, rootkit, DKOM, EDR bypass,
anti-cheat bypass, DRM bypass, phishing, botting, hash cracking
```

**Non-signals** — these describe RE / security work that Fable handles
fine :

```
reverse to understand, port asm, extract state machine, document
format, audit, threat model, harden, sec review, protocol impl
```

Effect when the gate fires :
- **Classifier-free set** locks : Opus 4.8, Opus 4.7, Sonnet 5, Haiku 4.5.
- **Prone set drops out** : Opus 5 and Opus 5.5 (cyber classifiers —
  5.5 is dropped by precaution, not by measurement : nothing here has
  observed its refusal behaviour, and the cheap move is to assume it
  behaves like the 5 it succeeds), Sonnet 5.5 (same precaution : it
  leaves the Sonnet slot to Sonnet 5, which is known classifier-free), Fable 5.2, 5.1 and 5 (cyber + bio +
  frontier-LLM + reasoning-extraction + general harms — 5.1 fires less
  than 5, but not zero ; 5.2 unmeasured, kept in by the same
  precaution).
- Tier A ladder becomes `opus-4.8 → opus-4.7 → sonnet-5` (Fable and the
  Opus 5.x pair dropped).
- Tier B ladder becomes `opus-4.8 → opus-4.7 → sonnet-5` (Opus 5.5 and
  Opus 5 dropped ; 4.8 takes the primary slot). A* and B* are then
  identical.
- Tier C/D : `sonnet-5.5` is replaced by `sonnet-5` (C : `sonnet-5` →
  `opus-4.7` ; D : `haiku-4.5` → `sonnet-5`) ; `haiku-4.5` and
  `opus-4.7` are classifier-free already.
- Session tier is printed with a `*` suffix (`Tier A*`, `Tier B*`, …).
- Prepare-plan announces in the pre-question context : "classifier-
  sensitive framing detected — classifier-free ladder locked".

Fallback rule if unsure : lean toward *not* firing. The user picks
another option if the classifier bites — cheaper than losing Fable on
analytical RE.

## Tiers

| Tier | Role | Ladder (normal) | Ladder (`*`, gate fired) |
|---|---|---|---|
| **A** | Max reasoning | `fable` → `opus-5.5` → `opus-5` → `opus-4.8` → `opus-4.7` | `opus-4.8` → `opus-4.7` → `sonnet-5` |
| **B** | Default | `opus-5.5` → `opus-5` → `opus-4.8` → `opus-4.7` → `sonnet-5.5` → `sonnet-5` | `opus-4.8` → `opus-4.7` → `sonnet-5` |
| **C** | Specified execution | `sonnet-5.5` → `sonnet-5` → `opus-4.7` | `sonnet-5` → `opus-4.7` |
| **D** | Mechanical / sub-agents | `haiku-4.5` → `sonnet-5.5` → `sonnet-5` | `haiku-4.5` → `sonnet-5` |

`fable` resolves per the availability gate (`fable-5.2` from 2.1.322,
`fable-5.1` from 2.1.258, `fable-5` before) ; the other Fables are rank-5
matches, not ladder entries. `opus-5.5` resolves the same way and is simply absent below
2.1.280 ; `sonnet-5.5` likewise below 2.1.284 (the ladders already list
`sonnet-5` right behind it, so an absent 5.5 changes nothing else).
`opus-5.5`, `opus-5` and `opus-4.8` are adjacent in A and B
because they tie at rank 4 — running on any of them is a match for the
tier, and none triggers degraded mode. The `*` column drops the Opus 5.x
pair and hands the primary slot to `opus-4.8`.

## Base tier by session type

| Session type | Base tier |
|---|---|
| Architecture / approach decision | A |
| Exploratory / ambiguous code (unreproduced bug, unknown area) | A/B |
| Specified feature (clear DoD) | B |
| Migration | B risky / C mechanical |
| Tests-only | C |
| Doc | B prose / C reference |
| Ops / CI / deploy | B |
| Bulk mechanical (renames, codemod) | C (+ D fan-out) |
| Review / verification | B |
| Urgent hotfix (prod down) | B |
| Spike / throwaway POC | C |
| Dependency upgrade | C (B if major breaking) |
| Security (audit, vuln fix) | A/B |
| Perf (profiling + fix) | B |
| UI / CSS / visual integration | C (B if component architecture) |
| One-shot analysis script | C/D |
| Config / env / flags | C (B if prod) |
| Release / changelog / versioning | C |
| Bug fix (reproducible, scoped) | B/C |
| Refactor (behavior-preserving) | B (A if cross-cutting) |
| Third-party API integration | B |
| Data pipeline / ETL | B semantics / C plumbing |
| Observability | C (B if designing strategy) |
| Build tooling / dev-env | C (B if team-breaking) |
| CI failure diagnosis | B flaky / C named cause |
| Prompt / skill / agent engineering | B |
| CRUD endpoint on established patterns | C |
| Frontend architecture (store, routing, SSR) | B |
| SSR / hydration bug | B |
| Reverse proxy / TLS / Nginx | B prod / C local |
| Docker image / compose | C (B if prod pipeline) |
| Realtime (WebSocket / SSE) | B |
| Caching layer (Redis / HTTP) | B |
| Background jobs / queues / cron | B semantics / C wiring |
| DB query optimization / indexing | B |
| Rust ownership-heavy / unsafe / FFI | B (+1 → A for unsafe/FFI) |
| Package publishing | C |
| RE — analytical investigation | A |
| RE — port of a proven spec | B (+1 → A if contested) |
| RE — mechanical extraction | C (+ D fan-out) |

Rules :
- Unlisted → nearest row + modifiers ; nothing fits → B.
- Stack never sets the tier — work type does.

## Modifiers (±1, clamped A..D)

- **+1** if : ambiguity · hard to reverse (prod data, deploy, public
  schema/API) · prior failure at current tier · pivot session · no test
  harness.
- **−1** if all : mechanically verifiable DoD · bounded diff · repeats
  established pattern.

## Decision procedure (per session)

```
L. Local model running ?     → § Local models, skip 0-5
0. Availability gate         → drop absent models from every ladder
1. Session type              → base tier
2. Modifiers ±1              → final tier (clamped A..D)
3. Classifier framing gate   → `*` suffix + adjust ladder (tier A only)
4. Planning session ?        → Fable criteria (skip if gate fired)
5. Print : tier[*] + ladder + degraded directives if fallback likely
```

## Planning session — Fable if ≥1 criterion (gate NOT fired)

1. ≥3 sessions with dependencies.
2. Approach not settled.
3. Hidden-constraint domain (legacy, unknown codebase, RE analytical).
4. Re-plan after broken plan.
5. High error cost (schema, public API, irreversible migration).

None → Opus 5.5 (Opus 5 below 2.1.280). Gate fired → Opus 4.8 (Fable
and the Opus 5.x pair off).

## Degraded mode (tier A/B on a fallback model)

- Tighter literal spec (4.7 doesn't generalize intent).
- Split : explore/decide, then implement.
- Sonnet verification sub-agent before DoD.

## Sub-agents

| Delegated task | Model |
|---|---|
| Grep / localisation / inventory | Haiku |
| Multi-file read + synthesis | Haiku volume / Sonnet nuance |
| Independent verification / review | Sonnet (`sonnet-5.5`) |
| Parallel alternative attempt | Sonnet |
| Substantial isolated sub-impl | Sonnet |
| Final synthesis / decisions | never delegated |

Bash permissions don't propagate — pre-grant in `settings.local.json`.

## Local models

A model the system prompt names without `claude-` and without a Claude
family name (Fable, Opus, Sonnet, Haiku) is **local** : an Ollama model
reached through `claude-ll`, the devcontainer's local Ollama mode or the
model router. It is not ranked and sits in no ladder ; the procedure
skips every gate and tier and applies this profile. Measured on
`deepseek-v41-flash` (Ollama, context 131 072, Mac Studio) by the
mac-studio quality bench, 2026-12-03/04 ; another local model uses the
same rule until it is measured.

| Rule | Value | Measured |
|---|---|---|
| Context per session | **≤ 50k tokens** at its peak | Claude Code compacts at 97k–105k of 131 072 (2 min 20 – 4 min 50, once 17 min, then re-reads what it knew) ; every passing local session peaked at 16k–45k ; the real project cases ran past compaction and none finished |
| Time per session | **~15 min alone** | passing execution sessions 1–11 min, 8–55 turns ; real cases cut at 63–76 min with nothing written ; ×1.5 at 2 sessions sharing the machine, ×2.5 at 4, ×2.8 at 6 |
| Files to read | **named in the prompt** (`Files to read :`) | the real cases re-explored the codebase after each compaction, 20–30 min each time |
| Check | a test command in the DoD | — |
| Near ~80k tokens | commit what passes, write the state to LOG.md, stop | — |
| Reasoning | a session whose prompt says what to do (files, steps, test command) runs on **`<id>-nothink`** — the same model, reasoning off, a name the mac-studio gateway understands (`/model`, the model picker, `claude-ll --model`) ; a session that chooses an approach or explores, and `/prepare-plan`, run on `<id>` | thinking off : 9/9 execution tasks in about half the time, but 0/3 scaffolds ; effort low : 8/9, 2/3 scaffolds (3 runs per task) |
| Sub-agents | **none** | every sub-agent is the same local model on the same slots (`CLAUDE_CODE_SUBAGENT_MODEL` under `claude-ll`) ; none of the measured local sessions called one |

Why this profile and no ladder : on the version before it, the local
model argued with the « below ladder » gate dozens of times per
`/prepare-plan` run and classified itself three different ways in three
runs ; the scaffold took 19–29 min and peaked at 69k–93k tokens, at the
edge of compaction. For work that fits one local session, routing
through `/prepare-plan` measured no gain over a plain prompt.

Behind the model router, a local main session could still reach Claude
sub-agents ; this profile does not use that yet.

## Edge cases

- Mixed session → split ; if unavoidable, tier of most demanding sub-work.
- Retry after failure → one tier up, never same tier + same prompt.
- Between two tiers → higher early in plan, lower late + harnessed.
- Tight usage limits → degrade C→D first, never the pivot session.
