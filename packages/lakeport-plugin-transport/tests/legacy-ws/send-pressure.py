from pathlib import Path
import sys,base64,subprocess,socket,threading,hashlib,struct,json,time
from corpus import T,exact
import os
platform=sys.argv[1]
assert platform in ('linux','java')

r=[]
for mode in (sys.argv[2:] or (['pressure','cancel-pressure','dispose-pressure','dispose-reentrant'] if platform=='linux' else ['pressure','cancel-pressure','dispose-pressure'])):
 s=socket.socket();s.setsockopt(socket.SOL_SOCKET,socket.SO_RCVBUF,1024);s.bind(('127.0.0.1',0));s.listen(1);s.settimeout(20);port=s.getsockname()[1];result={'mode':mode};release=threading.Event()
 def peer():
  try:
   c,_=s.accept();c.settimeout(4)
   with c:
    h=b''
    while not h.endswith(b'\r\n\r\n'):h+=exact(c,1)
    key=[l.split(b':',1)[1].strip() for l in h.split(b'\r\n') if l.lower().startswith(b'sec-websocket-key:')][0]
    accept=base64.b64encode(hashlib.sha1(key+b'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest())
    c.sendall(b'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: '+accept+b'\r\n\r\n')
    result['actualUpgrade']=True;release.wait(18) # receive window remains deliberately unread
  except Exception as e:result['peerError']=repr(e)
  finally:s.close()
 th=threading.Thread(target=peer,daemon=True);th.start()
 command=[os.environ.get('LAKEPORT_WS_PROBE',str(T/'linux-send-probe')),f'ws://127.0.0.1:{port}/',mode] if platform=='linux' else ['java','-cp',str(T/'classes')+':'+os.environ['LAKEPORT_WS_ANDROID_JAR'],'SocketSendProbe',f'ws://127.0.0.1:{port}/',mode]
 p=subprocess.run(command,capture_output=True,text=True,timeout=22)
 release.set();th.join(2)
 events=[]
 for line in p.stdout.splitlines():
  q=line.split(' ',3)
  if len(q)==4:events.append([int(x) for x in q[:3]]+[base64.b64decode(q[3]).decode()])
 (T/(platform+'-'+mode+'.log')).write_text(p.stdout+p.stderr)
 term=[e for e in events if e[0]==10];t=int(p.stderr.split('TERMINAL_MS ')[-1].splitlines()[0]) if 'TERMINAL_MS ' in p.stderr else -1
 result.update(exit=p.returncode,events=events,diagnostics=p.stderr.strip(),terminalMs=t)
 if mode=='pressure':result['pass']=p.returncode==0 and len(term)==1 and term[0][2:]==[1006,'send_timeout'] and 9900<=t<=12500
 elif mode=='cancel-pressure':result['pass']=p.returncode==0 and len(term)==1 and term[0][2:]==[1000,'cancelled'] and 100<=t<=1500 and int(p.stderr.split('CANCEL_ADMISSION_MS ')[-1].splitlines()[0])<500
 else:result['pass']=p.returncode==0 and not term and int(p.stderr.split('DISPOSE_ADMISSION_MS ')[-1].splitlines()[0])<500
 result['pass']=result['pass'] and result.get('actualUpgrade',False) and not any(e[0]==9 for e in events[events.index(term[0])+1:]) if term else (result['pass'] and mode.startswith('dispose') and result.get('actualUpgrade',False))
 r.append(result);(T/(platform+'-pressure.json')).write_text(json.dumps(r,indent=2)+'\n');print(mode,result['pass'],result['diagnostics'],flush=True)
(T/(platform+'-pressure.json')).write_text(json.dumps(r,indent=2)+'\n');assert all(v['pass'] for v in r)
