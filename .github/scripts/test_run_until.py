"""Run with: python3 -m unittest discover .github/scripts"""

import fcntl
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("run_until.py")
DIGEST = "0" * 32


def run_until(seconds, *command, store="/nonexistent"):
    return subprocess.run(
        [sys.executable, SCRIPT, "--deadline", str(int(time.time()) + seconds)]
        + ["--store", store, "--", *command],
        capture_output=True,
        text=True,
        timeout=30,
    )


@unittest.skipUnless(Path("/proc/locks").exists(), "needs Linux's /proc/locks")
class RunUntil(unittest.TestCase):
    def test_a_command_that_ends_in_time_keeps_its_output_and_status(self):
        result = run_until(20, "sh", "-c", "echo out; exit 3")
        self.assertEqual((result.stdout, result.returncode), ("out\n", 3))
        self.assertEqual(result.stderr, "")

    def test_the_deadline_names_what_nix_holds_a_lock_on(self):
        with tempfile.TemporaryDirectory() as store:
            held = Path(store, f"{DIGEST}-lean4-mathlib-4.33.1.lock")
            # A failed build leaves its lock file, and a source can be a lockfile.
            Path(store, f"{DIGEST}-failed-1.0.lock").touch()
            Path(store, f"{DIGEST}-Cargo.lock").touch()
            with held.open("w") as file:
                fcntl.flock(file, fcntl.LOCK_EX)
                result = run_until(2, "sleep", "60", store=store)
        self.assertEqual(result.returncode, 124)
        self.assertIn("::error::", result.stderr)
        self.assertIn("lean4-mathlib-4.33.1", result.stderr)
        self.assertNotIn("failed-1.0", result.stderr)
        self.assertNotIn("Cargo", result.stderr)

    def test_the_deadline_stops_the_children_of_the_command_too(self):
        with tempfile.TemporaryDirectory() as directory:
            started, late = Path(directory, "started"), Path(directory, "late")
            script = f"touch {started}; (sleep 4; touch {late}) & wait"
            run_until(2, "sh", "-c", script, store=directory)
            time.sleep(4)
            self.assertTrue(started.exists())
            self.assertFalse(late.exists())

    def test_a_child_may_finish_its_upload_after_the_command_ended(self):
        with tempfile.TemporaryDirectory() as directory:
            uploaded = Path(directory, "uploaded")
            child = f"trap 'sleep 1; touch {uploaded}; exit' TERM; while :; do sleep 0.1; done"
            run_until(2, "sh", "-c", f"({child}) & sleep 60", store=directory)
            self.assertTrue(uploaded.exists())

    def test_a_command_ended_by_a_signal_has_the_status_a_shell_gives(self):
        self.assertEqual(run_until(20, "sh", "-c", "kill -KILL $$").returncode, 137)

    def test_nothing_starts_after_the_deadline(self):
        with tempfile.TemporaryDirectory() as store:
            result = run_until(-1, "echo", "started", store=store)
        self.assertEqual((result.stdout, result.returncode), ("", 124))
        self.assertIn("::error::", result.stderr)


if __name__ == "__main__":
    unittest.main()
