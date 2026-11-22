from pathlib import Path
import ssl,http.server,threading,subprocess,os,sys,json,base64,urllib.parse,time
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);platform=sys.argv[1];mode='candidate';rows=[]
cases=[('post301','POST',301,'same'),('post302','POST',302,'same'),('post303','POST',303,'same'),('post307','POST',307,'same'),('post308','POST',308,'same'),('put302','PUT',302,'same'),('put303','PUT',303,'same'),('head303','HEAD',303,'same'),('get303','GET',303,'same'),('cross307','POST',307,'cross'),('return307','POST',307,'return'),('userinfo','POST',307,'userinfo'),('scheme','POST',307,'scheme'),('loop','POST',307,'loop'),('query','POST',307,'query'),('fragment','POST',307,'fragment'),('missing','POST',307,'missing'),('chain5','POST',307,'chain5'),('chain6','POST',307,'chain6'),('relative-parent','POST',307,'parent'),('network-path','POST',307,'network'),('invalid-location','POST',307,'invalid'),('options303','OPTIONS',303,'same'),('delete301','DELETE',301,'same')]
stream=os.environ.get('REDIRECT_STREAM')=='1';tls=os.environ.get('REDIRECT_TLS')=='1';untrusted=os.environ.get('REDIRECT_UNTRUSTED')=='1'
if tls:cases+=[('downgrade','POST',307,'downgrade')]
selected=os.environ.get('REDIRECT_CASES');cases=[c for c in cases if not selected or c[0] in selected.split(',')]
for name,method,code,kind in cases:
 captures=[]
 class Handler(http.server.BaseHTTPRequestHandler):
  protocol_version='HTTP/1.1'
  def log_message(self,*a):pass
  def handle_all(self):
   length=int(self.headers.get('Content-Length','0'));body=self.rfile.read(length)
   captures.append({'port':self.server.server_port,'method':self.command,'path':self.path,'headers':[(k,v) for k,v in self.headers.items()],'bodyHex':body.hex()})
   terminal=self.path.startswith('/final') or self.path=='/start?done=1'
   if kind in ['chain5','chain6']:terminal=len(captures)>=int(kind[-1])+1
   if kind=='return' and self.server.server_port==dest.server_port:loc=f'{"https" if tls else "http"}://127.0.0.1:{origin.server_port}/final'
   elif kind=='cross' or kind=='return':loc=f'{"https" if tls else "http"}://127.0.0.1:{dest.server_port}/final' if kind=='cross' else f'{"https" if tls else "http"}://127.0.0.1:{dest.server_port}/middle'
   elif kind=='downgrade':loc=f'http://127.0.0.1:{dest.server_port}/final'
   elif kind=='userinfo':loc=f'http://synthetic-user:synthetic-pass@127.0.0.1:{dest.server_port}/final'
   elif kind=='scheme':loc='file:///not-an-http-fixture'
   elif kind in ['loop','chain5','chain6']:loc='/start'
   elif kind=='parent':loc='../final'
   elif kind=='network':loc=f'//127.0.0.1:{dest.server_port}/final'
   elif kind=='invalid':loc='http://['
   elif kind=='query':loc='?done=1'
   elif kind=='fragment':loc='/final#not-sent'
   else:loc='/final'
   if terminal:
    data=b'ok';self.send_response(200);self.send_header('Connection','close');self.send_header('Content-Length',str(len(data)));self.end_headers()
    if self.command!='HEAD':self.wfile.write(data)
   else:
    self.send_response(code);self.send_header('Connection','close')
    if kind!='missing':self.send_header('Location',loc)
    self.send_header('Content-Length','0');self.end_headers()
   self.close_connection=True
  do_POST=do_GET=do_HEAD=do_PUT=do_OPTIONS=do_DELETE=handle_all
 class Server(http.server.ThreadingHTTPServer):daemon_threads=True
 origin=Server(('127.0.0.1',0),Handler);dest=Server(('127.0.0.1',0),Handler)
 if tls:
  context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);context.load_cert_chain(T/'cert.pem',T/'key.pem')
  origin.socket=context.wrap_socket(origin.socket,server_side=True)
  if kind!='downgrade':dest.socket=context.wrap_socket(dest.socket,server_side=True)
 threads=[threading.Thread(target=s.serve_forever,kwargs={'poll_interval':.01},daemon=True) for s in [origin,dest]]
 for thread in threads:thread.start()
 url=f'{"https" if tls else "http"}://127.0.0.1:{origin.server_port}/start';env={**os.environ,'TMPDIR':str(T/'tmp'),'ASAN_OPTIONS':'detect_leaks=0:abort_on_error=1','UBSAN_OPTIONS':'halt_on_error=1'}
 if tls:
  if not untrusted:env['LAKEPORT_TEST_CA']=str(T/'cert.pem')
  else:env.pop('LAKEPORT_TEST_CA',None)
 if platform=='linux':cmd=[str(T/'linux-redirect-probe'),method,url]+(['stream'] if stream else [])
 else:
  remote=os.environ['LAKEPORT_HTTP_REDIRECT_REMOTE_DIR'];assert '/.cache/lakeport/tasks/' in remote and "'" not in remote;executable='redirect-probe';ps=f"& '{remote}/{executable}.exe' '{method}' '{url}' {"'stream'" if stream else ''};exit $LASTEXITCODE";cmd=['ssh','-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-R',f'{origin.server_port}:127.0.0.1:{origin.server_port}','-R',f'{dest.server_port}:127.0.0.1:{dest.server_port}','windows-dev','powershell','-NoProfile','-NonInteractive','-EncodedCommand',base64.b64encode(ps.encode('utf-16le')).decode()]
 run=subprocess.run(cmd,capture_output=True,text=True,timeout=25,env=env)
 for s in [origin,dest]:s.shutdown();s.server_close()
 for thread in threads:thread.join()
 status=None;payload=b''
 if run.returncode==0:
  value,n,b64=run.stdout.rstrip('\r\n').split(' ',2);status=int(value);payload=base64.b64decode(b64);assert len(payload)==int(n)
 row={'case':name,'status':status,'exit':run.returncode,'responseHex':payload.hex(),'stderr':run.stderr,'requests':captures};rows.append(row)
 (T/(platform+'-'+mode+('-stream' if stream else '')+('-tls-untrusted' if untrusted else '-tls' if tls else '')+'.json')).write_text(json.dumps(rows,indent=2)+'\n');print(platform,mode,name,status,len(captures),flush=True)
 if mode=='candidate' and untrusted:
  assert run.returncode==0 and status==0 and not captures,row
 elif mode=='candidate':
  assert run.returncode==0,row
  if kind in ['userinfo','scheme','loop','chain6','downgrade','invalid']:assert status==0,row
  elif kind=='missing':assert status==(code if platform=='linux' else 0) and len(captures)==1,row
  else:
   assert status==200 and payload==(b'' if method=='HEAD' else b'ok'),row
   final=captures[-1];headers={k.lower():v for k,v in final['headers']}
   rewrite=method=='POST' and code in (301,302) or code==303 and method not in ('GET','HEAD')
   assert final['method']==('GET' if rewrite else method),row
   assert final['bodyHex']==('' if rewrite or method in ('GET','HEAD') else b'fixture-body'.hex()),row
   for key in ['content-type','content-encoding','content-language','content-location']:
    assert (key not in headers) if rewrite or platform=='windows' and method=='GET' and code==303 else (key in headers),row
   if kind in ['cross','return','network']:
    assert all(k not in headers for k in ['authorization','cookie','proxy-authorization']),row
    assert headers['host']==f'127.0.0.1:{origin.server_port if kind=="return" else dest.server_port}',row
   else:assert headers['host']=='fixture.invalid' and 'authorization' in headers,row
   assert headers['x-fixture']=='kept' and '#' not in final['path'],row
   if kind in ['cross','return','network']:
    for hop in captures[1:]:assert all(k.lower() not in ['authorization','cookie','proxy-authorization'] for k,v in hop['headers']),row
   if kind=='query':assert final['path']=='/start?done=1',row
   if kind=='chain5':assert len(captures)==6,row
  if kind in ['userinfo','invalid','downgrade','scheme']:assert len(captures)==1,row
  if kind in ['loop','chain6']:assert len(captures)==6,row
print('completed',platform,mode,flush=True)
