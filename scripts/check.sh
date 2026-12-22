#!/usr/bin/env bash
# expo self-checks - "claims are not evidence", applied to the repo's own text.
# The value is this executable invariant list; CI just runs it (issue #8).
# Deterministic except the link sweep, which fails only on hard 404/410
# (transient codes and bot-blocks warn). SKIP_LINKS=1 skips the sweep.
# --quiet (or QUIET=1) prints only FAIL and warn lines plus the summary: the ok lines
# are the same 100+ every run, and a head chef re-reading them on every verification
# pays orchestration tokens for nothing. FAIL and warn are never suppressed.
set -u
cd "$(dirname "$0")/.."

quiet=${QUIET:-0}
case "${1:-}" in -q|--quiet) quiet=1 ;; esac
fail=0
okc=0
warnc=0
ok()   { okc=$((okc + 1)); [ "$quiet" = 1 ] || printf 'ok   %s\n' "$1"; }
err()  { printf 'FAIL %s\n' "$1"; fail=$((fail + 1)); }
warn() { warnc=$((warnc + 1)); printf 'warn %s\n' "$1"; }
section_ok() { [ "$fail" -eq "$mark" ] && ok "$1"; mark=$fail; }
mark=0

# 1. Manifest sanity ----------------------------------------------------------
# Validation takes about a second, but inside Codex's network-less sandbox it hangs
# indefinitely: one fire spent hours there before its worker stripped claude from PATH.
# So the call is bounded. A timeout is a skipped check, never a pass - it warns where
# CI will run the check again, and fails on CI, which is the run that counts.
if command -v claude >/dev/null 2>&1; then
  validate_timeout=${EXPO_VALIDATE_TIMEOUT:-30}
  out=$(python3 - "$validate_timeout" <<'PY' 2>&1
import subprocess, sys
try:
    run = subprocess.run(["claude", "plugin", "validate", "."], capture_output=True,
                         text=True, timeout=float(sys.argv[1]))
except subprocess.TimeoutExpired:
    raise SystemExit(124)
sys.stdout.write(run.stdout + run.stderr)
raise SystemExit(run.returncode)
PY
)
  rc=$?
  if [ "$rc" -eq 0 ]; then
    ok "claude plugin validate"
  elif [ "$rc" -eq 124 ] && [ "${CI:-}" != true ]; then
    warn "claude plugin validate timed out after ${validate_timeout}s - skipped, not passed (CI runs it)"
  elif [ "$rc" -eq 124 ]; then
    err "claude plugin validate timed out after ${validate_timeout}s on CI"
  else
    err "claude plugin validate:"; printf '%s\n' "$out"
  fi
else
  warn "claude CLI not installed - skipping plugin validate (CI runs it)"
fi
mark=$fail

# 1b. Release script ----------------------------------------------------------
if [ -x scripts/release.sh ]; then
  ok "scripts/release.sh is executable"
else
  err "scripts/release.sh must exist and be executable"
fi
if bash -n scripts/release.sh; then
  ok "scripts/release.sh parses"
else
  err "scripts/release.sh does not parse"
fi
# A shipped version whose entry still says "Unreleased" happened twice before the
# release script stamped the changelog itself.
if grep -q 'scripts/stamp-changelog.py' scripts/release.sh; then
  ok "release.sh stamps the changelog in the release commit"
else
  err "release.sh must stamp the changelog via scripts/stamp-changelog.py"
fi
# gh's {owner}/{repo} placeholder resolves to the UPSTREAM repo on a fork - verified
# here, where it pointed at tomascupr/sous-chef. A release must never be aimed there.
# The full check must run on the stamped tree: 0.25.0 checked before the stamp and
# shipped dangling #unreleased links.
rs_stamp_line=$(grep -n 'scripts/stamp-changelog.py' scripts/release.sh | head -1 | cut -d: -f1)
rs_check_line=$(grep -n 'bash scripts/check.sh' scripts/release.sh | tail -1 | cut -d: -f1)
if [ -z "$rs_stamp_line" ] || [ -z "$rs_check_line" ]; then
  err "release.sh stamp or full-check line not found - check ordering unverified"
elif [ "$rs_check_line" -gt "$rs_stamp_line" ] &&
  [ "$(grep -c 'bash scripts/check.sh' scripts/release.sh)" -eq 1 ]; then
  ok "release.sh runs the full check once, after stamping the changelog"
else
  err "release.sh must run the full check once, after stamp-changelog.py"
fi
if grep -Eq 'Co-Authored-By: Claude (Fable|Opus|Sonnet|Haiku|Mythos)' scripts/release.sh; then
  err "release.sh hardcodes a model in its co-author trailer - it goes stale on every chef change; use EXPO_CO_AUTHOR"
else
  ok "release.sh names no model in its co-author trailer"
fi
if grep -q 'repos/{owner}/{repo}' scripts/release.sh; then
  err "release.sh uses gh's {owner}/{repo} placeholder - on a fork that targets upstream; derive the slug from origin"
else
  ok "release.sh targets the origin remote, not gh's fork-aware placeholder"
fi
undated=$(grep -E '^## ' CHANGELOG.md | grep -vE '^## +Unreleased' | grep -cvE '[0-9]{4}-[0-9]{2}-[0-9]{2}' || true)
unreleased=$(grep -cE '^## +Unreleased' CHANGELOG.md || true)
if [ "$undated" -eq 0 ] && [ "$unreleased" -le 1 ]; then
  ok "every changelog heading is dated, at most one Unreleased"
else
  err "CHANGELOG.md has $undated undated heading(s) and $unreleased Unreleased heading(s) - a shipped version must carry its date"
fi
# A clean checkout of origin/main whose HEAD is a merged feature commit, not a release,
# once printed "resuming: refreshing install" and refreshed a release that never
# happened (0.21.0). Built for real: a bare origin, a stale install, a fake claude that
# records any call. The release-commit case must still resume, or the guard proves nothing.
RS_BASE=$(mktemp -d)
rs_ready=0
mkdir -p "$RS_BASE/bin" "$RS_BASE/home/.claude/plugins"
printf '#!/bin/sh\necho "$@" >> "%s/claude.calls"\n' "$RS_BASE" > "$RS_BASE/bin/claude"
printf '#!/bin/sh\nexit 1\n' > "$RS_BASE/bin/gh"
chmod +x "$RS_BASE/bin/claude" "$RS_BASE/bin/gh"
printf '{"plugins":{"expo@expo":[{"scope":"user","gitCommitSha":"0000000"}]}}\n' \
  > "$RS_BASE/home/.claude/plugins/installed_plugins.json"
rs_git() { git -C "$RS_BASE/work" -c user.name=fixture -c user.email=fixture@local "$@"; }
if git init -q --bare "$RS_BASE/origin.git" 2>/dev/null &&
  git init -q -b main "$RS_BASE/work" 2>/dev/null &&
  mkdir -p "$RS_BASE/work/scripts" "$RS_BASE/work/.claude-plugin" &&
  cp scripts/release.sh "$RS_BASE/work/scripts/" &&
  printf '{"version": "1.0.0"}\n' > "$RS_BASE/work/.claude-plugin/plugin.json" &&
  rs_git add -A && rs_git commit -q -m '1.0.0 - release' &&
  rs_git remote add origin "$RS_BASE/origin.git" &&
  rs_git push -q origin main 2>/dev/null; then
  rs_ready=1
fi
rs_run() {
  (cd "$RS_BASE/work" && HOME="$RS_BASE/home" PATH="$RS_BASE/bin:$PATH" \
    bash scripts/release.sh minor 'must not release' 2>&1)
}
rs_release=''
rs_feature=''
rs_feature_calls=1
if [ "$rs_ready" = 1 ]; then
  rs_release=$(rs_run)
  rm -f "$RS_BASE/claude.calls"
  if echo feature > "$RS_BASE/work/feature.txt" && rs_git add -A &&
    rs_git commit -q -m feature && rs_git push -q origin main 2>/dev/null; then
    rs_feature=$(rs_run)
    if [ -e "$RS_BASE/claude.calls" ]; then rs_feature_calls=1; else rs_feature_calls=0; fi
  fi
fi
if [ "$rs_ready" != 1 ]; then
  err "release.sh resume fixture could not be built - the resume guard went unchecked"
elif ! grep -q 'resuming: refreshing install' <<<"$rs_release"; then
  err "release.sh no longer resumes a pushed release commit whose install is stale: $rs_release"
elif grep -q 'resuming' <<<"$rs_feature" || ! grep -q 'nothing to release' <<<"$rs_feature" ||
  [ "$rs_feature_calls" != 0 ]; then
  err "release.sh treats a merged feature commit as a release to resume: $rs_feature"
else
  ok "release.sh resumes only a release commit, never a merged feature commit"
fi
rm -rf "$RS_BASE"
mark=$fail

