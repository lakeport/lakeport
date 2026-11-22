from pathlib import Path
import http.server,threading,subprocess,base64,json
import os
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);rows=[];remote=os.environ['LAKEPORT_HTTP_REDIRECT_REMOTE_DIR'];assert '/.cache/lakeport/tasks/' in remote and "'" not in remote
for fault in ['option','context','event','callback','remove','none']:
 captures=[]
 class Handler(http.server.BaseHTTPRequestHandler):
  def log_message(self,*a):pass
  def do_POST(self):
   body=self.rfile.read(int(self.headers.get('Content-Length','0')));captures.append({'path':self.path,'bodyHex':body.hex()})
   self.send_response(307 if self.path=='/start' else 200)
   if self.path=='/start':self.send_header('Location',f'http://127.0.0.1:{dest.server_port}/final')
   self.send_header('Content-Length','0');self.end_headers()
 class Server(http.server.ThreadingHTTPServer):daemon_threads=True
 origin=Server(('127.0.0.1',0),Handler);dest=Server(('127.0.0.1',0),Handler)
 threads=[threading.Thread(target=s.serve_forever,kwargs={'poll_interval':.01},daemon=True) for s in [origin,dest]]
 for t in threads:t.start()
 url=f'http://127.0.0.1:{origin.server_port}/start';ps=f"$env:FIXTURE_FAULT='{fault}'; & '{remote}/redirect-fault.exe' 'POST' '{url}';exit $LASTEXITCODE"
 cmd=['ssh','-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-R',f'{origin.server_port}:127.0.0.1:{origin.server_port}','-R',f'{dest.server_port}:127.0.0.1:{dest.server_port}','windows-dev','powershell','-NoProfile','-NonInteractive','-EncodedCommand',base64.b64encode(ps.encode('utf-16le')).decode()]
 run=subprocess.run(cmd,capture_output=True,text=True,timeout=25)
 for s in [origin,dest]:s.shutdown();s.server_close()
 for t in threads:t.join()
 row={'fault':fault,'exit':run.returncode,'stdout':run.stdout,'stderr':run.stderr,'peerRequests':captures};rows.append(row);(T/'windows-fault-verification.json').write_text(json.dumps(rows,indent=2)+'\n');print(fault,run.returncode,len(captures),flush=True)
 assert run.returncode==0 and 'events_open=0 ' in run.stderr,row
 status,n,payload=run.stdout.rstrip('\r\n').split(' ',2);data=base64.b64decode(payload);assert len(data)==int(n)
 assert int(status)==(200 if fault=='none' else 0),row
 assert len(captures)==(2 if fault=='none' else 1 if fault=='remove' else 0),row
