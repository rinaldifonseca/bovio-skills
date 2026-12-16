"""Tests the warm VM of the code-writer hook (warm.py, warm_server.exs) on the pinned worktree.

Usage: python3 -I test_warm.py [--project DIR] (about 2 minutes). Prints one line per case and RESULT=OK or
RESULT=FAIL. It uses its own socket folder, so the warm VMs of real sessions are not touched, and
it writes its files under apps/code_writer_warmtest/ and deletes them.

Each case is one of the problems a warm VM can have:
- same output: the warm VM gives the same findings, crash lines and formatted file as a new VM;
- changed file: a check after an edit sees the new content;
- at the same time: requests sent at once each get their own findings, a request whose client
  gave up does not run, and a deadline that ends during a check never leaves the file half
  written or the VM broken;
- memory: 150 checks of changed content do not grow the VM or its processes;
- old code: a change to what the VM loaded gives a new VM and stops the old one;
- lifecycle: the VM stops when idle, also while other clients count it, and when its socket is
  gone; a dead VM is replaced; no more than CODE_WRITER_WARM_MAX VMs start, also at once;
- hook: check_file.sh gives the same exit code and message with and without the warm VM, and is
  faster with it;
- broken config: with a credo.exs that does not parse, Credo stops with exit 129 and only a
  `warning:` line, and check_file.sh says it did not check, with and without the warm VM.
"""

import argparse
import collections
import json
import os
import re
import shutil
import signal
import socket
import statistics
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

CHECKS = Path(__file__).resolve().parent
PINNED = "edd035aa84fd22226c25c20a2a15e76d4844ee9a"
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "code-writer-checks"
parser = argparse.ArgumentParser(description="Tests the warm VM of the code-writer hook.")
parser.add_argument("--project", type=Path, default=CACHE / "pinned",
                    help="a bofh-api checkout at PINNED, made as test_checks.py says")
PROJECT = parser.parse_args().project.resolve()
TEST_APP = PROJECT / "apps/code_writer_warmtest"
# TEST_HOOK tests a copy of check_file.sh before it replaces the one every session runs.
HOOK = Path(os.environ.get("TEST_HOOK") or CHECKS / "check_file.sh")
CORPUS = ["apps/core/lib/core/retail_offer", "apps/core/test/core/retail_offer",
          "apps/api/lib/api/processors"]
CREDO = ["--config-file", str(CHECKS / "credo.exs"), "--format", "oneline", "--no-color"]
HEAD = CREDO + ["--config-name", "head"]
# /tmp keeps the socket paths short: macOS takes at most 104 bytes for one, and its own temp
# folder is long.
BASE = Path(tempfile.mkdtemp(prefix="cw-warm-", dir="/tmp"))
ENV = {**os.environ, "CODE_WRITER_WARM_DIR": str(BASE), "CODE_WRITER_WARM_IDLE": "120"}
failures = []

env_name, ebin = subprocess.run([CHECKS / "build.sh", PROJECT], capture_output=True, text=True,
                                check=True).stdout.split()


def case(name, passed, detail=""):
    print(f"{'ok  ' if passed else 'FAIL'} {name}{': ' + detail if detail else ''}", flush=True)
    if not passed:
        failures.append(name)


def warm(format_file, args, env=None):
    result = subprocess.run(
        [sys.executable, "-I", CHECKS / "warm.py", "check", PROJECT, env_name, ebin, format_file, *args],
        capture_output=True, text=True, env=env or ENV)
    return result.returncode, result.stdout


def cold(format_file, args):
    mix = ["format", format_file, "+", "credo", *args] if format_file != "-" else ["credo", *args]
    return subprocess.run(
        ["elixir", "-pa", ebin, "-S", "mix", "do", "loadpaths", "--no-deps-check", "+", *mix],
        cwd=PROJECT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        env={**os.environ, "MIX_ENV": env_name}).stdout


def hook_lines(output):
    """The lines check_file.sh reads: the findings and the crash lines."""
    return sorted(line for line in output.splitlines() if line.startswith(("[", "** (")))


def socket_of_project():
    return [path for path in BASE.glob("*.sock")]


def ask(path, payload):
    with socket.socket(socket.AF_UNIX) as conn:
        conn.settimeout(30)
        conn.connect(str(path))
        conn.sendall(json.dumps(payload).encode() + b"\n")
        chunks = []
        while chunk := conn.recv(65536):
            chunks.append(chunk)
    return b"".join(chunks).decode()


def stats():
    [path] = socket_of_project()
    return json.loads(ask(path, {"stats": True}).split("\n", 1)[1])


