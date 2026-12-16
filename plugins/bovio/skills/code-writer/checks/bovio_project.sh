#!/usr/bin/env bash
# Prints the root of the BoVio project that holds DIR and exits 0, or exits 1 when DIR is in no
# BoVio project. An empty DIR is the current folder. The code-writer checks and the SessionStart
# hook both use it, so they agree on what a BoVio project is. Usage: bovio_project.sh DIR

# dirname of an empty or relative path stops at `.`, never at /, and the walks below never end.
dir=${1:-$PWD}
case "$dir" in
  /*) ;;
  *) dir=$PWD/$dir ;;
esac

project=$dir
while [ "$project" != / ] && [ ! -d "$project/deps/credo" ]; do
  project=$(dirname "$project")
done
# A checkout whose mix.lock has Credo but that has no deps yet, such as a new worktree, is still a
# project to check.
if [ ! -d "$project/deps/credo" ]; then
  project=$dir
  while [ "$project" != / ] && ! grep -qs '"credo"' "$project/mix.lock"; do
    project=$(dirname "$project")
  done
  [ "$project" = / ] && exit 1
fi

# The rules are the rules of the BoVio team, so the checks run only on its code: a BoVio API
# checkout, known by its Core app, or a repository of the GitHub organizations of the team. Other
# Elixir projects keep their own style. CODE_WRITER_ORGS changes the list.
orgs=${CODE_WRITER_ORGS:-FindHotel|viodotcom}
if [ ! -d "$project/apps/core/lib/core" ] &&
  ! git -C "$project" remote get-url origin 2> /dev/null | grep -qiE "github\.com[:/]($orgs)/"; then
  exit 1
fi
echo "$project"
