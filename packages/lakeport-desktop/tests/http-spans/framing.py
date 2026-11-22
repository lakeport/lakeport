from pathlib import Path
import os,sys,socket,threading,subprocess,base64,json,hashlib
platform=sys.argv[1];assert platform in ('linux','windows')
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);rows=[]
head=b'HTTP/1.1 200 OK\r\n';chunk=b'2\r\nok\r\n0\r\n\r\n'
cases=[('header-eof',head+b'X-Test: ok\r\n'),('status-tail',b'HTTP/1.1 200junk\r\nContent-Length: 2\r\n\r\nok'),('version',b'BOGUS/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok'),('field-no-colon',head+b'Broken field\r\nContent-Length: 2\r\n\r\nok'),('cl-tail',head+b'Content-Length: 2junk\r\n\r\nok'),('cl-conflict',head+b'Content-Length: 99\r\nContent-Length: 2\r\n\r\nok'),('te-notchunked',head+b'Transfer-Encoding: notchunked\r\n\r\n'+chunk),('te-and-cl',head+b'Transfer-Encoding: chunked\r\nContent-Length: 99\r\n\r\n'+chunk),('chunk-size-tail',head+b'Transfer-Encoding: chunked\r\n\r\n2junk\r\nok\r\n0\r\n\r\n'),('chunk-terminator',head+b'Transfer-Encoding: chunked\r\n\r\n2\r\nokjunk\r\n0\r\n\r\n'),('trailer-eof',head+b'Transfer-Encoding: chunked\r\n\r\n2\r\nok\r\n0\r\n'),('header-count-policy',head+b''.join(f'X-{i}: value\r\n'.encode() for i in range(130))+b'Content-Length: 2\r\n\r\nok'),('header-total-policy',head+b''.join(f'X-{i}: '.encode()+b'x'*1000+b'\r\n' for i in range(40))+b'Content-Length: 2\r\n\r\nok'),('header-line-policy',head+b'X-Large: '+b'x'*32769+b'\r\nContent-Length: 2\r\n\r\nok')]

invalid=cases
head=b'HTTP/1.1 200 OK\r\n';chunk=b'2\r\nok\r\n0\r\n\r\n'
body=b'ok';prefix=b'HTTP/1.1 200 OK\r\n'
fill_prefix=prefix+b'Content-Length: 2\r\nX-Fill: '
fill_len=32768-len(fill_prefix)-4
cases=[('cl',prefix+b'Content-Length: 2\r\n\r\nok'),('http10',b'HTTP/1.0 200 OK\r\nContent-Length: 2\r\n\r\nok'),('close',prefix+b'Connection: close\r\n\r\nok'),('equal-lengths',prefix+b'Content-Length: 02\r\nContent-Length: 2\r\n\r\nok'),('chunk-extensions',prefix+b'Transfer-Encoding: chunked\r\n\r\n2; name=token; bare\r\nok\r\n0\r\nX-Trailer: yes\r\n\r\n'),('quoted-extension',prefix+b'Transfer-Encoding: chunked\r\n\r\n2;x="a\\\"b"\r\nok\r\n0\r\n\r\n'),('interim100-103',b'HTTP/1.1 100 Continue\r\nX-Interim: a\r\n\r\nHTTP/1.1 103 Early Hints\r\nLink: </a>\r\n\r\n'+prefix+b'Content-Length: 2\r\n\r\nok'),('fields128',prefix+b''.join(f'X-{i}: a\r\n'.encode() for i in range(127))+b'Content-Length: 2\r\n\r\nok'),('headers32768',fill_prefix+b'x'*fill_len+b'\r\n\r\nok')]

valid=cases

cases=[(n,b,0) for n,b in invalid]+[(n,b,200) for n,b in valid]+[
 ('truncated-length',b'HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nab',0),
 ('bodyless204',b'HTTP/1.1 204 No Content\r\n\r\n',204),
 ('bodyless304-length',b'HTTP/1.1 304 Not Modified\r\nContent-Length: 999\r\n\r\n',304)]
for mode in ('syncpost','request'):
 for name,response,expected in cases:
  listener=socket.socket();listener.bind(('127.0.0.1',0));listener.listen();listener.settimeout(15);port=listener.getsockname()[1];peer={}
  def serve():
   try:
    conn,_=listener.accept();conn.settimeout(5)
    with conn:
     head=b''
     while not head.endswith(b'\r\n\r\n'):
      part=conn.recv(1)
      if not part:raise EOFError()
      head+=part
     length=int(next((x.split(b':',1)[1] for x in head.split(b'\r\n') if x.lower().startswith(b'content-length:')),b'0'))
     body=b''
     while len(body)<length:
      part=conn.recv(length-len(body))
      if not part:raise EOFError()
      body+=part
     peer['requestLine']=head.split(b'\r\n')[0].decode();conn.sendall(response)
   except Exception as exc:peer['error']=type(exc).__name__
   finally:listener.close()
  thread=threading.Thread(target=serve);thread.start();url=f'http://127.0.0.1:{port}/framing'
  if platform=='linux':cmd=[str(T/'candidate-probe'),mode,url]
  else:
   remote=os.environ['LAKEPORT_HTTP_WINDOWS_TASK'];ps=f"& '{remote}/sync-probe.exe' '{mode}' '{url}';exit $LASTEXITCODE"
   cmd=['ssh','-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-R',f'{port}:127.0.0.1:{port}','windows-dev','powershell','-NoProfile','-NonInteractive','-EncodedCommand',base64.b64encode(ps.encode('utf-16le')).decode()]
  run=subprocess.run(cmd,capture_output=True,text=True,timeout=25,env={**os.environ,'ASAN_OPTIONS':'detect_leaks=0:abort_on_error=1','UBSAN_OPTIONS':'halt_on_error=1'});thread.join(15);run.check_returncode()
  status,count,encoded=run.stdout.rstrip('\r\n').split(' ',2);payload=base64.b64decode(encoded);assert len(payload)==int(count)
  row={'case':name,'mode':mode,'status':int(status),'responseBytes':len(payload),'sha256':hashlib.sha256(payload).hexdigest(),'wireSha256':hashlib.sha256(response).hexdigest(),'peer':peer};rows.append(row)
  (T/(platform+'-framing-verification.json')).write_text(json.dumps(rows,indent=2)+'\n')
  assert int(status)==expected,row
  if expected==200:assert payload==b'ok',row
  elif expected:assert payload==b'',row
  else:assert payload,row
  print(platform,mode,name,'PASS',flush=True)
print(platform,'framing actual OS sync/async + exact byte codec PASS')
