#!/usr/bin/env bash
# SessionStart hook: in a BoVio project, tells the model to read the bovio:code-writer skill. Codex
# 0.176 and later do not show skill descriptions to the model, so without this line Codex does not
# pick the skill for an Elixir change. Claude Code and Codex read the JSON below. Grok ignores it,
# and shows the skill description. Usage: the hook JSON on stdin.

# With no jq or no cwd, bovio_project.sh tests the current folder, where the agent starts the hook.
cwd=
command -v jq > /dev/null && cwd=$(jq -r '.cwd // empty' 2> /dev/null)
"$(dirname "$0")/bovio_project.sh" "$cwd" > /dev/null || exit 0
echo '{"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": "This is a BoVio Elixir project. Before you plan, write or change Elixir code or tests here, read the bovio:code-writer skill and follow it."}}'
