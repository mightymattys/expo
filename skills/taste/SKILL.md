---
name: taste
description: Cross-model code review - Codex reviews the diff read-only, then Claude validates every finding against the code before presenting it. Use when the user asks for a review, a second opinion, or a cross-model check. Offer it for large or risky diffs; invoke it directly only when the routing policy is autonomous.
---

# Taste - the chef tastes every plate before it leaves the kitchen

A reviewer from a different training lineage doesn't share your blind spots - cross-model review reliably catches edge-case bugs that self-review misses. But raw Codex findings over-flag, so nothing reaches the user unvalidated: the deliverable of a taste is the CONFIRMED set, written to disk where a refire can pick it up.

Taste runs only on Codex, so its review of a Claude-implemented change is cross-lineage.

If `codex` is missing or `~/.codex/expo.config.toml` doesn't exist, stop and offer `/expo:mise` (Codex silently ignores a missing profile - check with `test -f`, don't rely on an error).

## 1. Scope the diff

If the arguments include `--security`, strip it before treating the remaining words as
scope or focus. That selects the focused security pass below; otherwise run the normal
review. Offer the lens when the diff touches authentication, sessions or tokens,
payments, data storage or migrations, edge functions, or boundaries with third-party
APIs.

```bash
git status --short --untracked-files=all
git diff --shortstat && git diff --shortstat --cached
```

