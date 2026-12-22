#!/usr/bin/env python3
"""Append measured worker jobs to expo's running ledger, or nothing."""
import argparse
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from functools import lru_cache


MODEL_RE = re.compile(r"^\s*model:\s*(\S.*?)\s*$")
WORKDIR_RE = re.compile(r"^\s*workdir:\s*(\S.*?)\s*$")
TOKENS_RE = re.compile(r"^\s*(\d+|\d{1,3}(?:,\d{3})+)\s*$")
INTEGER_RE = re.compile(r"^\d+$")
TASTE_OUTCOME_RE = re.compile(
    r"^taste: verdict=(ship|fix-first) confirmed=([0-9]{1,7}) "
    r"refuted=([0-9]{1,7}) diff_lines=([0-9]{1,7})(?: pass=(first|confirm))?$"
)
FINDING_RE = re.compile(
    r"^[0-9]+\. \[(blocker|major|minor)\] \[([a-z0-9]+(?:-[a-z0-9]+)*)\] "
    r"([^\r\n]+?):([0-9]+(?:-[0-9]+)?(?:,[0-9]+(?:-[0-9]+)?)*) [—-] (\S[^\r\n]*)$"
)
FINDINGS_MAX_BYTES = 1024 * 1024
FINDINGS_MAX_LINES = 10000
# Syntax only, never routing policy: `tier: sol shape=mechanical override=no` is recorded
# as declared, because that mismatch is the misroute this field exists to count (#11).
# Rejecting it would make a misroute indistinguishable from a missing tier record.
WORKERS = ("codex", "grok", "agy", "claude")
TIER_RE = re.compile(
    r"^tier: (sol|luna|astra) shape=(mechanical|standard|complex) override=(yes|no)"
    r"(?: worker=(codex|grok|agy))?$"
)
SKILLS = ("fire", "taste", "refire", "simmer")
APPENDED = "appended"
PER_DIR_ERROR = "per-dir-error"
SKIPPED = "skipped"
FATAL = "fatal"


class SilentParser(argparse.ArgumentParser):
    def error(self, message):
        raise ValueError(message)


@lru_cache(maxsize=1)
def reviewer_pin():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                        "..", "skills", "taste", "SKILL.md")
    try:
        with open(path, encoding="utf-8") as source:
            pins = re.findall(r"^[ \t]*-c model=([a-z0-9]+(?:[.-][a-z0-9]+)*)(?=[ \t]|$)",
                              source.read(), re.MULTILINE)
        if len(pins) != 1:
            raise ValueError(f"expected one anchored -c model=<slug> pin in {path}, found {len(pins)}")
    except (OSError, UnicodeError, ValueError) as error:
        print(f"ledger-append: reviewer pin unreadable: {error}", file=sys.stderr)
        return None
    return pins[0]


def measured_codex(job):
    with open(os.path.join(job, "job.log"), encoding="utf-8") as source:
        text = source.read()
    lines = text.splitlines(keepends=True)

    banner_start = None
    for index, line in enumerate(lines):
        if line.strip() == "--------":
            banner_start = index
            break
    if banner_start is None:
        return None

    model = None
    workdir = None
    banner_end = None
    for index in range(banner_start + 1, len(lines)):
        if lines[index].strip() == "--------":
            banner_end = index
            break
    if banner_end is None:
        return None
    for line in lines[banner_start + 1:banner_end]:
        match = MODEL_RE.match(line)
        if match:
            model = match.group(1)
        match = WORKDIR_RE.match(line)
        if match:
            workdir = match.group(1)
    if not model:
        return None

    # A completed run always writes --output-last-message. Without it the log's tail is
    # just wherever the worker stopped - and a log echoes its whole ticket, so "ends with
    # a token summary" is text an interrupted or compromised run can supply. Verified: a
    # log with a valid banner and no result.md, ending in an echoed `tokens used\n999,999`,
    # used to produce a 999,999-token row. No result.md means no row.
    result = os.path.join(job, "result.md")
    if not os.path.exists(result):
        return None
    with open(result, encoding="utf-8") as source:
        final_message = source.read().rstrip()
    # Codex writes the final message verbatim to result.md; remove that suffix before
    # reading the closing summary, so arbitrary final text cannot supply it. The log
    # carries a trailing newline the result file does not, so both ends are rstripped
    # before the suffix is matched.
    trimmed = text.rstrip()
    if not final_message or not trimmed.endswith(final_message):
        return None
    lines = trimmed[:-len(final_message)].splitlines(keepends=True)

    while lines and not lines[-1].strip():
        lines.pop()
    if len(lines) < 2 or lines[-2].strip() != "tokens used":
        return None
    match = TOKENS_RE.match(lines[-1])
    if not match:
        return None
    value = match.group(1).replace(",", "")
    return model, int(value), workdir


