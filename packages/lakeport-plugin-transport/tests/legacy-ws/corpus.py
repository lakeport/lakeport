import base64,hashlib,json,socket,struct,subprocess,sys,threading,time
from pathlib import Path
T=Path(__import__('os').environ['LAKEPORT_WS_TEST_DIR']).resolve()

def frame(op,data=b'',fin=True,form=None,mask=False,rsv=0):
 n=len(data); h=bytes([(128 if fin else 0)|op|rsv]); ext=b''
 if form==127 or n>65535: k=127;ext=struct.pack('!Q',n)
 elif form==126 or n>=126: k=126;ext=struct.pack('!H',n)
 else:k=n
 if mask: return h+bytes([k|128])+ext+b'abcd'+bytes(v^b'abcd'[i%4] for i,v in enumerate(data))
 return h+bytes([k])+ext+data

def exact(c,n):
 out=b''
 while len(out)<n:
  b=c.recv(n-len(out))
  if not b:raise EOFError()
  out+=b
 return out

def recv_frame(c,max_bytes=100000):
 a,b=exact(c,2);n=b&127
 if n==126:n=struct.unpack('!H',exact(c,2))[0]
 if n==127:n=struct.unpack('!Q',exact(c,8))[0]
 if n>max_bytes:raise AssertionError('unbounded outgoing frame')
 mask=exact(c,4) if b&128 else None;data=exact(c,n)
 if mask:data=bytes(v^mask[i%4] for i,v in enumerate(data))
 return a&15,data,bool(mask)

CASES={
 'text-boundary':(frame(1,b'x'*65000),1000,[(8,b'x'*65000)]),
 'binary-boundary':(frame(2,bytes(range(256))*190+bytes(range(110))),1000,[(15,base64.b64encode(bytes(range(256))*190+bytes(range(110))))]),
 'fragment-utf8-ping':(frame(1,b'a'*32499+b'\xf0\x9f',False)+frame(9,b'ping')+frame(0,b'\x98\x80'+b'b'*32497),1000,[(8,b'a'*32499+'😀'.encode()+b'b'*32497)]),
 'fragment-binary':(frame(2,b'\0\xff',False)+frame(10)+frame(0,b'\xfe\x80'),1000,[(15,b'AP/+gA==')]),
 'empty-text':(frame(1),1000,[(8,b'')]),
 'empty-binary':(frame(2),1000,[(15,b'')]),
 'oversize-text':(frame(1,b'x'*65001),1009,[]),
 'oversize-binary':(frame(2,b'B'*48751),1009,[]),
 'fragment-over-text':(frame(1,b'x'*64000,False)+frame(0,b'y'*1001),1009,[]),
 'fragment-over-binary':(frame(2,b'B'*48000,False)+frame(0,b'C'*751),1009,[]),
 'invalid-overlong':(frame(1,b'\xc0\xaf'),1007,[]),
 'invalid-surrogate':(frame(1,b'\xed\xa0\x80'),1007,[]),
 'invalid-continuation':(frame(1,b'\x80'),1007,[]),
 'invalid-eof-scalar':(frame(1,b'\xf0\x9f\x98'),1007,[]),
 'fragment-invalid-scalar':(frame(1,b'\xe2',False)+frame(0,b'X'),1007,[]),
 'reserved-op':(frame(3),1002,[]),
 'reserved-control':(frame(11),1002,[]),
 'server-masked':(frame(1,b'x',mask=True),1002,[]),
 'unsolicited-rsv':(frame(1,b'x',rsv=64),1002,[]),
 'orphan-continuation':(frame(0,b'x'),1002,[]),
 'interleaved-message':(frame(1,b'a',False)+frame(2,b'b'),1002,[]),
 'fragment-control':(frame(9,b'x',False),1002,[]),
 'oversize-control':(frame(9,b'x'*126),1002,[]),
 'nonminimal16':(frame(1,b'x',form=126),1002,[]),
 'nonminimal64':(frame(1,b'x',form=127),1002,[]),
 'signed64':(b'\x81\x7f\x80'+b'\0'*7,1002,[]),
 'close-one-byte':(frame(8,b'x'),1002,[]),
 'close-forbidden':(frame(8,struct.pack('!H',1006)),1002,[]),
 'close-unregistered':(frame(8,struct.pack('!H',2000)),1002,[]),
 'close-bad-utf8':(frame(8,struct.pack('!H',1000)+b'\xff'),1007,[]),
 'empty-close':(frame(8),1005,[]),
 'custom-close':(frame(8,struct.pack('!H',4001)+b'bye'),4001,[]),
 'network-loss':(frame(1,b'partial',False),1006,[]),
 'bad-connection-token':(b'',1006,[]),
 'duplicate-accept':(b'',1006,[]),
 'unexpected-extension':(b'',1006,[]),
 'burst':(frame(1,b'one')*100,1013,None),
 'burst-large':(frame(1,b'x'*65000)*30,1013,None),
 'reconnect':(frame(1,b'again'),1000,[(8,b'again')]),
 'clientclose':(b'',1000,[]),
 'text-nul':(frame(1,b'a\0b'),None,None),
}

