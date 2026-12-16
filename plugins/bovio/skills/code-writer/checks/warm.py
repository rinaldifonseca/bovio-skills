"""Runs `mix format` and Credo for check_file.sh in a warm Elixir VM of the checkout
(warm_server.exs), in about 0.2s instead of about 3s in a new VM.

Usage: python3 -I warm.py check PROJECT ENV EBIN FILE_TO_FORMAT|- CREDO_ARG...
       python3 -I warm.py key PROJECT ENV EBIN
       python3 -I warm.py stop-all

`check` prints `code-writer: warm` and the output of the warm VM, and exits 0. When it has no
warm result it exits 3, and check_file.sh runs the check in a new VM: no warm VM yet (then it
starts one for the next edit), no reply within REPLY_TIMEOUT, or the check failed there. The warm
VM never decides alone that a file is clean or broken. The request has a deadline, so the VM
never starts a check or a format after this client gave up.

The socket name has the checkout and a hash of what the VM loaded: the compiled checks and Credo
(EBIN), credo.exs, warm_server.exs, and the mix, formatter and tool version files of the
checkout. A change gives a new name, so the next edit starts a new VM and stops the old one.

At most CODE_WRITER_WARM_MAX VMs run or start at once (4 by default, about 160 MB each). A VM
stops after CODE_WRITER_WARM_IDLE seconds without a check (1200 by default). CODE_WRITER_WARM=0
turns warm VMs off. CODE_WRITER_WARM_DIR moves the sockets and the log, for tests.
"""

import fcntl
import hashlib
import json
import os
import socket
import subprocess
import sys
import time
from pathlib import Path

CHECKS = Path(__file__).resolve().parent
SERVER = CHECKS / "warm_server.exs"
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "code-writer-checks"
BASE = Path(os.environ.get("CODE_WRITER_WARM_DIR") or CACHE / "warm")
MAX_VMS = int(os.environ.get("CODE_WRITER_WARM_MAX", "4"))
IDLE = os.environ.get("CODE_WRITER_WARM_IDLE", "1200")
NO_WARM_RESULT = 3
MARK = "code-writer: warm"
# A check takes about 0.2s and requests wait in a queue, one at a time. A reply this late means a
# stuck VM: a new VM is faster then. The VM gets a deadline 1s before. It starts nothing after it,
# and a `mix format` that started before it has that 1s to end, since a kill could empty the file.
REPLY_TIMEOUT = 10
# A VM takes about 3s to start. A lock older than this is from a start that failed.
START_TIMEOUT = 60
# macOS takes at most 104 bytes for a socket path.
MAX_SOCKET_PATH = 100
LOG_LIMIT = 1_000_000


def log(message):
    BASE.mkdir(parents=True, exist_ok=True)
    path = BASE / "warm.log"
    # Past 1 MB the log becomes warm.log.1, in place of the older one, so it never grows without
    # end. A VM that still writes to the old file writes to warm.log.1, which is harmless.
    try:
        if path.stat().st_size > LOG_LIMIT:
            path.replace(BASE / "warm.log.1")
    except FileNotFoundError:
        pass
    with open(path, "a") as file:
        file.write(f"{time.strftime('%Y-%m-%dT%H:%M:%S')} warm.py {os.getpid()} {message}\n")


def key(project, env, ebin):
    digest = hashlib.sha1(f"{project}\0{env}\0{ebin}".encode())
    files = [SERVER, CHECKS / "credo.exs"]
    for name in ("mix.exs", "mix.lock", ".formatter.exs", ".tool-versions"):
        files.append(project / name)
    for pattern in ("apps*/*/mix.exs", "apps*/*/.formatter.exs"):
        files += sorted(project.glob(pattern))
    for path in files:
        digest.update(f"\0{path}\0".encode())
        try:
            digest.update(path.read_bytes())
        except OSError:
            digest.update(b"\0missing")
    return digest.hexdigest()[:12]


def checkout_id(project):
    return hashlib.sha1(str(project).encode()).hexdigest()[:12]


def request(path, payload, timeout):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as conn:
        conn.settimeout(1)
        conn.connect(str(path))
        conn.settimeout(timeout)
        conn.sendall(json.dumps(payload).encode() + b"\n")
        chunks = []
        while chunk := conn.recv(65536):
            chunks.append(chunk)
    return b"".join(chunks).decode(errors="replace")