def object_field(event, key):
    value = event.get(key)
    return value if isinstance(value, dict) else {}


def reject_json_constant(value):
    raise ValueError(f"invalid JSON constant: {value}")


def measured_stream_job(job, worker):
    try:
        if worker == "agy":
            # A captured soft deny can still have exit 0 and a SUCCESS result.
            log = os.path.join(job, "job.log")
            if os.path.lexists(log):
                with open(log, encoding="utf-8") as source:
                    for line in source:
                        if "jetski: no output produced" in line or "auto-denied" in line:
                            print(f"ledger-append: agy job not ledgered: soft deny in {log}",
                                  file=sys.stderr)
                            return None

        init = terminal = None
        with open(os.path.join(job, "stream.jsonl"), encoding="utf-8") as source:
            for number, line in enumerate(source):
                if not line.strip():
                    continue
                event = json.loads(line, parse_constant=reject_json_constant)
                if not isinstance(event, dict):
                    return None
                if number == 0:
                    init = event
                terminal = event
                if worker == "agy" and event.get("event") == "step_update":
                    step = object_field(event, "step_update")
                    tool = object_field(step, "tool_info")
                    parameters = object_field(tool, "parameters")
                    if step.get("state") == "DONE" and parameters.get("BypassSandbox") is True:
                        print("ledger-append: agy job not ledgered: BypassSandbox step reached DONE",
                              file=sys.stderr)
                        return None

        if init is None or terminal is None:
            return None
        if worker == "grok":
            if init.get("type") != "system" or init.get("subtype") != "init":
                return None
            if (terminal.get("type") != "result" or terminal.get("subtype") != "success"
                    or terminal.get("is_error") is not False):
                return None
            models = object_field(terminal, "modelUsage")
            if len(models) != 1:
                return None
            model = next(iter(models))
            result = terminal.get("result")
            usage = object_field(terminal, "usage")
            extra_fields = {"cache_read_tokens": "cache_read_input_tokens",
                            "cache_write_tokens": "cache_creation_input_tokens"}
        else:
            result_event = object_field(terminal, "result")
            if (init.get("event") != "init" or terminal.get("event") != "result"
                    or result_event.get("status") != "SUCCESS"):
                return None
            init = object_field(init, "init")
            model = init.get("model")
            result = result_event.get("response")
            usage = object_field(result_event, "usage")
            extra_fields = {"cache_read_tokens": "cache_read_tokens"}
            if "thinking_tokens" in usage:
                extra_fields["thinking_tokens"] = "thinking_tokens"

        if not isinstance(model, str) or not model or not isinstance(result, str) or not result:
            return None
        fields = ("input_tokens", "output_tokens", *extra_fields.values())
        if any(type(usage.get(field)) is not int or usage[field] < 0 for field in fields):
            return None
        with open(os.path.join(job, "result.md"), encoding="utf-8", newline="") as source:
            if source.read().rstrip() != result.rstrip():
                return None
    except (OSError, ValueError, RecursionError) as error:
        print(f"ledger-append: {worker} job not ledgered: {error}", file=sys.stderr)
        return None

    workdir = init.get("cwd")
    metadata = {"worker": worker}
    metadata.update({key: usage[field] for key, field in extra_fields.items()})
    return model, usage["input_tokens"] + usage["output_tokens"], (
        workdir if isinstance(workdir, str) else None
    ), metadata

