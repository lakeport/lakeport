from pathlib import Path
import subprocess,socket,threading,os,time,json,sys,base64
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);platform=sys.argv[1] if len(sys.argv)>1 else 'linux';receipts=[]
for mode,size,total in [('resume',32,200),('resume',48000,80 if platform=='linux' else 20),('cancel',32,200),('cancel',48000,80 if platform=='linux' else 20),('shutdown',32,200),('shutdown',48000,80 if platform=='linux' else 20),('boundary-eof',70000,1),('boundary-eof',60001,1),('oversize',1048577,0),('boundary',60000,2),('boundary-eof',60000,1)]:
 if platform=='windows-cpp' and mode in ('cancel','shutdown'):continue
 sock=socket.socket();sock.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1);sock.bind(('127.0.0.1',0));sock.listen();port=sock.getsockname()[1];peer={}
 def serve():
  try:
   sock.settimeout(12);c,_=sock.accept();c.settimeout(12)
   with c:
    data=b''
    while b'\r\n\r\n' not in data:data+=c.recv(4096)
    peer['request']=data.decode();c.sendall(b'HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n')
    bodies=[b'x'*size] if mode=='oversize' else [f'{n:08d}'.encode()+b'x'*(size-8)+(b'' if mode=='boundary-eof' else b'\n\n') for n in range(total)]
    for b in bodies:
     # Small writes allow delim-free cases to prove incremental frame admission.
     for at in range(0,len(b),4096):
      p=b[at:at+4096];c.sendall(f'{len(p):x}\r\n'.encode()+p+b'\r\n')
    c.sendall(b'0\r\n\r\n');peer['sent']=True
  except (BrokenPipeError,ConnectionResetError,TimeoutError,OSError) as e:peer['close']=type(e).__name__
  finally:sock.close()
 thread=threading.Thread(target=serve);thread.start()
 command=[os.environ.get('LP_HTTP_FLOW_EXE',str(T/'linux-flow-probe')),f'http://127.0.0.1:{port}/events',mode,str(size),str(total*((size+47999)//48000) if mode in ('resume','boundary','boundary-eof') else 0)]
 if platform.startswith('windows'):
  binary='public-probe.exe' if platform=='windows-cpp' else 'flow-probe.exe'
  remote=os.environ['LAKEPORT_HTTP_FLOW_REMOTE_DIR'];assert '/.cache/lakeport/tasks/' in remote and "'" not in remote
  host=os.environ.get('LAKEPORT_HTTP_FLOW_SSH_HOST','windows-dev')
  ps="& '"+remote+"/"+binary+"' 'http://127.0.0.1:"+str(port)+"/events' '"+mode+"' '"+str(size)+"' '"+str(total*((size+47999)//48000) if mode in ('resume','boundary','boundary-eof') else 0)+"'; exit $LASTEXITCODE"
  command=['ssh','-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-R',f'{port}:127.0.0.1:{port}',host,'powershell','-NoProfile','-NonInteractive','-EncodedCommand',base64.b64encode(ps.encode('utf-16le')).decode()]
 started=time.monotonic();env={**os.environ,'TMPDIR':str(T/'tmp'),'ASAN_OPTIONS':'detect_leaks=0:abort_on_error=1','UBSAN_OPTIONS':'halt_on_error=1'}
 try:r=subprocess.run(command,capture_output=True,timeout=20,env=env);result={'mode':mode,'size':size,'exit':r.returncode,'stdout':r.stdout.decode(errors='replace'),'stderr':r.stderr.decode(errors='replace'),'seconds':time.monotonic()-started}
 except subprocess.TimeoutExpired as e:result={'mode':mode,'size':size,'timeout':True,'stdout':str(e.stdout),'stderr':str(e.stderr)}
 thread.join(13);result['peer']=peer;receipts.append(result)
 (T/f'{os.environ.get('LP_HTTP_FLOW_LABEL',platform)}-flow-verification.json').write_text(json.dumps(receipts,indent=2)+'\n')
 print(json.dumps(result),flush=True)
 assert result.get('exit')==0,result
print(platform,'flow PASS')
