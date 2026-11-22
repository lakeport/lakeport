"""Production Linux registered adapter: real HTTP and one-process admission."""
import base64,http.server,json,queue,subprocess,sys,threading,time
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
process=subprocess.Popen([sys.argv[1],'--server'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
responses=queue.Queue()
def reading():
    for line in process.stdout:responses.put(fields(base64.b64decode(line).decode(),3))
threading.Thread(target=reading,daemon=True).start()
serial=0
def send(method,payload):
    global serial;serial+=1
    process.stdin.write(base64.b64encode(join([str(serial),method,payload]).encode()).decode()+'\n');process.stdin.flush();return str(serial)
def receive():return responses.get(timeout=10)
def call(method,payload):
    id=send(method,payload);actual,code,body=receive();assert actual==id,(actual,id,code,body);return code,body
try:
    payload=bytes(range(256))*100
    request=spec(key='owner-a',path='/large')
    for method,key in [('request.v1','owner-a'),('B:request.v1','owner-b')]:
        process.stdin.write(base64.b64encode(join(['7',method,request.replace('owner-a',key)]).encode()).decode()+'\n')
    process.stdin.flush()
    got=[receive(),receive()]
    assert {x[0] for x in got}=={'7','B:7'},got
    for _,code,body in got:
        assert code=='ok',(code,body)
        assert base64.b64decode(fields(body,4)[3])==b'GET:'+payload
    print('PASS registered HTTP two owning apps same original wire ID 7, exact 25600-byte binary response through host drain and EffectResp bytes')
    def same_id(method,payload):
        process.stdin.write(base64.b64encode(join(['7',method,payload]).encode()).decode()+'\n');process.stdin.flush()
    for prefix,key in [('', 'pull-a'),('B:', 'pull-b')]:
        same_id(prefix+'open.stream.v1',spec(key=key,path='/pull').replace('|45000|','|200000|'))
    handles={}
    for _ in range(2):
        owner,code,body=receive();assert code=='ok',(code,body);handles[owner]=fields(body,4)[0]
    collected={owner:b'' for owner in handles};live=set(handles)
    while live:
        for owner in live:same_id(('B:' if owner.startswith('B:') else '')+'read.stream.v1',join([handles[owner],'24576']))
        finished=[]
        for _ in range(len(live)):
            owner,code,body=receive();assert owner in live and code=='ok',(owner,code,body)
            offset,eof,chunk=fields(body,3);assert int(offset)==len(collected[owner]);raw=base64.b64decode(chunk)
            if eof=='1':assert not raw;finished.append(owner)
            else:collected[owner]+=raw
        live-=set(finished)
    assert set(collected)=={'7','B:7'}
    assert all(body==b'GET:'+bytes(range(256))*300 for body in collected.values())
    print('PASS registered pull two owning apps same original wire ID 7 reused through open/read, each exact 76804-byte binary stream')

finally:
    process.stdin.close();process.wait(timeout=5);server.shutdown();server.server_close()
