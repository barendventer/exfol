"""Host queue-controller tests: no GitHub authentication or Podman required."""
import importlib.machinery
import importlib.util
from pathlib import Path
import tempfile
import subprocess
import sys
import unittest
import time

ROOT = Path(__file__).resolve().parents[2]
loader = importlib.machinery.SourceFileLoader('runner_auto', str(ROOT / 'scripts/ci/runner-auto'))
spec = importlib.util.spec_from_loader(loader.name, loader)
auto = importlib.util.module_from_spec(spec)
loader.exec_module(auto)


def run_fixture(**updates):
    value = {'id': 10, 'run_attempt': 1, 'event': 'push', 'head_branch': 'master',
             'path': auto.WORKFLOW, 'head_sha': 'a' * 40,
             'repository': {'full_name': auto.REPO}, 'head_repository': {'full_name': auto.REPO},
             'actor': {'login': auto.OWNER}, 'triggering_actor': {'login': auto.OWNER}}
    value.update(updates)
    return value


def job_fixture(**updates):
    value = {'id': 20, 'name': 'artifacts', 'status': 'queued', 'labels': ['exfol-artifacts-10-1']}
    value.update(updates)
    return value


class Fake(auto.Controller):
    def __init__(self, directory, clock=lambda: 1000):
        super().__init__(directory, clock)
        self.run = run_fixture()
        self.job = job_fixture()
        self.box = None
        self.runners = []
        self.calls = []
        self.comparison = 'ahead'
        self.start_error = False

    def container(self):
        return self.box

    def registrations(self):
        return self.runners

    def api(self, path):
        self.calls.append(('api', path))
        if path.startswith('actions/workflows/'):
            return {'workflow_runs': [self.run]}
        if path.startswith('actions/runs/'):
            return {'jobs': [self.job]}
        if path.startswith('actions/jobs/'):
            return self.job
        if path.startswith('compare/'):
            return {'status': self.comparison}
        raise AssertionError(path)

    def lifecycle(self, action, *args, target=None):
        self.calls.append((action, *args))
        if action == 'start' and self.start_error:
            raise auto.CommandError('simulated failure')

    def command(self, args, **kwargs):
        self.calls.append(('command', *args))
        return 'bounded runner log'

    def owned(self, running=True):
        active = self.state['active']
        self.box = {'Created': '1970-01-01T00:16:40Z', 'State': {'Running': running}, 'Config': {'Labels': {
            'io.exfol.ci.owner': auto.MANAGER, 'io.exfol.ci.job': active['key']}}}


class ProvisioningTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.c = Fake(self.directory)

    def test_trust_checks_reject_every_boundary_change(self):
        self.assertTrue(auto.eligible(run_fixture()))
        for key, value in {'event': 'pull_request', 'head_branch': 'topic', 'path': 'other.yml',
                           'head_sha': 'bad', 'repository': {'full_name': 'other/repo'},
                           'head_repository': {'full_name': 'fork/exfol'},
                           'actor': {'login': 'other'}, 'triggering_actor': {'login': 'other'}}.items():
            with self.subTest(key=key):
                self.assertFalse(auto.eligible(run_fixture(**{key: value})))

    def test_launch_exact_attempt_once_and_preserve_restart_state(self):
        self.c.reconcile()
        self.assertIn(('start', 'exfol-artifacts-10-1'), self.c.calls)
        self.c.owned()
        restarted = Fake(self.directory)
        restarted.box = self.c.box
        restarted.reconcile()
        self.assertFalse(any(call[0] == 'start' for call in restarted.calls))
        self.assertEqual(restarted.state['active']['job_id'], 20)

    def test_decline_wrong_labels_untrusted_history_and_claimed_jobs(self):
        for field, value in [('labels', ['exfol-artifacts']), ('status', 'in_progress'), ('name', 'other')]:
            self.c.job = job_fixture(**{field: value})
            self.c.reconcile()
            self.assertNotIn('active', self.c.state)
        self.c.job = job_fixture()
        self.c.comparison = 'diverged'
        self.c.reconcile()
        self.assertNotIn('active', self.c.state)

    def test_pause_does_not_query_or_launch_but_still_cleans_finished_runner(self):
        self.directory.joinpath('paused').touch()
        self.c.reconcile()
        self.assertEqual(self.c.calls, [])
        self.directory.joinpath('paused').unlink()
        self.c.reconcile()
        self.c.owned(False)
        self.directory.joinpath('paused').touch()
        self.c.reconcile()
        self.assertIn(('remove',), self.c.calls)
        self.assertNotIn('active', self.c.state)

    def test_other_runner_is_never_removed_or_replaced(self):
        self.c.box = {'State': {'Running': False}, 'Config': {'Labels': {}}}
        self.c.reconcile()
        self.assertEqual(self.c.calls, [])

    def test_failed_launch_cleanup_cooldown_and_retry_limit_survive_restart(self):
        self.c.start_error = True
        with self.assertRaises(auto.CommandError):
            self.c.reconcile()
        self.c.reconcile()  # no container: reconcile intent, remove stale registration
        self.assertNotIn('active', self.c.state)
        restarted = Fake(self.directory)
        restarted.reconcile()
        self.assertFalse(any(call[0] == 'start' for call in restarted.calls))
        restarted.clock = lambda: 2000
        restarted.state['attempts']['10.1.20']['launches'] = 3
        restarted.reconcile()
        self.assertFalse(any(call[0] == 'start' for call in restarted.calls))

    def test_cancelled_queue_idle_timeout_and_hard_lifetime(self):
        for age, status, busy, should_stop in [(700, 'queued', False, True),
                (700, 'in_progress', True, False), (13000, 'in_progress', True, True)]:
            with self.subTest(age=age, status=status):
                self.c.state = {'attempts': {}}
                self.c.box = None
                self.c.calls = []
                self.c.job = job_fixture()
                self.c.runners = []
                self.c.clock = lambda: 1000
                self.c.reconcile()
                self.c.owned()
                self.c.clock = lambda: 1000 + age
                self.c.job['status'] = status
                self.c.runners = [{'busy': busy}]
                self.c.reconcile()
                self.assertEqual(('stop',) in self.c.calls, should_stop)

    def test_completed_job_gets_deregistration_grace_then_cleanup(self):
        self.c.reconcile()
        self.c.owned()
        self.c.job['status'] = 'completed'
        self.c.reconcile()
        self.assertNotIn(('stop',), self.c.calls)
        self.c.clock = lambda: 1200
        self.c.reconcile()
        self.assertIn(('stop',), self.c.calls)

    def test_command_timeout_terminates_pipe_holding_descendants(self):
        controller = auto.Controller(self.directory)
        started = time.monotonic()
        code = 'import subprocess,time; subprocess.Popen(["sleep","30"]); time.sleep(30)'
        with self.assertRaises(auto.CommandError):
            controller.command([sys.executable, '-c', code], timeout=0.1)
        self.assertLess(time.monotonic() - started, 5)

    def test_service_preview_is_not_installed_and_has_an_absolute_working_directory(self):
        output = self.directory / 'units'
        result = subprocess.run([sys.executable, str(ROOT / 'scripts/ci/install-runner-service.py'),
            '--output-dir', str(output)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        service = output.joinpath('exfol-artifact-provision.service').read_text()
        self.assertIn(f'WorkingDirectory={ROOT}\n', service)
        self.assertIn('NoNewPrivileges=true', service)
        self.assertNotIn('@ROOT@', service)
        self.assertTrue(output.joinpath('exfol-artifact-provision.timer').exists())

    def test_pause_succeeds_while_a_reconcile_holds_the_lock(self):
        with auto.locked(self.directory):
            result = subprocess.run([sys.executable, str(ROOT / 'scripts/ci/runner-auto'),
                'pause', '--state-dir', str(self.directory)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.directory / 'paused').exists())

    def test_live_or_busy_registration_does_not_get_replaced(self):
        for registration in [{'status': 'online', 'busy': False}, {'status': 'offline', 'busy': True}]:
            self.c.runners = [registration]
            self.c.reconcile()
            self.assertEqual(self.c.calls, [])

    def test_api_outage_fails_closed_without_provisioning(self):
        def unavailable(path):
            raise auto.CommandError('simulated API outage')
        self.c.api = unavailable
        with self.assertRaises(auto.CommandError):
            self.c.reconcile()
        self.assertNotIn('active', self.c.state)

    def test_single_host_lock(self):
        with auto.locked(self.directory) as first:
            with auto.locked(self.directory) as second:
                self.assertTrue(first)
                self.assertFalse(second)

    def test_recover_labelled_container_after_state_loss(self):
        self.c.reconcile()
        self.c.owned()
        self.c.state = {'attempts': {}}
        self.c.reconcile()
        self.assertEqual(self.c.state['active']['key'], '10.1.20')
        self.assertEqual(self.c.state['active']['created'], 1000)


if __name__ == '__main__':
    unittest.main()
