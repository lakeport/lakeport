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
    assert call('capabilities.v1','')==('ok','http-binary.v1')
    assert call('capabilities.stream.v1','')==('ok',expected_stream);assert call('capabilities.scoped.stream.v2','')==('ok',expected_scoped)
    for method in ['GET','HEAD','POST','PUT','PATCH','DELETE','OPTIONS']:
        body=b'' if method in ['GET','HEAD'] else bytes(range(256))
        code,result=call('request.v1',spec(method=method,body=body));assert code=='ok',(code,result)
        status,url,headers,data=fields(result,4);assert status=='200'
        assert base64.b64decode(data)==(b'' if method=='HEAD' else method.encode()+b':'+body)
        pairs=[]
        while headers:k,headers=take(headers);v,headers=take(headers);pairs.append((k.lower(),v))
        assert ('x-dup','one') in pairs and ('x-dup','two') in pairs;assert not any(k=='set-cookie' for k,v in pairs)
    print(f'PASS actual {target} GET/HEAD/POST/PUT/PATCH/DELETE/OPTIONS binary bodies, duplicate headers, hidden Set-Cookie')
    follow=spec(path='/redirect-cookie').replace('|error|omit','|follow|omit')
    code,result=call('request.v1',follow);assert code=='ok' and base64.b64decode(fields(result,4)[3])==b'GET:',(code,result)
    follow=spec(path='/redirect-userinfo').replace('|error|omit','|follow|omit');code,result=call('request.v1',follow)
    assert code!='ok' and not userinfo_targets,(code,result,userinfo_targets)
    assert call('request.v1',spec(path='/status900'))[0]=='6'
    print('PASS redirect cookie isolation and embedded-userinfo redirect rejection without an Authorization fallback')
    for raw in ['bad','x'*60001,spec().replace('|2000|','|0|'),spec().replace('|GET|','|TRACE|'),spec().replace('http://','file://')]:
        assert call('request.v1',raw)[0]=='3'
    ids=[send('request.v1',spec(key='slow'+str(i),path='/slow')) for i in range(4)]
    duplicate=send('request.v1',spec(key='slow0',path='/slow'));limit=send('request.v1',spec(key='overflow',path='/slow'))
    early=[receive(),receive()];assert {x[0]:x[1] for x in early}=={duplicate:'3',limit:'4'},early
    cancel=send('cancel.v1','slow0');early=[receive(),receive()];assert {x[0]:x[1] for x in early}=={ids[0]:'5',cancel:'ok'},early
    remaining=[receive() for _ in range(3)];assert {x[0]:x[1] for x in remaining}=={i:'ok' for i in ids[1:]},remaining
    try:extra=responses.get(timeout=.8);raise AssertionError(('duplicate terminal',extra))
    except queue.Empty:pass
    assert call('cancel.v1','slow0')==('ok','0');assert call('request.v1',spec(key='reused'))[0]=='ok'
    print('PASS same-process4 physical slots, duplicate request-ID rejection, quota, prompt cancel, one terminal and cleanup reuse')
    assert call('open.stream.v1','')[0]==('3' if expected_stream else '1')
    print('PASS invalid bounded inputs, negotiated pull/scoped capabilities and structured unsupported/invalid-method rejection')
finally:
    process.stdin.close();process.wait(timeout=5);server.shutdown();server.server_close()