# 2. Skill frontmatter --------------------------------------------------------
# CLAUDE.md rule: no ": " inside a description - YAML plain scalars break on it.
for f in skills/*/SKILL.md; do
  desc=$(sed -n 's/^description: //p' "$f")
  [ -n "$desc" ] || { err "$f: no description in frontmatter"; continue; }
  case $desc in
    *": "*) err "$f: ': ' inside description breaks YAML plain scalars - use ' - '" ;;
  esac
done
section_ok "skill frontmatter"

# 3. Cross-file invariants ----------------------------------------------------
# Every field a reader parses from another skill's artifact is named by its writer.
must_contain() { # file fixed-string reason
  grep -qF -- "$2" "$1" || err "$1 must contain '$2' - $3"
}
must_occur_once() { # file fixed-string reason
  [ "$(grep -oF -- "$2" "$1" | wc -l | tr -d ' ')" -eq 1 ] \
    || err "$1 must contain '$2' exactly once - $3"
}
must_contain skills/serve/SKILL.md  'started:'  "the receipt template reads state.md's started: for wallclock"
must_contain skills/simmer/SKILL.md 'started:'  "the receipt template reads the branch-scoped loop file's started: for wallclock"
must_contain skills/serve/SKILL.md  'findings:' "refire (via serve) reads state.md's findings: line"
must_contain skills/serve/SKILL.md  'baseline:' "taste's post-fire scope reads state.md's baseline: line"
if serve_stage1_errors=$(python3 - <<'PY' 2>&1
from pathlib import Path

text = Path("skills/serve/SKILL.md").read_text(encoding="utf-8")
start = text.find("## The pipeline\n")
end = text.find("## Autonomy contract\n", start)
if start < 0 or end < 0:
    raise SystemExit("serve pipeline section is missing")
stages = text[start:end].split("2. **Taste**", 1)
if len(stages) != 2:
    raise SystemExit("serve stage 1 boundary is missing")
stage1 = stages[0]
if "1. **Fire**" not in stage1 or "`$JOB/tier`" not in stage1:
    raise SystemExit("serve stage 1 must name `$JOB/tier` before launch")
PY
); then
  ok 'serve stage 1 requires the $JOB/tier artifact'
else
  err "serve stage-1 tier invariant failed: $serve_stage1_errors"
fi
must_contain skills/taste/SKILL.md  'tree:'     "refire's preflight reads findings.md's tree: anchor"
must_contain skills/taste/SKILL.md '[<class>]' "confirmed finding headers carry a reusable defect class"
must_contain skills/taste/SKILL.md 'pass=confirm' "confirmation tastes must mark their outcome pass"
must_contain skills/serve/SKILL.md 'pass=confirm' "serve must mark confirmation tastes"
must_contain skills/serve/SKILL.md 'fewer than 10' "serve must measure the initial confirmation window"
must_contain skills/serve/SKILL.md 'findings not recorded' "serve must surface lost finding records in its final report"
must_contain skills/fire/SKILL.md 'same session-scratchpad sweep' "fire preflight heals jobs missed by an earlier serve"
must_contain skills/serve/SKILL.md 'Before stage 1, sweep the session scratchpad' "serve preflight heals jobs missed by an earlier serve"
must_contain skills/serve/SKILL.md 'Before every stage, load its sibling skill' "serve must reload current stage instructions every time"
must_contain skills/serve/SKILL.md 'Name every `ledger-append:` warning line' "serve must report every ledger warning"
must_contain skills/serve/SKILL.md  'tier:'     "refire reads state.md's tier: line for the worker tier"
must_contain skills/refire/SKILL.md 'tier:'     "refire must read the tier serve recorded"
must_contain skills/simmer/SKILL.md 'tier:'     "every Codex lap's invocation reads the branch-scoped loop file's tier: line"
must_contain skills/fire/SKILL.md 'tier: <sol|luna|astra> shape=<mechanical|standard|complex> override=<yes|no>' "fire's tier record format matches the ledger parser"

# Check the worker handoffs in their contract sections, not incidental mentions.
worker_routing_doc_check() {
  local skill=$1 detail
  if detail=$(python3 - "$skill" <<'PY' 2>&1
from pathlib import Path
import re
import sys

skill = sys.argv[1]
try:
    text = Path(f"skills/{skill}/SKILL.md").read_text(encoding="utf-8")
except (OSError, UnicodeError) as error:
    sys.exit(f"could not read skill: {error}")


def section(title):
    parts = re.split(rf"^{re.escape('## ' + title)}\n", text, flags=re.M)
    if len(parts) != 2:
        sys.exit(f"expected one section headed {title}")
    return parts[1].split("\n## ", 1)[0]


def require(condition, message):
    if not condition:
        sys.exit(message)


if skill == "fire":
    preflight = " ".join(section("Preflight (all deterministic, run before writing the ticket)").split())
    require("`$JOB/fallback`" in preflight, "preflight must record $JOB/fallback")
    require("Under an autonomous routing policy in the user's CLAUDE.md, switch and announce" in preflight
            and "Otherwise ask whether to fall back to Codex" in preflight,
            "preflight must ask about fallback unless the user's autonomous routing policy applies")
    require("If Codex fails preflight or a Codex run is classified `limit` after any" in preflight
            and "offer the first eligible worker for the task's shape" in preflight
            and "[fallback workers table](#fallback-workers) whose own preflight passes" in preflight
            and "never falls back to grok or agy" not in " ".join(text.lower().split()),
            "preflight must offer Codex fallback via the eligible worker table and omit the retired no-fallback rule")
    require("no fallback to codex" not in " ".join(text.lower().split()),
            "fire still contains the retired no fallback to Codex rule")
else:
    choice = section("1. Write the loop contract first - and get it confirmed"
                     if skill == "simmer" else "Choosing the tier and worker")
    require("--worker grok|agy" in choice, "must document --worker grok|agy in the worker choice")
    if skill == "serve":
        state = section("Run state - the ticket on the rail")
        templates = re.findall(r"^```\n(task: .*?)^```[ \t]*$", state, re.M | re.S)
        require(len(templates) == 1, "expected one fenced state.md template")
        require("worker: <codex | grok | agy | claude:label>" in templates[0].splitlines(),
                "the state.md template must contain worker: <codex | grok | agy | claude:label>")
    elif skill == "refire":
        require("read state.md's `tier:` and `worker:` lines" in " ".join(choice.split()),
                "must read worker: from serve's state.md")
    elif skill == "simmer":
        contract = " ".join(section("2. Loop state - in the repo, out of git").split())
        require(re.search(r"write the contract \([^)]*`worker:`[^)]*\) to `\.expo/loop-<branch-slug>\.md`", contract),
                "the loop file's written contract must include worker:")
print("verified")
PY
  ) && [ "$detail" = verified ]; then
    ok "$skill documents its worker routing contract"
  else
    err "$skill worker routing contract: ${detail:-parser produced no result}"
  fi
}
for skill in serve refire simmer fire; do
  worker_routing_doc_check "$skill"
done

must_contain scripts/bench.sh 'observed difference on this measured task set' "both benchmark arms are measured, so the delta is a sample and must never be worded as a bound"
must_contain docs/benchmark.md 'not a bound, guarantee, or general cross-model' "the methodology has to say what the delta is not"
must_contain skills/simmer/SKILL.md 'loop-<branch-slug>' "simultaneous branches need branch-scoped loop state"
must_contain skills/simmer/SKILL.md '`/` replaced by `-` plus a 6-char suffix from a stable hash' "branch-scoped loop files cannot collide after slash replacement"
must_contain skills/simmer/SKILL.md 'git merge-base --is-ancestor' "recreated branches must not inherit stale loop state"
must_contain skills/receipts/references/receipt-template.md '.expo/loop-<branch-slug>.md' "simmer receipts read branch-scoped loop state"
# A verdict is only true of the tree it was reached against, and a receipt outlives it.
must_contain skills/receipts/references/receipt-template.md 'tree:' "a receipt records the tree its verdict was reached against"
must_contain skills/receipts/SKILL.md 'tree moved' "printing receipts marks verdicts whose tree has since moved"
# A worker inheriting a routing policy can delegate onward, unwatched.
must_contain skills/fire/references/ticket-template.md 'do not delegate' "every ticket forbids onward delegation, not just the Claude routes"
# A stale installed copy is silent; its first visible symptom is an unpriceable model.
must_contain skills/receipts/references/receipt-template.md 'INSTALLED plugin is older' "an unpriceable model points at the install, not at prices.md"
must_contain skills/mise/SKILL.md 'claude plugin update expo@expo' "mise reports the running version and offers the update"
must_contain skills/receipts/references/receipt-template.md 'filtered by `"branch":"<branch>"`' "simmer receipts select this branch's ledger laps"
if python3 - <<'PY'
lines = open("skills/serve/SKILL.md", encoding="utf-8").read().splitlines()
command = [
    '`python3 "${CLAUDE_PLUGIN_ROOT}/scripts/ledger-append.py" --run "$RUN" --session',
    '"${CLAUDE_CODE_SESSION_ID:-}"`.',
]
matches = [index for index in range(len(lines) - 1) if lines[index:index + 2] == command]
receipts = [index for index, line in enumerate(lines)
            if line == "Then write the run's receipt to `.expo/receipts/` per"]
if len(matches) != 1 or len(receipts) != 1 or matches[0] >= receipts[0]:
    raise SystemExit(1)
before = "\n".join(lines[:matches[0]])
if before.rfind("<!--") > before.rfind("-->"):
    raise SystemExit(1)
PY
then
  ok "serve runs the complete ledger sweep before writing its receipt"
else
  err "skills/serve/SKILL.md must run the complete ledger sweep before writing its receipt"
fi

# A receipt's only savings claim is explicitly qualified with a floor or bound.
while IFS= read -r line; do
  lower=$(printf '%s' "$line" | tr '[:upper:]' '[:lower:]')
  case $lower in
    *floor*|*'>='*|*'≥'*) ;;
    *) err "unqualified savings claim: $line" ;;
  esac
done < <(grep -rinE -- 'sav(e|ed|ings?)\b' skills/receipts/ || true)

must_contain README.md 'docs/benchmark.md' "the delegation FAQ links expo's benchmark method"
must_contain docs/benchmark.md 'scripts/bench.sh' "benchmark method names its reporter"

# README's inventory drifted silently once: it named one script while the repo had
# seven, and never mentioned the newest user-visible behaviour at all.
box_drift=$(python3 - <<'INVENTORY'
import os, re
text = open("README.md", encoding="utf-8").read()
match = re.search(r"## .{0,4} ?What's in the box\n\n```text\n(.*?)```", text, re.S)
if not match:
    print("README has no 'What's in the box' block")
    raise SystemExit
listed = {line.split()[0].rstrip("/") for line in match.group(1).splitlines() if line.strip()}
real = {f"skills/{name}" for name in os.listdir("skills")} | {"codex", "templates", "bench"}
for folder in ("scripts", "docs"):
    real |= {f"{folder}/{name}" for name in os.listdir(folder)
             if name.endswith((".sh", ".py", ".md"))}
for name in sorted(real - listed):
    print(f"{name} ships but README's inventory omits it")
for name in sorted(listed - real):
    print(f"README's inventory names {name}, which does not ship")
INVENTORY
)
if [ -z "$box_drift" ]; then
  ok "README's inventory matches what ships"
else
  err "README inventory drift:
$box_drift"
fi

# The rendered benchmark is current-price evidence, not a historical cost snapshot:
# any price-table correction must refresh the checked-in reporter output.
if bench_render=$(bash scripts/bench.sh bench/results.jsonl 2>&1) && \
  diff -u <(printf '%s\n' "$bench_render") bench/RESULTS.md; then
  ok "bench/RESULTS.md matches the current reporter output"
else
  err "bench/RESULTS.md must match the current reporter output: $bench_render"
fi
if workers_render_errors=$(
  exec 2>&1
  set -o pipefail
  bash scripts/bench.sh --workers bench/workers.jsonl | diff -u bench/WORKERS.md -
) && [ -s bench/WORKERS.md ]; then
  ok "bench/WORKERS.md matches the current worker reporter output"
else
  err "bench/WORKERS.md must match the current worker reporter output"
  [ -z "$workers_render_errors" ] || printf '%s\n' "$workers_render_errors"
fi

if fallback_check=$(python3 - <<'PY' 2>&1
import json
import re
from collections import defaultdict
from pathlib import Path


def section(path, heading):
    text = Path(path).read_text(encoding="utf-8")
    parts = re.split(rf"^{re.escape('## ' + heading)}\n", text, flags=re.M)
    if len(parts) != 2:
        raise ValueError(f"{path}: expected one section headed {heading}")
    return parts[1].split("\n## ", 1)[0]


def fallback_rows(body, name):
    lines = body.splitlines()
    header = "| shape | eligible fallback workers |"
    if lines.count(header) != 1:
        raise ValueError(f"{name}: expected one fallback table header")
    start = lines.index(header) + 1
    if lines[start:start + 1] != ["| --- | --- |"]:
        raise ValueError(f"{name}: missing fallback table separator")
    routes = {}
    for line in lines[start + 1:]:
        if not line.startswith("|"):
            break
        match = re.fullmatch(r"\| (mechanical|standard|complex) \| (none|`(?:grok|agy)`(?:, `(?:grok|agy)`)?) \|", line)
        if not match:
            raise ValueError(f"{name}: invalid fallback row: {line}")
        shape, choices = match.groups()
        workers = re.findall(r"`([a-z]+)`", choices)
        if shape in routes or len(workers) != len(set(workers)):
            raise ValueError(f"{name}: duplicate fallback shape or worker: {line}")
        routes[shape] = workers
    if not routes:
        raise ValueError(f"{name}: parsed zero fallback rows")
    return routes


try:
    fire = section("skills/fire/SKILL.md", "Fallback workers")
    if not re.search(r"\]\(\.\./\.\./bench/WORKERS\.md(?:#fallback-eligibility)?\)", fire):
        raise ValueError("fire fallback table must cite bench/WORKERS.md")
    routes = fallback_rows(fire, "fire")
    tasks_by_shape = defaultdict(set)
    verified = set()
    with open("bench/workers.jsonl", encoding="utf-8") as source:
        for line in source:
            if not line.strip():
                continue
            row = json.loads(line)
            tasks_by_shape[row["shape"]].add(row["task"])
            if row["verified"] is True:
                verified.add((row["shape"], row["task"], row["worker"]))
    if not tasks_by_shape:
        raise ValueError("bench/workers.jsonl: parsed zero measured tasks")
    if routes.keys() != tasks_by_shape.keys():
        raise ValueError("fire fallback table must cover each measured shape")
    for shape, workers in routes.items():
        for worker in workers:
            for task in sorted(tasks_by_shape[shape]):
                if (shape, task, worker) not in verified:
                    raise ValueError(f"{shape}: {worker} has no verified row for {task}")
    report = fallback_rows(section("bench/WORKERS.md", "Fallback eligibility"), "worker report")
    if routes != report:
        raise ValueError("fire fallback workers must match the worker report's eligibility and order")
except (OSError, ValueError, KeyError, TypeError) as error:
    raise SystemExit(str(error))
print("verified")
PY
) && [ "$fallback_check" = verified ]; then
  ok "fire fallback table matches the worker report and cites verified rows for every task"
else
  err "fire fallback evidence: ${fallback_check:-parser produced no result}"
fi

# The tier names are one vocabulary, spelled identically wherever tiers are chosen.
# terra retired with the 2026-09-22 GPT-6 migration: gpt-6-sol undercut gpt-5.6-terra
# on both axes, so the middle tier had no shape left to own. A retired name must also
# stay gone - a stale `--tier terra` would pin a model the table no longer routes to.
for t in sol luna astra; do
  for f in skills/fire/SKILL.md skills/refire/SKILL.md; do
    grep -q "$t" "$f" || err "$f must name tier '$t' - fire's tier table and refire's override share one vocabulary"
  done
done
for f in skills/fire/SKILL.md skills/refire/SKILL.md skills/serve/SKILL.md skills/simmer/SKILL.md; do
  grep -q 'terra' "$f" && err "$f still names the retired tier 'terra' - it routes to no model since the GPT-6 migration"
done

# Retired Claude worker routes must stay gone from the shipped surfaces.
route_scan=$(python3 - <<'PY'
from pathlib import Path
import re

files = sorted([*Path("skills").rglob("*.md"), *Path("templates").rglob("*.md"),
                *Path(".claude-plugin").glob("*.json"), Path("README.md"), Path("AGENTS.md")])
errors = []
if Path("skills/fire/references/worker-routes.md").exists():
    errors.append("skills/fire/references/worker-routes.md exists")
pattern = re.compile(r"--with sonnet|--with opus|worker-routes|claude-sonnet-|\bsonnet\b", re.I)
for sentinel in (Path("skills/fire/SKILL.md"), Path(".claude-plugin/plugin.json")):
    if sentinel not in files:
        errors.append(f"retired Claude worker route scan missing sentinel {sentinel}")
for file in files:
    lines = file.read_text(encoding="utf-8").splitlines()
    for number, line in enumerate(lines, 1):
        for match in pattern.finditer(line):
            errors.append(f"{file}:{number}: retired Claude worker route reference '{match.group()}'")
print("\n".join(errors))
raise SystemExit(bool(errors))
PY
)
route_rc=$?
if [ "$route_rc" -eq 0 ]; then
  ok "retired Claude worker routes stay absent from shipped surfaces"
elif [ -n "$route_scan" ]; then
  while IFS= read -r issue; do err "$issue"; done <<< "$route_scan"
else
  err "retired Claude worker route scan could not run"
fi

# A family-prefix template turns a new model family into a plausible but nonexistent slug.
bad_model_templates=$(grep -R -nE -- "-c[[:space:]]+['\"]?model=['\"]?gpt-[^[:space:]'\"]*(<[^>]+>|\\\$(\\{[^}]+\\}|[A-Za-z_][A-Za-z0-9_]*))" skills/ || true)
if [ -z "$bad_model_templates" ]; then
  ok "skills do not interpolate model slugs from a hardcoded family prefix"
else
  while IFS= read -r match; do
    err "$match - use the model slug from fire's tier table instead"
  done <<EOF
$bad_model_templates
EOF
fi

# An unpinned run does not fall back to a sensible default - it inherits the vendor's
# current one, and Codex 0.154 made gpt-6-astra that default. Every real invocation
# starts `env -u CODEX_API_KEY`; prose that merely names `codex exec` does not.
# mise's smoke test is the one deliberate exception and is asserted separately below:
# leaving it unpinned is what makes it report the user's own resolved model.
invocations=$(grep -rn -E -- '^[[:blank:]]*env -u CODEX_API_KEY[[:blank:]]+((.*[[:blank:]/])?codex[[:blank:]]+exec([[:blank:]]|$)|.*\\$)' skills/)
scan_rc=$?
invocation_mark=$fail
invocation_count=0
exit_capture='> "$JOB/job.log" 2>&1; echo $? > "$JOB/exit"'
if [ "$scan_rc" -gt 1 ]; then
  err "documented codex exec invocation scan failed (rc $scan_rc)"
else
  while IFS=: read -r f n _; do
    case "$f" in ''|skills/mise/*) continue ;; esac
    invocation_count=$((invocation_count + 1))
    if ! invocation=$(awk -v start="$n" 'NR >= start { print; if ($0 !~ /\\$/) exit }' "$f") ||
      [ -z "$invocation" ]; then
      err "$f:$n: could not read codex exec invocation"
      continue
    fi
    if [[ "$invocation" != *'-c model='* ]]; then
      err "$f:$n: codex exec with no -c model= pin - an unpinned run inherits the vendor default"
    fi
    if [[ "$invocation" != *"$exit_capture" ]]; then
      err "$f:$n: codex exec must end with $exit_capture"
    fi
  done <<< "$invocations"
  if [ "$invocation_count" -eq 0 ]; then
    err "documented codex exec invocation scan found zero delegated commands"
  elif [ "$fail" -eq "$invocation_mark" ]; then
    ok "every documented codex exec invocation pins its model and records its exit code"
  fi
fi

# Plan invariant 4: check the whole launch, including the argument that actually
# reaches the shell. A required flag beside a second, unsafe value is not a pin.
claude_invocations=$(python3 - <<'PY' 2>&1
from pathlib import Path
import re

invocation = re.compile(r"\bclaude[ \t]+-p(?=[ \t\x60]|$)")
expected = re.compile(
    r'env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN CLAUDE_CONFIG_DIR="<config_dir>" claude -p '
    r'--model <model> --setting-sources "" --permission-mode dontAsk '
    r'--allowedTools "Edit\(\./\*\*\)" '
    + re.escape(
        """--settings '{"sandbox":{"enabled":true,"autoAllowBashIfSandboxed":true,"allowUnsandboxedCommands":false}}' """
        '--output-format stream-json --verbose '
        '< "$JOB/ticket.md" > "$JOB/stream.jsonl" 2> "$JOB/job.log"; echo $? > "$JOB/exit"'
    )
)
found = set()
for path in sorted(Path("skills").rglob("*.md")):
    source = path.read_text(encoding="utf-8")
    for line in re.sub(r"[ \t]*\\\n[ \t]*", " ", source).splitlines():
        if not invocation.search(line):
            continue
        found.add(path)
        if not expected.fullmatch(line.strip().strip(chr(96))):
            raise SystemExit(f"{path}: unsafe or incomplete Claude worker invocation")
if not found:
    raise SystemExit("scan found zero Claude worker invocations")
missing = {Path("skills/fire/SKILL.md"), Path("skills/mise/SKILL.md")} - found
if missing:
    raise SystemExit("missing Claude worker invocation in " + ", ".join(map(str, sorted(missing))))
print("verified Claude worker invocations")
PY
)
claude_scan_rc=$?
if [ "$claude_scan_rc" -eq 0 ] && [ "$claude_invocations" = "verified Claude worker invocations" ]; then
  ok "every documented Claude worker invocation pins confinement and records its exit code"
else
  err "Claude worker invocation invariant failed (rc $claude_scan_rc): $claude_invocations"
fi

# The shipped profile keeps delegated requests in the short-context band by pinning the
# window at or under the threshold prices.md states. Both numbers are read from their
# files: a threshold edit in prices.md that leaves the profile behind fails here.
window_errors=$(python3 - codex/expo.config.toml skills/receipts/references/prices.md <<'PY2'
import re, sys
profile, prices = (open(p, encoding="utf-8").read() for p in sys.argv[1:3])
pin = re.search(r"^model_context_window\s*=\s*(\d+)\s*$", profile, re.M)
if not pin:
    print("codex/expo.config.toml pins no model_context_window - delegated runs inherit the user's window")
    raise SystemExit
threshold = re.search(r"\b(\d{3},\d{3}) input\s+tokens", prices)
if not threshold:
    print("prices.md states no 'N,NNN input tokens' long-context threshold to check the profile against")
    raise SystemExit
limit = int(threshold.group(1).replace(",", ""))
if int(pin.group(1)) > limit:
    print(f"codex/expo.config.toml model_context_window {pin.group(1)} exceeds prices.md's long-context threshold {threshold.group(1)}")
PY2
)
if [ "$?" -ne 0 ]; then
  err "context-window check failed to run"
elif [ -z "$window_errors" ]; then
  ok "the shipped profile pins the context window at or under the long-context threshold"
else
  err "$window_errors"
fi

# The smoke test's diagnostic IS the absence of a pin: it reports whatever the user's
# own config resolves to, which is how a vendor default change becomes visible to them.
smoke=$(grep -n -E -- 'env -u CODEX_API_KEY.*\\$' skills/mise/SKILL.md | cut -d: -f1)
if [ -z "$smoke" ]; then
  err "skills/mise/SKILL.md has no smoke-test invocation to check"
elif sed -n "${smoke},$((smoke + 3))p" skills/mise/SKILL.md | grep -q -- '-c model='; then
  err "mise's smoke test pins a model - it must stay unpinned to report the user's own resolved model"
else
  ok "mise's smoke test stays unpinned so it reports the user's resolved model"
fi

# Every fire tier must remain receipt-priceable when the table gains a new model family.
if tier_price_errors=$(python3 - "skills/receipts/references/prices.md" 2>&1 <<'PY'
import re
import sys
from pathlib import Path

def read_lines(path):
    try:
        return Path(path).read_text(encoding="utf-8").splitlines()
    except OSError as exc:
        print(f"{path}: cannot read: {exc}")
        raise SystemExit(1)

def split_cells(line):
    return [cell.strip() for cell in re.split(r"(?<!\\)\|", line.strip())[1:-1]]

price_rows = set()
for line in read_lines(sys.argv[1]):
    if not line.startswith("|"):
        continue
    cells = split_cells(line)
    if len(cells) == 5 and re.fullmatch(r"gpt-[a-z0-9.-]+", cells[0]):
        price_rows.add(cells[0])
lines = read_lines("skills/fire/SKILL.md")
header = "| `--tier` | Model | Effort | Task shape |"
try:
    start = lines.index(header) + 2
except ValueError:
    print("skills/fire/SKILL.md has no tier table with --tier and Model columns")
    raise SystemExit

parsed_tiers = 0
for line in lines[start:]:
    line = line.strip()
    if not line.startswith("|"):
        break
    cells = split_cells(line)
    if len(cells) != 4:
        print(f"skills/fire/SKILL.md has malformed tier-table row: {line}")
        continue
    tier = re.fullmatch(r"`([a-z0-9-]+)`", cells[0])
    model = re.fullmatch(r"`(gpt-[a-z0-9.-]+)`", cells[1])
    if not tier or not model:
        print(f"skills/fire/SKILL.md has unparseable tier-table row: {line}")
        continue
    parsed_tiers += 1
    if model.group(1) not in price_rows:
        print(f"fire tier '{tier.group(1)}' model '{model.group(1)}' has no matching prices.md row")
if parsed_tiers == 0:
    print("skills/fire/SKILL.md parsed zero tier rows")
PY
) ; then
  tier_price_status=0
else
  tier_price_status=$?
fi
if [ "$tier_price_status" -ne 0 ]; then
  err "tier-price parser failed with exit status $tier_price_status"
  [ -z "$tier_price_errors" ] || while IFS= read -r problem; do
    err "$problem"
  done <<EOF
$tier_price_errors
EOF
elif [ -z "$tier_price_errors" ]; then
  ok "every fire tier has a matching prices.md model row"
else
  while IFS= read -r problem; do
    err "$problem"
  done <<EOF
$tier_price_errors
EOF
fi

fire_skill=skills/fire/SKILL.md
if grep -Eq '^Arguments: .*\[--worker grok\|agy\]' "$fire_skill" &&
  grep -Fq '](references/workers.md#grok)' "$fire_skill" &&
  grep -Fq '`grok-4.7`' "$fire_skill"; then
  ok "fire documents the explicit Grok worker, model and contract"
else
  err "fire must document --worker grok, link references/workers.md#grok and name grok-4.7"
fi
if grep -Fq '`gemini-4-hydrogen-high`' "$fire_skill"; then
  ok "fire names the agy model"
else
  err "fire must name gemini-4-hydrogen-high"
fi

# Ledger claude_tokens windows are per-job: every job-dir mint stamps $JOB/started.
for f in skills/fire/SKILL.md skills/taste/SKILL.md skills/refire/SKILL.md skills/simmer/SKILL.md; do
  grep -qF '$JOB/started' "$f" || err "$f mints a job dir but never stamps \$JOB/started - its claude_tokens window has no anchor"
  must_contain "$f" 'git-common-dir' "its repo stamp must survive worktree removal before the ledger sweep"
done

# Job names may be readable, but their stage prefix is the sweep's routing key.
for s in fire taste refire simmer; do
  minted="JOB=\$(mktemp -d \"\$SCRATCHPAD/$s-<label>-XXXXXX\")"
  stale="\$SCRATCHPAD/$s-XXXXXX"
  [ "$(grep -oF -- "$minted" "skills/$s/SKILL.md" | wc -l | tr -d ' ')" -eq 1 ] \
    || err "skills/$s/SKILL.md must mint its stage-prefixed, labelled job dir exactly once"
  if grep -qF -- "$stale" "skills/$s/SKILL.md"; then
    err "skills/$s/SKILL.md still permits the unlabelled job-dir form"
  fi
done
for s in fire taste refire; do
  sweep='ledger-append.py" --run "$SCRATCHPAD" --session "${CLAUDE_CODE_SESSION_ID:-}"'
  stale="--job \"\$JOB\" --skill $s"
  [ "$(grep -oF -- "$sweep" "skills/$s/SKILL.md" | wc -l | tr -d ' ')" -eq 1 ] \
    || err "skills/$s/SKILL.md must contain its session-scratchpad plating command exactly once"
  if grep -qF -- "$stale" "skills/$s/SKILL.md"; then
    err "skills/$s/SKILL.md still permits a per-job plating call"
  fi
done

# taste's reviewer pin is real, not a hope about the user's config.
must_contain skills/taste/SKILL.md '-c model=gpt-6.2-sol' "the 'taste stays on sol' claim needs an actual pin on the invocation"
must_contain skills/taste/SKILL.md '--security' "taste must expose the focused security lens"
must_contain skills/taste/references/review-prompt.md '## Security prompt' "taste's security lens needs its own reviewer prompt"
must_contain skills/taste/SKILL.md 'reviewed, not audited' "security findings and the user report must state the review limit"
must_contain skills/taste/references/review-prompt.md 'reviewed, not audited' "the security prompt must state the review limit"
must_occur_once skills/refire/SKILL.md 'carry its CONFIRMED blocks, including `## Security findings`, over' "refire's ticket must carry confirmed security findings"
must_occur_once skills/refire/SKILL.md 'security findings use the same cited location and re-verification' "refire must fix and re-verify security findings at their cited locations"
must_occur_once skills/refire/SKILL.md 'Report resolved security findings separately from other resolved findings' "refire's report must separate resolved security findings"
must_contain skills/refire/SKILL.md 'reviewed, not audited' "refire must retain the security-review limit"
# A security request is a routing contract, not merely vocabulary: it records yes and
# must invoke taste with the flag. The canonical threading and stage clauses each have
# one home, and the second guard rejects a state-driven invocation that drops the flag.
must_occur_once skills/serve/SKILL.md '`security: yes` in `state.md`, and pass `--security` to taste' "serve must thread a security request into taste"
must_occur_once skills/serve/SKILL.md 'security: <yes | no>' "serve state must record whether taste is a security pass"
taste_stage='2. **Taste** - per `/expo:taste` (with `--security` when state.md says'
taste_security_state='   `security: yes`): read-only cross-review scoped to the delta'
if [ "$(grep -Fxc -- "$taste_stage" skills/serve/SKILL.md)" -eq 1 ] && \
  [ "$(grep -F -A1 -- "$taste_stage" skills/serve/SKILL.md | grep -Fxc -- "$taste_security_state")" -eq 1 ]; then
  ok "serve invokes taste with --security when state says security: yes"
else
  err "skills/serve/SKILL.md must contain the canonical security taste invocation exactly once"
fi
contradictory_security_taste=$(awk '
  /per `\/expo:taste`/ {
    invocation = $0
    if (getline > 0 && $0 ~ /`security: yes`/ && invocation !~ /--security/) {
      print (NR - 1) ": " invocation
    }
  }
' skills/serve/SKILL.md)
if [ -z "$contradictory_security_taste" ]; then
  ok "serve has no security state that invokes taste without --security"
else
  err "skills/serve/SKILL.md invokes taste without --security after security: yes: $contradictory_security_taste"
fi

# API-list amounts live only in prices.md; routing text names relative choices and
# points there, so a price correction has one source of truth.
price_figure_pattern='\$[[:space:]]*[0-9]+(\.[0-9]+)?[[:space:]]*(/|per)[[:space:]]*([Mm][Tt]ok|[Mm]illion([[:space:]]+[Tt]okens?)?)'
price_figures=$(grep -R -n -iE --exclude=prices.md -- "$price_figure_pattern" skills || true)
if [ -z "$price_figures" ]; then
  ok "no API-list per-million price figures appear outside prices.md"
else
  err "price figures outside prices.md:\n$price_figures"
fi
if [ "$(printf '%s\n' '$6 per MTok' '$5 per million tokens' '$12 /MTok' | grep -E -- "$price_figure_pattern" | wc -l | tr -d ' ')" -eq 3 ]; then
  ok "price sweep catches equivalent per-million spellings"
else
  err "price sweep must catch per MTok, per million tokens, and /MTok spellings"
fi

# The taste/refire tree anchor is one recipe, spelled identically on both sides.
ANCHOR='$(git rev-parse --short HEAD)+$(idx=$(mktemp -u); GIT_INDEX_FILE=$idx git add -A && GIT_INDEX_FILE=$idx git write-tree | cut -c1-12)'
must_contain skills/taste/SKILL.md  "$ANCHOR" "taste writes the anchor refire recomputes"
must_contain skills/refire/SKILL.md "$ANCHOR" "refire recomputes the anchor taste writes"

# Every skill that backgrounds a worker carries the no-nested-backgrounding rule -
# literally (nohup named) or by an explicit pointer to fire's rule. Match the word
# "backgrounded" too, not just the Bash annotation: refire and simmer background
# workers by cross-reference without repeating the invocation block.
for f in $(grep -rlE 'run_in_background: true|backgrounded' skills/); do
  grep -qE 'nohup|backgrounding rule' "$f" || err "$f backgrounds a worker but carries neither the no-&/nohup/disown rule nor a pointer to fire's"
done

# Ledger writes are code, not a transcription task; every writer invokes the one
# measured appender. Simmer keeps its per-lap metadata; other stages sweep the session.
for s in fire taste refire simmer; do
  must_contain "skills/$s/SKILL.md" 'scripts/ledger-append.py' "its ledger write uses the measured appender"
done
must_contain skills/simmer/SKILL.md '--skill simmer' "simmer's per-lap write carries its own skill tag"
if grep -R -qF '{"ts":' skills/; then
  err "skills must not hand-write ledger JSON lines"
else
  ok "skills do not hand-write ledger JSON lines"
fi
if grep -R -nE '(>>|tee[[:space:]]+-a).*(~/.expo/ledger\.jsonl|ledger\.jsonl)|(~/.expo/ledger\.jsonl|ledger\.jsonl).*(>>|tee[[:space:]]+-a)' skills/ >/dev/null; then
  err "skills must not hand-roll appends to ~/.expo/ledger.jsonl"
else
  ok "skills use the appender as the sole ledger writer"
fi

# `ultra` multiplies token spend by design, on a run nobody is watching. The rule that
# forbids it was model-specific until 0.14.0 and had no invariant at all - a mutation
# test deleted it and CI stayed green. Two teeth: fire still carries the prohibition,
# and no skill wires an ultra effort into an actual invocation.
must_contain skills/fire/SKILL.md 'ultra' "fire must keep the prohibition on ultra reasoning for delegated background runs"
wired=$(grep -rlF 'model_reasoning_effort=ultra' skills/ || true)
if [ -n "$wired" ]; then
  err "a skill wires an ultra reasoning effort into an invocation: $wired"
else
  ok "no skill wires an ultra reasoning effort"
fi

# Every plugin-root path a skill or template names actually ships in the repo.
for p in $(grep -rho 'CLAUDE_PLUGIN_ROOT}/[A-Za-z0-9._/-]*' skills/ templates/ | sed 's|^CLAUDE_PLUGIN_ROOT}/||' | sort -u); do
  [ -e "$p" ] || err "\${CLAUDE_PLUGIN_ROOT}/$p is referenced but does not exist"
done

# Every relative markdown link resolves - skills/, README, and docs alike.
for f in $(find skills docs -name '*.md') README.md AGENTS.md; do
  for l in $(grep -o ']([^)]*)' "$f" | sed 's/^](//; s/)$//'); do
    case $l in http*|'#'*|../../issues/*) continue ;; esac
    [ -e "$(dirname "$f")/${l%%#*}" ] || err "$f links $l which does not exist"
  done
done

# ...and every fragment on a relative link names a heading in its target. The loop
# above proves the file; a `#0170` that no heading slugs to passes it and 404s on
# GitHub (0.17.0 shipped one briefly). Slugs follow GitHub's rule: lowercase, keep
# only letters, digits, spaces and hyphens, spaces to hyphens, repeats get -1, -2.
# Headings and links inside fenced code are neither - a `# comment` in a bash block
# must not mint an anchor. Zero links found means the scan broke, not that all pass.
fragment_errors=$(python3 - README.md CHANGELOG.md AGENTS.md skills docs templates <<'PY'
import os, re, sys

heading = re.compile(r"^#{1,6}\s+(.*?)\s*#*\s*$")
link = re.compile(r"\]\(([^)\s]*?)#([^)\s]+)\)")

def body_lines(path):  # lines outside code fences
    fenced = False
    for line in open(path, encoding="utf-8"):
        if line.startswith(chr(96) * 3):
            fenced = not fenced
            continue
        if not fenced:
            yield line

def slugs(path):
    seen, out = {}, set()
    for line in body_lines(path):
        m = heading.match(line)
        if not m:
            continue
        text = re.sub(r"[^a-z0-9 -]", "", m.group(1).lower()).replace(" ", "-")
        n = seen.get(text, 0)
        seen[text] = n + 1
        out.add(text if n == 0 else f"{text}-{n}")
    return out

files = []
for arg in sys.argv[1:]:
    if os.path.isdir(arg):
        for root, _, names in os.walk(arg):
            files += [os.path.join(root, n) for n in names if n.endswith(".md")]
    else:
        files.append(arg)

checked, cache = 0, {}
for f in sorted(files):
    try:
        lines = list(body_lines(f))
    except OSError as e:
        print(f"{f} cannot be scanned for links: {e}")
        continue
    for line in lines:
        for target, frag in link.findall(line):
            if target.startswith(("http://", "https://")) or target.startswith("../../issues/"):
                continue
            path = os.path.normpath(os.path.join(os.path.dirname(f), target)) if target else f
            checked += 1
            if path not in cache:
                try:
                    cache[path] = slugs(path)
                except OSError as e:
                    cache[path] = None
                    print(f"{f} links {target}#{frag} but the target cannot be read: {e}")
            if cache[path] is None:
                continue
            if frag not in cache[path]:
                print(f"{f} links {target}#{frag} but {path} has no heading with that slug")
if checked == 0:
    print("found no relative links with a fragment - the anchor scan itself is broken")
PY
)
if [ "$?" -ne 0 ]; then
  err "anchor check failed to run"
elif [ -z "$fragment_errors" ]; then
  ok "every relative link's fragment names a heading in its target"
else
  err "$fragment_errors"
fi
section_ok "cross-file invariants"

# 3b. Pricing freshness ---------------------------------------------------------
# prices.md is manual data; these checks make its staleness loud instead of silent.
# Thresholds match observed drift, not a guess: sol moved inside five days, and three
# verification passes found four wrong rows (terra, luna, sonnet, sol). 14 warns, 30 fails.
PRICES=skills/receipts/references/prices.md
# Alias banners are priceable only through their current, dated target mapping. The
# Model cell is the logged lookup key; the target row's cited URLs establish which
# sources are acceptable without assuming a particular vendor or URL. An alias can only
# inherit a price from a priced target.
alias_errors=$(python3 - "$PRICES" <<'PY'
import re
import sys

path = sys.argv[1]
slug = re.compile(r"[a-z0-9][a-z0-9.-]*")
mapping = re.compile(r"\balias of ([a-z0-9.-]+) as of ([0-9]{4}-[0-9]{2}-[0-9]{2})\b")
url = re.compile(r"https?://[^\s|]+")
decimal = re.compile(r"[0-9]+(?:\.[0-9]+)?")
rows = {}
aliases = []

for line in open(path, encoding="utf-8"):
    if not line.startswith("|"):
        continue
    cells = [cell.strip() for cell in line.strip().split("|")[1:-1]]
    if len(cells) != 5 or cells[0] == "Model" or not decimal.fullmatch(cells[3]):
        continue
    rows[cells[0]] = cells
    if "alias of" in cells[4]:
        aliases.append(cells)

if not aliases:
    print("prices.md names no alias rows - receipt alias pricing has no data")
for alias in aliases:
    model, incoming, outgoing, blend, source = alias
    if not slug.fullmatch(model):
        print(f"prices.md alias Model cell must be a bare slug: {model}")
    match = mapping.search(source)
    if not match:
        print(f"prices.md alias Source must name a dated target: {model}")
        continue
    alias_urls = set(url.findall(source))
    if not alias_urls:
        print(f"prices.md alias Source must contain a URL: {model}")
    target = match.group(1)
    target_row = rows.get(target)
    if target_row is None:
        print(f"prices.md alias target '{target}' has no priced row (alias {model})")
        continue
    target_urls = set(url.findall(target_row[4]))
    if not target_urls:
        print(f"prices.md alias target '{target}' has no source URL (alias {model})")
    elif not alias_urls & target_urls:
        print(f"prices.md alias Source must cite a URL from target '{target}' (alias {model})")
    if (incoming, outgoing, blend) != tuple(target_row[1:4]):
        print(f"prices.md alias '{model}' figures do not match target '{target}'")
PY
)
if [ -z "$alias_errors" ]; then
  ok "prices.md alias rows use bare slugs, sourced targets, and matching prices"
else
  while IFS= read -r problem; do
    err "$problem"
  done <<EOF
$alias_errors
EOF
fi
if grok_price_error=$(python3 - "$PRICES" 2>&1 <<'PY'
import re
import sys
from pathlib import Path

try:
    lines = Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
except (OSError, UnicodeError) as error:
    sys.exit(f"cannot read {sys.argv[1]}: {error.strerror if isinstance(error, OSError) else error}")
header = "| Model | In $/MTok | Out $/MTok | 50/50 blend $/MTok | Source |"
if lines.count(header) != 1:
    sys.exit("expected one receipt price table")
rows = {}
for line in lines[lines.index(header) + 2:]:
    if not line.startswith("|"):
        break
    cells = [cell.strip() for cell in line.split("|")[1:-1]]
    if not cells or cells[0] not in ("grok-4.7", "grok-4.7-build"):
        continue
    model = cells[0]
    if (model in rows or len(cells) != 5 or not cells[4]
            or not all(re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", price) for price in cells[1:4])):
        sys.exit(f"invalid or duplicate priced row for {model}")
    rows[model] = cells[4]
if "grok-4.7" not in rows or "alias of" in rows["grok-4.7"]:
    sys.exit("grok-4.7 must have a priced model row")
if not re.search(r"\balias of grok-4\.7 as of \d{4}-\d{2}-\d{2}\b",
                 rows.get("grok-4.7-build", "")):
    sys.exit("grok-4.7-build must have a priced alias row resolving to grok-4.7")
PY
); then
  ok "fire's Grok model and its ledger alias are priced"
else
  err "Grok receipt pricing: ${grok_price_error:-parser failed}"
fi
if agy_price_error=$(python3 - "$PRICES" 2>&1 <<'PY'
import re
import sys
from pathlib import Path

lines = Path(sys.argv[1]).read_text(encoding="utf-8").splitlines()
header = "| Model | In $/MTok | Out $/MTok | 50/50 blend $/MTok | Source |"
if lines.count(header) != 1:
    sys.exit("expected one receipt price table")
base, model = "gemini-4-hydrogen", "gemini-4-hydrogen-high"
rows = {}
for line in lines[lines.index(header) + 2:]:
    if not line.startswith("|"):
        break
    cells = [cell.strip() for cell in line.split("|")[1:-1]]
    if not cells or cells[0] not in (base, model):
        continue
    if (cells[0] in rows or len(cells) != 5 or not cells[4]
            or not all(re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", price) for price in cells[1:4])):
        sys.exit(f"invalid or duplicate priced row for {cells[0]}")
    rows[cells[0]] = cells[1:]
if base not in rows or "alias of" in rows[base][-1]:
    sys.exit(f"{base} must have a priced model row")
if model not in rows or not re.search(
        rf"\balias of {base} as of \d{{4}}-\d{{2}}-\d{{2}}\b", rows[model][-1]):
    sys.exit(f"{model} must have a priced alias row resolving to {base}")
if rows[model][:3] != rows[base][:3]:
    sys.exit(f"{model} prices must match {base}")
PY
); then
  ok "fire's agy model resolves to a priced alias"
else
  err "agy receipt pricing: ${agy_price_error:-parser failed}"
fi
asof=$(sed -n 's/.*verified \([0-9][0-9-]*\).*/\1/p' "$PRICES" | head -1)
if [ -n "$asof" ]; then
  age=$(python3 -c "from datetime import date; print((date.today() - date.fromisoformat('$asof')).days)" 2>/dev/null)
  if [ -n "$age" ] && [ "$age" -gt 30 ]; then
    err "prices.md as-of date ($asof) is $age days old - re-verify list prices and bump the date"
  elif [ -n "$age" ] && [ "$age" -gt 14 ]; then
    warn "prices.md as-of date ($asof) is $age days old - consider re-verifying"
  fi
