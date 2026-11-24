#!/usr/bin/env python3
"""Materialize emitter cases; deliberately does not compile or claim acceptance.

The guarded caller assembles productive.wat for cases marked requires_wasm_as,
then invokes RequiredSplitRuntime.lean's compiled driver with web_dir, request
and expected. Set LAKEPORT_TOOLCHAIN_CONFIG to each case's config before launch.
"""
import argparse
import json
from pathlib import Path


def materialize(destination, config):
    destination = Path(destination).resolve()
    tasks = Path('/home/ubuntu/.cache/lakeport/tasks').resolve()
    if tasks not in destination.parents or destination.exists():
        raise ValueError('requires a fresh directory under the disk-backed task root')
    cfg = json.loads(Path(config).read_text())
    if not isinstance(cfg.get('emsdkDir'), str) or not cfg['emsdkDir']:
        raise ValueError('config must identify the real emsdkDir')
    real_sdk = cfg['emsdkDir']
    destination.mkdir(parents=True)
    fake = destination / 'failing-sdk/upstream/bin/wasm-split'
    fake.parent.mkdir(parents=True)
    fake.write_text('#!/bin/sh\nif [ "${1-}" = "--version" ]; then printf "%s\\n" "fixture Binaryen version"; exit 0; fi\nprintf "%s\\n" "intentional split refusal" >&2\nexit 47\n')
    fake.chmod(0o700)
    (destination / 'productive.wat').write_text('''(module
 (memory (export "memory") 1)
 (func $l_App_Main_render (export "render") (param i32) (result i32)
  (call $l_App_Settings_view (local.get 0)))
 (func $l_App_Settings_view (param i32) (result i32)
  (i32.add (local.get 0) (call $l_App_Settings_helper (i32.const 7))))
 (func $l_App_Settings_helper (param i32) (result i32)
  (i32.mul (local.get 0) (i32.const 3))))
''')
    cases = [
        ('required-missing', 'required', 'wasm-split-not-installed', 'missing', 'empty'),
        ('automatic-missing', 'automatic', 'eager-core', 'missing', 'empty'),
        ('disabled-missing', 'disabled', 'eager-core', 'missing', 'empty'),
        ('required-malformed', 'required', 'inspect-failed', real_sdk, 'malformed'),
        ('required-empty', 'required', 'no-splittable-deferred-functions', real_sdk, 'empty'),
        ('required-binaryen-error', 'required', 'split-failed', str(destination / 'failing-sdk'), 'productive'),
        ('required-productive', 'required', 'split-active', real_sdk, 'productive'),
    ]
    records = []
    for name, request, expected, sdk, kind in cases:
        case = destination / name
        web = case / 'web'
        (web / 'wasm').mkdir(parents=True)
        settings = dict(cfg, emsdkDir=str(destination / 'missing-sdk') if sdk == 'missing' else sdk)
        (case / 'toolchain.json').write_text(json.dumps(settings, indent=2) + '\n')
        if kind != 'productive':
            (web / 'wasm/app_lp2.wasm').write_bytes(b'not-wasm' if kind == 'malformed' else bytes.fromhex('0061736d01000000'))
        (web / 'wasm/app_lp2.js').write_text('export default {};\n')
        records.append(dict(case=name, web_dir=str(web), config=str(case / 'toolchain.json'),
                            request=request, expected=expected, requires_wasm_as=kind == 'productive'))
    (destination / 'cases.json').write_text(json.dumps(dict(status='PREPARED_NOT_EXECUTED', cases=records), indent=2) + '\n')
    return records


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', required=True)
    parser.add_argument('--config', required=True)
    args = parser.parse_args()
    materialize(args.out, args.config)
