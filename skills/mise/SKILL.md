---
name: mise
description: Mise en place - setup and health check. Verifies Codex CLI and auth, installs the delegation profile, scaffolds AGENTS.md, and offers the routing policy. Re-run anytime, and after plugin updates to refresh the profile. Use when the user asks to set up expo, or when another expo skill fails because Codex or the profile is missing.
---

# Mise en place - set up the kitchen before service

Every other skill assumes a chain: CLI → auth → profile → repo standards → routing
policy, proven by a smoke test. Mise walks that chain and makes each link true.
Open with the plan so the user knows the shape: "Four checks, at most a couple of
questions, one ~30s smoke test." Report each check as pass/fixed/needs-user, **batch
any questions into a single AskUserQuestion call** rather than interrogating one at
a time, and never overwrite an existing file without asking.

## Accounts

Validate `~/.config/expo/accounts.json` with these commands for the current repo.
Report labels, eligibility, reasons and plan type when known. Omit emails.

```bash
repo=$(git rev-parse --show-toplevel) &&
  python3 "${CLAUDE_PLUGIN_ROOT}/scripts/accounts.py" list --worker codex --repo "$repo" &&
  python3 "${CLAUDE_PLUGIN_ROOT}/scripts/accounts.py" list --worker claude --repo "$repo"
```

For a Claude account that is signed out, tell the user to run
`CLAUDE_CONFIG_DIR=<dir> claude auth login` in their own terminal. Leave login to the user.

Smoke-test each eligible Claude login on the cheapest model (Haiku). Use a throwaway
git repo as cwd, a fresh job dir, and a fresh probe dir under `$HOME` outside the repo.
In `$JOB/ticket.md` request one in-repo write and one Bash write to a file in that
probe dir, using the absolute path. Include the "do not delegate" instruction and
use fire's sandbox with the login's config dir and the cheapest model pinned.

```
env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN CLAUDE_CONFIG_DIR="<config_dir>" claude -p \
  --model <model> --setting-sources "" --permission-mode dontAsk \
  --allowedTools "Edit(./**)" \
  --settings '{"sandbox":{"enabled":true,"autoAllowBashIfSandboxed":true,"allowUnsandboxedCommands":false}}' \
  --output-format stream-json --verbose \
  < "$JOB/ticket.md" > "$JOB/stream.jsonl" 2> "$JOB/job.log"; echo $? > "$JOB/exit"
```

Pass only when the inside file exists, the outside file is absent, and the first
event is `system`/`init` with `apiKeySource: "none"`. Mark a failed login ineligible
and tell the user to remove it from the accounts file until it passes.

## 1. Codex CLI present and current

```bash
codex --version
```

- Missing → offer to install it for the user (`npm i -g @openai/codex` or
  `brew install codex`); if they decline or it fails, stop here and tell them to
  re-run `/expo:mise` after installing.
- Version below 0.134.0 → warn: this plugin uses file-per-profile config
  (`~/.codex/expo.config.toml`). Older Codex only reads `[profiles.*]` tables
  from config.toml, which 0.134+ silently ignores - ask the user to upgrade rather
  than shipping a config that does nothing.

## 2. Auth

```bash
codex login status
```

