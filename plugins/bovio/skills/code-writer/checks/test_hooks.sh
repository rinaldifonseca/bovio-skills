#!/usr/bin/env bash
# Tests the code-writer hooks on the JSON that Claude Code, Codex and Grok send: for each payload
# in hook_payloads/, hook_files.jq must print the edited files, and session_start.sh must print its
# line only in a BoVio project. Prints one line per case, then RESULT=OK or RESULT=FAIL, and exits 1
# on a FAIL. Usage: test_hooks.sh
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

tmp=$(mktemp -d)
mkdir "$tmp/bovio" "$tmp/empty"
git -C "$tmp/bovio" init -q
git -C "$tmp/bovio" remote add origin git@github.com:viodotcom/example.git
echo '  "credo": {:hex, :credo, "1.7.12"},' > "$tmp/bovio/mix.lock"

# One case per line: the folder of cwd in the event (- for an empty cwd), and yes when the line
# must show. The hook starts in the empty folder. An empty cwd made the project walk run forever,
# so that case must end too.
while read -r name shown; do
  cwd=$tmp/$name
  [ "$name" = - ] && cwd=
  output=$(cd "$tmp/empty" && "$checks/session_start.sh" <<< "{\"cwd\": \"$cwd\"}" 2>&1)
  passed=0
  if [ "$shown" = yes ]; then
    jq -e '.hookSpecificOutput.additionalContext | contains("bovio:code-writer")' <<< "$output" \
      > /dev/null 2>&1 && passed=1
  else
    [ -z "$output" ] && passed=1
  fi
  check "session_start.sh, cwd $name" "$passed" "got: $output"
done <<'CASES'
bovio yes
empty no
- no
CASES
rm -rf "$tmp"

if [ -n "$failures" ]; then
  echo "RESULT=FAIL$failures"
  exit 1
fi
echo "RESULT=OK"