def invalid_json_constant(value):
    raise ValueError(f"{value} is not valid JSON")


def measured_claude(job):
    try:
        with open(os.path.join(job, "exit"), encoding="utf-8") as source:
            int(source.read())
    except (OSError, ValueError):
        return None

    result = {}
    with open(os.path.join(job, "stream.jsonl"), encoding="utf-8") as source:
        for index, line in enumerate(source):
            if index != 0 and not line.strip():
                continue
            try:
                event = json.loads(line, parse_constant=invalid_json_constant)
            except (ValueError, RecursionError):
                return None
            if not isinstance(event, dict):
                return None
            if index == 0:
                if event.get("type") != "system" or event.get("subtype") != "init":
                    return None
                if event.get("apiKeySource") != "none":
                    print("ledger-append: claude run not on a subscription login", file=sys.stderr)
                    return None
                init = event
            result = event

    if result.get("type") != "result":
        return None
    model = init.get("model")
    workdir = init.get("cwd")
    model_usage = result.get("modelUsage")
    if (not isinstance(model, str) or not model or not isinstance(workdir, str) or not workdir
            or not isinstance(model_usage, dict) or model not in model_usage):
        return None
    usage = result.get("usage")
    if not isinstance(usage, dict):
        return None
    counts = [usage.get("input_tokens"), usage.get("output_tokens")]
    if any(type(count) is not int or count < 0 for count in counts):
        return None

    message = result.get("result")
    if not isinstance(message, str):
        return None
    try:
        with open(os.path.join(job, "result.md"), encoding="utf-8", newline="") as source:
            if source.read().rstrip() != message.rstrip():
                return None
    except FileNotFoundError:
        return None
    return model, sum(counts), workdir



def started_stamp(job):
    try:
        with open(os.path.join(job, "started"), encoding="utf-8") as source:
            started = source.read().strip()
    except Exception:
        return None, None, "no started stamp in the job dir - orchestration tokens not measured"
    if not started:
        return None, None, "empty started stamp - orchestration tokens not measured"
    try:
        parsed = datetime.fromisoformat(started.replace("Z", "+00:00"))
    except Exception:
        return None, None, "unparseable started stamp in the job dir - orchestration tokens not measured"
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=timezone.utc)
    return started, parsed.astimezone(timezone.utc), None


def claude_tokens(job, session, until=None, window_error=None):
    # Returns (tokens, None) or (None, reason). The reason is reported on stderr: an
    # omitted field is honest, but a SILENTLY omitted one leaves nobody able to say
    # which precondition failed - and 42% of a real ledger's lines lost the field with
    # no way left to find out why.
    if not session:
        return None, "no --session given - orchestration tokens not measured"
    started, _, started_error = started_stamp(job)
    if started_error:
        return None, started_error
    if window_error:
        return None, window_error
    try:
        command = [
            sys.executable, os.path.join(os.path.dirname(__file__), "orch-tokens.py"),
            session, started,
        ]
        if until is not None:
            command.append(until)
        output = subprocess.run(
            command,
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
        ).stdout.strip()
    except Exception:
        return None, "orch-tokens.py could not run - orchestration tokens not measured"
    if INTEGER_RE.fullmatch(output):
        return int(output), None
    return None, f"orch-tokens.py measured nothing since {started} - orchestration tokens not measured"


def taste_outcome(job):
    findings = os.path.join(job, "findings.md")
    if not os.path.isfile(findings):
        return None, "findings.md missing"
    try:
        # A later workspace-write refire can reach this scratchpad. Bound the only
        # line read; the anchored regex below bounds what can enter the ledger.
        with open(findings, encoding="utf-8") as source:
            first_line = source.readline(256)
    except Exception as error:
        return None, f"cannot read findings.md: {error}"
    match = TASTE_OUTCOME_RE.fullmatch(first_line.removesuffix("\n"))
    if not match:
        return None, "first line does not match the taste outcome format"
    verdict, confirmed, refuted, diff_lines, taste_pass = match.groups()
    return {
        "verdict": verdict,
        "confirmed": int(confirmed),
        "refuted": int(refuted),
        "diff_lines": int(diff_lines),
        "pass": taste_pass or "first",
    }, None


