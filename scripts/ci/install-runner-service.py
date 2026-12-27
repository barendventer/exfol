#!/usr/bin/env python3
"""Render a user timer; --install requires the operator's explicit approval."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess


def quote(value):
    if any(ord(c) < 32 for c in value):
        raise ValueError('Control characters are not supported in service paths')
    return '"' + value.replace('\\', '\\\\').replace('"', '\\"').replace('%', '%%').replace('$', '$$') + '"'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--install', action='store_true', help='Install and enable the user timer after approval')
    parser.add_argument('--output-dir', type=Path, help='Render files here without installing services')
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    nix = shutil.which('nix')
    if not nix:
        parser.error('nix must be available')
    service = root.joinpath('ci/runner/exfol-artifact-provision.service.in').read_text()
    for key, value in {'ROOT': str(root), 'NIX': nix, 'FLAKE': f'{root}#runner',
                       'SCRIPT': str(root / 'scripts/ci/runner-auto')}.items():
        rendered = quote(value)  # Validate control characters for every path.
        if key == 'ROOT':
            rendered = value.replace('%', '%%')
        service = service.replace(f'@{key}@', rendered)
    files = {'exfol-artifact-provision.service': service,
             'exfol-artifact-provision.timer': root.joinpath('ci/runner/exfol-artifact-provision.timer').read_text()}
    if args.install and args.output_dir:
        parser.error('--output-dir cannot be combined with --install')
    destination = (Path(os.environ.get('XDG_CONFIG_HOME', str(Path.home() / '.config'))) / 'systemd/user'
                   if args.install else args.output_dir)
    if destination:
        destination.mkdir(parents=True, exist_ok=True)
        for name, content in files.items():
            destination.joinpath(name).write_text(content)
        print(f'Rendered {len(files)} user units in {destination}')
    else:
        for name, content in files.items():
            print(f'# {name}\n{content}')
    if args.install:
        subprocess.run(['systemctl', '--user', 'daemon-reload'], check=True)
        subprocess.run(['systemctl', '--user', 'enable', '--now', 'exfol-artifact-provision.timer'], check=True)


if __name__ == '__main__':
    main()