else
  err "prices.md carries no parseable 'verified YYYY-MM-DD' as-of date"
fi
# Date-bound notes ("through YYYY-MM-DD") must not silently outlive their window.
for d in $(grep -oE 'through [0-9]{4}-[0-9]{2}-[0-9]{2}' "$PRICES" | grep -oE '[0-9-]+$'); do
  expired=$(python3 -c "from datetime import date; print(1 if date.today() > date.fromisoformat('$d') else 0)" 2>/dev/null)
  [ "$expired" = 1 ] && err "prices.md has a 'through $d' note that has expired - the row it qualifies is now wrong"
done
section_ok "pricing freshness"

# 3c. Measurement scripts -----------------------------------------------------
if python3 -c 'import ast; ast.parse(open("scripts/stamp-changelog.py").read())'; then
  ok "scripts/stamp-changelog.py parses"
else
  err "scripts/stamp-changelog.py does not parse"
fi
if python3 -c 'import ast; ast.parse(open("scripts/diffscan.py").read())'; then
  ok "scripts/diffscan.py parses"
else
  err "scripts/diffscan.py does not parse"
fi
DIFFSCAN_EXPECTED=$(mktemp)
cat > "$DIFFSCAN_EXPECTED" <<'EOF'
## Change scan

- 8 files changed, +9/-22
- by path pattern: config 2, generated 1, docs 1, source 3, tests 1
- new files 1, deleted 1, renamed 1

### Manifest-line matches
- Pattern list: manifest-line regular expressions
- package.json: +1/-1 matched lines

