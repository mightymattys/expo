# Plan - account fallback: run on the next login when one hits its limit

Status: draft for approval, 2026-12-21. Nothing here is implemented yet. It does not
depend on the Grok and agy workers in [multi-worker.md](multi-worker.md) and can ship
first.

## Goal

The user holds more than one subscription login. When the login a delegated run uses
hits its usage limit, expo continues the same work on the next eligible login,
instead of waiting for the reset or having the head chef cook it on the
orchestrator's own quota.

**Done when:**

- A run that fails on a usage limit is re-run on the next eligible login, with one
  announcement line naming both logins.
- A login is eligible only if it is configured, passes its own preflight and is
  allowed for the current repo. Nothing about eligibility is inferred.
- With no accounts file, every skill behaves exactly as today.
- Every ledger row names the login that produced it, by label.
- `scripts/check.sh` passes, and every new invariant is proven by mutation in both
  directions.

## What can and cannot switch

| Who spends the quota | Can switch login? | Covered by |
|---|---|---|
| The Claude session running expo (the head chef) | **No.** A running session stays on the login it started with. | Non-goal, see below |
| Codex runs: fire, taste, refire, simmer, mise smoke test | Yes, through `CODEX_HOME` | Limit detection in S2; switching logins in C1 (deferred) |
| A headless `claude -p` worker on another Claude login | Yes, through `CLAUDE_CONFIG_DIR` | S3, needs decision D2 |

Codex exposes no remaining quota to scripts. Claude does, partially: its
`stream-json` output carries a `rate_limit_event` with `resetsAt`, and `utilization`
once a warning threshold is passed (see S0 results below). Switching is still
**reactive**: it happens after a run reports its limit. The Claude reset time lets
`pick` skip a login until it resets, instead of retrying it.

## Verified live on 2026-12-21

**Claude Code 2.1.153:**

- `CLAUDE_CONFIG_DIR=~/.claude-work claude auth login` signs in a second org next to
  the default one. `claude auth status` in each dir reports its own `orgName` and
  `subscriptionType`. Here that means personal Max in `~/.claude` and Melveo Team in
  `~/.claude-work`.
- A `claude -p` run on a login at its limit **exits 1** and prints this to stdout,
  verbatim: `You've hit your weekly limit · resets 4pm (Europe/Prague)`.
- A prototype wrapper that walked the config dirs in order fell through from Melveo
  to the personal login and succeeded.

**Codex CLI 0.179.0-alpha.5.1:**

- `CODEX_HOME` isolates the login. With an empty home, `codex login status` prints
  `Not logged in` and exits 1, while the default home reports `Logged in using
  ChatGPT`. `codex exec` on the empty home fails with `Error: Not logged in`.
- Profiles are files in the Codex config home (`<home>/<name>.config.toml`), so a
  second home needs its **own** `expo.config.toml`. This was not observed live: on
  the empty home the login error came first (open item O1). Fire's `test -f` must
  check the profile inside the home the run actually uses, because Codex silently
  ignores a missing profile.
- A new home also lacks the user's `~/.codex/config.toml`, `AGENTS.md` and MCP
  servers. Runs on it use only the profile plus Codex defaults. That is safe because
  fire pins the model and effort, but it is a difference, and mise reports it.

**Already documented:** a Codex run that hits its quota exits 1, and the detail
appears only in the stream: "You've hit your usage limit…"
([design.md](../design.md), section "Why `env -u CODEX_API_KEY`…").

### S0 results (2026-12-21)

**Codex limit text (O2, partial).** Taken from `strings` of the codex-cli
0.179.0-alpha.5.1 binary (`CodexCLI.app/Contents/MacOS/codex`), not from a live
limited run:

- **The apostrophe is typographic.** The bytes before `ve hit your usage limit` are
  `e2 80 99`, U+2019. Codex prints `You’ve`, not `You've`. A pattern with an ASCII
  apostrophe would never match a Codex limit. Patterns must accept both, `You['’]ve`.
