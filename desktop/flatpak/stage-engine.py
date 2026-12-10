"""Relocate the trusted, locally built Nix ELF engine into an isolated app dir.

The GUI uses the GNOME runtime; only the evaluator uses these private libraries.
Do not put its bundled glibc on the GUI's LD_LIBRARY_PATH.
"""
import os
from pathlib import Path
import shutil
import subprocess
import sys

engine, app = Path(sys.argv[1]), Path(sys.argv[2])
private = app / 'lib/exfol-engine'
private.mkdir(parents=True, exist_ok=True)
target = app / 'bin/exfol-next'
target.parent.mkdir(parents=True, exist_ok=True)
shutil.copy2(engine, target)
interpreter = subprocess.check_output(['patchelf', '--print-interpreter', engine], text=True).strip()
listing = subprocess.check_output(['ldd', engine], text=True)
if 'not found' in listing:
    raise SystemExit('Unresolved engine dependency: ' + listing)
paths = {Path(interpreter)}
for line in listing.splitlines():
    if '=>' in line:
        candidate = line.split('=>', 1)[1].strip().split()[0]
        if candidate.startswith('/'):
            paths.add(Path(candidate))
by_name = {}
for path in sorted(paths):
    if not str(path).startswith('/nix/store/'):
        raise SystemExit('Engine dependency escaped pinned Nix toolchain: ' + str(path))
    if path.name in by_name and path.resolve() != by_name[path.name].resolve():
        raise SystemExit('Conflicting ELF library names: ' + path.name)
    by_name[path.name] = path
    shutil.copyfile(path, private / path.name)
    os.chmod(private / path.name, 0o755)
# Each ELF searches only the adjacent private libraries before system defaults.
# The bundled loader must remain unmodified.
for path in [target] + [private / name for name in by_name if name != Path(interpreter).name]:
    subprocess.run(['patchelf', '--set-rpath', '$ORIGIN' if path.parent == private
                    else '$ORIGIN/../lib/exfol-engine', path], check=True)
    for needed in subprocess.check_output(['patchelf', '--print-needed', path], text=True).splitlines():
        if needed.startswith('/'):
            if Path(needed).name not in by_name:
                raise SystemExit('Unbundled absolute dependency: ' + needed)
            subprocess.run(['patchelf', '--replace-needed', needed, Path(needed).name, path], check=True)
subprocess.run(['patchelf', '--set-interpreter', '/app/lib/exfol-engine/' + Path(interpreter).name,
                target], check=True)