def ready(env=None, timeout=40):
    """Starts the VM of the project if needed and waits until it answers."""
    deadline = time.time() + timeout
    while time.time() < deadline:
        code, _ = warm("-", CREDO + [str(TEST_APP / "lib/clean.ex")], env)
        if code == 0:
            return True
        time.sleep(0.5)
    return False


def vm_pids():
    log = (BASE / "warm.log").read_text() if (BASE / "warm.log").exists() else ""
    return [int(pid) for pid in re.findall(r"warm_server (\d+) started", log)]


def running(pid):
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def wait_for(condition, timeout):
    deadline = time.time() + timeout
    while time.time() < deadline:
        if condition():
            return True
        time.sleep(0.25)
    return False


def write(relative, text):
    path = TEST_APP / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    return path


FINDING = 'defmodule BoFH.Core.WarmTest do\n  use ExUnit.Case, async: true\n\n  @schema_glob "x/*.json"\nend\n'
CLEAN = 'defmodule BoFH.Core.WarmCleanTest do\n  use ExUnit.Case, async: true\nend\n'


def test_same_output():
    files = sorted(str(path) for folder in CORPUS for path in (PROJECT / folder).rglob("*.ex*"))
    for name, args in (("default config", CREDO), ("head config", HEAD)):
        expected = hook_lines(cold("-", args + files))
        code, output = warm("-", args + files)
        case(f"same output: {name}, {len(files)} real files", code == 0 and hook_lines(output) == expected,
             f"{len(expected)} findings")
    unformatted = "defmodule BoFH.Core.WarmFormat do\n  def a(x),   do:   x\n  def b(y) do\n y end\nend\n"
    one, two = write("lib/format_one.ex", unformatted), write("lib/format_two.ex", unformatted)
    cold(str(one), CREDO + [str(one)])
    code, _ = warm(str(two), CREDO + [str(two)])
    case("same output: mix format", code == 0 and one.read_text() == two.read_text() != unformatted)
    # A check that does not exist makes Credo print `** (config) ...` on stderr. The hook reads
    # it as a crash, and a new VM merges stderr into its output.
    config = (CHECKS / "credo.exs").read_text()
    bad = write("bad_credo.exs", config.replace("enabled: [", "enabled: [{CodeWriter.Check.DoesNotExist, []},", 1))
    args = ["--config-file", str(bad), "--format", "oneline", "--no-color", str(TEST_APP / "lib/clean.ex")]
    expected = hook_lines(cold("-", args))
    code, output = warm("-", args)
    case("same output: a Credo error on stderr", code == 0 and hook_lines(output) == expected
         and any(line.startswith("** (") for line in expected), expected[0][:60] if expected else "no line")


def test_changed_file():
    outputs = []
    for text in (FINDING, CLEAN, FINDING.replace("\n\n", "\n\n  @other 1\n\n")):
        path = write("test/changed_test.exs", text)
        code, output = warm("-", CREDO + [str(path)])
        outputs.append(hook_lines(output))
        case(f"changed file: version {len(outputs)}", code == 0 and outputs[-1] == hook_lines(cold("-", CREDO + [str(path)])),
             f"{len(outputs[-1])} findings")
    case("changed file: the 3 versions give different findings", len({tuple(o) for o in outputs}) == 3)


def test_same_time():
    files = [str(path) for path in sorted((PROJECT / CORPUS[0]).rglob("*.ex"))[:8]]
    alone = {file: hook_lines(warm("-", CREDO + [file])[1]) for file in files}
    together = {}
    threads = [threading.Thread(target=lambda f=file: together.update({f: warm("-", CREDO + [f])}))
               for file in files]
    before = stats()["processes"]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    same = all(together[f][0] == 0 and hook_lines(together[f][1]) == alone[f] for f in files)
    case("at the same time: 8 requests at once each get their own findings", same,
         f"{sum(len(v) for v in alone.values())} findings in all")
    case("at the same time: no process left behind", stats()["processes"] == before)
    unformatted = "defmodule BoFH.Core.WarmLate do\n  def a(x),   do:   x\nend\n"
    late = write("lib/late.ex", unformatted)
    [path] = socket_of_project()
    reply = ask(path, {"args": CREDO + [str(late)], "deadline": int(time.time() * 1000) - 1, "format": str(late)})
    case("at the same time: a request past its deadline does not run", reply.startswith("fallback late")
         and late.read_text() == unformatted)
    # A deadline of a few ms ends while `mix format` writes the file or while Credo restarts.
    source = (PROJECT / "apps/data/lib/data.ex").read_text()
    unformatted = "\n".join(line.lstrip() for line in source.splitlines()) + "\n"
    big = write("lib/deadline.ex", unformatted)
    warm(str(big), CREDO + [str(big)])
    formatted = big.read_text()
    seen = collections.Counter()
    for milliseconds in list(range(1, 31)) * 3:
        big.write_text(unformatted)
        reply = ask(path, {"args": CREDO + [str(big)], "deadline": int(time.time() * 1000) + milliseconds,
                           "format": str(big)})
        text = big.read_text()
        seen["formatted" if text == formatted else "unformatted" if text == unformatted else f"{len(text)} bytes"] += 1
        seen[reply.split(" ")[0].split("\n")[0]] += 1
    case("at the same time: a deadline never leaves the file half written",
         seen["formatted"] + seen["unformatted"] == 90, str(dict(seen)))
    code, output = warm("-", CREDO + [str(big)])
    case("at the same time: a check after those deadlines is warm", code == 0 and output.startswith("code-writer: warm"))


