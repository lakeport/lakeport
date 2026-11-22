from pathlib import Path
import sys,socket,threading,subprocess,os,base64,json,hashlib
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);platform=sys.argv[1];assert platform in ('linux','windows');MIXED=b'\xef\xbb\xbfA\0|\\B\xf0\x9f\x99\x82';results=[]
def run(name,ctype,body,expected,code,cut=1):
 s=socket.socket();s.bind(('127.0.0.1',0));s.listen(1);s.settimeout(20);port=s.getsockname()[1];seen=threading.Event();peer={};events=[]
 def serve():
  try:
   c,_=s.accept();c.settimeout(5)
   with c:
    head=b''
    while not head.endswith(b'\r\n\r\n'):
     b=c.recv(1)
     if not b:raise EOFError()
     head+=b
    c.sendall(b'HTTP/1.1 200 OK\r\nContent-Type: '+ctype+b'\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n')
    for i in range(0,len(body),cut):
     part=body[i:i+cut];c.sendall(format(len(part),'x').encode()+b'\r\n'+part+b'\r\n')
    if expected:
     peer['chunkObservedBeforeTerminalChunk']=seen.wait(5);assert peer['chunkObservedBeforeTerminalChunk']
    c.sendall(b'0\r\n\r\n')
  except Exception as e:peer['error']=repr(e)
  finally:s.close()
 th=threading.Thread(target=serve);th.start();url=f'http://127.0.0.1:{port}/'
 if platform=='linux':cmd=[str(T/'linux-stream-probe'),url]
 else:
  ps=f"$ErrorActionPreference='Stop';$ProgressPreference='SilentlyContinue';$task=Join-Path $env:USERPROFILE '.cache/lakeport/tasks/transport-http-legacy-20261116';$env:TMPDIR=$task+'/tmp';$env:TMP=$env:TMPDIR;$env:TEMP=$env:TMPDIR;& (Join-Path $task 'stream-probe.exe') '{url}';exit $LASTEXITCODE"
  cmd=['ssh','-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-R',f'{port}:127.0.0.1:{port}','windows-dev','powershell','-NoProfile','-NonInteractive','-EncodedCommand',base64.b64encode(ps.encode('utf-16le')).decode()]
 p=subprocess.Popen(cmd,env=dict(os.environ,TMPDIR=str(T/'tmp'),ASAN_OPTIONS='detect_leaks=0:abort_on_error=1',UBSAN_OPTIONS='halt_on_error=1'),stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
 lines=[]
 def read():
  for line in p.stdout:
   lines.append(line);parts=line.rstrip('\r\n').split(' ',2)
   if len(parts)!=3:continue
   tag,status,data=parts;e=(int(tag),int(status),base64.b64decode(data));events.append(e)
   if e[0]==12:seen.set()
 reader=threading.Thread(target=read);reader.start()
 try:p.wait(timeout=25)
 except subprocess.TimeoutExpired:p.kill();p.wait();raise
 reader.join(3);th.join(7);stderr=p.stderr.read();(T/f'{platform}-stream-{name}.log').write_text(''.join(lines)+stderr)
 chunks=[e[2] for e in events if e[0]==12];ends=[e for e in events if e[0]==13];ok=p.returncode==0 and len(ends)==1 and ends[0][1]==code and b''.join(chunks)==expected
 if expected:ok=ok and peer.get('chunkObservedBeforeTerminalChunk') is True
 if code==0:ok=ok and b'invalid_utf8_response' in ends[0][2]
 result={'case':name,'exit':p.returncode,'expectedHex':expected.hex(),'observedHex':b''.join(chunks).hex(),'chunks':len(chunks),'ends':[{'code':e[1],'body':e[2].decode()} for e in ends],'peer':peer,'pass':ok};results.append(result);(T/f'{platform}-stream-verification.json').write_text(json.dumps(results,indent=2)+'\n');print(platform,name,ok,flush=True);assert ok,result
run('nul-bom-scalar-splits',b'text/plain; charset=utf-8',MIXED,MIXED,200)
run('sse-nul-live',b'text/event-stream',b'data: A\0B\n\n',b'data: A\0B',200)
run('invalid',b'text/plain',b'\xff',b'',0)
run('incomplete',b'text/plain',b'\xf0\x9f',b'',0)
