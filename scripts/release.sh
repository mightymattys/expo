#!/usr/bin/env bash
# Release expo without letting a same-version installer update become a no-op.
set -u

err() { printf '%s\n' "$1" >&2; }
ok() { printf '%s\n' "$1"; }
warn() { printf 'warn %s\n' "$1"; }

publish_github_release() { # version
  # The fork went fifteen versions without a single tag because this was a manual
  # step nobody remembered. Never fatal: the release itself already shipped by the
  # time we get here, and a missing tag is not worth failing a completed release.
  command -v gh >/dev/null 2>&1 || { warn "gh not installed - no GitHub release for v$1"; return 0; }
  # Never gh's {owner}/{repo} placeholder: on a fork it resolves to the UPSTREAM repo
  # (verified - it pointed at tomascupr/sous-chef here), so a release would be aimed at
  # somebody else's project. The origin remote is the only correct target.
  slug=$(git remote get-url origin 2>/dev/null | sed -E 's#^(git@github\.com:|https://github\.com/)##; s#\.git$##')
  case $slug in
    */*) ;;
    *) warn "cannot derive owner/repo from origin - no GitHub release for v$1"; return 0 ;;
  esac
  if gh api "repos/$slug/releases/tags/v$1" >/dev/null 2>&1; then
    ok "GitHub release v$1 already exists"
    return 0
  fi
  notes=$(sed -n "/^## $1 /,/^## /p" CHANGELOG.md | sed '$d' | tail -n +2)
  [ -n "$notes" ] || notes="See CHANGELOG.md."
  # `gh release create` reports a misleading "workflow scope may be required" here
  # even with a token that has it; the REST call is what actually works.
  if gh api "repos/$slug/releases" -X POST \
      -f tag_name="v$1" -f target_commitish=main \
      -f name="v$1" -f body="$notes" >/dev/null 2>&1; then
    ok "published GitHub release v$1"
  else
    warn "could not publish GitHub release v$1 - the code release itself is unaffected"
  fi
}

if [ "$#" -ne 2 ]; then
  err 'usage: scripts/release.sh <patch|minor> "<commit message>"'
  exit 1
fi

kind=$1
message=$2
case $kind in
  patch|minor) ;;
  *) err "release kind must be patch or minor"; exit 1 ;;
esac

cd "$(dirname "$0")/.." || { err "cannot find repo root"; exit 1; }

branch=$(git branch --show-current 2>/dev/null || true)

if ! git fetch origin main:refs/remotes/origin/main; then
  err "cannot fetch origin/main"
  exit 1
fi
if ! behind=$(git rev-list --count HEAD..origin/main 2>/dev/null); then
  err "cannot compare HEAD to origin/main"
  exit 1
fi
if [ "$behind" -ne 0 ]; then
  err "HEAD is behind origin/main - pull/rebase first"
  exit 1
fi
# Off main - usually a worktree, because main is checked out somewhere else - the
# release must be exactly what main already holds: HEAD at origin/main, or origin/main
# plus the one release commit a resumed run is pushing. Anything more would reach main
# without ever having been on it.
if [ "$branch" != main ]; then
  if ! off_ahead=$(git rev-list --count origin/main..HEAD 2>/dev/null); then
    err "cannot compare HEAD to origin/main"
    exit 1
  fi
  if [ "$off_ahead" -gt 1 ] || { [ "$off_ahead" -eq 1 ] &&
      ! git show --format= --name-only HEAD | grep -qx '.claude-plugin/plugin.json'; }; then
    err "not on main, and HEAD carries commits origin/main lacks - release from main or from a checkout of origin/main"
    exit 1
  fi
fi

installed_user_sha() { # installed_plugins.json
  python3 - "$1" <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as source:
        entries = json.load(source)["plugins"]["expo@expo"]
except (OSError, KeyError, TypeError, json.JSONDecodeError) as exc:
    raise SystemExit(f"cannot read installed expo@expo entries: {exc}")

for entry in entries:
    if isinstance(entry, dict) and entry.get("scope") == "user":
        try:
            print(entry["gitCommitSha"])
        except KeyError:
            raise SystemExit("user-scope expo@expo entry has no gitCommitSha")
        break
else:
    raise SystemExit("no user-scope expo@expo entry in installed_plugins.json")
PY
}

dirty=$(git status --porcelain 2>/dev/null) || { err "cannot read git status"; exit 1; }
ahead=$(git rev-list --count origin/main..HEAD 2>/dev/null) || {
  err "cannot compare HEAD to origin/main"
  exit 1
}
claude_present=false
if command -v claude >/dev/null 2>&1; then
  claude_present=true
fi

resume_push=false
resume_refresh=false
if [ -z "$dirty" ] && [ "$ahead" -ne 0 ] &&
  git show --format= --name-only HEAD | grep -qx '.claude-plugin/plugin.json'; then
  ok "resuming: pushing existing release commit"
  resume_push=true
# Only a release commit can be resumed: a merged feature commit also leaves the
# install behind HEAD, and refreshing it would report a release that never happened.
elif [ -z "$dirty" ] && [ "$ahead" -eq 0 ] && [ "$claude_present" = true ] &&
  git show --format= --name-only HEAD | grep -qx '.claude-plugin/plugin.json'; then
  expected_sha=$(git rev-parse HEAD) || { err "cannot read HEAD"; exit 1; }
  install_file="$HOME/.claude/plugins/installed_plugins.json"
  installed_sha=$(installed_user_sha "$install_file" 2>/dev/null || true)
  if [ -n "$installed_sha" ] && [ "$installed_sha" != "$expected_sha" ]; then
    ok "resuming: refreshing install"
    resume_refresh=true
  fi
fi

if [ -z "$dirty" ] && [ "$ahead" -eq 0 ] && [ "$resume_refresh" = false ]; then
  err "nothing to release"
  exit 1
fi

if [ "$resume_push" = false ] && [ "$resume_refresh" = false ]; then
  plugin_backup=$(mktemp) || { err "cannot create backup file"; exit 1; }
  cp .claude-plugin/plugin.json "$plugin_backup" || {
    err "cannot capture plugin version before bump"
    exit 1
  }
  changelog_backup=$(mktemp) || { err "cannot create changelog backup file"; exit 1; }
  cp CHANGELOG.md "$changelog_backup" || {
    err "cannot capture changelog before stamp"
    exit 1
  }
  bump_in_progress=true
  restore_bump() {
    cp "$plugin_backup" .claude-plugin/plugin.json ||
      err "cannot restore plugin version after failed bump"
    cp "$changelog_backup" CHANGELOG.md ||
      err "cannot restore changelog after failed bump"
  }
  release_exit() {
    status=$?
    if [ "$status" -ne 0 ] && [ "$bump_in_progress" = true ]; then
      restore_bump
    fi
    exit "$status"
  }
  trap release_exit EXIT

  if ! versions=$(python3 - "$kind" 2>/dev/null <<'PY'
import json
import sys

path = ".claude-plugin/plugin.json"
kind = sys.argv[1]
try:
    with open(path, encoding="utf-8") as source:
        plugin = json.load(source)
    major, minor, patch = map(int, plugin["version"].split("."))
except (OSError, KeyError, ValueError) as exc:
    raise SystemExit(f"invalid plugin version: {exc}")

if kind == "patch":
    patch += 1
else:
    minor += 1
    patch = 0

old = plugin["version"]
plugin["version"] = f"{major}.{minor}.{patch}"
with open(path, "w", encoding="utf-8") as target:
    json.dump(plugin, target, indent=2, ensure_ascii=False)
    target.write("\n")
print(f"{old} -> {plugin['version']}")
PY
  ); then
    err "could not bump plugin version"
    exit 1
  fi
  ok "$versions"

  # Stamp the changelog in the release commit. 0.7.9 and 0.7.10 both shipped with
  # their entry still titled "Unreleased" because this was a manual step; a release
  # with no entry at all is now refused outright.
  if ! bumped=$(python3 -c 'import json; print(json.load(open(".claude-plugin/plugin.json"))["version"])'); then
    err "cannot read bumped version"
    exit 1
  fi
  if ! stamped=$(python3 scripts/stamp-changelog.py "$bumped" CHANGELOG.md); then
    err "could not stamp CHANGELOG.md"
    exit 1
  fi
  ok "changelog: $stamped"

  # Check AFTER stamping, on exactly what ships. 0.25.0 passed a pre-bump check, then
  # the stamp renamed Unreleased and left docs links to #unreleased dangling on main.
  # A failure exits non-zero, so release_exit restores the bump - no double-bump on rerun.
  if ! bash scripts/check.sh; then
    err "full check failed on the stamped release"
    exit 1
  fi

  if ! git add -A; then
    err "git add failed"
    exit 1
  fi
  # No model name by default: a hardcoded one had to be rewritten in two consecutive
  # releases as the head chef changed. EXPO_CO_AUTHOR names one when it matters.
  if ! git commit -m "$message"$'\n\n'"Co-Authored-By: ${EXPO_CO_AUTHOR:-Claude} <noreply@anthropic.com>"; then
    err "git commit failed"
    exit 1
  fi
  bump_in_progress=false
fi

if [ "$resume_refresh" = false ] && ! git push origin HEAD:main; then
  err "git push failed"
  exit 1
fi

if ! version=$(python3 -c 'import json; print(json.load(open(".claude-plugin/plugin.json"))["version"])' 2>/dev/null); then
  err "cannot read released version"
  exit 1
fi
if [ "$claude_present" = false ]; then
  printf '%s\n' "warn claude CLI not installed - skipping local install refresh and verification"
  publish_github_release "$version"
  ok "released $version at $(git rev-parse --short HEAD) (local install verification skipped)"
  exit 0
fi

if ! claude plugin marketplace update expo; then
  err "plugin marketplace update failed"
  exit 1
fi
if ! claude plugin update expo@expo; then
  err "plugin update failed"
  exit 1
fi

expected_sha=$(git rev-parse HEAD) || { err "cannot read HEAD"; exit 1; }
install_file="$HOME/.claude/plugins/installed_plugins.json"
if ! installed_sha=$(installed_user_sha "$install_file"); then
  err "cannot read installed expo@expo user-scope gitCommitSha"
  exit 1
fi

if [ "$installed_sha" != "$expected_sha" ]; then
  err "installed copy does not match HEAD"
  exit 1
fi

publish_github_release "$version"

ok "released $version at $(git rev-parse --short HEAD)"
