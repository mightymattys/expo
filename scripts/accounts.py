#!/usr/bin/env python3
"""Select a configured worker login or classify a completed worker job."""

import argparse
from collections import deque
import fcntl
import fnmatch
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time


REQUIRED = {
    "codex": ("label", "home"),
    "claude": ("label", "config_dir", "model"),
}
STATUS = {
    "codex": (("codex", "login", "status"), "CODEX_HOME"),
    "claude": (("claude", "auth", "status"), "CLAUDE_CONFIG_DIR"),
}
# Strings from codex-cli 0.179.0-alpha.5.1 (account-fallback.md, S0).
CODEX_LIMITS = (
    re.compile(r"You['’]ve hit your usage limit"),
    re.compile(r"Usage limit reached\. You['’]ve reached your usage limit"),
    re.compile(r"(You['’]re|Your workspace is) out of credits"),
)


def env_path(name, default):
    return Path(os.path.expanduser(os.environ.get(name, default)))


def absolute_path(path):
    return Path(os.path.abspath(os.path.expanduser(path)))


def invalid_constant(value):
    raise ValueError(f"{value} is not valid JSON")


def reject_duplicates(pairs):
    keys = [key for key, _ in pairs]
    duplicates = sorted({key for key in keys if keys.count(key) > 1})
    if duplicates:
        raise ValueError(f"duplicate key {duplicates[0]!r}")
    return dict(pairs)


def parse_json(text, strict_keys=False):
    hook = reject_duplicates if strict_keys else None
    return json.loads(text, parse_constant=invalid_constant, object_pairs_hook=hook)


def read_accounts():
    path = env_path("EXPO_ACCOUNTS_FILE", "~/.config/expo/accounts.json")
    try:
        try:
            contents = path.read_text(encoding="utf-8")
        except FileNotFoundError:
            if path.is_symlink():
                raise
            return {"codex": [{"label": "default", "home": "~/.codex"}], "claude": []}
        data = parse_json(contents, strict_keys=True)
        if not isinstance(data, dict):
            raise ValueError("expected an object")
        unknown = data.keys() - REQUIRED.keys()
        if unknown:
            raise ValueError(f"unknown top-level key {min(unknown)!r}")

        labels = set()
        for worker, required in REQUIRED.items():
            entries = data.setdefault(worker, [])
            if not isinstance(entries, list):
                raise ValueError(f"{worker} must be a list")
            for index, entry in enumerate(entries):
                location = f"{worker}[{index}]"
                if not isinstance(entry, dict):
                    raise ValueError(f"{location} must be an object")
                unknown = entry.keys() - {*required, "repos"}
                if unknown:
                    raise ValueError(f"{location} has unknown key {min(unknown)!r}")
                for key in required:
                    if key not in entry:
                        raise ValueError(f"{location} is missing {key!r}")
                    if not isinstance(entry[key], str):
                        raise ValueError(f"{location}.{key} must be a string")
                    if any(char in entry[key] for char in "\t\n\r"):
                        raise ValueError(f"{location}.{key} must not contain tabs or line breaks")
                if "repos" in entry and (
                    not isinstance(entry["repos"], list)
                    or any(not isinstance(glob, str) for glob in entry["repos"])
                ):
                    raise ValueError(f"{location}.repos must be a list of strings")
                label = entry["label"]
                if label in labels:
                    raise ValueError(f"duplicate label {label!r}")
                labels.add(label)
        return data
    except (OSError, ValueError, RecursionError) as error:
        raise ValueError(f"{path}: {error}") from error


def read_limits(path):
    try:
        limits = parse_json(path.read_text(encoding="utf-8"))
        if not isinstance(limits, dict) or any(type(value) is not int for value in limits.values()):
            raise ValueError("expected an object mapping labels to integer reset times")
        return limits
    except FileNotFoundError:
        return {}
    except (OSError, ValueError, RecursionError) as error:
        print(f"warning: ignoring limits file {path}: {error}", file=sys.stderr)
        return {}


