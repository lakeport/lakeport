from pathlib import Path
import socket,threading,subprocess,os,base64,json,sys
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);platform=sys.argv[1];mode=os.environ.get('HTTP_URI_MODE','syncpost');assert mode in ('syncpost','request');rows=[]
for target in ['/a%2Fb%20c?x=p%7Cq%26r','/literal?x=a%2Bb','/plain#fragment','/hash%23kept#remove']:
 s=socket.socket();s.bind(('127.0.0.1',0));s.listen(1);s.settimeout(20);port=s.getsockname()[1];peer={}
 def serve():
  try:
   c,_=s.accept();c.settimeout(5)
   with c:
    header=b''
    while not header.endswith(b'\r\n\r\n'):
     x=c.recv(1)
     if not x:raise EOFError()
     header+=x
    peer['requestLine']=header.split(b'\r\n')[0].decode();c.sendall(b'HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok')
  except Exception as e:peer['error']=repr(e)
  finally:s.close()
 th=threading.Thread(target=serve);th.start();url=f'http://127.0.0.1:{port}'+target
 if platform=='linux':cmd=[str(T/'candidate-probe'),mode,url]
 else:
  ps=f"$ErrorActionPreference='Stop';$ProgressPreference='SilentlyContinue';$task=Join-Path $env:USERPROFILE '.cache/lakeport/tasks/transport-http-legacy-20261116';$env:TMPDIR=$task+'/tmp';$env:TMP=$env:TMPDIR;$env:TEMP=$env:TMPDIR;& (Join-Path $task 'sync-probe.exe') '{mode}' '{url}';exit $LASTEXITCODE"
  cmd=['ssh','-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-R',f'{port}:127.0.0.1:{port}','windows-dev','powershell','-NoProfile','-NonInteractive','-EncodedCommand',base64.b64encode(ps.encode('utf-16le')).decode()]
 p=subprocess.run(cmd,env=dict(os.environ,ASAN_OPTIONS='detect_leaks=0:abort_on_error=1',UBSAN_OPTIONS='halt_on_error=1',TMPDIR=str(T/'tmp')),capture_output=True,text=True,timeout=30);th.join(6);expected='POST '+target.split('#')[0]+' HTTP/1.1';rows.append({'url':url,'expected':expected,'peer':peer,'exit':p.returncode,'pass':p.returncode==0 and peer.get('requestLine')==expected});print(platform,target,peer,rows[-1]['pass'],flush=True)
(T/(platform+('-uri-async-observation.json' if mode=='request' else '-uri-observation.json'))).write_text(json.dumps(rows,indent=2)+'\n')

assert all(v["pass"] for v in rows)