def confirmed_findings(job):
    # A refire can rewrite this scratchpad. Reject incomplete reads rather than
    # recording a prefix that happens to match the declared count.
    try:
        with open(os.path.join(job, "findings.md"), "rb") as source:
            data = source.read(FINDINGS_MAX_BYTES + 1)
        if len(data) > FINDINGS_MAX_BYTES:
            return []
        lines = data.decode("utf-8").splitlines()
        if len(lines) > FINDINGS_MAX_LINES:
            return []
    except (OSError, UnicodeError):
        return []
    findings = []
    security = False
    fence = None
    for header in lines[1:]:
        marker = re.fullmatch(r" {0,3}(`{3,}|~{3,})(.*)", header)
        if fence is not None:
            if (marker and marker[1][0] == fence[0] and
                    len(marker[1]) >= len(fence) and not marker[2].strip()):
                fence = None
            continue
        if marker and (marker[1][0] == "~" or "`" not in marker[2]):
            fence = marker[1]
            continue
        if re.fullmatch(r"## Refuted(?:\s.*)?", header):
            break
        if header.startswith("## "):
            security = header.rstrip() == "## Security findings"
        match = FINDING_RE.fullmatch(header)
        if match:
            severity, defect_class, path, line, defect = match.groups()
            findings.append({
                "severity": severity, "class": defect_class, "file": path,
                "line": line, "defect": defect[:200], "security": security,
            })
    return findings


def tier_record(job):
    tier_file = os.path.join(job, "tier")
    if not os.path.isfile(tier_file):
        return None, "tier file missing"
    try:
        with open(tier_file, encoding="utf-8") as source:
            first_line = source.readline(256)
    except Exception as error:
        return None, f"cannot read tier file: {error}"
    match = TIER_RE.fullmatch(first_line.removesuffix("\n"))
    if not match:
        return None, "first line does not match the tier format"
    tier, shape, override, worker = match.groups()
    record = {
        "tier": tier,
        "shape": shape,
        "override": override == "yes",
    }
    if worker is not None:
        record["worker"] = worker
    return record, None


def account_stamp(job):
    stamp = os.path.join(job, "account")
    if not os.path.lexists(stamp):
        return None, None
    try:
        with open(stamp, encoding="utf-8") as source:
            line = source.read().removesuffix("\n")
    except (OSError, UnicodeError) as error:
        return None, str(error)
    if "\t" in line or "\n" in line:
        return None, "expected one line without tabs"
    label = line.strip()
    if not label:
        return None, "empty label"
    return label, None


def classify_stamp(job):
    stamp = os.path.join(job, "classify")
    if not os.path.lexists(stamp):
        return None, None
    try:
        with open(stamp, "rb") as source:
            tokens = source.readline().decode("utf-8").split(maxsplit=1)
    except (OSError, UnicodeError) as error:
        return None, str(error)
    if not tokens or tokens[0] not in ("ok", "limit", "auth", "denied", "fail"):
        return None, "first line has no recognized verdict"
    return tokens[0], None


def repo_stamp(job):
    # Worktrees can be removed before the sweep, so preserve their shared repo path.
    stamp = os.path.join(job, "git-common-dir")
    if not os.path.lexists(stamp):
        return None, None
    try:
        with open(stamp, encoding="utf-8") as source:
            shared = source.readline().removesuffix("\n")
    except Exception as error:
        return None, f"cannot read git-common-dir: {error}"
    if not shared:
        return None, "git-common-dir is empty"
    if not os.path.isabs(shared):
        return None, "git-common-dir is not an absolute path"
    if os.path.basename(shared) != ".git":
        return None, "git-common-dir does not end in .git"
    return os.path.basename(os.path.dirname(shared)), None


