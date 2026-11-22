import sys,os,subprocess,socket,threading,json,base64,hashlib,struct,ssl,time
from pathlib import Path
from corpus import T,exact,frame,recv_frame

def command(platform,url,mode):
 if platform=='linux':return [str(T/'linux-probe'),url,mode]
 return ['java','-cp',str(T/'classes')+':'+__import__('os').environ['LAKEPORT_WS_ANDROID_JAR'],'SocketIntegrityProbe',url,mode]
def handshake(c):
 h=b''
 while not h.endswith(b'\r\n\r\n'):h+=exact(c,1)
 key=[l.split(b':',1)[1].strip() for l in h.split(b'\r\n') if l.lower().startswith(b'sec-websocket-key:')][0]
 accept=base64.b64encode(hashlib.sha1(key+b'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest())
 c.sendall(b'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: '+accept+b'\r\n\r\n')
def events(out):
 return [(int(t),int(i),int(c),base64.b64decode(b[0] if b else '')) for t,i,c,*b in (l.split(' ') for l in out.splitlines())]

def quota(platform):
 s=socket.socket();s.bind(('127.0.0.1',0));s.listen(8);s.settimeout(5);accepted=[];err=[]
 def peer():
  try:
   for _ in range(4):
    c,_=s.accept();c.settimeout(2);handshake(c);accepted.append(c)
   # All four are physically connected while the fifth admission must fail.
   time.sleep(.2)
   for c in accepted:c.sendall(frame(8,struct.pack('!H',1000)))
   for c in accepted:op,payload,masked=recv_frame(c);assert op==8 and masked
   s.settimeout(.1)
   try:c,_=s.accept();c.close();raise AssertionError('fifth physical socket')
   except socket.timeout:pass
  except Exception as e:err.append(repr(e))
  finally:
   for c in accepted:c.close()
   s.close()
 th=threading.Thread(target=peer,daemon=True);th.start()
 p=subprocess.run(command(platform,f'ws://127.0.0.1:{s.getsockname()[1]}/','quota'),capture_output=True,text=True,timeout=8);th.join(3)
 (T/'logs'/(platform+'-quota.log')).write_text(p.stdout+p.stderr)
 e=events(p.stdout);assert p.returncode==0,(p.returncode,p.stderr);assert not err,err
 assert len([x for x in e if x[0]==7])==4,e
 assert sorted([x[2] for x in e if x[0]==10])==[1000]*4+[1013],e
 return {'mode':'quota','admittedPhysical':len(accepted),'rejected':1013,'pass':True}

cert=T/'tls-cert.pem';key=T/'tls-fixture-key.pem'
if not cert.exists() or subprocess.run(['openssl','x509','-checkend','60','-noout','-in',str(cert)],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode != 0:subprocess.run(['openssl','req','-x509','-newkey','rsa:2048','-sha256','-nodes','-keyout',str(key),'-out',str(cert),'-days','1','-subj','/CN=localhost','-addext','subjectAltName=DNS:localhost'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,check=True);os.chmod(key,0o600)

def tls(platform,mode):
 ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);ctx.load_cert_chain(cert,key)
 s=socket.socket();s.bind(('127.0.0.1',0));s.listen(1);s.settimeout(8);port=s.getsockname()[1];state={}
 def peer():
  try:
   c,_=s.accept();c.settimeout(4)
   with ctx.wrap_socket(c,server_side=True) as c:
    state['tls']=True;handshake(c);state['upgraded']=True
    c.sendall(frame(1,b'TLS bytes exact')+frame(8,struct.pack('!H',1000)))
    recv_frame(c)
  except (ssl.SSLError,EOFError,ConnectionResetError) as e:state['rejected']=type(e).__name__
  finally:s.close()
 th=threading.Thread(target=peer,daemon=True);th.start();env=dict(os.environ)
 if mode!='untrusted':env['WS_TEST_CA']=str(cert)
 else:env.pop('WS_TEST_CA',None)
 host='127.0.0.1' if mode=='hostname' else 'localhost'
 p=subprocess.run(command(platform,f'wss://{host}:{port}/','normal'),capture_output=True,text=True,timeout=9,env=env);th.join(3)
 (T/'logs'/(platform+'-tls-'+mode+'.log')).write_text(p.stdout+p.stderr)
 e=events(p.stdout);assert p.returncode==0,(p.returncode,p.stderr);closed=[x[2] for x in e if x[0]==10]
 assert closed==[1000 if mode=='trusted' else 1006],(mode,e,state)
 if mode=='trusted':assert [(x[0],x[3]) for x in e if x[0] in (8,15)]==[(8,b'TLS bytes exact')]
 else:assert not [x for x in e if x[0] in (7,8,15)],(mode,e,state)
 return {'mode':mode,'pass':True,'closed':closed,'server':state,'testOnlyTrust':mode!='untrusted'}
platform=sys.argv[1];r=[quota(platform)]
for mode in ['untrusted','trusted','hostname']:r.append(tls(platform,mode));print(platform,mode,'PASS',flush=True)
(T/(platform+'-lifecycle-tls.json')).write_text(json.dumps(r,indent=2)+'\n')
