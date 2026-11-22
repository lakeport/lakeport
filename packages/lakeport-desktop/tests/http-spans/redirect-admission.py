from pathlib import Path
import socket,threading,subprocess,time,os,json,sys,base64,urllib.parse
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);platform=sys.argv[1] if len(sys.argv)>1 else 'linux';results=[]
for mode in ['active','history','history-active','reap']:
 sock=socket.socket();sock.bind(('127.0.0.1',0));sock.listen(8);sock.settimeout(.1);port=sock.getsockname()[1];seen=[];errors=[];done=threading.Event();four=threading.Event();workers=[]
 def serve(c):
  try:
   c.settimeout(8)
   with c:
    b=b''
    while not b.endswith(b'\r\n\r\n'):
     part=c.recv(1)
     if not part:raise EOFError()
     b+=part
    path=b.split(b' ',2)[1].decode()
    if path.startswith('/admit'):
     target=path.replace('/admit','/held',1).encode()
     c.sendall(b'HTTP/1.1 307 Temporary Redirect\r\nLocation: '+target+b'\r\nContent-Length: 0\r\nConnection: close\r\n\r\n');return
    path=path.replace('/held','/admit',1);seen.append(path)
    if len(seen)>=(1 if mode=='history-active' else 4):four.set()
    if mode=='reap' or 'id=6' in path:c.sendall(b'HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok')
    else:
     while not done.is_set():
      try:
       b=c.recv(1)
       if not b:break
      except socket.timeout:continue
  except (OSError,EOFError) as e:errors.append(type(e).__name__)
 def accept():
  while not done.is_set():
   try:c,_=sock.accept()
   except socket.timeout:continue
   except OSError:break
   th=threading.Thread(target=serve,args=(c,));workers.append(th);th.start()
 th=threading.Thread(target=accept);th.start();url=f'http://127.0.0.1:{port}/admit'
 cmd=[str(T/'linux-resource-probe'),url,mode]
 if platform=='windows':
  remote=os.environ['LAKEPORT_HTTP_FLOW_REMOTE_DIR'];assert '/.cache/lakeport/tasks/' in remote and "'" not in remote
  host=os.environ.get('LAKEPORT_HTTP_FLOW_SSH_HOST','windows-dev')
  ps=f"& '{remote}/resource-probe.exe' '{url}' '{mode}'; exit $LASTEXITCODE"
  cmd=['ssh','-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-R',f'{port}:127.0.0.1:{port}',host,'powershell','-NoProfile','-NonInteractive','-EncodedCommand',base64.b64encode(ps.encode('utf-16le')).decode()]
 p=subprocess.Popen(cmd,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,env={**os.environ,'TMPDIR':str(T/'tmp'),'ASAN_OPTIONS':'detect_leaks=0:abort_on_error=1','UBSAN_OPTIONS':'halt_on_error=1'},text=True)
 prefix=''
 try:
  if mode in ('active','history-active'):
   prefix=p.stdout.readline();assert prefix.strip()==('started1' if mode=='history-active' else 'started4'),prefix
   assert four.wait(5),seen
   p.stdin.write('go\n');p.stdin.flush()
  stdout,stderr=p.communicate(timeout=15)
 finally:
  done.set();sock.close();th.join(2)
  for w in workers:w.join(9)
 r={'mode':mode,'exit':p.returncode,'stdout':prefix+stdout,'stderr':stderr,'peerPaths':seen,'peerCloseDiagnostics':errors};results.append(r);(T/f'{platform}-admission-verification.json').write_text(json.dumps(results,indent=2)+'\n');print(json.dumps(r),flush=True);assert p.returncode==0,r
 if mode=='active':assert sorted(seen)==[f'/admit?id={n}' for n in [1,2,3,4,6]],seen
 elif mode=='history':assert not seen,seen
 elif mode=='history-active':assert seen==['/admit?id=5000'],seen
 else:assert len(seen)==64 and set(seen)=={f'/admit?id={n}' for n in range(100,164)},seen
print(platform,'admission PASS')
