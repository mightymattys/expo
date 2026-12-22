<div align="center">

<img src="docs/expo-logo.png" alt="" width="84" height="84">

# expo

**Opus 5.6 orchestrates and reviews. Codex is the default implementer.**

*Your head chef doesn't chop onions.*

<br>

![MIT](https://img.shields.io/badge/license-MIT-blue)
![Claude Code plugin](https://img.shields.io/badge/Claude_Code-plugin-d97757)
![Codex CLI ≥ 0.134](https://img.shields.io/badge/Codex_CLI-%E2%89%A50.134-black)
![Workers: Codex, Grok, agy](https://img.shields.io/badge/workers-Codex%20%7C%20Grok%20%7C%20agy-4a9eff)

<br>

![Claude Opus 5.6 plans and writes the ticket. The selected worker implements in a sandbox with no say over what ships, Codex sol reviews the diff, and Claude re-runs the checks and reports measured costs.](docs/expo-flow.png)

<sub>expo is a fork of [sous-chef](https://github.com/tomascupr/sous-chef) by Tomas Cupr (MIT) - the expediter who calls the orders and checks every plate at the pass. Same two-model kitchen; this line is actively developed here.</sub>

</div>

---

A Claude Code plugin that splits orchestration from implementation. **Opus 5.6
plans, writes the ticket, reviews every diff line by line, and re-runs the checks
itself. The selected worker implements the ticket, with no say over what ships.**

The split is economic: the model that costs more per token spends those tokens on
judgment, and the worker's cheaper tokens go to bulk. Opus 5.6 blends at $12 per MTok
against `gpt-6.2-sol`'s $6; astra's $24 blend is 2x the chef's $12 and stays override-only.
The Artificial Analysis Coding Agent Index v2.1 puts Codex + GPT-6.2 Astra (max) at 53
against Claude Code + Opus 5.5 (max), the previous chef, at 58, adding a measured reason to the price gap
([AA, read 2026-11-17](https://artificialanalysis.ai/agents/coding-agents)).
The default setup runs on Claude and ChatGPT subscriptions.

> Codex saying "tests pass" is a sentence; `pnpm test` output is a fact.
> Claude re-runs everything itself.

## ⚡ Quickstart

Requirements: [Codex CLI](https://developers.openai.com/codex/cli) ≥ 0.134,
authenticated (`codex login` - a ChatGPT subscription is enough).

```text
/plugin marketplace add mightymattys/expo
/plugin install expo@expo
```

Then, inside a repo:

```text
/expo:mise
```

`/mise` is idempotent - re-run it anytime as a health check, and after a plugin
update to refresh the installed profile.

## 🔥 Two commands

| | |
|---|---|
| **`/expo:serve`** | Task-shaped work, done end to end: implement, cross-review, fix the findings, verify. One announcement up front, one report at the end, a hard budget of five runs in between. **The daily driver.** |
| **`/expo:simmer`** | Goal-shaped work, looped until a command passes: "make the suite green", "get the benchmark under 200ms". A fresh worker run each lap, Claude judging every lap with real command output, on a dedicated branch, with lap caps and no-progress detection. *Exercised once, single lap: the multi-lap paths - no-progress guard, resume, abort - are written and checked but not yet run for real.* |

Rule of thumb: **serve a task, simmer a goal.** If a serve runs out of budget and
what remains is goal-shaped, it offers to continue as a simmer.

À la carte, when you want to drive the stations yourself:

| Command | What it does |
|---|---|
| `/expo:fire` | Write the ticket, delegate one implementation run, review the diff against a pre-fire baseline, verify. |
| `/expo:taste` | Cross-model review, read-only. Claude validates every finding against the code and filters false positives before you see them. |
| `/expo:refire` | Turn the confirmed findings from a taste into one scoped fix run, then re-verify each finding at its cited location. |
| `/expo:mise` | Setup: worker CLI and auth checks, Codex delegation profile, `AGENTS.md` scaffold, routing policy. Once per machine, once per repo. |
| `/expo:receipts` | Print the check: the repo's last ten run receipts as a table with a savings total. |

## 🎚️ Model tiers - the right knife for the job

Fire picks a GPT-6 tier per task, by shape - the same judgment call that decides
*whether* to delegate also decides *what it's worth*. Astra is available only by
explicit override:

| `--tier` | Model | Effort | Task shape |
|---|---|---|---|
| `sol` | `gpt-6.2-sol` | high (`max` only for the very hardest) | the daily driver - standard spec-able features, bugfixes and test writing through architectural or multi-file work, parser-class work, security-sensitive changes; the default when unsure |
| `luna` | `gpt-6-luna` | medium | mechanical bulk above the delegation floor - renames, boilerplate, docs, formatting sweeps; one file or a few lines cooks directly |
| `astra` | `gpt-6.2-astra` | high | override-only, never chosen by task shape: long, messy, multi-step work with error recovery when explicitly requested |

Override with `--tier sol\|luna\|astra`. The tier rides the invocation as `-c`
flags, so it varies per fire; your `~/.codex/config.toml` model applies only when
those flags are deliberately omitted. **Reviews (`taste`) always pin `sol`** -
reviewer strength beats reviewer cost. An `ultra` reasoning level stays off for
delegated background runs wherever the chosen model offers one: it multiplies token
spend by design, with nobody watching.

## 🔁 Usage limits and a second Claude login

A delegated Codex run that hits its usage limit is recognised as that, not as a
broken run: it is recorded in the ledger, a serve does not count it against its run
budget, and you are told why it stopped, with the reset time when one is known.

If you also have a second Claude subscription, fire can spill such a job over to it.
List the login in `~/.config/expo/accounts.json`, which you write yourself:

```json
{
  "codex": [{ "label": "default", "home": "~/.codex" }],
  "claude": [
    {
      "label": "work",
      "config_dir": "~/.claude-work",
      "model": "claude-opus-5-6",
      "repos": ["~/Developer/work-*"]
    }
  ]
}
```

Keep the `codex` entry: once the file exists it lists every login there is, so without
it expo has no Codex login to use.

Sign that directory in from your own terminal with
`CLAUDE_CONFIG_DIR=~/.claude-work claude auth login`, then run `/expo:mise` to check it.

- **Spillover only.** Task shape never picks the Claude worker; fire tries it after a
  Codex usage limit, or when you ask for it with `--worker claude`.
- **`repos` limits where a login may work**, so company quota stays on company repos.
- **Subscription logins only.** `ANTHROPIC_API_KEY` and `ANTHROPIC_AUTH_TOKEN` are
  unset for the worker.
- **Some repos are refused.** If the repo's `.claude` settings, or the login's own,
  carry `sandbox`, `env` or `apiKeyHelper`, they could widen what the worker may
  write, so that login is not used there.
- **Review stays on Codex.** With no Codex login available, the report says the change
  was not reviewed.

*The Claude worker has run one real task; the switch triggered by a Codex limit is so
far covered only by fixtures. Any refused tool call marks a Claude run `denied`, even if
the worker then finished another way, so check the denials before discarding its work.* Design and probe results:
[docs/plans/account-fallback.md](docs/plans/account-fallback.md).

## Optional Grok and Gemini workers

expo launches both CLIs directly. Select either with `--worker grok` or
`--worker agy` on `fire`, `serve`, `refire`, or `simmer`. Codex stays first
choice for every task shape.

- **Grok** uses Grok Build CLI ≥ 1.0.116 with `grok-4.7`. Six environment
  variables disable import of the user's Claude agents, hooks, MCP servers,
  rules, and skills, plus managed MCP servers. `--sandbox workspace` confines
  project writes to the workspace. On macOS, Grok commands have network access.
- **agy** uses Antigravity CLI ≥ 1.6.1 with `gemini-4-hydrogen-high` or
  `gemini-4-hydrogen-medium` for mechanical work. Its Seatbelt sandbox depends on
  the [PreToolUse guard](scripts/agy-guard.sh), which `mise` installs into
  `~/.gemini/config` only with your consent and fire verifies at preflight.
  Without the guard, agy's headless agent can retry commands with
  `BypassSandbox` and run outside Seatbelt. Guarded commands have no network access.
- **Fallback.** After a Codex limit, fire tries Claude spillover first. When
  spillover is unavailable, or Codex fails preflight, fire offers the first
  eligible Grok or agy worker for that shape whose preflight passes. Trying a
  second Codex login is deferred. If an explicit Grok or agy choice fails
  preflight, fire offers Codex. For switches between Codex and Grok or agy, an
  autonomous policy switches and announces. Manual routing asks first.
  `$JOB/fallback` records the reason.
  [Fire's fallback workers table](skills/fire/SKILL.md#fallback-workers).
- **Review.** Taste stays on Codex sol. When it runs after a Grok, agy, or
  Claude implementation, the review is cross-lineage.

Grok and agy quota-limit messages are still uncaptured, so a limit is reported
as a failure and triggers no switch. A real Codex-to-Grok or Codex-to-agy
fallback run is still pending. Whether agy reads the repo's `AGENTS.md` is
unverified. [Plan and live probes](docs/plans/multi-worker.md).

## 🧾 Receipts - every number measured, nothing guessed

- **Ledger** (`~/.expo/ledger.jsonl`): every delegated run appends one line -
  worker tokens from the Codex job log or the Claude, Grok, or agy stream, plus
  the head chef's measured `claude_tokens` from the session transcript.
  Grok and agy use the same uncached input plus output basis as Codex and
  record cache reads separately. Gemini output pricing includes thinking tokens.
- **Run receipts** (`.expo/receipts/`): every serve and simmer drops a per-run
  receipt - measured tokens on both sides, an API-list dollar split, the diff,
  the verdict, a paste-ready summary. `/expo:receipts` prints the last ten.
- **Findings** (`~/.expo/findings.jsonl`): every finding a taste confirms is kept -
  severity, a defect-class tag, file:line, one sentence. `scripts/tab.sh --findings`
  shows which classes keep coming back per repo, so a recurring one can become a
  rule in that repo's `AGENTS.md` instead of another refire.
- **Does the fix hold?** Serve runs a confirmation taste after each refire until ten
  exist; a rule fixed before the data then decides whether it stays optional or
  becomes mandatory ([#29](https://github.com/mightymattys/expo/issues/29)).
- **Freshness is enforced**: CI fails when the price table's as-of date rots or a
  dated price note expires. A model missing from the table warns loudly instead
  of pricing by guess.

## 🛡️ How the kitchen stays honest

**Soft routing, not hard blocks.** A routing policy in `CLAUDE.md` plus skills
that make delegation the path of least resistance. Claude still edits directly
for small surgical fixes - hard-blocking Edit/Write provably makes agents route
around the block. Choose manual or autonomous routing in `/mise`.

**The boundary that IS hard:** delegated Codex runs execute in a
`workspace-write` sandbox with approvals off, and reviews run `read-only`.

**One source of truth for standards.** Repo conventions live in `AGENTS.md`,
which Codex re-reads on every run. Claude reads the same file via an
`@AGENTS.md` import in `CLAUDE.md`.

**Background always, polling never.** Delegated runs execute via
`run_in_background` so the Bash timeout ceiling can't kill them mid-job, and
completion re-invokes Claude.

**Claims are not evidence.** After every delegated run, Claude reviews the diff
line by line and re-runs the verification commands itself. Above a couple of hundred
changed lines a change scan runs first (`scripts/diffscan.py`): counted facts about the
diff - what changed where, which removed lines matched a watch list, how the test
surface moved - so a 7,000-line review starts with routing instead of scrolling. It
reports only what it counted and never what it means; the judgement stays with the
reader.

Every load-bearing decision traces to a documented incident, an official doc, or
a measured comparison - not vibes. A sample:

- **Why background-always:** a single polling loop against a running Codex job
  burned 27% of a weekly Claude quota in ~12 hours producing nothing
  ([anthropics/claude-code#54143](https://github.com/anthropics/claude-code/issues/54143)).
- **Why soft routing:** an agent, blocked three times by a hook, routed around it
  with a Python file-write via Bash
  ([anthropics/claude-code#29709](https://github.com/anthropics/claude-code/issues/29709)).
- **Why findings get validated:** in a 20-review field test, ~3 of 20 reviews
  failed silently.

Full sources for these and every other decision: [docs/design.md](docs/design.md).

## ❓ FAQ

<details>
<summary><b>What does this cost me?</b></summary>
<br>

The default setup uses any Claude plan for Claude Code and a ChatGPT plan for Codex -
`codex login`, no API key needed. Subscription auth is the first-class path for
headless runs: `codex exec` reuses the saved login, tokens auto-refresh even
mid-run, and fire unsets the two env vars (`CODEX_API_KEY`, `CODEX_ACCESS_TOKEN`)
that could silently switch a run to per-token billing. The one-file delegation floor
is a policy, not a measured cost inversion: ticket writing, plating and reviewing the
diff, and orchestration tokens spent supervising are round-trip overhead that can
outweigh a surgical change. The measured advantage shrinks from 2.12x for the
multi-file feature to 1.54x for the feature and 1.18x for the smallest measured task;
nothing smaller has been measured. A [one-word label rename fired to luna for 32,680
worker tokens plus orchestration](CHANGELOG.md#0140---2026-08-20) is the concrete
reason the policy remains operative.

</details>

<details>
<summary><b>What does delegation actually save?</b></summary>
<br>

**Measured, on four tasks, both arms run cold: $0.95 delegated vs $1.89 direct = 1.99x.**
Four tasks on one Python fixture is enough to show the shape and not enough to
generalise - the ratio is evidence for this fixture, not a promise for yours.
Full table: [bench/RESULTS.md](bench/RESULTS.md); method and what it deliberately does
not measure: [docs/benchmark.md](docs/benchmark.md).

| task shape | delegated | direct | ratio |
|---|---|---|---|
| bugfix + regression tests (terra) | ~$0.22 | ~$0.26 | 1.18x |
| feature + tests (terra) | ~$0.26 | ~$0.40 | 1.54x |
| multi-file feature + CLI (terra) | ~$0.42 | ~$0.89 | 2.12x |
| mechanical bulk rename (luna) | ~$0.05 | ~$0.34 | 6.80x |

Two things drive the gap, and neither is delegation on its own. **Task size:** at the
same tier the advantage grows from 1.18x on the smallest bugfix to 2.12x on the
multi-file feature, because the worker absorbs volume the orchestrator would otherwise
spend itself. **Tier routing:** the single best result is the mechanical task sent to
the cheapest model. A correction to the price table removed a piece of evidence this
project had been citing: there is no measured cost tie for small surgical work. The cost
case for the delegation floor is therefore weaker than the old table implied; that floor
rests on round-trip overhead - ticket writing, plating, and orchestration tokens spent
supervising - rather than a measured tie.

Honest limits: four tasks on one fixture, all in Python. `terra` was retired in the
GPT-6 migration; these rows keep the tier they actually ran on rather than being
relabelled to a tier that did not measure them. The multi-file task ran on
terra to keep the tier constant against the smaller ones; fire's own table would
arguably route it to sol at the [current blend](skills/receipts/references/prices.md),
and this benchmark does not model what that would have cost.

The worker comparison has 12 verified runs, one per worker per task. Codex had
the lowest estimated total cost on every task shape in this sample and stays
the default. [Worker benchmark and fallback eligibility](bench/WORKERS.md).

Your own runs measure both sides live too: worker tokens from the job log or stream,
orchestration tokens from the session transcript, dollar split at API-list blends on
every receipt. The upstream project published a seeded three-task benchmark reporting
roughly 10-20x on a previous model generation
([sous-chef#2](https://github.com/tomascupr/sous-chef/issues/2)); our own numbers are
far more modest, and ours are the ones we stand behind.

</details>

<details>
<summary><b>What do I see while it cooks?</b></summary>
<br>

An announcement first: what was delegated, to which model and tier, the expected
duration (typically 5-20+ minutes per run at high reasoning effort), and the log
path. You keep working; Claude is re-invoked when the job exits. In a serve,
Claude also posts a one-line progress tick every few minutes, distilled from the
job log. Cancel anytime - Claude kills the job and shows you any partial changes
to keep or revert.

</details>

<details>
<summary><b>Does Claude stop writing code?</b></summary>
<br>

No. Small fixes, prototypes, and anything design-ambiguous stay with Claude - the
routing rules themselves say so. Delegation is announced, never silent - in both
routing modes.

</details>

<details>
<summary><b>How is this different from OpenAI's official codex plugin?</b></summary>
<br>

Three deliberate divergences, each with receipts in
[docs/design.md](docs/design.md): (1) no stop-time review gate - OpenAI's own
README warns it "can create a long-running Claude/Codex loop and may drain usage
limits quickly"; here, review runs inside a pass you explicitly ordered, under a
hard run budget. (2) findings get validated against the actual code before you
see them - raw cross-model reviews over-flag. (3) `/simmer` fills a gap neither
the official plugin nor ralph-loop covers: a delegated implementer inside the
loop with an independent judge outside it.

</details>

<details>
<summary><b>Why not MCP?</b></summary>
<br>

Plain `codex exec` over Bash gives you the sandbox flag, the exit code, stdin for
prompts, and background execution with no extra moving parts. That is why expo
uses a thin wrapper instead of a persistent MCP server.

</details>

<details>
<summary><b>Windows?</b></summary>
<br>

The snippets are POSIX; under Claude Code's Git Bash they should work, but this
is dogfooded on macOS.

</details>

## 📦 What's in the box

```text
skills/serve/         the autonomous pipeline: fire, taste, refire, verify, report
skills/simmer/        the loop: the worker cooks, Claude judges, until the goal passes
skills/fire/          delegation skill + ticket template
skills/taste/         cross-review skill + review prompt template
skills/refire/        fix skill: confirmed findings become a scoped fix run
skills/mise/          setup skill
skills/receipts/      the check: per-run cost receipts + savings table
codex/                Codex delegation profile → ~/.codex/expo.config.toml
templates/            AGENTS.md scaffold, CLAUDE.md routing blocks
docs/design.md        the receipts: sources for every design decision
docs/benchmark.md     how the cost comparison is measured, and what it does not measure
docs/diffscan.md      what the change scan counts, and the lists it counts with
bench/                fixture, task specs and measurements, including bench/workers.jsonl and bench/WORKERS.md
scripts/check.sh      the executable invariant list - CI runs it on every push; `--quiet` prints only FAIL/warn and the summary
scripts/diffscan.py   counted change facts from a diff, for routing a large review
scripts/accounts.py   picks the subscription login for a delegated run and classifies why a run failed
scripts/agy-guard.sh  agy PreToolUse guard - keeps expo worker commands inside the sandbox
scripts/ledger-append.py  measured worker job ledger lines, singly or by idempotent run/scratchpad sweep
scripts/orch-tokens.py  orchestration tokens for one window, from the session transcript
scripts/tab.sh        the running tab across every repo, from ~/.expo/ledger.jsonl - with taste hit rate and the measured skip floor; `--findings` tallies defect classes
scripts/bench.sh      renders the benchmark reports in bench/RESULTS.md and bench/WORKERS.md
scripts/release.sh    the release gate: check, bump, stamp the changelog, publish
scripts/stamp-changelog.py  turns the Unreleased heading into a dated one
```

## 🗑️ Uninstall

`/plugin uninstall expo` removes the skills (and `/plugin marketplace remove expo`
the registration). Using the plugin may also have created (remove by hand if
you're done with them):

- `~/.codex/expo.config.toml` (the delegation profile)
- `~/.expo/ledger.jsonl` (the running tab) and `~/.expo/findings.jsonl` (confirmed findings)
- a "Division of labor (expo, ...)" routing block appended to `~/.claude/CLAUDE.md`
- an `AGENTS.md` scaffold and/or `@AGENTS.md` import line in repos you set up
  (these are yours now - they're useful regardless of the plugin)
- a `.expo/` directory (run receipts, loop state) in repos where a serve or
  simmer ran - git-ignored via `.git/info/exclude`; `rm -rf .expo` per repo when
  you're done with the receipts

## 🤝 Contributing

Field reports welcome - especially Windows, and especially receipts that
contradict [docs/design.md](docs/design.md); it's meant to be corrected.
`scripts/check.sh` is the executable invariant list - run it before a PR (`--quiet` for
just the failures and the summary).

## 📄 License

MIT © Tomas Cupr (original work, sous-chef) & Matěj Štipčák (this fork, expo)