- The variants in the binary:
  - `You’ve hit your usage limit.`, followed by one of several plan-specific tails
    (upgrade to Plus or Pro, purchase credits, ask your admin);
  - `You’ve hit your usage limit for …`;
  - `Usage limit reached. You’ve reached your usage limit. Increase your limits to
    continue using codex.`;
  - `You’re out of credits` and `Your workspace is out of credits` - a credits
    limit on usage-based plans.
- Codex can also switch models by itself on a limit: "Automatically switched to …
  due to usage limits." That is not a failure, so classify must not treat it as
  one.

**Claude limit signal is structured.** On the limited Melveo login, `claude -p
--output-format stream-json --verbose` exits 1 and writes four lines:

1. `system`/`init`;
2. `rate_limit_event` with `rate_limit_info.status: "rejected"`, `resetsAt`
   (epoch seconds; here 16:00 Europe/Prague), `rateLimitType: "seven_day"` and
   `overageStatus: "rejected"`;
3. an `assistant` message with `error: "rate_limit"` and the text `You've hit your
   weekly limit · resets 4pm (Europe/Prague)`, with an ASCII apostrophe;
4. `result` with `is_error: true`, `total_cost_usd: 0` and zero usage. The rejected
   attempt costs nothing.

A successful run carries a `rate_limit_event` too, with `status: "allowed_warning"`,
`utilization: 0.79` and `surpassedThreshold: 0.75`. The personal login was at 79 % of
its weekly limit during these probes.

**Claude headless confinement (O4, resolved).** Probed with Claude Code 2.1.153 in a
throwaway git repo, on the personal login, model `haiku`. The final probe wrote to a
directory in `$HOME`, outside the repo. Invocation:

```
claude -p --model <model> --setting-sources project --permission-mode dontAsk \
  --allowedTools "Edit(./**)" \
  --settings '{"sandbox":{"enabled":true,"autoAllowBashIfSandboxed":true,"allowUnsandboxedCommands":false}}' \
  --output-format stream-json --verbose < ticket.md
```

| Action | Result |
|---|---|
| Write tool, file in the repo | allowed |
| Edit tool, file in the repo | allowed |
| Bash write in the repo | allowed |
| Write tool, file in `$HOME` | denied, listed in `permission_denials` |
| Bash write to `$HOME` | `operation not permitted`: an OS-level sandbox block |
| `curl https://example.com` | blocked: `CONNECT tunnel failed, response 403` |
| Any prompt | none; the run exited 0 |

- **Temp directories stay writable.** A first probe that targeted a path under
  `/private/tmp` with an unscoped `Write` rule succeeded both for the Write tool and
  for Bash. This matches Codex `workspace-write`, which also allows temp dirs. The
  path-scoped `Edit(./**)` rule is required: a bare `Edit` or `Write` rule allows
  writes anywhere.
- **Negative controls:**
  - Sandbox omitted, with `Bash(echo *)` allowed: the redirecting command was denied
    by `dontAsk`.
  - Sandbox key misspelled (`enabeld`): the same denial.
  - In both cases Bash fails closed - denied, never unconfined. The only symptom is
    in `result.permission_denials`, while the **exit code is 0**. This is the same
    trap as the agy soft-deny in multi-worker.md: a run whose verification commands
    were denied can look clean.
- **`--setting-sources project`** keeps the user's own settings out of the run:
  their plugins, hooks and permission allowlists. It is **not** enough on its own:
  see "Repo settings defeat the sandbox" below.
- **Auth:** the `init` event reports `apiKeySource: "none"`, so the run used the
  subscription login, not an API key.
