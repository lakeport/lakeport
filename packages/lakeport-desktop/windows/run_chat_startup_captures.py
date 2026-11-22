#!/usr/bin/env python3
"""Run only safe headless Chat navigation; retain failures and exact artifact hashes."""
import argparse, hashlib, json, pathlib, shlex, subprocess
p = argparse.ArgumentParser()
p.add_argument('receipt', type=pathlib.Path)
p.add_argument('output', type=pathlib.Path)
a = p.parse_args()
r = json.loads(a.receipt.read_text())
remote = r['remote_dir'] + '/dist/windows'
a.output.mkdir(parents=True, exist_ok=True)
cases = [('general', ['--route', '/g/lakeport/general']),
         ('forum', ['--route', '/g/lakeport/lean-proofs']),
         ('card', ['--route', '/g/lakeport/lean-proofs', '--click-text', 'Proving total preservation of WellFormedState across every ChatAction']),
         ('drawer', ['--route', '/g/lakeport/general', '--width', '390', '--height', '844', '--click-text', 'Open navigation'])]
def remote_hash(path):
    check = subprocess.run(['ssh', '-o', 'BatchMode=yes', 'windows-dev', 'sha256sum '+shlex.quote(path)], stdout=subprocess.PIPE, check=True)
    return check.stdout.decode().split()[0]
if remote_hash(remote+'/lakeport-chat.exe') != r['executable_sha256']:
    raise SystemExit('remote executable differs from build receipt')
results = []
for name, args in cases:
    command = ['./lakeport-chat.exe', '--no-flush-effects', '--screenshot', name+'.png', '--receipt', name+'.json'] + args
    script = 'set -u\nexport MSYS2_ARG_CONV_EXCL="*"\ncd '+shlex.quote(remote)+'\nrm -f '+name+'.png '+name+'.json\n'+shlex.join(command)+'\n'
    (a.output/(name+'.sh')).write_text(script)
    run = subprocess.run(['ssh', '-o', 'BatchMode=yes', 'windows-dev', 'bash -s'], input=script.encode(), stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    (a.output/(name+'.log')).write_bytes(run.stdout)
    result = dict(case=name, returncode=run.returncode, command=command, artifacts={})
    for ext in ['png', 'json']:
        fn = name+'.'+ext
        fetch = subprocess.run(['ssh', '-o', 'BatchMode=yes', 'windows-dev', 'cat '+shlex.quote(remote+'/'+fn)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if fetch.returncode == 0:
            (a.output/fn).write_bytes(fetch.stdout)
            digest = hashlib.sha256(fetch.stdout).hexdigest()
            if digest != remote_hash(remote+'/'+fn):
                raise SystemExit('remote artifact checksum differs: '+fn)
            result['artifacts'][fn] = digest
    results.append(result)
(a.output/'results.json').write_text(json.dumps(dict(executable_sha256=r['executable_sha256'], remote_dir=remote, cases=results), indent=2)+'\n')
print(json.dumps(results, indent=2))
raise SystemExit(0 if all(x['returncode']==0 and len(x['artifacts'])==2 for x in results) else 1)