- Working-tree review (default): staged + unstaged + untracked count as reviewable.
- Branch review (user said "review this branch/PR"): scope with `git diff <base>...HEAD`.
- Post-fire review (a pre-fire baseline exists - inside `/expo:serve`, or tasting
  a fire's result on a tree that was dirty before the fire): the change under review
  is the delta since that baseline, never the whole tree. Scope the prompt to it -
  name the files the run touched, and point at the baseline patch for files that mix
  fired changes with prior WIP. Findings against pre-existing WIP would send a refire
  rewriting the user's own uncommitted work; say in the report that WIP was excluded.
- Empty scope → say there's nothing to review; don't run Codex on nothing.
- **Large diffs review shallow.** If the scope exceeds ~1,500 changed lines, split into per-area passes or agree a focus with the user - and say that's why.

## 2. Run the review - read-only, in the background

Mint a job dir (`JOB=$(mktemp -d "$SCRATCHPAD/taste-<label>-XXXXXX")`, where `$SCRATCHPAD` is your session scratchpad directory - substitute its absolute path); a short descriptive label is welcome. Stamp its start (`date -u +%Y-%m-%dT%H:%M:%SZ > "$JOB/started"` - the ledger's `claude_tokens` window) and its repo from the same repo-root cwd (`git rev-parse --path-format=absolute --git-common-dir > "$JOB/git-common-dir"`). Before running the reviewer, materialise the exact reviewed diff as `$JOB/scope.patch`: the post-fire delta against the baseline when one exists; otherwise the working tree, including untracked files via the temporary-index pattern used by the tree anchor below. Build the review prompt from [references/review-prompt.md](references/review-prompt.md), point its Scope at the absolute `$JOB/scope.patch`, and add any focus the user gave, then:

Before launch, stamp the single Codex login: `printf '%s\n' default > "$JOB/account"`.

```
Bash (run_in_background: true), cwd = repo root:
env -u CODEX_API_KEY -u CODEX_ACCESS_TOKEN codex exec --profile expo --sandbox read-only \
  -c model=gpt-6.2-sol -c model_reasoning_effort=high \
  --output-last-message "$JOB/result.md" \
  - < "$JOB/review-prompt.md" > "$JOB/job.log" 2>&1; echo $? > "$JOB/exit"
```

The `-c model` pin is what makes "taste stays on sol" true - reviewer strength beats
reviewer cost, regardless of which tier the fire ran on or what the user's config
defaults to. Never assert a reviewer model you didn't pin. Moving this pass to a
specialised model later changes this single `-c model=` pin, nothing else.

Same backgrounding rule as fire: do not put `&`, `nohup`, or `disown` inside the command, or the harness can report false completion while Codex is still running.

`--sandbox read-only` overrides the profile's workspace-write - CLI flags beat profile settings. The reviewer must not be able to "fix" anything; review and implementation stay separate roles.

Tell the user the review is running, that it can take several minutes on a real diff, and where the log lives. Do not poll while it runs.

With `--security`, append the Security prompt from the reference file inside `<task>`.
It is a focused pass, not a generic adversarial addendum.

## 3. Validate before presenting - this step is the point

If `$JOB/exit` is missing or non-zero, or `$JOB/result.md` is missing, empty, or has no `VERDICT:` line, the review failed. Apply [fire's failed-run plating rule](../fire/SKILL.md#plating---when-the-job-exits), including its classification and limit reporting, and end validation here for every verdict. Start any later review from scratch, with a fresh job. **Never present a missing or malformed review as "no findings - ship".**

Then, for EACH finding:

1. Open the cited file/line and check the claim against the actual code.
2. Label it CONFIRMED (you verified the failure scenario is real) or REFUTED (state why - guard exists upstream, dead path, intentional per repo conventions, wrong about the API).
3. Drop REFUTED findings from the main report; mention only their count - except a
   refuted blocker/major, which the report names with its refutation reason: a wrong
   refutation on a serious finding must be visible enough for the user to overrule.

Then write the CONFIRMED set to `$JOB/findings.md`. Its first line is exactly `taste: verdict=<ship|fix-first> confirmed=<int> refuted=<int> diff_lines=<int>` with optional trailing ` pass=<first|confirm>` (absent means `first`); a confirmation taste, run after refire and scoped to its delta, writes `pass=confirm`. `diff_lines` is the count of added and deleted content lines in `$JOB/scope.patch` (`grep -cE '^[+-][^+-]'`). A clean taste writes `confirmed=0`. The existing human-readable header (verdict, scope, refuted count, `tree:` anchor) follows unchanged, then one block per confirmed finding, ordinary or security, starting with exactly one header line: `<n>. [<severity>] [<class>] <path>:<line> - <one-sentence defect>` (severity: `blocker`, `major`, or `minor`; class: a short kebab-case defect tag such as `null-handling`, `auth`, or `test-gap`, reusing an existing tag where one fits; line: a number, range `12-30`, or comma-separated list of numbers and ranges like `205,255` or `247-248,336,356`; ` — ` is also accepted as the separator). The quoted evidence, prescribed fix, and continuation lines remain free-form below it. With `--security`, put validated security blocks in their own `## Security findings` section after those ordinary blocks, using the same block shape, and add `reviewed, not audited` to that section. After the confirmed blocks, keep the existing `## Refuted (audit trail - not refire input)` section: one line per refuted finding - severity, file:line, the claim, and why it fell. A REFUTED verdict is an unreviewed judgment call; persisting the reasoning is what makes it auditable later instead of dying with the session. Add a tree anchor to the header - `tree: $(git rev-parse --short HEAD)+$(idx=$(mktemp -u); GIT_INDEX_FILE=$idx git add -A && GIT_INDEX_FILE=$idx git write-tree | cut -c1-12)` (the temp-index write-tree makes untracked files count - a fire's newly created files are exactly what findings cite) - so a later refire can tell whether these file:line citations still describe the tree it is about to fire into. Write the file even when clean (`CONFIRMED: none`) so a clean taste is distinguishable from no taste. This file is the handoff to `/expo:refire` - validated once, carried on disk, never reconstructed from memory.

## 4. Report

Lead with the verdict (ship / fix first), then confirmed findings ordered by severity, each with file:line, the failure scenario in one sentence, and the fix. For a `--security` pass, say `Security review: reviewed, not audited.` in the report. Close with "N findings refuted on validation" if any, plus the run's token usage from the log's closing summary. Name the absolute `$JOB/findings.md` path in the report. Do not apply fixes unless the user asked for that - the deliverable of a review is the assessment. If the user wants the confirmed findings fixed, that is `/expo:refire`, and the findings file is its input.

Add the measured run to the running tab: `python3 "${CLAUDE_PLUGIN_ROOT}/scripts/ledger-append.py" --run "$SCRATCHPAD" --session "${CLAUDE_CODE_SESSION_ID:-}"`.

## Notes

- If OpenAI's official `codex` plugin is installed, `/codex:review` also exists. `/expo:taste` differs on purpose: pinned read-only sandbox, scale-calibrated prompt, and the mandatory validation pass that filters false positives.
- Two models agreeing after independent review is a strong ship signal; divergence means design a discriminating test, not a longer argument.
- Inside `/expo:serve`, taste runs as a pipeline stage the user ordered up front - deliberate, budgeted scope, not an unbounded stop-time or pre-commit review gate.
