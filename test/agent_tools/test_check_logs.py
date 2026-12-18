"""Process-boundary regressions for summarized agent checks, not Exfol semantics."""

import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest


SCRIPT = Path(__file__).resolve().parents[2] / "scripts/agent-check.py"


class CheckLogs(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.directory = Path(self.temporary.name)
        self.environment = dict(os.environ, EXFOL_CHECK_LOG_DIR=str(self.directory))

    def tearDown(self):
        self.temporary.cleanup()

    def invoke(self, *args):
        return subprocess.run([sys.executable, str(SCRIPT), *args], env=self.environment,
                              capture_output=True, text=True, timeout=15)

    def check(self, source, label="test"):
        return self.invoke("run", label, "--", sys.executable, "-c", source)

    def latest(self, label="latest"):
        return json.loads((self.directory / (label + ".json")).read_text())

    def test_success_keeps_full_log_without_streaming_individual_tests(self):
        result = self.check("for n in range(1000): print('individual passing test', n)\nprint('1000 examples, 0 failures')")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("1000 examples, 0 failures", result.stdout)
        self.assertNotIn("individual passing test", result.stdout)
        record = self.latest()
        self.assertIn("individual passing test 999", Path(record["log"]).read_text())
        self.assertEqual(record["exit_code"], 0)
        self.assertEqual(record["status"], "finished")

    def test_failure_keeps_exit_status_and_bounded_expected_actual_evidence(self):
        result = self.check("import sys\nprint('1) important failure')\nprint('expected: 7')\nprint('but got: 5')\nprint('1 example, 1 failure')\nsys.exit(7)")
        self.assertEqual(result.returncode, 7)
        self.assertIn("expected: 7", result.stdout)
        self.assertIn("but got: 5", result.stdout)
        self.assertEqual(self.latest()["exit_code"], 7)

    def test_resource_failure_is_not_reported_as_a_semantic_result(self):
        result = self.check("import sys\nprint('Heap exhausted; maximum heap size reached')\nsys.exit(251)")
        self.assertEqual(result.returncode, 251)
        self.assertIn("resource exhaustion=yes", result.stdout)
        self.assertIn("No recognized test totals", result.stdout)

    def test_exit_zero_without_test_totals_does_not_claim_tests_ran(self):
        result = self.check("print('a successful build, not a test run')")
        self.assertEqual(result.returncode, 0)
        self.assertIn("No recognized test totals; exit status describes the command only.", result.stdout)

    def test_long_lines_are_preserved_on_disk_and_bounded_in_summary_and_view(self):
        result = self.check("import sys\nprint('error: ' + 'x' * 1000000)\nsys.exit(1)")
        self.assertEqual(result.returncode, 1)
        self.assertLess(len(result.stdout), 2500)
        log = Path(self.latest()["log"])
        self.assertGreater(log.stat().st_size, 1000000)
        view = self.invoke("log", "--lines", "1")
        self.assertEqual(view.returncode, 0, view.stderr)
        self.assertLess(len(view.stdout), 1000)

    def test_named_logs_and_targeted_line_numbered_excerpts(self):
        self.check("print('one\\ntwo\\nthree')", "build")
        build_log = self.latest("build")["log"]
        self.check("print('another run')", "test")
        view = self.invoke("log", "build", "--start", "2", "--lines", "1")
        self.assertIn("2: two", view.stdout)
        self.assertNotIn("3: three", view.stdout)
        matched = self.invoke("log", "--file", build_log, "--match", "THREE")
        self.assertIn("3: three", matched.stdout)
        self.assertNotEqual(self.latest()["log"], build_log)
        self.assertEqual(self.invoke("log", "--lines", "1000").returncode, 125)

    def test_missing_command_is_failure_with_a_retrievable_log(self):
        result = self.invoke("run", "build", "--", str(self.directory / "missing-command"))
        self.assertEqual(result.returncode, 127)
        self.assertIn("missing-command", Path(self.latest()["log"]).read_text())
        self.assertEqual(self.invoke("run", "../unsafe", "--", "true").returncode, 125)

    def test_interrupt_stops_child_and_records_nonzero_status(self):
        ready = self.directory / "ready"
        source = "from pathlib import Path; import os,time; Path(" + repr(str(ready)) + ").write_text(str(os.getpid())); time.sleep(60)"
        process = subprocess.Popen([sys.executable, str(SCRIPT), "run", "test", "--",
                                    sys.executable, "-c", source], env=self.environment,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        try:
            deadline = time.monotonic() + 5
            while not ready.exists() and time.monotonic() < deadline:
                time.sleep(0.01)
            self.assertTrue(ready.exists(), "child failed to start")
            process.send_signal(signal.SIGTERM)
            out, err = process.communicate(timeout=8)
            self.assertEqual(process.returncode, 143, out + err)
            self.assertEqual(self.latest()["exit_code"], 143)
            with self.assertRaises(ProcessLookupError):
                os.kill(int(ready.read_text()), 0)
        finally:
            if process.poll() is None:
                process.kill()
                process.communicate(timeout=3)


if __name__ == "__main__":
    unittest.main()
