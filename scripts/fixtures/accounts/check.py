"""Hermetic account CLI fixtures, invoked in groups by scripts/check.sh."""

import json
import os
import runpy
from pathlib import Path
import shutil
import subprocess
import sys


FIXTURES = Path(__file__).resolve().parent
SCRIPT = FIXTURES.parents[1] / "accounts.py"
RESET = 1797865200
# Each fixture names the one CODEX_LIMITS pattern (by index) that must match it.
PATTERNS = {
    "hit-curly": 0, "hit-ascii": 0, "hit-for": 0, "reached-curly": 1, "reached-ascii": 1,
    "credits-curly": 2, "credits-ascii": 2, "credits-workspace": 2,
}


def equal(actual, expected):
    if actual != expected:
        raise AssertionError(f"expected {expected!r}, got {actual!r}")


class Case:
    def __init__(self, base, name):
        self.name = name
        self.root = base / name
        self.home = self.root / "home"
        self.repo = self.home / "repo"
        self.repo.mkdir(parents=True)
        self.accounts = self.root / "accounts.json"
        self.limits = self.root / "state" / "limits.json"
        self.env = dict(
            os.environ, HOME=str(self.home), STUB_ROOT=str(self.root),
            PATH=str(FIXTURES / "bin") + os.pathsep + os.environ.get("PATH", ""),
            EXPO_ACCOUNTS_FILE=str(self.accounts), EXPO_LIMITS_FILE=str(self.limits),
            EXPO_NOW=str(RESET - 1), STUB_LOGIN_STATUS="ok", STUB_AUTH_STATUS="ok",
            STUB_LOGIN_MISSING="", STUB_AUTH_MISSING="",
        )

    def run(self, *args, stdout="", stderr="", rc=0, diagnostic=None):
        call = subprocess.run(
            [sys.executable, str(SCRIPT), *args], env=self.env, cwd=self.root,
            capture_output=True, encoding="utf-8", timeout=40,
        )
        actual = (call.returncode, call.stdout, call.stderr)
        try:
            if diagnostic is None:
                equal(actual, (rc, stdout, stderr))
            else:
                equal(actual[:2], (rc, stdout))
                if diagnostic not in call.stderr:
                    raise AssertionError(f"expected diagnostic {diagnostic!r}, got {call.stderr!r}")
        except AssertionError as error:
            raise AssertionError(f"{self.name} {' '.join(args)}: {error}") from error

    def classify(self, verdict, *, log=None, stream=None, exit_code="1",
                 label=None, resets_at=None, diagnostic=None, worker=None):
        job = self.home / "job"
        job.mkdir()
        files = {
            "exit": exit_code, "job.log": log, "stream.jsonl": stream,
            "worker": worker if stream is None else "claude", "account": label,
        }
        for name, value in files.items():
            if value is not None:
                (job / name).write_text(value, encoding="utf-8")
        stdout = verdict + "\n"
        if resets_at is not None:
            stdout += f"resets_at={resets_at}\n"
        self.run("classify", "--job", "~/job", stdout=stdout, diagnostic=diagnostic)

    def select(self, *args, worker="codex", command="pick", repo="~/repo", **expected):
        self.run(command, "--worker", worker, "--repo", repo, *args, **expected)


def pattern(name):
    return (FIXTURES / "patterns" / (name + ".log")).read_text(encoding="utf-8")


def stream(name):
    return (FIXTURES / "claude" / (name + ".jsonl")).read_text(encoding="utf-8")


