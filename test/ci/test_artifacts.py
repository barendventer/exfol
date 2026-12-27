"""Process-boundary checks for commit inventories and artifact provenance."""
import hashlib
import importlib.util
import io
import os
import json
import pathlib
import shutil
import subprocess
import tempfile
import sys
import unittest
from unittest import mock

SOURCE = pathlib.Path(__file__).resolve().parents[2]

class ArtifactTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = pathlib.Path(self.temporary.name)/'repo'
        self.root.mkdir()
        self.out = pathlib.Path(self.temporary.name)/'output'
        (self.root/'scripts/ci').mkdir(parents=True)
        for name in ['inventory.py','manifest.py']:
            shutil.copy(SOURCE/'scripts/ci'/name,self.root/'scripts/ci'/name)
        (self.root/'flake.lock').write_text('{}\n')
        (self.root/'notes.md').write_text('notes\n')
        self.git('init','-q')
        self.git('add','.')
        self.git('-c','user.name=CI test','-c','user.email=ci@example.invalid',
                 'commit','-qm','fixture')

    def git(self,*args):
        return subprocess.check_output(['git','-C',str(self.root),*args],text=True).strip()

    def script(self,name):
        return subprocess.run(['python3',str(self.root/'scripts/ci'/name),str(self.out)],
                              capture_output=True,text=True)

    def test_inventory_matches_commit_and_ignores_untracked_files(self):
        (self.root/'untracked.md').write_text('not part of commit')
        result=self.script('inventory.py')
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual((self.out/'tracked-files.txt').read_text().splitlines(),
                         sorted(self.git('ls-tree','-r','--name-only','HEAD').splitlines()))
        self.assertEqual((self.out/'documentation-files.txt').read_text(),'notes.md\n')

    def test_inventory_rejects_staged_paths_not_in_commit(self):
        (self.root/'new.md').write_text('new')
        self.git('add','new.md')
        result=self.script('inventory.py')
        self.assertNotEqual(result.returncode,0)
        self.assertIn('differ from HEAD',result.stderr)

    def test_manifest_retains_failure_status_and_checksums(self):
        (self.out/'evidence').mkdir(parents=True)
        (self.out/'wasm').mkdir()
        (self.out/'evidence/tests.status').write_text('1\n')
        payload=self.out/'evidence/tests.log'
        payload.write_bytes(b'known required gap\n')
        result=self.script('manifest.py')
        self.assertEqual(result.returncode,0,result.stderr)
        manifest=json.loads((self.out/'manifest.json').read_text())
        self.assertEqual(manifest['source_commit'],self.git('rev-parse','HEAD'))
        self.assertEqual(manifest['steps']['tests'],1)
        self.assertEqual(manifest['files']['evidence/tests.log']['sha256'],
                         hashlib.sha256(payload.read_bytes()).hexdigest())
        self.assertNotIn('manifest.json',manifest['files'])
        self.assertFalse(manifest['artifact_groups']['wasm']['available'])

    def test_partial_manifest_identifies_evidence_when_bootstrap_never_started(self):
        self.out.mkdir()
        with mock.patch.dict(os.environ,{'GITHUB_RUN_ID':'123','GITHUB_RUN_ATTEMPT':'2'}):
            result=self.script('manifest.py')
        self.assertEqual(result.returncode,0,result.stderr)
        manifest=json.loads((self.out/'manifest.json').read_text())
        evidence=manifest['artifact_groups']['evidence']
        self.assertEqual(evidence['name'],f'evidence-{self.git("rev-parse","HEAD")}-123-2')
        self.assertEqual(evidence['metadata'],'manifest.json')
        self.assertTrue(evidence['available'])
        self.assertEqual(manifest['steps'],{})

    def test_workflow_manifest_driver_can_describe_a_different_source_checkout(self):
        driver=pathlib.Path(self.temporary.name)/'workflow-manifest.py'
        shutil.copy(SOURCE/'scripts/ci/manifest.py',driver)
        (self.root/'scripts/ci/manifest.py').write_text('raise SystemExit("old driver must not run")\n')
        self.git('add','.')
        self.git('-c','user.name=CI test','-c','user.email=ci@example.invalid','commit','-qm','older driver')
        self.out.mkdir()
        result=subprocess.run([sys.executable,str(driver),str(self.out)],capture_output=True,text=True,
            env={**os.environ,'EXFOL_SOURCE_ROOT':str(self.root),'GITHUB_RUN_ID':'123','GITHUB_RUN_ATTEMPT':'3'})
        self.assertEqual(result.returncode,0,result.stderr)
        manifest=json.loads((self.out/'manifest.json').read_text())
        commit=self.git('rev-parse','HEAD')
        self.assertEqual(manifest['source_commit'],commit)
        self.assertEqual(manifest['artifact_groups']['evidence']['name'],f'evidence-{commit}-123-3')

    def test_bounded_logs_keep_head_tail_and_drain_entire_stream(self):
        spec=importlib.util.spec_from_file_location('agent_check',SOURCE/'scripts/agent-check.py')
        module=importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        output=io.BytesIO()
        payload=b'head'+b'x'*100000+b'tail'
        self.assertEqual(module.bounded_copy(io.BytesIO(payload),output,1024),len(payload))
        self.assertTrue(output.getvalue().startswith(b'head'))
        self.assertTrue(output.getvalue().endswith(b'tail'))
        self.assertLess(len(output.getvalue()),1200)

    def test_bounded_logger_preserves_failure_exit_status(self):
        logs=pathlib.Path(self.temporary.name)/'logs'
        result=subprocess.run([sys.executable,str(SOURCE/'scripts/agent-check.py'),
            'run','bounded-failure','--',sys.executable,'-c',
            'import sys; print("x"*100000); sys.exit(7)'],capture_output=True,text=True,
            env={**os.environ,'EXFOL_CHECK_LOG_DIR':str(logs),'EXFOL_CHECK_MAX_LOG_BYTES':'1024'})
        self.assertEqual(result.returncode,7,result.stderr)
        record=json.loads((logs/'bounded-failure.json').read_text())
        self.assertEqual(record['exit_code'],7)
        self.assertTrue(record['log_truncated'])
        self.assertGreater(record['original_log_bytes'],100000)
        self.assertLess(pathlib.Path(record['log']).stat().st_size,1200)

if __name__ == '__main__': unittest.main()
