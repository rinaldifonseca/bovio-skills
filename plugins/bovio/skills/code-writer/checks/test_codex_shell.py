"""Exercise the Codex lifecycle against a real Git checkout without installing Elixir in CI."""
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import codex_shell
import codex_compare


class ShellHooks(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.session = "fixture"
        self.checks = self.root / "checks"
        self.checks.mkdir()
        (self.checks / "bovio_project.sh").symlink_to(codex_shell.CHECKS / "bovio_project.sh")
        checker = self.checks / "check_file.sh"
        checker.write_text('#!/bin/sh\n[ "$1" = --check-only ] || exit 1\n'
                           'cat "$2" >> checked-before\nbasename "$3" >> checked-files\n'
                           'if grep -q bad "$3"; then echo "bad edit" >&2; exit 2; fi\n')
        checker.chmod(0o755)
        self.enter_patch(patch.object(codex_shell, "CHECKS", self.checks))
        self.enter_patch(patch.object(tempfile, "tempdir", tmp.name))
        (self.root / "apps/core/lib/core").mkdir(parents=True)
        (self.root / "mix.lock").write_text('"credo"')
        self.git("init", "-q")
        self.git("config", "user.email", "ci@example.org")
        self.git("config", "user.name", "Fixture")
        self.file = self.root / "with spaces.ex"
        self.file.write_text("committed")
        self.git("add", ".")
        self.git("commit", "-qm", "baseline")

    def enter_patch(self, context):
        context.start()
        self.addCleanup(context.stop)

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.root, check=True, capture_output=True)

    def hook(self, kind, call="id"):
        output = io.StringIO()
        with redirect_stdout(output):
            codex_shell.handle(dict(hook_event_name=kind, session_id=self.session,
                                    cwd=str(self.root), tool_use_id=call))
        return json.loads(output.getvalue()) if output.getvalue() else {}

    def test_dirty_file_batch_commit_and_read_only_commands(self):
        self.file.write_text("user change")
        self.git("add", str(self.file))
        self.hook("PreToolUse", "read")
        self.hook("PostToolUse", "read")
        self.assertFalse((self.root / "checked-files").exists())
        self.hook("PreToolUse", "write")
        self.file.write_text("bad edit")
        for name in ("one.ex", "two.exs", "three.ex", "four.exs"):
            (self.root / name).write_text("ok")
        self.git("add", "*.ex", "*.exs")
        self.git("commit", "-qm", "edit and commit")
        self.assertIn("bad edit", str(self.hook("PostToolUse", "write")))
        self.assertEqual((self.root / "checked-before").read_text(), "user change")
        self.assertEqual(len((self.root / "checked-files").read_text().splitlines()), 5)
        self.assertEqual(self.hook("Stop")["decision"], "block")
        self.assertIn("Unresolved", self.hook("Stop")["systemMessage"])
        self.hook("SessionEnd")

    def test_missing_post_and_overlapping_shell_calls(self):
        self.hook("PreToolUse", "first")
        self.file.write_text("intermediate")
        self.hook("PreToolUse", "second")
        self.file.write_text("bad")
        self.assertIn("bad edit", str(self.hook("PostToolUse", "second")))
        self.assertEqual((self.root / "checked-before").read_text(), "intermediate")
        self.assertEqual(self.hook("Stop")["decision"], "block")
        self.file.write_text("fixed")
        self.assertEqual(self.hook("Stop"), {})
        self.hook("SessionEnd")

    def test_ignores_deleted_ignored_and_symlink_targets(self):
        (self.root / ".gitignore").write_text("ignored.ex\n")
        self.hook("PreToolUse")
        self.file.unlink()
        (self.root / "ignored.ex").write_text("bad")
        (self.root / "link.ex").symlink_to(self.root / "ignored.ex")
        self.assertEqual(self.hook("PostToolUse"), {})
        self.assertFalse((self.root / "checked-files").exists())
        self.hook("Stop")
        self.hook("SessionEnd")


class CompareChanges(unittest.TestCase):
    def test_removing_doc_reports_new_diagnostic_on_surviving_line(self):
        with tempfile.TemporaryDirectory() as tmp:
            before, after, prior, current = (Path(tmp) / name for name in ("before", "after", "old", "new"))
            before.write_text("old function\n@doc false\nnew function\n")
            after.write_text("old function\nnew function\n")
            prior.write_text("[R] → file with spaces.ex:1:5 old finding\n")
            current.write_text(prior.read_text() + "[R] → file with spaces.ex:2:5 missing doc\n")
            output = io.StringIO()
            with redirect_stdout(output):
                codex_compare.main("findings", before, after, prior, current)
            self.assertEqual(output.getvalue().split(), ["2"])

    def test_format_checks_new_edits_and_preserves_existing_formatting(self):
        with tempfile.TemporaryDirectory() as tmp:
            before, after, formatted = (Path(tmp) / name for name in ("before", "after", "formatted"))
            before.write_text("old( x )\n")
            after.write_text("old( x )\nnew(x)\n")
            formatted.write_text("old(x)\nnew(x)\n")
            output = io.StringIO()
            with redirect_stdout(output):
                codex_compare.main("format", before, after, formatted)
            self.assertEqual(output.getvalue(), "")
            after.write_text("old( x )\nnew( x )\n")
            with redirect_stdout(output):
                codex_compare.main("format", before, after, formatted)
            self.assertIn("Formatting differs", output.getvalue())
            self.assertEqual(after.read_text(), "old( x )\nnew( x )\n")


if __name__ == "__main__":
    unittest.main()
