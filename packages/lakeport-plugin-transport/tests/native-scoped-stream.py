"""Real OS HTTP scoped-adapter corpus. Run on the same host as the native probe."""
import base64,http.server,json,subprocess,sys,threading,time

fixture=bytes(i%251 for i in range(524291))
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def do_POST(self):
        body=self.rfile.read(int(self.headers.get('Content-Length','0')))
        self.send_response(200);self.send_header('Content-Type','application/octet-stream');self.end_headers();self.wfile.write(body)
    def do_GET(self):
        if self.path=='/headers':time.sleep(.2)
        self.send_response(200);self.send_header('Content-Type','application/octet-stream')
        if self.path=='/drop':self.send_header('Content-Length','1048576')
        self.end_headers();self.wfile.flush()
        try:
            # Establish an opened response before the idle deadline. URLSession
            # may wait for the first body byte with an HTTP/1.0 close-delimited
            # response even when the server flushed only headers.
            if self.path=='/pending':self.wfile.write(b'X');self.wfile.flush();time.sleep(.3)
            if self.path=='/drop':self.connection.shutdown(2);self.connection.close();return
            data=b'late' if self.path in ['/pending','/headers'] else fixture
            for start in range(0,len(data),8192):self.wfile.write(data[start:start+8192]);self.wfile.flush();time.sleep(.001)
        except (BrokenPipeError,ConnectionResetError):pass
server=http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler)
threading.Thread(target=server.serve_forever,daemon=True).start()
def join(values):
    out=values[-1]
    for v in reversed(values[:-1]):out=v.replace('\\','\\\\').replace('|','\\p')+'|'+out
    return out
def take(s):
    out='';i=0
    while i<len(s):
        if s[i]=='|':return out,s[i+1:]
        if s[i]=='\\':i+=1;out+='|' if s[i]=='p' else '\\'
        else:out+=s[i]
        i+=1
    raise ValueError('wire')
def fields(s):
    a,s=take(s);b,s=take(s);return a,b,s
