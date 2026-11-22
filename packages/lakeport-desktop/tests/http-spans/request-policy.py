from pathlib import Path
import socket,select,threading,subprocess,base64,os,sys,json,hashlib
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);platform=sys.argv[1];mode='candidate';cases=['ok', 'duplicate', 'empty', 'key-space', 'key-empty', 'key-colon', 'key-nonascii', 'value-ctl', 'value-del', 'value-crlf', 'length', 'equal-lengths', 'bad-length', 'transfer', 'host', 'duplicate-host', 'method-space', 'method-crlf', 'fields128', 'fields129', 'bytes32768', 'bytes32769'];rows=[]
stream=os.environ.get('REQUEST_POLICY_STREAM')=='1'
negative={'key-space','key-empty','key-colon','key-nonascii','value-ctl','value-del','value-crlf','bad-length','transfer','duplicate-host','method-space','method-crlf','fields129','bytes32769'}
for name in cases:
 if stream and name not in negative:continue
 listener=socket.socket();listener.bind(('127.0.0.1',0));listener.listen();port=listener.getsockname()[1];stopped=threading.Event();peer={'connected':False};raw=[]
 def serve():
  try:
   while not stopped.is_set():
    if not select.select([listener],[],[],.05)[0]:continue
    conn,_=listener.accept();peer['connected']=True;conn.settimeout(3)
    with conn:
     head=b''
     while not head.endswith(b'\r\n\r\n'):
      part=conn.recv(1)
      if not part:raise EOFError()
      head+=part
      if len(head)>131072:raise ValueError('fixture header budget')
     body=b''
     while len(body)<12:
      part=conn.recv(12-len(body))
      if not part:break
      body+=part
     raw.append(head);peer.update(bodyHex=body.hex(),headerBytes=len(head),requestLine=head.split(b'\r\n')[0].decode('utf8','backslashreplace'))
     conn.sendall(b'HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok')
    break
  except Exception as exc:peer['error']=type(exc).__name__
  finally:listener.close()
 thread=threading.Thread(target=serve);thread.start();url=f'http://127.0.0.1:{port}/request-policy'
 if platform=='linux':cmd=[str(T/'linux-request-probe'),name,url]+(['stream'] if stream else [])
 else:
  remote=os.environ['LAKEPORT_HTTP_WINDOWS_TASK'];ps=f"& '{remote}/request-probe.exe' '{name}' '{url}' {"'stream'" if stream else ''};exit $LASTEXITCODE";cmd=['ssh','-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-R',f'{port}:127.0.0.1:{port}','windows-dev','powershell','-NoProfile','-NonInteractive','-EncodedCommand',base64.b64encode(ps.encode('utf-16le')).decode()]
 run=subprocess.run(cmd,capture_output=True,text=True,timeout=25,env={**os.environ,'TMPDIR':str(T/'tmp'),'ASAN_OPTIONS':'detect_leaks=0:abort_on_error=1','UBSAN_OPTIONS':'halt_on_error=1'});stopped.set();thread.join(5);assert not thread.is_alive();assert run.returncode in (0,4),(name,run.returncode,run.stderr)
 status=None;payload=b''
 if run.returncode==0:
  code,count,b64=run.stdout.rstrip('\r\n').split(' ',2);status=int(code);payload=base64.b64decode(b64);assert len(payload)==int(count)
 if raw:(T/(platform+'-'+mode+'-'+name+'.http')).write_bytes(raw[0])
 row={'case':name,'exit':run.returncode,'status':status,'responseHex':payload.hex(),'peer':peer,'requestHeaderSha256':hashlib.sha256(raw[0]).hexdigest() if raw else None}
 rows.append(row);(T/(platform+'-'+mode+('-stream' if stream else '')+'-verification.json')).write_text(json.dumps(rows,indent=2)+'\n');print(platform,mode,name,status,peer.get('connected'),flush=True)
 if mode=='candidate':
  if name in negative:assert status==0 and not peer['connected'],row
  else:
   assert status==200 and payload==b'ok' and peer.get('bodyHex')==b'fixture-body'.hex(),row
   lines=raw[0].split(b'\r\n');values=[line.split(b':',1)[1].strip() for line in lines if line.lower().startswith(b'x-repeat:')]
   if name=='duplicate':assert values==[b'first',b'second'] or values==[b'first, second'],(row,values)
   if name=='empty':assert any(line.lower().startswith(b'x-fixture:') for line in lines),row
   if name=='host':assert b'Host: fixture.invalid' in raw[0],row
print(platform,mode,'actual peer request corpus complete')
