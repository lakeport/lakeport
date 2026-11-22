from pathlib import Path
import socket,threading,subprocess,os,sys,json,base64
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);platform=sys.argv[1];rows=[]
cases=[('truncated-length',b'HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nab',0),('bad-chunk-end',b'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nabBAD\r\n0\r\n\r\n',0),('bad-length',b'HTTP/1.1 200 OK\r\nContent-Length: 2x\r\n\r\nab',0),('non2xx',b'HTTP/1.1 404 Missing\r\nContent-Length: 2\r\n\r\nab',404),('interim-stream',b'HTTP/1.1 103 Early Hints\r\nLink: </x>\r\n\r\nHTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2;foo="bar"\r\nab\r\n0\r\nX-Trailer: yes\r\n\r\n',200)]
cases += [('bodyless204',b'HTTP/1.1 204 No Content\r\n\r\n',204),('bodyless304',b'HTTP/1.1 304 Not Modified\r\nContent-Length: 999\r\n\r\n',304),('head-length',b'HTTP/1.1 200 OK\r\nContent-Length: 999\r\n\r\n',200)]
for name,response,expected in cases:
 method='HEAD' if name=='head-length' else 'GET'
 s=socket.socket();s.bind(('127.0.0.1',0));s.listen();s.settimeout(15);port=s.getsockname()[1];peer={}
 def serve():
  try:
   c,_=s.accept();c.settimeout(5)
   with c:
    h=b''
    while not h.endswith(b'\r\n\r\n'):
     b=c.recv(1)
     if not b:raise EOFError()
     h+=b
    peer['requestLine']=h.split(b'\r\n')[0].decode();c.sendall(response)
  except Exception as e:peer['error']=type(e).__name__
  finally:s.close()
 th=threading.Thread(target=serve);th.start();url=f'http://127.0.0.1:{port}/stream'
 if platform=='linux':cmd=[str(T/'linux-stream-probe'),url,method]
 else:
  ps=f"& '{os.environ['LAKEPORT_HTTP_WINDOWS_TASK']}/stream-probe.exe' '{url}' '{method}';exit $LASTEXITCODE";cmd=['ssh','-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-R',f'{port}:127.0.0.1:{port}','windows-dev','powershell','-NoProfile','-NonInteractive','-EncodedCommand',base64.b64encode(ps.encode('utf-16le')).decode()]
 r=subprocess.run(cmd,capture_output=True,text=True,timeout=20,env={**os.environ,'TMPDIR':str(T/'tmp'),'ASAN_OPTIONS':'detect_leaks=0:abort_on_error=1','UBSAN_OPTIONS':'halt_on_error=1'});th.join(15);r.check_returncode();events=[];body=b''
 for line in r.stdout.splitlines():
  tag,code,b64=line.split(' ',2);payload=base64.b64decode(b64);events.append({'tag':int(tag),'code':int(code),'hex':payload.hex()})
  if int(tag)==12:body+=payload
 ends=[e for e in events if e['tag']==13];assert len(ends)==1 and ends[0]['code']==expected,(name,events)
 if expected:assert body==(b'' if name.startswith('bodyless') or name=='head-length' else b'ab') and not ends[0]['hex']
 else:assert body in (b'',b'ab') and ends[0]['hex']
 row={'case':name,'events':events,'partialBytes':len(body),'peer':peer,'exit':r.returncode};rows.append(row);(T/f'{platform}-stream-framing.json').write_text(json.dumps(rows,indent=2)+'\n');print(row,flush=True)
print(platform,'stream failure is single client-status0 terminal; successful HTTP statuses preserved PASS')
