# Changelog

expo is a fork of [sous-chef](https://github.com/tomascupr/sous-chef) by Tomas Cupr
(MIT). Versions before 0.6.0 are sous-chef history; the fork begins at 0.6.0.

## Unreleased

- **The release check runs on what ships.** `release.sh` ran `check.sh` before
  stamping the changelog, so 0.25.0 shipped three `docs/design.md` links to
  `#unreleased` that the stamp had just orphaned. The one full check now runs
  after the bump and stamp, and a failure restores both. `check.sh` asserts the
  order.

## 0.25.0 - 2026-12-22

- **Usage limits are recognised.** A Codex run cut off by its limit is classified as
  `limit` rather than a failure, carries `account` and `limited_attempts` in the
  ledger, and does not count against a serve's run budget.
- **Optional Claude spillover worker.** With a second Claude subscription listed in
  `~/.config/expo/accounts.json`, fire can move a limit-hit job to it. The worker runs
  sandboxed on a subscription login only, and repos whose settings could widen that
  sandbox are refused. The worker has run one real task; a switch triggered by a live Codex limit has not
  happened yet.
  [Design and probes](docs/plans/account-fallback.md).
- **The head chef is Claude Opus 5.6.** It lists at the same $4 input and $20 output per
  MTok as Opus 5.5, so the $12 blend, the astra override-only rationale and the Fable
  reference blend on receipts are unchanged. The Coding Agent Index figures quoted in
  the docs were measured on Opus 5.5 and still say so. The Opus 5.5 price row stays
  because existing ledger rows name it.
  [Claude Opus 5.6](https://platform.claude.com/docs/en/models/opus-5-6/overview).
- **Standard API prices re-verified on 2026-12-13.** All existing rates and both
  Daybreak alias targets held. GPT-6.3 Astra is now available in Codex at the same
  Standard API rates as GPT-6.2 Astra ($8 input and $40 output per MTok for short
  context, $16 and $60 for long context). Expo's override still pins GPT-6.2 Astra.
  [OpenAI pricing](https://developers.openai.com/api/docs/pricing),
  [GPT-6.3 Astra](https://developers.openai.com/api/docs/models/gpt-6.3-astra),
  [Claude pricing](https://platform.claude.com/docs/en/about-claude/pricing).
- **Native Grok worker.** expo calls Grok Build CLI ≥ 1.0.116 directly with
  `grok-4.7`. Six environment variables disable Claude agents, hooks, MCP
  servers, rules and skills, plus managed MCP servers. Project writes use
  `--sandbox workspace`. Commands have network access on macOS.
  [Multi-worker plan and live probes](docs/plans/multi-worker.md).
- **Native agy worker with a sandbox guard.** expo calls Antigravity CLI ≥ 1.6.1
  directly with `gemini-4-hydrogen-high` or `gemini-4-hydrogen-medium` for
  mechanical work. Its headless agent can retry blocked commands with
  `BypassSandbox`. The PreToolUse guard denies those retries to keep commands in
  Seatbelt. Mise installs the guard into `~/.gemini/config` with consent, and
  fire verifies it before launch. Whether agy reads `AGENTS.md` is unverified.
- **Worker selection across the pipeline.** Fire, serve, refire and simmer accept
  `--worker grok` or `--worker agy`. Serve records the worker, refire reuses a
  Grok or agy implementation worker, and simmer carries its worker across laps.
  Taste stays on Codex sol, giving Grok, agy and Claude implementations a
  cross-lineage review when Codex is available.
- **Evidence-gated worker fallback.** After a Codex limit, fire tries Claude
  spillover first. When no spillover is available, or Codex fails preflight, fire
  offers the first benchmark-eligible Grok or agy worker for the shape whose
  preflight passes. Second Codex login support is deferred. An explicit Grok or
  agy choice that fails preflight can switch to Codex. For switches between
  Codex and Grok or agy, autonomous routing switches and announces, manual
  routing asks, and `$JOB/fallback` records the reason. Grok and agy quota-limit
  messages are uncaptured, so limits are reported as failures without a switch.
  A real Codex fallback to either worker is still pending.
- **Worker benchmark.** 12 verified runs, one per worker per task, put Codex at
  the lowest estimated total cost on every shape in this sample. Codex remains
  the default. Fallback eligibility requires a verified, priced run on every
  task of the shape. Eligible workers are ordered by estimated total cost. The
  ledger reads Grok and agy usage from their streams on the same uncached input
  plus output basis as Codex, with cache reads recorded separately.
  [Worker benchmark](bench/WORKERS.md).
- **Gemini Hydrogen prices.** The price table adds `gemini-4-hydrogen` and its
  high and medium aliases at $1.50 input and $7.50 output per MTok. The output
  rate includes thinking tokens, which agy already counts in output.
  [Price table and sources](skills/receipts/references/prices.md).

## 0.24.1 - 2026-12-02 - the sol promotion ended

- **`gpt-5.6-sol` is back at list price.** Its promotion ended on November 30, 2026, and
  the pricing and model pages now list $5/$30 per MTok short-context and $10/$45 long,
  a $17.50 blend where the table carried $12
  ([pricing](https://developers.openai.com/api/docs/pricing),
  [model page](https://developers.openai.com/api/docs/models/gpt-5.6-sol)). No route uses
  it; the row and the `gpt-daybreak-blue-latest` alias row that follows it exist so older
  ledger rows stay priceable. Receipts already written keep their figures.
- **Every other row was re-verified on 2026-12-02 and none moved.** OpenAI lists nothing
  newer than the GPT-6.2 family and Anthropic nothing newer than Fable 5.2; Fable 5, 5.1
  and Opus 5 are still listed, so the $30 Fable reference stands. Both Daybreak aliases
  still map to the same snapshots.

## 0.24.0 - 2026-11-17 - sol and astra move to 6.2

- **The `sol` tier runs on `gpt-6.2-sol`.** fire, taste's reviewer pin, mise's
  suggested default, the profile comment and current examples follow it at the same
  $2/$10 list price and $6 blend; `luna` stays `gpt-6-luna`
  ([pricing](https://developers.openai.com/api/docs/pricing)). The unchanged 272000
  context-window pin keeps requests in the short-context band
  ([model rule](https://developers.openai.com/api/docs/models/gpt-6.2-sol)).
- **Astra moves to `gpt-6.2-astra` and stays override-only.** Its $8/$40 list price
  blends at $24, twice the Opus 5.5 chef's unchanged $12
  ([OpenAI](https://developers.openai.com/api/docs/pricing),
  [Anthropic](https://platform.claude.com/docs/en/about-claude/pricing)). The Coding
  Agent Index v2.1 adds a measured reason: Codex + GPT-6.2 Astra (max) scores 53
  against Claude Code + Opus 5.5 (max) at 58
  ([AA, read 2026-11-17](https://artificialanalysis.ai/agents/coding-agents)). The tier
  table no longer attributes the old Astra's Terminal-Bench score to the new model.
- **Every price row was re-verified on 2026-11-17.** Both tables add `gpt-6.2-sol`,
  `gpt-6.2-astra` and `gpt-6.1-terra` (blends $6, $24 and $3); terra is receipt
  coverage only. GPT-5.6 Sol's promotion now ends November 30, 2026
  ([pricing](https://developers.openai.com/api/docs/pricing)). All existing rates,
  the deprecated Daybreak alias targets and historical ledger rows stay unchanged
  ([price table and sources](skills/receipts/references/prices.md)); the benchmark
  report is regenerated with the new verification date.
- **Fable 5.2 does not lower the reference blend.** Its $8/$40 price was considered;
  Fable 5 and 5.1 are still served at $10/$50
  ([Anthropic](https://platform.claude.com/docs/en/about-claude/pricing)). The $30
  reference remains the most expensive orchestrator the kitchen can run: lowering it
  would inflate the equal-volume delta, the error direction that flatters expo.

## 0.23.2 - 2026-10-21 - the stages are loaded, not remembered

An audit of every job dir since 0.23.0, done twice on 2026-10-21, found that the data
#28 and #29 collect was leaking in three places.

- **Serve stages no longer run from memory (#33).** Two aggro sessions loaded serve
  0.23.1 but never loaded taste again after 2026-10-12. They reviewed on `gpt-6-sol`
  in the pre-0.22 format, so 13 confirmed findings were recorded as 0 and their
  confirmation tastes counted as first passes. A melveo-dashboard session wrote all 14
  of its findings.md files ad hoc, with no outcome line, and stamped no job's repo.
  serve now loads each stage's sibling skill before running it, every time.
  ledger-append warns when a taste ran on a model other than the reviewer pin, read
  from taste/SKILL.md itself, and when a job lacks its repo stamp. serve's report must
  name every `ledger-append:` warning.
- **Jobs from a serve that ended early are healed (#34).** In one melveo-app session,
  7 of 10 serves since 2026-10-17 ended without the final sweep, which left 16 job
  dirs out of the ledger. fire's preflight and serve's start now sweep the whole
  session scratchpad first. The sweep is idempotent, so it costs nothing on a clean
  session. The orphaned dirs found by the audit were swept by hand.
- **Mixed line lists parse (#35).** `path:247-248,336,356` was rejected, and the count
  gate then dropped that taste's findings.
- **Prices re-verified on 2026-10-21; none moved.** OpenAI's pricing page no longer
  lists long-context rates at all, so that table now cites each model page's 2x / 1.5x
  rule above 272K. The Daybreak aliases were checked on their pages.

## 0.23.1 - 2026-10-12 - prices held, the readme caught up

- **Prices re-verified on 2026-10-12; none moved.** OpenAI's pricing page no longer
  lists `gpt-6-sol`, `gpt-5.6-terra` or `gpt-5.6-luna`. Their model pages still state
  the same prices and the same 2x input / 1.5x output rule above 272K, so those rows
  now cite the model pages. The Daybreak aliases were opened again: still
  `gpt-5.6-sol` and `gpt-5.6-cyber`, still deprecated. Claude prices are unchanged.
- **The README covers what 0.22 and 0.23 added:** the findings ledger and
  `tab.sh --findings`, the confirmation-taste measurement, and `findings.jsonl`
  in the uninstall list.

## 0.23.0 - 2026-10-12 - whether a fix holds is measured

- **Whether a refire's fix holds is now measured (#29).** serve's confirmation taste
  was optional and the first thing dropped, and no ledger row said whether a taste was
  one. So nobody knew whether refires introduce new defects. A taste's outcome line now
  takes an optional ` pass=<first|confirm>` (absent means first), and ledger-append
  records `pass` on taste rows. `tab.sh` reports a `confirmation` count and
  `fix_first` count. Confirmation passes stay out of the hit rate and out of
  `smallest_hit_diff_lines`, which drive serve's skip rule and measure first-pass
  review only. While fewer than 10 confirmation tastes exist, serve runs one after
  every refire that leaves a budget slot. The rule is fixed before the data, in
  serve/SKILL.md and design.md: at most 1 of the first 10 fix-first with a confirmed
  finding keeps it optional, and 3 or more make it mandatory. Exactly 2 extends the
  window to 20. A confirmation taste's findings are reported as open, never silently
  fixed. Mutation-proved: recording every pass as first, and letting confirm rows
  into the skip threshold, both fail check.sh.

## 0.22.0 - 2026-10-12 - what taste finds is kept

- **What taste finds is kept (#28).** 45 tastes since 2026-09-22 confirmed 145
  findings, but each `findings.md` lived in a scratchpad the OS clears, and only one
  survived. Every confirmed finding now opens with one fixed header line,
  `<n>. [<severity>] [<class>] <path>:<line> - <defect>`, where class is a short
  kebab-case tag the chef picks. When `ledger-append.py` records a taste, it also
  appends one line per confirmed finding to `findings.jsonl` next to the ledger
  (`~/.expo/findings.jsonl`). It fails closed: if the parsed headers do not match
  `confirmed=`, it writes nothing and prints `findings not recorded`, and serve's
  report must name that line. Reads are bounded, and headers quoted inside code
  fences don't count. `tab.sh --findings` shows the classes per repo by count, with
  a severity split. Tests write only next to a temporary `--ledger`; one check
  proves the real home path is never touched. The serve that built this was tasted
  on itself: 3 confirmed findings (fenced headers passing the count gate, a greedy
  path capture, a masked pipeline exit status), all fixed with mutation-proved
  checks. Those three are the first lines in the new file.

## 0.21.3 - 2026-10-11 - the repo is stamped at mint

- **The ledger names the repo even after a worktree is gone (#26).** Five runs on
  2026-10-06 and 2026-10-07 were filed under worktree directory names (`wt-a1`,
  `wt-224p`, ...) instead of `melveo-dashboard`. The session had removed those
  worktrees before the sweep, and the sweep fell back to the directory name when it
  could not resolve a missing path. fire, taste, refire and simmer now write
  `$JOB/git-common-dir` next to `$JOB/started` while the tree still exists, and
  `ledger-append.py` names the repo from that file first. A missing file behaves as
  before. A malformed one is reported (`repo stamp ignored:`) and also falls back.
  check.sh builds a real worktree, removes it and runs the sweep. The stamped job
  must name the main repo, and an unstamped control must still get the worktree name.
  Mutation-proved: ignoring the stamp and an unbuildable fixture both fail the check.
  Rows already in the ledger keep their names.

## 0.21.2 - 2026-10-10 - the alias pages, not the price page

- **The Daybreak alias rows cite where the mapping now lives.** The 2026-10-10
  re-verification changed no price. OpenAI's pricing page no longer names
  `gpt-daybreak-blue-latest` or `gpt-daybreak-red-latest`, yet prices.md cited that
  page as the source of both mappings. Each alias's own model page states its target:
  blue still points to `gpt-5.6-sol` and red to `gpt-5.6-cyber`. Both pages now also
  mark the alias as deprecated, so those pages are now the cited mapping source and the
  rows record the deprecation. 0.21.0 stamped both mappings "as of 2026-10-06" without
  opening the alias pages. The mappings turned out to hold, but that stamp did not
  come from a check. Claude Haiku 5.5 is new on Anthropic's price list but gets no
  row, because nothing in expo runs or prices it.

## 0.21.1 - 2026-10-06 - resume only a real release

- **release.sh resumes only a real release.** After a PR merged, a clean checkout of
  origin/main still had its install behind HEAD, so release.sh took the resume branch
  for an interrupted release. It printed "resuming: refreshing install", refreshed the
  plugin to the version already installed and stopped, although nothing had been
  released (seen while shipping 0.21.0). The resume branch now requires HEAD to be a
  release commit, which is the same test the push-resume branch already used. Anything
  else reports "nothing to release". check.sh builds a real origin and a stale install
  and checks both cases: a release commit still resumes, and a merged feature commit
  does not. Mutation-proved: putting the old condition back fails the check.

## 0.21.0 - 2026-10-06 - sol runs on gpt-6.1-sol

- **The `sol` tier runs on `gpt-6.1-sol` (#21).** OpenAI released it on 2026-09-29 at
  the same list price as `gpt-6-sol`: $2 in and $10 out per MTok, a $6 blend, with the
  same 272K long-context rule. Codex's model page now lists it in place of `gpt-6-sol`.
  fire's tier table, taste's reviewer pin, mise's suggested default, the codex profile
  comment and the README follow it, and check.sh guards the new taste pin.
  prices.md adds both rows and keeps the `gpt-6-sol` rows, because existing ledger rows
  name that model. Every price row was re-verified on 2026-10-06, and nothing else moved.
- **Serve no longer loses fire's tier record (#22).** On 2026-10-05 a serve read
  fire's skill only in part, never wrote `$JOB/tier`, and its fire row in the ledger
  lost its tier. Serve's fire stage now names `$JOB/tier` next to `pre-fire.patch`, and
  check.sh fails if it stops doing so (mutation-proved). A `tier not recorded` line from
  the ledger sweep must be named in serve's final report instead of disappearing into a
  piped tail.

## 0.20.2 - 2026-09-29 - a bound is per job

- **A receipt's "lower bound" is judged per job, not per serve.** prices.md bounds
  long-context exposure by one Codex job's total: a job under 272,000 tokens cannot
  contain a request over the threshold. The receipt template summed a serve's jobs
  instead, so the #8 serve - four jobs of 48k to 145k tokens, 323k combined - was
  labelled a lower bound although its price was exact. Both files now say per job. The
  receipt already written keeps its label, because receipts are not corrected
  retroactively.

## 0.20.1 - 2026-09-29 - two questions the ledger answered

- **Review stays on every diff it runs on (#13).** Across the 13 reviews recorded since
  0.17.0, 10 returned fix-first, and validation held 33 findings as confirmed against 6
  refuted, 85%. The size half of #13 was already answered: serve skips review below the
  smallest diff that ever produced a confirmed finding, 195 lines on 2026-09-29, and
  every recorded review sits at or above it. No mechanical, luna-routed fire has a
  recorded review yet, so the rule for that split is fixed in advance in design.md: a
  lighter review only if at most 1 of its first 10 reviews returns fix-first.
- **Skill bodies are not trimmed (#14).** fire's SKILL.md is about 3,800 tokens by a
  chars/4 estimate, about 8% of a median fire's orchestration of 45,000 tokens across
  83 measured fires, so a tenth off saves under 1% of a fire. A cut large enough to
  matter would remove rules that each have a recorded cause, and simmer ran once across
  every recorded run. Measured, then left alone.

## 0.20.0 - 2026-09-29 - one knife on the line

- **Claude worker routes retired.** Removed `--with sonnet` and `--with opus` after
  266 ledger runs used neither route and the required headless credential remained
  unset ([#8](https://github.com/mightymattys/expo/issues/8)). Codex remains the
  implementation worker; the benchmark's direct `claude -p` arm remains available.
- **`gpt-6-luna` can do the work luna is routed.** Benchmark task 03, the mechanical
  rename, ran on `gpt-6-luna` at medium effort in a clean copy of the fixture and passed
  both check commands on an independent re-run: twelve tests before and after, zero
  remaining `label` matches, and every edited test line a pure rename, with eighteen
  assertions before and after. Worker tokens 27,557 in 45s, against `gpt-5.6-luna`'s
  24,217 in 67s on the same task. Every piece of evidence for luna had come from the
  retired 5.6 model; this is the first on the model routing actually uses. It is a
  spot check, not a benchmark row - no direct arm ran, so it carries no cost delta, and
  it stays out of `bench/results.jsonl`.
- **`check.sh` no longer hangs inside Codex's sandbox.** `claude plugin validate` takes
  about a second, but with no network it hung indefinitely, and one fire on this repo
  ran for 2h49m before its worker stripped `claude` from PATH. The call is now bounded
  at 30 seconds. A timeout is a skipped check, never a pass: it warns locally, where CI
  runs it again, and fails on CI. Proved in four cases - hang locally, hang on CI, an
  invalid manifest, the real CLI.
- **Worktree runs are recorded under their repo.** The ledger named a run after its
  working directory, and a worktree's directory is named for the session that made it,
  so each session scattered one repo's rows under a new name. It now names the repo
  after the directory holding the shared `.git`, falling back to the old basename for
  anything else. A new test builds a real repo and worktree; it fails if the name
  regresses and if the worktree cannot be built. Two rows already written under a
  worktree name stay as recorded: the ledger is append-only.
- **`release.sh` runs from a worktree.** It refused anything but `main`, which cannot
  be checked out twice, so the last two releases were run by hand. It now also accepts
  a checkout whose HEAD is exactly `origin/main`, or that plus the one release commit a
  resumed run is pushing, and pushes `HEAD:main`. A branch carrying anything main lacks
  is still refused, as is a HEAD behind main - both proved. Its co-author trailer names
  no model by default, after the hardcoded one went stale in two consecutive releases;
  `EXPO_CO_AUTHOR` names one, and a new invariant fails if a model name is hardcoded
  again.

## 0.19.0 - 2026-09-29 - the ledger learns why

- Fire asks whether work is mechanical before choosing its Codex tier, records the
  decision in the job dir, and adds valid tier, shape, and override fields to fire
  ledger rows with a reason when the record is missing or malformed. The parser checks
  syntax only and deliberately records a policy mismatch such as `sol` for mechanical
  work as declared: that mismatch is the misroute #11 exists to count, and rejecting it
  would make it look like a missing record. Review flagged this as a defect; it was
  refuted, and the comment above `TIER_RE` now says why.
- **The Sonnet worker is Claude Sonnet 5.5.** `claude-sonnet-5-5` shipped on 2026-09-28
  at $2/$10, the same list price as the Sonnet 5 it replaces, which the vendor now lists
  as legacy. `--with sonnet` routes there. The Sonnet 5 row left the price table rather
  than staying as a legacy row the way Opus 5 did: Opus 5 is still named on ledger and
  benchmark rows, while nothing on disk ever priced Sonnet 5, because the Claude worker
  routes have never produced a ledger row (#8).
- **Every price re-verified on 2026-09-29, and none had moved.** All five Claude rows,
  all seven GPT rows, the long-context rates and the 272K threshold sentence on both
  GPT-6 model pages, the daybreak alias mappings, and the sol promotion's end date. No
  OpenAI model newer than the GPT-6 family exists.

## 0.18.0 - 2026-09-23 - the chef changes, the floor does not

- **The flow diagram names one worker: GPT-6.** The box had been carrying the whole
  roster (`GPT-6 sol/luna, Sonnet 5, or Opus 5.5`), which is the tier table's job, not a
  diagram's. The README's worker badge collapsed the same way. The Claude subscription
  routes are unchanged and still documented in the body and in worker-routes.md - they
  simply stopped being advertised in a picture whose point is the handoff, not the menu.

- **The head chef is Claude Opus 5.5.** The docs had said Fable 5 orchestrates while
  every one of the eight measured benchmark rows recorded `orchestrator:
  claude-opus-5`, so this also closes a gap between the claim and the evidence. Astra's
  override-only rationale had to be restated rather than carried over: it rested on
  astra's $30 blend *matching* the Fable orchestrator's, and against a $12 Opus 5.5 chef
  astra now costs 2.5x, which makes the same conclusion follow from a wider margin. No
  Coding Agent Index figure for Opus 5.5 was published as of 2026-09-22, so the price gap
  carries that argument alone now, and the old three-way-tie citation is kept as history
  rather than restated about a model it never measured. `--with opus` is no longer
  described as the premium worker: it runs the chef's own model headless, which is a
  second pair of keyless hands and not a capability step up. The vendor's escalation
  above Opus 5.5 is Fable, for which expo exposes no worker route.
- **The receipt's reference blend deliberately did not move.** Orchestration is still
  priced at Fable's $30, not the chef's $12. The reference is the most expensive
  orchestrator the kitchen can run, not the one it usually runs: pricing orchestration
  high overstates the all-in and understates the equal-volume delta, which is what makes
  that delta a floor. Repricing it at Opus 5.5 would have shrunk the all-in and inflated
  the delta - the one error direction that flatters expo - so "update everything to the
  new chef" stops deliberately at this line, and the files now say why.

- **Fire's tier table moved to GPT-6 and lost terra.** `gpt-6-sol` lists at $2/$10
  against `gpt-5.6-sol`'s $4/$20, and undercuts `gpt-5.6-terra`'s $2/$12 on output too;
  `gpt-6-luna` lists at $0.10/$0.50 against $0.20/$1.20. A middle tier cheaper than
  neither neighbour has no shape left to own, so terra retired and sol absorbed the
  daily-driver role. taste's pin follows to `gpt-6-sol`; the 272,000 context pin is
  unchanged, because the gpt-6-sol page states the same threshold verbatim. The
  GPT-5.6 price rows stay: `gpt-daybreak-blue-latest` aliases `gpt-5.6-sol`, and the
  checked-in benchmark measured terra and luna, so dropping them would make committed
  evidence unpriceable. The tier-vocabulary invariant now also fails when a retired
  name reappears, proved in both directions by mutation. Stated plainly because the
  repo's bar is sources, not vendor copy: the prices are verified, but the capability
  ordering behind the shape column is OpenAI's own positioning - no independent
  benchmark covering the GPT-6 worker tiers was found on 2026-09-22, where the old
  table could cite the Coding Agent Index. `docs/expo-flow.png` was redrawn for the
  new names and now has a source: `docs/expo-flow.html`, rendered with headless
  Chrome (the title's colour emoji renders as a blank box under librsvg). The diagram
  had no source at all before, which is how its worker box came to omit Opus entirely
  while the README's alt text claimed otherwise; the alt text is back in step.
- **The premium Claude worker is Claude Opus 5.5.** Opus 5.5 (`claude-opus-5-5`) shipped
  at $4/$20 per MTok against the $5/$25 of the Opus 5 it replaces, and the vendor now
  names it the starting model for long-running agentic coding, with Fable reserved for
  work where Opus 5.5 at higher effort still falls short. `--with opus` routes there;
  every price row was re-verified against both vendors' pages the same day and none had
  drifted. The Opus 5 row stays in the table because it still orchestrates and appears
  as `orchestrator` on existing ledger rows - removing it would have made the checked-in
  benchmark unpriceable. The SWE-bench Pro comparison that justified Opus 5 is gone
  rather than transferred: it measured Opus 5, and no equivalent independent figure for
  Opus 5.5 was found.

- **`check.sh` validates link fragments against target headings.** The relative-link
  sweep proved only that the file existed; `docs/design.md` briefly shipped
  `../CHANGELOG.md#0170`, an anchor no heading slugs to, and the check passed. A new
  invariant computes GitHub heading slugs for every target of a fragment link across
  `skills/`, `docs/`, `templates/`, README, CHANGELOG and AGENTS and fails on any
  fragment that matches none. It also fails on its own inability to check - an
  unreadable source or target, or a scan that finds zero fragment links - rather than
  printing ok while checking nothing.

## 0.17.0 - 2026-09-14 - the kitchen measures itself

- **The shipped profile pins `model_context_window = 272000`.** That is the vendor's own
  default window for every GPT-5.6 and GPT-6 tier and exactly the threshold above which a
  request bills at 2x input and 1.5x output. `--profile` layers over the user's config, so
  a larger window there used to flow into delegated runs - and did: 18 of the first 104
  fire runs crossed 272,000 under a `model_context_window = 1000000` in the user config,
  and 25% of all worker volume sat where a receipt can only state a lower bound. The
  profile now wins that layering; the cost is earlier compaction on very large tasks. A
  new invariant reads both numbers from their files, so a threshold edit in prices.md
  that leaves the profile behind fails. Re-run `/expo:mise` to refresh an older install.
- **Worker rules moved from tickets into `AGENTS.md`** - the repo's and the template
  `/expo:mise` scaffolds into user repos. Two runs in one week optimised for "done" over
  "honest": one taught the benchmark invariant to ignore dates rather than report that
  its ticket contradicted itself; another ran `check.sh` with the link sweep skipped and
  PATH stripped and reported it green. The rules every Codex run now reads: never weaken
  a check to pass it - the conflict is the finding; report verification as it actually
  ran; and a new invariant must fail on its own inability to check, not only on a
  violation. The rule fired on its first outing: the very next ticket carried a
  contradiction of its own (a dollar figure requested where dollars are forbidden), and
  the worker stopped and reported it under OPEN instead of picking a side - one sol run
  spent on zero files changed, which is the cheap outcome.
- `check.sh --quiet` (or `QUIET=1`) prints only FAIL and warn lines plus a summary with
  counts. The ok lines are the same 100+ every run, and a head chef re-reading them on
  every verification was paying orchestration tokens - 36% of all-in to date - for
  nothing. FAIL and warn are never suppressed.
- **Taste outcomes reach the ledger.** Cross-review has cost 86 runs, 11.8M worker tokens
  and 2.2M orchestration tokens - about a third of everything spent - with its hit rate
  unknown, so serve's "skip taste only if the diff is trivial" had no measured meaning of
  trivial. taste now writes one machine line first in `findings.md`
  (`taste: verdict=… confirmed=… refuted=… diff_lines=…`); `ledger-append.py` parses
  exactly that line, bounded and anchored, for taste jobs only, and a missing or malformed
  line leaves the row without the fields rather than with zeros - absence stays
  distinguishable from a clean taste. `tab.sh` reports the hit rate, the smallest diff on
  which a taste has ever confirmed a finding, and four size buckets; serve's skip rule now
  reads that floor and never skips without one. Cross-review caught the unit bug before it
  shipped: `diff_lines` was counted from `git diff --numstat`, which cannot see the untracked
  files a fire creates, so the change most worth reviewing would have measured as zero.
  Both sides now count the same artifact - the `scope.patch` taste hands its reviewer.
- Three claims the README made without evidence now say so in place: `simmer` has run
  once, single lap, so its multi-lap paths are written and checked but not yet exercised;
  the Claude worker routes have verified preflight but no ticket run end to end
  ([#8](https://github.com/mightymattys/expo/issues/8)); and the 1.99x benchmark is four
  tasks on one fixture - evidence for that fixture, not a promise for yours.

## 0.16.0 - 2026-09-14 - astra becomes a choice, and never an accident

- **`gpt-6-astra` is a worker tier**, reachable only as `--tier astra`. The task-shape
  heuristic never selects it: its 50/50 blend equals the orchestrator model's, and the
  independent Artificial Analysis Coding Agent Index calls Fable 5, Fable 5.1 and astra an
  effectively three-way tie (68.1 / 67.2 / 67.0), so a shape-default would delegate at the
  orchestrator's own price for no measured gain. Where the evidence does favour it is
  OpenAI-published Terminal-Bench 4.0 - 57.7 against sol's 37.3 - the long, messy,
  multi-step shape, not the one-ticket shape. sol, terra and luna are unchanged.
- Adding a fourth tier first required deleting a latent bug: fire and simmer built the
  invocation as `-c model=gpt-5.6-<tier>`, which would have turned `astra` into the
  nonexistent `gpt-5.6-astra`. The tier table now carries the full model slug and the
  invocation reads it instead of concatenating a family prefix.
- **Dropping the model pin is no longer described as a neutral choice anywhere**, because
  it stopped being one. `--profile` layers over the base config rather than replacing it,
  so an unpinned run resolves through `~/.codex/config.toml` to whatever the vendor
  currently defaults to - and Codex 0.154 made that default `gpt-6-astra`, the most
  expensive tier. Verified here: `codex doctor` reported `model  gpt-6-astra - openai`
  while all 26 expo runs that week landed on sol or terra, because each carried its own
  pin. Nothing was overspent; the documentation was simply describing a fallback that had
  moved. fire, refire, mise and the shipped profile now say what omitting the pin costs.
- mise's smoke test stays deliberately unpinned - that is its diagnostic. It reports the
  `model:` line an unpinned run on that machine actually resolves to, which is how a user
  finds out their config inherited the vendor's default. check.sh asserts both halves:
  every other documented invocation must pin, and this one must not.
- Two invariants from the astra work were found by cross-review to **print `ok` while
  checking nothing** - a crashed parser's empty stdout read as an empty error list, and one
  leading space ended the tier-table loop before the first row. Both now fail loudly, and
  the model-slug matcher went from catching one spelling of the defect to all of them
  (quoted forms and `$tier` included). The lesson is recorded because the head chef's own
  mutation tests missed it: they proved the checks fail when violated, and never asked
  whether they run when not violated.
- Prices re-verified 2026-09-14 against both vendors: every figure unchanged. One dated
  fact is now recorded - `gpt-5.6-sol`'s $4/$20 is promotional, held "at least through
  November 21, 2026", so the table says to re-verify after that date. Long-context rates
  for all four OpenAI tiers are listed, and the 272,000-token threshold is quoted verbatim
  from the astra model page rather than inferred from an arithmetic pattern.

## 0.15.6 - 2026-09-04

- The long-context question from 0.15.5 is closed with a measurement rather than a
  caveat. A prompt over **272,000 input tokens** is billed at 2x input and 1.5x output for
  that whole request (https://openai.com/index/gpt-5-6/) - arithmetic the vendor's own
  table confirms, `gpt-5.6-sol` going $4.00 -> $8.00 and $20.00 -> $30.00.
- The threshold is per request and a run makes many, but the run's total bounds any single
  request inside it, and that settles most of the exposure: a run totalling under 272,000
  tokens cannot contain a request that crossed it, so its short-context pricing is exact.
  Measured against the real ledger, **188 of 208 OpenAI rows (90%) are provably exact**.
  The remaining 20 - all large fire runs, 8.1M of 31.7M worker tokens - are lower bounds,
  because only the requests that actually exceeded the threshold are repriced, not the run,
  and nothing on disk records which those were.
- Receipts now say so where it matters: a run whose worker total crosses 272,000 carries
  "(lower bound)" on its cost line, and nothing extra below it. This remains the only
  error direction that would flatter expo - an understated worker cost overstates the
  equal-volume delta - so it is bounded and labelled rather than described in prose.

## 0.15.5 - 2026-09-04

- `gpt-6-astra` is priced. A new OpenAI tier at $10/$50 short-context (blend 30.00),
  rolling out to Trusted Access enterprises and not yet in the local Codex model list -
  so expo cannot route to it, but a receipt that ever meets the name can price it rather
  than reporting it unclassified. Noticed while checking: `gpt-5.6-sol`'s own description
  in the Codex cache changed from "Latest frontier agentic coding model" to "Reliable
  agentic workhorse for everyday tasks", which is what a new tier above it looks like.
- The bigger find is a caveat, not a number. The vendor's table carries **two rate tiers**
  per model - verbatim, `gpt-5.6-sol | $4.00 | ... | $8.00 | ... | $30.00` for short and
  long context - and every figure in `prices.md` is the short-context one. A run billed at
  long context therefore costs roughly twice what a receipt reports, the page defines no
  threshold at which that starts, and nothing on disk records which tier applied: the
  ledger stores a total token count and the banner does not say. Unlike every previous
  error in this table - terra, luna, sonnet, sol, all of which overstated worker cost and
  so understated the delta - this one runs in expo's favour. It is now stated in
  `prices.md` and tracked, rather than left to be found by someone checking the arithmetic.

## 0.15.4 - 2026-09-02

- Claude Fable 5.1 is priced, and the table is re-dated. It ships at $10/$50 - the same
  50/50 blend of 30.00 as Fable 5 - so nothing the plugin computes moves; the row exists
  so a receipt that ever sees that model string can price it instead of reporting it
  unclassified. Its cheaper cache-read multiplier (0.025x rather than 0.1x) does not enter
  a blend built from base input and output rates. Claude Mythos 5.1 is limited-availability
  and stays out of the table under the rule that only models the kitchen may actually run
  belong in it.
- A correction to the 0.14.4 entry: that pass reported "nothing moved" after re-verifying
  every row, and did not mention the 5.1 rows. Whether they were absent from the vendor
  page that day or the check simply missed them cannot be established after the fact - so
  it is recorded as a possible miss rather than a vendor change. The table is manual data
  read by a model; that is exactly the failure mode the as-of date exists to bound.

## 0.15.3 - 2026-09-01

- The Claude worker routes were never usable, and the preflight could not tell. `--with
  sonnet` and `--with opus` are documented routes with **0 ledger rows across the whole
  project history**; the reason turned out to be that they do not run. `claude -p` needs
  its own non-interactive credential, so on a machine whose user is signed in to the
  interactive app it still answers `is_error: true`, `"Not logged in"`. The preflight
  checked `command -v claude`, which passes in exactly that state - so a `serve --with
  sonnet` would announce, fire, fail on its first invocation and spend a budget slot to
  learn what a free probe answers instantly. Preflight now requires `claude auth status`
  to report `loggedIn`, and the three skills that quoted the weaker check point at it.
- The remedy is documented in full, because each step looks like the last one.
  `claude setup-token` prints "token created successfully" while `auth status` still says
  `loggedIn: false` - the printed token must be exported as `CLAUDE_CODE_OAUTH_TOKEN`.
  And that export has its own trap, hit in practice: the token is printed wrapped across
  two terminal lines, so pasting it sets only the first half, and the CLI then fails with
  the unrelated-looking "Not logged in". The skill now says to confirm the outcome -
  token length, then `auth status` - rather than the keystrokes.
- Two rules that came out of the same session. A skill must never ask for a worker token
  or accept one pasted into the conversation: it belongs only in the user's environment,
  and one that appears anywhere else is compromised and has to be rotated. And a caller
  probing with `claude -p --output-format json` must read `is_error`, never `subtype` -
  an observed failure carried `subtype: "success"` alongside `is_error: true`.

## 0.15.2 - 2026-09-01

- **Security fix.** A job directory with no `result.md` had its log's last two lines
  trusted as a token summary, so an interrupted or influenced run could forge a measured
  ledger row. Reproduced before the fix: a valid banner plus a log ending in an echoed
  `tokens used\n999,999`, with no result file, produced a 999,999-token row that `tab.sh`
  then summed as measured cost. A completed `codex exec` run always writes
  `--output-last-message`, so a job without one did not complete and is no longer
  ledgerable at all. The EOF fallback this replaces was written in 0.11.0 on the reasoning
  that "an interrupted job has no final message" - true, but an interrupted job's log still
  carries the whole echoed ticket, and that is text an attacker or a broken worker can end
  wherever they like. Found by the first real `/expo:taste --security` pass, run against
  the ledger surface because it parses text the worker influences.
- The fixtures were modelling an artifact that cannot exist. Requiring `result.md` broke 21
  checks, all for the same reason: every fixture job dir was seeded from a `.log` alone -
  a completed run without its result file. Fixtures now carry `.result` companions through
  a `seed_job` helper, and a regression fixture covers the spoof itself. That is the third
  time a fixture in this repo pinned an assumption instead of reality (a golden encoding
  its own implementation, a fixture pinned to a price, and now this); a fixture that
  invents its input only ever tests itself.
- `orch-tokens.py` stops turning a damaged transcript into a measured-looking number. A
  malformed line was skipped and a missing token counter defaulted to zero, so a window
  with one broken record and one incomplete one printed `20`. It now prints nothing. The
  first cut of that hardening over-corrected and a review caught it: a transcript's final
  line can be mid-write, and treating that as corruption discarded a measurement that was
  available - verified, 15 recoverable tokens lost - while `ledger-append` still wrote the
  marker, making the loss permanent. An unterminated final line is now recognised as a
  record still being written; a terminated malformed one still aborts.
- `worker-routes.md` stops asserting that `claude -p` emits no token summary.
  `claude -p --output-format json` returns a `usage` block with input/output tokens, cache
  fields and `total_cost_usd`, so the Claude worker routes are probably measurable. expo
  has not verified that on an authenticated run, so it still writes no line - but it now
  says which of those two things is true, and names the command that would settle it.
- Price-table freshness thresholds move from 30/45 days to 14/30, matched to observed
  drift rather than a guess: sol moved inside five days, and three verification passes
  found four wrong rows.

## 0.15.1 - 2026-09-01

- The running tab admits both directions of its imprecision. It already said it
  under-counts by construction; it now also says it can over-count in one narrow window -
  a run whose ledger line landed but whose `.ledgered` marker did not is re-appended by a
  later sweep. The trade-off itself is unchanged and still deliberate; what changed is
  that it no longer lives only in a comment inside `ledger-append.py`, where no reader of
  a receipt would find it.
- simmer was exercised end to end for the first time. It had 0 rows in the ledger across
  the project's whole history while fire had 87, taste 66 and refire 36 - and it is the
  only skill that creates a branch and commits. A disposable repository with two real
  defects was driven through the documented contract: branch-slug derivation with the
  hashed suffix, `.expo/` excluded from git, a `simmer-<label>-XXXXXX` lap dir, a
  checkpoint that staged only the authorised path, and the first `"skill":"simmer"` row
  ever written - carrying `lap` and `branch`, and recoverable by the exact filter the
  receipt template documents. Nothing broke. The paths that had only ever been held up by
  fixtures now have one real run behind them.

## 0.15.0 - 2026-08-31

- The delegation floor stops claiming to be measured. `README.md` and `skills/fire/SKILL.md`
  both stated that a one-file surgical fix is cheaper done directly; nothing measures that.
  The corrected benchmark has no direct-cheaper row - its smallest task is 1.18x cheaper
  *delegated* - and README already conceded elsewhere on the same page that the measured
  tie was gone, so the page contradicted itself. Both now state a policy grounded in
  round-trip overhead, note that the advantage shrinks with task size (2.12x, 1.54x, 1.18x)
  and that nothing smaller has been measured, and carry the repo's own one-word-rename
  incident - 32,680 worker tokens for a one-minute edit - as the evidence that does exist.
- The published benchmark renders at current prices, and CI keeps it that way. `bench/RESULTS.md`
  had frozen dollar columns derived from four superseded price corrections; tokens and
  wallclock are the measurement and are unchanged, dollars are a derivation and now re-render.
  `scripts/bench.sh` stamps the price table's as-of date into its report, and the invariant
  flips from "renders without repricing" to "matches the reporter's current output", so a
  future correction that nobody re-renders fails the build. Aggregate moves from 1.62x to
  **1.99x** on the same measured tokens.
- Three more stale price multiples were found by sweeping for the class rather than the
  instance: `docs/design.md`'s "3.4x price spread" (actual sol/luna spread 17.14x), and
  `docs/benchmark.md`'s and README's "twice the per-token price" for sol over terra (1.71x).
- Security findings get a consumer. `refire` reads taste's `## Security findings` section
  and fixes at the cited location like any other confirmed finding, reports them separately,
  and carries the `reviewed, not audited` limit so a fixed finding never reads as a cleared
  audit. `serve` accepts `--security`, records it in `state.md` and threads it to taste - an
  explicit flag, not a heuristic that silently decides whether a security review happened.
- One source of truth for prices, enforced. Every `$N/MTok` figure is gone from
  `worker-routes.md` - including a Sonnet sentence that still promised a September increase
  the vendor had cancelled - and CI rejects price figures anywhere under `skills/` outside
  `prices.md`, in equivalent spellings too.
- The ledger's self-healing has a documented time bound: the sweep heals only while the job
  dir survives, so a run whose session ends before any later plating is never counted, and
  the running tab is a floor rather than a census.

## 0.14.4 - 2026-08-31

- Every price row re-verified 2026-08-31 against both vendors: nothing moved. sol
  4.00/20.00, terra 2.00/12.00, luna 0.20/1.20, cyber 12.50/75.00, Fable 5 10.00/50.00,
  Sonnet 5 2.00/10.00, Opus 5 5.00/25.00, and the daybreak aliases still point at sol and
  cyber. Recording a check that found nothing is the point of the as-of date.
- The benchmark method names the tokenizer asymmetry it cannot normalise. Worker tokens
  are counted by the worker's tokenizer and orchestration tokens by Claude's, and Claude
  4.7 and later use a newer tokenizer producing roughly 30% more tokens for the same text
  (https://platform.claude.com/docs/en/about-claude/pricing). The equal-volume delta
  prices the run's tokens as if a Claude-only run needed the same count, when the same
  text would likely take more - so the asymmetry makes the floor more conservative, never
  less. The rule that follows from it was already in place: orchestration-tokens.md
  forbids dressing a raw token ratio up as savings precisely because the two sides are
  different tokenizers. This adds the measured magnitude and its source.

## 0.14.3 - 2026-08-25

- Every row of the price table is now verified against its vendor on one date, and sol
  had moved. gpt-5.6-sol dropped from 5.00/30.00 to 4.00/20.00 - a blend of 12.00 where
  the table said 17.50 - confirmed on both
  https://developers.openai.com/api/docs/models and
  https://developers.openai.com/api/docs/pricing. terra, luna, cyber, Fable 5 and Opus 5
  were confirmed unchanged. That is four wrong rows found in three passes (terra, luna,
  sonnet, sol), one of which moved inside five days, so the monthly re-check the freshness
  warning implies is on the slow side for OpenAI rows.
- The alias row moved with its target, which is what the alias invariant is for: leaving
  `gpt-daybreak-blue-latest` at the old figures while sol dropped fails CI by design.
- Two invariants were over-specified and a legitimate price change exposed it. The
  bare-alias bench fixture pinned the exact dollar figure `~$17.50`, so a price move broke
  a test whose actual subject is "priced rather than UNPRICED"; it now matches any priced
  figure. The as-of parser hard-coded the phrase "OpenAI rows verified", a stopgap from
  when only those rows had been checked, so an honest one-date header could not parse; it
  now reads any `verified <date>`. Both were re-mutation-tested afterwards and still fail
  when the behaviour they describe regresses.

## 0.14.2 - 2026-08-25

- The Claude rows were verified too, and Sonnet 5 was wrong. The table carried
  3.00/15.00 with the launch price as a footnote "through 2026-08-31"; per
  https://platform.claude.com/docs/en/about-claude/pricing that introductory 2.00/10.00
  is now the standard price and the scheduled increase was cancelled, so the footnote
  was the truth and the row was the estimate - overstated by half. Fable 5 (10/50) and
  Opus 5 (5/25) were confirmed unchanged. The header now dates each vendor's rows
  separately, so "verified" never claims more than was checked. That is three wrong rows
  found in two passes (terra, luna, sonnet); the table is manual data and deserves the
  same suspicion as any other uncited number.

## 0.14.1 - 2026-08-25

- The `ultra` prohibition gets an invariant. Generalising the rule in 0.14.0 left it
  unguarded: a mutation test deleted the sentence outright and CI stayed green, while
  the comparable backgrounding rule has been asserted since it was written. Two teeth
  now - fire must keep the prohibition, and no skill may wire
  `model_reasoning_effort=ultra` into an actual invocation. Both were mutation-tested
  before shipping, which is how the gap was found in the first place.

## 0.14.0 - 2026-08-20

- The price table had been wrong for two rows, and chasing a new model surfaced it.
  gpt-5.6-terra was listed at a 8.75 blend against an actual 7.00, and gpt-5.6-luna at
  3.50 against an actual 0.70 - overstated five-fold. Verified against
  https://developers.openai.com/api/docs/models. Every receipt that priced a terra or
  luna run carried an inflated worker cost. The error ran against expo's own claim, since
  an overstated worker cost understates the equal-volume delta, so the floor stayed a
  floor - but the figures were wrong, and a table-wide "checked" date had just certified
  them. The header now states which vendor's rows were verified and when, and the file
  says plainly that correcting the table does not retroactively correct receipts already
  written.
- "Daybreak Blue" is an alias, not a new worker. Per
  https://developers.openai.com/api/docs/pricing, `daybreak-blue-latest` and
  `daybreak-red-latest` currently point at `gpt-5.6-sol` and `gpt-5.6-cyber`, so no route
  and no tier row was added - a strength tier and a domain specialisation are different
  axes. What was added is pricing, because a run pinned to an alias records the alias in
  its banner (verified with a real `codex exec` run), and that string reaches the ledger
  and the receipt.
- Alias rows are keyed by the bare slug. The first cut put the dated mapping inside the
  Model cell, which `bench.sh` keys on verbatim - so the row meant to make the banner
  slug priceable rendered it `UNPRICED (excluded from totals)`. The mapping now lives in
  the Source cell, a fixture pins that a bare alias prices, and CI checks that an alias
  row names a target that exists as its own priced row with matching figures.
- A receipt stops diagnosing by guess. It used to read any unpriceable model as evidence
  that the installed plugin was older than the price table. But a receipt holds only the
  banner's model string, so a brand-new alias absent from the table and a user-configured
  model absent from it are the same input. Three states are decidable where two were
  claimed: known alias (priced via its target, and said to be alias-derived), known model,
  and unclassified - which now says so and offers `/expo:mise` as one possible remedy
  rather than as the cause.
- `taste` gains a `--security` pass. The manual "adversarial addendum" becomes a prompt
  of its own that asks for a concrete exploit path - attacker-controlled entry point, each
  step through the actual code, the harmful outcome - and forbids categories of concern it
  cannot walk. Findings land in their own section so `/expo:refire` keeps consuming the
  file unchanged, and a limit sentence is mandatory in both the file and the report: a
  security verdict that reads as an assurance is worse than none. The reviewer stays
  pinned to sol; moving this pass to a specialised model later is one `-c model=` flag.
- The `ultra` prohibition stops naming one model. It applies to any model that offers an
  ultra reasoning level, for the reason it always had - it multiplies token spend by
  design, on a run nobody is watching - so it can no longer be sidestepped by a rename.

## 0.13.0 - 2026-08-17

- The stage prefix on a job dir becomes a rule, and a descriptive label becomes welcome:
  `fire-cenik-XXXXXX`. Measured cause: of 16 runs completed since 0.12.0 only 5 reached
  the ledger, and the 11 that did not (2,512,837 worker tokens, 73% of the volume) were
  ordinary fire runs whose sessions had named the dir after the task and left it outside
  any serve run dir. Sessions clearly want readable job dirs - they took one at the cost
  of breaking the convention - so the convention bends to them, while the prefix the
  sweep reads the stage from stays mandatory. Guessing the stage from directory contents
  was considered and rejected: it cannot separate a fire from a refire, and a guessed
  attribute is the thing this ledger exists not to contain.
- The sweep walks a session scratchpad, not just a serve run dir, descending one level
  into `serve-` dirs so an abandoned serve that never reached its receipt is still
  ledgered. fire, taste and refire now plate through that sweep instead of a single-job
  call, which makes the write self-healing: a run one of them forgot is picked up by the
  next run in the same session, and the `.ledgered` markers keep that idempotent.
- Orchestration windows stay disjoint across both levels. The first cut of this change
  avoided the question by suppressing every measurement in scratchpad mode, which would
  have traded a 73% worker-volume gap for losing all orchestration on the same path.
  Every job in a scratchpad belongs to one session and one transcript, so one
  timestamp-ordered timeline across both levels bounds each job by the next job's start.
  Verified to partition exactly: a bare job at 10:00, a nested one at 10:05 and a bare
  one at 10:15 measured 100 + 50 + 9 against a 159-token unbounded window.
- Each swept job is attributed from its own log banner's `workdir:`, not from whichever
  repo happened to be plating. The plating sweep runs from the repo being plated, so a
  completed-but-unledgered job left in the scratchpad by earlier work elsewhere would
  otherwise be filed under the wrong repo and its marker would make that permanent -
  this repo's own backfill had to derive the repo per job for exactly that reason. An
  explicit `--repo` still wins; a job whose repo cannot be determined is skipped without
  a marker rather than filed wrong.

## 0.12.0 - 2026-08-12

- The ledger write stops depending on the model remembering it. Measured: for five days
  `~/.expo/ledger.jsonl` received zero lines while 34 runs completed carrying 6,670,646
  worker tokens - receipts were written correctly throughout, so only the one remembered
  step fell out. `ledger-append.py` gains a sweep mode (`--run DIR`) that walks a run dir
  and appends a row per stage, and serve runs it immediately before writing the receipt,
  which demonstrably always happens. A `.ledgered` marker per job dir makes the sweep
  idempotent, and both modes now honour it - a repeated `--job` used to append the same
  run twice.
- The sweep survives the untidy run dirs it exists for. A recognised job dir that cannot
  be ledgered is reported and the sweep continues; only a failure to write the ledger
  itself is fatal. Before the fix a single job dir with no log aborted the whole sweep in
  lexical order, so one aborted stage cost every later stage its row.
- Swept orchestration windows cannot overlap. `claude_tokens` measures from a job's start
  to now, which is the job's own window at plating but the whole remaining run at sweep
  time - three stages would have reported the same orchestration two and three times, and
  `tab.sh` sums them. Each swept job is now bounded by the next job's start, ordered by
  the contents of the `started` stamps rather than by directory name, and a job whose
  bound cannot be established omits the field rather than measuring an unbounded window.
  Verified to partition exactly: 140 + 7 against a 147-token unbounded window.
- The sweep refuses simmer dirs and says why: laps are ledgered per lap with `--lap` and
  `--branch`, which a sweep cannot reconstruct, and a lap row without them is counted by
  the tab yet invisible to the receipt that filters on `branch`.
- `check.sh` asserts serve's sweep by behaviour rather than by substring - the complete
  invocation, and that it precedes the receipt instruction, since the placement is the
  whole point.

## 0.11.1 - 2026-08-10

- The running tab divides like by like. It summed worker tokens across every run but
  orchestration only across the runs that had it, folding the rest in as zero - so a
  real ledger reported `5.1x worker:orchestrator` where the paired lines said `2.8x`,
  with 55 of 132 rows contributing 8.87M worker tokens against no denominator. The
  ratio is now computed over rows carrying both numbers and reports
  `split_excludes_jobs` alongside it. The error ran in the plugin's own favour, which
  is the direction that gets believed, and the fixture pinning it asserted the wrong
  answer: two rows, one unpaired, had been pinned at `5x` when like-for-like is `2x`.
- `ledger-append.py` says why it omitted `claude_tokens` instead of omitting it in
  silence. Omitting an unmeasurable number is right; leaving nobody able to tell
  whether `--session` was missing, the started stamp was absent, or the window
  measured nothing is how 42% of a real ledger lost the field with the evidence
  already deleted. One line on stderr, same ledger row, same exit code.
- Simmer's lap row is covered by a test rather than by assumption - `--lap` and
  `--branch` have to survive the write in the order receipts filter on, and no simmer
  had run since the field became mandatory.

## 0.11.0 - 2026-08-06

- Ledger lines are written by a script instead of transcribed by the model. Evidence
  from one day of real runs: two taste runs wrote round invented token counts (98,000
  and 88,000) where their job logs said 203,126 and 170,850; ten lines carried
  estimated `:00`-second timestamps; eleven of twenty-seven lost `claude_tokens`
  because no real start stamp existed; two serves that reached a plated refire wrote no
  receipt at all. `scripts/ledger-append.py` now reads the model from the banner, the
  tokens from the closing summary, the time from the clock, and the orchestration
  window from the job's own `started` stamp - and writes nothing when a run cannot be
  measured. fire, taste, refire and simmer call it, and CI rejects a hand-written
  ledger line anywhere under `skills/`.
- The appender refuses numbers that are not the run's own. A job log echoes its entire
  ticket and prints the worker's final message after the closing summary, so a
  first-match model and a last-match token count can both be supplied by arbitrary
  text - `tokens used` occurs three times in this repo's own fire log. The model is
  read only inside the opening banner, the summary only from the region the final
  message does not occupy, and grouped digits must group in threes, so `1,2` is
  rejected rather than read as `12`. Three spoof fixtures pin all of it, and the
  complete-run fixture pins the real byte shape - a result file with no trailing
  newline, which a fixture that adds one had hidden while every real log went unwritten.
- serve stamps its own start, rewrites `state.md` at every stage transition, and writes
  the receipt before the final report instead of after it - the order that let two
  receipts fall off the end of a turn.
- fire's tier table now says it picks who gets the ticket, never whether to delegate,
  and the `luna` row defers to the delegation floor. A one-word label rename had been
  fired to luna for 32,680 worker tokens plus orchestration; both rules existed
  already and nothing said which one won.

## 0.10.3 - 2026-08-03

- README's inventory named one script while seven shipped, and never mentioned the
  change scan at all - the newest thing a user actually sees. It now lists every script
  and doc that ships, and the honesty section says what the scan does and what it
  refuses to do. CI compares the list against the repo in both directions, so a file
  that ships without a line, or a line without a file, fails the build.

## 0.10.2 - 2026-08-03

- Every diffscan fixture is pinned to its full expected output in a `.expected` file
  beside it, replacing greps for a few lines. The loose form was how an added empty
  file disabled the whole scanner and a corrupt fixture both survived a run; the golden
  form catches a path-parsing regression that the greps passed. CI also rejects a
  fixture with no golden and a golden with no fixture.
- A model the kitchen just ran but cannot price now points at the installed plugin
  rather than at the price table, and `/expo:mise` reports the version it is running as
  and offers `claude plugin update expo@expo`. Evidence: two receipts in a real repo,
  dated 2026-07-24 and 2026-07-27, say the GPT-5.6 tiers are absent from prices.md -
  which was only true of copies predating those rows, so those runs executed a plugin
  several versions behind while its repo was being released from. A stale install is
  silent by nature: the skills still run, they just run the old text.

## 0.10.1 - 2026-08-03

- Receipts carry a `tree:` anchor, and `/expo:receipts` marks any row whose tree has
  since moved. A verdict is only true of the tree it was reached against; without this a
  receipt read weeks later still reads "verified" over code that has changed underneath
  it. Receipts written before the field are marked "tree unknown" rather than implied to
  still hold.
- Every ticket forbids onward delegation, not just the Claude worker routes. A worker
  that inherits a routing policy can otherwise hand the work on again and spend another
  model's quota on a run nobody is watching - which is why the Claude routes already
  carried the line.

## 0.10.0 - 2026-08-03

- `scripts/diffscan.py`: turns a unified diff into counted facts so a reviewer of a big
  diff knows where to look. taste's own docs admit review goes shallow above ~1,500
  changed lines, and 3 of 10 measured serve diffs crossed it, one at 7,130 lines. fire
  runs it at plating before reading the diff line by line. Below `--min-lines` (default
  200) it prints nothing, because under that size the summary is pure overhead.
- Its one product rule: it reports what it counted, never what it means. No adjectives,
  and no nouns that assert a match IS a guard, a dependency or a test.
- Seven blockers were found before this shipped, none by the implementer's own tests:
  an added empty file (no headers, no hunks) made the whole scan exit 0 silently; git
  paths with spaces and C-quoted non-ASCII produced an authoritative `0 files changed`;
  a missing input path and a negative threshold also exited 0; renaming a marketing key
  `"catchphrase"` was reported under `Removed guard lines`; combined `diff --cc` entries
  were unrecognised; non-UTF-8 on stdin bypassed the failure path; and a file name
  containing a newline could print a forged `- 999 files changed, +999/-0` row of its own.
  Paths are now escaped before they reach any output row, operational failures exit
  non-zero with a message, and totals are suppressed rather than shown as zero when
  every entry was skipped.
- Fixtures are generated from real git rather than hand-written - the two defects that
  survived longest both came from fictional fixture text - and CI asserts `git apply
  --stat` accepts every one, with the combined-diff case as a documented exception.

## 0.9.1 - 2026-07-30

- The running tab survives a corrupt ledger line. Found in a real ledger: a token count
  pasted straight from a job log's closing summary keeps its thousands separator, so
  `"tokens":97,188` is invalid JSON - and `jq -s` aborted on it, hiding all 46 other
  runs across four repositories behind a parse error. Bad lines are now skipped and
  reported as `unreadable_lines`, never silently dropped.
- fire's ledger-line schema says the token counts are bare digits and names the
  separator as the trap, since the closing summary is where the number is copied from.

## 0.9.0 - 2026-07-27

- A fourth, deliberately larger benchmark task (three new modules, filters, three
  renderers, an argparse CLI with exit codes; ~300-380 lines across both arms). **The
  delta scales with task size:** at a constant terra tier the ratio goes from a dead
  tie on a small bugfix, to 1.3x on a small feature, to 1.9x on the multi-file one.
  Aggregate over four tasks is ~1.6x, up from ~1.4x over three.
- README now separates the two effects it can actually distinguish - task size at a
  fixed tier, and tier routing - instead of reporting one blended multiple. The
  measured tie on a small bugfix is published as the evidence for the project's own
  "surgical work stays with Claude" rule.
- Task 04 was held at terra to isolate size, though fire's table would arguably route a
  multi-file feature to sol at twice the price. Stated as a limit; not modelled, since
  that run never happened.
- `bench/project` is marked `linguist-vendored` - the fixture is evidence, not the
  product, and the language bar should describe the plugin.

## 0.8.1 - 2026-07-27

- `release.sh` publishes the GitHub release itself. The fork had shipped fifteen
  versions without a single tag because this was a manual step; it is now part of the
  release, and non-fatal, since a missing tag is not worth failing a release that
  already shipped.
- It targets the `origin` remote explicitly rather than gh's `{owner}/{repo}`
  placeholder, which on a fork resolves to the **upstream** repository - verified here,
  where it pointed at `tomascupr/sous-chef`. Aimed at someone else's project, the call
  only failed for lack of permission. CI now rejects the placeholder outright.
- `gh release create` reports a misleading "workflow scope may be required" even with
  a token that has it; the REST call works, so that is what the script uses. An earlier
  session had concluded the user needed to re-authenticate, which was wrong.

## 0.8.0 - 2026-07-27 - the first measured benchmark

- `bench/` holds the evidence: a dependency-free Python fixture both arms edit, three
  task specs written before either arm ran, the measured arms in `results.jsonl`, and
  `RESULTS.md` as a pure render. CI diffs the render against the reporter, so a
  price-table change fails the build until the table is refreshed.
- **The measured result is ~1.4x cheaper in aggregate on three small tasks** - $0.69
  delegated against $1.00 direct - not the 10-20x the upstream benchmark reported on a
  previous model generation. The win is concentrated in the mechanical task routed to
  luna (~2.8x); a small bugfix came out an exact tie. The README now leads with these
  numbers and says plainly that ours are the modest ones.
- Benchmark arms run cold and headless on both sides: `codex exec` against
  `claude -p --output-format json`. A first attempt measured the direct arm inside the
  session that had just authored the fixture and the spec - it read nothing and looked
  ~10x cheaper, measuring warm context rather than delegation. Those numbers were
  discarded and the method now says so.
- `bench.sh` prices each arm's orchestration at the model that actually ran it, via a
  new required `orchestrator` field. Pricing every arm at one reference orchestrator
  overstated a direct arm on a cheaper Claude - on the fixture it reported ~$2.40
  instead of ~$1.20 and inflated the delta from ~$0.17 to ~$1.23, always in
  delegation's favour. A fixture asserts the corrected figures.
- Descriptions in `plugin.json`, `marketplace.json` and on GitHub name the Opus worker;
  the repository carries topics so it can be found.

## 0.7.13 - 2026-07-27

- The changelog stamp moved out of `release.sh` into `scripts/stamp-changelog.py`, so
  CI fixture-tests it the way it already tests the measurement scripts: six cases
  covering a heading with a version and a title, a version alone, a bare heading, a
  title with no version, a version mismatch, and no entry at all. A refusal must leave
  the file byte-identical, which is asserted rather than assumed.
- Verified end to end in a throwaway clone against a scratch origin: a release with no
  entry refuses after the bump, restores both the version and the changelog, and makes
  no commit; a release with an entry lands the dated heading inside the release commit.

## 0.7.12 - 2026-07-27

- `scripts/release.sh` stamps the changelog inside the release commit: the
  `## Unreleased` heading becomes `## <version> - <UTC date>`, keeping any title, and
  a release with no entry - or an entry naming a different version - is refused. Both
  0.7.9 and 0.7.10 shipped still labelled "Unreleased" because this was a manual step.
  A failed stamp restores the changelog alongside the version bump.
- CI asserts every changelog heading carries a date and that at most one Unreleased
  heading exists.

## 0.7.11 - 2026-07-27 - the benchmark harness

- `scripts/bench.sh`: a reporter over a human-recorded JSONL of benchmark arms. Both
  arms are really measured - the delegated arm's worker tokens from its job log plus
  orchestration from `orch-tokens.py`, the direct arm's Claude tokens from the same
  transcript measurement - so the delta is an observed difference, never a modelled
  counterfactual. Prices are parsed from `prices.md`; an unpriced model is reported
  loudly instead of guessed; an unverified arm never counts as a win.
- `docs/benchmark.md`: the method, the JSONL schema, and what the numbers are not.
  The delta is scoped to the measured task set with its n, explicitly not a bound or
  a general multiple - the receipts' "floor" argument does not transfer to a
  comparison where both arms actually ran.
- README's savings FAQ now points at this project's own methodology; the upstream
  three-task benchmark stays cited but labelled as a previous model generation.
- Cross-review caught three defects in the first cut: per-arm totals summed a
  different row set than the delta (a mixed ledger reported delegated $3.53 against
  direct $2.40 while claiming delegation was $1.23 lower), direct arms accepted
  nonzero `worker_tokens` in a direction that flattered delegation, and
  caller-relative ledger paths resolved against the repo root. Rounding is now applied
  once per row, so no two lines of a report can disagree about the same figure.

## 0.7.10 - 2026-07-27

- Logo: a `/e` terminal monogram (the slash is how the plugin is actually invoked),
  shipped as outlined SVG in a dark and a light variant plus PNG renders; replaces
  the emoji in the README hero.

## 0.7.9 - 2026-07-27

- Added Claude Opus 5 as the premium keyless Claude subscription worker
  (`--with opus`) alongside the cheap Sonnet fallback, with route pricing checks and
  receipt honesty for the Fable-priced orchestration reference.

## 0.7.8 - 2026-07-24

- This changelog.

## 0.7.7 - 2026-07-24 - simmer hardened by its first dogfood

Findings came from a real simmer run executed while a second Claude session was
actively editing the same worktree - the exact environment the old text silently
assumed away.

- Shared-worktree safety: dirty tree recommends `git worktree` isolation for the
  loop; declining records `shared_tree: yes` and makes staging/judging discipline
  mandatory.
- Checkpoints stage only lap-authorized paths that were clean at lap start; a path
  carrying another session's hunks stops the checkpoint - never a blended commit.
- The lap judge classifies concurrent edits (fire's rule); foreign paths never
  enter verdicts or receipts. Receipt diffs count checkpoint commits only.
- Branch-scoped loop state with a collision-safe slug (slash replacement + 6-char
  hash); resume validates the recorded base is an ancestor of HEAD, so a
  recreated branch cannot inherit a stale loop.
- Worker routing for loops: `worker:` per contract (codex default,
  `--with sonnet`); a quiet errors-only Sonnet log is never read as a dead
  worker - no-result + quiet log = indeterminate, surfaced, never auto-relaunched.
- Codex lap ledger lines carry `branch` for cross-loop attribution.

## 0.7.6 - 2026-07-24 - the measurement layer becomes executable

- `scripts/orch-tokens.py`: single implementation of transcript-based
  orchestration measurement (session-id located exactly, one-match-only,
  datetime window, invalid in-window usage aborts the whole window - no partial
  totals; no output means drop the line).
- `scripts/tab.sh`: the running tab from `~/.expo/ledger.jsonl`.
- First behavior tests in CI: hermetic fixture transcripts assert exact sums,
  boundary inclusivity, fractional-second regression, usage-null and
  ambiguous-match aborts; rc checked on every invocation so a crash cannot pass
  as an empty window.

## 0.7.5 - 2026-07-24 - honest per-run savings + a release gate

- Receipts carry an equal-volume delta (floor): this run's combined token volume
  priced at Fable list minus the measured all-in - fully measured, never
  presented as a bound on actual savings (the counterfactual is not run). A CI
  invariant rejects any unqualified savings wording, all word forms,
  case-insensitive.
- `scripts/release.sh`: refuses no-op releases (same-version installer updates
  are silently ignored - hit twice before this existed), fetches and requires
  not-behind, full check before bump, byte-identical bump restore on pre-commit
  failure, resume paths for failed push and failed refresh, user-scope-aware
  verification that the installed copy matches HEAD.

## 0.7.4 - 2026-07-24 - README redesign; GPT-5.5 retired

- README rebuilt: centered hero with the flow diagram and badges, quickstart
  first, command and tier tables, collapsible FAQ.
- GPT-5.5 removed from every operative surface (prices, recommendations,
  receipts machinery); the kitchen runs GPT-5.6 tiers and Sonnet 5 only.

## 0.7.1-0.7.3 - 2026-07-23/24 - cross-review fixes on the 0.7.0 features

- taste pins `-c model=gpt-5.6-sol` - "reviews stay on sol" became a mechanism,
  not a hope about the user's config.
- Orchestration windows split per job (`$JOB/started`) vs per run (`started:`),
  eliminating a 2-3x double-count in the running tab; measurement snippet
  hardened (datetime parsing, empty-window contract).
- simmer picks its GPT-5.6 tier once per loop; mixed-tier receipts price each
  job at its own model's blend.
- Pricing freshness watchdog: a stale as-of date warns then fails CI; an expired
  "through YYYY-MM-DD" price note fails.
- Flow diagram artwork; docs sync across templates and README.

## 0.7.0 - 2026-07-23 - tier routing + measured orchestration

- Model-tier routing: fire picks gpt-5.6-sol/terra/luna by task shape
  (`--tier` overrides); serve threads the tier to refire; the tier rides the
  invocation as `-c` flags.
- Orchestration cost measured from the session transcript instead of the
  historical "~5-7k per run" estimate.

## 0.6.0 - 2026-07-23 - the fork

- Renamed sous-chef -> expo; GLM routes removed (Codex + Sonnet only); folded in
  the fixes that were pending upstream (self-check blind spots, stale claims,
  GPT-5.6 pricing); refire gained worker routing. Full attribution retained.
