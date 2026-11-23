#!/usr/bin/env python3
"""Observe source-bound Windows refusals in an owned package copy.

Exit/fatal diagnostics do not prove absence of runtime/DLL initialization.
A valid headless PNG case prevents an always-refusing host from passing.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shlex
import signal
import shutil
import subprocess

from host_source_pins import required_source_paths

REPO_ROOT = Path(__file__).resolve().parents[3]
TASK_ROOT = Path('/home/ubuntu/.cache/lakeport/tasks')
HOST = 'windows-dev'
REMOTE_TIMEOUT, SSH_TIMEOUT = 210, 240
MIN_REMOTE_FREE_MIB = 5120
CLI_CASES = [
    ('width-missing', ['--width']), ('unknown', ['--unknown']),
    ('width-u32-overflow', ['--width','4294967296']), ('width-limit', ['--width','16385']),
    ('height-negative', ['--height','-1']), ('epoch-trailing', ['--epoch','1,2,3junk']),
    ('click-u32-overflow', ['--click-serial','4294967296']), ('input-missing', ['--input-serial','1']),
    ('animation-nan', ['--anim-ms','NaN']), ('smoke-infinity', ['--smoke-seconds','inf']),
]
METADATA_CASES = [
    ('metadata-empty', '{}'),
    ('metadata-duplicate', '{"schema":"lakeport.windows-app/2","schema":"lakeport.windows-app/2"}'),
    ('metadata-nul-key', '{"name\\u0000spoof":"x"}'),
    ('metadata-truncated', '{"name":"unterminated}'), ('metadata-missing', None),
]
CASE_IDS = [name for name, _ in CLI_CASES + METADATA_CASES]


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result: raise ValueError('duplicate receipt key: '+key)
        result[key] = value
    return result


def remote_path(value):
    if not isinstance(value, str) or not re.fullmatch(r'[A-Za-z0-9_:/.-]+', value):
        raise ValueError('unsupported remote path')
    if not (value.startswith('/') or re.match(r'^[A-Za-z]:/',value)) or '..' in PurePosixPath(value).parts:
        raise ValueError('remote path must be absolute without traversal')
    return value.rstrip('/')


def validate_receipt(receipt, remote_base, source_root):
    if not isinstance(receipt, dict) or receipt.get('schema') != 'lakeport.windows-desktop-receipt/1':
        raise ValueError('source-built Windows desktop receipt required')
    for key, expected in [('builder','packages/lakeport-desktop/windows/build_windows_app.sh'),
                          ('app_name','lakeport-chat'), ('host_mode','lakeport_windows_host_d2d'), ('remote_host',HOST)]:
        if receipt.get(key) != expected: raise ValueError('receipt mismatch: '+key)
    if receipt.get('dev_module_enabled') is not False: raise ValueError('production host receipt required')
    if receipt.get('mode') not in ('debug','release'): raise ValueError('explicit debug/release build mode required')
    base, remote = remote_path(remote_base), remote_path(receipt.get('remote_dir'))
    if remote == base or not remote.startswith(base+'/'): raise ValueError('remote package is outside selected build base')
    outputs, inputs = receipt.get('outputs'), receipt.get('inputs')
    if not isinstance(outputs,dict) or not isinstance(inputs,dict): raise ValueError('missing receipt input/output bindings')
    for value in [receipt.get('executable_sha256'), outputs.get('lakeport_app_json_sha256')]:
        if not isinstance(value,str) or not re.fullmatch('[0-9a-f]{64}',value): raise ValueError('missing artifact digest')
    if not isinstance(receipt.get('out_path'),str): raise ValueError('missing local executable')
    exe = Path(receipt['out_path'])
    if not exe.is_file() or exe.is_symlink() or digest(exe) != receipt['executable_sha256']: raise ValueError('local executable digest mismatch')
    pins = inputs.get('host_source_pins')
    if not isinstance(pins,dict) or not pins: raise ValueError('missing host source pins')
    mapped = set()
    for path, expected in pins.items():
        if not isinstance(path,str): raise ValueError('invalid host source pin')
        _, sep, rel = path.partition('/packages/')
        if not sep or rel.startswith('/') or '..' in PurePosixPath(rel).parts or not re.fullmatch('[0-9a-f]{64}',str(expected)): raise ValueError('unmappable host source pin')
        local = source_root/'packages'/rel
        if not local.resolve().is_relative_to((source_root/'packages').resolve()) or local.is_symlink() or not local.is_file() or digest(local) != expected: raise ValueError('current host source mismatch: '+rel)
        if rel in mapped: raise ValueError('duplicate mapped host source pin: '+rel)
        mapped.add(rel)
    required = {str(p.relative_to(source_root/'packages')) for p in required_source_paths(source_root)}
    missing = required - mapped
    if missing: raise ValueError('required resident source pins missing: '+', '.join(sorted(missing)))
    return base, remote


def make_script(receipt, base, remote):
    q = shlex.quote
    exe_sha, metadata_sha = receipt['executable_sha256'], receipt['outputs']['lakeport_app_json_sha256']
    script = f'''set -eu
export MSYS2_ARG_CONV_EXCL="*"
command -v timeout >/dev/null
source_root=$(cd {q(remote)} && pwd -P)
allowed_root=$(cd {q(base)} && pwd -P)
case "$source_root/" in "$allowed_root/"*) ;; *) exit 76 ;; esac
package=$(cd "$source_root/dist/windows" && pwd -P)
case "$package/" in "$source_root/"*) ;; *) exit 76 ;; esac
check_resources() {{
  awk '/^MemFree:/ {{ found=1; if ($2 < {MIN_REMOTE_FREE_MIB * 1024}) exit 75 }} END {{ if (!found) exit 75 }}' /proc/meminfo
  test "$(df -Pk "$source_root" | awk 'NR==2 {{print $4}}')" -ge 10485760
}}
check_resources
for f in lakeport-chat.exe lakeport-app.json; do test ! -L "$package/$f"; done
check_source() {{
  test "$(sha256sum "$package/lakeport-chat.exe" | cut -d' ' -f1)" = {q(exe_sha)}
  test "$(sha256sum "$package/lakeport-app.json" | cut -d' ' -f1)" = {q(metadata_sha)}
}}
check_source
links=$(find "$package" -type l -print)
test -z "$links"
size_line=$(du -sk "$package")
package_kib=$(printf '%s\\n' "$size_line" | awk '{{print $1}}')
case "$package_kib" in ''|*[!0-9]*) exit 75 ;; esac
test "$(df -Pk "$source_root" | awk 'NR==2 {{print $4}}')" -ge "$((10485760 + package_kib))"
scratch=$(mktemp -d "$source_root/.config-refusals.XXXXXX")
cleanup() {{ case "$scratch" in "$source_root"/.config-refusals.*) rm -rf -- "$scratch" ;; *) exit 76 ;; esac; }}
trap cleanup EXIT
trap 'exit 124' TERM INT HUP
cp -a "$package/." "$scratch/"
cd "$scratch"
test "$(sha256sum lakeport-chat.exe | cut -d' ' -f1)" = {q(exe_sha)}
test "$(sha256sum lakeport-app.json | cut -d' ' -f1)" = {q(metadata_sha)}
rm -f valid.png baseline.log case.log unused.png
check_resources
set +e
timeout --kill-after=5s 30s ./lakeport-chat.exe --screenshot valid.png --width 64 --height 64 --no-flush-effects > baseline.log 2>&1
rc=$?
set -e
tail -c 65536 baseline.log
test "$rc" = 0
test "$(head -c 8 valid.png | od -An -tx1 | tr -d ' \\n')" = 89504e470d0a1a0a
printf 'BASELINE_PNG_SHA256 %s\\n' "$(sha256sum valid.png | cut -d' ' -f1)"
echo 'PASS baseline_png'
check_refusal() {{
  label=$1; shift
  check_resources
  set +e
  timeout --kill-after=5s 5s ./lakeport-chat.exe "$@" > case.log 2>&1
  rc=$?
  set -e
  tail -c 65536 case.log
  test "$rc" = 2
  grep -q 'fatal:' case.log
  test ! -e unused.png
  printf '\\nPASS case=%s rc=2\\n' "$label"
}}
'''
    for name,args in CLI_CASES: script += 'check_refusal '+shlex.join([name,*args])+'\n'
    for name,raw in METADATA_CASES:
        script += 'rm -f lakeport-app.json\n' if raw is None else 'printf %s '+q(raw)+' > lakeport-app.json\n'
        script += 'check_refusal '+shlex.join([name,'--screenshot','unused.png'])+'\n'
    return script+'check_source\n'+f"echo 'PASS_ALL_WINDOWS_CONFIG_REFUSALS count={len(CASE_IDS)}'\n"


def completed(returncode, output):
    lines = output.splitlines()
    wanted = [f'PASS case={name} rc=2' for name in CASE_IDS]
    png = [line for line in lines if line.startswith('BASELINE_PNG_SHA256 ')]
    final = f'PASS_ALL_WINDOWS_CONFIG_REFUSALS count={len(CASE_IDS)}'
    return returncode == 0 and lines.count('PASS baseline_png') == 1 and len(png) == 1 and re.fullmatch(r'BASELINE_PNG_SHA256 [0-9a-f]{64}',png[0]) is not None and [line for line in lines if line.startswith('PASS case=')] == wanted and bool(lines) and lines[-1] == final and lines.count(final) == 1


def run_ssh(script, log):
    command = 'timeout --kill-after=5s '+str(REMOTE_TIMEOUT)+'s bash -c '+shlex.quote(script)
    with log.open('wb') as stream:
        child = subprocess.Popen(['ssh','-n','-o','BatchMode=yes','-o','ConnectTimeout=10',HOST,command], stdin=subprocess.DEVNULL,stdout=stream,stderr=subprocess.STDOUT,start_new_session=True)
        try: return child.wait(timeout=SSH_TIMEOUT)
        except subprocess.TimeoutExpired:
            try: os.killpg(child.pid,signal.SIGTERM)
            except ProcessLookupError: pass
            try: child.wait(timeout=3)
            except subprocess.TimeoutExpired:
                try: os.killpg(child.pid,signal.SIGKILL)
                except ProcessLookupError: pass
                try: child.wait(timeout=3)
                except subprocess.TimeoutExpired as exc: raise RuntimeError(f'owned SSH process did not exit after kill: {child.pid}') from exc
            return 124


def main(argv=None):
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('receipt',type=Path);parser.add_argument('output',type=Path)
    parser.add_argument('--remote-base',default=os.environ.get('LAKEPORT_WIN_REMOTE_BASE'))
    parser.add_argument('--source-root',type=Path,default=REPO_ROOT)
    args=parser.parse_args(argv)
    if not args.remote_base: parser.error('--remote-base or LAKEPORT_WIN_REMOTE_BASE is required')
    receipt=json.loads(args.receipt.read_text(),object_pairs_hook=unique_object)
    base,remote=validate_receipt(receipt,args.remote_base,args.source_root.resolve())
    output=args.output.resolve()
    if args.output.is_symlink() or output == Path('/dev/shm') or Path('/dev/shm') in output.parents or TASK_ROOT.resolve() not in output.parents: raise ValueError('output must be a disk-backed Lakeport task directory')
    if output.exists(): raise ValueError('output must be new; preserve prior evidence')
    probe=output.parent
    while not probe.exists(): probe=probe.parent
    if shutil.disk_usage(probe).free < 10 * 1024**3: raise ValueError('local disk headroom below 10 GiB')
    output.mkdir(parents=True)
    script=make_script(receipt,base,remote);(output/'run.sh').write_text(script)
    transport_error=None
    try: rc=run_ssh(script,output/'refusals.log')
    except (OSError,RuntimeError) as exc: rc=125;transport_error=str(exc)
    raw=(output/'refusals.log').read_bytes();text=raw.decode(errors='replace');ok=completed(rc,text)
    png_lines=[line.split(' ',1)[1] for line in text.splitlines() if re.fullmatch(r'BASELINE_PNG_SHA256 [0-9a-f]{64}',line)]
    report={'schema':'lakeport.windows-config-refusals/2','ok':ok,'process_exit_code':rc,'transport_error':transport_error,
            'build_mode':receipt['mode'],'baseline_png_sha256':png_lines[0] if len(png_lines)==1 else None,
            'receipt_sha256':digest(args.receipt),'runner_sha256':digest(Path(__file__)),
            'script_sha256':digest(output/'run.sh'),'log_sha256':hashlib.sha256(raw).hexdigest(),'expected_cases':CASE_IDS,
            'scope':'headless valid PNG plus observed fatal/exit refusals; not proof of no runtime/DLL initialization',
            'trust_boundary':'unsigned local build receipt/source pins, compiler, OS, native executable and SSH trusted'}
    (output/'result.json').write_text(json.dumps(report,indent=2)+'\n')
    print(text[-65536:]);print(json.dumps(report,indent=2))
    return 0 if ok else (75 if rc==75 else 1)


if __name__=='__main__': raise SystemExit(main())