def classify_cases(base):
    line = pattern("hit-curly")
    switched = "Automatically switched to … due to usage limits.\n"
    codex = {
        "codex-success-with-limit-text": ("ok", "0", line),
        "codex-echoed-ticket": ("fail", "1", line + "progress\n" * 20),
        "codex-limit-on-last-line": ("limit", "1", "progress\n" * 19 + line),
        "codex-limit-then-blank-lines": ("limit", "1", line + "\n  \n"),
        "codex-limit-error-prefix": ("limit", "1", "ERROR: " + line),
        "codex-quoted-limit-then-error": (
            "fail", "1",
            "exec: cat patterns/hit-curly.log\n" + line
            + "ERROR: stream disconnected before completion\n",
        ),
        "codex-quoted-limit-then-auth": ("auth", "1", line + "HTTP 401\n"),
        "codex-auto-switch-success": ("ok", "0", switched),
        "codex-auto-switch-failure": ("fail", "1", switched),
        "codex-missing-exit": ("fail", None, line),
        "codex-invalid-exit": ("fail", "missing", line),
        "codex-empty-log": ("fail", "1", ""),
        "codex-missing-log": ("fail", "0", None),
        "codex-not-logged-in": ("auth", "1", "Error: Not logged in\n"),
        "codex-401": ("auth", "1", "HTTP 401\n"),
        "codex-401-unauthorized": ("auth", "1", "401 Unauthorized\n"),
        "codex-401-test-failure": ("fail", "1", "FAIL tests/example.py:401: AssertionError\n"),
        "codex-401-line-number": ("fail", "1", "line 401\n"),
        "codex-quoted-401-then-error": (
            "fail", "1", "FAILED tests/test_api.py: expected status 401 for anonymous request\n"
            + "ERROR: stream disconnected before completion\n",
        ),
        "codex-limit-before-auth": ("limit", "1", "HTTP 401\n" + line),
    }
    for name, (verdict, exit_code, log) in codex.items():
        Case(base, name).classify(verdict, exit_code=exit_code, log=log)

    rejected = stream("limit")
    denied = stream("denied")
    clean = stream("ok")
    case = Case(base, "claude-limit")
    case.classify("limit", stream=rejected, label="work", resets_at=RESET)
    equal(json.loads(case.limits.read_text()), {"work": RESET})

    case = Case(base, "claude-limit-merges")
    case.limits.parent.mkdir()
    case.limits.write_text('{"other": 1, "work": 2}')
    case.classify("limit", stream=rejected, label="work", resets_at=RESET)
    equal(json.loads(case.limits.read_text()), {"other": 1, "work": RESET})

    case = Case(base, "claude-limit-replaces-invalid")
    case.limits.parent.mkdir()
    case.limits.write_text("{")
    case.classify("limit", stream=rejected, label="work", resets_at=RESET,
                  diagnostic="warning: ignoring limits file")
    equal(json.loads(case.limits.read_text()), {"work": RESET})

    case = Case(base, "claude-limit-without-account")
    case.classify("limit", stream=rejected, resets_at=RESET)
    equal(case.limits.exists(), False)

    case = Case(base, "claude-limit-without-integer-reset")
    no_integer_reset = rejected.replace(f'"resetsAt": {RESET}', '"resetsAt": true')
    case.classify("limit", stream=no_integer_reset, label="work")
    equal(case.limits.exists(), False)

    assistant_text = (
        '{"type":"assistant","message":{"content":[{"type":"text",'
        '"text":"You’ve hit your usage limit."}]}}\n'
        '{"type":"result","is_error":true}\n'
    )
    claude_limit_text = assistant_text.replace(
        "You’ve hit your usage limit.", "You've hit your weekly limit · resets 4pm (Europe/Prague)"
    )
    claude = {
        "claude-denied": ("denied", "0", denied),
        "claude-success": ("ok", "0", clean),
        "claude-blank-lines": ("ok", "0", "\n" + clean + "\n  \n"),
        "claude-rejected-exit-zero": ("fail", "0", rejected),
        "claude-limit-only-in-text": ("fail", "1", assistant_text),
        "claude-weekly-limit-only-in-text": ("fail", "1", claude_limit_text),
        "claude-bad-json": ("fail", "1", "broken json\n" + rejected),
        "claude-non-object": ("fail", "1", "[]\n" + rejected),
        "claude-missing-result": ("fail", "1", "".join(rejected.splitlines(keepends=True)[:-1])),
        "claude-event-after-result": ("fail", "1", rejected + '{"type":"assistant"}\n'),
        "claude-rejected-without-error": ("fail", "1", rejected.replace('"is_error": true', '"is_error": false')),
        "claude-missing-exit": ("fail", None, rejected),
    }
    for name, (verdict, exit_code, events) in claude.items():
        Case(base, name).classify(verdict, exit_code=exit_code, stream=events)

    for status, verdict in (("missing", "auth"), ("missing-nonzero", "auth"), ("ok", "fail")):
        case = Case(base, "claude-auth-" + status)
        (case.home / "claude-work").mkdir()
        case.accounts.write_text(json.dumps({
            "claude": [{"label": "work", "config_dir": "~/claude-work", "model": "haiku"}],
        }))
        case.env["STUB_AUTH_STATUS"] = status
        case.classify(verdict, stream=assistant_text, label="work")

    Case(base, "claude-auth-unknown-label").classify("fail", stream=assistant_text, label="work")
    case = Case(base, "classify-usage")
    case.run("classify", "--job", "~/absent", rc=2, diagnostic="job directory does not exist")
    case.run("classify", rc=2, diagnostic="--job")


