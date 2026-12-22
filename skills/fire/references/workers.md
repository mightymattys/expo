# Worker contract

Fire reaches Grok and agy through explicit `--worker grok` and `--worker agy`
options or through [fire's worker fallback](../SKILL.md#fallback-workers). If an explicit choice fails preflight, follow
[fire's Codex fallback rule](../SKILL.md#preflight-all-deterministic-run-before-writing-the-ticket).
The native CLI behavior comes from the
[plan's P0 results](../../../docs/plans/multi-worker.md#p0-results-so-far-2026-12-21),
measured on Grok 1.0.116 and agy 1.6.1 on 2026-12-21.

All invocations follow [fire's backgrounding rule](../SKILL.md#firing).

## codex

### Preflight

Follow [fire's preflight](../SKILL.md#preflight-all-deterministic-run-before-writing-the-ticket).
Require a Git commit and the profile at `~/.codex/expo.config.toml`.

### Invocation

```
Bash (run_in_background: true), cwd = repo root:
env -u CODEX_API_KEY -u CODEX_ACCESS_TOKEN codex exec --profile expo \
  -c model=<model slug for the chosen tier, from fire's tier table> -c model_reasoning_effort=<effort> \
  --output-last-message "$JOB/result.md" \
  - < "$JOB/ticket.md" > "$JOB/job.log" 2>&1; echo $? > "$JOB/exit"
```

[Fire invocation](../SKILL.md#firing).

### Sandbox

The expo profile uses `workspace-write`, disables network by default, and
sets approvals to `never`. Read the opening banner's `sandbox:` line for the
mode that ran. [Expo profile](../../../codex/expo.config.toml), [fire plating](../SKILL.md#plating---when-the-job-exits).

### Result

`--output-last-message` writes `$JOB/result.md`. The closing `tokens used` block
in `job.log` records usage. [Fire plating](../SKILL.md#plating---when-the-job-exits).

### Failure signatures

Missing or non-zero `$JOB/exit`, or missing or empty `$JOB/result.md`.
[Fire plating](../SKILL.md#plating---when-the-job-exits).

### Quota and auth

`You've hit your usage limit` indicates a quota limit. HTTP 401, `401 Unauthorized`,
or `Not logged in` indicates an auth failure. For auth, have the user run
`codex login` in their own terminal. For limits, follow fire's account selection
and reset handling. [Account classifier](../../../scripts/accounts.py),
[fire plating](../SKILL.md#plating---when-the-job-exits).

## grok

### Preflight

Require `grok --version` at or above 1.0.116 and `grok models` output containing
`You are logged in with`. Both login states exit 0. `You are not authenticated.`
means signed out. Probe once more before reporting it: on 2026-12-21 one probe said
signed out while Grok refreshed its token, and the next said signed in. With the
invocation's environment, require that `grok inspect` in the repo lists no enabled
MCP servers.

### Invocation

Run from the repo root with tool-level backgrounding.

```bash
env GROK_CLAUDE_AGENTS_ENABLED=0 GROK_CLAUDE_HOOKS_ENABLED=0 \
  GROK_CLAUDE_MCPS_ENABLED=0 GROK_CLAUDE_RULES_ENABLED=0 \
  GROK_CLAUDE_SKILLS_ENABLED=0 GROK_MANAGED_MCPS_ENABLED=0 \
  grok --prompt-file "$JOB/ticket.md" --verbatim --no-auto-update --no-memory \
  --no-subagents --trust --sandbox workspace --permission-mode bypassPermissions \
  -m <model> --effort <effort> --output-format streaming-messages-json \
  > "$JOB/stream.jsonl" 2> "$JOB/job.log"; echo $? > "$JOB/exit"
```

### Sandbox

The sandbox confines project writes to the workspace. Announce that Grok has
network access on macOS. `--trust` persists the folder grant in
`~/.grok/trusted_folders.toml`.

### Result

Save the last stream line's `.result` to `$JOB/result.md`.

### Failure signatures

Missing or non-zero `$JOB/exit`, a missing or unparseable last stream line,
a last line whose `type` differs from `result`, a `subtype` other than `success`,
an `is_error` value other than `false`, or a missing or empty result.
An unknown model reports
`Error: Couldn't set model '<id>': Invalid params: "unknown model id". ...`
on stderr.

### Quota and auth

Have the user run `grok login` in their own terminal. The quota-limit text is
still uncaptured.

## agy

### Preflight

Require `agy --version` at or above 1.6.1 and exit 0 from `agy login --status`.
Require the selected model ID in `agy models`. Use `cmp -s "${CLAUDE_PLUGIN_ROOT}/scripts/agy-guard.sh" "$HOME/.gemini/config/expo-agy-guard.sh"`
to verify the executable installed copy is identical. In `~/.gemini/config/hooks.json`,
verify the enabled `expo-sandbox-guard` entry runs that absolute path as a command
hook under `PreToolUse` with matcher `*`. Run the installed guard with
`EXPO_WORKER=1` and feed it
`{"toolCall":{"name":"run_command","args":{"BypassSandbox":true}}}` on stdin.
Require a JSON `deny` with reason `expo: commands must stay inside the sandbox`.

### Invocation

Run from the repo root with tool-level backgrounding. Never pass
`--dangerously-skip-permissions`.

```bash
jq -Rsc '{event:"user",message:{content:.}}' "$JOB/ticket.md" > "$JOB/ticket.jsonl" &&
env EXPO_WORKER=1 agy --input-format stream-json --output-format stream-json \
  --sandbox --mode accept-edits --settings '{"permissions":{"allow":["command(*)"]}}' \
  --disable-slash-commands --model <model> -p "" \
  < "$JOB/ticket.jsonl" > "$JOB/stream.jsonl" 2> "$JOB/job.log"; echo $? > "$JOB/exit"
```

### Sandbox

Seatbelt confines commands and disables their network access. The guard hook
denies requests to run outside the sandbox. agy proceeds without a decision if
the hook is missing, times out, or emits invalid JSON, so a failed preflight
blocks the run. The init line reports `--mode accept-edits` as `permission_mode`
`request-review`; `always-proceed` means permissions were skipped.

### Result

Save the last stream line's `.result.response` to `$JOB/result.md`.

### Failure signatures

Missing or non-zero `$JOB/exit`, a missing or unparseable last stream line,
a last line whose `event` differs from `result`, a
`.result.status` other than `SUCCESS`, or an empty response. Any `job.log` line
containing `jetski: no output produced` or `auto-denied` is a soft deny and fails
the run even with exit 0 and `SUCCESS`. A `step_update` with
`tool_info.parameters.BypassSandbox: true` and `state: DONE` means the guard
failed open and the run failed.

### Quota and auth

Have the user run `agy login` in their own terminal. For
`Error: Account verification is required for your personal Antigravity plan. ...`,
the user completes account verification in the browser. `agy usage` shows the
weekly limit. The quota-limit text is still uncaptured.
