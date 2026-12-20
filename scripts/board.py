#!/usr/bin/env python3
"""Materialize only the pinned board blobs, never files from a working tree."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
UPSTREAM = 'https://github.com/spance/tb-rk3399prod-openwrt.git'
REVISION = '7d9c7613463da5433530d22308f518fe86fd26e0'


def git(repo, *args):
    return subprocess.check_output(['git', '--no-replace-objects', '-C', str(repo), *args])


def read_inputs(repo):
    blobs = {}
    for line in (ROOT / 'BOARD.sha256').read_text(encoding='ascii').splitlines():
        digest, name = line.split('  ', 1)
        if not re.fullmatch(r'[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+', name) or any(
                part in ('.', '..') for part in name.split('/')) or name in blobs:
            raise ValueError(f'Invalid board path: {name}')
        blob = git(repo, 'cat-file', 'blob', f'{REVISION}:{name}')
        if hashlib.sha256(blob).hexdigest() != digest:
            raise ValueError(f'Board input checksum mismatch: {name}')
        blobs[name] = blob
    if len(blobs) != 15:
        raise ValueError('Incomplete board manifest')
    return blobs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--repo', type=Path, help='local Git repo containing the pinned revision')
    parser.add_argument('--check', action='store_true', help='verify without writing inputs/')
    args = parser.parse_args()
    dest = ROOT / 'inputs'
    if not args.check and (dest.exists() or dest.is_symlink()):
        raise SystemExit('Refusing to replace inputs/. Use a fresh checkout.')
    if args.repo:
        blobs = read_inputs(args.repo)
    else:
        with tempfile.TemporaryDirectory(prefix='toybrick-board-') as tmp:
            git(tmp, 'init', '--quiet', '--bare')
            git(tmp, 'fetch', '--quiet', '--depth=1', '--no-tags', UPSTREAM, REVISION)
            blobs = read_inputs(tmp)
    if not args.check:
        with tempfile.TemporaryDirectory(dir=ROOT, prefix='.board-') as tmp:
            stage = Path(tmp) / 'inputs'
            for name, blob in blobs.items():
                target = stage / name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(blob)
            stage.rename(dest)
    print(f'Board: {len(blobs)} verified inputs at {REVISION}')


if __name__ == '__main__':
    main()
