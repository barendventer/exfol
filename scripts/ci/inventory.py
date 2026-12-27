#!/usr/bin/env python3
"""Publish exact tracked paths and verify them against the commit, not a walk."""
import pathlib
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parents[2]
output = pathlib.Path(sys.argv[1]).resolve()
output.mkdir(parents=True, exist_ok=True)
def git(*args):
    return subprocess.check_output(['git', '-C', str(root), *args])
tracked = sorted(git('ls-files', '-z').decode().rstrip('\0').split('\0'))
committed = sorted(git('ls-tree', '-rz', '--name-only', 'HEAD').decode().rstrip('\0').split('\0'))
if tracked != committed:
    raise SystemExit('Tracked paths differ from HEAD; commit before publishing inventories.')
if any('\n' in path or '\r' in path for path in tracked):
    raise SystemExit('Line-delimited inventory cannot represent newline paths.')
documentation = [p for p in tracked if pathlib.Path(p).suffix.lower() in
                 {'.md', '.rst', '.adoc', '.txt', '.html'}]
for name, paths in [('tracked-files.txt', tracked), ('documentation-files.txt', documentation)]:
    (output/name).write_text(''.join(path+'\n' for path in paths))
(output/'commit.txt').write_bytes(git('rev-parse', 'HEAD'))
