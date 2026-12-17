#!/usr/bin/env bash
# Formats an Elixir file and checks it against the code-writer rules, on the lines changed since
# BASE (HEAD by default). Usage: check_file.sh FILE [BASE], or as a PostToolUse hook of Claude
# Code, Codex or Grok, which sends the hook JSON on stdin. Exit 2 sends the findings to the model.

if [ -z "$1" ]; then
  # Codex shows the stderr of exit 2 in place of the apply_patch result, so the model can think
  # the patch failed and apply it again.
  saved="Your edit is saved. Do not apply it again. Fix the problems above."
  # Without jq the hook reads no file, and the agent takes the silence for a clean edit.
  if ! command -v jq > /dev/null; then
    echo "code-writer checks did not run: jq is not installed. Ask the user to install jq." >&2
    echo "$saved" >&2
    exit 2
  fi
  changed_files=$(jq -r -f "$(dirname "$0")/hook_files.jq")
  status=0
  notes=
  while IFS= read -r changed; do
    [ -f "$changed" ] || continue
    note=$(CODE_WRITER_HOOK=1 "$0" "$changed")
    code=$?
    [ -n "$note" ] && notes="$notes$note"$'\n'
    [ "$code" -gt "$status" ] && status=$code
  done <<< "$changed_files"
  # The hook runs after each edit of a batch, so it can report a finding of an in-between state.
  # When a later edit makes that file clean, say so: silence leaves the agent acting on the old
  # finding. The agent reads stdout JSON on exit 0, and stderr on exit 2.
  if [ -n "$notes" ] && [ "$status" -eq 2 ]; then
    echo "$notes" >&2
  elif [ -n "$notes" ]; then
    jq -n --arg text "$notes" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $text}}'
  fi
  [ "$status" -eq 2 ] && echo "$saved" >&2
  exit "$status"
fi

# A Codex shell edit supplies the file as it was before the command. Check without writing
# to the working tree, where a developer or another command may also be editing it.
before=
if [ "$1" = --check-only ]; then
  before=$2
  shift 2