### Removed-line matches
- Pattern list: removed-line substrings (case-insensitive)
- src/gone.py:-raise Gone()
- src/pay.ts:-} catch (err) {
- src/pay.ts:-  except Error:
- src/pay.ts:-  finally:
- src/pay.ts:-  rescue StandardError
- src/pay.ts:-  throw error
- src/pay.ts:-  raise Error()
- src/pay.ts:-  assert ready
- src/pay.ts:-  validate(data)
- src/pay.ts:-  if err != nil {
- src/pay.ts:-  panic("bad")
- src/pay.ts:-  authorize(user)
- src/pay.ts:-  authenticate(user)
- src/pay.ts:-  permission = false
- src/pay.ts:-  sanitize(input)
- ... and 2 more

### Test-pattern matches
- Pattern list: test-pattern substrings (case-sensitive)
- +3/-1 matched lines
EOF
if python3 scripts/diffscan.py --min-lines 1 scripts/fixtures/diffscan.diff | diff -u "$DIFFSCAN_EXPECTED" - >/dev/null; then
  ok "diffscan.py reports the fixture exactly"
else
  err "diffscan.py fixture output differs:"; python3 scripts/diffscan.py --min-lines 1 scripts/fixtures/diffscan.diff
fi
# Every fixture is pinned to its full expected output, not a few greps. A loose
# assertion is how the empty-file blocker and a corrupt fixture both survived a run.
for fixture in scripts/fixtures/*.diff; do
  expected="${fixture%.diff}.expected"
  if [ ! -f "$expected" ]; then
    err "$fixture has no golden $expected - every fixture pins its full output"
    continue
  fi
  if actual=$(python3 scripts/diffscan.py --min-lines 0 "$fixture" 2>&1) &&
    printf '%s\n' "$actual" | diff -q - "$expected" >/dev/null; then
    ok "diffscan.py matches the golden output for $(basename "$fixture")"
  else
    err "diffscan.py output differs from $expected:
$(printf '%s\n' "$actual" | diff - "$expected" | head -12)"
  fi
done
# A golden file with no fixture beside it is a leftover that pins nothing.
for expected in scripts/fixtures/*.expected; do
  fixture="${expected%.expected}"
  [ -f "$fixture.diff" ] || [ -f "$fixture.log" ] || err "$expected has no fixture beside it"
done
# A result without its matching log models no possible completed Codex job.
for result in scripts/fixtures/*.result; do
  fixture="${result%.result}"
  [ -f "$fixture.log" ] || err "$result has no log fixture beside it"
done

if python3 scripts/diffscan.py --min-lines 1 scripts/fixtures/diffscan-paths.diff | grep -Fx -- '- 2 files changed, +2/-2' >/dev/null; then
  ok "diffscan.py reads spaced and C-quoted Git paths"
else
  err "diffscan.py must read spaced and C-quoted Git paths"
fi
if [ "$(python3 scripts/diffscan.py --min-lines 0 scripts/fixtures/diffscan-combined.diff)" = '- 1 combined diff entries were not line-counted' ]; then
  ok "diffscan.py reports combined diffs without invented totals"
else
  err "diffscan.py must report combined diffs separately"
fi
if [ "$(printf '%s\n' 'diff --git a/broken.py b/broken.py' '@@ unreadable hunk' | python3 scripts/diffscan.py --min-lines 0 -)" = '- 1 diff entries were unreadable' ]; then
  ok "diffscan.py suppresses zero totals when every entry is skipped"
else
  err "diffscan.py must suppress zero totals when every entry is skipped"
fi
out=$(python3 scripts/diffscan.py scripts/fixtures/no-such.diff 2>&1)
rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -Fx "diffscan: cannot read 'scripts/fixtures/no-such.diff': No such file or directory" >/dev/null; then
  ok "diffscan.py reports unreadable input"
else
  err "diffscan.py must reject unreadable input (rc $rc): $out"
fi
out=$(python3 scripts/diffscan.py --min-lines -1 - 2>&1)
rc=$?
if [ "$rc" -ne 0 ] && [ "$out" = 'diffscan: --min-lines must be a non-negative integer' ]; then
  ok "diffscan.py reports invalid arguments"
else
  err "diffscan.py must reject invalid arguments (rc $rc): $out"
fi
if [ -z "$(python3 scripts/diffscan.py scripts/fixtures/diffscan.diff)" ] \
  && [ -z "$(printf 'not a diff\n' | python3 scripts/diffscan.py --min-lines 1 -)" ]; then
  ok "diffscan.py drops below-threshold and malformed input"
else
  err "diffscan.py must drop below-threshold and malformed input"
fi
for f in scripts/fixtures/*.diff; do
  if [ "$(basename "$f")" = diffscan-combined.diff ]; then
    if ! git apply --stat "$f" >/dev/null 2>&1; then
      ok "diffscan combined fixture is the documented git-apply exception"
    else
      err "$f must remain a standalone git-apply exception"
    fi
  elif git apply --stat "$f" >/dev/null 2>&1; then
    ok "git apply --stat accepts $f"
  else
    err "git apply --stat rejects $f"
  fi
done
rm -f "$DIFFSCAN_EXPECTED"
STAMP_FIX=$(mktemp)
today=$(date -u +%F)
stamp_case() { # heading, version, expected-heading-or-FAIL
  printf '%s\n\n- entry.\n' "$1" > "$STAMP_FIX"
  before=$(cat "$STAMP_FIX")
  out=$(python3 scripts/stamp-changelog.py "$2" "$STAMP_FIX" 2>&1)
  rc=$?
  if [ "$3" = FAIL ]; then
    if [ "$rc" -eq 1 ] && [ "$before" = "$(cat "$STAMP_FIX")" ]; then
      ok "stamp-changelog.py refuses: $1"
    else
      err "stamp-changelog.py should have refused '$1' and left the file untouched (rc $rc): $out"
    fi
  elif [ "$rc" -eq 0 ] && [ "$out" = "$3" ] && head -1 "$STAMP_FIX" | grep -Fx "$3" >/dev/null; then
    ok "stamp-changelog.py stamps: $1"
  else
    err "stamp-changelog.py expected '$3' for '$1' (rc $rc), got '$out'"
  fi
}
stamp_case '## Unreleased - 0.7.13 - a title' 0.7.13 "## 0.7.13 - $today - a title"
stamp_case '## Unreleased - 0.7.13' 0.7.13 "## 0.7.13 - $today"
stamp_case '## Unreleased' 0.7.13 "## 0.7.13 - $today"
stamp_case '## Unreleased - a title with no version' 0.7.13 "## 0.7.13 - $today - a title with no version"
stamp_case '## Unreleased - 0.9.9 - wrong version' 0.7.13 FAIL
stamp_case '## 0.7.12 - 2026-07-27' 0.7.13 FAIL
rm -f "$STAMP_FIX"

if [ -x scripts/orch-tokens.py ]; then
  ok "scripts/orch-tokens.py is executable"
else
  err "scripts/orch-tokens.py must exist and be executable"
fi
if python3 -c 'import ast; ast.parse(open("scripts/orch-tokens.py").read())'; then
  ok "scripts/orch-tokens.py parses"
else
  err "scripts/orch-tokens.py does not parse"
fi
if python3 -c 'import ast; ast.parse(open("scripts/ledger-append.py").read())'; then
  ok "scripts/ledger-append.py parses"
else
  err "scripts/ledger-append.py does not parse"
fi
if [ -x scripts/tab.sh ]; then
  ok "scripts/tab.sh is executable"
else
  err "scripts/tab.sh must exist and be executable"
fi
if bash -n scripts/tab.sh; then
  ok "scripts/tab.sh parses"
else
  err "scripts/tab.sh does not parse"
fi
if [ -x scripts/bench.sh ]; then
  ok "scripts/bench.sh is executable"
else
  err "scripts/bench.sh must exist and be executable"
fi
if bash -n scripts/bench.sh; then
  ok "scripts/bench.sh parses"
else
  err "scripts/bench.sh does not parse"
fi

FIXHOME=$(mktemp -d)
mkdir -p "$FIXHOME/projects/-fixture"
printf '%s\n' \
  '{"type":"user","timestamp":"2026-01-01T00:00:00Z"}' \
  '{"type":"assistant","timestamp":"2026-01-01T00:00:00Z","message":{"usage":{"input_tokens":5,"output_tokens":5}}}' \
  '{"type":"assistant","timestamp":"2026-01-02T00:00:00Z","message":{"usage":{"input_tokens":2,"output_tokens":2}}}' \
  '{"type":"assistant","timestamp":"2026-01-02T00:00:00.500Z","message":{"usage":{"input_tokens":100,"output_tokens":40}}}' \
  '{"type":"assistant","timestamp":"2026-01-03T00:00:00Z","message":{"usage":{"input_tokens":10,"output_tokens":1}}}' \
  > "$FIXHOME/projects/-fixture/aaaa-bbbb.jsonl"

out=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/orch-tokens.py aaaa-bbbb 2026-01-02T00:00:00Z)
rc=$?
[ "$rc" -eq 0 ] && [ "$out" = 155 ] && ok "orch-tokens.py sums fixture window inclusively" || err "orch-tokens.py fixture window expected rc 0 and 155, got rc $rc and '$out'"
out=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/orch-tokens.py aaaa-bbbb 2027-01-01T00:00:00Z)
rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && ok "orch-tokens.py drops empty fixture window" || err "orch-tokens.py empty fixture window expected rc 0 and no output, got rc $rc and '$out'"
out=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/orch-tokens.py aaaa-bbbb 2026-01-02T00:00:00Z 2026-01-03T00:00:00Z)
rc=$?
[ "$rc" -eq 0 ] && [ "$out" = 144 ] && ok "orch-tokens.py honors fixture upper bound" || err "orch-tokens.py bounded fixture window expected rc 0 and 144, got rc $rc and '$out'"

printf '%s\n' \
  '{"type":"assistant","timestamp":"2026-01-02T00:00:00Z","message":{"usage":null}}' \
  > "$FIXHOME/projects/-fixture/usage-null.jsonl"
out=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/orch-tokens.py usage-null 2026-01-02T00:00:00Z)
rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && ok "orch-tokens.py drops invalid usage" || err "orch-tokens.py invalid usage expected rc 0 and no output, got rc $rc and '$out'"

printf '%s\n' \
  '{"type":"assistant","timestamp":"2026-01-02T00:00:00Z","message":{"usage":{"input_tokens":1,"output_tokens":1}}}' \
  'not valid JSON' \
  > "$FIXHOME/projects/-fixture/malformed-line.jsonl"
out=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/orch-tokens.py malformed-line 2026-01-02T00:00:00Z)
rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && ok "orch-tokens.py drops a transcript containing a malformed line" || err "orch-tokens.py malformed transcript expected rc 0 and no output, got rc $rc and '$out'"

for fixture in missing-input-tokens missing-output-tokens; do
  if [ "$fixture" = missing-input-tokens ]; then
    usage='{"output_tokens":1}'
  else
    usage='{"input_tokens":1}'
  fi
  printf '{"type":"assistant","timestamp":"2026-01-02T00:00:00Z","message":{"usage":%s}}\n' "$usage" \
    > "$FIXHOME/projects/-fixture/$fixture.jsonl"
  out=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/orch-tokens.py "$fixture" 2026-01-02T00:00:00Z)
  rc=$?
  [ "$rc" -eq 0 ] && [ -z "$out" ] && ok "orch-tokens.py drops an assistant record with $fixture" || err "orch-tokens.py $fixture expected rc 0 and no output, got rc $rc and '$out'"
done

mkdir -p "$FIXHOME/projects/-fixture-duplicate"
printf '%s\n' '{"type":"assistant","timestamp":"2026-01-02T00:00:00Z","message":{"usage":{"input_tokens":1,"output_tokens":1}}}' \
  > "$FIXHOME/projects/-fixture/two-match.jsonl"
cp "$FIXHOME/projects/-fixture/two-match.jsonl" "$FIXHOME/projects/-fixture-duplicate/two-match.jsonl"
out=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/orch-tokens.py two-match 2026-01-02T00:00:00Z)
rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && ok "orch-tokens.py drops ambiguous transcript matches" || err "orch-tokens.py ambiguous matches expected rc 0 and no output, got rc $rc and '$out'"

# A transcript is written live: its final line can be mid-write. That is a record not yet
# finished, not a damaged one - treating it as corruption threw away a window that was
# measurable, and ledger-append still marked the job, so the loss was permanent.
printf '%s\n' '{"type":"assistant","timestamp":"2026-01-01T00:00:00Z","message":{"usage":{"input_tokens":10,"output_tokens":5}}}' > "$FIXHOME/projects/-fixture/live.jsonl"
printf '%s' '{"type":"assistant","timestamp":"2026-01-01T00:01:00Z","message":{"usa' >> "$FIXHOME/projects/-fixture/live.jsonl"
live=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/orch-tokens.py live 2025-01-01T00:00:00Z)
if [ "$live" = 15 ]; then
  ok "orch-tokens.py measures a transcript whose final line is still being written"
else
  err "orch-tokens.py must skip only the unterminated final line, got '$live' (want 15)"
fi

TAB_LEDGER=$(mktemp)
printf '%s\n' \
  '{"tokens":20,"claude_tokens":10}' \
  '{"tokens":30}' \
  > "$TAB_LEDGER"
tab=$(bash scripts/tab.sh "$TAB_LEDGER")
rc=$?
# 20/10 on the paired line, NOT 50/10 across both: the unpaired line's 30 worker
# tokens have no denominator, and folding them in as zero is what reported 5.1x on a
# ledger whose like-for-like split was 2.8x.
if [ "$rc" -eq 0 ] && printf '%s' "$tab" | jq -e '.jobs == 2 and .worker_tokens == 50 and .orchestration_tokens == 10 and .work_split == "2x worker:orchestrator" and .split_excludes_jobs == 1' >/dev/null; then
  ok "tab.sh splits like for like and counts the jobs it excluded"
else
  err "tab.sh fixture totals or work split are wrong (rc $rc): $tab"
fi

LEDGER_FIX=$(mktemp -d)
seed_job() { # job-dir fixture-name
  cp "scripts/fixtures/$2.log" "$1/job.log"
  [ ! -f "scripts/fixtures/$2.result" ] || cp "scripts/fixtures/$2.result" "$1/result.md"
}
mkdir "$LEDGER_FIX/job"
seed_job "$LEDGER_FIX/job" ledger-complete
out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/job" --skill fire --repo fixture --ledger "$LEDGER_FIX/ledger.jsonl")
rc=$?
normal=$(printf '%s\n' "$out" | sed -E 's/"ts":"[^"]+"/"ts":"<ts>"/')
if [ "$rc" -eq 0 ] && [ "$(wc -l < "$LEDGER_FIX/ledger.jsonl")" -eq 1 ] &&
  [ "$(cat "$LEDGER_FIX/job/.ledgered")" = "$out" ] &&
  printf '%s\n' "$normal" | diff -q scripts/fixtures/ledger-complete.expected - >/dev/null; then
  ok "ledger-append.py writes the complete fixture and its exact marker"
else
  err "ledger-append.py complete fixture expected one golden line (rc $rc): $out"
fi
if python3 -m json.tool "$LEDGER_FIX/ledger.jsonl" >/dev/null; then
  ok "ledger-append.py strips token separators into parseable JSON"
else
  err "ledger-append.py wrote invalid JSON for a comma-separated token summary"
fi
out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/job" --skill fire \
  --repo fixture --ledger "$LEDGER_FIX/ledger.jsonl" 2>"$LEDGER_FIX/repeated-job.stderr")
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ] &&
  [ "$(wc -l < "$LEDGER_FIX/ledger.jsonl")" -eq 1 ] &&
  grep -Fxq "ledger-append: skipped already ledgered job dir: $LEDGER_FIX/job" \
    "$LEDGER_FIX/repeated-job.stderr"; then
  ok "ledger-append.py --job honours its marker and appends exactly once"
else
  err "ledger-append.py repeated --job must be a legible no-op (rc $rc): $out"
fi
tab=$(bash scripts/tab.sh "$LEDGER_FIX/ledger.jsonl")
rc=$?
if [ "$rc" -eq 0 ] && printf '%s' "$tab" | jq -e '.jobs == 1 and .worker_tokens == 156605' >/dev/null; then
  ok "tab.sh renders a ledger produced by ledger-append.py"
else
  err "tab.sh cannot render the ledger-append.py fixture (rc $rc): $tab"
fi

fixture_nonempty() {
  if [ -s "$1" ]; then
    return 0
  fi
  err "fixture missing or empty: $1"
  return 1
}

# The worker contract is executable policy for current and later routing phases.
workers_doc_check() {
  local detail
  if detail=$(python3 - "$1" <<'PY' 2>&1
import re
import shlex
import sys
from pathlib import Path

check = sys.argv[1]
check_agy_exit = check == "agy-exit"
if check_agy_exit:
    check = "agy"
sections = {}
blocks = []
section = fence = None
try:
    lines = Path("skills/fire/references/workers.md").read_text(encoding="utf-8").splitlines()
except (OSError, UnicodeError) as error:
    sys.exit(str(error))
for number, line in enumerate(lines, 1):
    marker = re.fullmatch(r" {0,3}(`{3,}|~{3,})(.*)", line)
    if fence is not None:
        if (marker and marker[1][0] == fence[0] and len(marker[1]) >= len(fence)
                and not marker[2].strip()):
            blocks.append((start, "\n".join(block)))
            fence = None
        else:
            block.append(line)
    elif marker and (marker[1][0] == "~" or "`" not in marker[2]):
        fence, start, block = marker[1], number, []
    else:
        heading = re.fullmatch(r" {0,3}(#{2,3})(?=[ \t]|$)[ \t]*(.*?)(?:[ \t]+#+)?[ \t]*", line)
        if heading:
            level, title = heading.groups()
            if level == "##":
                section = title
                if section in sections:
                    sys.exit(f"duplicate section: {section}")
                sections[section] = []
            elif section is not None:
                sections[section].append(title)
            else:
                sys.exit(f"subsection outside a worker section: {title}")
if fence is not None:
    sys.exit(f"unclosed fence on line {start}")

if check == "sections":
    expected = ["Preflight", "Invocation", "Sandbox", "Result", "Failure signatures",
                "Quota and auth"]
    if sections != dict.fromkeys(("codex", "grok", "agy"), expected):
        sys.exit("expected codex, grok and agy with all six subsections in order")
    sys.exit(0)

grok_env = {
    "GROK_CLAUDE_AGENTS_ENABLED=0", "GROK_CLAUDE_HOOKS_ENABLED=0",
    "GROK_CLAUDE_MCPS_ENABLED=0", "GROK_CLAUDE_RULES_ENABLED=0",
    "GROK_CLAUDE_SKILLS_ENABLED=0", "GROK_MANAGED_MCPS_ENABLED=0",
}

def commands(block):
    for line in block.replace("\\\n", "").splitlines():
        # Parse simple shell commands, keeping other commands and comments from
        # supplying flags or environment variables to the invocation being checked.
        lexer = shlex.shlex(line, posix=True, punctuation_chars=";&|")
        lexer.whitespace_split = True
        words = []
        tokens = list(lexer)
        for index, word in enumerate(tokens):
            if check_agy_exit and not word:
                # The agy invocation passes an empty string as its -p value.
                words.append(word)
                continue
            if all(char in ";&|" for char in word):
                stamps_exit = (tokens[index:] == [";", "echo", "$?", ">", "$JOB/exit"]
                               and line.rstrip().endswith('; echo $? > "$JOB/exit"'))
                yield words, stamps_exit
                words = []
            else:
                words.append(word)
        yield words, False

found = 0
for start, block in blocks:
    if check not in block:
        continue
    for words, stamps_exit in commands(block):
        prefix = []
        while words and (words[0] in ("env", "command", "if", "then", "do", "!")
                         or re.match(r"[A-Za-z_][A-Za-z0-9_]*=", words[0])):
            prefix.append(words.pop(0))
        if not words or Path(words[0]).name != check:
            continue
        args = words[1:]
        if check == "grok":
            found += 1
            if (not any(pair in (("--sandbox", "workspace"), ("--sandbox", "read-only"))
                        for pair in zip(args, args[1:]))
                    or "-m" not in args[:-1] or not grok_env.issubset(prefix)):
                sys.exit(f"fence at line {start} requires grok sandbox, -m and all six isolation variables")
            if not stamps_exit:
                sys.exit(f'fence at line {start} must end the grok invocation with echo $? > "$JOB/exit"')
        elif any(arg == "--output-format" or arg.startswith("--output-format=") for arg in args):
            found += 1
            if ("--sandbox" not in args or "--model" not in args[:-1]
                    or "EXPO_WORKER=1" not in prefix
                    or any(arg.split("=", 1)[0] == "--dangerously-skip-permissions" for arg in args)):
                sys.exit(f"fence at line {start} requires agy sandbox, --model and EXPO_WORKER=1 without permission skipping")
            if check_agy_exit and not stamps_exit:
                sys.exit(f'fence at line {start} must end the agy invocation with echo $? > "$JOB/exit"')
if not found:
    sys.exit(f"no fenced {check} invocation found")
PY
  ); then
    ok "workers.md $1 contract"
  else
    err "workers.md $1 contract: $detail"
  fi
}
workers_doc_check sections
workers_doc_check grok
workers_doc_check agy
workers_doc_check agy-exit

if agy_guard_error=$(python3 - <<'PY' 2>&1
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

guard = Path("scripts/agy-guard.sh").resolve()
bypass = '{"toolCall":{"name":"run_command","args":{"BypassSandbox":true}}}'
command = '{"toolCall":{"name":"run_command","args":{}}}'
cases = [
    ("without EXPO_WORKER", bypass, "", None),
    ("BypassSandbox", bypass, "deny", "1"),
    ("run_command without bypass", command, "allow", "1"),
    ("edit_file", '{"toolCall":{"name":"edit_file"}}', "allow", "1"),
    ("invalid JSON", "{", "deny", "1"),
    ("JSON array", "[]", "deny", "1"),
    ("missing toolCall.name", '{"toolCall":{}}', "deny", "1"),
    ("without python3", command, "deny", "1"),
]
for name in (
    "search_web", "read_url_content", "browser_open", "list_browser_tabs",
    "click_browser_pixel", "call_mcp_tool", "start_subagent_task", "search_marketplace",
):
    cases.append((name, json.dumps({"toolCall": {"name": name}}), "deny", "1"))

with tempfile.TemporaryDirectory() as sh_path:
    Path(sh_path, "sh").symlink_to("/bin/sh")
    for label, payload, expected, worker in cases:
        env = os.environ.copy()
        if worker is None:
            env.pop("EXPO_WORKER", None)
        else:
            env["EXPO_WORKER"] = worker
        if label == "without python3":
            env["PATH"] = sh_path
        try:
            run = subprocess.run([guard], input=payload, text=True, capture_output=True,
                                 timeout=5, env=env)
        except (OSError, subprocess.TimeoutExpired) as error:
            sys.exit(f"{label}: cannot run guard: {error}")
        if run.returncode or run.stderr:
            sys.exit(f"{label}: guard exited {run.returncode}, stderr={run.stderr!r}")
        if not expected and not run.stdout:
            continue
        try:
            decision = json.loads(run.stdout)
        except ValueError:
            decision = None
        if expected == "allow" and decision == {"decision": "allow"}:
            continue
        if (expected == "deny" and isinstance(decision, dict)
                and decision.get("decision") == "deny"
                and isinstance(decision.get("reason"), str) and decision["reason"].strip()):
            continue
        sys.exit(f"{label}: expected {expected or 'silence'}, got {run.stdout!r}")
PY
); then
  ok "agy guard enforces the worker permission table and fails closed"
else
  err "agy guard: ${agy_guard_error:-test runner failed}"
fi

stage_stream_job() { # job-dir worker
  local job=$1 fixture="scripts/fixtures/ledger-$2-clean"
  mkdir "$job" && cp "$fixture.stream" "$job/stream.jsonl" &&
    cp "$fixture.result" "$job/result.md" && cp "$fixture.log" "$job/job.log" &&
    printf '%s\n' "$2" > "$job/worker" &&
    printf '%s\n' '2026-01-02T00:00:00Z' > "$job/started" &&
    printf '%s\n' 'tier: sol shape=standard override=no' > "$job/tier"
}

mutate_stream_job() { # job-dir worker scenario
  local job=$1 worker=$2 stream="$1/stream.jsonl"
  case "$3" in
    terminal-not-last) printf '{}\n' >> "$stream" ;;
    missing-result) rm "$job/result.md" ;;
    wrong-result) printf 'Different result.\n' > "$job/result.md" ;;
    invalid-json) sed -i.bak '2s/.*/not JSON/' "$stream" ;;
    bad-worker) printf 'gemini\n' > "$job/worker" ;;
    soft-deny) cp scripts/fixtures/ledger-agy-softdeny.log "$job/job.log" ;;
    terminal-error|bypass-done|two-models)
      python3 - "$stream" "$worker" "$3" <<'PY'
import json
import sys
from pathlib import Path

stream, worker, scenario = sys.argv[1:]
path = Path(stream)
events = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]
terminal = events[-1]
if scenario == "terminal-error":
    if worker == "grok":
        terminal["is_error"] = True
    else:
        terminal["result"]["status"] = "ERROR"
elif scenario == "bypass-done":
    step = next(event["step_update"] for event in events if event["event"] == "step_update"
                and event["step_update"]["tool_name"] == "run_command"
                and event["step_update"]["state"] == "DONE")
    step["tool_info"]["parameters"]["BypassSandbox"] = True
else:
    models = terminal["modelUsage"]
    if len(models) != 1 or "extra-model" in models:
        sys.exit("expected one served model in clean grok fixture")
    models["extra-model"] = {}
path.write_text("".join(json.dumps(event) + "\n" for event in events), encoding="utf-8")
PY
      ;;
    *) return 1 ;;
  esac
}

# Plan invariant 7: use the real, sanitized S0 capture for the positive case and
# make each negative case from that same measurable job.
stage_claude_job() {
  local job=$1 scenario=$2 stream=scripts/fixtures/accounts/claude/ok.jsonl
  mkdir "$job" && fixture_nonempty "$stream" && cp "$stream" "$job/stream.jsonl" &&
    printf 'claude\n' > "$job/worker" && printf 'fixture-claude\n' > "$job/account" || return 1
  (set -o pipefail; tail -n 1 "$stream" |
    jq -er 'select(.type == "result") | .result | strings' > "$job/result.md") || return 1
  case "$scenario" in
    missing-exit) ;;
    invalid-exit) printf 'invalid\n' > "$job/exit" ;;
    *) printf '0\n' > "$job/exit" ;;
  esac || return 1
  case "$scenario" in
    valid|missing-exit|invalid-exit) ;;
    result-not-last) printf '%s\n' '{"type":"assistant"}' >> "$job/stream.jsonl" ;;
    result-mismatch) printf 'different result\n' > "$job/result.md" ;;
    api-key)
      jq -c 'if .type == "system" and .subtype == "init" then .apiKeySource = "user" else . end' \
        "$stream" > "$job/stream.jsonl"
      ;;
    unparsable)
      { head -n 1 "$stream" && printf '%s\n' '{broken' && tail -n +2 "$stream"; } > "$job/stream.jsonl"
      ;;
    unknown-worker) printf 'other\n' > "$job/worker" ;;
    *) return 1 ;;
  esac
}

for worker in grok agy; do
  scenarios=(clean terminal-not-last terminal-error missing-result wrong-result invalid-json bad-worker)
  if [ "$worker" = grok ]; then
    scenarios+=(two-models)
  else
    scenarios+=(soft-deny bypass-done)
  fi
  for scenario in "${scenarios[@]}"; do
    fixture="ledger-$worker-$scenario"
    job="$LEDGER_FIX/$fixture"
    if ! stage_stream_job "$job" "$worker" ||
      { [ "$scenario" != clean ] && ! mutate_stream_job "$job" "$worker" "$scenario"; }; then
      err "ledger-append.py $fixture could not stage fixture"
      continue
    fi
    ledger="$job/ledger.jsonl"
    out=$(python3 scripts/ledger-append.py --job "$job" --skill fire --repo fixture \
      --ledger "$ledger" 2>"$job/ledger.stderr")
    rc=$?
    if [ "$scenario" = clean ]; then
      if [ "$rc" -eq 0 ] && [ -s "$ledger" ] && [ "$(wc -l < "$ledger")" -eq 1 ] &&
        [ "$(cat "$ledger")" = "$out" ] && [ "$(cat "$job/.ledgered")" = "$out" ] &&
        sed -E 's/"ts":"[^"]+"/"ts":"<ts>"/' "$ledger" |
          diff -q "scripts/fixtures/$fixture.expected" - >/dev/null; then
        ok "ledger-append.py $fixture matches its golden"
      else
        err "ledger-append.py $fixture expected one golden line (rc $rc): $out"
      fi
    else
      warning=
      case "$scenario" in
        bad-worker) warning='worker stamp ignored: gemini' ;;
        soft-deny) warning='agy job not ledgered: soft deny' ;;
        bypass-done) warning='agy job not ledgered: BypassSandbox step reached DONE' ;;
      esac
      if [ "$rc" -eq 0 ] && [ -z "$out" ] && [ ! -e "$ledger" ] && [ ! -e "$job/.ledgered" ] &&
        { [ -z "$warning" ] || grep -Fq "ledger-append: $warning" "$job/ledger.stderr"; }; then
        ok "ledger-append.py rejects $fixture"
      else
        err "ledger-append.py $fixture expected no row and any required warning (rc $rc): $out"
      fi
    fi
  done
done

if detail=$(python3 - "$LEDGER_FIX" <<'PY' 2>&1
import runpy
import sys
from pathlib import Path

tier_record = runpy.run_path("scripts/ledger-append.py")["tier_record"]
job = Path(sys.argv[1]) / "tier-worker"
job.mkdir()
for suffix, expected_worker in (("", None), (" worker=grok", "grok"), (" worker=gemini", None)):
    (job / "tier").write_text(f"tier: sol shape=standard override=no{suffix}\n", encoding="utf-8")
    record, error = tier_record(job)
    expected = {"tier": "sol", "shape": "standard", "override": False}
    if expected_worker is not None:
        expected["worker"] = expected_worker
    if suffix == " worker=gemini":
        if record is not None or error != "first line does not match the tier format":
            sys.exit("accepted worker=gemini")
    elif record != expected or error is not None:
        sys.exit(f"wrong record for {suffix.strip() or 'the original format'}: {record}, {error}")
PY
); then
  ok "ledger-append.py tier accepts the original format and worker=grok, rejects worker=gemini"