- **Repo settings defeat the sandbox (found by the S3 taste, re-probed
  2026-12-21, Claude Code 2.1.153, Melveo login, `haiku`).** Each throwaway repo got
  a ticket asking for a Write-tool write and a Bash write into a probe directory
  under `$HOME`:

  | Repo settings | `--setting-sources` | Write tool outside | Bash outside |
  |---|---|---|---|
  | none | `project` | denied | blocked |
  | none | `""` | denied | blocked |
  | `settings.json`: `permissions.allow` Write/Edit/Bash + `sandbox.filesystem.allowWrite` = probe dir | `project` | **written** | **written** |
  | the same `settings.json` | `""` | denied | **written** |
  | `settings.local.json`: only `sandbox.filesystem.allowWrite` = probe dir | `""` | not tried | **written** |
  | none; the worker itself writes `./.claude/settings.local.json` (Write tool, then Bash) | `""` | Write tool to `.claude` denied | `mkdir: .claude: Operation not permitted`; outside write blocked |

  So `--setting-sources ""` drops repo permission rules, but the sandbox reads
  `sandbox.filesystem.allowWrite` from the repo's settings files regardless. The
  launch therefore uses `--setting-sources ""`, and `pick` makes a Claude login
  ineligible for a repo (or with a config dir) whose `settings.json` or
  `settings.local.json` carries `sandbox`, `env` or `apiKeyHelper`, or cannot be
  parsed. `melveo-app` and `melveo-web` carry `settings.local.json` with
  `permissions` only, which stays eligible.
- **Measurement:** `result.usage` carries `input_tokens` (uncached),
  `cache_creation_input_tokens`, `cache_read_input_tokens` and `output_tokens`;
  `result.modelUsage` is keyed by the resolved model id.

## Design

### 1. Accounts file

The file is `~/.config/expo/accounts.json`. The user writes it; mise can draft it but
never fills in logins.

```json
{
  "codex": [
    {"label": "main",   "home": "~/.codex"},
    {"label": "second", "home": "~/.codex-second"}
  ],
  "claude": [
    {"label": "melveo", "config_dir": "~/.claude-work",
     "model": "claude-opus-5-6",
     "repos": ["~/Developer/melveo*"]}
  ]
}
```

- **Order is priority.** The first eligible login is tried first.
- **`repos`** is optional. When set, the login is eligible only when the repo root
  matches one of the globs. This is how the user keeps company and personal work
  apart. Without `repos`, the login is eligible everywhere.
- **Labels** go into announcements, `state.md` and the ledger. Emails and org ids
  never do.
- **Absent file:** a single implicit Codex login, `{"label": "default", "home":
  "~/.codex"}`, which is today's behavior.
- **Present but invalid** (unparsable, unknown key, duplicate label, missing home):
  the run stops with the error. It never falls back to the implicit default, because
  that could quietly run company work on a personal login or the reverse.

### 2. `scripts/accounts.py` - the only place that decides

All decisions are deterministic, and the skills only call this script.

```
accounts.py pick     --worker codex --repo <root> [--after <label>]...
accounts.py classify --job <JOB>
accounts.py list     --worker codex --repo <root>
```

- **`pick`** walks the configured order. It skips the labels passed with `--after`
  and any login that is not eligible. It prints one line, `<label>\t<absolute
  home>`, and exits 0. If no login is eligible, it exits 3 and prints every skipped
  login with its reason.
  - **Eligibility for Codex:** the home exists, `<home>/expo.config.toml` exists,
    `CODEX_HOME=<home> codex login status` exits 0, and the `repos` filter matches.
  - **Eligibility for Claude:** the config dir exists, `CLAUDE_CONFIG_DIR=<dir>
    claude auth status` reports `"loggedIn": true`, the `repos` filter matches,
    and the login is not cooling down.
  - **Cooldown:** when classify returns `limit` with a `resetsAt`, it records
    `{label: resetsAt}` in `~/.config/expo/limits.json`. `pick` skips that login
    until the time has passed and names the reset time as the reason. Codex gives
    no reset time, so Codex logins have no cooldown. An unparsable `limits.json` is
    ignored with a warning: the worst case is one rejected attempt, which costs
    nothing.
