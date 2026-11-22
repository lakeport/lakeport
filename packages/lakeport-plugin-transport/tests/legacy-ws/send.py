from pathlib import Path
import sys,base64,subprocess,socket,threading,hashlib,struct,json,shlex,time
from corpus import T,exact,frame,recv_frame
import os
platform=sys.argv[1]
assert platform in ('linux','java')

def run(mode,expected):
 s=socket.socket();s.bind(('127.0.0.1',0));s.listen(1);s.settimeout(20);port=s.getsockname()[1];r={'mode':mode,'expected':expected};frames=[]
 def peer():
  try:
   c,_=s.accept();c.settimeout(6)
   with c:
    h=b''
    while not h.endswith(b'\r\n\r\n'):h+=exact(c,1)
    key=[l.split(b':',1)[1].strip() for l in h.split(b'\r\n') if l.lower().startswith(b'sec-websocket-key:')][0]
    accept=base64.b64encode(hashlib.sha1(key+b'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest())
    c.sendall(b'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: '+accept+b'\r\n\r\n')
    while True:
     op,b,masked=recv_frame(c);assert masked;frames.append((op,b))
     if op in (1,2):
      if mode.startswith('binary:'):c.sendall(frame(2,b))
      elif mode=='sends' and len([x for x in frames if x[0] in (1,2)])==6:c.sendall(frame(8,struct.pack('!H',1000)))
     elif op==8:c.sendall(frame(8,b));break
  except Exception as e:r['peerError']=repr(e)
  finally:s.close()
 th=threading.Thread(target=peer,daemon=True);th.start()
 command=[str(T/'linux-send-probe'),f'ws://127.0.0.1:{port}/',mode] if platform=='linux' else ['java','-cp',str(T/'classes')+':'+os.environ['LAKEPORT_WS_ANDROID_JAR'],'SocketSendProbe',f'ws://127.0.0.1:{port}/',mode]
 p=subprocess.run(command,capture_output=True,text=True,timeout=22)
 th.join(7)
 events=[]
 for line in p.stdout.splitlines():
  parts=line.split(' ',3)
  if len(parts)==4:events.append([int(v) for v in parts[:3]]+[base64.b64decode(parts[3]).decode()])
 r.update(exit=p.returncode,events=events,frames=[{'op':op,'bytes':len(b),'hex':b.hex() if len(b)<50 else None} for op,b in frames],diagnostic=p.stderr[-1500:])
 data=[(op,b) for op,b in frames if op in (1,2)];sent=[e[1] for e in events if e[0]==9];closed=[e for e in events if e[0]==10]
 if expected=='success':r['pass']=p.returncode==0 and data==[(2,base64.b64decode(mode[7:]))] and sent==[2] and len(closed)==1 and closed[0][2]==1000
 elif expected=='ordered':r['pass']=p.returncode==0 and data==[(1 if i%2==0 else 2,f'seq-{i}'.encode()) for i in range(6)] and sent==list(range(2,8)) and len(closed)==1 and closed[0][2]==1000
 else:r['pass']=p.returncode==0 and (not data if expected==1003 else True) and (not sent if expected==1003 else True) and len(closed)==1 and closed[0][2]==expected and not any(e[0]==9 for e in events[events.index(closed[0])+1:])
 return r
cases=[('binary:TQ==','success'),('binary: T Q = =\n','success'),('binary:','success'),('binary:AB==',1003),('binary:AAB=',1003),('binary:TQ',1003),('binary:_w==',1003),('binary:!!!',1003),('binary:TQ==X',1003),('binary:TQ=é',1003),('sends','ordered'),('queue',1013)]
r=[]
for mode,e in cases:
 v=run(mode,e);r.append(v);print(mode,v['pass'],flush=True);(T/(platform+'-send-verification.json')).write_text(json.dumps(r,indent=2)+'\n')
assert all(v['pass'] for v in r)
