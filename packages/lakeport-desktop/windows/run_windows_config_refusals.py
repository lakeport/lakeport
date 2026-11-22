#!/usr/bin/env python3
"""Source-built production host: malformed startup must refuse before runtime opening."""
import argparse, json, pathlib, shlex, subprocess
p=argparse.ArgumentParser();p.add_argument('receipt',type=pathlib.Path);p.add_argument('output',type=pathlib.Path);a=p.parse_args()
r=json.loads(a.receipt.read_text());remote=r['remote_dir']+'/dist/windows';a.output.mkdir(parents=True,exist_ok=True)
def run(script):
    return subprocess.run(['ssh','-o','BatchMode=yes','windows-dev','bash -s'],input=script.encode(),stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
h=run('sha256sum '+shlex.quote(remote+'/lakeport-chat.exe')+'\n');assert h.returncode==0 and h.stdout.decode().split()[0]==r['executable_sha256']
# Mutations are confined to this dedicated build's package and always restored.
script='set -eu\nexport MSYS2_ARG_CONV_EXCL="*"\ncd '+shlex.quote(remote)+'''\ncp lakeport-app.json lakeport-app.json.config-test-backup
trap 'mv -f lakeport-app.json.config-test-backup lakeport-app.json' EXIT
check_refusal() {
 set +e
 ./lakeport-chat.exe "$@" > config-refusal.log 2>&1
 rc=$?
 set -e
 cat config-refusal.log
 test "$rc" = 2
 grep -q 'fatal:' config-refusal.log
}
'''
for args in [['--width'],['--unknown'],['--width','4294967296'],['--width','16385'],['--height','-1'],['--epoch','1,2,3junk'],['--click-serial','4294967296'],['--input-serial','1'],['--anim-ms','NaN'],['--smoke-seconds','inf']]:
    script+='check_refusal '+shlex.join(args)+'\n'
for raw in ['{}','{"schema":"lakeport.windows-app/2","schema":"lakeport.windows-app/2"}','{"name\\u0000spoof":"x"}','{"name":"unterminated}',None]:
    if raw is None: script+='rm -f lakeport-app.json\n'
    else: script+='printf %s '+shlex.quote(raw)+' > lakeport-app.json\n'
    script+='check_refusal --screenshot unused.png\n'
script+='echo "PASS actual production host CLI and required malformed/missing metadata refuse with diagnostics"\n'
(a.output/'run.sh').write_text(script);result=run(script);(a.output/'refusals.log').write_bytes(result.stdout)
print(result.stdout.decode(errors='replace'));raise SystemExit(result.returncode)
