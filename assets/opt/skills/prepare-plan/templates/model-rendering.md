# Model rendering — `{{model_line}}`, `{{model_line_short}}`, `{{tier_legend}}`, `{{subagents_block}}` — and the local profile

> Part of `/prepare-plan` — read on demand by the branch that renders this
> file. Substitute every `{{placeholder}}` before writing ; the skill's
> placeholder check enforces zero leftovers.

Always tier + full fallback ladder — never a bare model ID. `fable` is
written resolved (`fable-5.2`, `fable-5.1` or `fable-5`, per the availability gate),
and an absent model is never written at all. Three parts, in order :

1. The Model line (tier gets `*` if classifier gate fired) :

   ```
   > **Model : Tier B — opus-5.5** (fallback : opus-5 → opus-4.8 → opus-4.7 → sonnet-5.5 → sonnet-5). Run /model before pasting this prompt.
   ```

   or, gate fired :

   ```
   > **Model : Tier B* — opus-4.8** (fallback : opus-4.7 → sonnet-5, classifier-free set locked). Run /model before pasting this prompt.
   ```

2. For tiers **A/B only**, the degraded-mode sentence :

   ```
   > If running on a fallback model : keep the spec literal and explicit, and add an independent Sonnet sub-agent verification pass before the DoD.
   ```

3. For ALL tiers, the self-check gate block :

   ```
   **Model self-check (first action, before any work)** : check the model
   you are running on (named in your system prompt) against this
   session's tier.
   - Primary, rank-tied with it, or above : proceed silently.
     `opus-5.5`, `opus-5` and `opus-4.8` are rank-tied — any of them
     satisfies a tier A/B primary, whichever the Model line names ;
     likewise `sonnet-5.5` and `sonnet-5` for a tier C primary.
     **Exception — a tier marked `*`** : the rank tie is void there.
     `fable`, the Opus 5.x pair and `sonnet-5.5` are excluded by the classifier gate, not by
     rank ; on any of them, treat yourself as below the ladder.
   - In the fallback ladder, below the primary's rank : proceed,
     applying the degraded-mode directives.
   - Below the ladder : do NO work yet — ask via AskUserQuestion :
     (1) "I'll switch — /model <primary> now, then I reply 'go'"
         (Recommended) ;
     (2) "Continue anyway on <current model>" (degraded-mode directives
         apply).
     If (1) : end your turn telling the user to run /model <primary> and
     reply "go". On their next message, RE-RUN this self-check — /model
     applies to the next turns of the same session. Still below the
     ladder → ask again (the switch didn't happen). Never start work on
     the user's word alone ; the re-check is the proof.
     If work was already started below the ladder (missed gate), do NOT
     switch in place — fresh chat + /model + re-paste this prompt (it is
     self-contained).
   ```

## `{{model_line_short}}` and `{{tier_legend}}`

- `{{model_line_short}}` — one line, no /model sentence, no gate (for
  STATUS files) : `Tier B — opus-5.5 (fallback : opus-5 → opus-4.8 → opus-4.7 → sonnet-5.5 → sonnet-5)`.
  Add `*` after the tier letter if the classifier gate fired.
- `{{tier_legend}}` — one line per **distinct tier used** in the file
  (never all four unconditionally). If any listed tier carries `*`, add
  a final line explaining the marker :

  ```
  Model tiers used here :
  - **A*** = opus-4.8 (fallback : opus-4.7 → sonnet-5)
  - **B** = opus-5.5 (fallback : opus-5 → opus-4.8 → opus-4.7 → sonnet-5.5 → sonnet-5)
  - **C** = sonnet-5.5 (fallback : sonnet-5 → opus-4.7)
  - `*` suffix = classifier-sensitive session ; classifier-free set locked (Fable, the Opus 5.x pair and sonnet-5.5 dropped, opus-4.8 primary ; C reads `sonnet-5 (fallback : opus-4.7)`).
  ```

  The `*` explainer line appears **only if** at least one tier in the
  file uses it.

## `{{subagents_block}}` (shared by prompt-body and session templates)

```
Sub-agents :
- Exploration / localisation / inventory → fan-out of **Haiku** agents
  (never the main tier for grep work).
- Independent end-of-session verification → one **Sonnet** (`sonnet-5.5`) agent.
- Next-session prompt scaffolding → one **Opus** agent, regardless of
  this session's tier — a session prompt is a planning artifact. The
  main session reviews the draft against the filesystem, then links it.
- Synthesis and decisions stay in the main session — never delegated.
- Note : Bash permissions do not propagate to sub-agents — pre-grant in
  `settings.local.json` if the fan-out needs Bash.
```

## Local profile — the scaffolding session runs on a local model

When the model running `/prepare-plan` is **local** (not a Claude model —
[MODELS.md § Local models](../MODELS.md#local-models)), every prompt it
writes uses the renderings below **instead of** the three parts, the short
line, the legend line and the sub-agents block above. `<id>` is the model
id named in the system prompt, written as is. No tier, no ladder, no
degraded-mode sentence.

`<run-id>` is the name the session runs on, chosen per session
([MODELS.md § Local models](../MODELS.md#local-models), « Reasoning ») :
`<id>-nothink` (the same model, reasoning off) when the prompt already
says what to do — files, steps, a test command ; `<id>` when the session
must choose an approach, explore, or runs `/prepare-plan`. `<id>` itself
never carries `-nothink` : strip it if the running model's id does.

1. `{{model_line}}` — the Model line, then the self-check block :

   ```
   > **Model : local — <run-id>** (sized for a local model : ≤ 50k tokens of context, ~15 min alone — prepare-plan MODELS.md § Local models). Pick `<run-id>` in the model picker or with `/model <run-id>` ; from a terminal, `claude-ll --model <run-id>` (`LL_MODEL=<run-id> claude-ll` on the Mac Studio).

   **Model self-check (first action)** : this prompt is sized for the
   local model `<run-id>` — there is no ladder and nothing to ask. Any model
   may run it : proceed. On a model other than `<run-id>`, name it in this
   session's LOG entry. Local-profile directives :
   - Read the files listed under « Files to read » ; go beyond them only
     when one of them points there.
   - Work in small steps, each checked by the DoD's test command before
     the next.
   - When the conversation nears ~80k tokens (compaction at ~100k makes
     you re-read what you knew) : commit what passes, write the state to
     LOG.md (done, next step, files involved) and stop.
   ```

2. `{{model_line_short}}` : `local — <run-id>` ; the STATUS Model cell
   (`{{model_tier_cell}}`) : `local (<run-id>)`.

3. `{{tier_legend}}` — one line, alone :

   ```
   Model used here :
   - **local** = <id> (sessions sized per prepare-plan MODELS.md § Local models)
   ```

4. `{{subagents_block}}` :

   ```
   Sub-agents : none. Every sub-agent runs on this same local model and
   shares its slots — a fan-out slows the session instead of offloading it.
   - Exploration : read the files listed under « Files to read » yourself.
   - Verification : the DoD's test command, run in this session.
   - Next-session prompt : written by this session from `session.md`.
   ```
