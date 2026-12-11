#!/usr/bin/env bash
#
# Copies skills from ~/.claude/skills into the bovio plugin, then runs scripts/check.sh,
# so you see what to fix before the skill can ship. Safe to run again: it makes the copy
# equal to the source. It never changes or deletes the source.
#
#   scripts/import-skill.sh <skill> [<skill>...]
#   SKILLS_DIR=/other/dir scripts/import-skill.sh <skill>

set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SKILLS_DIR="${SKILLS_DIR:-$HOME/.claude/skills}"
TARGET="$ROOT/plugins/bovio/skills"

if [ "$#" -eq 0 ]; then
  echo "usage: scripts/import-skill.sh <skill> [<skill>...]" >&2
  exit 2
fi

for name in "$@"; do
  source_dir="$SKILLS_DIR/$name"
  if [ ! -f "$source_dir/SKILL.md" ]; then
    echo "no skill at $source_dir (SKILL.md is missing)" >&2
    exit 1
  fi
  mkdir -p "$TARGET/$name"
  rsync -a --delete \
    --exclude '__pycache__/' --exclude '*.pyc' --exclude '.DS_Store' \
    --exclude 'results/' --exclude '*-workspace/' \
    "$source_dir/" "$TARGET/$name/"
  echo "IMPORTED=$name"
done

exec "$ROOT/scripts/check.sh"