def test_memory():
    source = (PROJECT / "apps/data/lib/data.ex").read_text()
    path = TEST_APP / "lib/big.ex"
    samples = {}
    for i in range(1, 151):
        path.write_text(source + f"\n# change {i}\n")
        warm("-", CREDO + [str(path)])
        if i in (10, 150):
            samples[i] = stats()
    growth = (samples[150]["memory"] - samples[10]["memory"]) / 1e6
    case("memory: 140 more checks of a 1790-line file", growth < 20,
         f"{samples[10]['memory'] / 1e6:.0f} MB after 10, {samples[150]['memory'] / 1e6:.0f} MB after 150")
    case("memory: same processes", samples[150]["processes"] == samples[10]["processes"],
         f"{samples[10]['processes']} and {samples[150]['processes']}")
    rss = subprocess.run(["ps", "-o", "rss=", "-p", str(vm_pids()[-1])], capture_output=True, text=True).stdout
    print(f"     the VM uses {int(rss) / 1024:.0f} MB of RAM")


def test_old_code():
    fake = Path(tempfile.mkdtemp(prefix="cw-key-", dir="/tmp"))
    for name in ("mix.exs", "mix.lock", ".formatter.exs", ".tool-versions", "apps/a/mix.exs",
                 "apps/a/.formatter.exs"):
        (fake / name).parent.mkdir(parents=True, exist_ok=True)
        (fake / name).write_text("one")

    def key(env="test", build=ebin):
        return subprocess.run([sys.executable, "-I", CHECKS / "warm.py", "key", fake, env, build],
                              capture_output=True, text=True).stdout.strip()

    first = key()
    changed = []
    for name in ("mix.exs", "mix.lock", ".formatter.exs", ".tool-versions", "apps/a/mix.exs",
                 "apps/a/.formatter.exs"):
        (fake / name).write_text("two")
        changed.append(key() != first)
        (fake / name).write_text("one")
    (fake / "apps/b").mkdir()
    (fake / "apps/b/mix.exs").write_text("new app")
    changed.append(key() != first)
    (fake / "apps/b/mix.exs").unlink()
    case("old code: each mix, lock, formatter and tool version file changes the key", all(changed))
    case("old code: another build of the checks or Credo, or another env, changes the key",
         key(build=ebin + "x") != first and key(env="dev") != first and key() == first)
    shutil.rmtree(fake)

    pids = vm_pids()
    # A new .formatter.exs changes the key. A mix.exs that is not a Mix project would break the
    # umbrella for every VM.
    write(".formatter.exs", '[inputs: ["{lib,test}/**/*.{ex,exs}"]]\n')
    code, _ = warm("-", CREDO + [str(TEST_APP / "lib/clean.ex")])
    old_stopped = wait_for(lambda: not running(pids[-1]), 10)
    case("old code: a new .formatter.exs checks in a new VM and stops the old one", code == 3 and old_stopped)
    served = ready()
    case("old code: the new VM serves the next edit", served and len(vm_pids()) == len(pids) + 1,
         f"{len(vm_pids()) - len(pids)} VMs started")
    (TEST_APP / ".formatter.exs").unlink()


