# Actual URLSession bounded-pull execution, no simulator interaction.
import base64,http.server,subprocess,threading,time,sys
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def do_HEAD(self):self.send_response(200);self.end_headers()
    def do_GET(self):
        if self.path=='/slowheaders':time.sleep(.2)
        self.send_response(418 if self.path=='/error' else 200);self.send_header('Content-Type','application/octet-stream');
        if self.path=='/drop':self.send_header('Content-Length','1024')
        self.end_headers();self.wfile.flush()
        if self.path=='/pending':self.wfile.write(b'X');self.wfile.flush();time.sleep(.5)
        if self.path=='/drop':time.sleep(.05);self.connection.shutdown(2);self.connection.close();return
        data=b'late' if self.path in ['/pending','/slowheaders'] else bytes(i%251 for i in range(524291))
        try:
            for i in range(0,len(data),16384):self.wfile.write(data[i:i+16384]);self.wfile.flush();time.sleep(.002)
        except (BrokenPipeError,ConnectionResetError):pass
server=http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler)
threading.Thread(target=server.serve_forever,daemon=True).start()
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
process=subprocess.Popen([sys.argv[1]],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
serial=0
base=f'http://127.0.0.1:{server.server_port}'
def send(method,payload):
    global serial;serial+=1;key=str(serial)
    process.stdin.write(base64.b64encode(join([key,method,payload]).encode()).decode()+'\n');process.stdin.flush();return key
def receive():
    line=process.stdout.readline();assert line,'native probe exited'
    return fields(base64.b64decode(line).decode(),3)
def call(method,payload):
    key=send(method,payload);actual,code,body=receive();assert actual==key,(actual,key);return code,body
request=lambda path,method='GET',timeout=3000,limit=1048576:join(['stream-request',method,base+path,'','',str(timeout),str(limit),'error','omit'])
def opened(path,**kwargs):
    code,body=call('open.stream.v1',request(path,**kwargs));assert code=='ok',(code,body);return fields(body,4)
try:
    assert call('capabilities.v1','')==('ok',sys.argv[2] if len(sys.argv)>2 else 'http-binary.v1')
    assert call('capabilities.stream.v1','')==('ok',sys.argv[3] if len(sys.argv)>3 else 'http-pull.v1')
    h,status,*_=opened('/binary');assert status=='200';time.sleep(.1);received=b''
    while True:
        code,body=call('read.stream.v1',join([h,'24576']));assert code=='ok',(code,body)
        offset,eof,data=fields(body,3);assert int(offset)==len(received);chunk=base64.b64decode(data)
        assert len(chunk)<=24576
        if eof=='1':assert chunk==b'';break
        assert chunk;received+=chunk
    assert received==bytes(i%251 for i in range(524291));assert call('close.stream.v1',h)==('ok','0')
    print('PASS real524291-byte response through bounded reads, exact offsets, EOF and retirement')
    h,*_=opened('/binary',method='HEAD');assert fields(call('read.stream.v1',join([h,'1']))[1],3)==['0','1','']
    h,status,*_=opened('/error');assert status=='418';call('close.stream.v1',h)
    h,*_=opened('/binary',limit=1024)
    for _ in range(20):
        code,body=call('read.stream.v1',join([h,'100']))
        if code!='ok':assert 'RESPONSE_LIMIT' in body;break
    else:raise AssertionError('quota not enforced')
    print('PASS HEAD, non-2xx metadata and total quota')
    h,*_=opened('/pending');assert base64.b64decode(fields(call('read.stream.v1',join([h,'1']))[1],3)[2])==b'X';read=send('read.stream.v1',join([h,'1']));duplicate=send('read.stream.v1',join([h,'1']))
    actual,code,body=receive();assert actual==duplicate and code=='3' and 'ONE_PENDING_READ' in body,(actual,code,body,duplicate,read)
    close=send('close.stream.v1',h);results={r[0]:r[1:] for r in [receive(),receive()]}
    assert results[read]==['5','CANCELLED_UNKNOWN_OUTCOME'];assert results[close]==['ok','1']
    assert call('close.stream.v1',h)==('ok','0')
    print('PASS one pending read, cancellation, idempotent release')
    assert 'TIMEOUT_UNKNOWN_OUTCOME' in call('open.stream.v1',request('/slowheaders',timeout=25))[1]
    # Allow actual native session/header setup before measuring idle expiry.
    h,*_=opened('/pending',timeout=1000);time.sleep(1.1);assert 'TIMEOUT_UNKNOWN_OUTCOME' in call('read.stream.v1',join([h,'1']))[1]
    h,*_=opened('/drop');message=call('read.stream.v1',join([h,'1']))[1];assert 'NETWORK_OR_TLS_FAILURE' in message or 'TRUNCATED_HTTP_BODY' in message,message
    print('PASS open deadline, idle expiry and connection loss')
    time.sleep(.6) # URLConnection cancellation retires locally before cooperative socket cleanup.
    handles=[opened('/pending')[0] for _ in range(4)]
    assert 'STREAM_HANDLE_LIMIT' in call('open.stream.v1',request('/pending'))[1]
    for size in ['0','24577','-1','1x']:assert call('read.stream.v1',join([handles[0],size]))[0]=='3'
    for h in handles:call('close.stream.v1',h)
    print('PASS four-handle/read bounds and reclaimed slots')
finally:
    process.stdin.close();process.wait(timeout=5);server.shutdown();server.server_close()
