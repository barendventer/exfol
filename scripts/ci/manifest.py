#!/usr/bin/env python3
"""Describe available files and failures; absent outputs never imply success."""
import hashlib
import json
import os
import pathlib
import platform
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parents[2]
output = pathlib.Path(sys.argv[1]).resolve()
def git(*args):
    return subprocess.check_output(['git','-C',str(root),*args],text=True).strip()
statuses = {}
for path in sorted((output/'evidence').glob('*.status')):
    statuses[path.stem] = int(path.read_text())
files = {}
for path in sorted(output.rglob('*')):
    if path.is_file() and path.name != 'manifest.json':
        with path.open('rb') as stream:
            digest = hashlib.file_digest(stream,'sha256').hexdigest()
        files[path.relative_to(output).as_posix()] = {
            'sha256':digest,
            'bytes':path.stat().st_size}
manifest = {
    'schema':1, 'source_commit':git('rev-parse','HEAD'),
    'source_tree':git('rev-parse','HEAD^{tree}'),
    'dirty':bool(git('status','--porcelain')), 'platform':platform.platform(),
    'machine':platform.machine(),
    'flake_lock_sha256':hashlib.sha256((root/'flake.lock').read_bytes()).hexdigest(),
    'workflow':{key:os.getenv(key) for key in ['GITHUB_REPOSITORY','GITHUB_WORKFLOW',
        'GITHUB_RUN_ID','GITHUB_RUN_ATTEMPT','GITHUB_SHA','GITHUB_REF','GITHUB_EVENT_NAME']},
    'artifact_groups':['wasm','playground','engine-source','native','editor-syntax',
        'sources','inventories','evidence'],
    'retention_days':14, 'steps':statuses, 'files':files,
    'invocations':{'wasm':'node wasi-probe.mjs exfol.wasm source.exfol "(3=>9) 3"',
        'native':'xz -dc closure.nar.xz | nix-store --import; see native/package-path.txt'},
    'deferred':{
        'flatpak':'Existing packager needs a GNOME runtime and Flatpak integration; not run inside the unprivileged worker.',
        'api-docs':'Deferred until a standalone Haddock distribution is validated.',
        'sealed-modules':'No stable Next separate-compilation package; source examples and library are included.',
        'vsix':'Syntax source is provided; no pinned VSIX packager currently exists.'}}
(output/'manifest.json').write_text(json.dumps(manifest,indent=2,sort_keys=True)+'\n')