def test_lifecycle():
    subprocess.run([sys.executable, "-I", CHECKS / "warm.py", "stop-all"], env=ENV)
    wait_for(lambda: not any(running(pid) for pid in vm_pids()), 10)

    idle_env = {**ENV, "CODE_WRITER_WARM_IDLE": "3"}
    ready(idle_env)
    pid = vm_pids()[-1]
    case("lifecycle: stops after the idle time", wait_for(lambda: not running(pid), 15) and not socket_of_project())

    ready(idle_env)
    pid = vm_pids()[-1]
    [path] = socket_of_project()
    deadline = time.time() + 12
    while running(pid) and time.time() < deadline:
        try:
            ask(path, {"ping": True})
            with socket.socket(socket.AF_UNIX) as conn:
                conn.connect(str(path))
        except OSError:
            pass
        time.sleep(0.5)
    case("lifecycle: pings and empty connections do not keep it up", not running(pid))

    slow_env = {**ENV, "CODE_WRITER_WARM_IDLE": "4"}
    ready(slow_env)
    pid = vm_pids()[-1]
    socket_of_project()[0].unlink()
    stopped = wait_for(lambda: not running(pid), 15)
    log = (BASE / "warm.log").read_text()
    case("lifecycle: stops when its socket is gone", stopped and f"{pid} stopped" in log and "socket gone" in log)

    ready()
    pid = vm_pids()[-1]
    os.kill(pid, signal.SIGKILL)
    wait_for(lambda: not running(pid), 5)
    code, _ = warm("-", CREDO + [str(TEST_APP / "lib/clean.ex")])
    case("lifecycle: a dead VM gives a check in a new VM, and a new warm VM", code == 3 and ready() and vm_pids()[-1] != pid)

    subprocess.run([sys.executable, "-I", CHECKS / "warm.py", "stop-all"], env=ENV)
    wait_for(lambda: not any(running(p) for p in vm_pids()), 10)
    fake = BASE / "000000000000-000000000000.sock"
    server = socket.socket(socket.AF_UNIX)
    server.bind(str(fake))
    server.listen()

    def answer():
        while True:
            try:
                conn, _ = server.accept()
                conn.recv(1024)
                conn.sendall(b"ok\n")
                conn.close()
            except BrokenPipeError:
                continue
            except OSError:
                return

    threading.Thread(target=answer, daemon=True).start()
    count = len(vm_pids())
    code, _ = warm("-", CREDO + [str(TEST_APP / "lib/clean.ex")], {**ENV, "CODE_WRITER_WARM_MAX": "1"})
    time.sleep(1)
    case("lifecycle: no VM starts when CODE_WRITER_WARM_MAX run already",
         code == 3 and len(vm_pids()) == count and "not started, 1 VMs run already" in (BASE / "warm.log").read_text())
    server.close()
    fake.unlink()

    # Six checkouts that start at once: links to the pinned worktree, each its own checkout.
    links = []
    for i in range(6):
        link = BASE / f"checkout{i}"
        link.symlink_to(PROJECT)
        links.append(link)
    starts = len(re.findall("starts for", (BASE / "warm.log").read_text()))
    cap_env = {**ENV, "CODE_WRITER_WARM_MAX": "2"}

    def check_link(link):
        subprocess.run([sys.executable, "-I", CHECKS / "warm.py", "check", link, env_name, ebin, "-", *CREDO,
                        str(link / "apps/code_writer_warmtest/lib/clean.ex")], env=cap_env, capture_output=True)

    threads = [threading.Thread(target=check_link, args=(link,)) for link in links]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    new_starts = len(re.findall("starts for", (BASE / "warm.log").read_text())) - starts
    wait_for(lambda: not list(BASE.glob("*.lock")), 30)
    case("lifecycle: six checkouts at once start CODE_WRITER_WARM_MAX VMs", new_starts == 2, f"{new_starts} started")
    subprocess.run([sys.executable, "-I", CHECKS / "warm.py", "stop-all"], env=ENV)
    wait_for(lambda: not any(running(p) for p in vm_pids()), 15)
    for link in links:
        link.unlink()
    count = len(vm_pids())

    code, _ = warm("-", CREDO + [str(TEST_APP / "lib/clean.ex")], {**ENV, "CODE_WRITER_WARM": "0"})
    time.sleep(1)
    case("lifecycle: CODE_WRITER_WARM=0 checks in a new VM and starts none", code == 3 and len(vm_pids()) == count)


def hook(file, warm_on, base=None):
    env = {**ENV} if warm_on else {**ENV, "CODE_WRITER_WARM": "0"}
    start = time.time()
    result = subprocess.run([HOOK, file, *([base] if base else [])],
                            capture_output=True, text=True, env=env)
    return result.returncode, result.stderr, time.time() - start


