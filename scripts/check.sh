#!/usr/bin/env bash
#
# Checks the marketplace and the bovio plugin before a commit, and in CI.
# Prints one FINDING= line per problem, then CHECK=OK, or CHECK=FAIL and exits 1:
#
# - `claude plugin validate` errors and warnings, for the marketplace and for the plugin.
#   The only warning we accept is "no version": without a version, Claude Code uses the
#   git commit SHA, so every push is an update;
# - a path of one machine in a shipped file: /Users/, ~/.claude/, $HOME/.claude/, orca/.
#   A skill finds its own files with ${CLAUDE_SKILL_DIR}, and another checkout with an
#   env var that has a default;
# - Codex installs the plugin from this folder and lists the bovio:code-writer skill;
# - the code-writer hook reads the files from the JSON of each agent (test_hooks.sh).
#
#   scripts/check.sh

set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLUGIN="plugins/bovio"
MACHINE_PATH='/Users/|~/\.claude/|\$HOME/\.claude/|\$\{HOME\}/\.claude/|orca/'
findings=0

finding() {
  echo "FINDING=$1"
  findings=$((findings + 1))
}

validate() {
  claude plugin validate "$1" --json 2>&1 | python3 -c '
import json, sys

text = sys.stdin.read()
try:
    report = json.loads(text)
except ValueError:
    print("validate did not return JSON: " + text.strip().replace("\n", " ")[:300])
    sys.exit()

root = sys.argv[1] + "/"

def problems(part):
    where = (part.get("file") or "").replace(root, "")
    for kind in ("errors", "warnings"):
        for item in part.get(kind) or []:
            if kind == "warnings" and item.get("path", "").endswith("version"):
                continue
            print(kind[:-1] + " " + where + " " + item.get("path", "") + ": " + item.get("message", ""))

problems(report.get("manifest") or {})
for part in report.get("contents") or []:
    problems(part)
' "$ROOT"
}

cd "$ROOT" || exit 1

if ! command -v claude >/dev/null; then
  finding "the claude CLI is not installed: npm install -g @anthropic-ai/claude-code"
else
  for target in . "$PLUGIN"; do
    while IFS= read -r problem; do
      [ -n "$problem" ] && finding "validate $target: $problem"
    done < <(validate "$target")
  done
fi

# What git would ship: the tracked files and the new ones it does not ignore.
files="$(git ls-files --cached --others --exclude-standard "$PLUGIN")"

if [ -n "$files" ]; then
  while IFS= read -r hit; do
    [ -n "$hit" ] && finding "machine path: $(printf '%s' "$hit" | cut -c1-160)"
  done < <(printf '%s\n' "$files" | tr '\n' '\0' | xargs -0 grep -nIE "$MACHINE_PATH" 2>/dev/null)
fi

# Codex copies the plugin into CODEX_HOME at install. A throwaway CODEX_HOME tests this folder and
# leaves the user's Codex as it was.
run_codex() {
  if command -v codex >/dev/null; then
    CODEX_HOME="$codex_home" codex "$@"
  else
    CODEX_HOME="$codex_home" npx -y @openai/codex "$@"
  fi
}

if ! command -v codex >/dev/null && ! command -v npx >/dev/null; then
  finding "the codex CLI is not installed: npm install -g @openai/codex"
else
  codex_home="$(mktemp -d)"
  if ! output="$(run_codex plugin marketplace add "$ROOT" 2>&1 &&
    run_codex plugin add bovio@bovio-skills 2>&1)"; then
    finding "codex plugin install: $(printf '%s' "$output" | tr '\n' ' ' | cut -c1-300)"
  elif ! run_codex debug prompt-input 2>/dev/null | grep -q 'bovio:code-writer:'; then
    finding "codex does not list the bovio:code-writer skill"
  fi
  rm -rf "$codex_home"
fi

if ! output="$("$PLUGIN/skills/code-writer/checks/test_hooks.sh" 2>&1)"; then
  finding "test_hooks.sh: $(printf '%s\n' "$output" | grep -v '^ok ' | tr '\n' ' ' | cut -c1-300)"
fi

if ! python3 -IB "$PLUGIN/skills/code-writer/checks/test_codex_shell.py"; then
  finding "Codex shell edit regression"
fi

if [ "$findings" -eq 0 ]; then
  echo "CHECK=OK"
else
  echo "CHECK=FAIL ($findings findings)"
  exit 1
fi