fi
file=$1
base=${2:-HEAD}
case "$file" in
  /*) ;;
  *) file=$PWD/$file ;;
esac

case "$file" in
  *.ex | *.exs) ;;
  *) exit 0 ;;
esac

project=$("$(dirname "$0")/bovio_project.sh" "$(dirname "$file")") || exit 0
# CommonLogger and the OtherApp checks know the umbrella apps and the logger of the BoVio API, so
# they run only there. Credo matches each name as a regex on the check modules.
api_only="--ignore-checks CommonLogger,OtherApp"
[ -d "$project/apps/core/lib/core" ] && api_only=

cache=${XDG_CACHE_HOME:-$HOME/.cache}/code-writer-checks
off=$cache/off
# The Codex sandbox can read the cache folder but not write it, and `mkdir -p` passes on a folder
# that exists, so the test is a real write. build.sh and warm.py follow XDG_CACHE_HOME. The warm
# VM stays off: in $TMPDIR its socket path is too long on macOS, and on Linux the sandbox blocks
# Unix sockets.
writable=1
if ! { mkdir -p "$cache" && touch "$cache/hook.log"; } 2> /dev/null; then
  export XDG_CACHE_HOME=${TMPDIR:-/tmp} CODE_WRITER_WARM=0
  cache=$XDG_CACHE_HOME/code-writer-checks
  { mkdir -p "$cache" && touch "$cache/hook.log"; } 2> /dev/null || writable=
fi
checks=$(cd "$(dirname "$0")" && pwd)

# One line per run in hook.log: time, file, findings sent to Claude, seconds spent, and where the
# seconds went: the 1-minute load average of the machine at the start, and the seconds of build.sh,
# of format and Credo, and of the Credo run on the base (- when the step did not run), and warm=1
# when a warm VM ran the check (see run_checks). Alone, a new VM takes about 3s. With many agents
# at once it took 40s, and the load tells the two apart.
# When the hook sends findings for a file, a mark in pending/ keeps the commit they were checked
# against. When the file is clean again on the same commit, within 2 hours, the hook prints a note
# for the agent on stdout. Only the hook sets the mark, because check_changes.sh may check against
# an older base. After a commit the findings may sit in committed lines the hook no longer sees, so
# a mark of another commit goes without a note.
load=$(sysctl -n vm.loadavg 2> /dev/null | awk '{ print $2 }')
build_seconds=- mix_seconds=- head_seconds=- warm=-
pending=$cache/pending/$(printf '%s' "$file" | shasum | cut -c1-16)
finish() {
  if [ -n "${format_issue:-}" ]; then
    echo "$format_issue" >&2
    [ "$1" = 0 ] && set -- 1 2
  fi
  # Past 1 MB the log becomes hook.log.1, in place of the older one, so it never grows without end.
  # Marks older than 2 hours give no note anymore, so they go too.
  if [ -n "$(find "$cache/hook.log" -size +1024k 2> /dev/null)" ]; then
    mv -f "$cache/hook.log" "$cache/hook.log.1" 2> /dev/null
    find "$cache/pending" -type f -mmin +120 -exec rm -f {} + 2> /dev/null
  fi
  # 2> comes first, so a read-only folder does not add an error line to the agent's message.
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date +%FT%T)" "$file" "$1" "$SECONDS" \
    "load=${load:--} build=$build_seconds mix=$mix_seconds head=$head_seconds warm=$warm" \
    2> /dev/null >> "$cache/hook.log"
  # check_changes.sh counts these results for its last line.
  [ -n "${CODE_WRITER_RESULT:-}" ] && echo "$1" >> "$CODE_WRITER_RESULT"
  [ -n "$before" ] && exit "$2"
  case $1 in
    0)
      if [ -f "$pending" ]; then
        marked=$(find "$pending" -mmin -120)
        commit=$(cat "$pending")
        rm -f "$pending"
        [ -n "${CODE_WRITER_HOOK:-}" ] && [ -n "$marked" ] &&
          [ "$commit" = "$(git -C "$project" rev-parse HEAD 2> /dev/null)" ] &&
          echo "code-writer checks: $file is clean now on the lines changed since the last commit," \
            "so the findings sent before for those lines are fixed. Do not change code for them."
      fi
      ;;
    # Only exit 2 reaches the model, so only then is there a message to call fixed later.
    [1-9]* | no-parse)
      if [ -n "${CODE_WRITER_HOOK:-}" ] && [ "$2" = 2 ]; then
        mkdir -p "$cache/pending"
        git -C "$project" rev-parse HEAD > "$pending" 2> /dev/null
      fi
      ;;
  esac
  exit "$2"
}

# When the checks cannot run, exit 2, so Claude Code sends the note to the model: with exit 0 or 1
# only the user sees it, and the agent takes the silence for a clean file.
not_checked() { # reason fix result
  {
    echo "code-writer checks did not run on $file: $1."
    echo "$2"
    echo "Until then nothing checks your edits. Only the user turns the checks off."
  } >&2
  finish "$3" 2
}

# The off file lists project folders, one per line, where the checks do not run. A sandbox that
# cannot write the cache folder can still read it.
grep -qxF "$project" "$off" 2> /dev/null && finish off 0

[ -n "$writable" ] ||
  not_checked "they cannot write a temporary file, so the folder is read-only" \
    "Run the checks where they can write, such as the workspace-write sandbox of Codex." read-only

# Mix 1.19 opens a local TCP socket, which the Codex sandbox blocks while network access is off.
blocked_socket() { # output
  grep -q 'failed to open a TCP socket.*:eperm' <<< "$1" &&
    not_checked "the sandbox blocks the local socket of Mix" "Ask the user to allow network access:
\`sandbox_workspace_write.network_access = true\` in the Codex config, or network access in the
Codex permissions profile. Then run $checks/check_changes.sh again." sandbox
}

# Jason defines its Decimal encoder only when Decimal is compiled before it, and Mix does not
# compile Jason again later. --include-children compiles every dep of Credo in order, with the
# optional ones the project has, such as Decimal.
compile_credo="MIX_ENV=test mix deps.compile credo --include-children"
recheck="then run $checks/check_changes.sh there for the files you changed."
[ -d "$project/deps/credo" ] ||
  not_checked "no deps" "Run \`mix deps.get && $compile_credo\` in $project, $recheck" no-deps

start=$SECONDS
build=$("$checks/build.sh" "$project" 2>&1)
built=$?
build_seconds=$((SECONDS - start))
case $built in
  0) read -r env ebin <<< "$(tail -n 1 <<< "$build")" ;;
  2) not_checked "no compiled Credo" "Run \`$compile_credo\` in $project, $recheck" no-build ;;
  *)
    blocked_socket "$build"
    not_checked "the checks did not compile" "$build
Report this error to the user." build-error
    ;;
esac

# Runs mix in the project with the checks loaded. build.sh says why --no-deps-check.
run_mix() {
  (cd "$project" && MIX_ENV=$env elixir -pa "$ebin" -S mix do loadpaths --no-deps-check + "$@" 2>&1)
}

# Runs `mix format FILE` (none for -) and then Credo with ARGS. warm.py runs them in a warm VM of
# the checkout, in about 0.2s. It has no result when that VM is not up yet or the check failed
# there, and then a new VM runs them, in about 3s.
run_checks() { # file_to_format credo_args...
  local format=$1
  shift
  python3 -I "$checks/warm.py" check "$project" "$env" "$ebin" "$format" "$@" 2> /dev/null && return
  if [ "$format" = - ]; then
    run_mix credo "$@"
  else
    run_mix format "$format" + credo "$@"
  fi
}

start=$SECONDS
format=$file
format_issue=
if [ -n "$before" ]; then
  format=-
  formatted=$(mktemp) || not_checked "no temporary file" "Check temporary storage." read-only
  # Use the real filename for formatter options. Keep stdout as bytes, including the last LF.
  (cd "$project" && MIX_ENV=$env elixir -pa "$ebin" -S mix do loadpaths --no-deps-check + \
    format --stdin-filename "$file" - < "$file") > "$formatted" 2> "$formatted.err"
  formatted_status=$?
  if [ "$formatted_status" != 0 ]; then
    formatting=$(cat "$formatted.err")
    rm -f "$formatted" "$formatted.err"
    blocked_socket "$formatting"
    not_checked "the formatter failed" "$formatting" format-error
  fi
  format_issue=$(python3 -I "$checks/codex_compare.py" format "$before" "$file" "$formatted")
  compared=$?
  rm -f "$formatted" "$formatted.err"
  [ "$compared" = 0 ] || not_checked "could not compare formatting" "$file" format-error
fi
output=$(run_checks "$format" --config-file "$checks/credo.exs" $api_only --format oneline --no-color \
  "$file")
exit_status=$?
mix_seconds=$((SECONDS - start))
warm=$(grep -c '^code-writer: warm$' <<< "$output")
blocked_socket "$output"

# A file caught between two edits of a batch, or with a merge conflict left, does not parse, and
# `mix format` stops on it. That is the agent's to fix, not a crash to report, and the mark makes
# the next clean run say so.
parse_error=$(grep -m1 -A1 -E \
  '^\*\* \((SyntaxError|TokenMissingError|MismatchedDelimiterError)\) ' <<< "$output")
if [[ "$parse_error" == *" ${file#"$project"/}:"[0-9]* ||
  "$parse_error" == *" $file:"[0-9]* ]]; then
  not_checked "it does not parse" "$parse_error
Fix the file. The hook checks it again after your next edit." no-parse
fi
# Credo also exits non-zero when it finds issues, 1 to 31, so a crash is found by its message.
# Credo exits with 128 or more when it stopped before it checked the file, and a signal that kills
# the VM gives 128 or more too. A credo.exs that does not parse gives 129 and only a `warning:`.
if grep -q '^\*\* (' <<< "$output"; then
  not_checked "they crashed" "$(grep -m1 -A1 '^\*\* (' <<< "$output")
Report this error to the user." credo-error
fi
if [ "$exit_status" -ge 128 ]; then
  not_checked "Credo stopped with exit status $exit_status" "$(grep -m1 -i 'halted\|error' <<< "$output")
Report this error to the user." credo-error
fi

findings=$(grep '^\[' <<< "$output")
# credo.exs has the line limit of the BoVio API, 98. A project whose .credo.exs has another limit,
# or none, keeps its own: there `mix format` writes longer lines and its CI accepts them.
grep -qs 'MaxLineLength.*max_length: 98[^0-9]' "$project/.credo.exs" ||
  findings=$(grep -v ' Line is too long (max is 98, ' <<< "$findings")
[ -z "$findings" ] && finish 0 0

# Old code breaks many rules, so report only lines changed since the base. A file git does not
# track is all new.
changed_diff() {
  if [ -n "$before" ]; then
    git diff --no-index --no-ext-diff -U0 -- "$before" "$file"
  else
    git -C "$project" diff -U0 "$base" -- "$file"
  fi
}

if [ -f "$before" ] || { [ -z "$before" ] && git -C "$project" ls-files --error-unmatch "$file" > /dev/null 2>&1; }; then
  # A deletion can introduce a finding on an unchanged line (for example removing its
  # @doc). Compare the diagnostics at the corresponding old lines as well as the diff.
  introduced=
  if [ -f "$before" ]; then
    previous=$(mktemp -d) || not_checked "no temporary directory" "Check temporary storage." read-only
    relative=${file#"$project"/}
    mkdir -p "$previous/$(dirname "$relative")" &&
      cp "$before" "$previous/$relative" || not_checked "cannot read the baseline" "$before" read-only
    prior=$(run_checks - --config-file "$checks/credo.exs" $api_only --format oneline --no-color "$previous/$relative")
    prior_status=$?
    rm -rf "$previous"
    blocked_socket "$prior"
    if [ "$prior_status" -ge 128 ] || grep -q '^\*\* (' <<< "$prior"; then
      not_checked "Credo could not check the baseline" "$prior" credo-error
    fi
    introduced=$(python3 -I "$checks/codex_compare.py" findings "$before" "$file" \
      <(printf '%s\n' "$prior") <(printf '%s\n' "$findings")) ||
      not_checked "could not compare diagnostics" "$file" credo-error
  fi
  changed=$(
    changed_diff |
      sed -n 's/^@@ [^+]*+\([0-9]*\)\(,\([0-9]*\)\)\{0,1\} @@.*/\1 \3/p' |
      awk '{ count = ($2 == "" ? 1 : $2); for (i = 0; i < count; i++) printf "%d ", $1 + i }'
  )
  # A test the agent touched follows the test guidelines in full (review rule R02): a renamed
  # test keeps its old body, and its old calls must move to `Subject` too. So in a test file, every
  # line of a test block with a changed line is checked. `mix format` ran, so a block ends at the
  # first `end` with the indent of its `test` line.
  touched=
  if [[ "$file" == *_test.exs ]]; then
    touched=$(
      awk -v changed="$changed" '
        BEGIN { count = split(changed, list, " "); for (i = 1; i <= count; i++) keep[list[i]] = 1 }
        start == 0 && /^ *test[ (]/ && !/, do: / {
          start = NR; match($0, /^ */); last = substr($0, 1, RLENGTH) "end"; next
        }
        start != 0 && $0 == last {
          hit = 0
          for (i = start; i <= NR; i++) if (i in keep) hit = 1
          if (hit) for (i = start; i <= NR; i++) if (!(i in keep)) printf "%d ", i
          start = 0
        }
      ' "$file"
    )
  fi
  changed="$changed $touched $introduced"
  # macOS awk rejects a newline in a -v value, so the line numbers are separated by spaces.
  findings=$(
    awk -v changed="$changed" '
      BEGIN { count = split(changed, list, " "); for (i = 1; i <= count; i++) keep[list[i]] = 1 }
      { if (match($0, /:[0-9]+(:[0-9]+)? /) && (substr($0, RSTART + 1, RLENGTH - 1) + 0) in keep) print }
    ' <<< "$findings"
  )
  [ -z "$findings" ] && finish 0 0

  # A function keeps the style or name it had at the base, and the messages of these checks name
  # the function. A function with literal heads at the base keeps them: adding an argument changes
  # every head, and asking to rewrite them all led agents to wrap the old function instead. The
  # head config also flags one-argument functions, because a new argument turns them into
  # findings. A MaybePrefix or OtherAppPrefix message the file already had at the base is old: a
  # rename changes every caller.
  if grep -q 'in the head of `\|The function `' <<< "$findings"; then
    if [ -n "$before" ]; then
      relative=${file#"$project"/}
    else
      relative=$(git -C "$project" ls-files --full-name -- "$file")
    fi
    old=$(mktemp -d)
    mkdir -p "$old/$(dirname "$relative")"
    if [ -n "$before" ]; then
      cp "$before" "$old/$relative"
    else
      git -C "$project" show "$base:$relative" > "$old/$relative" 2> /dev/null
    fi
    start=$SECONDS
    run_checks - --config-file "$checks/credo.exs" --config-name head $api_only --format oneline \
      --no-color "$old/$relative" | sed -n 's/^\[[^]]*\] [^ ]* [^ ]* //p' > "$old/messages"
    head_seconds=$((SECONDS - start))
    # The old messages are matched by file name, not by NR == FNR: that test is also true for the
    # findings when the base has no message, and then every finding was dropped.
    findings=$(
      awk -v old_file="$old/messages" '
        function head_name(text) {
          return sub(/.*in the head of `/, "", text) ? substr(text, 1, index(text, "`") - 1) : ""
        }
        FILENAME == old_file { old[$0] = 1; if (head_name($0) != "") styled[head_name($0)] = 1; next }
        { message = $0; sub(/^\[[^]]*\] [^ ]* [^ ]* /, "", message); name = head_name(message) }
        !(message in old) && !(name != "" && name in styled) { print }
      ' "$old/messages" - <<< "$findings"
    )
    rm -rf "$old"
    [ -z "$findings" ] && finish 0 0
  fi
fi

{
  echo "code-writer rules broken in $file. Fix each one before you finish:"
  echo "$findings"
  # Say why a line the agent did not change is reported.
  if [ -n "${touched:-}" ] && awk -v touched="$touched" '
      BEGIN { count = split(touched, list, " "); for (i = 1; i <= count; i++) old[list[i]] = 1 }
      { if (match($0, /:[0-9]+(:[0-9]+)? /) && (substr($0, RSTART + 1, RLENGTH - 1) + 0) in old) found = 1 }
      END { exit !found }' <<< "$findings"; then
    echo "Some lines above are old lines of a test you changed: a test you touch follows the" \
      "test guidelines in full (review rule R02)."
  fi
} >&2
finish "$(grep -c . <<< "$findings")" 2
