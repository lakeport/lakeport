from pathlib import Path
import socket,threading,subprocess,os,json,hashlib
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);rows=[]
cases=[('candidate',65000,65000,'legacy','cl'),('candidate',65000,65001,'legacy','cl'),('candidate',65000,1048576,'legacy','cl'),('candidate',60000,60000,'legacy','cl'),('candidate',60000,60001,'legacy','cl'),('candidate',60000,1048576,'legacy','cl'),('candidate',65000,1048576,'image','cl'),('candidate',65000,1048576,'legacy','chunked'),('candidate',60000,1048576,'legacy','close')]
for subject,limit,size,mode,framing in cases:
 s=socket.socket();s.bind(('127.0.0.1',0));s.listen();s.settimeout(8);port=s.getsockname()[1];peer={}
 def serve():
  try:
   c,_=s.accept();c.settimeout(5)
   with c:
    b=b''
    while not b.endswith(b'\r\n\r\n'):b+=c.recv(1)
    peer['requestLine']=b.split(b'\r\n')[0].decode()
    header=b'HTTP/1.1 200 OK\r\nConnection: close\r\n'
    if framing=='cl':header+=f'Content-Length: {size}\r\n'.encode()
    elif framing=='chunked':header+=b'Transfer-Encoding: chunked\r\n'
    c.sendall(header+b'\r\n')
    for at in range(0,size,4096):
     data=b'x'*min(4096,size-at)
     c.sendall((f'{len(data):x}\r\n'.encode()+data+b'\r\n') if framing=='chunked' else data)
    if framing=='chunked':c.sendall(b'0\r\n\r\n')
    peer['sentAll']=True
  except (OSError,EOFError) as e:peer['earlyClose']=type(e).__name__
  finally:s.close()
 th=threading.Thread(target=serve);th.start();env={**os.environ,'TMPDIR':str(T/'tmp'),'ASAN_OPTIONS':'detect_leaks=0:abort_on_error=1','UBSAN_OPTIONS':'halt_on_error=1'}
 r=subprocess.run([str(T/'linux-body-budget-probe'),f'http://127.0.0.1:{port}/body',str(limit),mode],capture_output=True,text=True,timeout=15,env=env);th.join(8);row={'subject':subject,'limit':limit,'size':size,'mode':mode,'framing':framing,'exit':r.returncode,'stdout':r.stdout,'stderr':r.stderr,'peer':peer};rows.append(row);(T/'linux-body-verification.json').write_text(json.dumps(rows,indent=2)+'\n');r.check_returncode();v=json.loads(r.stdout)
 if subject=='baseline' or mode=='image' or size<=limit:
  assert v['received'] and v['bodyBytes']==size and v['serverStatus']==200 and v['nativeInputBytes']>=size
  assert v['sha256']==hashlib.sha256(b'x'*size).hexdigest()
 else:assert not v['received'] and v['bodyBytes']<=limit and v['nativeInputBytes']<=limit+16384 and v['error']=='response_wire_limit'
 print(json.dumps(row),flush=True)
print('native GIO limited reads, exact boundaries and image legacy budget PASS')
