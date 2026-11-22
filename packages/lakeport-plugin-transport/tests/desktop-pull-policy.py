"""Real registered desktop pull adapters; HTTP/TLS and policy failure cases."""
import base64,gzip,http.server,pathlib,queue,ssl,subprocess,sys,tempfile,threading
binary=bytes(range(256));userinfo=[]
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def reply(self):
        data=self.rfile.read(int(self.headers.get('Content-Length','0')))
        if self.path.startswith('/redirect'):
            self.send_response(302);self.send_header('Set-Cookie','not-carried=1');self.send_header('Location',f'http://u:p@127.0.0.1:{self.server.server_port}/userinfo' if self.path=='/redirect-userinfo' else '/cookie');self.end_headers();return
        if self.path=='/userinfo':userinfo.append(self.headers.get('Authorization'))
        if self.path=='/cookie':data=self.headers.get('Cookie','').encode()
        elif self.path=='/gzip':data=gzip.compress(binary*4)
        elif self.command in ['GET','HEAD']:data=binary
        self.send_response(900 if self.path=='/invalid' else 200)
        self.send_header('X-Dup','one');self.send_header('X-Dup','two');self.send_header('Set-Cookie','hidden=1')
        if self.path=='/gzip':self.send_header('Content-Encoding','gzip')
        self.send_header('Content-Length',str(len(data)));self.end_headers()
        if self.command!='HEAD':
            try:self.wfile.write(data)
            except (BrokenPipeError,ConnectionResetError,ConnectionAbortedError):pass
    do_GET=reply;do_HEAD=reply;do_POST=reply;do_PUT=reply;do_PATCH=reply;do_DELETE=reply;do_OPTIONS=reply
server=http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler);threading.Thread(target=server.serve_forever,daemon=True).start()
def pack(a,b):return a.replace('\\','\\\\').replace('|','\\p')+'|'+b
def join(xs):
    result=xs[-1]
    for x in reversed(xs[:-1]):result=pack(x,result)
    return result
def take(s):
    result='';i=0
    while i<len(s):
        if s[i]=='|':return result,s[i+1:]
        if s[i]=='\\':i+=1;result+='|' if s[i]=='p' else '\\'
        else:result+=s[i]
        i+=1
    raise ValueError('wire')
def fields(s,n):
    out=[]
    for _ in range(n-1):first,s=take(s);out.append(first)
    return out+[s]
process=subprocess.Popen([sys.argv[1],'--server'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True);serial=0
responses=queue.Queue()
def reading():
    for line in process.stdout:responses.put(fields(base64.b64decode(line).decode(),3))
threading.Thread(target=reading,daemon=True).start()
def call(method,payload):
    global serial;serial+=1;key=str(serial);process.stdin.write(base64.b64encode(join([key,method,payload]).encode()).decode()+'\n');process.stdin.flush()
    actual,code,body=responses.get(timeout=10);assert actual==key,(actual,key,code,body);return code,body
base=f'http://127.0.0.1:{server.server_port}'
def request(path,method='GET',body=b'',follow='error',limit=4096,headers='',origin=base):
    return join(['policy',method,origin+path,headers,base64.b64encode(body).decode(),'3000',str(limit),follow,'omit'])
def read_all(wire):
    code,meta=call('open.stream.v1',wire)
    if code!='ok':return code,meta,None
    handle,status,url,headers=fields(meta,4);result=b''
    while True:
        code,body=call('read.stream.v1',join([handle,'24576']))
        if code!='ok':return code,body,None
        offset,eof,chunk=fields(body,3);assert int(offset)==len(result);data=base64.b64decode(chunk);assert len(data)<=24576
        if eof=='1':assert not data;break
        assert data;result+=data
    return 'ok',[status,url,headers],result
try:
    for method in ['GET','HEAD','POST','PUT','PATCH','DELETE','OPTIONS']:
        data=b'' if method in ['GET','HEAD'] else binary
        code,meta,body=read_all(request('/echo',method,data));assert code=='ok',(code,meta)
        assert body==(b'' if method=='HEAD' else binary)
        pairs=[];raw=meta[2]
        while raw:k,raw=take(raw);v,raw=take(raw);pairs.append((k.lower(),v))
        assert ('x-dup','one') in pairs and ('x-dup','two') in pairs and not any(k=='set-cookie' for k,v in pairs)
    print('PASS pull all7 methods/binary upload and response,HEAD,duplicate headers,hiddenSetCookie')
    assert read_all(request('/redirect'))[0]=='6'
    assert read_all(request('/redirect',follow='follow'))[2]==b''
    assert read_all(request('/redirect',method='POST',body=b'x',follow='follow'))[0]=='4'
    assert read_all(request('/redirect-userinfo',follow='follow'))[0]!='ok' and not userinfo
    assert call('open.stream.v1',request('/echo',headers=pack('Cookie',pack('x=y',''))))[0]=='4'
    assert read_all(request('/invalid'))[0]=='6'
    print('PASS pull redirect error/follow/mutation/userinfo rejection,cookie isolation,sensitive request denial,invalidstatus')
    assert read_all(request('/gzip'))[2]==binary*4
    assert read_all(request('/gzip',limit=512))[0]=='6'
    print('PASS native gzip decoding and decoded-byte quota')
    with tempfile.TemporaryDirectory(prefix='transport-pull-tls-') as directory:
        root=pathlib.Path(directory);(root/'openssl.cnf').write_text('[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n[dn]\nCN=localhost\n[ext]\nsubjectAltName=DNS:localhost,IP:127.0.0.1\n')
        subprocess.run(['openssl','req','-x509','-newkey','rsa:2048','-nodes','-days','1','-keyout',str(root/'key.pem'),'-out',str(root/'cert.pem'),'-config',str(root/'openssl.cnf')],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        tls=http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler);context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);context.load_cert_chain(root/'cert.pem',root/'key.pem');tls.socket=context.wrap_socket(tls.socket,server_side=True);threading.Thread(target=tls.serve_forever,daemon=True).start()
        try:
            code,error,_=read_all(request('/echo',origin=f'https://127.0.0.1:{tls.server_port}'));assert code=='6' and 'NETWORK_OR_TLS' in error,(code,error)
            print('PASS pull rejects untrusted TLS root with matching hostname,no trust bypass')
        finally:tls.shutdown();tls.server_close()
finally:
    process.stdin.close();process.wait(timeout=5);server.shutdown();server.server_close()