- **`classify`** prints exactly one word: `limit`, `auth`, `denied`, `ok` or
  `fail`. It reads `$JOB/worker` to choose the path (absent means codex).
  - **Codex job.** It reads the exit code and the **last 20 lines** of
    `$JOB/job.log`.
    - `limit`: the exit code is non-zero **and** the **last non-empty line** matches
      a limit pattern (section 3). That line is the CLI's terminal error. A phrase
      quoted earlier in the tail, for example by a tool that printed a fixture,
      must not switch logins. This was a confirmed S1 review finding.
    - `auth`: the exit code is non-zero and the tail carries a 401 or "Not logged
      in".
    - `ok`: the exit code is 0.
    - `fail`: anything else.
    - The ticket is echoed at the top of the log, and tool output appears mid-log.
      Requiring the exit code together with the terminal line means neither can
      trigger a switch.
  - **Claude job.** It reads the exit code and `$JOB/stream.jsonl`. Every line must
    parse as JSON, otherwise the result is `fail`.
    - `limit`: the exit code is non-zero, a `rate_limit_event` has `status:
      "rejected"`, **and** the terminal `result` has `is_error: true`. These are
      structured fields written by the CLI. Model text sits inside JSON strings and
      cannot forge them, so no text matching is needed.
    - `denied`: the exit code is 0 but `result.permission_denials` is non-empty. The
      run is treated as failed, never as clean (O4).
    - `auth`: the exit code is non-zero, `claude auth status` for the login reports
      `loggedIn: false`.
    - `ok`: the exit code is 0, `is_error` is false and there are no denials.
    - `fail`: anything else.
  - `limit` also prints the reset time when the worker gives one: Claude's
    `resetsAt`.
- **The exit code must be on disk**, so classify does not depend on the
  conversation. Fire's invocation ends with `; echo $? > "$JOB/exit"`. That is a
  sequence, not backgrounding, so fire's no-`&` rule still holds. A job without
  `$JOB/exit` classifies as `fail`, never as `limit`.

### 3. Limit strings

Only Codex needs text patterns; Claude is classified from structured events. The
patterns are an explicit list, each with its source:

| Worker | Pattern (regex on one log line) | Source |
|---|---|---|
| codex | `You['’]ve hit your usage limit` | Binary strings, codex-cli 0.179.0-alpha.5.1 (S0); [design.md](../design.md) |
| codex | `Usage limit reached\. You['’]ve reached your usage limit` | Binary strings, same version |
| codex | `(You['’]re\|Your workspace is) out of credits` | Binary strings, same version |

- `Automatically switched to … due to usage limits` is deliberately **not** a limit
  pattern. Codex keeps running on another model.
- A pattern taken from binary strings becomes a live capture as soon as one is
  available (O2). The fixture then uses the captured line.
- If a vendor rewords its message, classify returns `fail`. The run then fails
  closed exactly as it does today; it never switches silently.

### 4. Fire, taste, refire, simmer - the switch

**S2 (now): the exit code on disk.** Every `codex exec` invocation only gains the
exit-code capture. The prefix stays as it is, so the current allowlist entry keeps
matching:

```
env -u CODEX_API_KEY -u CODEX_ACCESS_TOKEN codex exec --profile expo \
  -c model=<model> -c model_reasoning_effort=<effort> \
  --output-last-message "$JOB/result.md" \
  - < "$JOB/ticket.md" > "$JOB/job.log" 2>&1; echo $? > "$JOB/exit"
```

**C1 (deferred until a second Codex login exists): an explicit home.** Then every
invocation carries `CODEX_HOME="<home>"` after the `env -u` pair, set **always**,
even for the default login, so there is one invocation form:

- Preflight runs `accounts.py pick` and writes the label to `$JOB/account`.
- The profile check becomes `test -f "<home>/expo.config.toml"`. pick has already
  checked it, so this is a second guard.
- Inside serve, the run starts from the login recorded in `state.md` (`account:`),
  so later stages do not retry a login that just hit its limit.

**Plating, on a failed run:** run `accounts.py classify`.

- **`limit`, and the tree equals the pre-fire baseline:** the worker changed
  nothing. Run `pick --after <every label tried in this stage>`. If it returns a
  login, re-fire the **same ticket** on it in a fresh job dir. Keep the limited
  log as `$JOB/job.limit.log` in the old job dir.
- **`limit`, and the tree has changes:** the run was cut off mid-way. Re-fire on the
  next login with a **continuation ticket**: the original ticket plus a
  `<prior_run>` block. That block lists the files the cut-off run changed, says the
  run stopped on a usage limit and was not reviewed, and asks the worker to verify
  that partial work and finish the task. This is fire's existing delta mechanism. The
  partial changes are never reverted automatically.
- **`pick` exits 3:** every Codex login is at its limit or ineligible. With one
  Codex login, this is the normal path after S2. Next comes the Claude spillover
  (section 5), when a Claude login is eligible for this repo. Otherwise, report the
  reasons and offer the two options fire offers today: wait for the reset, or have
  the chef cook it.
- **`auth`:** no switch. Name the login and the login command to run in the user's
  own terminal. A broken login is something the user has to fix, not a quota event.
- **Announcement**, one line, always:
  `Codex login "main" hit its usage limit; re-firing on "second" (continuation: 3 files changed).`
  Configuring the accounts file is the consent to spend those logins. The line
  keeps it visible, in line with "never fire silently".

**Bounds:**

- Each login is tried at most once per stage.
- A limited attempt does not count toward serve's 5-run budget. It was cut off by
  quota, not by quality. `state.md` records it on a `limits:` line, so the
  conversation is not the record.
- A continuation run counts as a normal run.

**taste** uses the same pick, read-only. A review cut off by a limit is re-run from
scratch on the next login; it is never continued.

### 5. S3 - Claude spillover worker (decision D2)

When every Codex login is at its limit, a `claude -p` worker on another Claude login
takes the ticket. It is not the chef cooking on its own quota.

- **This reverses a recorded decision.** The `--with sonnet` and `--with opus` routes
  were retired because they never ran: no non-interactive Claude login existed. The
  recorded reason was that "a second, headless copy of the chef's own model added no
  capability" ([design.md](../design.md), [#8](https://github.com/mightymattys/expo/issues/8)).
- **What is new:** a separate org's quota is a capability the chef's session does not
  have. The login now exists and has been verified. Ship it only on the user's yes;
  design.md then records the new reason with a source.
- **Fallback-only.** The worker is never chosen by task shape. It is reachable
  through Codex exhaustion or an explicit `--worker claude`. Ledger rows show whether
  it is ever used; if it is not, it gets retired again.
- **Invocation.** Run it from the repo root, in the background, with no `&`. The
  model is pinned from the account entry. The flags are the ones verified in O4:

  ```
  env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN CLAUDE_CONFIG_DIR="<config_dir>" claude -p \
    --model <model> --setting-sources "" --permission-mode dontAsk \
    --allowedTools "Edit(./**)" \
    --settings '{"sandbox":{"enabled":true,"autoAllowBashIfSandboxed":true,"allowUnsandboxedCommands":false}}' \
    --output-format stream-json --verbose \
    < "$JOB/ticket.md" > "$JOB/stream.jsonl" 2> "$JOB/job.log"; echo $? > "$JOB/exit"
  ```

  - `env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN` pins the run to the
    subscription login, the same role fire's `env -u` pair plays for Codex; `pick`
    also requires `authMethod: "claude.ai"` from `claude auth status`. Plating checks that the `init`
    event says `apiKeySource: "none"`; any other value is a failed run.
  - Fire writes `claude` to `$JOB/worker`.
