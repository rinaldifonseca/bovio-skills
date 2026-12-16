"""Regression test of the code-writer checks. Run it after any change to a check, credo.exs,
build.sh or check_file.sh.

    python3 -I test_checks.py [--project DIR] [--update]

Two parts, both judged by Credo with credo.exs, as the hook runs it:
1. The examples of each check's explanation: every block under `# not preferred` must get a finding
   of that check, and every block under `# preferred` must not. A block is checked as it is when it
   has a `defmodule`, else inside a module, else inside a function of a module, and both in a lib
   file and in a test file, since many checks look at only one of them. It fires when it fires in
   either.
2. Real code: the findings on CORPUS at the commit PINNED must match regression/expected.txt, so a
   change that adds or drops a finding on real code shows up.

PROJECT is a bofh-api checkout at PINNED with Credo compiled. Make it once, from your bofh-api
clone:
    git -C "${BOFH_API_DIR:-$HOME/work/bofh-api}" worktree add --detach \
      "${XDG_CACHE_HOME:-$HOME/.cache}/code-writer-checks/pinned" PINNED
    cd "${XDG_CACHE_HOME:-$HOME/.cache}/code-writer-checks/pinned" && mix deps.get && mix compile
The examples go into PROJECT/apps/code_writer_examples/ for the run and are deleted after.

Prints the examples that break their own rule, then the differences from expected.txt, then
RESULT=OK or RESULT=FAIL. Exits 1 on a FAIL. --update writes expected.txt from this run.
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
EXPECTED = os.path.join(HERE, "regression", "expected.txt")
PINNED = "edd035aa84fd22226c25c20a2a15e76d4844ee9a"
DEFAULT_PROJECT = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"),
                               "code-writer-checks", "pinned")
CORPUS = ["apps/core/lib/core/retail_offer", "apps/core/test/core/retail_offer",
          "apps/core/lib/core/booking/type", "apps/core/test/core/booking/type",
          "apps/api/lib/api/processors", "apps/api/test/api/processors"]
EXAMPLES = "apps/code_writer_examples"
MODULE_BODY = re.compile(r"\s*(#.*\n\s*)*(defp?|defmacrop?|defstruct|defdelegate|use|alias|import|require|@|"
                         r"describe|test|setup|schema|embedded_schema|typedstruct|field)\b")
MARKER = re.compile(r"^\s*# (not preferred|preferred)\s*$")


def examples():
    """(check module, kind, number, code) of every example block in the checks' explanations."""
    found = []
    for name in sorted(os.listdir(HERE)):
        if not name.endswith(".ex"):
            continue
        source = open(os.path.join(HERE, name)).read()
        module = re.search(r"defmodule (CodeWriter\.Check\.\w+)", source).group(1)
        text = re.search(r'check: """\n(.*?)\n\s*"""', source, re.S)
        if not text:
            continue
        kind, block, counts = None, [], {}
        for line in text.group(1).splitlines() + ["# end"]:
            marker = MARKER.match(line)
            if marker or line.strip() == "# end":
                if kind and any(l.strip() for l in block):
                    counts[kind] = counts.get(kind, 0) + 1
                    found.append((module, kind, counts[kind], dedent(block)))
                kind, block = (marker.group(1) if marker else None), []
            elif kind:
                block.append(line)
    return found


def dedent(lines):
    while lines and not lines[-1].strip():
        lines.pop()
    # The explanation ends a block at its first line that is not code: a sentence of prose.
    code = []
    for line in lines:
        if line.strip() and not line.startswith(" " * 4) and code:
            break
        code.append(line)
    width = min(len(l) - len(l.lstrip()) for l in code if l.strip())
    return "\n".join(l[width:] for l in code).strip("\n") + "\n"


def wrappers(code, test):
    """The block as it is when it has a module, in a module when it starts with what a module body
    holds, else in a function of a module. The other forms follow, for a block that does not parse
    in the first one."""
    name = "CodeWriterExampleTest" if test else "CodeWriterExample"
    inner = "".join("  " + line + "\n" if line else "\n" for line in code.splitlines())
    deeper = "".join("    " + line + "\n" if line else "\n" for line in code.splitlines())
    in_module = f"defmodule {name} do\n{inner}end\n"
    in_function = f"defmodule {name} do\n  def example do\n{deeper}  end\nend\n"
    if "defmodule" in code:
        return [code, in_module, in_function]
    if MODULE_BODY.match(code):
        return [in_module, in_function, code]
    return [in_function, in_module, code]


def parses(project, sources):
    """Which sources Elixir parses, in one `elixir` call."""
    script = ("for f <- System.argv(), do: IO.puts(if match?({:ok, _}, "
              "Code.string_to_quoted(File.read!(f))), do: \"ok\", else: \"no\")")
    out = subprocess.run(["elixir", "-e", script, *sources], cwd=project, capture_output=True, text=True)
    return [line == "ok" for line in out.stdout.splitlines()]