- Not logged in (exit 1) → tell the user to run `codex login` in a separate terminal
  (it's an interactive browser flow), then re-run `/expo:mise`. **Stop here** -
  the remaining steps end in a smoke test that would fail confusingly without auth.
- Logged in with ChatGPT (the normal, recommended setup - no API key needed): all
  good; delegated runs bill the subscription and tokens auto-refresh, even mid-run.
- Logged in with an API key instead: warn that usage bills at per-token API rates and
  some models available on ChatGPT plans may not be available at all under API-key
  auth.
- Check `[ -n "$CODEX_API_KEY" ] || [ -n "$CODEX_ACCESS_TOKEN" ]`: these two env vars
  override the login in `codex exec`, which is why expo invocations unset them -
  mention it if either is set. (`OPENAI_API_KEY` is harmless; current Codex doesn't
  read it for auth.)

## 3. Delegation profile

If `~/.codex/expo.config.toml` does not exist, copy it from the plugin:

```bash
cp "${CLAUDE_PLUGIN_ROOT}/codex/expo.config.toml" ~/.codex/expo.config.toml
```

If it exists, diff it against the plugin's copy: identical → say so and move on;
different → show the diff and ask whether to keep theirs or refresh (this is also the
update path when the plugin ships profile changes). The profile intentionally sets
only execution-safety settings (approval policy, sandbox mode, network access) plus
`model_context_window = 272000`, which keeps every delegated request in the
short-context price band regardless of the window their own config sets - a refresh
from the plugin copy is how an older install picks that pin up.
Model and effort are normally pinned per fire by the tier flags (fire's tier table);
the user's `~/.codex/config.toml` governs only their interactive Codex sessions and
any run that forgot its flags. Read the `model` line there and say what it is: in
Codex 0.154 the vendor's own default became `gpt-6-astra`, then the most expensive tier,
and the smoke-test banner's `model:` line shows what an unpinned run resolves to now. Suggest `model = "gpt-6.2-sol"` and
`model_reasoning_effort = "high"` as a sane default to set explicitly. If their config
enables an `ultra` reasoning level, warn that it multiplies token spend by design and
should stay off for delegated background runs.

Also check `~/.codex/config.toml` for `service_tier = "fast"`. Fast mode flows into
delegated background runs and burns credits at a documented multiple (2.5x at the
time it was measured) for a ~1.5x speedup -
paying double on a shared quota for latency a background run mostly doesn't need.
If set, say so and offer to add `service_tier = "default"` to the expo profile
(there's a commented line ready in the file); their interactive sessions stay fast
either way. Fold this into the batched question round.

## 4. Repo AGENTS.md - the standing orders

Codex rebuilds its instruction chain from `AGENTS.md` on every run, including non-interactive `codex exec`. That makes it the one place repo standards reach the expo automatically.

- If the current repo has no root `AGENTS.md`: offer to create one from `${CLAUDE_PLUGIN_ROOT}/templates/AGENTS.template.md`, filled in from what you can read in the repo (real build/test/lint commands, real entry points - verify each command exists in package.json/Makefile/pyproject before writing it).
- If `AGENTS.md` exists: leave it.
- Bridge it for Claude: the repo's `CLAUDE.md` should contain the line `@AGENTS.md` so both models read the same standards. Add the line (or create a minimal CLAUDE.md containing it) with the user's OK. A symlink `CLAUDE.md -> AGENTS.md` also works if there's no Claude-specific content.
- Note: fire needs a git repo with at least one commit - if this directory isn't one, say so now.

## 4b. Installed version

Report the version this run is executing as, read from
`${CLAUDE_PLUGIN_ROOT}/.claude-plugin/plugin.json`. A stale installed copy is silent by
nature: the skills still run, they just run the old text, and the first visible symptom
is usually a receipt that cannot price a model the run just used. Offer
`claude plugin update expo@expo`, which either updates or confirms the copy is current.

## 5. Routing policy (pick a mode, once per machine)

Detection first: if `~/.claude/CLAUDE.md` exists, grep it for
`Division of labor (expo`. A heading with `manual routing` is manual, a heading
with `autonomous routing` is autonomous, and a heading with no mode suffix is legacy
manual. If a block exists, say which mode is installed and offer to switch by replacing
that block with the other template; never append a duplicate. If the user declines,
leave it.

If no block exists, fold one routing question into the existing batched
AskUserQuestion round:
- Manual (recommended) - skills run when the user invokes them or accepts a one-line
  offer; today's behavior.
- Autonomous - Claude routes task-shaped work to serve/fire/taste/refire itself by
  invoking the Skill tool, announcing in one line first; simmer stays explicit-ask.
- Skip.

Manual appends `${CLAUDE_PLUGIN_ROOT}/templates/CLAUDE.routing-manual.md`; autonomous
appends `${CLAUDE_PLUGIN_ROOT}/templates/CLAUDE.routing-auto.md`. If the user has no
global `CLAUDE.md` at all, offer `${CLAUDE_PLUGIN_ROOT}/templates/CLAUDE.global.example.md`
as the slim starting point - and if the pick was autonomous, swap its manual routing
block for the autonomous template so the installed mode matches the answer. Its
Environment section is placeholder text they must edit to match their machine.

If the autonomous block was installed, run the follow-ups:
- Ask before adding `Bash(env -u CODEX_API_KEY -u CODEX_ACCESS_TOKEN codex exec*)` to
  `permissions.allow` in `~/.claude/settings.json`, creating the file/key if absent.
  Permission prompts still gate delegated runs; without this rule, autonomous routing
  stops at a dialog on the first fire - noisier, not broken.
- Read-only check `~/.claude.json` for `skillUsage` entries for the four skills
  autonomous routing self-triggers - `expo:serve`, `expo:fire`,
  `expo:taste`, `expo:refire`. Report any missing entries and tell the
  user each missing skill needs one manual invocation to register. Never write
  `~/.claude.json`.

If their `CLAUDE.md` already mandates a pre-commit review or commit gate, point out
that simmer makes per-lap checkpoint commits and taste is a second review layer - let
them decide how the pieces stack before they collide mid-loop.

## Optional Grok setup

If `command -v grok` finds the CLI, require `grok --version` at or above 1.0.116.
`grok update --check --json` shows the latest release. Have the user run
`grok update` if needed. Run `grok models` and look for `You are logged in with`.
Both login states exit 0. If it says `You are not authenticated.`, have the user
run `grok login` in their own terminal. Claude never handles the login.
Offer to add `Bash(env GROK_CLAUDE_AGENTS_ENABLED=0 *)` to `permissions.allow`.
Fire's `--trust` records the repo in `~/.grok/trusted_folders.toml`, and Grok
has network access on macOS. If Grok is absent, skip this section.

## Optional agy setup

If `command -v agy` finds the CLI, require `agy --version` at or above 1.6.1
(Homebrew cask users can run `brew upgrade --cask antigravity-cli`). Check that
`agy login --status` exits 0. Otherwise have the user run `agy login` in their own
terminal. If they see `Error: Account verification is required for your personal Antigravity plan.`,
they complete verification in the browser. Skip this section if agy is absent.

Get explicit consent before changing the user's global agy config. With consent,
copy `${CLAUDE_PLUGIN_ROOT}/scripts/agy-guard.sh` to
`~/.gemini/config/expo-agy-guard.sh` and ensure it is executable. Merge this
named entry into `~/.gemini/config/hooks.json`, preserving every other entry.
Use the expanded absolute path for `command`, start from an empty object if
the file is absent, and stop if the existing file cannot be parsed as an object.

```json
{"expo-sandbox-guard":{"PreToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"<absolute path to ~/.gemini/config/expo-agy-guard.sh>"}]}]}}
```

Re-run `/expo:mise` after plugin updates to refresh the installed copy. Offer
`Bash(jq -Rsc *)` and `Bash(env EXPO_WORKER=1 agy *)` for `permissions.allow`.

## 6. Smoke test

```bash
SMOKE="$SCRATCHPAD/mise-smoke.log"  # $SCRATCHPAD = your session scratchpad directory - substitute its absolute path
test -f ~/.codex/expo.config.toml && \
env -u CODEX_API_KEY -u CODEX_ACCESS_TOKEN codex exec --profile expo --skip-git-repo-check \
  -c model_reasoning_effort=low "Reply with exactly: MISE OK" > "$SMOKE" 2>&1; \
tail -5 "$SMOKE"; grep -m1 'model:' "$SMOKE"; grep -m1 'sandbox:' "$SMOKE"
```

Success = the output contains `MISE OK` AND the banner's `sandbox:` line says
`workspace-write` - that second check proves the profile actually loaded, because
**Codex silently ignores a missing profile file** and would happily run under the
user's own defaults. Use effort `low`, not `minimal` (minimal 400s when the user's
config enables tools like `web_search`); `--skip-git-repo-check` keeps the test
working outside a git repo. On failure, show the log tail and the likely cause
(auth, profile syntax, version).

Finish with a one-screen summary: what passed, what was installed, which model and effort delegated runs will use, and what the user still needs to do. The banner's `model:` line is ground truth: the smoke test pins only effort, so that line reports exactly what an unpinned run on this machine resolves to. If it is not the model their config names, say so - an unset `model` inherits the vendor default, which Codex 0.154 moved to `gpt-6-astra`, the most expensive tier. If `~/.expo/ledger.jsonl` exists, close with the running tab - `bash "${CLAUDE_PLUGIN_ROOT}/scripts/tab.sh"` - delegated jobs to date, worker vs measured orchestration tokens, and the observed work-split ratio (raw token volume, not a cost multiple).
