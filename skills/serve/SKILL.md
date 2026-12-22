---
name: serve
description: Runs the whole line autonomously - implement via Codex, cross-review, fix confirmed findings, verify, report once at the end. Use when the user wants a task done end to end ("serve this", "just get it done"), or as the default for spec-able implementation when the routing policy is autonomous. Announces once; stops only for hard blockers.
---

# Serve - the whole line, one order

Serve is fire, taste, and refire composed into one autonomous pass. Each stage
follows its sibling skill exactly; serve adds only what connects them: a run state
file that outlives your context, and an autonomy contract that replaces the
per-stage conversation.

## Run state - the ticket on the rail

Before stage 1, sweep the session scratchpad to heal jobs whose serve ended before
its final sweep: `python3 "${CLAUDE_PLUGIN_ROOT}/scripts/ledger-append.py" --run "$SCRATCHPAD" --session "${CLAUDE_CODE_SESSION_ID:-}"`.
Then mint one run dir and its real clock stamp: `RUN=$(mktemp -d
"$SCRATCHPAD/serve-XXXXXX"); date -u +%Y-%m-%dT%H:%M:%SZ > "$RUN/started"`.
Each stage mints its job dir per its sibling skill, but inside `$RUN` (substitute
`$RUN` for `$SCRATCHPAD` in the sibling's mktemp) - even with a stale state file,
`ls "$RUN"` reconstructs the run. Keep `$RUN/state.md`, a few self-describing lines
rewritten in full at every stage transition:

```
task: <one line>
started: <contents of $RUN/started>
budget: 5
runs_used: 2 (fire, taste)
limits: 0
stage: taste plated; next: refire
tier: <sol | luna | astra>
worker: <codex | grok | agy | claude:label>
fallback: <from> - <failed check>
security: <yes | no>
baseline: <abs path to stage 1's pre-fire.patch>
findings: <abs path to taste's findings.md>
job: <abs path to the job dir currently cooking, if any>
```

Bump `runs_used` when a run is launched, not when it lands - a compaction while a
job is in flight must not un-spend the budget. The conversation is not the ledger of
this run; state.md is. After compaction, or on any doubt about the count, read it
before firing anything. (A `/clear` or session death mints a new scratchpad - serve
is a single-session promise and does not survive that; the working tree and job
dirs still hold the work.) Read `started:` from `$RUN/started`; never type it from
memory or estimate it.
If a Codex stage is classified `limit`, remove that launch from `runs_used` and record it
on `limits:`, for example `limits: 1 (fire: default, resets_at=<epoch>)`. Include
the reset time when available.

## Choosing the tier and worker

Arguments: `[--tier sol|luna|astra] [--worker grok|agy] [--security] <task>`.
If the arguments include `--security`, strip it from the task text, record
`security: yes` in `state.md`, and pass `--security` to taste; otherwise record
`security: no`.

Strip `--tier` and `--worker` and their values from the task text and pass them to
fire. Fire picks a Codex tier by task shape or honors an explicit `--tier`.
Record that Codex choice as `tier:` for refire, even when fire uses Grok or agy.
Carry any explicit `--tier` through to implementation follow-ups.
At each implementation launch, write the actual `worker:` from `$JOB/worker`
(absent means `codex`). If `$JOB/fallback` exists, record its source and failed
check as `fallback:` and preserve that line through state rewrites. Omit the line
until a fallback occurs. Any fire delta or refire uses the recorded `tier:` and
`worker:`, except that a Claude spillover (`claude:label`) records `worker:
claude:label` while its refire runs on Codex at the recorded tier.

Taste stays on Codex/sol. When taste reviews a Grok, agy or Claude implementation, report
it as cross-lineage. When it reviews a Codex implementation, report that taste
uses fresh context from the same lineage and Claude's validation supplies the
cross-model check.

## The pipeline

Before every stage, load its sibling skill with the Skill tool or a full read of
its SKILL.md; never run a stage from memory or an earlier serve in the same session.

1. **Fire** - per `/expo:fire`: preflight, ticket, backgrounded run, plating with
   your own verification. Before launching Codex, fire must leave `$JOB/tier` per its
   "Choosing the model tier" section, alongside `pre-fire.patch`. On each
   launch set `worker:` to `codex` or `claude:<label>` in state.md, and keep it through
   later stages. Record the first job's
   `pre-fire.patch` path as `baseline:` in
   state.md - later stages scope against it. When fire plates, rewrite state.md in
   full with its current `runs_used`, `worker:`, `baseline:`, `stage: fire plated; next: taste`,
   and no cooking `job:`; the stage is not finished until state.md says so. If plating fails verification, one delta
   round (it counts against the serve budget). The pipeline advances only on green
   verification: still red after the delta means fix it yourself if a surgical fix
   will do, otherwise stop and report honestly - tasting a known-broken
   implementation wastes the remaining budget.
2. **Taste** - per `/expo:taste` (with `--security` when state.md says
   `security: yes`): read-only cross-review scoped to the delta
   against the `baseline:` patch in state.md - the user's pre-existing WIP is not
   part of this order - then your validation pass; record the resulting
   `findings.md` path as `findings:`. When taste plates (or is skipped), rewrite
   state.md in full with the current `runs_used`, `findings:`, `stage: taste plated;
   next: refire`, and no cooking `job:`; the stage is not finished until state.md says
   so. Before any taste, run `accounts.py pick --worker codex --repo <repo root>`
   with `--after` for each Codex login already limited in this serve. On exit 3,
   including after a taste hits its limit, record `not reviewed: no Codex login available`
   for a first taste or `confirmation not run: no Codex login available` for a
   confirmation taste in state.md and the final report. Skip the remaining review
   and any pending refire, and advance to the final plate. With a login available, materialise
   `$JOB/scope.patch` exactly as taste does
   and count its added and deleted content lines with `grep -cE '^[+-][^+-]'`. Skip
   only when that count is smaller than this machine's
   `taste.smallest_hit_diff_lines` from `scripts/tab.sh`; with no measured value,
   never skip, and report the value read.
3. **Refire** - per `/expo:refire`: if the `findings:` file lists any CONFIRMED
   findings, one scoped fix run, then re-verify each finding at its cited location.
   When refire plates (or no findings need it), rewrite state.md in full with the
   current `runs_used`, `stage: refire plated; next: final plate`, and no cooking
   `job:`; the stage is not finished until state.md says so.
4. **Plate** - run the verification commands one final time, then rewrite state.md
   in full with `stage: plated; next: report` and no cooking `job:`; the stage is not
   finished until state.md says so.

Stage transitions inherit fire/refire's changed-files-vs-`<files>` concurrent-edit
check; outside-list paths are named, warned, and excluded from the stage delta.

## Autonomy contract

- Announce ONCE before stage 1: the task, the worker, model and tier, and that this is
  a full serve (typically 2-3 worker runs, expect 15-45 minutes at high reasoning
  effort). Then run the pipeline without asking anything between stages; a one-line
  tick as each stage completes ("fire plated, checks green - tasting now") keeps a
  long serve legible. No-asking is the contract, not silence. A worker preflight
  failure follows fire's fallback rule, announcement or question included.
- Progress ticks are on by default: while a worker runs, keep a self-paced wakeup
  loop armed per fire's "While it cooks" - one distilled line every few minutes from
  the running job's log or stream, disarmed the moment the run exits. Each tick reads
  `$RUN/state.md` (its `job:` line names the job dir to tail), not conversation
  memory, so ticks survive compaction. A serve asks for 15-45 unattended minutes;
  the ticks are what make that tolerable.
- Only interrupt the user for hard blockers: a `limit` with no available spillover or worker fallback (stop and
  report per [fire's failed-run plating rule](../fire/SKILL.md#plating---when-the-job-exits)),
  an auth error, verification still red after stage 1's delta (and any surgical
  fix of your own), a finding that survived its refire, or preflight failures.
- Every safety rule of the underlying skills still applies: background always (fire's
  backgrounding rule included - never nest `&`, `nohup`, or `disown` in the command),
  never poll, per-job dirs, outcome checks before trusting results, baseline-aware diffs.
- Budget: at most 5 worker runs including Claude spillover and worker fallbacks, excluding Codex attempts classified `limit` (fire, one delta if needed, taste, refire,
  confirmation taste). The count lives in `$RUN/state.md`, not in your context;
  other failed runs and retries count. While `scripts/tab.sh` reports fewer than 10
  confirmation tastes (`confirmation.n` absent or < 10), taste after every refire
  that leaves a slot, scoped to the refire's delta against its own pre-fire baseline
  and marked `pass=confirm`. Of the first 10, count fix-first with confirmed >= 1:
  at most 1 keeps confirmation optional; 3 or more makes it mandatory, reserving
  its slot. Exactly 2 means measure to 20 while slots allow: at most 2 of the first
  20 makes it optional, 6 or more mandatory; between those, keep measuring with
  slots available pending a decision. A retry eating the slot still drops
  confirmation; say so in the final report. Report its CONFIRMED findings as OPEN,
  never silently fix them. If the work is not done inside the budget,
  stop and report honestly where it stands; if what remains is goal-shaped (a check
  command that must pass), offer to continue as `/expo:simmer` rather than
  overrunning.

## The final report

Before writing the receipt, sweep the run into the running tab:
`python3 "${CLAUDE_PLUGIN_ROOT}/scripts/ledger-append.py" --run "$RUN" --session
"${CLAUDE_CODE_SESSION_ID:-}"`.
This write heals only while the job dirs survive; the next preflight sweep can recover
jobs missed by a serve that ended early.
Name every `ledger-append:` warning line (`tier not recorded`, `findings not recorded`,
`repo stamp missing`, `limited attempt not ledgered: no token summary`, etc.) in the
final report; do not let a piped tail hide it.

Then write the run's receipt to `.expo/receipts/` per
[../receipts/references/receipt-template.md](../receipts/references/receipt-template.md).
If the `limits:` count in `state.md` is above zero, every receipt line that carries the worker total (worker, cost, split, shareable summary) says `(lower bound)`, and the split drops "all measured".

One message: name that receipt's path, the worker and pinned model for each
implementation stage, any fallback and its failed check, what shipped (files, summary), what taste found (confirmed findings and
how the refire resolved them; refuted count), the verification output you ran
yourself, and anything OPEN. If fire and taste both came back clean, say so plainly - two
models in agreement, checks green, plate served.

When the verdict is verified, end the report with the receipt's shareable summary line.
Receipt numbers come from the job logs, your own verification, and the diff against
`baseline:` - a line you can't back with a measurement gets dropped, not guessed.

## When NOT to serve

- Ambiguous design work: resolve the approach first, then serve.
- Goal-loop work ("iterate until the benchmark improves"): that is `/expo:simmer`.
- When the user wants to review between stages: use fire, taste, refire individually.
