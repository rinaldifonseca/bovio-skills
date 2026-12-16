#!/usr/bin/env bash
# Tests what the code-writer hook reads from the JSON that Claude Code, Codex and Grok send: for
# each payload in hook_payloads/, hook_files.jq must print the edited files. Prints one line per
# case, then RESULT=OK or RESULT=FAIL, and exits 1 on a FAIL. Usage: test_hooks.sh
checks=$(cd "$(dirname "$0")" && pwd)
failures=

check() { # name passed detail
  if [ "$2" = 1 ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: $3"
    failures="$failures $1"
  fi
}

# One case per line: a payload, then the files hook_files.jq prints for it, in order. A payload
# alone means no file.
while read -r payload expected; do
  output=$(jq -r -f "$checks/hook_files.jq" < "$checks/hook_payloads/$payload" 2>&1)
  code=$?
  files=$(tr '\n' ' ' <<< "$output")
  passed=0
  [ "$code" -eq 0 ] && [ "${files% }" = "$expected" ] && passed=1
  check "$payload" "$passed" "exit $code, got: ${files% }"
done <<'CASES'
claude_edit.json /repo/lib/a.ex
claude_bash.json /repo/lib/b.ex
claude_bash_many.json
codex_apply_patch.json /repo/lib/c.ex /repo/test/c_test.exs /repo/lib/old.ex /repo/lib/new.ex /other/lib/e.ex
codex_bash.json
grok_search_replace.json /repo/lib/d.ex
grok_search_replace_absolute.json /other/lib/d.ex
grok_write.json /repo/lib/f.ex
grok_hashline_edit.json /repo/lib/g.ex
grok_run_terminal_command.json
CASES

if [ -n "$failures" ]; then
  echo "RESULT=FAIL$failures"
  exit 1
fi
echo "RESULT=OK"
