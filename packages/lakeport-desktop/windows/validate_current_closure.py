#!/usr/bin/env python3
"""Fail closed on drift in the selected ordinary emitted-C framework receipt."""
import hashlib
import json
import pathlib
import os
import sys


def digest(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def validate(repo, config_path=None):
    config = json.loads(pathlib.Path(config_path or repo / '.lakeport/toolchain.json').read_text())
    base = pathlib.Path(config['closureReleaseDir']).resolve()
    receipt = base / 'receipt.json'
    data = json.loads(receipt.read_text())
    require(data['schema'] == 'lakeport.current-runtime-closure/1', 'receipt schema')
    expected = {}
    def check(path, sha):
        require(digest(path) == sha, f'stale input: {path}')
    for module in data['modules']:
        check(module['source'], module['source_sha256'])
        name = module['module']
        require(name != 'LakeportAppRoot' and not name.startswith('App.') and name != 'App', 'application in framework')
        path = base / 'c' / (name + '.c')
        sha = module['artifacts'][str(path)]
        check(path, sha)
        expected[path.name] = sha
    actual = {p.name for p in (base / 'c').glob('*.c')}
    require(actual == set(expected), 'unreceipted or missing emitted C')
    for key in ('tools_sha256', 'upstream_olean_sha256'):
        for path, sha in data[key].items():
            check(path, sha)
    print(base / 'c')


if __name__ == '__main__':
    try:
        validate(pathlib.Path(__file__).resolve().parents[3], os.environ.get('LAKEPORT_TOOLCHAIN_CONFIG'))
    except (AssertionError, KeyError, OSError, ValueError) as error:
        sys.exit(f'current Windows closure refused: {error}')
