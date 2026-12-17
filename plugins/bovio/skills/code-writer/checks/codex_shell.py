"""Check Elixir files written by Codex shell commands. Invoked only by the Codex manifest."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile

CHECKS = Path(__file__).resolve().parent
ELIXIR = ("--", "*.ex", "*.exs")


def git(root, *args):
    return subprocess.check_output(["git", "--no-optional-locks", *args], cwd=root)


def names(output):
    return {os.fsdecode(name) for name in output.split(b"\0") if name}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def store(directory, data):
    key = digest(data)
    path = directory / key
    if not path.exists():
        temporary = directory / "blob.tmp"
        temporary.write_bytes(data)
        temporary.replace(path)
    return key


def snapshot(root, directory):
    # Clean files already have their before image in Git. Copy only the dirty and untracked
    # Elixir files, including staged edits and deletions, without touching the user's index.
    ref = subprocess.run(["git", "rev-parse", "--verify", "-q", "HEAD"], cwd=root, capture_output=True)
    if ref.returncode == 1:
        # An unborn branch has the empty tree as its baseline (SHA-1 or SHA-256).
        head = subprocess.check_output(["git", "hash-object", "-t", "tree", "--stdin"],
                                       cwd=root, input=b"").strip().decode()
    else:
        ref.check_returncode()
        head = ref.stdout.strip().decode()
    dirty = names(git(root, "diff", "--relative", "--name-only", "--no-renames", "-z", head, *ELIXIR))
    dirty.update(names(git(root, "ls-files", "--others", "--exclude-standard", "-z", *ELIXIR)))
    files = {}
    for name in dirty:
        path = root / name
        files[name] = None
        if path.resolve() == path and path.is_file():
            files[name] = store(directory, path.read_bytes())
    return {"head": head, "files": files}


def content(root, directory, state, name):
    if name in state["files"]:
        return state["files"][name]
    entry = git(root, "--literal-pathspecs", "ls-tree", "-z", state["head"], "--", name)
    if not entry.startswith((b"100644 ", b"100755 ")):
        return None
    oid = entry.split(b"\t", 1)[0].split()[-1]
    return store(directory, git(root, "cat-file", "blob", oid))


def verify(root, directory, before, after, passed):
    candidates = before["files"].keys() | after["files"].keys()
    if before["head"] != after["head"]:
        candidates |= names(git(root, "diff", "--relative", "--no-renames", "--name-only", "-z",
                                before["head"], after["head"], *ELIXIR))
    errors = []
    for name in sorted(candidates):
        new = content(root, directory, after, name)
        if new is None:
            continue
        old = content(root, directory, before, name)
        signature = [old, new]
        if old == new or passed.get(name) == signature:
            continue
        path = root / name
        previous = directory / old if old else Path(os.devnull)
        result = subprocess.run([CHECKS / "check_file.sh", "--check-only", previous, path],
                                cwd=root, capture_output=True, text=True)
        if result.returncode:
            errors.append(result.stderr.strip() or f"Checks incomplete for {name}")
        elif path.resolve() == path and path.is_file() and digest(path.read_bytes()) == new:
            passed[name] = signature
        else:
            errors.append(f"{name} changed during verification. Recheck the current file.")
    return "\n".join(errors)


def save(path, value):
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(value))
    temporary.replace(path)


def handle(event):
    kind = event["hook_event_name"]
    cwd = Path(event["cwd"]).resolve()
    project = subprocess.run([CHECKS / "bovio_project.sh", cwd], capture_output=True, text=True)
    if project.returncode:
        return
    root = Path(project.stdout.rstrip("\n")).resolve()
    if kind != "SessionEnd":
        cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
        off = cache / "code-writer-checks/off"
        if off.is_file() and str(root) in off.read_text().splitlines():
            return
    key = digest(os.fsencode(root) + b"\0" + event["session_id"].encode())
    directory = Path(tempfile.gettempdir()) / f"code-writer-{os.getuid()}-{key}"
    if kind in ("Stop", "SessionEnd") and not directory.exists():
        return
    directory.mkdir(mode=0o700, exist_ok=True)
    info = directory.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise OSError("Unsafe snapshot directory")
    # Parallel tool calls have distinct baselines. Serialize state updates and checker runs.
    with (directory / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if kind == "SessionEnd":
            shutil.rmtree(directory)
            return
        baseline = directory / "baseline.json"
        if kind == "Stop" and not baseline.exists():
            return
        current = snapshot(root, directory)
        if kind in ("PreToolUse", "PostToolUse"):
            call = directory / ("call-" + digest(event["tool_use_id"].encode()))
        if kind == "PreToolUse":
            if not baseline.exists():
                save(baseline, current)
            save(call, current)
            return
        source = call if kind == "PostToolUse" else baseline
        before = json.loads(source.read_text())
        cache = directory / "passed.json"
        passed = json.loads(cache.read_text()) if cache.exists() else {}
        error = verify(root, directory, before, current, passed)
        save(cache, passed)
        if kind == "PostToolUse":
            call.unlink()
            if error:
                print(json.dumps({"hookSpecificOutput": {"hookEventName": kind,
                                                        "additionalContext": error}}))
        elif error:
            last = directory / "reported"
            fingerprint = digest(json.dumps([current, error], sort_keys=True).encode())
            if last.exists() and last.read_text() == fingerprint:
                print(json.dumps({"systemMessage": "Unresolved code-writer checks:\n" + error}))
                baseline.unlink()
            else:
                last.write_text(fingerprint)
                print(json.dumps({"decision": "block", "reason": error}))
        else:
            baseline.unlink()
        if kind == "Stop" and not baseline.exists():
            # The next turn starts with the developer's current files as its baseline.
            for path in directory.iterdir():
                if path.name != "lock":
                    path.unlink()


if __name__ == "__main__":
    event = {}
    try:
        event = json.load(sys.stdin)
        handle(event)
    except Exception as exc:  # Exit 2 makes a failed hook visible to the model.
        message = f"code-writer verification incomplete: {exc}"
        if event.get("hook_event_name") == "Stop" and event.get("stop_hook_active"):
            print(json.dumps({"systemMessage": message}))
        else:
            print(message, file=sys.stderr)
            sys.exit(2)