def test_hook():
    ready()
    tracked = PROJECT / sorted(subprocess.run(["git", "-C", PROJECT, "ls-files", "apps/core/lib/core/retail_offer/*.ex"],
                                              capture_output=True, text=True).stdout.split())[0]
    original = tracked.read_text()
    tracked.write_text(original.rstrip()[:-3] + "\n  @spec find_thing(map() | nil) :: map() | nil\n"
                       "  def find_thing(nil), do: nil\n  def find_thing(map), do: map\nend\n")
    try:
        cases = {"finding": write("test/hook_test.exs", FINDING), "clean": write("test/hook_clean_test.exs", CLEAN),
                 "tracked file, Credo run on the base": tracked}
        for name, file in cases.items():
            new_vm, warm_vm = hook(file, False), hook(file, True)
            case(f"hook: {name}", new_vm[:2] == warm_vm[:2], f"exit {warm_vm[0]}")
        line = (CACHE / "hook.log").read_text().splitlines()[-1]
        case("hook: hook.log says the warm VM ran the check", line.endswith("warm=1") and "head=" in line)
        stdin = json.dumps({"tool_name": "Edit", "tool_input": {"file_path": str(cases["finding"])}})
        result = subprocess.run([HOOK], input=stdin, capture_output=True, text=True, env=ENV)
        case("hook: as a hook, the finding goes to Claude", result.returncode == 2 and "@schema_glob" in result.stderr)
        file = cases["finding"]
        new_vm = sorted(hook(file, False)[2] for _ in range(3))
        warm_vm = sorted(hook(file, True)[2] for _ in range(3))
        case("hook: faster with the warm VM", warm_vm[-1] < new_vm[0],
             f"new VM {', '.join(f'{t:.1f}' for t in new_vm)}s, warm VM {', '.join(f'{t:.2f}' for t in warm_vm)}s")
    finally:
        tracked.write_text(original)
        for file in (cases["finding"], cases["clean"], tracked):
            mark = subprocess.run(["shasum"], input=str(file), capture_output=True, text=True).stdout[:16]
            (CACHE / "pending" / mark).unlink(missing_ok=True)


def test_broken_config():
    """Runs a copy of the checks whose credo.exs does not parse. Its VM has another key, so it stops
    the VM of the other tests: this test runs last."""
    copy = Path(tempfile.mkdtemp(prefix="cw-config-", dir="/tmp")) / "checks"
    shutil.copytree(CHECKS, copy, ignore=shutil.ignore_patterns("__pycache__", "*.new"))
    shutil.copy2(HOOK, copy / "check_file.sh")
    (copy / "credo.exs").write_text((CHECKS / "credo.exs").read_text() + "\n%{oops\n")
    file = write("test/config_test.exs", FINDING)
    key = subprocess.run([sys.executable, "-I", copy / "warm.py", "key", PROJECT, env_name, ebin],
                         capture_output=True, text=True).stdout.strip()

    def run(warm_on):
        env = ENV if warm_on else {**ENV, "CODE_WRITER_WARM": "0"}
        return subprocess.run([copy / "check_file.sh", file], capture_output=True, text=True, env=env)

    try:
        new_vm = run(False)
        run(True)
        wait_for(lambda: list(BASE.glob(f"*-{key}.sock"))
                 and not [lock for lock in BASE.glob("*.lock") if lock.is_dir()], 40)
        warm_vm = run(True)
        for name, result in (("new VM", new_vm), ("warm VM", warm_vm)):
            case(f"broken config: {name}: exit 2 and the not-checked note", result.returncode == 2
                 and "did not run" in result.stderr and "exit status 129" in result.stderr,
                 f"exit {result.returncode}")
        case("broken config: the warm VM falls back",
             f"-{key}: fallback {{:credo_stopped, 129}}" in (BASE / "warm.log").read_text())
    finally:
        shutil.rmtree(copy.parent)


def main():
    write("lib/clean.ex", 'defmodule BoFH.Core.WarmClean do\n  @moduledoc """\n  Clean.\n  """\nend\n')
    try:
        case("start: a VM starts and answers", ready())
        for test in (test_same_output, test_changed_file, test_same_time, test_memory, test_old_code,
                     test_lifecycle, test_hook, test_broken_config):
            try:
                test()
            except Exception as error:
                case(test.__name__, False, repr(error))
    finally:
        subprocess.run([sys.executable, "-I", CHECKS / "warm.py", "stop-all"], env=ENV)
        wait_for(lambda: not any(running(pid) for pid in vm_pids()), 10)
        left = [pid for pid in vm_pids() if running(pid)]
        for pid in left:
            os.kill(pid, signal.SIGKILL)
        shutil.rmtree(TEST_APP, ignore_errors=True)
        shutil.rmtree(BASE, ignore_errors=True)
        dirty = subprocess.run(["git", "-C", PROJECT, "status", "--porcelain"], capture_output=True, text=True).stdout
        case("cleanup: no VM left and the worktree is clean", not left and not dirty, dirty.strip())
    print("RESULT=" + ("FAIL " + ", ".join(failures) if failures else "OK"))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