process=subprocess.Popen([sys.argv[1],*sys.argv[3:]],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
serial=0
def send(method,payload):
    global serial;serial+=1;key=str(serial)
    process.stdin.write(base64.b64encode(join([key,method,payload]).encode()).decode()+'\n');process.stdin.flush();return key
def receive():
    raw=process.stdout.readline();assert raw,'probe exited'
    return fields(base64.b64decode(raw).decode())
def call(method,payload):
    key=send(method,payload);got,code,body=receive();assert got==key,(got,key,code,body);return code,body
def owner():
    key=send('subscribe:owner.stream.v2','');got,code,body=receive();assert (got,code)==(key,'event'),(got,code,body)
    return key,json.loads(body)
def close(o):return call('unsubscribe',o[0])
def request(o,path='/binary',timeout=3000):return json.dumps({'schema':'lakeport.http.open/2','ownerEpoch':o[1]['ownerEpoch'],'request':join(['owned','GET',f'http://127.0.0.1:{server.server_port}'+path,'','',str(timeout),'1048576','error','omit'])})
def opened(o,path='/binary',timeout=3000):
    code,body=call('open.scoped.stream.v2',request(o,path,timeout));assert code=='ok',(code,body);return json.loads(body)['resource']
def reading(o,r,offset=0,count=24576):return json.dumps({'schema':'lakeport.resource.read/1','ownerEpoch':o[1]['ownerEpoch'],'id':r['id'],'offset':offset,'maxBytes':count})
def release(o,r):return call('release.scoped.stream.v2',json.dumps({'schema':'lakeport.resource.release/1','ownerEpoch':o[1]['ownerEpoch'],'id':r['id']}))
try:
    assert call('capabilities.scoped.stream.v2','')==('ok',sys.argv[2] if len(sys.argv)>2 else 'http-pull-owned.v2')
    o=owner();r=opened(o);assert r['ownerEpoch']==o[1]['ownerEpoch'] and r['kind']=='stream' and r['byteLength'] is None
    assert call('read.stream.v1',join([r['id'],'1']))[0]=='4'
    received=b''
    while True:
        code,body=call('read.scoped.stream.v2',reading(o,r,len(received)));assert code=='ok',(code,body)
        chunk=json.loads(body);assert chunk['id']==r['id'] and chunk['ownerEpoch']==o[1]['ownerEpoch'] and chunk['offset']==len(received)
        data=base64.b64decode(chunk['dataBase64']);assert len(data)<=24576
        if chunk['eof']:assert not data;break
        assert data;received+=data
    assert received==fixture;assert release(o,r)==('ok','0');close(o)
    print('PASS real scoped524291-byte HTTP, exact bounded chunks/offset/EOF, hidden v1 IDs and retired resource')
    for size in [63999,64000,64001,65535,65536,65537,131071]:
        data=bytes(i%256 for i in range(size-6))+'λ🌊'.encode()
        o=owner()
        raw=json.dumps({'schema':'lakeport.http.open/2','ownerEpoch':o[1]['ownerEpoch'],'request':join(['boundary','POST',f'http://127.0.0.1:{server.server_port}/echo','',base64.b64encode(data).decode(),'3000','1048576','error','omit'])})
        code,body=call('open.scoped.stream.v2',raw);assert code=='ok',(size,code,body)
        r=json.loads(body)['resource'];received=b''
        while True:
            code,body=call('read.scoped.stream.v2',reading(o,r,len(received),o[1]['maxReadBytes']));assert code=='ok',(size,code,body)
            chunk=json.loads(body);assert chunk['offset']==len(received)
            decoded=base64.b64decode(chunk['dataBase64'])
            if chunk['eof']:assert not decoded;break
            received+=decoded
        assert received==data,(size,len(received));close(o)
    print('PASS full POST binary/NUL/Unicode request+response below/at/above64000/65536, negotiated reads and EOF')
    o=owner();opening=send('open.scoped.stream.v2',request(o,'/headers'));closing=send('unsubscribe',o[0]);responses=[receive(),receive()]
    assert {x[0]:x[1] for x in responses}=={opening:'5',closing:'ok'},responses
    assert call('open.scoped.stream.v2',request(o))[0]=='5'
    print('PASS actual subscription disposal cancels open before headers and rejects revoked owner')
    o=owner();r=opened(o,'/pending');code,body=call('read.scoped.stream.v2',reading(o,r,0,1));assert code=='ok' and json.loads(body)['dataBase64']=='WA=='
    pending=send('read.scoped.stream.v2',reading(o,r,1,5));duplicate=send('read.scoped.stream.v2',reading(o,r,1,5))
    got,code,body=receive();assert (got,code)==(duplicate,'3'),(got,code,body)
    released=send('release.scoped.stream.v2',json.dumps({'schema':'lakeport.resource.release/1','ownerEpoch':o[1]['ownerEpoch'],'id':r['id']}))
    responses=[receive(),receive()];assert {x[0]:x[1] for x in responses}=={pending:'5',released:'ok'},responses
    assert release(o,r)==('ok','0');close(o)
    o=owner();r=opened(o,'/pending');code,body=call('read.scoped.stream.v2',reading(o,r,0,1));assert code=='ok' and json.loads(body)['dataBase64']=='WA=='
    pending=send('read.scoped.stream.v2',reading(o,r,1,5));closing=send('unsubscribe',o[0]);responses=[receive(),receive()]
    assert {x[0]:x[1] for x in responses}=={pending:'5',closing:'ok'},responses
    fresh=owner();assert fresh[1]['ownerEpoch']!=o[1]['ownerEpoch'];assert call('read.scoped.stream.v2',reading(fresh,r,0,1))[0]=='4';close(fresh)
    print('PASS pending read disposal, one terminal callback, explicit release, fresh owner rejects old resource')
    o=owner();r=opened(o,'/pending')
    for count in [0,262145,True,1.5,'1']:assert call('read.scoped.stream.v2',reading(o,r,0,count))[0]=='3'
    assert call('read.scoped.stream.v2',reading(o,r,1,1))[0]=='3';release(o,r);close(o)
    o=owner();others=[owner(),owner(),owner()];key=send('subscribe:owner.stream.v2','');got,code,body=receive();assert got==key and code=='4'
    for other in others:close(other)
    assert 'TIMEOUT_UNKNOWN_OUTCOME' in call('open.scoped.stream.v2',request(o,'/headers',20))[1]
    r=opened(o,'/pending',120);time.sleep(.18);assert 'TIMEOUT_UNKNOWN_OUTCOME' in call('read.scoped.stream.v2',reading(o,r,0,5))[1]
    r=opened(o,'/drop');assert call('read.scoped.stream.v2',reading(o,r))[0]=='6';close(o)
    time.sleep(.4)
    o=owner();rs=[opened(o,'/pending') for _ in range(4)];assert call('open.scoped.stream.v2',request(o,'/pending'))[0]=='4'
    for r in rs:release(o,r)
    close(o)
    print('PASS strict read validation, owner/resource quotas, timeout, network truncation and cleanup reuse')
finally:
    process.stdin.close();process.wait(timeout=5);server.shutdown();server.server_close()