def pick_cases(base):
    case = Case(base, "codex-pick")
    first = case.home / "first"
    second = case.home / "second"
    first.mkdir()
    second.mkdir()
    for directory in (first, second):
        (directory / "expo.config.toml").touch()
    case.accounts.write_text(json.dumps({
        "codex": [
            {"label": "first", "home": "~/first", "repos": ["~/rep?"]},
            {"label": "second", "home": "~/second"},
        ],
    }))
    alias = case.home / "alias"
    alias.symlink_to(case.repo, target_is_directory=True)
    case.select(repo="~/alias", stdout=f"first\t{first}\n")
    case.select("--after", "first", stdout=f"second\t{second}\n")
    case.select("--after", "first", "--after", "second", rc=3,
                stderr="first: already tried\nsecond: already tried\n")
    case.select(repo="~/outside", stdout=f"second\t{second}\n")
    case.select("--after", "second", repo="~/outside", rc=3,
                stderr="first: repos filter does not match\nsecond: already tried\n")
    case.select(command="list", stdout="first\teligible\tok\nsecond\teligible\tok\n")
    profile = first / "expo.config.toml"
    profile.unlink()
    case.select("--after", "second", rc=3,
                stderr=f"first: missing profile: {profile}\nsecond: already tried\n")
    case.select(command="list", stdout=f"first\tineligible\tmissing profile: {profile}\n"
                "second\teligible\tok\n")
    case.env["STUB_LOGIN_STATUS"] = "missing"
    case.select(rc=3, stderr=f"first: missing profile: {profile}\n"
                "second: codex login status exited 1\n")

    # The stubs answer per directory, so probing the wrong home cannot pass.
    case = Case(base, "codex-pick-per-home")
    for name in ("first", "second"):
        (case.home / name).mkdir()
        (case.home / name / "expo.config.toml").touch()
    case.accounts.write_text(json.dumps({
        "codex": [{"label": "first", "home": "~/first"}, {"label": "second", "home": "~/second"}],
    }))
    case.env["STUB_LOGIN_MISSING"] = str(case.home / "first")
    case.select(stdout=f"second\t{case.home / 'second'}\n")
    case.select(command="list", stdout="first\tineligible\tcodex login status exited 1\n"
                "second\teligible\tok\n")
    case.env["STUB_LOGIN_MISSING"] = str(case.home / "second")
    case.select(stdout=f"first\t{case.home / 'first'}\n")

    case = Case(base, "claude-pick-per-dir")
    for name in ("work", "backup"):
        (case.home / name).mkdir()
    case.accounts.write_text(json.dumps({
        "claude": [
            {"label": "work", "config_dir": "~/work", "model": "sonnet"},
            {"label": "backup", "config_dir": "~/backup", "model": "haiku"},
        ],
    }))
    case.env["STUB_AUTH_MISSING"] = str(case.home / "work")
    case.select(worker="claude", stdout=f"backup\t{case.home / 'backup'}\thaiku\n")
    case.select(worker="claude", command="list",
                stdout="work\tineligible\tclaude auth status reports loggedIn false\n"
                "backup\teligible\tok\n")

    case = Case(base, "implicit-login")
    default = case.home / ".codex"
    default.mkdir()
    (default / "expo.config.toml").touch()
    case.env["EXPO_ACCOUNTS_FILE"] = "~/accounts.json"
    case.select(stdout=f"default\t{default}\n")
    case.select(worker="claude", rc=3)
    case.select(worker="claude", command="list")
    (case.home / "accounts.json").write_text("{}")
    case.select(rc=3)
    case.select(command="list")

    invalid = {
        "broken-json": ("{", "Expecting property name"),
        "wrong-root-type": ("[]", "expected an object"),
        "unknown-worker": ('{"worker":[]}', "unknown top-level key 'worker'"),
        "wrong-worker-type": ('{"codex":{}}', "codex must be a list"),
        "wrong-entry-type": ('{"codex":[1]}', "codex[0] must be an object"),
        "unknown-entry-key": ('{"codex":[{"label":"x","home":"x","extra":0}]}', "unknown key 'extra'"),
        "missing-label": ('{"codex":[{"home":"x"}]}', "missing 'label'"),
        "missing-home": ('{"codex":[{"label":"x"}]}', "missing 'home'"),
        "missing-config-dir": ('{"claude":[{"label":"x","model":"sonnet"}]}', "missing 'config_dir'"),
        "missing-model": ('{"claude":[{"label":"x","config_dir":"x"}]}', "missing 'model'"),
        "wrong-home-type": ('{"codex":[{"label":"x","home":1}]}', "home must be a string"),
        "wrong-repos-type": ('{"codex":[{"label":"x","home":"x","repos":[1]}]}', "repos must be a list of strings"),
        "duplicate-repos-key": (
            '{"codex":[{"label":"x","home":"x","repos":["/nowhere/*"],"repos":["*"]}]}',
            "duplicate key 'repos'",
        ),
        "label-with-tab": ('{"codex":[{"label":"a\\tb","home":"x"}]}', "must not contain tabs or line breaks"),
        "home-with-newline": ('{"codex":[{"label":"x","home":"a\\nb"}]}', "must not contain tabs or line breaks"),
        "duplicate-label": (
            '{"codex":[{"label":"x","home":"x"}],'
            '"claude":[{"label":"x","config_dir":"x","model":"sonnet"}]}',
            "duplicate label 'x'",
        ),
    }
    for name, (data, error) in invalid.items():
        case = Case(base, name)
        case.accounts.write_text(data)
        case.select(rc=2, diagnostic=error)
        case.select(command="list", rc=2, diagnostic=error)

    case = Case(base, "claude-pick")
    work = case.home / "work"
    backup = case.home / "backup"
    work.mkdir()
    backup.mkdir()
    case.accounts.write_text(json.dumps({
        "claude": [
            {"label": "work", "config_dir": "~/work", "model": "sonnet"},
            {"label": "backup", "config_dir": "~/backup", "model": "haiku"},
        ],
    }))
    case.limits.parent.mkdir()
    case.limits.write_text(json.dumps({"work": RESET}))
    case.select(worker="claude", stdout=f"backup\t{backup}\thaiku\n")
    case.select("--after", "backup", worker="claude", rc=3,
                stderr=f"work: cooldown until {RESET}\nbackup: already tried\n")
    case.select(worker="claude", command="list",
                stdout=f"work\tineligible\tcooldown until {RESET}\nbackup\teligible\tok\n")
    case.env["EXPO_NOW"] = str(RESET)
    case.select(worker="claude", stdout=f"work\t{work}\tsonnet\n")
    case.env["EXPO_NOW"] = str(RESET + 1)
    case.select(worker="claude", stdout=f"work\t{work}\tsonnet\n")
    case.limits.write_text("invalid json")
    case.select(worker="claude", stdout=f"work\t{work}\tsonnet\n",
                diagnostic="warning: ignoring limits file")
    case.limits.unlink()
    case.env["STUB_AUTH_STATUS"] = "missing"
    case.select("--after", "backup", worker="claude", rc=3,
                stderr="work: claude auth status reports loggedIn false\nbackup: already tried\n")
    case.env["STUB_AUTH_STATUS"] = "missing-nonzero"
    case.select("--after", "backup", worker="claude", rc=3,
                stderr="work: claude auth status exited 1\nbackup: already tried\n")
    case.env["STUB_AUTH_STATUS"] = "invalid"
    case.select("--after", "backup", worker="claude", rc=3,
                stderr="work: claude auth status did not report a boolean loggedIn\nbackup: already tried\n")
    backup.rmdir()
    case.select("--after", "work", worker="claude", rc=3,
                stderr=f"work: already tried\nbackup: directory does not exist: {backup}\n")

    case = Case(base, "claude-pick-api-key")
    (case.home / "work").mkdir()
    case.accounts.write_text(json.dumps({
        "claude": [{"label": "work", "config_dir": "~/work", "model": "sonnet"}],
    }))
    case.env["STUB_AUTH_STATUS"] = "api-key"
    case.select(worker="claude", rc=3,
                stderr="work: not a subscription login (authMethod api_key)\n")

    for name in ("ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN"):
        case = Case(base, f"claude-pick-inherited-{name}")
        work = case.home / "work"
        work.mkdir()
        case.accounts.write_text(json.dumps({
            "claude": [{"label": "work", "config_dir": "~/work", "model": "sonnet"}],
        }))
        case.env[name] = "fixture-not-a-key"
        case.select(worker="claude", stdout=f"work\t{work}\tsonnet\n")

    settings_cases = {
        "sandbox": ('{"sandbox":{}}', "sandbox"),
        "env": ('{"env":{}}', "env"),
        "apiKeyHelper": ('{"apiKeyHelper":null}', "apiKeyHelper"),
        "unparsable": ("{", "cannot parse settings"),
        "permissions": ('{"permissions":{"allow":["Write","Edit","Bash"]}}', None),
    }
    for scope in ("repo", "login"):
        for filename in ("settings.local.json", "settings.json"):
            for name, (contents, issue) in settings_cases.items():
                case = Case(base, f"claude-pick-{scope}-{filename}-{name}")
                work = case.home / "work"
                work.mkdir()
                case.accounts.write_text(json.dumps({
                    "claude": [{"label": "work", "config_dir": "~/work", "model": "sonnet"}],
                }))
                settings_dir = case.repo / ".claude" if scope == "repo" else work
                settings_dir.mkdir(exist_ok=True)
                path = settings_dir / filename
                path.write_text(contents, encoding="utf-8")
                if issue is None:
                    case.select(worker="claude", stdout=f"work\t{work}\tsonnet\n")
                else:
                    case.select(worker="claude", rc=3, stderr=(
                        f"work: {scope} settings can widen the worker sandbox: {path}: {issue}\n"
                    ))


