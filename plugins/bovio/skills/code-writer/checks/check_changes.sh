#!/usr/bin/env bash
# Runs check_file.sh on each Elixir file changed since BASE (HEAD by default), committed or not,
# and on each new file git does not track yet. Run it inside the repository. It formats the files
# and prints the broken rules. Exit 0 when every file is clean, 2 when a rule is broken or the
# checks could not run (the message says what to do).
# The last line always starts with `code-writer checks:` and says how many files it checked and
# the result. Agents pipe the output to `tail` and then read the exit status of `tail`, and no
# output at all was the same for "no rule broken" and for "no file checked".
# Usage: check_changes.sh [BASE]
base=${1:-HEAD}
checks=$(cd "$(dirname "$0")" && pwd)
root=$(git rev-parse --show-toplevel) || {
  echo "code-writer checks: not inside a git repository, so nothing was checked."
  exit 1
}
# With a BASE git does not know, `git diff` lists no file, and the untracked files alone would
# pass for the whole change. A new repository has no HEAD yet, so only a given BASE is tested.
if [ -n "${1:-}" ] && ! git -C "$root" rev-parse --verify --quiet "$base^{commit}" > /dev/null; then
  echo "code-writer checks: $base is not a commit of this repository, so nothing was checked." \
    "Pass the commit your work started from."
  exit 2
fi
status=0
files=0
# check_file.sh adds one line per file it handled: 0, the number of findings, `off`, or why the
# checks did not run. A file with no line is in a project with no Credo, or not of the BoVio team.
CODE_WRITER_RESULT=$(mktemp 2> /dev/null) || {
  echo "code-writer checks: cannot write a temporary file, so the folder is read-only and nothing" \
    "was checked. Run the checks where they can write, such as the workspace-write sandbox of Codex."
  exit 2
}
export CODE_WRITER_RESULT

while IFS= read -r file; do
  [ -n "$file" ] || continue
  files=$((files + 1))
  "$checks/check_file.sh" "$root/$file" "$base"
  code=$?
  [ "$code" -gt "$status" ] && status=$code
done < <(
  git -C "$root" diff --name-only --diff-filter=d "$base" -- '*.ex' '*.exs'
  git -C "$root" ls-files --others --exclude-standard -- '*.ex' '*.exs'
)

clean=$(grep -cx 0 "$CODE_WRITER_RESULT")
broken=$(grep -c '^[1-9][0-9]*$' "$CODE_WRITER_RESULT")
skipped=$((files - $(grep -cv '^off$' "$CODE_WRITER_RESULT")))
unchecked=$((files - clean - broken - skipped))
rm -f "$CODE_WRITER_RESULT"

noun=files
[ "$files" -eq 1 ] && noun=file
changed="code-writer checks: $files Elixir $noun changed since $base"
if [ "$files" -eq 0 ]; then
  echo "code-writer checks: no Elixir file changed since $base, so nothing was checked." \
    "When your work is committed, pass the commit it started from as the argument."
elif [ "$skipped" -eq "$files" ]; then
  echo "$changed, all skipped: the checks are off for this project, it has no Credo, or it is" \
    "not a BoVio project. Nothing was checked."
elif [ "$clean" -eq "$files" ]; then
  echo "$changed, no code-writer rule broken on the changed lines." \
    "Tests and the Credo run of the project are not part of it."
else
  counts="$clean clean, $broken with broken rules, $unchecked not checked"
  [ "$skipped" -gt 0 ] && counts="$counts, $skipped skipped (checks off, no Credo or not BoVio)"
  [ $((broken + unchecked)) -gt 0 ] && counts="$counts. The messages are above"
  echo "$changed: $counts."
fi

exit "$status"