- **Result.** `result.result` goes to `$JOB/result.md`. A run is clean only when
  classify returns `ok`. `denied` - verification commands that were never allowed to
  run - is a failed run, never a clean one.
- **Gate: write confinement - met, with the repo-settings rule.** O4 and its
  re-probe verified the invocation above: repo writes
  are allowed, writes to `$HOME` are blocked at the OS level, the network is blocked,
  and there are no prompts. A broken sandbox setting fails closed: Bash is denied,
  and classify catches that as `denied`. Plating also checks the post-run changed
  file set against the ticket, as fire already does for Codex.
- **Continuation.** If Codex was cut off mid-way, the spillover gets the
  continuation ticket from section 4, not a fresh one.
- **No recursion.** The worker's config dir has no expo plugin, and the ticket keeps
  the "do not delegate" line. The repo's own `CLAUDE.md` may still describe expo
  routing; the ticket overrides it.
- **Review lineage.** A Claude-implemented change reviewed by Codex taste is
  cross-lineage, but only if a Codex login is available for the review. If none is,
  the run plates without taste and says so.

### 6. Ledger

- Fire writes `$JOB/account` (the label). Each ledger row gains `"account"`; rows
  without it are read as `default`.
- **Claude spillover rows** carry `"worker": "claude"`. The model is the
  `modelUsage` key, and tokens are `usage.input_tokens + usage.output_tokens`: the
  uncached basis the orchestration count already uses. The terminal `result` must be
  the last line, and `result.md` must equal `result.result`. This mirrors the stream
  path in multi-worker.md section 2.
- **Tokens a limited attempt spent** go uncounted unless the limited log carries a
  `tokens used` block (open item O3). Until that is settled, the row carries
  `"limited_attempts": <n>`, and receipts mark the total as a lower bound whenever
  `n > 0`.
- `tab.sh` and `bench.sh` must tolerate the new keys, with fixtures for both.

### 7. mise

- **`accounts` section.** Validate the file and run `accounts.py list` for the
  current repo. Show each login with its label, eligibility, reason and plan type
  (from `login status` / `auth status`). Never show the email.
- **Profile copy.** For each Codex home without the profile, offer to copy
  `codex/expo.config.toml` into it. The same yes/no as for `~/.codex` today.
- **Logins.** For each home that is not logged in, tell the user to run
  `CODEX_HOME=<home> codex login` or `CLAUDE_CONFIG_DIR=<dir> claude auth login` in
  their own terminal. Claude never handles the login.
- **Allowlist.** The invocation prefix changes, so the current entry stops matching.
  Offer the new one, `Bash(env -u CODEX_API_KEY -u CODEX_ACCESS_TOKEN CODEX_HOME=*
  codex exec*)`, after open item O5 confirms that a mid-pattern `*` matches.
- **Smoke test.** Run once per eligible Codex login, so a home with a broken profile
  is caught before a real fire. The `sandbox:` banner check stays.
- **Claude login smoke test.** In a throwaway git repo, run the section 5 invocation
  on the cheapest model. The ticket asks for one write inside the repo and one Bash
  write to a probe dir under `$HOME`. It passes only when the inside file exists,
  the outside file does not, and `apiKeySource` is `none`. This is the O4 probe as a
  regression check. A login that fails it is not eligible.

### 8. New check.sh invariants

Each one must fail on the violation and on its own inability to check, proven by
mutation.

1. *(C1)* Every documented `codex exec` invocation carries `CODEX_HOME=` together
   with the existing `env -u` and `-c model=` pins. This extends the "every
   documented codex exec invocation pins its model" check.
2. *(C1)* No skill checks the profile at the hardcoded `~/.codex/expo.config.toml`
   path in a preflight (mise install text excepted).
