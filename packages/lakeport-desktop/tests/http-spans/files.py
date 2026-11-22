from pathlib import Path
import os,sys,subprocess,base64,json,hashlib
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);platform=sys.argv[1];assert platform in ('linux','windows');F=T/'file-fixtures';F.mkdir(exist_ok=True);mixed=b'\xef\xbb\xbfA\0|\\B\xf0\x9f\x99\x82';rows=[]
for name,data in [('nul',mixed),('empty',b''),('invalid',b'\xff'),('large',b'x'*1048576),('formerLimit',b'x'*65001)]: (F/(name+'.dat')).write_bytes(data)
if platform=='windows':
 for p in F.iterdir():subprocess.run(['scp','-q',str(p),'windows-dev:C:/Users/russell/.cache/lakeport/tasks/transport-http-legacy-20261116/'+p.name],check=True)
for mode in ['syncpost','request']:
 for name in ['nul','empty','invalid','large','formerLimit','missing']:
  local=F/(name+'.dat');url='file://'+str(local) if platform=='linux' else 'file:///C:/Users/russell/.cache/lakeport/tasks/transport-http-legacy-20261116/'+name+'.dat'
  if platform=='linux':cmd=[str(T/'candidate-probe'),mode,url]
  else:
   ps=f"$ErrorActionPreference='Stop';$ProgressPreference='SilentlyContinue';$task=Join-Path $env:USERPROFILE '.cache/lakeport/tasks/transport-http-legacy-20261116';$env:TMPDIR=$task+'/tmp';$env:TMP=$env:TMPDIR;$env:TEMP=$env:TMPDIR;& (Join-Path $task 'sync-probe.exe') '{mode}' '{url}';exit $LASTEXITCODE"
   cmd=['ssh','-o','BatchMode=yes','windows-dev','powershell','-NoProfile','-NonInteractive','-EncodedCommand',base64.b64encode(ps.encode('utf-16le')).decode()]
  p=subprocess.run(cmd,env=dict(os.environ,TMPDIR=str(T/'tmp'),ASAN_OPTIONS='detect_leaks=0:abort_on_error=1',UBSAN_OPTIONS='halt_on_error=1'),capture_output=True,text=True,timeout=20);(T/f'{platform}-file-{mode}-{name}.log').write_text(p.stdout+p.stderr);p.check_returncode();code,count,enc=p.stdout.rstrip('\r\n').split(' ',2);body=base64.b64decode(enc);assert len(body)==int(count)
  expected=404 if name=='missing' else 0 if name in ('invalid','large') else 200
  ok=int(code)==expected and (body==mixed if name=='nul' else body==b'' if name=='empty' else bool(body))
  rows.append({'mode':mode,'case':name,'status':int(code),'bodyBytes':len(body),'bodySha256':hashlib.sha256(body).hexdigest(),'pass':ok});assert ok,rows[-1]
(T/(platform+'-file-verification.json')).write_text(json.dumps(rows,indent=2)+'\n');print(platform,'file text spans/error casesPASS')