def alive(path):
    """A VM listens on PATH. Only a connect: a busy VM answers a ping late, and a VM counts a
    request as use. A socket file with no VM behind it is removed."""
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as conn:
        conn.settimeout(1)
        try:
            conn.connect(str(path))
            return True
        except ConnectionRefusedError:
            path.unlink(missing_ok=True)
            return False
        except OSError:
            return False


def stop(path):
    try:
        request(path, {"stop": True}, 5)
    except (FileNotFoundError, ConnectionRefusedError):
        path.unlink(missing_ok=True)
    except OSError as error:
        log(f"could not stop {path.name}: {error!r}")


def start(project, env, ebin, name):
    """Starts the VM of NAME in the background, unless one is starting or too many run. One
    client at a time counts and starts, so clients that start at once do not pass the cap."""
    BASE.mkdir(parents=True, exist_ok=True)
    with open(BASE / "start.flock", "w") as guard:
        fcntl.flock(guard, fcntl.LOCK_EX)
        start_alone(project, env, ebin, name)


def starting(lock):
    try:
        return time.time() - lock.stat().st_mtime < START_TIMEOUT
    except FileNotFoundError:
        return False


def start_alone(project, env, ebin, name):
    lock = BASE / f"{name}.lock"
    try:
        if time.time() - lock.stat().st_mtime < START_TIMEOUT:
            return
        lock.rmdir()
        log(f"{name}: the last start failed, see the lines above")
    except FileNotFoundError:
        pass
    locks = BASE.glob("*.lock")
    running = sum(1 for other in locks if other.stem != name and other.is_dir() and starting(other))
    for other in BASE.glob("*.sock"):
        if other.stem == name:
            continue
        if other.stem.startswith(name.split("-")[0] + "-"):
            log(f"{name}: stops {other.name}, its code or config is old")
            stop(other)
        elif alive(other):
            running += 1
    if running >= MAX_VMS:
        log(f"{name}: not started, {running} VMs run already")
        return
    try:
        lock.mkdir()
    except FileExistsError:
        return
    with open(BASE / "warm.log", "a") as output:
        subprocess.Popen(
            ["elixir", "-pa", ebin, str(SERVER), str(BASE / f"{name}.sock"), str(lock), IDLE],
            cwd=project,
            env={**os.environ, "MIX_ENV": env},
            stdin=subprocess.DEVNULL,
            stdout=output,
            stderr=output,
            start_new_session=True,
        )
    log(f"{name}: starts for {project}")


def check(project, env, ebin, file_to_format, args):
    if os.environ.get("CODE_WRITER_WARM") == "0":
        return NO_WARM_RESULT
    name = f"{checkout_id(project)}-{key(project, env, ebin)}"
    path = BASE / f"{name}.sock"
    if len(str(path)) > MAX_SOCKET_PATH:
        return NO_WARM_RESULT
    payload = {
        "args": args,
        "deadline": int((time.time() + REPLY_TIMEOUT - 1) * 1000),
        "format": None if file_to_format == "-" else file_to_format,
    }
    try:
        reply = request(path, payload, REPLY_TIMEOUT)
    except (FileNotFoundError, ConnectionRefusedError):
        start(project, env, ebin, name)
        return NO_WARM_RESULT
    except OSError as error:
        log(f"{name}: no reply, {error!r}")
        return NO_WARM_RESULT
    status, _, output = reply.partition("\n")
    if status != "ok":
        log(f"{name}: {status or 'empty reply'}")
        return NO_WARM_RESULT
    print(MARK)
    sys.stdout.write(output)
    return 0


def main(argv):
    command = argv[0] if argv else ""
    if command == "check" and len(argv) >= 6:
        return check(Path(argv[1]), argv[2], argv[3], argv[4], argv[5:])
    if command == "key" and len(argv) == 4:
        print(key(Path(argv[1]), argv[2], argv[3]))
        return 0
    if command == "stop-all":
        for path in BASE.glob("*.sock"):
            stop(path)
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except Exception as error:  # check_file.sh then checks in a new VM, so log it and go on.
        log(f"failed: {error!r}")
        sys.exit(NO_WARM_RESULT)