def repo_name(workdir):
    # A worktree's own directory is named for the session that made it, so its basename
    # scattered one repo's rows across a new name per session. Name the repo after the
    # directory holding the shared .git instead. Anything that is not a plain checkout
    # or worktree - a vanished path, a submodule, no git - keeps the basename.
    if not workdir:
        return None
    try:
        common = subprocess.run(
            ["git", "-C", workdir, "rev-parse", "--path-format=absolute", "--git-common-dir"],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=10,
        )
    except Exception:
        common = None
    if common is not None and common.returncode == 0:
        shared = common.stdout.strip()
        if os.path.basename(shared) == ".git":
            return os.path.basename(os.path.dirname(shared))
    return os.path.basename(os.path.normpath(workdir))


def append_job(job, skill, lap, branch, session, repo_value, ledger, until=None,
               window_error=None):
    if not os.path.isdir(job):
        print(f"ledger-append: job directory not found: {job}", file=sys.stderr)
        return PER_DIR_ERROR
    worker = "codex"
    stamp = os.path.join(job, "worker")
    if os.path.lexists(stamp):
        try:
            with open(stamp, encoding="utf-8") as source:
                worker = source.read().strip()
        except (OSError, UnicodeError) as error:
            print(f"ledger-append: worker stamp ignored: {error}", file=sys.stderr)
            return PER_DIR_ERROR
    if worker not in WORKERS:
        print(f"ledger-append: worker stamp ignored: {worker}", file=sys.stderr)
        return SKIPPED
    log = os.path.join(job, "stream.jsonl" if worker == "claude" else "job.log")
    verdict, classify_error = classify_stamp(job)
    if classify_error:
        print(f"ledger-append: classify stamp ignored: {classify_error}", file=sys.stderr)
    account, account_error = account_stamp(job)
    if account_error:
        print(f"ledger-append: account stamp ignored: {account_error}", file=sys.stderr)
    limited = verdict == "limit"

    measured = None
    metadata = {}
    measurement_status = SKIPPED
    if worker in ("grok", "agy"):
        stream_measurement = measured_stream_job(job, worker)
        if stream_measurement is not None:
            *measured, metadata = stream_measurement
    elif not os.path.isfile(log):
        print(f"ledger-append: job log not found: {log}", file=sys.stderr)
        measurement_status = PER_DIR_ERROR
    else:
        try:
            if worker == "claude":
                measured = measured_claude(job)
                metadata = {"worker": "claude"}
            else:
                measured = measured_codex(job)
        except Exception as error:
            print(f"ledger-append: cannot read job log: {error}", file=sys.stderr)
            measurement_status = PER_DIR_ERROR
    if measured is None:
        if limited:
            print("ledger-append: limited attempt not ledgered: no token summary", file=sys.stderr)
        return measurement_status
    model, tokens, workdir = measured
    repo = repo_value
    if not repo:
        repo, repo_error = repo_stamp(job)
        if repo_error:
            print(f"ledger-append: repo stamp ignored: {repo_error}", file=sys.stderr)
        repo = repo or repo_name(workdir)
    if not repo:
        print(f"ledger-append: job log has no workdir: {log} - cannot resolve repo name",
              file=sys.stderr)
        return SKIPPED
    line = {
        "ts": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "repo": repo,
        "skill": skill,
        "model": model,
        "tokens": tokens,
    }
    orchestration, unmeasured = claude_tokens(job, session, until, window_error)
    if orchestration is not None:
        line["claude_tokens"] = orchestration
    tier_error = None
    if skill == "fire":
        tier, tier_error = tier_record(job)
        if tier is not None:
            # The worker stamp determines the measurement path and row attribution.
            tier.pop("worker", None)
            line.update(tier)
    outcome = None
    outcome_error = None
    if skill == "taste":
        outcome, outcome_error = taste_outcome(job)
        if outcome is not None:
            line.update(outcome)
    if skill == "simmer":
        if lap is not None:
            line["lap"] = lap
        if branch is not None:
            line["branch"] = branch
    if account is not None:
        line["account"] = account
    if limited:
        line["limited_attempts"] = 1
    line.update(metadata)

    try:
        parent = os.path.dirname(os.path.abspath(ledger))
        os.makedirs(parent, exist_ok=True)
        encoded = json.dumps(line, separators=(",", ":"))
        with open(ledger, "a", encoding="utf-8") as target:
            target.write(encoded + "\n")
    except Exception:
        print(f"ledger-append: cannot write ledger: {ledger}", file=sys.stderr)
        return FATAL
    if not os.path.lexists(os.path.join(job, "git-common-dir")):
        print("ledger-append: repo stamp missing", file=sys.stderr)
    if skill == "taste":
        pin = reviewer_pin()
        if pin is not None and model != pin:
            print(f"ledger-append: taste model {model} differs from the pinned reviewer {pin} "
                  "- stale stage instructions?", file=sys.stderr)
    if outcome_error:
        print(f"ledger-append: taste outcome not recorded: {outcome_error}", file=sys.stderr)
    if tier_error:
        print(f"ledger-append: tier not recorded: {tier_error}", file=sys.stderr)
    if outcome is not None and outcome["confirmed"] > 0:
        findings = confirmed_findings(job)
        if len(findings) != outcome["confirmed"]:
            print(f"ledger-append: findings not recorded: parsed {len(findings)} "
                  f"of {outcome['confirmed']}", file=sys.stderr)
        else:
            findings_ledger = os.path.join(parent, "findings.jsonl")
            try:
                with open(findings_ledger, "a", encoding="utf-8") as target:
                    for finding in findings:
                        record = {"ts": line["ts"], "repo": line["repo"], **finding}
                        target.write(json.dumps(record, separators=(",", ":")) + "\n")
            except Exception:
                print(f"ledger-append: findings not recorded: cannot write ledger: "
                      f"{findings_ledger}", file=sys.stderr)

    marker = os.path.join(job, ".ledgered")
    # The ledger append is already durable here. If this marker write fails, a retry
    # can duplicate the row; closing that window requires an out-of-scope schema change.
    try:
        with open(marker, "w", encoding="utf-8") as target:
            target.write(encoded + "\n")
    except Exception:
        print(encoded)
        print(f"ledger-append: cannot write marker: {marker}", file=sys.stderr)
        return FATAL
    if unmeasured:
        print(f"ledger-append: {unmeasured}", file=sys.stderr)
    print(encoded)
    return APPENDED