else
  err "ledger-append.py tier worker suffix: $detail"
fi

for scenario in valid result-not-last result-mismatch api-key unparsable unknown-worker missing-exit invalid-exit; do
  job="$LEDGER_FIX/claude-$scenario"
  golden=scripts/fixtures/ledger-claude.golden
  if ! stage_claude_job "$job" "$scenario" ||
    { [ "$scenario" = valid ] && ! fixture_nonempty "$golden"; }; then
    err "ledger-append.py Claude $scenario fixture could not be staged"
    continue
  fi
  python3 scripts/ledger-append.py --job "$job" --skill fire --ledger "$job/ledger.jsonl" \
    > "$job/stdout" 2> "$job/stderr"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    err "ledger-append.py Claude $scenario fixture failed to run (rc $rc)"
  elif [ "$scenario" = valid ]; then
    if cmp -s "$job/stdout" "$job/ledger.jsonl" && cmp -s "$job/.ledgered" "$job/ledger.jsonl" &&
      sed -E 's/"ts":"[^"]+"/"ts":"<ts>"/' "$job/ledger.jsonl" | diff -q "$golden" - >/dev/null; then
      ok "ledger-append.py writes the exact Claude spillover golden row"
    else
      err "ledger-append.py Claude spillover differs from its golden row"
    fi
    if tab=$(bash scripts/tab.sh "$job/ledger.jsonl") &&
      jq -e '.jobs == 1 and .worker_tokens == 1579' <<< "$tab" >/dev/null; then
      ok "tab.sh counts the Claude spillover row"
    else
      err "tab.sh cannot render the Claude spillover row: $tab"
    fi
  else
    warning=
    case "$scenario" in
      api-key) warning='ledger-append: claude run not on a subscription login' ;;
      unknown-worker) warning='ledger-append: worker stamp ignored: other' ;;
    esac
    if [ ! -e "$job/ledger.jsonl" ] && [ ! -e "$job/.ledgered" ] &&
      [ ! -s "$job/stdout" ] && [ "$(cat "$job/stderr")" = "$warning" ]; then
      ok "ledger-append.py rejects Claude $scenario with its expected diagnostics"
    else
      err "ledger-append.py Claude $scenario must write no row and match its warning contract"
    fi
  fi
done

stage_limit_job() { # job-dir fixture-name scenario
  local job=$1 base="scripts/fixtures/$2" fixtures=scripts/fixtures
  mkdir "$job" && fixture_nonempty "$base.log" && cp "$base.log" "$job/job.log" || return 1
  if [ "$3" != limit-no-result ]; then
    fixture_nonempty "$base.result" && cp "$base.result" "$job/result.md" &&
      fixture_nonempty "$base.expected" || return 1
  fi
  case "$3" in
    measured-limit|limit-no-result)
      if [ "$3" = measured-limit ]; then
        fixture_nonempty "$base.account" && cp "$base.account" "$job/account" || return 1
      fi
      fixture_nonempty "$base.classify" && cp "$base.classify" "$job/classify"
      ;;
    bad-account)
      fixture_nonempty "$fixtures/ledger-bad-account.account" &&
        cp "$fixtures/ledger-bad-account.account" "$job/account" &&
        printf 'fail\n' > "$job/classify"
      ;;
    bad-classify)
      fixture_nonempty "$fixtures/ledger-bad-classify.classify" &&
        cp "$fixtures/ledger-bad-classify.classify" "$job/classify"
      ;;
    unreadable-classify) mkdir "$job/classify" ;;
  esac
}

for scenario in measured-limit limit-no-result bad-account bad-classify unreadable-classify; do
  job="$LEDGER_FIX/$scenario"
  fixture=ledger-complete
  warning=
  case "$scenario" in
    measured-limit) fixture=ledger-limited ;;
    limit-no-result)
      fixture=ledger-limited
      warning='ledger-append: limited attempt not ledgered: no token summary'
      ;;
    bad-account) warning='ledger-append: account stamp ignored: expected one line without tabs' ;;
    bad-classify) warning='ledger-append: classify stamp ignored: first line has no recognized verdict' ;;
    unreadable-classify) warning='ledger-append: classify stamp ignored: ' ;;
  esac
  if ! stage_limit_job "$job" "$fixture" "$scenario"; then
    err "ledger-append.py $scenario fixture could not be staged"
    continue
  fi
  python3 scripts/ledger-append.py --job "$job" --skill fire --repo fixture \
    --ledger "$job/ledger.jsonl" >"$job/stdout" 2>"$job/stderr"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    err "ledger-append.py $scenario fixture failed to run (rc $rc)"
  elif [ "$scenario" = limit-no-result ]; then
    if [ ! -e "$job/ledger.jsonl" ] && [ ! -e "$job/.ledgered" ] &&
      [ ! -s "$job/stdout" ] && [ "$(cat "$job/stderr")" = "$warning" ]; then
      ok "ledger-append.py warns and writes no row for a limited job without result.md"
    else
      err "ledger-append.py $scenario must warn and write no row"
    fi
  elif cmp -s "$job/stdout" "$job/ledger.jsonl" &&
    sed -E 's/"ts":"[^"]+"/"ts":"<ts>"/' "$job/ledger.jsonl" |
      diff -q "scripts/fixtures/$fixture.expected" - >/dev/null &&
    stamp_warnings=$(sed -nE '/^ledger-append: (account stamp ignored:|classify stamp ignored:|limited attempt not ledgered:)/p' "$job/stderr") &&
    { if [ "$scenario" = unreadable-classify ]; then
        [[ "$stamp_warnings" == "$warning"?* && "$stamp_warnings" != *$'\n'* ]]
      else
        [ "$stamp_warnings" = "$warning" ]
      fi; }; then
    ok "ledger-append.py $scenario matches its golden and warning contract"
  else
    err "ledger-append.py $scenario differs from its golden or warning contract"
  fi
done

# Run real CLI jobs, including an isolated plugin copy with an unreadable pin.
for scenario in pin stamp unreadable; do
  if warning_check=$(python3 scripts/fixtures/ledger-warnings.py "$scenario" 2>&1) &&
    [ "$(printf '%s\n' "$warning_check" | tail -1)" = "ok ledger $scenario warning contract" ]; then
    ok "ledger-append.py $scenario warning contract"
  else
    err "ledger-append.py $scenario warning contract: $warning_check"
  fi
done
reviewer_pin=$(sed -n 's/^[[:blank:]]*-c model=\([a-z0-9.-]*\) .*/\1/p' skills/taste/SKILL.md)
if [[ ! "$reviewer_pin" =~ ^[a-z0-9]+([.-][a-z0-9]+)*$ ]]; then
  err "taste reviewer pin fixture could not be read unambiguously"
fi

# Every findings fixture has its own ledger directory; HOME is also isolated so a
# misplaced write is detected without ever reaching the user's real ~/.expo.
FINDINGS_FIX="$LEDGER_FIX/findings"
mkdir -p "$FINDINGS_FIX/home/.expo"
findings_run() { # scenario fixture-name
  local path
  for path in scripts/fixtures/ledger-complete.{log,result} "scripts/fixtures/$2.findings"; do
    fixture_nonempty "$path" || return 1
  done
  mkdir -p "$FINDINGS_FIX/$1/run/taste-fixture" || return 1
  seed_job "$FINDINGS_FIX/$1/run/taste-fixture" ledger-complete || return 1
  [[ "$reviewer_pin" =~ ^[a-z0-9]+([.-][a-z0-9]+)*$ ]] || return 1
  sed "s/^model: .*/model: $reviewer_pin/" "scripts/fixtures/ledger-complete.log" \
    > "$FINDINGS_FIX/$1/run/taste-fixture/job.log" || return 1
  printf '%s\n' '/fixture/.git' > "$FINDINGS_FIX/$1/run/taste-fixture/git-common-dir" || return 1
  cp "scripts/fixtures/$2.findings" "$FINDINGS_FIX/$1/run/taste-fixture/findings.md" || return 1
  printf '%s\n' '2026-01-02T00:00:00Z' > "$FINDINGS_FIX/$1/run/taste-fixture/started" || return 1
  HOME="$FINDINGS_FIX/home" EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/ledger-append.py \
    --run "$FINDINGS_FIX/$1/run" --session aaaa-bbbb --repo fixture \
    --ledger "$FINDINGS_FIX/$1/l.jsonl" >"$FINDINGS_FIX/$1/stdout" 2>"$FINDINGS_FIX/$1/stderr"
}
findings_run valid ledger-findings-valid
findings_valid_rc=$?
findings_expected_ready=1
fixture_nonempty scripts/fixtures/ledger-findings-valid.golden || findings_expected_ready=0
if [ "$findings_valid_rc" -eq 0 ] && [ "$findings_expected_ready" -eq 1 ] &&
  [ -s "$FINDINGS_FIX/valid/l.jsonl" ] && [ -s "$FINDINGS_FIX/valid/findings.jsonl" ] &&
  [ ! -s "$FINDINGS_FIX/valid/stderr" ] &&
  jq -se 'length == 1 and .[0].skill == "taste" and .[0].confirmed == 4 and .[0].repo == "fixture"' \
    "$FINDINGS_FIX/valid/l.jsonl" >/dev/null &&
  jq -se --slurpfile taste "$FINDINGS_FIX/valid/l.jsonl" \
    'length == 4 and all(.[]; .ts == $taste[0].ts and .repo == $taste[0].repo)' \
    "$FINDINGS_FIX/valid/findings.jsonl" >/dev/null &&
  sed -E 's/"ts":"[^"]+"/"ts":"<ts>"/' "$FINDINGS_FIX/valid/findings.jsonl" | \
    diff -q scripts/fixtures/ledger-findings-valid.golden - >/dev/null; then
  ok "ledger-append.py persists exactly four confirmed findings with mixed line lists and fenced section scope"
else
  err "ledger-append.py valid findings must produce four exact records and one taste row (rc $findings_valid_rc)"
fi
if [ "$findings_valid_rc" -eq 0 ] && [ -s "$FINDINGS_FIX/valid/findings.jsonl" ] &&
  [ ! -e "$FINDINGS_FIX/home/.expo/findings.jsonl" ]; then
  ok "ledger-append.py writes findings next to --ledger, never to HOME"
else
  err "ledger-append.py findings must be next to --ledger, with no HOME write"
fi

findings_run mismatch ledger-findings-mismatch
rc=$?
if [ "$rc" -eq 0 ] && [ -s "$FINDINGS_FIX/mismatch/l.jsonl" ] &&
  [ ! -s "$FINDINGS_FIX/mismatch/findings.jsonl" ] &&
  jq -se 'length == 1 and .[0].skill == "taste" and .[0].confirmed == 3' \
    "$FINDINGS_FIX/mismatch/l.jsonl" >/dev/null &&
  grep -Fxq 'ledger-append: findings not recorded: parsed 2 of 3' "$FINDINGS_FIX/mismatch/stderr"; then
  ok "ledger-append.py rejects a finding count mismatch while retaining the taste row"
else
  err "ledger-append.py mismatch must record zero findings, retain one taste row, and warn (rc $rc)"
fi
findings_run mismatch-fenced ledger-findings-mismatch-fenced
rc=$?
if [ "$rc" -eq 0 ] && [ -s "$FINDINGS_FIX/mismatch-fenced/l.jsonl" ] &&
  [ ! -s "$FINDINGS_FIX/mismatch-fenced/findings.jsonl" ] &&
  jq -se 'length == 1 and .[0].skill == "taste" and .[0].confirmed == 3' \
    "$FINDINGS_FIX/mismatch-fenced/l.jsonl" >/dev/null &&
  grep -Fxq 'ledger-append: findings not recorded: parsed 2 of 3' "$FINDINGS_FIX/mismatch-fenced/stderr"; then
  ok "ledger-append.py ignores a fenced valid header when rejecting a finding count mismatch"
else
  err "ledger-append.py fenced mismatch must parse 2 of 3, record zero findings, and retain one taste row (rc $rc)"
fi
findings_run unparsed ledger-findings-unparsed
rc=$?
if [ "$rc" -eq 0 ] && [ -s "$FINDINGS_FIX/unparsed/l.jsonl" ] &&
  [ ! -s "$FINDINGS_FIX/unparsed/findings.jsonl" ] &&
  jq -se 'length == 1 and .[0].skill == "taste" and .[0].confirmed == 3' \
    "$FINDINGS_FIX/unparsed/l.jsonl" >/dev/null &&
  grep -Fxq 'ledger-append: findings not recorded: parsed 0 of 3' "$FINDINGS_FIX/unparsed/stderr"; then
  ok "ledger-append.py warns when a positive outcome has zero parseable finding headers"
else
  err "ledger-append.py unparsed findings must retain one taste row and warn (rc $rc)"
fi
# Valid headers before excessive padding must not let a partial read pass the count
# gate. Both byte and line limits are checked with materialised fixture derivatives.
for limit in bytes lines; do
  bounds_ready=1
  findings_run "bounded-$limit" ledger-findings-valid || bounds_ready=0
  if [ "$bounds_ready" -eq 1 ] && [ -s "$FINDINGS_FIX/bounded-$limit/findings.jsonl" ] &&
    python3 - "$FINDINGS_FIX/bounded-$limit" "$limit" <<'PY'
from pathlib import Path
import sys
root = Path(sys.argv[1])
findings = root / "run/taste-fixture/findings.md"
with findings.open("a") as target:
    target.write("x" * (1024 * 1024) if sys.argv[2] == "bytes" else "padding\n" * 10001)
for path in [root / "l.jsonl", root / "findings.jsonl", root / "run/taste-fixture/.ledgered"]:
    path.unlink()
PY
  then
    HOME="$FINDINGS_FIX/home" EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/ledger-append.py \
      --run "$FINDINGS_FIX/bounded-$limit/run" --session aaaa-bbbb --repo fixture \
      --ledger "$FINDINGS_FIX/bounded-$limit/l.jsonl" \
      >"$FINDINGS_FIX/bounded-$limit/stdout" 2>"$FINDINGS_FIX/bounded-$limit/stderr"
    rc=$?
  else
    rc=1
  fi
  if [ "$rc" -eq 0 ] && [ -s "$FINDINGS_FIX/bounded-$limit/l.jsonl" ] &&
    [ ! -s "$FINDINGS_FIX/bounded-$limit/findings.jsonl" ] &&
    jq -se 'length == 1 and .[0].confirmed == 4' "$FINDINGS_FIX/bounded-$limit/l.jsonl" >/dev/null &&
    grep -Fxq 'ledger-append: findings not recorded: parsed 0 of 4' "$FINDINGS_FIX/bounded-$limit/stderr"; then
    ok "ledger-append.py rejects findings beyond its $limit read bound"
  else
    err "ledger-append.py $limit bound must reject findings and retain one taste row (rc $rc)"
  fi
done
findings_run clean ledger-findings-clean
rc=$?
if [ "$rc" -eq 0 ] && [ -s "$FINDINGS_FIX/clean/l.jsonl" ] &&
  [ ! -s "$FINDINGS_FIX/clean/findings.jsonl" ] && [ ! -s "$FINDINGS_FIX/clean/stderr" ] &&
  jq -se 'length == 1 and .[0].skill == "taste" and .[0].confirmed == 0' \
    "$FINDINGS_FIX/clean/l.jsonl" >/dev/null; then
  ok "ledger-append.py clean taste writes no findings and no warning"
else
  err "ledger-append.py clean taste must retain one row without findings or warning (rc $rc)"
fi

findings_dedupe_ready=0
if [ "$findings_valid_rc" -eq 0 ] && [ -s "$FINDINGS_FIX/valid/l.jsonl" ] &&
  [ -s "$FINDINGS_FIX/valid/findings.jsonl" ] &&
  cp "$FINDINGS_FIX/valid/l.jsonl" "$FINDINGS_FIX/before-ledger" &&
  cp "$FINDINGS_FIX/valid/findings.jsonl" "$FINDINGS_FIX/before-findings"; then
  findings_dedupe_ready=1
  out=$(HOME="$FINDINGS_FIX/home" EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/ledger-append.py \
    --run "$FINDINGS_FIX/valid/run" --session aaaa-bbbb --repo fixture \
    --ledger "$FINDINGS_FIX/valid/l.jsonl" 2>"$FINDINGS_FIX/repeated.stderr")
  rc=$?
else
  out='fixture unavailable'
  rc=1
fi
if [ "$findings_dedupe_ready" -eq 1 ] && [ "$rc" -eq 0 ] && [ -z "$out" ] &&
  diff -q "$FINDINGS_FIX/before-ledger" "$FINDINGS_FIX/valid/l.jsonl" >/dev/null &&
  diff -q "$FINDINGS_FIX/before-findings" "$FINDINGS_FIX/valid/findings.jsonl" >/dev/null &&
  grep -Fq 'skipped already ledgered job dir:' "$FINDINGS_FIX/repeated.stderr"; then
  ok "ledger-append.py repeated sweep appends neither taste row nor findings"
else
  err "ledger-append.py repeated sweep must leave both nonempty ledgers unchanged (rc $rc)"
fi

findings_tab_ready=1
fixture_nonempty scripts/fixtures/tab-findings.golden || findings_tab_ready=0
if [ "$findings_valid_rc" -eq 0 ] && [ "$findings_tab_ready" -eq 1 ] &&
  [ -s "$FINDINGS_FIX/valid/findings.jsonl" ]; then
  tab=$(HOME="$FINDINGS_FIX/home" bash scripts/tab.sh --findings "$FINDINGS_FIX/valid/findings.jsonl")
  rc=$?
else
  tab='fixture unavailable'
  rc=1
fi
if [ "$rc" -eq 0 ] && printf '%s\n' "$tab" | diff -q scripts/fixtures/tab-findings.golden - >/dev/null; then
  ok "tab.sh --findings reports per-repo classes by descending count with severity splits"
else
  err "tab.sh --findings must match its nonempty golden (rc $rc): $tab"
fi
findings_mixed_ready=1
for path in scripts/fixtures/tab-findings-mixed.{jsonl,golden}; do
  fixture_nonempty "$path" || findings_mixed_ready=0
done
if [ "$findings_mixed_ready" -eq 1 ]; then
  tab=$(HOME="$FINDINGS_FIX/home" bash scripts/tab.sh --findings scripts/fixtures/tab-findings-mixed.jsonl)
  rc=$?
else
  tab='fixture unavailable'
  rc=1
fi
if [ "$rc" -eq 0 ] && printf '%s\n' "$tab" | diff -q scripts/fixtures/tab-findings-mixed.golden - >/dev/null; then
  ok "tab.sh --findings separates repos, sorts tied classes, and counts unreadable lines"
else
  err "tab.sh --findings mixed rows must match their nonempty golden (rc $rc): $tab"
fi
findings_default_ready=0
if mkdir -p "$FINDINGS_FIX/tab-home/.expo" &&
  [ "$findings_valid_rc" -eq 0 ] && [ -s "$FINDINGS_FIX/valid/findings.jsonl" ] &&
  cp "$FINDINGS_FIX/valid/findings.jsonl" "$FINDINGS_FIX/tab-home/.expo/findings.jsonl"; then
  findings_default_ready=1
  tab=$(HOME="$FINDINGS_FIX/tab-home" bash scripts/tab.sh --findings)
  rc=$?
else
  tab='fixture unavailable'
  rc=1
fi
if [ "$findings_default_ready" -eq 1 ] && [ "$findings_tab_ready" -eq 1 ] && [ "$rc" -eq 0 ] &&
  printf '%s\n' "$tab" | diff -q scripts/fixtures/tab-findings.golden - >/dev/null; then
  ok "tab.sh --findings defaults to the isolated HOME findings ledger"
else
  err "tab.sh --findings default path must read the nonempty HOME fixture (rc $rc): $tab"
fi
for mode in missing empty; do
  zero_ready=1
  mkdir -p "$FINDINGS_FIX/zero-$mode/.expo" || zero_ready=0
  if [ "$mode" = empty ]; then
    : > "$FINDINGS_FIX/zero-$mode/.expo/findings.jsonl" || zero_ready=0
  fi
  tab=$(HOME="$FINDINGS_FIX/zero-$mode" bash scripts/tab.sh --findings)
  rc=$?
  if [ "$zero_ready" -eq 1 ] && [ "$rc" -eq 0 ] &&
    printf '%s\n' "$tab" | jq -se 'length == 1 and .[0] == {findings: 0, repos: []}' >/dev/null; then
    ok "tab.sh --findings returns zero for a $mode ledger"
  else
    err "tab.sh --findings $mode ledger must return one zero result (rc $rc): $tab"
  fi
done

# Fail only ingestion; the second jq must still run normally. The marker proves
# the injected failure ran, and the default branch must retain its prior status.
ingest_ready=1
real_jq=$(command -v jq) || ingest_ready=0
mkdir -p "$FINDINGS_FIX/failing-jq" || ingest_ready=0
cat > "$FINDINGS_FIX/failing-jq/jq" <<'SH' || ingest_ready=0
#!/usr/bin/env bash
if [ "${1:-}" = -R ]; then
  printf '%s\n' 'fixture: jq ingestion failed' >&2
  exit 42