def credo(project, env, ebin, paths):
    """The findings of credo.exs on PATHS as (check, file, line, message). Credo finds nothing when
    it gets a folder with this config, so each file is named."""
    files = []
    for path in paths:
        for folder, _, names in sorted(os.walk(os.path.join(project, path))):
            files += sorted(os.path.relpath(os.path.join(folder, n), project) for n in names
                            if n.endswith((".ex", ".exs")))
    paths = files
    out = subprocess.run(
        ["elixir", "-pa", ebin, "-S", "mix", "do", "loadpaths", "--no-deps-check", "+", "credo",
         "--config-file", os.path.join(HERE, "credo.exs"), "--format", "json", "--no-color", "--all", *paths],
        cwd=project, capture_output=True, text=True, env={**os.environ, "MIX_ENV": env})
    start = out.stdout.find("{")
    if start < 0:
        sys.exit(f"credo gave no JSON:\n{out.stdout[-2000:]}\n{out.stderr[-2000:]}")
    issues = json.loads(out.stdout[start:])["issues"]
    return [(i["check"].replace("Elixir.", ""), i["filename"], i["line_no"], i["message"]) for i in issues]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--project", default=DEFAULT_PROJECT)
    parser.add_argument("--update", action="store_true")
    parser.add_argument("--keep", action="store_true", help="keep the example files, to debug")
    args = parser.parse_args()
    project = os.path.abspath(args.project)
    head = subprocess.run(["git", "-C", project, "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
    if head != PINNED:
        sys.exit(f"RESULT=FAIL ERROR={project} is at '{head}', not at {PINNED}. See the usage above.")
    build = subprocess.run([os.path.join(HERE, "build.sh"), project], capture_output=True, text=True)
    if build.returncode != 0:
        sys.exit(f"RESULT=FAIL ERROR=build.sh failed: {build.stderr.strip()}")
    env, ebin = build.stdout.split()

    root = os.path.join(project, EXAMPLES)
    shutil.rmtree(root, ignore_errors=True)
    try:
        cases, sources = [], []
        for number, (module, kind, index, code) in enumerate(examples()):
            for test in (False, True):
                folder = os.path.join(root, "test" if test else "lib")
                os.makedirs(folder, exist_ok=True)
                options = []
                for option, text in enumerate(wrappers(code, test)):
                    path = os.path.join(folder, f"example_{number}_{option}" + ("_test.exs" if test else ".ex"))
                    with open(path, "w") as file:
                        file.write(text)
                    options.append(path)
                cases.append((module, kind, index, options))
                sources += options
        ok = dict(zip(sources, parses(project, sources)))
        chosen = {}
        for module, kind, index, options in cases:
            usable = [p for p in options if ok.get(p)]
            for path in options:
                if not usable or path != usable[0]:
                    os.remove(path)
            chosen.setdefault((module, kind, index), [])
            if usable:
                chosen[(module, kind, index)].append(usable[0])
        found = credo(project, env, ebin, [EXAMPLES])
    finally:
        if not args.keep:
            shutil.rmtree(root, ignore_errors=True)

    lines, broken = [], []
    for (module, kind, index), paths in sorted(chosen.items()):
        label = f"example {module.split('.')[-1]} {kind.replace(' ', '-')} {index}"
        if not paths:
            lines.append(f"{label}: does not parse")
            continue
        relatives = {os.path.relpath(path, project) for path in paths}
        fired = any(check == module and file in relatives for check, file, _, _ in found)
        lines.append(f"{label}: {'fires' if fired else 'silent'}")
        if fired != (kind == "not preferred"):
            broken.append(f"{label}: {'fires' if fired else 'silent'}, its explanation says it should "
                          f"{'not ' if fired else ''}fire")
    for check, file, line, message in sorted(credo(project, env, ebin, CORPUS)):
        lines.append(f"corpus {check.split('.')[-1]} {file}:{line} {message}")

    print(f"{len(chosen)} examples, {sum(1 for l in lines if l.startswith('corpus'))} corpus findings")
    if broken:
        print("examples that break their own rule (known, kept in expected.txt):")
        print("\n".join("  " + b for b in broken))
    if args.update:
        os.makedirs(os.path.dirname(EXPECTED), exist_ok=True)
        with open(EXPECTED, "w") as file:
            file.write("\n".join(lines) + "\n")
        print(f"wrote {EXPECTED}\nRESULT=OK")
        return 0
    expected = open(EXPECTED).read().splitlines() if os.path.exists(EXPECTED) else []
    gone = [l for l in expected if l not in lines]
    new = [l for l in lines if l not in expected]
    for line in gone:
        print(f"- {line}")
    for line in new:
        print(f"+ {line}")
    print("RESULT=OK" if not gone and not new else "RESULT=FAIL")
    return 0 if not gone and not new else 1


sys.exit(main())