def record_limit(path, label, resets_at):
    # Lock a stable sibling while replacing the data file so concurrent updates can merge.
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.with_name(path.name + ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        limits = read_limits(path)
        limits[label] = resets_at
        temp = tempfile.NamedTemporaryFile(
            mode="w", encoding="utf-8", dir=path.parent, delete=False
        )
        temporary_path = Path(temp.name)
        try:
            with temp:
                json.dump(limits, temp)
                temp.write("\n")
            os.replace(temporary_path, path)
        finally:
            temporary_path.unlink(missing_ok=True)


def login_status(worker, directory):
    command, env_name = STATUS[worker]
    env = {**os.environ, env_name: str(directory)}
    if worker == "claude":
        env.pop("ANTHROPIC_API_KEY", None)
        env.pop("ANTHROPIC_AUTH_TOKEN", None)
    return subprocess.run(
        command, env=env, capture_output=True,
        encoding="utf-8", errors="replace", timeout=30,
    )


def claude_status(stdout):
    try:
        data = parse_json(stdout)
    except (ValueError, RecursionError):
        return None
    if isinstance(data, dict) and type(data.get("loggedIn")) is bool:
        return data
    return None


def claude_logged_in(stdout):
    status = claude_status(stdout)
    return status["loggedIn"] if status is not None else None


def claude_settings_issue(directory):
    for name in ("settings.json", "settings.local.json"):
        path = directory / name
        try:
            try:
                contents = path.read_text(encoding="utf-8")
            except FileNotFoundError:
                if path.is_symlink():
                    raise
                continue
            settings = parse_json(contents)
            if not isinstance(settings, dict):
                raise ValueError("expected an object")
        except (OSError, ValueError, RecursionError):
            return f"{path}: cannot parse settings"
        for key in ("sandbox", "env", "apiKeyHelper"):
            if key in settings:
                return f"{path}: {key}"
    return None


def ineligibility(worker, entry, directory, repo, resets_at, now):
    if "repos" in entry and not any(
        fnmatch.fnmatch(repo, os.path.expanduser(glob)) for glob in entry["repos"]
    ):
        return "repos filter does not match"
    if resets_at is not None and resets_at > now:
        return f"cooldown until {resets_at}"
    if not directory.is_dir():
        return f"directory does not exist: {directory}"
    if worker == "codex" and not (directory / "expo.config.toml").is_file():
        return f"missing profile: {directory / 'expo.config.toml'}"
    if worker == "claude":
        for scope, settings_dir in (("repo", Path(repo) / ".claude"), ("login", directory)):
            issue = claude_settings_issue(settings_dir)
            if issue is not None:
                return f"{scope} settings can widen the worker sandbox: {issue}"
    command = " ".join(STATUS[worker][0])
    try:
        status = login_status(worker, directory)
    except subprocess.TimeoutExpired:
        return f"{command} timed out after 30 seconds"
    except (OSError, ValueError) as error:
        return f"cannot run {command}: {error}"
    if status.returncode != 0:
        return f"{command} exited {status.returncode}"
    if worker == "claude":
        auth = claude_status(status.stdout)
        if auth is None:
            return f"{command} did not report a boolean loggedIn"
        if not auth["loggedIn"]:
            return f"{command} reports loggedIn false"
        auth_method = auth.get("authMethod")
        if auth_method != "claude.ai":
            return f"not a subscription login (authMethod {auth_method})"
    return None


def select_accounts(args):
    repo = str(Path(os.path.expanduser(args.repo)).resolve())
    entries = read_accounts()[args.worker]
    path_key = "home" if args.worker == "codex" else "config_dir"
    limits = {}
    now = 0
    if args.worker == "claude":
        limits = read_limits(env_path("EXPO_LIMITS_FILE", "~/.config/expo/limits.json"))
        if limits:
            try:
                now = int(os.environ.get("EXPO_NOW", int(time.time())))
            except ValueError as error:
                raise ValueError("EXPO_NOW must be an integer epoch") from error
    after = set(args.after) if args.command == "pick" else set()
    reasons = []
    for entry in entries:
        label = entry["label"]
        directory = absolute_path(entry[path_key])
        reason = "already tried" if label in after else ineligibility(
            args.worker, entry, directory, repo, limits.get(label), now
        )
        if args.command == "list":
            if reason is None:
                print(label, "eligible", "ok", sep="\t")
            else:
                print(label, "ineligible", reason, sep="\t")
        elif reason is None:
            fields = [label, str(directory)]
            if args.worker == "claude":
                fields.append(entry["model"])
            print(*fields, sep="\t")
            return 0
        else:
            reasons.append(f"{label}: {reason}")
    if args.command == "list":
        return 0
    for reason in reasons:
        print(reason, file=sys.stderr)
    return 3


def classify_codex(job, exit_code):
    with (job / "job.log").open(encoding="utf-8", errors="replace") as log:
        tail = deque(log, maxlen=20)
    if not tail:
        return "fail"
    if exit_code == 0:
        return "ok"
    # Only the CLI's terminal error counts: a phrase quoted earlier (tool output that
    # prints a fixture or this file) must not switch the user's login.
    last = next((line for line in reversed(tail) if line.strip()), "")
    if any(pattern.search(last) for pattern in CODEX_LIMITS):
        return "limit"
    unauthorized = re.compile(
        r"\b(?:(?:HTTP(?:/[\d.]+)?|status(?: code)?)[\s:=]+401|401[ \t]+Unauthorized)\b",
        re.IGNORECASE,
    )
    # A 401 counts only on the terminal line, like the limit: test output that quotes
    # "status 401" earlier in the tail must not send the user to codex login.
    if unauthorized.search(last) or any("Not logged in" in line for line in tail):
        return "auth"
    return "fail"


def read_job_field(job, field):
    try:
        return (job / field).read_text(encoding="utf-8").strip()
    except FileNotFoundError:
        return None


def claude_auth_failed(label):
    if not label:
        return False
    try:
        for entry in read_accounts()["claude"]:
            if entry["label"] == label:
                status = login_status("claude", absolute_path(entry["config_dir"]))
                return claude_logged_in(status.stdout) is False
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
    return False


def classify_claude(job, exit_code):
    result = {}
    rejected = False
    resets_at = None
    with (job / "stream.jsonl").open(encoding="utf-8") as stream:
        for line in stream:
            if not line.strip():
                continue
            result = parse_json(line)
            if not isinstance(result, dict):
                return "fail", None
            if result.get("type") == "rate_limit_event":
                info = result.get("rate_limit_info")
                if isinstance(info, dict) and info.get("status") == "rejected":
                    rejected = True
                    if type(info.get("resetsAt")) is int:
                        resets_at = info["resetsAt"]

    if result.get("type") != "result":
        return "fail", None
    if exit_code != 0:
        if rejected and result.get("is_error") is True:
            return "limit", resets_at
        if claude_auth_failed(read_job_field(job, "account")):
            return "auth", None
    else:
        denials = result.get("permission_denials", [])
        if isinstance(denials, list):
            if denials:
                return "denied", None
            if result.get("is_error") is False:
                return "ok", None
    return "fail", None


def classify(job):
    try:
        exit_code = int(read_job_field(job, "exit"))
        worker = read_job_field(job, "worker")
        if worker == "claude":
            return classify_claude(job, exit_code)
        if worker is None or worker == "codex":
            return classify_codex(job, exit_code), None
    except (OSError, ValueError, TypeError, RecursionError):
        pass
    return "fail", None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("pick", "list"):
        command = commands.add_parser(name)
        command.add_argument("--worker", choices=REQUIRED, required=True)
        command.add_argument("--repo", required=True)
        if name == "pick":
            command.add_argument("--after", action="append", default=[])
    commands.add_parser("classify").add_argument("--job", required=True)
    args = parser.parse_args()
    if args.command != "classify":
        try:
            return select_accounts(args)
        except (OSError, ValueError, RuntimeError) as error:
            parser.error(str(error))

    job = Path(os.path.expanduser(args.job))
    if not job.is_dir():
        parser.error(f"job directory does not exist: {job}")
    verdict, resets_at = classify(job)
    print(verdict)
    if resets_at is not None:
        print(f"resets_at={resets_at}")
        try:
            label = read_job_field(job, "account")
            if label:
                path = env_path("EXPO_LIMITS_FILE", "~/.config/expo/limits.json")
                record_limit(path, label, resets_at)
        except (OSError, ValueError) as error:
            print(f"warning: cannot record cooldown: {error}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