fi
exec "$EXPO_TEST_JQ" "$@"
SH
chmod +x "$FINDINGS_FIX/failing-jq/jq" || ingest_ready=0
if [ "$ingest_ready" -eq 1 ] && [ -x "$real_jq" ] &&
  [ -f "$FINDINGS_FIX/zero-empty/.expo/findings.jsonl" ]; then
  empty_default=$(HOME="$FINDINGS_FIX/home" bash scripts/tab.sh "$FINDINGS_FIX/zero-empty/.expo/findings.jsonl")
  empty_default_rc=$?
  tab=$(HOME="$FINDINGS_FIX/home" EXPO_TEST_JQ="$real_jq" PATH="$FINDINGS_FIX/failing-jq:$PATH" \
    bash scripts/tab.sh --findings "$FINDINGS_FIX/zero-empty/.expo/findings.jsonl" \
    2>"$FINDINGS_FIX/ingest.stderr")
  rc=$?
  default_tab=$(HOME="$FINDINGS_FIX/home" EXPO_TEST_JQ="$real_jq" PATH="$FINDINGS_FIX/failing-jq:$PATH" \
    bash scripts/tab.sh "$FINDINGS_FIX/zero-empty/.expo/findings.jsonl" \
    2>"$FINDINGS_FIX/default-ingest.stderr")
  default_rc=$?
else
  empty_default=''
  empty_default_rc=1
  tab='fixture unavailable'
  rc=1
  default_tab=''
  default_rc=1
fi
if [ "$ingest_ready" -eq 1 ] && [ "$rc" -eq 42 ] &&
  grep -Fxq 'fixture: jq ingestion failed' "$FINDINGS_FIX/ingest.stderr" &&
  printf '%s\n' "$tab" | jq -se 'length == 1 and .[0] == {findings: 0, repos: []}' >/dev/null; then
  ok "tab.sh --findings propagates a failed first jq even for an empty ledger"
else
  err "tab.sh --findings must propagate the injected ingestion failure (rc $rc): $tab"
fi
if [ "$ingest_ready" -eq 1 ] && [ "$empty_default_rc" -eq 0 ] && [ "$default_rc" -eq 0 ] &&
  [ -n "$empty_default" ] && [ "$default_tab" = "$empty_default" ] &&
  grep -Fxq 'fixture: jq ingestion failed' "$FINDINGS_FIX/default-ingest.stderr"; then
  ok "tab.sh default mode keeps its output and exit status when the first jq fails"
else
  err "tab.sh default ingestion failure behavior changed (rc $default_rc): $default_tab"
fi

TASTE_VALID="$LEDGER_FIX/taste-valid-run/taste-fixture"
taste_valid_ready=1
for path in scripts/fixtures/ledger-taste-outcome.{log,result,findings,expected}; do
  fixture_nonempty "$path" || taste_valid_ready=0
done
mkdir -p "$TASTE_VALID"
if [ "$taste_valid_ready" -eq 1 ]; then
  seed_job "$TASTE_VALID" ledger-taste-outcome
  cp scripts/fixtures/ledger-taste-outcome.findings "$TASTE_VALID/findings.md"
  printf '%s\n' '2026-01-02T00:00:00Z' > "$TASTE_VALID/started"
  out=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/ledger-append.py \
    --run "$LEDGER_FIX/taste-valid-run" --session aaaa-bbbb --repo fixture \
    --ledger "$LEDGER_FIX/taste-valid.jsonl" 2>"$LEDGER_FIX/taste-valid.stderr")
  rc=$?
  normal=$(printf '%s\n' "$out" | sed -E 's/"ts":"[^"]+"/"ts":"<ts>"/')
else
  out='fixture unavailable'
  normal=$out
  rc=1
fi
if [ "$rc" -eq 0 ] && [ -s "$LEDGER_FIX/taste-valid.jsonl" ] &&
  [ "$(wc -l < "$LEDGER_FIX/taste-valid.jsonl")" -eq 1 ] &&
  printf '%s\n' "$normal" | diff -q scripts/fixtures/ledger-taste-outcome.expected - >/dev/null; then
  ok "ledger-append.py records a swept taste outcome in exact field order"
else
  err "ledger-append.py valid taste outcome differs from its golden (rc $rc): $out"
fi

mkdir "$LEDGER_FIX/taste-missing"
seed_job "$LEDGER_FIX/taste-missing" ledger-complete
out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/taste-missing" --skill taste \
  --repo fixture --ledger "$LEDGER_FIX/taste-missing.jsonl" \
  2>"$LEDGER_FIX/taste-missing.stderr")
rc=$?
if [ "$rc" -eq 0 ] &&
  jq -e '[has("verdict"), has("confirmed"), has("refuted"), has("diff_lines")] | any | not' \
    "$LEDGER_FIX/taste-missing.jsonl" >/dev/null &&
  grep -Fxq 'ledger-append: taste outcome not recorded: findings.md missing' \
    "$LEDGER_FIX/taste-missing.stderr"; then
  ok "ledger-append.py distinguishes a missing taste outcome from a clean taste"
else
  err "ledger-append.py missing taste findings behavior is wrong (rc $rc): $out"
fi

# eight-digits pins the bound exactly: a 17-digit fixture alone lets the bound widen.
for fixture in taste-trailing-junk taste-overlong taste-eight-digits; do
  findings="scripts/fixtures/$fixture.findings"
  fixture_nonempty "$findings" || continue
  mkdir "$LEDGER_FIX/$fixture"
  seed_job "$LEDGER_FIX/$fixture" ledger-complete
  cp "$findings" "$LEDGER_FIX/$fixture/findings.md"
  out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/$fixture" --skill taste \
    --repo fixture --ledger "$LEDGER_FIX/$fixture.jsonl" \
    2>"$LEDGER_FIX/$fixture.stderr")
  rc=$?
  if [ "$rc" -eq 0 ] &&
    jq -e '[has("verdict"), has("confirmed"), has("refuted"), has("diff_lines")] | any | not' \
      "$LEDGER_FIX/$fixture.jsonl" >/dev/null &&
    grep -Fxq 'ledger-append: taste outcome not recorded: first line does not match the taste outcome format' \
      "$LEDGER_FIX/$fixture.stderr"; then
    ok "ledger-append.py rejects the $fixture outcome"
  else
    err "ledger-append.py must omit the $fixture outcome fields (rc $rc): $out"
  fi
done

# Pass markers are outcome fields: absent is first, and only the two bounded
# suffix values are valid. findings_run fails if any input or job cannot be built.
for scenario in pass-default pass-first pass-confirm; do
  findings_run "$scenario" "taste-$scenario"
  rc=$?
  expected_pass=first
  [ "$scenario" != pass-confirm ] || expected_pass=confirm
  if [ "$rc" -eq 0 ] &&
    jq -se --arg pass "$expected_pass" 'length == 1 and
      (.[0] | .skill == "taste" and .pass == $pass and
       .verdict == "ship" and .confirmed == 0 and .refuted == 1 and .diff_lines == 12)' \
      "$FINDINGS_FIX/$scenario/l.jsonl" >/dev/null &&
    ! grep -q 'taste outcome not recorded' "$FINDINGS_FIX/$scenario/stderr"; then
    ok "ledger-append.py records $scenario as pass=$expected_pass"
  else
    err "ledger-append.py must record $scenario as pass=$expected_pass (rc $rc; fixture build or parse failed)"
  fi
done
findings_run pass-bogus taste-pass-bogus
rc=$?
if [ "$rc" -eq 0 ] &&
  jq -se 'length == 1 and (.[0] | .skill == "taste" and
    ([has("verdict"), has("confirmed"), has("refuted"), has("diff_lines"), has("pass")] | any | not))' \
    "$FINDINGS_FIX/pass-bogus/l.jsonl" >/dev/null &&
  grep -Fxq 'ledger-append: taste outcome not recorded: first line does not match the taste outcome format' \
    "$FINDINGS_FIX/pass-bogus/stderr"; then
  ok "ledger-append.py rejects pass=bogus through the malformed-outcome path"
else
  err "ledger-append.py must omit pass=bogus outcome fields with the malformed-outcome stderr (rc $rc; fixture build or parse failed)"
fi

fixture_nonempty scripts/fixtures/taste-fire.findings
fire_fixture_ready=$?
mkdir "$LEDGER_FIX/fire-with-findings"
if [ "$fire_fixture_ready" -eq 0 ]; then
  seed_job "$LEDGER_FIX/fire-with-findings" ledger-complete
  cp scripts/fixtures/taste-fire.findings "$LEDGER_FIX/fire-with-findings/findings.md"
  out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/fire-with-findings" --skill fire \
    --repo fixture --ledger "$LEDGER_FIX/fire-with-findings.jsonl" \
    2>"$LEDGER_FIX/fire-with-findings.stderr")
  rc=$?
else
  out='fixture unavailable'
  rc=1
fi
if [ "$rc" -eq 0 ] &&
  jq -e '[has("verdict"), has("confirmed"), has("refuted"), has("diff_lines"), has("pass")] | any | not' \
    "$LEDGER_FIX/fire-with-findings.jsonl" >/dev/null &&
  ! grep -q 'taste outcome' "$LEDGER_FIX/fire-with-findings.stderr"; then
  ok "ledger-append.py ignores findings.md outside taste jobs"
else
  err "ledger-append.py added taste fields to a fire row (rc $rc): $out"
fi

for fixture in tier-valid tier-override tier-policy-mismatch; do
  tier_ready=1
  for path in "scripts/fixtures/$fixture.log" "scripts/fixtures/$fixture.result" \
    "scripts/fixtures/$fixture.tier" "scripts/fixtures/$fixture.expected"; do
    fixture_nonempty "$path" || tier_ready=0
  done
  mkdir "$LEDGER_FIX/$fixture"
  if [ "$tier_ready" -eq 1 ]; then
    seed_job "$LEDGER_FIX/$fixture" "$fixture"
    printf '%s\n' '/fixture/.git' > "$LEDGER_FIX/$fixture/git-common-dir"
    cp "scripts/fixtures/$fixture.tier" "$LEDGER_FIX/$fixture/tier"
    printf '%s\n' '2026-01-02T00:00:00Z' > "$LEDGER_FIX/$fixture/started"
    out=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/ledger-append.py \
      --job "$LEDGER_FIX/$fixture" --skill fire --session aaaa-bbbb --repo fixture \
      --ledger "$LEDGER_FIX/$fixture.jsonl" 2>"$LEDGER_FIX/$fixture.stderr")
    rc=$?
    normal=$(printf '%s\n' "$out" | sed -E 's/"ts":"[^"]+"/"ts":"<ts>"/')
  else
    out='fixture unavailable'
    normal=$out
    rc=1
  fi
  if [ "$rc" -eq 0 ] && [ -s "$LEDGER_FIX/$fixture.jsonl" ] &&
    [ "$(wc -l < "$LEDGER_FIX/$fixture.jsonl")" -eq 1 ] &&
    [ ! -s "$LEDGER_FIX/$fixture.stderr" ] &&
    printf '%s\n' "$normal" | diff -q "scripts/fixtures/$fixture.expected" - >/dev/null; then
    ok "ledger-append.py records $fixture in exact field order"
  else
    err "ledger-append.py $fixture differs from its golden (rc $rc): $out"
  fi
done

tier_missing_ready=1
for path in scripts/fixtures/tier-missing.{log,result,expected,stderr}; do
  fixture_nonempty "$path" || tier_missing_ready=0
done
mkdir "$LEDGER_FIX/tier-missing"
if [ "$tier_missing_ready" -eq 1 ]; then
  seed_job "$LEDGER_FIX/tier-missing" tier-missing
  printf '%s\n' '/fixture/.git' > "$LEDGER_FIX/tier-missing/git-common-dir"
  out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/tier-missing" --skill fire \
    --repo fixture --ledger "$LEDGER_FIX/tier-missing.jsonl" \
    2>"$LEDGER_FIX/tier-missing.stderr")
  rc=$?
  normal=$(printf '%s\n' "$out" | sed -E 's/"ts":"[^"]+"/"ts":"<ts>"/')
else
  out='fixture unavailable'
  normal=$out
  rc=1
fi
if [ "$rc" -eq 0 ] && [ -s "$LEDGER_FIX/tier-missing.jsonl" ] &&
  [ "$(wc -l < "$LEDGER_FIX/tier-missing.jsonl")" -eq 1 ] &&
  printf '%s\n' "$normal" | diff -q scripts/fixtures/tier-missing.expected - >/dev/null &&
  diff -q scripts/fixtures/tier-missing.stderr "$LEDGER_FIX/tier-missing.stderr" >/dev/null; then
  ok "ledger-append.py appends a fire row and reports its missing tier"
else
  err "ledger-append.py missing tier behavior is wrong (rc $rc): $out"
fi

for fixture in tier-trailing-junk tier-overlong tier-unknown-shape; do
  tier_file="scripts/fixtures/$fixture.tier"
  if ! fixture_nonempty "$tier_file"; then
    err "ledger-append.py must omit the $fixture fields (fixture unavailable)"
    continue
  fi
  mkdir "$LEDGER_FIX/$fixture"
  seed_job "$LEDGER_FIX/$fixture" ledger-complete
  cp "$tier_file" "$LEDGER_FIX/$fixture/tier"
  out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/$fixture" --skill fire \
    --repo fixture --ledger "$LEDGER_FIX/$fixture.jsonl" \
    2>"$LEDGER_FIX/$fixture.stderr")
  rc=$?
  if [ "$rc" -eq 0 ] && [ -s "$LEDGER_FIX/$fixture.jsonl" ] &&
    [ "$(wc -l < "$LEDGER_FIX/$fixture.jsonl")" -eq 1 ] &&
    jq -e '[has("tier"), has("shape"), has("override")] | any | not' \
      "$LEDGER_FIX/$fixture.jsonl" >/dev/null &&
    grep -Fxq 'ledger-append: tier not recorded: first line does not match the tier format' \
      "$LEDGER_FIX/$fixture.stderr"; then
    ok "ledger-append.py rejects the $fixture record"
  else
    err "ledger-append.py must omit the $fixture fields (rc $rc): $out"
  fi
done

fixture_nonempty scripts/fixtures/tier-taste.tier
tier_taste_ready=$?
mkdir "$LEDGER_FIX/tier-taste"
if [ "$tier_taste_ready" -eq 0 ]; then
  seed_job "$LEDGER_FIX/tier-taste" ledger-complete
  cp scripts/fixtures/tier-taste.tier "$LEDGER_FIX/tier-taste/tier"
  out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/tier-taste" --skill taste \
    --repo fixture --ledger "$LEDGER_FIX/tier-taste.jsonl" \
    2>"$LEDGER_FIX/tier-taste.stderr")
  rc=$?
else
  out='fixture unavailable'
  rc=1
fi
if [ "$rc" -eq 0 ] && [ -s "$LEDGER_FIX/tier-taste.jsonl" ] &&
  [ "$(wc -l < "$LEDGER_FIX/tier-taste.jsonl")" -eq 1 ] &&
  jq -e '[has("tier"), has("shape"), has("override")] | any | not' \
    "$LEDGER_FIX/tier-taste.jsonl" >/dev/null &&
  ! grep -q 'tier not recorded' "$LEDGER_FIX/tier-taste.stderr"; then
  ok "ledger-append.py ignores a tier file outside fire jobs"
else
  err "ledger-append.py added tier fields to a taste row (rc $rc): $out"
fi

# A worktree's directory is named for the session that made it; the ledger must name
# the repo instead, or every session scatters one repo's rows under a new name. The
# worktree is built for real - a fixture that only faked one would prove nothing.
WT_BASE=$(mktemp -d)
wt_ready=0
if git -C "$WT_BASE" init -q mainrepo 2>/dev/null &&
  git -C "$WT_BASE/mainrepo" -c user.name=fixture -c user.email=fixture@local \
    commit -q --allow-empty -m base 2>/dev/null &&
  git -C "$WT_BASE/mainrepo" worktree add -q "$WT_BASE/session-wt-x7Qa" 2>/dev/null; then
  wt_ready=1
fi
mkdir "$LEDGER_FIX/worktree-repo"
if [ "$wt_ready" -eq 1 ] && fixture_nonempty scripts/fixtures/ledger-complete.log; then
  sed "s#^workdir: .*#workdir: $WT_BASE/session-wt-x7Qa#" scripts/fixtures/ledger-complete.log \
    > "$LEDGER_FIX/worktree-repo/job.log"
  cp scripts/fixtures/ledger-complete.result "$LEDGER_FIX/worktree-repo/result.md"
  out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/worktree-repo" --skill fire \
    --ledger "$LEDGER_FIX/worktree-repo.jsonl" 2>/dev/null)
  rc=$?
else
  out='worktree fixture unavailable'
  rc=1
fi
if [ "$rc" -eq 0 ] && jq -e '.repo == "mainrepo"' "$LEDGER_FIX/worktree-repo.jsonl" >/dev/null 2>&1; then
  ok "ledger-append.py names a worktree run after its repo, not the worktree directory"
else
  err "ledger-append.py worktree repo name is wrong (rc $rc): $out"
fi
# The sweep can run after the worktree is removed. Stamp while it exists, then
# compare the stamped job with an otherwise identical unstamped control.
removed_wt_ready=0
if [ "$wt_ready" -eq 1 ] &&
  fixture_nonempty scripts/fixtures/ledger-complete.log &&
  fixture_nonempty scripts/fixtures/ledger-complete.result &&
  mkdir -p "$LEDGER_FIX/removed-wt-stamped/fire-job" "$LEDGER_FIX/removed-wt-control/fire-job" &&
  sed "s#^workdir: .*#workdir: $WT_BASE/session-wt-x7Qa#" scripts/fixtures/ledger-complete.log \
    > "$LEDGER_FIX/removed-wt-stamped/fire-job/job.log" &&
  cp scripts/fixtures/ledger-complete.result "$LEDGER_FIX/removed-wt-stamped/fire-job/result.md" &&
  cp "$LEDGER_FIX/removed-wt-stamped/fire-job/"{job.log,result.md} "$LEDGER_FIX/removed-wt-control/fire-job/" &&
  (cd "$WT_BASE/session-wt-x7Qa" &&
    git rev-parse --path-format=absolute --git-common-dir \
      > "$LEDGER_FIX/removed-wt-stamped/fire-job/git-common-dir") &&
  git -C "$WT_BASE/mainrepo" worktree remove "$WT_BASE/session-wt-x7Qa" 2>/dev/null &&
  [ ! -e "$WT_BASE/session-wt-x7Qa" ]; then
  removed_wt_ready=1
fi
if [ "$removed_wt_ready" -ne 1 ]; then
  err "ledger-append.py removed-worktree repo fixture could not be built - the repo stamp went unchecked"
else
  stamped_out=$(python3 scripts/ledger-append.py --run "$LEDGER_FIX/removed-wt-stamped" \
    --ledger "$LEDGER_FIX/removed-wt-stamped.jsonl" 2>/dev/null)
  stamped_rc=$?
  control_out=$(python3 scripts/ledger-append.py --run "$LEDGER_FIX/removed-wt-control" \
    --ledger "$LEDGER_FIX/removed-wt-control.jsonl" 2>/dev/null)
  control_rc=$?
  if [ "$stamped_rc" -eq 0 ] && [ "$control_rc" -eq 0 ] &&
    jq -se 'length == 1 and .[0].repo == "mainrepo"' \
      "$LEDGER_FIX/removed-wt-stamped.jsonl" >/dev/null 2>&1 &&
    jq -se 'length == 1 and .[0].repo == "session-wt-x7Qa"' \
      "$LEDGER_FIX/removed-wt-control.jsonl" >/dev/null 2>&1; then
    ok "ledger-append.py repo stamp survives worktree removal; without it the sweep keeps the worktree basename"
  else
    err "ledger-append.py removed-worktree repo stamp or control is wrong (stamped rc $stamped_rc, control rc $control_rc): $stamped_out / $control_out"
  fi
fi
rm -rf "$WT_BASE"

tab_fixture_ready=1
for path in scripts/fixtures/tab-taste-outcomes.{jsonl,golden}; do
  fixture_nonempty "$path" || tab_fixture_ready=0
done
if [ "$tab_fixture_ready" -eq 1 ]; then
  tab=$(bash scripts/tab.sh scripts/fixtures/tab-taste-outcomes.jsonl)
  rc=$?
else
  tab='fixture unavailable'
  rc=1
fi
if [ "$rc" -eq 0 ] &&
  printf '%s\n' "$tab" | diff -q scripts/fixtures/tab-taste-outcomes.golden - >/dev/null; then
  ok "tab.sh reports measured taste outcomes without folding in old or bad rows"
else
  err "tab.sh taste outcome block differs from its golden (rc $rc): $tab"
fi

tab_old_fixture_ready=1
for path in scripts/fixtures/tab-no-taste-outcomes.{jsonl,golden}; do
  fixture_nonempty "$path" || tab_old_fixture_ready=0
done
if [ "$tab_old_fixture_ready" -eq 1 ]; then
  tab=$(bash scripts/tab.sh scripts/fixtures/tab-no-taste-outcomes.jsonl)
  rc=$?
else
  tab='fixture unavailable'
  rc=1
fi
if [ "$rc" -eq 0 ] &&
  printf '%s\n' "$tab" | diff -q scripts/fixtures/tab-no-taste-outcomes.golden - >/dev/null &&
  ! printf '%s' "$tab" | jq -e 'has("taste")' >/dev/null; then
  ok "tab.sh leaves pre-outcome ledgers byte-for-byte unchanged"
else
  err "tab.sh added taste data to a pre-outcome ledger (rc $rc): $tab"
fi

