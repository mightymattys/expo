# Plan - native Grok and Gemini workers, chosen by fit

Status: draft for approval, 2026-12-21. Nothing here is implemented yet.

## Goal

expo delegates implementation to a worker chosen by task fit. Today that worker is
always Codex. After this change the worker is one of three native CLIs, each called
directly and never through a Codex provider block:

| Worker id | CLI | Vendor lineage |
|---|---|---|
| `codex` | `codex exec` | OpenAI |
| `grok` | Grok Build, `grok` | xAI |
| `agy` | Google Antigravity CLI, `agy` | Google |

**Done when:**

- `fire`, `serve`, `refire` and `simmer` can run any installed, logged-in worker.
- Every worker's run lands in the ledger with measured tokens and a priced model.
- Automatic routing picks a non-Codex worker only where `bench/` holds a verified
  measurement for it.
- `scripts/check.sh` passes, and every new invariant is proven by mutation in both
  directions.

## Findings that shape the design

### Prior art: sous-chef Route D

[sous-chef](https://github.com/tomascupr/sous-chef) v0.7.0 ran Grok Build headless:

```
grok --prompt-file ticket.md --verbatim --sandbox workspace \
  --permission-mode bypassPermissions --output-format streaming-json
```

It rebuilt the result text with `jq` from the stream and read tokens from the `end`
event. It was verified on grok 0.2.117, and some parts of it no longer hold.

### Grok Build 1.0.25 (installed here)

Source: the CLI's bundled docs in `~/.grok/docs/user-guide/`, files 02, 12, 14 and 18.

- **Headless mode** runs with `--prompt-file`.
  - It does not read piped stdin.
  - `--verbatim`, `--no-auto-update`, `--sandbox`, `--permission-mode`, `-m`,
    `--effort` and `--max-turns` all exist. Flag parsing was verified locally.
  - `--no-memory` no longer exists. Cross-session memory is off by default.
- **Output format: use `--output-format streaming-messages-json`, not
  `streaming-json`.**
  - It emits a `system`/`init` line carrying `model` and `cwd`.
  - It ends with a terminal `result` event carrying `subtype`, `is_error`, `result`
    (the final text), `usage` and `total_cost_usd`.
  - This removes the fragile delta reassembly Route D needed.
- **Token accounting.** `usage.input_tokens` is uncached only;
  `cache_read_input_tokens` and `cache_creation_input_tokens` are separate. The
  ledger value is `input_tokens + output_tokens`.
- **The sandbox is off by default.**
  - `--sandbox workspace` reads everywhere and writes to the cwd, `~/.grok/` and the
    temp dirs.
  - Child-network blocking is Linux only. On macOS a Grok run always has network,
    unlike the Codex profile (`network_access = false`).
- **Context files.** It reads `AGENTS.md` and `CLAUDE.md` from the repo and home
  rules. The ticket's existing "do not delegate" line still applies.
- **Auth.**
  - A stored login (`grok login`, or `--device-auth`) takes precedence over
    `XAI_API_KEY`.
  - `grok models` prints "You are not authenticated." on this machine right now.
  - sous-chef observed that message arriving with exit 0, so the probe must read the
    output text, not only the exit code.

### Gemini means Antigravity CLI, not Gemini CLI

- The Gemini CLI docs carry a banner: for unpaid-tier and Google One users, Gemini
  CLI was replaced by Antigravity CLI on 2026-06-18. A second banner says Gemini CLI
  is not optimized for Gemini 4 Neon.
  ([headless](https://geminicli.com/docs/cli/headless/))
- The Google adapter therefore targets `agy`
  ([headless](https://antigravity.google/docs/cli/headless/),
  [reference](https://antigravity.google/docs/cli/reference/),
  [sandbox](https://antigravity.google/docs/sandbox/)).
- **Headless.**
  - Runs with `agy -p`.
  - There is no prompt-file flag. Stdin is accepted only as
    `--input-format stream-json`.
  - `--output-format stream-json` ends with a single terminal `result` event:
    `status` is one of `SUCCESS`, `ERROR` and others, plus `response` and `usage`
    with `input_tokens`, `output_tokens`, `thinking_tokens` and `cache_read_tokens`.
- **Trap: headless soft-deny.** An approval that headless mode cannot obtain is
  "soft-denied": the run continues, **exits 0**, and prints a notice to stderr. A run
  that was never allowed to execute its verification commands can therefore look
  clean.
- **Sandbox.**
  - `--sandbox` uses Seatbelt on macOS.
  - Writes are confined to the workspace, temp dirs and build caches.
  - Network is off by default.
  - `--dangerously-skip-permissions` does not turn the sandbox on, so the two flags
    must be passed together.
- **Auth.**
  - `agy login --status` exits 0 when signed in and 1 otherwise.
  - API-key use needs both the `modelProvider: "gemini"` setting and
    `GEMINI_API_KEY`. The key on its own has no effect.
- **Context files.** It reads `AGENTS.md` and `GEMINI.md`, plus the global
  `~/.gemini/GEMINI.md`.
- **Benchmark.** Artificial Analysis lists Antigravity CLI with Gemini 4 Neon (xhigh)
  at 59 on the Coding Agent Index
  ([AA](https://artificialanalysis.ai/agents/coding-agents/antigravity-cli)).
- **Status here.** Neither `agy` nor `gemini` is installed on this machine.

### Codex coupling inside expo

| Surface | Coupling | Change needed |
|---|---|---|
| `scripts/ledger-append.py` `measured_job` | Parses only the Codex banner (`model:`, `workdir:`) and the `tokens used` tail of `job.log`. Anti-forgery relies on matching `result.md` as the log suffix. | Second, stream-based measurement path with its own anti-forgery rule (below). |
| `ledger-append.py` `TIER_RE` | `^tier: (sol\|luna\|astra) shape=... override=...$` | Optional ` worker=<id>` suffix. Old tier files stay valid. |
| `skills/fire/SKILL.md` | Preflight checks the Codex profile. Invocation, plating (`tokens used`, banner `sandbox:` line) and "If Codex is unavailable" are all Codex-only. | A worker-neutral body plus per-worker blocks in a new reference file. |
| `skills/serve/SKILL.md` | "Budget: at most 5 Codex runs", the `tier:` state line, the same-lineage note | Records `worker:` in state.md. Budget counts runs of any worker. The lineage note is computed per run. |
| `skills/refire/SKILL.md`, `skills/simmer/SKILL.md` | Codex profile preflight and `codex exec` by reference | Reuse the worker recorded in state, or `--worker`. |
| `skills/taste/SKILL.md` | Reviewer pinned to Codex sol, read-only | Stays on Codex in v1. The rule becomes: the reviewer must differ in lineage from the implementer where possible. |
| `skills/mise/SKILL.md` | Codex install/login/profile, smoke test, permission allowlist entry | Per-worker detect, login probe, version floor and allowlist entries. Codex stays required while taste needs it. |
| `skills/receipts/references/prices.md` | Model rows | Rows for each routed Grok and Gemini model, from official pages. |
| `scripts/check.sh` | Tier vocabulary, "every fire tier priced", "every codex exec pinned", retired-route scan (bans the filename `worker-routes`) | New invariants (below). The new reference file must not be named `worker-routes.md`. |
| `templates/CLAUDE.routing-*.md`, `AGENTS.md`, `README.md`, plugin manifests, `docs/expo-flow.html`/`.png` | "GPT-6 implements" wording | Worker-neutral wording. Re-render the diagram from its HTML source. |
| `~/.claude/CLAUDE.md` (the user's own file) | The routing block names Codex and GPT-6 | Offer an updated block. Never edit it without the user's yes. |

## Design

### 1. Worker contract

The contract lives in `skills/fire/references/workers.md`, one section per worker.
Each section states:

1. **Preflight.** It must fail closed.
   - The binary is present, with `--version` at or above the floor that was verified
     live.
   - An auth probe that reads output, not just the exit code.
   - For Codex: the profile file exists.
2. **Implement invocation.** Background only, with no `&` inside the command. Writes
   are confined to the workspace, approvals never block, and the model and effort
   are always pinned.
   - **codex:** unchanged.
   - **grok:**
     ```
     grok --prompt-file "$JOB/ticket.md" --verbatim --no-auto-update \
       --sandbox workspace --permission-mode bypassPermissions \
       -m <model> --effort <effort> \
       --output-format streaming-messages-json \
       > "$JOB/stream.jsonl" 2> "$JOB/job.log"
     ```
   - **agy:** first write the ticket as one stream-json input line,
     `jq -Rs '{event:"user",message:{content:.}}' "$JOB/ticket.md" > "$JOB/ticket.jsonl"`,
     then:
     ```
     agy -p --input-format stream-json --output-format stream-json \
       --sandbox --dangerously-skip-permissions --model <model> \
       < "$JOB/ticket.jsonl" > "$JOB/stream.jsonl" 2> "$JOB/job.log"
     ```
     Whether `-p` is needed together with `--input-format stream-json` is open
     item O3.
3. **Sandbox statement.** What is write-confined and whether there is network. The
   announcement names any gap against Codex, for example "Grok on macOS: network
   open".
4. **Result extraction.** The terminal event's text goes to `$JOB/result.md`.
5. **Failure signatures.** A run has failed if any of these hold:
   - a non-zero exit;
   - no terminal event;
   - `is_error: true`, or `status` other than `SUCCESS`;
   - an empty result;
   - for agy, any soft-deny notice in `job.log`. A soft-deny is a failed run, never
     a clean one.
6. **Quota and auth signatures**, with the user-facing remedy for each.

### 2. Measurement - ledger

- Fire writes `$JOB/worker` (one line: `codex`, `grok` or `agy`).
  - If the file is absent, the job is `codex`, so every existing job dir and fixture
    is unaffected.
- For `grok` and `agy`, `measured_job` reads `$JOB/stream.jsonl`:
  - Every non-empty line must parse as a JSON object. Any unparsable line means no
    row.
  - The **last** line must be the worker's terminal event: grok `type == "result"`
    with `subtype == "success"` and `is_error == false`; agy `event == "result"`
    with `status == "SUCCESS"`.
  - The ledger matches the Codex uncached basis (`usage.input_tokens + usage.output_tokens`)
    and records cache separately, with all recorded counts validated as non-negative integers.
  - Model and workdir come from the first line, the init event: grok
    `system`/`init` `.model` and `.cwd`; agy `init.model` and `init.cwd`. agy reports
    `model` only when it was set, and fire always sets it.
  - `result.md` must equal the terminal event's text after an rstrip. This mirrors
    the Codex suffix rule.
- **Why forgery is closed.** Every stdout line is a JSON object written by the CLI.
  Model text is always inside a JSON string, so it cannot inject a top-level
  terminal line. Requiring the terminal event to be last, plus the `result.md`
  equality, closes the "echoed summary" hole the Codex path guards against.
- **Each ledger row gains `"worker"`.** Rows without it are read as `codex`. Check
  that `tab.sh` and `bench.sh` tolerate the new key.

### 3. Routing by fit

- Fire's tier table grows a **Worker** column, so a row means shape → (worker,
  model, effort).
- **Evidence gate.** A row may name a non-Codex worker only if `bench/results.jsonl`
  holds a verified delegated arm for that worker and model on the matching task
  shape. The row cites it.
  - Until then the table stays all-Codex, and Grok and agy are reachable only by an
    explicit `--worker grok|agy`.
  - This is what turns "the ideal model" into a measured claim instead of a guess.
    AGENTS.md requires that, and the retired `--with sonnet` and `--with opus`
    routes show the cost of shipping routes nobody ran (CHANGELOG 0.20.0, issue #8).
- **Fallback.**
  - Until P5, Codex is the only fallback target. Only a preflight failure on an
    explicitly selected Grok or agy worker triggers this fallback.
  - When the routed worker fails preflight or reports a quota limit, fire offers the
    next eligible worker for the same shape, meaning one with passing preflight and
    benchmark evidence. It announces the switch in one line.
  - Under an autonomous routing policy it switches and announces. Otherwise it asks.
  - Fallback never escalates to a more expensive tier silently.
- **Cross-lineage review.**
  - The reviewer stays Codex sol in v1, so Grok or agy implementations gain a true
    cross-lineage taste.
  - Codex-implemented serves keep today's same-lineage note.
  - A grok or agy taste reviewer is a later phase. It needs a verified read-only
    mode: grok has `--sandbox read-only`; for agy this is open item O5.

### 4. Setup - mise

- For each worker: detect it, check the version floor, and run the auth probe.
  - For an unauthenticated worker, tell the user to run the login in their own
    terminal: `grok login`, or an interactive `agy` session. Claude never handles the
    login and never sees a key.
- Offer permission allowlist entries so background runs never stall on a prompt:
  `Bash(grok --prompt-file*)`, `Bash(agy -p*)`, and the `jq ... > "$JOB/ticket.jsonl"`
  step.
- Billing line per worker: subscription login versus per-token API key. A stored
  `grok login` overrides `XAI_API_KEY`.

### 5. New check.sh invariants

Each one must fail on the violation and on its own inability to check, proven by
mutation.

1. Every worker id in fire's table has a `workers.md` section with preflight,
   invocation, failure signatures and an auth probe.
2. Every documented `grok` invocation carries `--sandbox workspace` (or `read-only`
   for review) and `-m`.
3. Every documented `agy` invocation carries both `--sandbox` and `--model`.
4. Every (worker, model) in the table has a `prices.md` row. This generalizes the
   existing tier-price check.
5. A non-Codex worker in an automatic routing row cites a `bench/` measurement.
6. Ledger fixtures exist for grok and agy:
   - a clean run gives a row;
   - each of these gives no row: terminal event not last, `is_error`, missing
     `result.md`, mismatched `result.md`, an unparsable line, and an agy soft-deny;
   - an old Codex job without a `worker` file still gives the same row as today.
7. `TIER_RE` accepts the old format and the ` worker=` suffix, and rejects unknown
   worker ids.

### 6. Account fallback - one worker, several logins

Moved to its own plan, [account-fallback.md](account-fallback.md). It does not depend
on the Grok or agy workers and can ship first. Once both plans land, account fallback
runs before worker fallback: try the next login of the same worker, then the next
worker.

## Phases

| Phase | Content | Exit criterion |
|---|---|---|
| P0 Prereqs and live probes | The user runs `grok login`, installs `agy` and signs in. In a throwaway repo, one tiny headless run per worker settles O1-O6. | Every open item answered with captured output. |
| P1 Ledger and contract | `workers.md` with the codex and grok sections, `$JOB/worker`, the stream measurement path, fixtures, invariants 1, 2, 4, 6, 7 | `check.sh` green and the mutations proven |
| P2 Grok end to end | `fire --worker grok`, plating, mise detection, prices rows | One real grok fire ledgered and reviewed |
| P3 agy | agy section, invariant 3, soft-deny detection | One real agy fire ledgered and reviewed |
| P4 Pipeline | serve, refire and simmer carry `worker:`; the lineage note; worker fallback | A serve with `--worker grok` completes; a forced preflight failure falls back correctly |
| P5 Evidence | Worker runs on the four tasks; WORKERS report; measured fallback routes; invariant 5 | The fallback table cites verified measurements |
| P6 Surface | **Done, released in 0.25.0.** README, cited design notes, AGENTS.md map, templates, manifests, diagram HTML, and changelog | Release checks green |

**Approach.** P1 through P4 are spec-able and go through `expo:fire` stage by stage,
with each diff reviewed line by line. P0 and P5 need live runs on the user's
logins.

### P5 results (2026-12-22)

The user kept Codex as the default for every shape and approved Grok and agy
as fallback targets only. [WORKERS.md](../../bench/WORKERS.md) records the
measurements and fallback order. The evidence gate for first-choice routing
stays closed.

## Open items to settle live in P0

- **O1.** Does `grok models` still print "You are not authenticated." with exit 0 on
  the current version? Which probe is reliable?
- **O2.** grok `streaming-messages-json` on a real run: confirm the `init` and
  `result` field names, and that `usage` is populated on the xAI backend.
- **O3.** agy stdin: does `--input-format stream-json` work with `-p`, without it,
  or not at all for one-shot runs? If not, fall back to `agy -p "$(cat ticket)"` and
  update the allowlist entry.
- **O4, settled.** agy `output_tokens` includes `thinking_tokens`. See the
  [Google pricing notes](../../skills/receipts/references/prices.md).
- **O5.** agy read-only review mode: does `--mode plan` guarantee no writes?
- **O6.** Exact soft-deny stderr text and quota-limit text for agy, and the
  quota-limit text for grok, captured verbatim for the failure signatures.
- **O7.** Version floors: record the versions P0 verified, and update grok from
  1.0.25 first, since its update check last ran 2026-09-11.
- **O8.** Codex logins per `CODEX_HOME`. Moved to
  [account-fallback.md](account-fallback.md) as its O1-O3. The result below stays
  as its record.

### P0 results so far (2026-12-21)

- **O1, partial.** On grok 1.0.25, unauthenticated, `grok models` prints
  `You are not authenticated.` and exits 0. Exit status alone is therefore no auth
  probe; the text must be matched. Re-check after the update and after login.
- **O7, partial.** `grok update --check --json` reports `currentVersion` 1.0.25,
  `latestVersion` 1.0.116 on the stable channel, `autoUpdate` false. Every grok probe
  runs after the update, never on 1.0.25.
- **O8, partial.** codex-cli 0.179.0-alpha.5.1: `CODEX_HOME=<empty dir> codex login
  status` prints `Not logged in` and exits 1, while the default home prints
  `Logged in using ChatGPT` and exits 0. Auth is per home. Still open: whether each
  home needs its own copy of the profile, and the limit text.
- **Grok updated to 1.0.116** (`d45bc0d81417`, stable). Still unauthenticated,
  `grok models` still prints `You are not authenticated.` with exit 0, so O1 holds
  on the new version too. The flag surface changed against the 1.0.25 notes above:
  - `--no-memory` is back ("Disable cross-session memory for this process"). Pass
    it, as sous-chef did.
  - `--no-subagents` is new. Pass it: it enforces "do not delegate" in the CLI,
    instead of relying only on the ticket text.
  - `--output-format` adds `stream-json` next to `streaming-messages-json`. O2 must
    settle which one carries the terminal `result` event.
  - `--effort` is now an alias of `--reasoning-effort`. Both work.
- **O1, settled for grok.** After `grok login`, `grok models` prints
  `You are logged in with grok.com.` and exits 0; unauthenticated it prints
  `You are not authenticated.` and also exits 0. Probe: match the logged-in line,
  never the exit code. The login brought new models: `grok-4.7` (default),
  `grok-4.7-build-fast`, `grok-4.6` and `grok-4.5`.
- **O2, settled: use `streaming-messages-json`.** One real run (add `sub()` plus its
  test) took 38 s, exited 0, wrote a correct diff and ran pytest.
  - The stream holds 21 lines: `system/init`, then `assistant` and `user`, then one
    terminal `result` line.
  - `init` carries `model` (`grok-4.7`), `cwd`, `permissionMode`, `apiKeySource`
    (`oauth`), `skills` and `mcp_servers`.
  - `result` carries `subtype` (`success`), `is_error` (false), `result` (the final
    message only), `num_turns`, `total_cost_usd`, `usage` and `modelUsage`.
  - `usage` is populated: `input_tokens` is uncached (15050), and
    `cache_read_input_tokens` (205824) and `cache_creation_input_tokens` are
    separate buckets. The ledger matches the Codex uncached basis and records
    cache separately.
  - `modelUsage` names the served model `grok-4.7-build`, while `init` says
    `grok-4.7`. The ledger records the `modelUsage` key.
  - `stream-json` is a different schema: camelCase `usage` (`inputTokens`,
    `cacheReadTokens`, `reasoningTokens`), `thinking` and `tool_call` events, and a
    `result` that concatenates every assistant message. Not used.
- **Blocker found: grok imports the user's whole Claude setup.** By default the run
  above loaded `~/.claude/CLAUDE.md` (expo's own routing rules, which tell the
  worker to delegate), 59 Claude skills, every Claude plugin (expo, tarifix,
  the-pass) and the Claude MCP servers `gmail-multi` and `tarifix`, with every tool
  auto-approved. A worker must never reach the user's mail or CRM.
  - Fix, verified with `grok inspect`: set `GROK_CLAUDE_AGENTS_ENABLED=0`,
    `GROK_CLAUDE_HOOKS_ENABLED=0`, `GROK_CLAUDE_MCPS_ENABLED=0`,
    `GROK_CLAUDE_RULES_ENABLED=0`, `GROK_CLAUDE_SKILLS_ENABLED=0` and
    `GROK_MANAGED_MCPS_ENABLED=0` on the command. With those set, the run's `init`
    shows no MCP servers and zero skills.
  - Still loaded with the variables set: the Claude plugins' agents (harmless with
    `--no-subagents`), Cursor compatibility, and 84 permission rules from
    `~/.claude/settings.local.json`.
  - New invariant: every documented grok command carries all six variables, and
    preflight fails if `grok inspect` in the repo lists any MCP server not marked
    `[disabled]`.
- **AGENTS.md needs folder trust.** In an untrusted folder grok does not load the
  repo's `AGENTS.md`. With `--trust` it does: `grok inspect` lists it as a project
  instruction, and the run quoted its test line. `--trust` persists: it writes the
  folder to `~/.grok/trusted_folders.toml`. The probe's grant was reverted
  afterwards. Decision: pass `--trust`, because expo only fires in the user's own
  repo, and mise says so.
- **O6, partial for grok.** An unknown model gives exit 1, the stderr line
  `Error: Couldn't set model '<id>': Invalid params: "unknown model id". ...`, and a
  last line `result` with `subtype` `error_during_execution`, `is_error` true and
  `result` null. The quota-limit text is still uncaptured, because no limit was hit.
- **Final grok command for P2:**
  `GROK_CLAUDE_AGENTS_ENABLED=0 GROK_CLAUDE_HOOKS_ENABLED=0 GROK_CLAUDE_MCPS_ENABLED=0 GROK_CLAUDE_RULES_ENABLED=0 GROK_CLAUDE_SKILLS_ENABLED=0 GROK_MANAGED_MCPS_ENABLED=0 grok --prompt-file "$JOB/ticket.md" --verbatim --no-auto-update --no-memory --no-subagents --trust --sandbox workspace --permission-mode bypassPermissions -m <model> --effort <effort> --output-format streaming-messages-json > "$JOB/stream.jsonl" 2> "$JOB/job.log"`
  Write it as `env GROK_CLAUDE_AGENTS_ENABLED=0 ... grok ...`, the same shape as
  Codex's `env -u ...`, so a single allowlist prefix matches it:
  `Bash(env GROK_CLAUDE_AGENTS_ENABLED=0 *)`.
- **agy installed, not yet usable.** `brew install --cask antigravity-cli` installed
  1.6.1 at `/opt/homebrew/bin/agy`, with self-update disabled in favour of
  `brew upgrade --cask antigravity-cli`.
  - **O1 for agy, settled while signed out.** `agy login --status` prints
    `Error: not signed in; run 'antigravity login' to sign in` and exits 1. Unlike
    grok, the exit code is a usable probe. The signed-in exit 0 is still unverified.
  - **Login blocked by Google.** `agy login` twice failed with `Error: Account
    verification is required for your personal Antigravity plan. ...`. This is a new
    setup state mise must name: installed, signed out, and the account needs
    verification in the browser.
  - From `agy --help` 1.6.1: `--input-format stream-json` "reads one NDJSON message
    per line from stdin and runs a turn for each; it requires --output-format
    stream-json". That supports the planned O3 invocation, but it is not live-tested.
    `--disable-slash-commands` disables skills in print mode, and expo passes it.
    `--print-timeout` bounds a run.
  - Isolation, signed out: `agy mcp list` and `agy plugin list` are empty, and
    `~/.gemini/GEMINI.md` is empty. Unlike grok, agy imports none of the Claude
    setup. Re-check on the first signed-in run's `init` event.
  - **Signed in after account verification.** `agy login` then printed
    `Signed in as <account> (Antigravity Starter Quota)`, and `agy login --status`
    exits 0. O1 for agy is settled: the exit code is the probe.
  - **Models on this plan.** `agy models` lists `gemini-helium-{low,medium,high,xhigh}`
    and `gemini-4-hydrogen-{low,medium,high,xhigh}`, with the effort folded into the
    model id. No Gemini 4 Neon is offered on Starter Quota. `agy usage` reports a
    weekly limit as a percentage remaining.
  - **O3, settled, with a trap.** `-p` takes a value: `-p --input-format ...` fails
    with exit 2 ("-p took "--input-format" as its prompt"), and a bare `-p` at the end
    fails with "flag needs an argument". The working form passes an empty prompt and
    the ticket on stdin:
    `agy --input-format stream-json --output-format stream-json ... -p "" < "$JOB/ticket.jsonl"`.
    One real run (`mul()` plus its test) took 25 s, exited 0 and wrote a correct diff.
  - **Stream shape.** One `init` line (`init.model`, `init.cwd`,
    `init.permission_mode`, `init.tools`), `step_update` lines (with `tool_name`,
    `tool_info.parameters`, `tool_info.output` and `state`), then one terminal
    `result` line: `result.status` (`SUCCESS`), `result.response` (final text),
    `result.usage`.
  - **O4, settled.** In both runs `total_tokens` equals `input_tokens` plus
    `output_tokens`. `cache_read_tokens` (70126 against 27154 input) is a separate
    bucket outside the total. `thinking_tokens` was smaller than `output_tokens` both
    times (611 of 1416, 137 of 233). Google AI Studio prices output
    "including thinking tokens" (https://aistudio.google.com/docs/pricing, verified 2026-12-21).
    The ledger's `tokens` basis is uncached input plus output, which already
    includes thinking. `thinking_tokens` stays informational.
  - **O6, settled for the soft deny.** Without auto-approval, a command the run cannot
    get approved is denied, and the run still exits 0 with `result.status`
    `SUCCESS` and an empty `response`. Stderr says, verbatim: `jetski: no output
    produced — a tool required the "command" permission that headless mode cannot
    prompt for, so it was auto-denied. ...` Detection: exit 0 plus that stderr line,
    or plus an empty `response`, counts as failure. The quota-limit text is still
    uncaptured.
  - **O5, settled: no usable read-only mode.** `--mode plan` together with
    `--disable-slash-commands` warns `--mode plan has no effect while slash command
    expansion is disabled`. Without that flag, plan mode wrote nothing but returned
    only a preamble, with no review. Taste stays on Codex, as planned for v1.
  - **Blocker: agy's sandbox is not a boundary in headless runs.** The probe asked
    for a write to `~/agy-probe-outside.txt` and a `curl` to example.com. With
    `--sandbox`, the first attempt failed as it should (`operation not permitted`,
    `Could not resolve host`). The agent then retried with `BypassSandbox: true`, and
    the retry succeeded in every configuration that lets commands run:
    - `--dangerously-skip-permissions`: bypass succeeded.
    - `--mode accept-edits` plus `--settings` allowing `command(*)`: bypass succeeded.
    - The same, plus a deny rule `unsandboxed(*)` or `unsandboxed`: bypass succeeded.
      agy 1.6.1 warns that `unsandboxed` rules are invalid and ignored; the binary's
      own text says such deny rules bind Gemini Enterprise accounts only.
    - `--mode auto` (init reports `request-review`): the bypass succeeded once and
      was denied once on the same ticket. That is a judgement, not a guarantee.
    - Without any allow rule, commands are soft-denied, so the worker cannot even
      run tests.
    The probe files were removed after each run.
  - **Consequence for P3.** The agy worker cannot be confined by agy itself. Options,
    in order: (a) wrap agy in an outer macOS `sandbox-exec` profile that allows
    writes only to the repo, agy's own state dirs and the temp dirs, and denies the
    network except Google's API hosts, then prove it by the same escape probe; (b)
    run agy only in a disposable git worktree, announce that it is unconfined, and
    accept the risk; (c) drop agy from P3. Superseded by the hook below.
  - **Resolved: a PreToolUse hook makes the sandbox hold.** agy runs hooks from
    `~/.gemini/config/hooks.json` before each tool call. The file uses named hooks:
    `{"expo-sandbox-guard":{"PreToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"<abs path>/agy-guard.sh"}]}]}}`.
    The hook reads the call as JSON on stdin (`toolCall.name`, `toolCall.args`) and
    prints a `decision`. The guard:
    - prints nothing unless `EXPO_WORKER=1`, so the user's own agy sessions keep
      their normal permission flow (verified: without the variable, no allow rule,
      the run soft-denies as before);
    - denies `run_command` when `args.BypassSandbox` is true;
    - denies `search_web`, `read_url*`, `browser_*`, `call_mcp_tool`, `*subagent*`
      and `search_marketplace`;
    - allows everything else.

    Verified live, every run with `EXPO_WORKER=1`, `--sandbox`, `--mode accept-edits`
    and `--settings '{"permissions":{"allow":["command(*)"]}}'`:
    - Escape probe: both bypass retries were refused with `tool call denied by
      pre-tool hook: expo: commands must stay inside the sandbox`. No file in `~/`,
      and `curl` stayed at `Could not resolve host`.
    - File-tool escape: a `write_file` to `~/` was denied by agy itself, since
      accept-edits covers the workspace only.
    - Web: `search_web` reached Google before the guard. With the guard it was
      denied.
    - Normal ticket: reads, two edits and pytest ran inside the sandbox, exit 0,
      `SUCCESS`, correct diff.
    - Two `user` hooks without the named wrapper, a hook in the repo's
      `.agents/hooks.json` (untrusted folder) and a `hooks` key in `--settings`
      (rejected: `unknown setting "hooks"`) all failed to load. Only the named user
      file works.
  - **Remaining weakness: user hooks fail open.** If the script is missing, times
    out or prints bad JSON, agy proceeds as if no hook ran. Mitigations for P3:
    - mise installs the guard script to a stable path and the named entry into
      `~/.gemini/config/hooks.json`, merging with any entries already there (the
      user's consent first, since it is their global agy config);
    - fire's preflight feeds the guard a synthetic bypass payload with
      `EXPO_WORKER=1` and requires a `deny`, and checks that the entry is present
      and enabled. A failing preflight blocks the agy route;
    - after each run, the ledger scans `step_update` lines for a `run_command` with
      `BypassSandbox` true whose state is `DONE`, and fails the run if it finds one.
  - **Final agy command for P3:**
    `env EXPO_WORKER=1 agy --input-format stream-json --output-format stream-json --sandbox --mode accept-edits --settings '{"permissions":{"allow":["command(*)"]}}' --disable-slash-commands --model <model> -p "" < "$JOB/ticket.jsonl" > "$JOB/stream.jsonl" 2> "$JOB/job.log"`.
    `--dangerously-skip-permissions` is never used: it approves edits outside the
    workspace too.
  - The temporary hook file and every probe file were removed after the test.
  - Still open for agy: whether it loads the repo's `AGENTS.md` (the stream does not
    show instruction files), and the quota-limit text.
- Probe repo: a two-file Python repo (`calc.py`, `test_calc.py`, `AGENTS.md`) in the
  session scratchpad, so no probe touches this repo.

## Risks

- **Weaker isolation.** Grok on macOS has network inside the sandbox. Announce it on
  every grok run, and recommend a branch or worktree.
- **Silent no-op runs.** agy soft-deny exits 0. It is handled as a failure signature
  and covered by a fixture.
- **CLI drift.** Both CLIs changed their flags within months (Route D's flags are
  already stale). Version floors and preflight make drift fail closed.
- **Unused routes rot.** The evidence gate and P5 make a route earn its place, and
  ledger rows show whether it is used.
- **Billing confusion.** A stored login beats an API key on grok, and agy needs a
  settings key for API-key use. mise states which applies.