def pattern_cases(base):
    actual = sorted(path.stem for path in (FIXTURES / "patterns").glob("*.log"))
    equal(actual, sorted(PATTERNS))
    # run_path compiles from source, so a stale __pycache__ cannot stand in for the script.
    limits = runpy.run_path(str(SCRIPT))["CODEX_LIMITS"]
    equal(len(limits), len(set(PATTERNS.values())))
    for name, index in PATTERNS.items():
        text = pattern(name)
        hits = [i for i, regex in enumerate(limits) if regex.search(text)]
        if hits != [index]:
            raise AssertionError(f"{name}: expected only pattern {index} to match, got {hits}")
        Case(base, name).classify("limit", log=text)


def main():
    group, directory = sys.argv[1:]
    path = str(FIXTURES / "bin") + os.pathsep + os.environ.get("PATH", "")
    try:
        for worker in ("codex", "claude"):
            if shutil.which(worker, path=path) != str(FIXTURES / "bin" / worker):
                raise AssertionError(f"{worker} fixture stub is missing from PATH")
        groups = {"classify": classify_cases, "pick": pick_cases, "patterns": pattern_cases}
        groups[group](Path(directory).resolve())
    except (AssertionError, OSError, subprocess.TimeoutExpired) as error:
        print(error, file=sys.stderr)
        return 1
    print(f"verified {group}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