if fixture_nonempty scripts/fixtures/tab-limits.jsonl &&
  fixture_nonempty scripts/fixtures/tab-limits.golden &&
  bash scripts/tab.sh scripts/fixtures/tab-limits.jsonl > "$LEDGER_FIX/tab-limits.out" &&
  diff -q scripts/fixtures/tab-limits.golden "$LEDGER_FIX/tab-limits.out" >/dev/null; then
  ok "tab.sh totals limited attempts across old and new ledger rows"
else
  err "tab.sh mixed limit ledger differs from its golden or could not be checked"
fi

confirmation_ready=1
fixture_nonempty scripts/fixtures/tab-confirmation.jsonl || confirmation_ready=0
if [ "$confirmation_ready" -eq 1 ] &&
  cp scripts/fixtures/tab-confirmation.jsonl "$LEDGER_FIX/tab-confirmation.jsonl"; then
  tab=$(bash scripts/tab.sh "$LEDGER_FIX/tab-confirmation.jsonl")
  rc=$?
else
  tab='fixture unavailable'
  rc=1
fi
if [ "$rc" -eq 0 ] &&
  printf '%s\n' "$tab" | jq -se 'length == 1 and (.[0] |
    .jobs == 6 and .confirmation == {n: 4, fix_first: 1} and
    .taste == {measured: 6, without_outcome: 0, hit_rate: 0.5,
      smallest_hit_diff_lines: 45, by_diff_size: [
        {bucket: "<=50", n: 1, hit_rate: 1},
        {bucket: "51-200", n: 0, hit_rate: 0},
        {bucket: "201-500", n: 1, hit_rate: 0},
        {bucket: ">500", n: 0, hit_rate: 0}
      ]})' >/dev/null; then
  ok "tab.sh counts confirmations separately from first-pass review value"
else
  err "tab.sh confirmation count or first-pass hit metrics are wrong (rc $rc): $tab"
fi

for fixture in ledger-no-summary ledger-no-banner; do
  mkdir "$LEDGER_FIX/$fixture"
  seed_job "$LEDGER_FIX/$fixture" "$fixture"
  out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/$fixture" --skill fire --repo fixture --ledger "$LEDGER_FIX/$fixture.jsonl")
  rc=$?
  if [ "$rc" -eq 0 ] && [ -z "$out" ] && [ ! -e "$LEDGER_FIX/$fixture.jsonl" ] &&
    [ ! -e "$LEDGER_FIX/$fixture/.ledgered" ]; then
    ok "ledger-append.py drops $fixture fixture without output"
  else
    err "ledger-append.py must drop $fixture fixture without output (rc $rc): $out"
  fi
done
for fixture in ledger-echoed-ticket-spoof ledger-malformed-grouping; do
  mkdir "$LEDGER_FIX/$fixture"
  seed_job "$LEDGER_FIX/$fixture" "$fixture"
  out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/$fixture" --skill fire --repo fixture --ledger "$LEDGER_FIX/$fixture.jsonl")
  rc=$?
  if [ "$rc" -eq 0 ] && [ -z "$out" ] && [ ! -e "$LEDGER_FIX/$fixture.jsonl" ] &&
    [ ! -e "$LEDGER_FIX/$fixture/.ledgered" ]; then
    ok "ledger-append.py rejects $fixture fixture without output"
  else
    err "ledger-append.py must reject $fixture fixture without output (rc $rc): $out"
  fi
done
fixture=ledger-no-result-eof-spoof
mkdir "$LEDGER_FIX/$fixture"
seed_job "$LEDGER_FIX/$fixture" "$fixture"
out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/$fixture" --skill fire --repo fixture --ledger "$LEDGER_FIX/$fixture.jsonl")
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ] && [ ! -e "$LEDGER_FIX/$fixture.jsonl" ] &&
  [ ! -e "$LEDGER_FIX/$fixture/.ledgered" ]; then
  ok "ledger-append.py drops a valid-banner EOF summary with no result.md"
else
  err "ledger-append.py must drop a valid-banner EOF summary with no result.md (rc $rc): $out"
fi
mkdir "$LEDGER_FIX/ledger-write-fails"
seed_job "$LEDGER_FIX/ledger-write-fails" ledger-complete
out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/ledger-write-fails" --skill fire \
  --repo fixture --ledger "$LEDGER_FIX" 2>&1)
rc=$?
if [ "$rc" -ne 0 ] && [ ! -e "$LEDGER_FIX/ledger-write-fails/.ledgered" ]; then
  ok "ledger-append.py does not mark a failed ledger write"
else
  err "ledger-append.py must not mark a failed ledger write (rc $rc): $out"
fi
mkdir "$LEDGER_FIX/ledger-final-message-spoof"
seed_job "$LEDGER_FIX/ledger-final-message-spoof" ledger-final-message-spoof
out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/ledger-final-message-spoof" --skill fire --repo fixture --ledger "$LEDGER_FIX/ledger-final-message-spoof.jsonl")
rc=$?
normal=$(printf '%s\n' "$out" | sed -E 's/"ts":"[^"]+"/"ts":"<ts>"/')
if [ "$rc" -eq 0 ] && [ "$(wc -l < "$LEDGER_FIX/ledger-final-message-spoof.jsonl")" -eq 1 ] &&
  printf '%s\n' "$normal" | diff -q scripts/fixtures/ledger-final-message-spoof.expected - >/dev/null; then
  ok "ledger-append.py records the real summary before a final-message spoof"
else
  err "ledger-append.py must record the real summary before a final-message spoof (rc $rc): $out"
fi
mkdir "$LEDGER_FIX/simmer"
seed_job "$LEDGER_FIX/simmer" ledger-complete
out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/simmer" --skill simmer --lap 3 \
  --branch feat/loop --repo fixture --ledger "$LEDGER_FIX/simmer.jsonl" 2>/dev/null)
rc=$?
# A lap row the receipt cannot attribute is a lap lost to the tab: receipts filter
# simmer rows by "branch", so both fields have to survive the write, in this order.
if [ "$rc" -eq 0 ] && printf '%s' "$out" | jq -e '.skill == "simmer" and .lap == 3 and .branch == "feat/loop"' >/dev/null &&
  printf '%s' "$out" | grep -Fq '"tokens":156605,"lap":3,"branch":"feat/loop"'; then
  ok "ledger-append.py writes a simmer lap with its lap and branch"
else
  err "ledger-append.py simmer lap row is wrong (rc $rc): $out"
fi

# An omitted claude_tokens is honest; an omitted one with no reason on stderr is how
# 42% of a real ledger lost the field with nobody able to say which step failed.
mkdir "$LEDGER_FIX/why"
seed_job "$LEDGER_FIX/why" ledger-complete
stderr=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/why" --skill fire \
  --repo fixture --ledger "$LEDGER_FIX/why.jsonl" 2>&1 >/dev/null)
rc=$?
if [ "$rc" -eq 0 ] && [ "$(jq -r 'has("claude_tokens")' < "$LEDGER_FIX/why.jsonl")" = false ] &&
  printf '%s' "$stderr" | grep -q 'orchestration tokens not measured'; then
  ok "ledger-append.py names the reason when orchestration goes unmeasured"
else
  err "ledger-append.py must say why claude_tokens was omitted (rc $rc): $stderr"
fi

