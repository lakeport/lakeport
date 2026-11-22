from pathlib import Path
import sys,os,json,socket,threading,base64,hashlib,struct,subprocess
ROOT=Path(__file__).resolve().parents[4];sys.path.insert(0,str(ROOT/'packages/lakeport-plugin-transport/tests/legacy-ws'))
from corpus import exact,frame,recv_frame
T=Path(os.environ['LAKEPORT_WS_SPAN_TASK'])
MIXED=b'\xef\xbb\xbfA\0|\\B\xf0\x9f\x99\x82'
BOUND=bytearray(b'x'*65000);BOUND[32499]=0;BOUND[-4:]='🙂'.encode();BOUND=bytes(BOUND)
BIG=b'x'*65000+b'\0'+b'y'*34996+'🙂'.encode()

def run_case(platform,mode,baseline=False):
 s=socket.socket();s.bind(('127.0.0.1',0));s.listen(1);s.settimeout(20);port=s.getsockname()[1];frames=[];r={'mode':mode};
 data={'receive-nul':b'A\0B','receive-mixed':MIXED,'receive-boundary-nul':BOUND,'receive-large-nul':BIG}.get(mode)
 def peer():
  try:
   c,_=s.accept();c.settimeout(5)
   with c:
    h=b''
    while not h.endswith(b'\r\n\r\n'):h+=exact(c,1)
    key=[l.split(b':',1)[1].strip() for l in h.split(b'\r\n') if l.lower().startswith(b'sec-websocket-key:')][0]
    accept=base64.b64encode(hashlib.sha1(key+b'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest())
    c.sendall(b'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: '+accept+b'\r\n\r\n')
    if data is not None:c.sendall(frame(1,data)+frame(8,struct.pack('!H',1000)))
    if mode=='receive-close-nul':c.sendall(frame(8,struct.pack('!H',1000)+b'A\0B'))
    while True:
     op,b,masked=recv_frame(c,1048576);assert masked;frames.append((op,b))
     if op in (1,2) and mode.startswith('send-'):c.sendall(frame(op,b))
     elif op==8:c.sendall(frame(8,b));break
  except Exception as e:r['peerError']=repr(e)
  finally:s.close()
 th=threading.Thread(target=peer,daemon=True);th.start()
 env=dict(os.environ,ASAN_OPTIONS='detect_leaks=0:abort_on_error=1',UBSAN_OPTIONS='halt_on_error=1',TMPDIR=str(T/'tmp'))
 if platform=='linux':
  exe=T/('linux-span-baseline' if baseline else 'linux-span-probe');cmd=[str(exe),f'ws://127.0.0.1:{port}/',mode]
 else:
  exe=os.environ.get('WS_SPAN_EXE','span-probe.exe');assert exe in ('span-probe.exe','span-probe-cpp.exe')
  ps=f"$ErrorActionPreference='Stop';$ProgressPreference='SilentlyContinue';$task=Join-Path $env:USERPROFILE '.cache/lakeport/tasks/transport-ws-spans-20261116';$env:TMPDIR=Join-Path $task 'tmp';$env:TMP=$env:TMPDIR;$env:TEMP=$env:TMPDIR;& (Join-Path $task '{exe}') 'ws://127.0.0.1:{port}/' '{mode}';$result=$LASTEXITCODE;Start-Sleep -Milliseconds 250;exit $result"
  cmd=['ssh','-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-R',f'{port}:127.0.0.1:{port}','windows-dev','powershell','-NoProfile','-NonInteractive','-EncodedCommand',base64.b64encode(ps.encode('utf-16le')).decode()]
 p=subprocess.run(cmd,capture_output=True,text=True,timeout=24,env=env);th.join(6)
 (T/'logs').mkdir(exist_ok=True);(T/'logs'/f'{platform}-{mode}{"-baseline" if baseline else ""}.log').write_text(p.stdout+p.stderr)
 events=[]
 for line in p.stdout.splitlines():
  q=line.split(' ',3)
  if len(q)==4:events.append(tuple(int(x) for x in q[:3])+(base64.b64decode(q[3]),))
 msg=[e[3] for e in events if e[0]==8];sent=[e[1] for e in events if e[0]==9];closed=[e for e in events if e[0]==10];out=[b for op,b in frames if op==1]
 r.update(exit=p.returncode,messages=[{'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest()} for b in msg],sent=sent,closed=[{'id':e[1],'code':e[2],'bodyHex':e[3].hex()} for e in closed],wireFrames=[{'op':op,'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest(),'hex':b.hex() if len(b)<24 else None} for op,b in frames],stderr=p.stderr[-1000:])
 ok=p.returncode==0 and len(closed)==1 and closed[0][2]==1000
 if mode.startswith('receive-') and data is not None:ok=ok and msg==[data]
 if mode=='receive-close-nul':ok=ok and closed[0][3]==b'A\0B' and frames==[(8,struct.pack('!H',1000)+b'A\0B')]
 if mode=='send-close-nul':ok=ok and closed[0][3]==b'A\0B' and frames==[(8,struct.pack('!H',1000)+b'A\0B')]
 if mode=='send-text-nul':ok=ok and out==[MIXED] and msg==[MIXED] and sent==[2]
 if mode=='send-large-nul':ok=ok and out==[BIG] and msg==[BIG] and sent==[2]
 if mode=='send-boundary-nul':ok=ok and out==[BOUND] and msg==[BOUND] and sent==[2]
 if mode=='send-empty-binary':ok=ok and [b for op,b in frames if op==2]==[b''] and [e[3] for e in events if e[0]==15]==[b''] and sent==[2]
 if baseline:r['observedPrefixSuccess']=p.returncode==0 and out==[MIXED[:4]] and sent==[2];r['pass']=r['observedPrefixSuccess']
 else:r['pass']=ok
 return r
if __name__=='__main__':
 platform=sys.argv[1];baseline='--baseline' in sys.argv
 cases=['send-text-nul'] if baseline else ['receive-nul','receive-mixed','receive-boundary-nul','receive-close-nul','send-text-nul','send-boundary-nul','send-close-nul','send-empty-binary','receive-large-nul','send-large-nul']
 results=[]
 for name in cases:
  v=run_case(platform,name,baseline);results.append(v);(T/f'{platform}-{"baseline" if baseline else ("cpp-network" if os.environ.get("WS_SPAN_EXE")=="span-probe-cpp.exe" else "network")}.json').write_text(json.dumps(results,indent=2)+'\n');print(platform,name,v['pass'],flush=True)
 assert all(v['pass'] for v in results)