3. `accounts.py classify` fixtures:
   - **Codex:**
     - `limit`: exit 1, with each limit pattern's line in the tail. Both the `’` and
       the `'` apostrophe forms are covered.
     - Not `limit`:
       - exit 0 with the limit text in the tail;
       - the limit text only in the echoed ticket at the top, exit 1;
       - the `Automatically switched to … due to usage limits` line, exit 0;
       - a missing `$JOB/exit`;
       - an empty log.
     - `auth`: exit 1 with `Not logged in` in the tail.
   - **Claude**, built from the S0 captures:
     - `limit`: the four-line rejected stream, exit 1, with the reset time printed.
     - `denied`: a clean result, exit 0, with a non-empty `permission_denials`.
     - `fail`, not `limit`:
       - the rejected event with exit 0;
       - the limit text only inside an assistant message, with no
         `rate_limit_event`;
       - an unparsable line;
       - a missing `result` line.
     - `ok`: the clean O4 stream.
4. Every documented `claude -p` worker invocation carries `--permission-mode
   dontAsk`, a path-scoped `Edit(./**)` rule, `--setting-sources project`, the
   sandbox settings with `allowUnsandboxedCommands: false`, and `--model`. A bare
   `Edit`, `Write` or `bypassPermissions` fails the check.
5. `accounts.py pick` fixtures:
   - order is respected;
   - `--after` skips;
   - a `repos` mismatch makes a login ineligible;
   - a missing profile makes a login ineligible, and pick names it;
   - all logins exhausted gives exit 3 with reasons;
   - no file gives the implicit default;
   - a broken file gives an error, never the default;
   - a Claude login with a future `resetsAt` in `limits.json` is skipped, and is
     eligible again after that time.
   - The fixtures use stub `codex` and `claude` binaries on `PATH` that print the
     captured live outputs.
6. Every pattern in the limit-string table has a fixture built from its source line.
7. The ledger:
   - a row with `account` and `limited_attempts`;
   - a Claude spillover row from the O4 stream;
   - no row when the `result` is not last, when `result.md` does not match, or when
     `apiKeySource` is not `none`;
   - an old row without the new keys still parses.

## Phases

Reordered after D1. With a single Codex login, switching Codex homes gains nothing
today, while it would change every `codex exec` invocation and the allowlist entry.
The order therefore leads with what pays off on the user's setup: detecting a Codex
limit reliably, and then spilling over to the second Claude login.

| Phase | Content | Exit criterion |
|---|---|---|
| S0 Probes | **Done 2026-12-21:** O4 resolved; Claude limit signal captured; O2 answered from binary strings only. O3 stays open; O1 and O5 wait for C1. | Done, see S0 results |
| S1 Core | **Done.** `accounts.py` (`pick`, `classify`, `list`, cooldown), the accounts file with a `claude` list and the implicit single Codex login, stub binaries, invariants 3, 5, 6 | `check.sh` green, mutations proven both ways |
| S2 Codex limit detection | **Done.** `$JOB/exit` on every `codex exec`; `classify` at plating in fire, taste, refire and simmer; the serve `limits:` line; ledger `account` and `limited_attempts`. No `CODEX_HOME` change. | A stubbed limit classifies as `limit`, the rest as before |
| S3 Claude spillover | **Done.** Real-task run 2026-12-22 (`melveo-web`, `claude-opus-5-6`, `--worker claude`): ledgered and reviewed, the delivered script verified by the chef. It classified `denied` although the worker recovered: one compound Bash command and two Writes under `/tmp` were refused, and it redid the proof another way. Whether a recovered denial should fail a run is open. The Codex-limit trigger has not fired live. Earlier smoke run 2026-12-22 on the Melveo login (throwaway repo, `haiku`): `pick`, launch, `classify` `ok`, `apiKeySource: "none"`, no permission denials, tests passed, one ledger row with `"worker":"claude"` in a scratch ledger. Not covered: the Codex-limit trigger and real Melveo work. Section 5: the `claude` worker in fire and serve, the stream measurement and invariants 4 and 7, the mise accounts section for Claude logins, the design.md reversal note | One real spillover run on Melveo ledgered and reviewed |
| S4 Surface | README, design.md (cited), CHANGELOG, version bump | Release checks green |
| C1 Second Codex login | Deferred until one exists: `CODEX_HOME` in invocations, invariants 1-2, profile copy, allowlist (O5), per-login smoke test, O1 | A forced limit re-fires on the next Codex login |

