#!/usr/bin/env python3
"""Offline source checks. No OpenWrt checkout, signing key or hardware required."""
import argparse
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parent.parent


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(*args):
    return subprocess.check_output(args, cwd=ROOT)


def check_source(name, data):
    require(len(data) < 128 * 1024 and b'\0' not in data, f'Binary or large file: {name}')
    text = data.decode('utf-8')
    require('\r' not in text, f'Expected LF line endings: {name}')
    if name.endswith('.py'):
        compile(text, name, 'exec')
    if name.endswith('.sh'):
        subprocess.run(['bash', '-n'], input=data, check=True, cwd=ROOT)
    # Simple guardrails, not a substitute for reviewing the release diff.
    for pattern in (r'-----BEGIN [A-Z ]*PRIVATE KEY-----', r'(?i)(vless|trojan|ss|hysteria2)://',
                    r'(?i)\b(?:[a-f0-9]{2}:){5}[a-f0-9]{2}\b', r'\b192\.168\.\d+\.\d+\b',
                    r'(?i)[A-Z]:[\\/](?:Users|home)[\\/]', r'\bgh[pousr]_[A-Za-z0-9]{30,}'):
        require(not re.search(pattern, text), f'Review possible private data: {name}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--index', action='store_true', help='also inspect exactly what Git has staged')
    args = parser.parse_args()
    # Derive expected paths from the explicit allowlist, not a recursive filesystem walk.
    rules = (ROOT / '.gitignore').read_text(encoding='utf-8').splitlines()
    names = {line[2:] for line in rules if line.startswith('!/') and not line.endswith('/')}
    for name in sorted(names):
        path = ROOT / name
        require(path.is_file() and not path.is_symlink(), f'Missing or non-regular source: {name}')
        check_source(name, path.read_bytes())
    urls = run('bash', 'scripts/fetch.sh', 'list').decode().splitlines()
    require(len(urls) == 6 and len({line.split()[0] for line in urls}) == 6, 'Bad archive list')
    board = (ROOT / 'BOARD.sha256').read_text(encoding='ascii').splitlines()
    require(len(board) == 15 and all(re.fullmatch(r'[0-9a-f]{64}  [\w./-]+', x) for x in board), 'Bad board manifest')
    if args.index:
        entries = run('git', 'ls-files', '--stage', '-z').decode().split('\0')[:-1]
        tracked = set()
        for entry in entries:
            meta, name = entry.split('\t', 1)
            mode, oid, stage = meta.split()
            require(mode in ('100644', '100755') and stage == '0' and name in names, f'Unexpected index entry: {name}')
            blob = run('git', 'cat-file', 'blob', oid)
            require(blob == (ROOT / name).read_bytes(), f'Unstaged changes: {name}')
            tracked.add(name)
        require(names == tracked, f'Missing staged files: {sorted(names - tracked)}')
        for sample in ('.github/workflows/unreviewed.yml', 'keys/firmware.sec', 'archives/source.tar.gz', 'lede/.config', 'inputs/boot/boot.cmd',
                       'logs/build.log', 'upgrade/private.key', 'docs/backup.tar.gz', 'verified-lean-sysupgrade/rootfs.img'):
            run('git', 'check-ignore', '--no-index', sample)
    print(f'Checked {len(names)} source files, 6 archives and 15 board manifest entries (offline).')


if __name__ == '__main__':
    main()