def sweep_entries(directory):
    entries = []
    for index, entry in enumerate(os.scandir(directory)):
        if not entry.is_dir():
            continue
        started, order, started_error = started_stamp(entry.path)
        entries.append((entry.name, entry.path, started, order, started_error, index))
    return entries


def sweep_jobs(entries, session, repo_value, ledger, window_error=None,
               known_bounds_only=False):
    skipped = 0
    jobs = []
    for entry in entries:
        name, job = entry[:2]
        skill = name.split("-", 1)[0]
        if skill not in SKILLS:
            print(f"ledger-append: skipped unrecognised job dir: {job}", file=sys.stderr)
            skipped += 1
            continue
        if skill == "simmer":
            print(f"ledger-append: skipped simmer job dir: {job} - laps are ledgered per lap with --lap and --branch",
                  file=sys.stderr)
            skipped += 1
            continue
        jobs.append(entry)

    jobs.sort(key=lambda item: (
        item[3] is None, item[3] or datetime.max.replace(tzinfo=timezone.utc), item[5],
    ))
    for index, (name, job, _, _, _, _) in enumerate(jobs):
        skill = name.split("-", 1)[0]
        marker = os.path.join(job, ".ledgered")
        # Presence is authoritative even when the marker is empty or unreadable: it
        # may follow a successful append, so retrying would risk a duplicate line.
        if os.path.lexists(marker):
            print(f"ledger-append: skipped already ledgered job dir: {job}",
                  file=sys.stderr)
            skipped += 1
            continue
        until = None
        job_window_error = window_error
        if job_window_error is None and index + 1 < len(jobs):
            if known_bounds_only:
                # Unknown-start jobs contribute no orchestration at all, so bounding
                # at the next known start is safe even when one ran in between.
                next_started = jobs[index + 1][2]
                if next_started is not None:
                    until = next_started
            else:
                next_started = jobs[index + 1][2]
                next_error = jobs[index + 1][4]
                if next_error:
                    job_window_error = next_error.replace("the job dir", "the next job dir")
                else:
                    until = next_started
        result = append_job(
            job, skill, None, None, session, repo_value, ledger, until, job_window_error,
        )
        if result == FATAL:
            return skipped, FATAL
        if result == SKIPPED:
            print(f"ledger-append: skipped unmeasurable job dir: {job}", file=sys.stderr)
            skipped += 1
        elif result == PER_DIR_ERROR:
            skipped += 1
    return skipped, None


