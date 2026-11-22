"""Production Linux registered adapter: real HTTP and one-process admission."""
import os,base64,http.server,json,queue,subprocess,sys,threading,time
target=sys.argv[2] if len(sys.argv)>2 else 'Linux'
expected_stream=sys.argv[3] if len(sys.argv)>3 else ''
expected_scoped=sys.argv[4] if len(sys.argv)>4 else ''
userinfo_targets=[]
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def reply(self):
        n=int(self.headers.get('Content-Length','0'));body=self.rfile.read(n)
        if self.path in ['/redirect-cookie','/redirect-userinfo']:
            self.send_response(302);self.send_header('Set-Cookie','must-not-follow=1')
            self.send_header('Location','/cookie' if self.path=='/redirect-cookie' else f'http://fixture:fixture@127.0.0.1:{self.server.server_port}/userinfo-target');self.end_headers();return
        if self.path=='/cookie':body=self.headers.get('Cookie','').encode()
        if self.path=='/userinfo-target':userinfo_targets.append(self.headers.get('Authorization'))
        if self.path=='/large':body=bytes(range(256))*100
        if self.path=='/pull':body=bytes(range(256))*300
        if self.path=='/slow':time.sleep(.5)
        self.send_response(900 if self.path=='/status900' else 200);self.send_header('X-Dup','one');self.send_header('X-Dup','two');self.send_header('Set-Cookie','hidden=1');self.end_headers()
        if self.command!='HEAD':
            try:self.wfile.write(self.command.encode()+b':'+body)
            except (BrokenPipeError,ConnectionResetError):pass
    do_GET=reply;do_HEAD=reply;do_POST=reply;do_PUT=reply;do_PATCH=reply;do_DELETE=reply;do_OPTIONS=reply
server=http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler);threading.Thread(target=server.serve_forever,daemon=True).start()
def pack(a,b):return a.replace('\\','\\\\').replace('|','\\p')+'|'+b
def join(xs):
    out=xs[-1]
    for x in reversed(xs[:-1]):out=pack(x,out)
    return out
def take(s):
    out='';i=0
    while i<len(s):
        if s[i]=='|':return out,s[i+1:]
        if s[i]=='\\':i+=1;out+='|' if s[i]=='p' else '\\'
        else:out+=s[i]
        i+=1
    raise ValueError('wire')
def fields(s,n):
    out=[]
    for _ in range(n-1):a,s=take(s);out.append(a)
    return out+[s]
def spec(key='op',method='GET',path='/echo',body=b'',timeout=2000):return join([key,method,f'http://127.0.0.1:{server.server_port}'+path,'',base64.b64encode(body).decode(),str(timeout),'45000','error','omit'])
for stage,method in ((1,"request.v1"),(2,"request.v1"),(1,"open.stream.v1"),(2,"open.stream.v1")):
    env=dict(os.environ,LP_TEST_COMPLETION_FAIL=str(stage))
    process=subprocess.Popen([sys.argv[1]],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True,env=env)
    responses=queue.Queue()
    def reading():
        for line in process.stdout:responses.put(line.strip())
    thread=threading.Thread(target=reading,daemon=True);thread.start()
    def send(method,payload):
        process.stdin.write(base64.b64encode(join(['7',method,payload]).encode()).decode()+'\n');process.stdin.flush()
    try:
        send(method,spec(key='fault',path='/large'))
        assert responses.get(timeout=10)=='FAULT_UNKNOWN_OUTCOME'
        send('B:request.v1',spec(key='healthy',path='/large'))
        result=fields(base64.b64decode(responses.get(timeout=10)).decode(),3)
        assert result[:2]==['B:7','ok'],result
        assert base64.b64decode(fields(result[2],4)[3])==b'GET:'+bytes(range(256))*100
        send('request.v1',spec(key='no-retry'))
        send('B:capabilities.v1','')
        result=fields(base64.b64decode(responses.get(timeout=10)).decode(),3)
        assert result[:2]==['B:7','ok'],result
    finally:
        process.stdin.close();process.wait(timeout=10)
        assert process.returncode==0,process.returncode
    print('PASS registered',method,'actual callback allocation stage',stage,'terminal unknown outcome, revoked authority, no retry, second app healthy')
server.shutdown()
