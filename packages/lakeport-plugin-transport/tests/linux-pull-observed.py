"""Real libcurl/network + test-only read-only counters, not a simulated host."""
import base64,http.server,queue,subprocess,sys,threading,time
data=bytes(i%251 for i in range(524291))
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def do_HEAD(self):self.send_response(200);self.end_headers()
    def do_GET(self):
        if self.path=='/slow':time.sleep(.4)
        self.send_response(200);self.end_headers();self.wfile.flush()
        try:
            if self.path=='/pending':self.wfile.write(b'X');self.wfile.flush();time.sleep(.4)
            for i in range(0,len(data),8192):self.wfile.write(data[i:i+8192]);self.wfile.flush();time.sleep(.001)
        except (BrokenPipeError,ConnectionResetError):pass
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
process=subprocess.Popen([sys.argv[1],'--server'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
responses=queue.Queue()
def reading():
    for line in process.stdout:responses.put(fields(base64.b64decode(line).decode(),3))
threading.Thread(target=reading,daemon=True).start();serial=0
def send(method,payload,id=None):
    global serial;serial+=1;key=str(serial if id is None else id)
    process.stdin.write(base64.b64encode(join([key,method,payload]).encode()).decode()+'\n');process.stdin.flush();return key
def receive():return responses.get(timeout=10)
def call(method,payload,id=None):
    key=send(method,payload,id);got,code,body=receive();assert got==key,(got,key,code,body);return code,body
def request(key='pull',path='/binary',method='GET',timeout=3000):return join([key,method,f'http://127.0.0.1:{server.server_port}'+path,'','',str(timeout),'1048576','error','omit'])
def opened(path='/binary',method='GET',id=None):
    code,body=call('open.stream.v1',request(path=path,method=method),id);assert code=='ok',(code,body);return fields(body,4)[0]
def stats(handle):
    code,body=call('__test.pull.stats',handle);assert code=='ok';return list(map(int,body.split('|')))
def no_slots():
    deadline=time.monotonic()+3
    while time.monotonic()<deadline:
        code,n=call('__test.physicalSlots','');assert code=='ok'
        if int(n)==0:return
        time.sleep(.01)
    raise AssertionError('cooperative physical cleanup did not settle in fixture budget')
try:
    h=opened();time.sleep(.08);assert stats(h)==[0,0,0,0,0],stats(h)
    code,body=call('read.stream.v1',join([h,'1']));assert code=='ok';offset,eof,b=fields(body,3);assert offset=='0' and eof=='0' and base64.b64decode(b)==data[:1]
    initial=stats(h);assert initial[0]>0 and initial[1]<=131072 and initial[2]==1 and initial[3]==1
    code,body=call('read.stream.v1',join([h,'1']));assert code=='ok';assert base64.b64decode(fields(body,3)[2])==data[1:2]
    later=stats(h);assert later[2]==initial[2] and later[0]==initial[0]-1
    received=data[:2]
    while True:
        code,body=call('read.stream.v1',join([h,'24576']));assert code=='ok',(code,body)
        offset,eof,b=fields(body,3);assert int(offset)==len(received);chunk=base64.b64decode(b);assert len(chunk)<=24576
        if eof=='1':assert not chunk;break
        received+=chunk
    assert received==data;no_slots()
    print('PASS observed no body callback/buffer before demand; leftovers drain without another callback;131072-byte platform bound; real524291 exact bytes')
    h=opened(method='HEAD',id=0);code,body=call('read.stream.v1',join([h,'1']),id=0);assert code=='ok' and fields(body,3)==['0','1',''];no_slots()
    print('PASS request-ID0 open/read and empty HEAD EOF; no zero-sentinel loss')
    h=opened('/pending');assert call('read.stream.v1',join([h,'1']))[0]=='ok'
    pending=send('read.stream.v1',join([h,'5']));duplicate=send('read.stream.v1',join([h,'5']));r=receive();assert r[0]==duplicate and r[1]=='3',r
    close=send('close.stream.v1',h);replies=[receive(),receive()];assert {x[0]:x[1] for x in replies}=={pending:'5',close:'ok'},replies;no_slots()
    hs=[opened() for _ in range(3)];buffered=send('request.v1',request(key='mixed',path='/slow'));denied=send('open.stream.v1',request(key='over'))
    r=receive();assert r[0]==denied and r[1]=='4',r
    for h in hs:assert call('close.stream.v1',h)==('ok','1')
    cancelled=send('cancel.v1','mixed');replies=[receive(),receive()];assert {x[0]:x[1] for x in replies}=={buffered:'5',cancelled:'ok'},replies;no_slots()
    h=opened();call('close.stream.v1',h);no_slots()
    print('PASS pending-read cancel/terminal-once, shared4 physical slots across buffered+pull, physical cleanup observed and reuse')
finally:
    process.stdin.close();process.wait(timeout=5);server.shutdown();server.server_close()