def main():
    parser = SilentParser(add_help=False)
    parser.add_argument("--job")
    parser.add_argument("--run")
    parser.add_argument("--skill", choices=SKILLS)
    parser.add_argument("--lap", type=int)
    parser.add_argument("--branch")
    parser.add_argument("--session")
    parser.add_argument("--repo")
    parser.add_argument("--ledger")
    try:
        args = parser.parse_args()
    except (SystemExit, ValueError) as error:
        print(f"ledger-append: {error}", file=sys.stderr)
        return 1

    if (args.job is None) == (args.run is None):
        print("ledger-append: exactly one of --job or --run is required", file=sys.stderr)
        return 1

    if args.run is not None:
        if args.lap is not None or args.branch is not None:
            print("ledger-append: --lap and --branch are not valid with --run", file=sys.stderr)
            return 1
        if args.skill is not None:
            print("ledger-append: --skill is only valid with --job", file=sys.stderr)
            return 1
    elif args.skill is None:
        print("ledger-append: --job requires --skill", file=sys.stderr)
        return 1
    elif args.skill == "simmer":
        if args.lap is None or args.lap <= 0:
            print("ledger-append: --skill simmer requires a positive --lap", file=sys.stderr)
            return 1
        if not args.branch or not args.branch.strip():
            print("ledger-append: --skill simmer requires a non-empty --branch", file=sys.stderr)
            return 1
    elif args.lap is not None or args.branch is not None:
        print("ledger-append: --lap and --branch are only valid with --skill simmer", file=sys.stderr)
        return 1

    ledger = args.ledger or os.path.expanduser("~/.expo/ledger.jsonl")

    if args.job is not None:
        marker = os.path.join(args.job, ".ledgered")
        if os.path.lexists(marker):
            print(f"ledger-append: skipped already ledgered job dir: {args.job}",
                  file=sys.stderr)
            return 0
        result = append_job(
            args.job, args.skill, args.lap, args.branch, args.session, args.repo, ledger,
        )
        return 1 if result in (PER_DIR_ERROR, FATAL) else 0

    if not os.path.isdir(args.run):
        print(f"ledger-append: run directory not found: {args.run}", file=sys.stderr)
        return 1
    try:
        entries = sweep_entries(args.run)
    except Exception as error:
        print(f"ledger-append: cannot read run directory: {args.run}: {error}",
              file=sys.stderr)
        return 1

    if os.path.basename(os.path.normpath(args.run)).startswith("serve-"):
        skipped, fatal = sweep_jobs(entries, args.session, args.repo, ledger)
        if fatal:
            return 1
    else:
        scratchpad_entries = [entry for entry in entries if not entry[0].startswith("serve-")]
        scratchpad_skipped = 0
        for name, path, _, _, _, _ in entries:
            if not name.startswith("serve-"):
                continue
            try:
                nested_entries = sweep_entries(path)
            except Exception as error:
                print(f"ledger-append: cannot read run directory: {path}: {error}",
                      file=sys.stderr)
                scratchpad_skipped += 1
                continue
            scratchpad_entries.extend(nested_entries)
        # Give ties a single, deterministic sweep-local order after flattening both
        # direct and nested jobs into the session's one transcript timeline.
        scratchpad_entries = [entry[:5] + (index,)
                              for index, entry in enumerate(scratchpad_entries)]
        skipped, fatal = sweep_jobs(
            scratchpad_entries, args.session, args.repo, ledger, known_bounds_only=True,
        )
        skipped += scratchpad_skipped
        if fatal:
            return 1
    if skipped:
        print(f"ledger-append: sweep skipped {skipped} job dir(s)", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
