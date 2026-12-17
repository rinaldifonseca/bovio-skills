"""Locate formatter differences and newly introduced Credo diagnostics in a shell edit."""
from difflib import SequenceMatcher
from pathlib import Path
import re
import sys


def matching(before, after):
    return SequenceMatcher(None, before, after, autojunk=False)


def issues(path):
    for line in path.read_text().splitlines():
        match = re.match(r"^\[[^]]+\] \S+ .+?:(\d+)(?::\d+)? (.*)$", line)
        if match:
            yield int(match[1]), match[2]


def main(mode, before, after, *outputs):
    current = after.read_bytes().splitlines(keepends=True)
    baseline = before.read_bytes().splitlines(keepends=True)
    unchanged = {}
    for i, j, size in matching(baseline, current).get_matching_blocks():
        unchanged.update((j + n + 1, i + n + 1) for n in range(size))
    if mode == "findings":
        prior = set(issues(outputs[0]))
        for line, message in issues(outputs[1]):
            if (unchanged.get(line), message) not in prior:
                print(line, end=" ")
    else:
        formatted = outputs[0].read_bytes().splitlines(keepends=True)
        for tag, start, end, _, _ in matching(current, formatted).get_opcodes():
            # An insertion (e.g. a missing blank line) belongs to either adjacent line.
            lines = range(start + 1, end + 1) if start != end else (max(1, start), min(len(current), start + 1))
            # A deletion can join two surviving lines that used to have a separator.
            left = unchanged.get(start, 0)
            right = unchanged.get(start + 1, len(baseline) + 1)
            deleted_at_gap = start == end and right > left + 1
            if tag != "equal" and (deleted_at_gap or any(line not in unchanged for line in lines)):
                print(f"Formatting differs near {after}:{start + 1}. Run mix format on the file.")
                break


if __name__ == "__main__":
    main(sys.argv[1], *map(Path, sys.argv[2:]))