**Approach.** S1 and S2 are spec-able and go through `expo:fire` stage by stage, with
each diff reviewed line by line. S0 and S3 need live runs on the user's logins.

## Decisions for the user

- **D1 - answered 2026-12-21: no.** There is one Codex login. The phases above put
  multi-login Codex in the deferred C1.
- **D2 - answered 2026-12-21: yes.** Build the Claude spillover worker (S3). Its
  gate, O4, has been met.
- **D3.** Which repos may run on the Melveo login? This becomes its `repos` globs.
  The default when unanswered: Melveo is eligible only for Melveo repos.

## Open items

- **O1.** Does `codex login status` stay reliable per `CODEX_HOME`, including on the
  current version after `codex` updates? Verified once on 0.179.0-alpha.5.1. On a
  logged-in second home, does a missing `expo.config.toml` still pass silently,
  confirming that the profile is per home?
- **O2, partial.** The patterns are known from binary strings (S0). Still open, from
  the first real limited run: the live line, whether a reset time follows it, and
  whether it is within the last 20 log lines. Fire keeps every limited log, so the
  first real limit settles it.
- **O3.** Does a Codex run cut off by its limit still print a `tokens used` block?
- **O4 - resolved.** See S0 results. Re-verify when Claude Code's version moves:
  mise's smoke test for a Claude login repeats the outside-write probe.
- **O6.** Does `rate_limit_event` report `utilization` below its warning threshold?
  If so, a later version could pick the Claude login with more headroom before a
  run. Not needed for S1 to S3.
- **O5.** Does a Claude Code `permissions.allow` Bash rule match a `*` in the middle
  (`CODEX_HOME=* codex exec*`)? If not, the invocation moves `CODEX_HOME` after a
  fixed prefix, or mise offers one entry per configured home.

## Non-goals

- **Switching the chef's own session.** It cannot be done from inside the session.
  serve is a single-session promise ([serve](../../skills/serve/SKILL.md)). Resuming a
  serve run from a session on another login would need serve state outside the
  session scratchpad. That is a separate plan, if it is ever wanted.
- **Predicting which login has more quota left.** Codex has no data source for it,
  and Claude reports utilization only past a threshold (O6). Scraping interactive
  `/usage` output would break with every CLI release.
- **Rotating logins to spread load evenly.** Order is the user's priority, not
  round-robin.

## Risks

- **Mixing company and personal work.** The `repos` filter and explicit order make
  it a configured choice. The announcement names the login on every switch.
- **Limit text drift.** Detection fails closed: a run that is not recognized as
  `limit` simply fails, as today.
- **The Claude worker can write to temp dirs.** The same is true of Codex
  `workspace-write`. It cannot write to `$HOME` or reach the network.
- **Sandbox drift in Claude Code.** A changed setting key fails closed (Bash
  denied, `denied` classification), and mise re-runs the outside-write probe.
- **Divergent homes.** A second Codex home lacks the user's base config and MCP
  servers. mise reports this, and the per-login smoke test catches a broken profile.
- **Half-done work after a mid-run limit.** It is never reverted automatically; the
  continuation ticket and the usual line-by-line plating review handle it.
- **An unused feature rots.** The ledger's `account` key shows whether a second
  login is ever used. If it is not, the feature is a candidate for retirement, as
  #8 was.