def run_case(platform,name,baseline=False):
 payload,code,messages=CASES[name]; server=socket.socket();server.bind(('127.0.0.1',0));server.listen(4);server.settimeout(8)
 port=server.getsockname()[1];stats={'connections':0,'maskedFrames':0,'pong':False,'wireClose':[]};errors=[]
 def peer():
  try:
   for _ in range(12 if name=='reconnect' else 1):
    c,_=server.accept();stats['connections']+=1;c.settimeout(1)
    with c:
     h=b''
     while not h.endswith(b'\r\n\r\n'): h+=exact(c,1)
     key=[l.split(b':',1)[1].strip() for l in h.split(b'\r\n') if l.lower().startswith(b'sec-websocket-key:')][0]
     accept=base64.b64encode(hashlib.sha1(key+b'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest())
     header=b'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: '+(b'notupgrade' if name=='bad-connection-token' else b'keep-alive, Upgrade')+b'\r\nSec-WebSocket-Accept: '+accept+b'\r\n'
     if name=='duplicate-accept':header+=b'Sec-WebSocket-Accept: '+accept+b'\r\n'
     if name=='unexpected-extension':header+=b'Sec-WebSocket-Extensions: permessage-deflate\r\n'
     c.sendall(header+b'\r\n'+payload)
     if name=='network-loss':continue
     if code==1000 and name!='clientclose' or name=='text-nul':c.sendall(frame(8,struct.pack('!H',1000)))
     try:
      while True:
       op,data,masked=recv_frame(c);assert masked,'unmasked client';stats['maskedFrames']+=1
       if op==10:stats['pong']=data==b'ping'
       if op==8:stats['wireClose'].append(int.from_bytes(data[:2],'big') if len(data)>=2 else 1005);break
     except (EOFError,ConnectionResetError,socket.timeout):pass
  except Exception as e:errors.append(repr(e))
  finally:server.close()
 th=threading.Thread(target=peer,daemon=True);th.start()
 suffix='-original' if baseline else ''
 if platform=='linux':cmd=[str(T/('linux-probe'+suffix)),f'ws://127.0.0.1:{port}/','burst' if name.startswith('burst') else name]
 else:
  cp=str(T/('classes-original' if baseline else 'classes'))+':'+__import__('os').environ['LAKEPORT_WS_ANDROID_JAR']
  cmd=['java','-cp',cp,'SocketIntegrityProbe',f'ws://127.0.0.1:{port}/','burst' if name.startswith('burst') else name]
 p=subprocess.run(cmd,capture_output=True,text=True,timeout=10);th.join(2)
 log=T/('logs-original' if baseline else 'logs');log.mkdir(exist_ok=True);(log/(platform+'-'+name+'.log')).write_text(p.stdout+p.stderr)
 events=[]
 for line in p.stdout.splitlines():
  t,i,c,*b=line.split(' ');events.append((int(t),int(i),int(c),base64.b64decode(b[0] if b else '')))
 closed=[e for e in events if e[0]==10];got=[(e[0],e[3]) for e in events if e[0] in (8,15)]
 if baseline:return {'case':name,'platform':platform,'exit':p.returncode,'closed':[e[2] for e in closed],'messages':[{'tag':t,'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest()} for t,b in got]}
 assert p.returncode==0,(platform,name,p.returncode,p.stderr)
 assert not errors,(platform,name,errors)
 assert len(closed)==(12 if name=='reconnect' else 1),(platform,name,'terminal count',closed)
 if name=='text-nul':
  code=1000;messages= [(8,b'a\0b')]
 assert all(e[2]==code for e in closed),(platform,name,'code',[(e[2],e[3]) for e in closed])
 if messages is not None:assert got==(messages*12 if name=='reconnect' else messages),(platform,name,'messages',[(t,len(b)) for t,b in got])
 if name.startswith('burst'):assert len(got)<=(60 if platform=='linux' else 16),(platform,name,'unbounded events')
 if name=='fragment-utf8-ping':assert stats['pong'],(platform,name,'no pong')
 if code in (1002,1007,1009):assert stats['wireClose']==[code],(platform,name,'wire code',stats)
 return {'case':name,'platform':platform,'exit':p.returncode,'code':code,'messageCount':len(got),'messageBytes':[len(b) for _,b in got],'server':stats}

if __name__=='__main__':
 platform=sys.argv[1];baseline='--baseline' in sys.argv
 names=['oversize-text','fragment-over-binary','invalid-overlong'] if baseline else list(CASES)
 result=[]
 for name in names:
  item=run_case(platform,name,baseline);result.append(item);print(platform,name,'OBSERVED' if baseline else 'PASS',flush=True)
 (T/(platform+('-baseline' if baseline else '-verification')+'.json')).write_text(json.dumps(result,indent=2)+'\n')
