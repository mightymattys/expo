---
name: fire
description: Delegates substantial, well-specified implementation work in the background. Defaults to Codex CLI with a tier chosen by task shape (--tier overrides). Supports --worker grok|agy. Use for substantial spec-able work - features, refactors, migrations, or boilerplate; not small fixes or ambiguous design; never fire silently.
---

# Fire - hand the ticket to the expo

You are the head chef. The selected worker is your expo: a strong implementer with no memory
of this conversation, executing exactly one written ticket per run. Two rules fall
out of that: everything the worker needs goes on the ticket, and everything the run
produces lands on disk - the job dir, not this conversation, is the record of the
run.

## When to fire vs. cook it yourself

Fire when ALL of these hold:
- The task is implementation, not design - you already know what the end state looks like.
- It spans multiple files or is mechanical bulk work (refactors, renames, migrations, boilerplate, test scaffolding).
- You can state "done" as checkable criteria (tests pass, command output, types compile).

Cook it yourself when ANY of these hold:
- One-file or few-line surgical fix - keep it direct: a round-trip-overhead policy,
  not a measured cost inversion; no smaller task has been measured. The
  [one-word-label incident](../../CHANGELOG.md#0140---2026-08-20) keeps the rule operative.
- The approach is still ambiguous - resolve design questions first, then fire.
- The task depends on conversation context that can't be written into a ticket.

Delegation sends code to another vendor and spends their quota: if the user didn't
explicitly ask for it, propose it in one line rather than firing silently. Exception -
an autonomous routing policy in the user's CLAUDE.md pre-authorizes the delegation;
the one-line announcement then replaces the proposal: announce and fire.

Arguments: `[--tier sol|luna|astra] [--worker grok|agy] <task>`. Strip both flags
and their values from the task text. Codex is the first choice for every shape.
Grok and agy can be selected explicitly or through worker fallback; `--worker claude`
selects the [Claude worker](#claude-worker) directly.

## Preflight (all deterministic, run before writing the ticket)

First run the same session-scratchpad sweep that plating runs (step 6 below), to
heal jobs whose serve ended before its final sweep.

1. **Git repo with at least one commit** - `git rev-parse HEAD` succeeds. Codex refuses non-repos by default, and diff review needs a baseline. If not: tell the user to `git init` / make an initial commit first.
2. **Worker ready** - strip an explicit `--worker claude|grok|agy` from the task. For Claude, select a login as described under "Claude worker" below. For Codex, check `command -v codex` and `test -f ~/.codex/expo.config.toml`. The profile check is load-bearing: Codex **silently ignores a missing profile** (exit 0, runs under the user's own defaults - possibly no sandbox at all). For Grok, follow the version, auth text and MCP checks in [the worker contract](references/workers.md#grok).
   For [agy](references/workers.md#agy), select the model below first. Check
   `agy --version` (1.6.1 or later), `agy login --status` (exit 0), and
   `agy models` (the chosen ID). Use `cmp` against the plugin's guard, verify the
   enabled named hook and its command path in `hooks.json`, and require the
   installed guard's bypass denial as specified in the contract.

   If an explicitly chosen Grok or agy worker fails preflight, offer Codex at
   the tier selected by task shape. An explicit `--tier` wins, and Astra stays
   override-only. Under an autonomous routing policy in the user's CLAUDE.md,
   switch and announce the fallback in one line naming the failed check. Otherwise
   ask whether to fall back to Codex or stop and fix the worker (offer `/expo:mise`),
   naming the failed check. On a switch, run Codex preflight and use the plain Codex
   job format with `$JOB/account`, no `$JOB/worker`, and no ` worker=` tier suffix.
   After minting the job dir, write one line to `$JOB/fallback`:
   `from=<grok|agy> reason=<the failed check>`.

   Only a worker preflight failure triggers this fallback. Plate and report a
   started Grok or agy run using its failure signatures.

   If Codex fails preflight or a Codex run is classified `limit` after any account
   fallback in plating (Claude spillover; a second Codex login is not yet supported) found nothing
   to launch, offer the first
   eligible worker for the task's shape from the [fallback workers table](#fallback-workers)
   whose own preflight passes. Use its normal model pin. Under an autonomous
   routing policy, switch and announce in one line naming the worker, pin and
   failed check or limit. For Grok, say that commands have network access on macOS.
   Otherwise ask before switching. Run it as a normal Grok or agy job with a fresh
   job directory, `$JOB/worker`, and the ` worker=` tier suffix. Write
   `from=codex reason=<failed check or limit>` to `$JOB/fallback`.
   Allow at most one worker fallback hop per launch. Never go back to the worker
   that just failed. If Codex preflight fails and no fallback launches, report the
   failed check and offer `/expo:mise`.
3. **Job directory** - mint one per fire: `JOB=$(mktemp -d "$SCRATCHPAD/fire-<label>-XXXXXX")` (`$SCRATCHPAD` = your session scratchpad directory; substitute its absolute path); a short descriptive label is welcome. The `fire-` prefix is not optional: the sweep reads the stage from it, and a job dir without it never reaches the running tab. Then stamp its start: `date -u +%Y-%m-%dT%H:%M:%SZ > "$JOB/started"` and its repo from the same repo-root cwd: `git rev-parse --path-format=absolute --git-common-dir > "$JOB/git-common-dir"` - the ledger's `claude_tokens` window opens here. Never share ticket/result/log paths between jobs - fixed paths let concurrent or sequential runs clobber each other and serve a stale result as a fresh success.
4. **Snapshot the tree** - if `git status --porcelain` is non-empty, warn the user their uncommitted changes will share the tree with the worker's edits (suggest committing/stashing first). Either way save the baseline: `git diff --binary > "$JOB/pre-fire.patch"; git status --short > "$JOB/pre-fire.status"`. Also capture `git diff --cached --binary` and hashes of pre-existing untracked files for the limit comparison. Review the worker's delta against this baseline.

## Fallback workers

The order comes from the [worker benchmark](../../bench/WORKERS.md#fallback-eligibility).

| shape | eligible fallback workers |
| --- | --- |
| mechanical | `grok`, `agy` |
| standard | `agy`, `grok` |
| complex | `agy`, `grok` |

## Writing the ticket

Write the ticket to `$JOB/ticket.md` using the template in [references/ticket-template.md](references/ticket-template.md). The contract is XML-block-structured because Codex follows explicit contracts far better than prose requests:

- `<task>` - the concrete job, with enough repo context to orient a fresh agent.
- `<done_when>` - checkable success criteria. Declarative beats imperative: give success criteria, not step-by-step instructions.
- `<files>` - files/dirs to create or modify, and files/dirs NOT to touch. Without this, Codex will make assumptions.
- `<interfaces>` - exact signatures, types, or API shapes other code depends on.
- `<constraints>` - hard rules (no new dependencies, match existing patterns, etc.).
- `<verification>` - exact commands Codex must run before finishing (test, typecheck, lint).
- `<output_contract>` - what the final message must contain: what changed, what was verified with actual command output, what was left undone and why.
- `<follow_through>` - the default when routine questions come up: keep going, make the reasonable choice, record it; stop only on hard blockers.
- `<action_safety>` - stay narrow; no unrelated refactors; no deleting code it doesn't understand.

Repo-level standards (build commands, conventions, do-not-touch areas) belong in the repo's `AGENTS.md`, which Codex reads automatically on every run - don't duplicate them on the ticket. Run `/expo:mise` once per repo to set that up.

## Choosing the model tier

The GPT-6 tiers are chosen by task shape. You already classify every
task by shape to decide *whether* to fire - the same classification picks the tier,
for free. Astra is an explicit, override-only tier: its blend is twice the Opus 5.6
orchestrator's (see [prices](../receipts/references/prices.md)), and the Coding Agent
Index puts GPT-6.2 Astra at 53 against the previous chef, Opus 5.5, at 58
([AA](https://artificialanalysis.ai/agents/coding-agents)), so task shape must never select it.
The table presupposes the fire-vs-cook gate already passed: it decides who gets the
ticket, never whether to delegate.
First ask: is this mechanical work above the delegation floor - renames, boilerplate,
docs, formatting sweeps, or bulk edits? If yes, choose luna. If no, choose sol,
whether the remaining work is standard or complex. Consider an explicit override
only after this shape choice; astra remains override-only.

| `--tier` | Model | Effort | Task shape |
|---|---|---|---|
| `sol` | `gpt-6.2-sol` | high (`max` only for the very hardest) | the daily driver - standard spec-able features, bugfixes and test writing through architectural or multi-file work, parser-class work, security-sensitive changes; the default when unsure |
| `luna` | `gpt-6-luna` | medium | mechanical bulk above the delegation floor - renames, boilerplate, docs, formatting sweeps; one file or a few lines cooks directly |
| `astra` | `gpt-6.2-astra` | high | override-only, never chosen by task shape: long, messy, multi-step work with error recovery when explicitly requested |

Task shape never selects the Claude worker.

Override: `--tier sol|luna|astra` in the arguments (strip it from the task text); an
explicit tier wins over the shape heuristic. Never enable an `ultra` reasoning level
on a delegated background run when the chosen model offers it - it multiplies token
spend by design, with nobody watching.
After choosing and before firing, write `$JOB/tier`. The Codex first line must be exactly
`tier: <sol|luna|astra> shape=<mechanical|standard|complex> override=<yes|no>`.
Record the task's shape even when an explicit `--tier` overrides the chosen tier;
set `override=yes` only for an explicit override.
For Grok, pin `grok-4.7` at `high` effort (`medium` for mechanical work).
For agy, pin `gemini-4-hydrogen-high` or `gemini-4-hydrogen-medium` for mechanical
work. agy folds effort into the model ID. For either worker record the tier the
shape would select for Codex, with `override=no` and the suffix ` worker=grok`
or ` worker=agy`. `--tier` applies only to Codex.

For Codex, the chosen tier and effort ride the invocation as `-c` flags (CLI beats the profile
and `~/.codex/config.toml`). Always pin them. Dropping the pin does not mean "some
sensible default" - it inherits whatever the vendor currently defaults to, and that
moves without warning: Codex made `gpt-6-astra` its bundled default in 0.154, so an
unpinned run lands on the most expensive model, at whatever effort the user's config
happens to carry. The pin is what makes the announced tier true.

## Firing

Run from the repo root (workspace-write scopes writes to the working directory), in the background - never in the foreground, where the Bash timeout ceiling kills long runs. Tool-level backgrounding is the only backgrounding: the command itself must NOT contain `&`, `nohup`, or `disown`, or Claude Code will track a wrapper that exits immediately, fire a false completion notification, and leave the real worker orphaned.

For Grok, write `printf '%s\n' grok > "$JOB/worker"` and leave `$JOB/account`
absent. Launch the [Grok command](references/workers.md#grok) using tool-level
backgrounding. When it exits, extract the result:

```bash
tail -n 1 "$JOB/stream.jsonl" | jq -r 'select(.type=="result") | .result // empty' > "$JOB/result.md"
```

For agy, write `printf '%s\n' agy > "$JOB/worker"` and leave `$JOB/account`
absent. Launch the [agy command](references/workers.md#agy) with tool-level
backgrounding. When it exits, extract the result:

```bash
tail -n 1 "$JOB/stream.jsonl" | jq -r 'select(.event=="result") | .result.response // empty' > "$JOB/result.md"
```

For Codex, stamp the single login before launch: `printf '%s\n' default > "$JOB/account"`.

```
Bash (run_in_background: true), cwd = repo root:
env -u CODEX_API_KEY -u CODEX_ACCESS_TOKEN codex exec --profile expo \
  -c model=<model slug for the chosen tier, from fire's tier table> -c model_reasoning_effort=<effort> \
  --output-last-message "$JOB/result.md" \
  - < "$JOB/ticket.md" > "$JOB/job.log" 2>&1; echo $? > "$JOB/exit"
```

Notes on the invocation:
- `--profile expo` loads `~/.codex/expo.config.toml` (workspace-write sandbox, approvals never - it never pauses for input that will never arrive). The `-c model=... -c model_reasoning_effort=...` flags pin the tier chosen above (CLI beats the profile and `~/.codex/config.toml`). Never drop them: `--profile expo` layers over the base config without setting a model, so an unpinned run falls through to the vendor's current default, which Codex 0.154 changed to `gpt-6-astra`.
- `env -u CODEX_API_KEY -u CODEX_ACCESS_TOKEN` pins the run to the user's `codex login` (ChatGPT subscription) auth - those two are the only env vars that override it in `codex exec`, and if either is set the run silently bills per-token instead. (`OPENAI_API_KEY` is NOT read for auth by current Codex, and unsetting it would break custom providers that use it as their `env_key`.)
- Prompt goes via stdin (`- <`) to avoid shell-quoting damage to the ticket.

**For Codex, tell the user in one or two lines:** what was delegated and to which model and tier (the one you pinned on the invocation, e.g. `gpt-6.2-sol`; don't assert a model you didn't set), that it typically takes 5–20+ minutes at high reasoning effort, a paste-ready `tail -f "$JOB/job.log"` (absolute path) to watch it cook - warning that stray MCP transport noise early in the log is usually harmless, not the run failing - the ticket at `$JOB/ticket.md` for what was ordered, and that they can cancel anytime. Offer progress ticks (below) as a clause they can opt into by replying, not a blocking question.

**For Grok, announce before launch:** what is delegated to `grok-4.7` and its
pinned effort. Grok has network access on macOS, unlike Codex with the expo
profile. Suggest a branch or worktree. Give the absolute ticket and stream
paths, say the run can be cancelled, and offer progress ticks.

**For agy, announce before launch:** what is delegated and the pinned model ID.
Commands run in agy's Seatbelt sandbox, held by the expo guard hook, with network
access off for commands. Give the absolute ticket and stream paths, say the
run can be cancelled, and offer progress ticks.

### Claude worker

For direct selection or spillover, run
`python3 "${CLAUDE_PLUGIN_ROOT}/scripts/accounts.py" pick --worker claude --repo "$(git rev-parse --show-toplevel)"`.
Exit 0 gives the tab-separated label, config dir and model. Report exit 3 with
the eligibility reasons (or that no Claude logins are configured), and report
other errors without launching. For a direct run announce the task, label and
model before launch. Keep the ticket's `<action_safety>` "do not delegate" line.
Stamp `printf '%s\n' claude > "$JOB/worker"` and
`printf '%s\n' "$label" > "$JOB/account"`.

```
Bash (run_in_background: true), cwd = repo root:
env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN CLAUDE_CONFIG_DIR="<config_dir>" claude -p \
  --model <model> --setting-sources "" --permission-mode dontAsk \
  --allowedTools "Edit(./**)" \
  --settings '{"sandbox":{"enabled":true,"autoAllowBashIfSandboxed":true,"allowUnsandboxedCommands":false}}' \
  --output-format stream-json --verbose \
  < "$JOB/ticket.md" > "$JOB/stream.jsonl" 2> "$JOB/job.log"; echo $? > "$JOB/exit"
```

Use the literal account values with shell-safe quoting. For progress read
`$JOB/stream.jsonl`. On completion always run
`python3 "${CLAUDE_PLUGIN_ROOT}/scripts/accounts.py" classify --job "$JOB" > "$JOB/classify"`.
Require the first line of the stream to be a `system`/`init` event with
`apiKeySource: "none"`; otherwise fail the run. Extract the result with
`tail -n 1 "$JOB/stream.jsonl" | jq -eRr 'fromjson | select(.type == "result") | .result | strings'`.
Stage the output in a temporary file and move it to `$JOB/result.md` only if
extraction succeeds. A run is clean only with `ok`, the subscription init, and a
non-empty result. For `denied`, show the terminal `permission_denials` and report
that worker verification never ran. For `limit`, record the attempt and any
`resets_at=`, sweep the ledger, and repeat `pick --worker claude` with one
`--after` per Claude label tried in this stage, announcing and launching the
next login with the continuation handoff below and the original baseline, and
reporting the limit only when pick exits 3.
For `auth`, name the login and ask the user to run
`CLAUDE_CONFIG_DIR=<dir> claude auth login` in their terminal. For other failures,
show the diagnostic and log tail. A clean run proceeds through steps 2–6 below.

## While it cooks

Do NOT poll - polling loops against a running Codex job are the documented way to incinerate quota while producing nothing. Work on something else or end your turn; the backgrounded job re-invokes you when it exits. If you must watch for a condition, arm a single Monitor with an until-loop on `$JOB/job.log` matching terminal states (completion AND error signatures like `ERROR:`, `stream disconnected`), not a poll loop. For Grok and agy, watch `$JOB/exit` for completion.

A long run need not be a silent one. If the user opted into progress ticks (or serve turned them on), arm a self-paced wakeup loop - `/loop` with no interval, or whatever wakeup scheduler the harness offers - with the absolute `$JOB/job.log` path (`$JOB/stream.jsonl` for Grok and agy) in the armed prompt: a tick must not depend on conversation memory to find its log. Each tick, read the tail of the log and report ONE distilled line ("three files edited, tests running now"), then re-arm, pacing ticks a few minutes apart (under five, so each wakeup lands on a warm prompt cache). A tick that finds a terminal state says nothing and does not re-arm - completion re-invokes you regardless, and reporting the outcome, like plating, belongs to that turn. This is not the forbidden polling: it is bounded by the run, disarms itself, reads a local file, and never queries the worker. No wakeup facility? The `tail -f` handoff stands alone.

**If the user cancels:** kill the background task, then run `git status` + `git diff` - the workspace-write worker may have left a half-applied change. Show the user what's there and let them decide keep or revert.

## Plating - when the job exits

1. **Check the outcome before trusting the plate.** For a Claude job follow "Claude worker" above. For Grok or agy, extract the result as above and check the [Grok](references/workers.md#grok) or [agy](references/workers.md#agy) failure signatures. For agy, fail even with exit 0 and `SUCCESS` if stderr contains `jetski: no output produced` or `auto-denied`, the response is empty, or a `BypassSandbox: true` step reached `DONE`. On failure, report the stderr tail and last stream line verbatim when available. Skip the account classifier for Grok and agy. For Codex, if `$JOB/exit` is missing or non-zero, or `$JOB/result.md` is missing or empty, run `python3 "${CLAUDE_PLUGIN_ROOT}/scripts/accounts.py" classify --job "$JOB" > "$JOB/classify"` and act on its first line. Read the login label from `$JOB/account` (absent means `default`). Never present a missing result as a clean outcome. (MCP transport errors near the top of the log are usually harmless noise from the user's Codex-side MCP servers - the real signal is the last lines.)
   - `limit`: Ledger the attempt using the current skill's plating command and surface all ledger warnings. Run `python3 "${CLAUDE_PLUGIN_ROOT}/scripts/accounts.py" pick --worker codex --repo "$(git rev-parse --show-toplevel)" --after default`, passing one `--after` per label already tried in this stage. On exit 3 from Codex pick in fire (including serve's fire stage), try the Claude pick above. On success, compare the tree to the limited job's pre-fire baseline and announce exactly one line: `Codex login "default" hit its usage limit; spilling over to Claude login "<label>" (<model>)`, appending ` (continuation: N files changed)` if files changed. Launch in a fresh job dir with the same ticket. For a continuation append a `<prior_run>` block listing the changed files, stating that the prior run stopped on a usage limit and was not reviewed, and asking the worker to verify the partial work and finish. Keep a copy of the limited log as `$JOB/job.limit.log` in the old dir and use the original baseline to review the combined delta. Never automatically revert partial changes.
    - If no spillover is available, apply the worker fallback rule in preflight with `reason=limit`: on a switch, reuse the ticket, snapshot the current tree in the new job directory and review against the original baseline. If no fallback launches either, name the limited login, both picks' eligibility reasons when attempted, and the reset time if classify printed `resets_at=`. Offer to wait for reset or have the chef cook it. Report pick errors with the limit, and a returned second Codex login as unsupported. Never re-fire a limited attempt on the same login.
   - `auth`: Quote the matching line from the last 20 lines of `$JOB/job.log` verbatim (an HTTP 401 status, `401 Unauthorized`, or `Not logged in`). Name the login and ask the user to run `codex login` in their own terminal. Keep the same login.
   - `fail` (or any other verdict on a failed run): Show the log tail verbatim and offer one rerun or taking over yourself.
2. For Codex, glance at the log's opening banner: its `sandbox:` line is ground truth for what actually ran. If it isn't `workspace-write`, say so. For Claude, check the launch against the sandbox invocation above and review the stream for denials. For Grok, read `permissionMode` and `cwd` from the stream's init line and flag a mismatch with the invocation. For agy, check `init.permission_mode` and `init.cwd` from the init line: agy 1.6.1 reports `--mode accept-edits` as `request-review`, and `always-proceed` means permissions were skipped - flag that, a missing init, or a `cwd` other than the repo root.
3. Read `$JOB/result.md`, then compare the post-baseline changed file set (`git status`/`git diff` minus `$JOB/pre-fire.*`) to the ticket's `<files>` Touch list. Outside-list paths are unresolved until classified: paths confirmed as another session's concurrent edits must be named with the warning `concurrent edit detected - these changes are NOT part of this run's review` and excluded from the worker-attributed delta, while paths that are the worker's own out-of-scope changes must be reverted or explicitly flagged to the user before the run can be accepted. This is a path-level check: it cannot catch a concurrent session editing a file that *is* on the Touch list - those edits merge into the same file's diff and only the line-by-line read in step 4 will separate them, so treat a Touch-listed file that changed more than the ticket asked as suspect too. Review the worker's delta against the original pre-fire baseline to exclude the user's pre-existing edits.
4. Before reading the diff line by line, save the delta isolated against `$JOB/pre-fire.patch` as `$JOB/post-fire.patch`, then run `python3 "${CLAUDE_PLUGIN_ROOT}/scripts/diffscan.py" "$JOB/post-fire.patch"` and read its output first. Then review the diff carefully, line by line. Codex is a competent implementer that makes wrong assumptions without checking - that is exactly the failure mode you're here to catch.
5. Run the `<verification>` commands yourself. Codex's claims are not evidence; command output is.
6. Then either:
   - Accept - summarize what shipped and what you verified, plus the token usage
     from the log's closing summary when the log carries one (the `tokens used`
     block near the end of job.log when present, or input plus output tokens in
     the Claude result event) - quota spend is otherwise
     invisible to the user. Then add the job
     to the running tab with `python3 "${CLAUDE_PLUGIN_ROOT}/scripts/ledger-append.py" --run "$SCRATCHPAD" --session "${CLAUDE_CODE_SESSION_ID:-}"`. The ledger is
     the running tab; its worker and orchestration counts are measured from this job's
     artifacts and `$JOB/started`, and a run whose tokens cannot be read leaves no line. This
     write heals only while the job dirs survive; the next preflight sweep can recover
     jobs missed by a serve that ended early. For Grok and agy usage, read `tokens` and
     cache counts from the appender's row for this job (saved in `$JOB/.ledgered`).
   - Send ONE delta: a fresh fire (new `$JOB`, short ticket that states what the previous run got wrong, quotes the failing output, and scopes the fix). Keep the explicit `--worker` choice for Grok or agy. Do NOT use `codex exec resume` - resumed sessions rebuild config from the user's defaults, silently dropping the sandbox, and `--last` may grab a different session entirely. Fresh run + state on disk is the reliable path.

Cap follow-ups at two rounds. If it's still not right after two deltas, take over and finish it yourself - further debate has diminishing returns.

## If Codex is unavailable

If `codex` is missing, unauthenticated, or the profile doesn't exist (preflight step 2), say so. Offer the [worker fallback](#fallback-workers) when one is eligible, and `/expo:mise` either way - don't silently implement the task yourself without telling the user the delegation failed.