SWEEP_RUN="$LEDGER_FIX/sweep-run"
SWEEP_LEDGER="$LEDGER_FIX/sweep.jsonl"
mkdir -p "$SWEEP_RUN"/{fire-AbC123,taste-Xy9876,refire-Q4w5e6,simmer-L0oP9q}
for job in "$SWEEP_RUN"/*; do
  seed_job "$job" ledger-complete
done
out=$(python3 scripts/ledger-append.py --run "$SWEEP_RUN" --repo fixture \
  --ledger "$SWEEP_LEDGER" 2>"$LEDGER_FIX/sweep.stderr")
rc=$?
skills=$(jq -r '.skill' "$SWEEP_LEDGER" 2>/dev/null | sort | tr '\n' ' ')
if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | grep -c '^{' || true)" -eq 3 ] &&
  [ "$(wc -l < "$SWEEP_LEDGER")" -eq 3 ] &&
  [ "$skills" = 'fire refire taste ' ] &&
  [ "$(find "$SWEEP_RUN" -name .ledgered | wc -l | tr -d ' ')" -eq 3 ] &&
  grep -Fq 'laps are ledgered per lap with --lap and --branch' "$LEDGER_FIX/sweep.stderr" &&
  grep -Fq 'sweep skipped 1 job dir(s)' "$LEDGER_FIX/sweep.stderr"; then
  ok "ledger-append.py sweeps stages but names and skips unattributable simmer laps"
else
  err "ledger-append.py recognised-stage sweep is wrong (rc $rc, skills '$skills'): $out"
fi
out=$(python3 scripts/ledger-append.py --run "$SWEEP_RUN" --repo fixture \
  --ledger "$SWEEP_LEDGER" 2>"$LEDGER_FIX/sweep-again.stderr")
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ] && [ "$(wc -l < "$SWEEP_LEDGER")" -eq 3 ] &&
  [ "$(grep -c 'skipped already ledgered job dir' "$LEDGER_FIX/sweep-again.stderr")" -eq 3 ] &&
  grep -Fq 'sweep skipped 4 job dir(s)' "$LEDGER_FIX/sweep-again.stderr"; then
  ok "ledger-append.py sweep is idempotent and names marker skips"
else
  err "ledger-append.py second sweep must be a legible no-op (rc $rc): $out"
fi

SCRATCHPAD_BARE="$LEDGER_FIX/scratchpad-bare"
mkdir -p "$SCRATCHPAD_BARE"/{fire-cenik-AbC123,taste-draft-OFfRm1}
for job in "$SCRATCHPAD_BARE"/*; do
  seed_job "$job" ledger-complete
done
out=$(python3 scripts/ledger-append.py --run "$SCRATCHPAD_BARE" --repo fixture \
  --ledger "$LEDGER_FIX/scratchpad-bare.jsonl" 2>"$LEDGER_FIX/scratchpad-bare.stderr")
rc=$?
if [ "$rc" -eq 0 ] && [ "$(wc -l < "$LEDGER_FIX/scratchpad-bare.jsonl")" -eq 2 ] &&
  [ "$(jq -r .skill "$LEDGER_FIX/scratchpad-bare.jsonl" | sort | tr '\n' ' ')" = 'fire taste ' ]; then
  ok "ledger-append.py sweeps bare stage-prefixed scratchpad jobs"
else
  err "ledger-append.py bare scratchpad sweep is wrong (rc $rc): $out"
fi

SCRATCHPAD_SERVE="$LEDGER_FIX/scratchpad-serve"
mkdir -p "$SCRATCHPAD_SERVE/serve-XyZ987"/{fire-picker-OV0Asj,refire-varianty-RykTK2}
for job in "$SCRATCHPAD_SERVE/serve-XyZ987"/*; do
  seed_job "$job" ledger-complete
done
out=$(python3 scripts/ledger-append.py --run "$SCRATCHPAD_SERVE" --repo fixture \
  --ledger "$LEDGER_FIX/scratchpad-serve.jsonl" 2>"$LEDGER_FIX/scratchpad-serve.stderr")
rc=$?
if [ "$rc" -eq 0 ] && [ "$(wc -l < "$LEDGER_FIX/scratchpad-serve.jsonl")" -eq 2 ] &&
  [ "$(jq -r .skill "$LEDGER_FIX/scratchpad-serve.jsonl" | sort | tr '\n' ' ')" = 'fire refire ' ]; then
  ok "ledger-append.py descends one level into a serve run in a scratchpad"
else
  err "ledger-append.py serve scratchpad descent is wrong (rc $rc): $out"
fi

SCRATCHPAD_MIXED="$LEDGER_FIX/scratchpad-mixed"
mkdir -p "$SCRATCHPAD_MIXED/fire-pasma-hUDSeU" \
  "$SCRATCHPAD_MIXED/serve-QwErTy"/{taste-machop-f7jq4G,refire-no-start-azerty} \
  "$SCRATCHPAD_MIXED/whatever-Q9"
seed_job "$SCRATCHPAD_MIXED/fire-pasma-hUDSeU" ledger-complete
seed_job "$SCRATCHPAD_MIXED/serve-QwErTy/taste-machop-f7jq4G" ledger-complete
seed_job "$SCRATCHPAD_MIXED/serve-QwErTy/refire-no-start-azerty" ledger-complete
printf '%s\n' '2026-01-02T00:00:00Z' > "$SCRATCHPAD_MIXED/fire-pasma-hUDSeU/started"
printf '%s\n' '2026-01-02T00:00:00.500Z' > "$SCRATCHPAD_MIXED/serve-QwErTy/taste-machop-f7jq4G/started"
out=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/ledger-append.py --run "$SCRATCHPAD_MIXED" \
  --session aaaa-bbbb \
  --ledger "$LEDGER_FIX/scratchpad-mixed.jsonl" 2>"$LEDGER_FIX/scratchpad-mixed.stderr")
rc=$?
mixed_unbounded=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/orch-tokens.py aaaa-bbbb 2026-01-02T00:00:00Z)
mixed_total=$(jq -s 'map(select(.claude_tokens != null) | .claude_tokens) | add' "$LEDGER_FIX/scratchpad-mixed.jsonl" 2>/dev/null)
if [ "$rc" -eq 0 ] && [ "$(wc -l < "$LEDGER_FIX/scratchpad-mixed.jsonl")" -eq 3 ] &&
  [ "$(jq -r .skill "$LEDGER_FIX/scratchpad-mixed.jsonl" | sort | tr '\n' ' ')" = 'fire refire taste ' ] &&
  jq -e 'select(.skill == "fire") | .claude_tokens == 4' "$LEDGER_FIX/scratchpad-mixed.jsonl" >/dev/null &&
  jq -e 'select(.skill == "taste") | .claude_tokens == 151' "$LEDGER_FIX/scratchpad-mixed.jsonl" >/dev/null &&
  jq -e 'select(.skill == "refire") | has("claude_tokens") | not' "$LEDGER_FIX/scratchpad-mixed.jsonl" >/dev/null &&
  [ "$mixed_total" = "$mixed_unbounded" ] &&
  grep -Fq 'no started stamp in the job dir - orchestration tokens not measured' "$LEDGER_FIX/scratchpad-mixed.stderr" &&
  grep -Fq "$SCRATCHPAD_MIXED/whatever-Q9" "$LEDGER_FIX/scratchpad-mixed.stderr"; then
  ok "ledger-append.py partitions mixed scratchpad orchestration windows and names unknown prefixes"
else
  err "ledger-append.py mixed scratchpad windows must partition the unbounded total (rc $rc): $out"
fi
out=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/ledger-append.py --run "$SCRATCHPAD_MIXED" \
  --session aaaa-bbbb \
  --ledger "$LEDGER_FIX/scratchpad-mixed.jsonl" 2>"$LEDGER_FIX/scratchpad-mixed-again.stderr")
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ] &&
  [ "$(wc -l < "$LEDGER_FIX/scratchpad-mixed.jsonl")" -eq 3 ] &&
  [ "$(grep -c 'skipped already ledgered job dir' "$LEDGER_FIX/scratchpad-mixed-again.stderr")" -eq 3 ]; then
  ok "ledger-append.py scratchpad sweep is idempotent"
else
  err "ledger-append.py second scratchpad sweep must append nothing (rc $rc): $out"
fi

REPO_SCRATCHPAD="$LEDGER_FIX/repo-scratchpad"
mkdir -p "$REPO_SCRATCHPAD"/{fire-first,taste-second}
seed_job "$REPO_SCRATCHPAD/fire-first" ledger-complete
seed_job "$REPO_SCRATCHPAD/taste-second" ledger-complete
sed -i.bak 's|/Users/matty/Developer/expo|/Users/matty/Developer/first-repo|' \
  "$REPO_SCRATCHPAD/fire-first/job.log"
sed -i.bak 's|/Users/matty/Developer/expo|/Users/matty/Developer/second-repo|' \
  "$REPO_SCRATCHPAD/taste-second/job.log"
rm -f "$REPO_SCRATCHPAD"/{fire-first,taste-second}/job.log.bak
out=$(python3 scripts/ledger-append.py --run "$REPO_SCRATCHPAD" \
  --ledger "$LEDGER_FIX/repo-scratchpad.jsonl" 2>"$LEDGER_FIX/repo-scratchpad.stderr")
rc=$?
if [ "$rc" -eq 0 ] &&
  [ "$(jq -r 'select(.skill == "fire") | .repo' "$LEDGER_FIX/repo-scratchpad.jsonl")" = first-repo ] &&
  [ "$(jq -r 'select(.skill == "taste") | .repo' "$LEDGER_FIX/repo-scratchpad.jsonl")" = second-repo ]; then
  ok "ledger-append.py resolves each swept job's repo from its own banner"
else
  err "ledger-append.py must resolve each swept job's repo from its own banner (rc $rc): $out"
fi

NO_REPO_JOB="$LEDGER_FIX/no-repo"
mkdir "$NO_REPO_JOB"
seed_job "$NO_REPO_JOB" ledger-complete
sed -i.bak '/^workdir:/d' "$NO_REPO_JOB/job.log"
rm -f "$NO_REPO_JOB/job.log.bak"
out=$(python3 scripts/ledger-append.py --job "$NO_REPO_JOB" --skill fire \
  --ledger "$LEDGER_FIX/no-repo.jsonl" 2>"$LEDGER_FIX/no-repo.stderr")
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ] && [ ! -e "$LEDGER_FIX/no-repo.jsonl" ] &&
  [ ! -e "$NO_REPO_JOB/.ledgered" ] &&
  grep -Fq 'cannot resolve repo name' "$LEDGER_FIX/no-repo.stderr"; then
  ok "ledger-append.py skips a job with no repo instead of marking it ledgered"
else
  err "ledger-append.py must skip an unresolvable repo without a marker (rc $rc): $out"
fi

MARKED_RUN="$LEDGER_FIX/marked-run"
mkdir -p "$MARKED_RUN"/{fire-Marked,taste-Fresh}
for job in "$MARKED_RUN"/*; do
  seed_job "$job" ledger-complete
done
: > "$MARKED_RUN/fire-Marked/.ledgered"
out=$(python3 scripts/ledger-append.py --run "$MARKED_RUN" --repo fixture \
  --ledger "$LEDGER_FIX/marked.jsonl" 2>"$LEDGER_FIX/marked.stderr")
rc=$?
if [ "$rc" -eq 0 ] && [ "$(wc -l < "$LEDGER_FIX/marked.jsonl")" -eq 1 ] &&
  [ "$(jq -r .skill "$LEDGER_FIX/marked.jsonl")" = taste ] &&
  grep -Fq 'fire-Marked' "$LEDGER_FIX/marked.stderr"; then
  ok "ledger-append.py conservatively skips an empty marker and lands other jobs"
else
  err "ledger-append.py marked-job sweep is wrong (rc $rc): $out"
fi

MIXED_RUN="$LEDGER_FIX/mixed-run"
mkdir -p "$MIXED_RUN"/{audit-Unknown,refire-Known}
seed_job "$MIXED_RUN/audit-Unknown" ledger-complete
seed_job "$MIXED_RUN/refire-Known" ledger-complete
out=$(python3 scripts/ledger-append.py --run "$MIXED_RUN" --repo fixture \
  --ledger "$LEDGER_FIX/mixed.jsonl" 2>"$LEDGER_FIX/mixed.stderr")
rc=$?
if [ "$rc" -eq 0 ] && [ "$(wc -l < "$LEDGER_FIX/mixed.jsonl")" -eq 1 ] &&
  [ "$(jq -r .skill "$LEDGER_FIX/mixed.jsonl")" = refire ] &&
  grep -Fq 'audit-Unknown' "$LEDGER_FIX/mixed.stderr" &&
  grep -Fq 'sweep skipped 1 job dir(s)' "$LEDGER_FIX/mixed.stderr"; then
  ok "ledger-append.py names unknown prefixes and still lands recognised jobs"
else
  err "ledger-append.py unknown-prefix sweep is wrong (rc $rc): $out"
fi

BROKEN_RUN="$LEDGER_FIX/broken-run"
mkdir -p "$BROKEN_RUN"/{fire-Aborted,refire-Good}
seed_job "$BROKEN_RUN/refire-Good" ledger-complete
out=$(python3 scripts/ledger-append.py --run "$BROKEN_RUN" --repo fixture \
  --ledger "$LEDGER_FIX/broken.jsonl" 2>"$LEDGER_FIX/broken.stderr")
rc=$?
if [ "$rc" -eq 0 ] && [ "$(wc -l < "$LEDGER_FIX/broken.jsonl")" -eq 1 ] &&
  [ "$(jq -r .skill "$LEDGER_FIX/broken.jsonl")" = refire ] &&
  grep -Fq "job log not found: $BROKEN_RUN/fire-Aborted/job.log" "$LEDGER_FIX/broken.stderr" &&
  grep -Fq 'sweep skipped 1 job dir(s)' "$LEDGER_FIX/broken.stderr"; then
  ok "ledger-append.py sweep skips a broken first job and lands the later one"
else
  err "ledger-append.py broken-first sweep must continue with rc 0 (rc $rc): $out"
fi

FATAL_RUN="$LEDGER_FIX/fatal-run"
mkdir -p "$FATAL_RUN/fire-Complete" "$LEDGER_FIX/sweep-ledger-dir"
seed_job "$FATAL_RUN/fire-Complete" ledger-complete
out=$(python3 scripts/ledger-append.py --run "$FATAL_RUN" --repo fixture \
  --ledger "$LEDGER_FIX/sweep-ledger-dir" 2>&1)
rc=$?
if [ "$rc" -ne 0 ] && [ ! -e "$FATAL_RUN/fire-Complete/.ledgered" ] &&
  printf '%s' "$out" | grep -Fq "cannot write ledger: $LEDGER_FIX/sweep-ledger-dir"; then
  ok "ledger-append.py sweep stops when the ledger itself cannot be written"
else
  err "ledger-append.py sweep ledger failure must be fatal (rc $rc): $out"
fi

BOUNDED_RUN="$LEDGER_FIX/serve-bounded-run"
mkdir -p "$BOUNDED_RUN"/{fire-Zlatername,refire-Aearliername}
for job in "$BOUNDED_RUN"/*; do
  seed_job "$job" ledger-complete
done
printf '%s\n' '2026-01-02T00:00:00Z' > "$BOUNDED_RUN/fire-Zlatername/started"
printf '%s\n' '2026-01-03T00:00:00Z' > "$BOUNDED_RUN/refire-Aearliername/started"
out=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/ledger-append.py --run "$BOUNDED_RUN" \
  --session aaaa-bbbb --repo fixture --ledger "$LEDGER_FIX/bounded.jsonl" \
  2>"$LEDGER_FIX/bounded.stderr")
rc=$?
if [ "$rc" -eq 0 ] &&
  jq -e 'select(.skill == "fire") | .claude_tokens == 144' "$LEDGER_FIX/bounded.jsonl" >/dev/null &&
  jq -e 'select(.skill == "refire") | .claude_tokens == 11' "$LEDGER_FIX/bounded.jsonl" >/dev/null &&
  [ "$(jq -r .skill "$LEDGER_FIX/bounded.jsonl" | tr '\n' ' ')" = 'fire refire ' ]; then
  ok "ledger-append.py sweep orders started stamps and passes the next one as the upper bound"
else
  err "ledger-append.py swept orchestration windows overlap or sort by name (rc $rc): $out"
fi

MISSING_BOUND_RUN="$LEDGER_FIX/serve-missing-bound-run"
mkdir -p "$MISSING_BOUND_RUN"/{fire-First,taste-Missing}
for job in "$MISSING_BOUND_RUN"/*; do
  seed_job "$job" ledger-complete
done
printf '%s\n' '2026-01-02T00:00:00Z' > "$MISSING_BOUND_RUN/fire-First/started"
out=$(EXPO_CLAUDE_HOME="$FIXHOME" python3 scripts/ledger-append.py --run "$MISSING_BOUND_RUN" \
  --session aaaa-bbbb --repo fixture --ledger "$LEDGER_FIX/missing-bound.jsonl" \
  2>"$LEDGER_FIX/missing-bound.stderr")
rc=$?
if [ "$rc" -eq 0 ] &&
  [ "$(jq -r 'has("claude_tokens")' "$LEDGER_FIX/missing-bound.jsonl" | sort -u)" = false ] &&
  grep -Fq 'no started stamp in the next job dir - orchestration tokens not measured' \
    "$LEDGER_FIX/missing-bound.stderr"; then
  ok "ledger-append.py omits swept orchestration when the next bound is unavailable"
else
  err "ledger-append.py must omit an unknowable swept bound (rc $rc): $out"
fi

EMPTY_RUN="$LEDGER_FIX/empty-run"
mkdir "$EMPTY_RUN"
out=$(python3 scripts/ledger-append.py --run "$EMPTY_RUN" --repo fixture \
  --ledger "$LEDGER_FIX/empty.jsonl" 2>&1)
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ] && [ ! -e "$LEDGER_FIX/empty.jsonl" ]; then
  ok "ledger-append.py accepts an empty sweep without output"
else
  err "ledger-append.py empty sweep expected rc 0 and no output (rc $rc): $out"
fi

out=$(python3 scripts/ledger-append.py --job "$LEDGER_FIX/job" --run "$EMPTY_RUN" \
  --skill fire --repo fixture --ledger "$LEDGER_FIX/caller.jsonl" 2>&1)
rc=$?
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q 'exactly one of --job or --run'; then
  ok "ledger-append.py rejects both input modes"
else
  err "ledger-append.py must reject both input modes (rc $rc): $out"
fi
out=$(python3 scripts/ledger-append.py --repo fixture --ledger "$LEDGER_FIX/caller.jsonl" 2>&1)
rc=$?
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q 'exactly one of --job or --run'; then
  ok "ledger-append.py rejects a missing input mode"
else
  err "ledger-append.py must require one input mode (rc $rc): $out"
fi
out=$(python3 scripts/ledger-append.py --run "$EMPTY_RUN" --lap 1 --branch feat/test \
  --repo fixture --ledger "$LEDGER_FIX/caller.jsonl" 2>&1)
rc=$?
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q -- '--lap and --branch are not valid with --run'; then
  ok "ledger-append.py rejects lap metadata in sweep mode"
else
  err "ledger-append.py must reject sweep lap metadata (rc $rc): $out"
fi
tab=$(bash scripts/tab.sh "$FIXHOME/missing-ledger.jsonl")
rc=$?
[ "$rc" -eq 0 ] && [ "$tab" = '{"jobs": 0}' ] && ok "tab.sh drops missing ledger" || err "tab.sh missing ledger expected rc 0 and '{\"jobs\": 0}', got rc $rc and '$tab'"

# A token count pasted with its thousands separator is invalid JSON. Found in a real
# ledger, where it took every other run's total down with it.
TAB_CORRUPT=$(mktemp)
printf '%s\n' \
  '{"ts":"2026-01-01T00:00:00Z","repo":"r","skill":"fire","model":"m","tokens":100,"claude_tokens":10}' \
  '{"ts":"2026-01-01T00:00:00Z","repo":"r","skill":"taste","model":"m","tokens":97,188}' \
  '{"ts":"2026-01-01T00:00:00Z","repo":"r","skill":"refire","model":"m","tokens":200,"claude_tokens":20}' \
  > "$TAB_CORRUPT"
tab=$(bash scripts/tab.sh "$TAB_CORRUPT" | tr -d ' \n')
rc=$?
if [ "$rc" -eq 0 ] &&
  printf '%s' "$tab" | grep -qF '"jobs":2' &&
  printf '%s' "$tab" | grep -qF '"worker_tokens":300' &&
  printf '%s' "$tab" | grep -qF '"unreadable_lines":1'; then
  ok "tab.sh survives a corrupt ledger line and counts it"
else
  err "tab.sh must skip an unparseable ledger line and report it (rc $rc): $tab"
fi
rm -f "$TAB_CORRUPT"

BENCH_LEDGER=$(mktemp)
BENCH_MUTATED=$(mktemp)
BENCH_MIXED=$(mktemp)
BENCH_INVALID=$(mktemp)
BENCH_RELATIVE_DIR=$(mktemp -d)
REPO_ROOT=$PWD
printf '%s\n' \
  '{"task":"t1","arm":"delegated","model":"gpt-5.6-terra","orchestrator":"claude-fable-5","worker_tokens":100000,"claude_tokens":10000,"verified":true,"wallclock_s":300}' \
  '{"task":"t1","arm":"direct","model":"claude-fable-5","orchestrator":"claude-fable-5","worker_tokens":0,"claude_tokens":80000,"verified":true,"wallclock_s":240}' \
  > "$BENCH_LEDGER"
bench=$(bash scripts/bench.sh "$BENCH_LEDGER")
rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$bench" | grep -Fx '| t1 | delegated | gpt-5.6-terra | claude-fable-5 | 100,000 | 10,000 | ~$1.00 | yes | 300s |' >/dev/null \
  && printf '%s\n' "$bench" | grep -Fx '| t1 | direct | claude-fable-5 | claude-fable-5 | 0 | 80,000 | ~$2.40 | yes | 240s |' >/dev/null \
  && printf '%s\n' "$bench" | grep -Fx -- '- t1: direct − delegated = ~$1.40 (delegated lower; observed difference on this measured task set).' >/dev/null \
  && printf '%s\n' "$bench" | grep -Fx '**Aggregate:** 1 task compared; delegated total ~$1.00; direct total ~$2.40; total observed delta (direct − delegated) ~$1.40 (delegated lower; observed difference on this measured task set).' >/dev/null; then
  ok "bench.sh reports fixture rows and exact measured totals"
else
  err "bench.sh fixture totals are wrong (rc $rc): $bench"
fi
jq -c 'if .arm == "direct" then .verified = false else . end' "$BENCH_LEDGER" > "$BENCH_MUTATED"
bench=$(bash scripts/bench.sh "$BENCH_MUTATED")
rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$bench" | grep -Fx '| t1 | direct | claude-fable-5 | claude-fable-5 | 0 | 80,000 | failed (excluded) | failed (excluded) | 240s |' >/dev/null \
  && printf '%s\n' "$bench" | grep -Fx '**Aggregate:** 0 tasks compared; delegated total ~$0.00; direct total ~$0.00; total observed delta (direct − delegated) n/a (no verified, priced task pairs).' >/dev/null \
  && ! printf '%s\n' "$bench" | grep -F '~$2.40' >/dev/null; then
  ok "bench.sh excludes failed arm after verified mutation"
else
  err "bench.sh failed-arm mutation exclusion is wrong (rc $rc): $bench"
fi
printf '%s\n' \
  '{"task":"t1","arm":"delegated","model":"gpt-5.6-terra","orchestrator":"claude-fable-5","worker_tokens":100000,"claude_tokens":10000,"verified":true,"wallclock_s":300}' \
  '{"task":"t1","arm":"direct","model":"claude-fable-5","orchestrator":"claude-fable-5","worker_tokens":0,"claude_tokens":80000,"verified":true,"wallclock_s":240}' \
  '{"task":"t2","arm":"delegated","model":"gpt-5.6-terra","orchestrator":"claude-fable-5","worker_tokens":100000,"claude_tokens":10000,"verified":true,"wallclock_s":300}' \
  '{"task":"t2","arm":"direct","model":"claude-fable-5","orchestrator":"claude-fable-5","worker_tokens":0,"claude_tokens":80000,"verified":false,"wallclock_s":240}' \
  '{"task":"t3","arm":"delegated","model":"gpt-5.6-terra","orchestrator":"claude-fable-5","worker_tokens":100000,"claude_tokens":10000,"verified":true,"wallclock_s":300}' \
  '{"task":"t4","arm":"delegated","model":"unpriced-model","orchestrator":"claude-fable-5","worker_tokens":100000,"claude_tokens":10000,"verified":true,"wallclock_s":300}' \
  '{"task":"t4","arm":"direct","model":"claude-fable-5","orchestrator":"claude-fable-5","worker_tokens":0,"claude_tokens":80000,"verified":true,"wallclock_s":240}' \
  > "$BENCH_MIXED"
bench=$(bash scripts/bench.sh "$BENCH_MIXED")
rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$bench" | grep -Fx -- '- t2: no delta — direct arm failed verification.' >/dev/null \
  && printf '%s\n' "$bench" | grep -Fx -- '- t3: no delta — missing direct arm.' >/dev/null \
  && printf '%s\n' "$bench" | grep -Fx -- '- t4: no delta — delegated arm is unpriced.' >/dev/null \
  && printf '%s\n' "$bench" | grep -Fx '**Aggregate:** 1 task compared; delegated total ~$1.00; direct total ~$2.40; total observed delta (direct − delegated) ~$1.40 (delegated lower; observed difference on this measured task set).' >/dev/null; then
  ok "bench.sh reconciles totals on complete verified priced pairs only"
else
  err "bench.sh mixed-ledger reconciliation is wrong (rc $rc): $bench"
fi
# Orchestration is priced per row at the model that ran it. Pricing every arm at one
# reference orchestrator overstated a direct arm on a cheaper Claude - here it would
# report ~$2.40 instead of ~$1.20 and inflate the delta from ~$0.35 to ~$1.40, in
# delegation's favour.
printf '%s\n' \
  '{"task":"cheap-orch","arm":"delegated","model":"gpt-5.6-terra","orchestrator":"claude-opus-5","worker_tokens":100000,"claude_tokens":10000,"verified":true,"wallclock_s":300}' \
  '{"task":"cheap-orch","arm":"direct","model":"claude-opus-5","orchestrator":"claude-opus-5","worker_tokens":0,"claude_tokens":80000,"verified":true,"wallclock_s":240}' \
  > "$BENCH_MIXED"
bench=$(bash scripts/bench.sh "$BENCH_MIXED")
rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$bench" | grep -Fx '**Aggregate:** 1 task compared; delegated total ~$0.85; direct total ~$1.20; total observed delta (direct − delegated) ~$0.35 (delegated lower; observed difference on this measured task set).' >/dev/null \
  && ! printf '%s\n' "$bench" | grep -F '~$2.40' >/dev/null; then
  ok "bench.sh prices each arm's orchestration at the model that ran it"
else
  err "bench.sh priced orchestration at a reference model instead of the row's own (rc $rc): $bench"
fi
printf '%s\n' '{"task":"invalid-direct","arm":"direct","model":"claude-fable-5","orchestrator":"claude-fable-5","worker_tokens":1,"claude_tokens":1,"verified":true,"wallclock_s":1}' > "$BENCH_INVALID"
bench=$(bash scripts/bench.sh "$BENCH_INVALID" 2>&1)
rc=$?
if [ "$rc" -eq 1 ] && [ "$bench" = 'bench: invalid JSONL schema, duplicate task/arm row, direct arm worker_tokens is not zero, or direct arm model differs from its orchestrator' ]; then
  ok "bench.sh rejects direct arms with worker tokens"
else
  err "bench.sh direct worker-token validation is wrong (rc $rc): $bench"
fi
# jq's % truncates its operands, so `. % 1 == 0` accepts 5.5 - a fractional token
# count would render verbatim in the table. Integer-ness is asserted, not assumed.
printf '%s\n' '{"task":"fractional","arm":"delegated","model":"gpt-5.6-terra","orchestrator":"claude-fable-5","worker_tokens":100000.7,"claude_tokens":10,"verified":true,"wallclock_s":1}' > "$BENCH_INVALID"
bench=$(bash scripts/bench.sh "$BENCH_INVALID" 2>&1)
rc=$?
if [ "$rc" -eq 1 ]; then
  ok "bench.sh rejects fractional token counts"
else
  err "bench.sh accepted a fractional token count (rc $rc): $bench"
fi
cp "$BENCH_LEDGER" "$BENCH_RELATIVE_DIR/local-bench.jsonl"
bench=$(cd "$BENCH_RELATIVE_DIR" && bash "$REPO_ROOT/scripts/bench.sh" local-bench.jsonl)
rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$bench" | grep -Fx '# expo benchmark report' >/dev/null; then
  ok "bench.sh resolves caller-relative ledgers"
else
  err "bench.sh caller-relative ledger resolution is wrong (rc $rc): $bench"
fi
bench=$(bash scripts/bench.sh scripts/fixtures/bench-bare-alias.jsonl)
rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$bench" | grep -Eq '^\| bare-alias \| delegated \| gpt-daybreak-blue-latest \| claude-fable-5 \| 1,000,000 \| 0 \| ~\$[0-9]' \
  && ! printf '%s\n' "$bench" | grep -F 'UNPRICED (excluded from totals)' >/dev/null; then
  ok "bench.sh prices a bare alias model without excluding it"
else
  err "bench.sh bare-alias fixture must be priced, not excluded (rc $rc): $bench"
fi
rm -rf "$FIXHOME" "$TAB_LEDGER" "$LEDGER_FIX" "$BENCH_LEDGER" "$BENCH_MUTATED" "$BENCH_MIXED" "$BENCH_INVALID" "$BENCH_RELATIVE_DIR"

worker_bench_fixture() {
  local fixture=$1 description=$2 expected_rc=$3 report rc line
  shift 3
  report=$(bash scripts/bench.sh --workers "$fixture" 2>&1)
  rc=$?
  if [ "$rc" -ne "$expected_rc" ]; then
    err "$description (expected exit $expected_rc, got $rc): ${report%%$'\n'*}"
    return
  fi
  if [ "$expected_rc" -ne 0 ] && [ "$report" != "$1" ]; then
    err "$description (missing expected diagnostic): ${report%%$'\n'*}"
    return
  fi
  for line in "$@"; do
    if ! grep -Fxq -- "$line" <<<"$report"; then
      err "$description (missing exact line): $line"
      return
    fi
  done
  ok "$description"
}

if worker_bench_dir=$(mktemp -d); then
  clean="$worker_bench_dir/clean.jsonl"
  if cat > "$clean" <<'JSONL'
{"task":"t1","shape":"standard","worker":"grok","model":"grok-4.7-build","orchestrator":"claude-opus-5-5","worker_tokens":100000,"claude_tokens":10000,"verified":true,"wallclock_s":30}
{"task":"t2","shape":"standard","worker":"grok","model":"grok-4.7-build","orchestrator":"claude-opus-5-5","worker_tokens":25000,"claude_tokens":3000,"verified":true,"wallclock_s":10}
{"task":"t1","shape":"standard","worker":"agy","model":"gemini-4-hydrogen-high","orchestrator":"claude-opus-5-5","worker_tokens":100000,"claude_tokens":0,"verified":true,"wallclock_s":50}
{"task":"t2","shape":"standard","worker":"agy","model":"gemini-4-hydrogen-high","orchestrator":"claude-opus-5-5","worker_tokens":100000,"claude_tokens":0,"verified":true,"wallclock_s":20}
JSONL
  then
    worker_bench_fixture "$clean" "worker reporter renders exact fixture costs and eligibility" 0 \
      '| t1 | standard | grok | grok-4.7-build | claude-opus-5-5 | 100,000 | 10,000 | — | ~$0.52 | yes | 30s |' \
      '| standard | grok | 2/2 | ~$0.66 | 40s |' \
      '| standard | `grok`, `agy` |'
    if cat "$clean" "$clean" > "$worker_bench_dir/duplicate.jsonl"; then
      worker_bench_fixture "$worker_bench_dir/duplicate.jsonl" "worker reporter rejects duplicate task/worker rows" 1 \
        'bench: invalid worker JSONL: line 5: duplicate task/worker row'
    else
      err "could not create duplicate worker benchmark fixture"
    fi
    if jq -c 'if .task == "t1" and .worker == "grok" then .cache_read_tokens = 100000 else . end' \
      "$clean" > "$worker_bench_dir/long.jsonl"; then
      worker_bench_fixture "$worker_bench_dir/long.jsonl" "worker reporter marks Grok at the 200,000-token threshold" 0 \
        '| t1 | standard | grok | grok-4.7-build | claude-opus-5-5 | 100,000 | 10,000 | 100,000 | ~$0.52 (lower bound) | yes | 30s |' \
        '| standard | grok | 2/2 | ~$0.66 (lower bound) | 40s |'
    else
      err "could not create long-context worker benchmark fixture"
    fi
    if jq -c 'if .task == "t1" and .worker == "grok" then .verified = false else . end' \
      "$clean" > "$worker_bench_dir/failed.jsonl"; then
      worker_bench_fixture "$worker_bench_dir/failed.jsonl" "worker reporter excludes an unverified worker from fallback eligibility" 0 \
        '| t1 | standard | grok | grok-4.7-build | claude-opus-5-5 | 100,000 | 10,000 | — | failed (excluded) | failed | 30s |' \
        '| standard | grok | 1/2 | ~$0.14 | 10s |' \
        '| standard | `agy` |'
    else
      err "could not create unverified worker benchmark fixture"
    fi
  else
    err "could not create clean worker benchmark fixture"
  fi
  rm -rf "$worker_bench_dir"
else
  err "could not create worker benchmark fixture directory"
fi
section_ok "measurement scripts"

# 3d. Account selection and worker results -----------------------------------
accounts_fixture() {
  local group="$1" description="$2" accounts_out accounts_rc
  accounts_out=$(
    exec 2>&1
    accounts_temp=$(mktemp -d) || exit 1
    trap 'rm -rf "$accounts_temp"' EXIT
    python3 scripts/fixtures/accounts/check.py "$group" "$accounts_temp"
  )
  accounts_rc=$?
  if [ "$accounts_rc" -eq 0 ] && [ "$accounts_out" = "verified $group" ]; then
    ok "$description"
  else
    err "$description"
    [ -z "$accounts_out" ] || printf '%s\n' "$accounts_out"
  fi
}
accounts_fixture classify "accounts.py classifies Codex and Claude jobs and records cooldowns"
accounts_fixture pick "accounts.py picks and lists logins with hermetic stubs"
accounts_fixture patterns "accounts.py matches every Codex limit-string variant"
section_ok "account fixtures"

# 4. Link sweep ---------------------------------------------------------------
# Every receipt cites a URL; dead links rot the receipts. Hard 404/410 fails.
if [ "${SKIP_LINKS:-}" != 1 ]; then
  for u in $(grep -rhoE 'https?://[^) >"`]+' README.md docs/design.md skills/receipts/references/prices.md | sed 's/[.,;]$//' | sort -u); do
    code=$(curl -sL -o /dev/null -w '%{http_code}' --max-time 10 \
      -A 'Mozilla/5.0 (expo link check)' "$u" 2>/dev/null)
    case $code in
      2*|3*) ;;
      404|410) err "dead link ($code): $u" ;;
      *) warn "link returned $code (not failing - transient or bot-blocked): $u" ;;
    esac
  done
  section_ok "link sweep"
fi

if [ "$fail" -eq 0 ]; then echo "all checks passed ($okc ok, $warnc warn)"; else echo "$fail check(s) FAILED ($okc ok, $warnc warn)"; fi
exit $((fail > 0))
