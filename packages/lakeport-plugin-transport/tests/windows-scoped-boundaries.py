"""Actual Windows scoped native registry: typed JSON, ID0 and bounded error leases."""
import base64,http.server,json,subprocess,sys,threading,time
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self,*args):pass
    def do_GET(self):
        self.send_response(200);self.send_header('Content-Type','application/octet-stream');self.send_header('Content-Length','1');self.end_headers()
        try:self.wfile.write(b'X')
        except (BrokenPipeError,ConnectionResetError,ConnectionAbortedError):pass
server=http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler);threading.Thread(target=server.serve_forever,daemon=True).start()
def join(xs):
    out=xs[-1]
    for x in reversed(xs[:-1]):out=x.replace('\\','\\\\').replace('|','\\p')+'|'+out
    return out
def take(s):
    out='';i=0
    while i<len(s):
        if s[i]=='|':return out,s[i+1:]
        if s[i]=='\\':i+=1;out+='|' if s[i]=='p' else '\\'
        else:out+=s[i]
        i+=1
    raise ValueError('wire')
process=subprocess.Popen([sys.argv[1],'--server'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True);serial=0
def call(method,payload,id=None):
    global serial;serial+=1;key=str(serial if id is None else id)
    process.stdin.write(base64.b64encode(join([key,method,payload]).encode()).decode()+'\n');process.stdin.flush()
    raw=base64.b64decode(process.stdout.readline()).decode();got,rest=take(raw);code,body=take(rest);assert got==key,(got,key,code,body);return code,body
try:
    code,raw=call('subscribe:owner.stream.v2','',0);assert code=='event';owner=json.loads(raw)['ownerEpoch']
    assert call('subscribe:owner.stream.v2','',0)[0]=='3'
    def opening():return json.dumps({'schema':'lakeport.http.open/2','ownerEpoch':owner,'request':join(['bounds','GET',f'http://127.0.0.1:{server.server_port}/idle','','','500','4096','error','omit'])})
    def reading(id,offset=0,count=1):return json.dumps({'schema':'lakeport.resource.read/1','ownerEpoch':owner,'id':id,'offset':offset,'maxBytes':count})
    code,raw=call('open.scoped.stream.v2',opening(),0);assert code=='ok';r=json.loads(raw)['resource']
    code,raw=call('read.scoped.stream.v2',reading(r['id']),0);assert code=='ok' and json.loads(raw)['dataBase64']=='WA=='
    code,raw=call('read.scoped.stream.v2',reading(r['id'],1),0);assert code=='ok' and json.loads(raw)['eof']
    print('PASS owner/open/read requestID0 and duplicate subscription rejection without revoking original owner')
    for raw in ['[]','{}','null','{bad}','{"schema":"lakeport.http.open/2","ownerEpoch":true,"request":"x"}',opening()+' trailing',opening().replace('"request":','"extra":0,"request":')]:
        assert call('open.scoped.stream.v2',raw)[0]=='3',raw
    for n in [True,-1,1.25,'1',9007199254740992]:assert call('read.scoped.stream.v2',reading('unknown',count=n))[0]=='3'
    print('PASS native Windows JSON strict shapes/types, trailing garbage and safe-integer rejection')
    resources=[]
    for batch in range(5):
        for _ in range(4):
            code,raw=call('open.scoped.stream.v2',opening());assert code=='ok',(code,raw);resources.append(json.loads(raw)['resource']['id'])
        time.sleep(.65)
    for i,id in enumerate(resources):
        code,raw=call('read.scoped.stream.v2',reading(id));assert code==('4' if i<4 else '6'),(i,code,raw)
        if i>=4:assert raw=='TIMEOUT_UNKNOWN_OUTCOME'
        assert call('read.scoped.stream.v2',reading(id))[0]=='4'
    assert call('unsubscribe','0')[0]=='ok'
    assert call('open.scoped.stream.v2',opening())[0]=='5'
    print('PASS20 real idle expiries retain exactly16 one-use diagnostics, evict earliest4, retire resources and reject revoked owner')
finally:
    process.stdin.close();process.wait(timeout=5);server.shutdown();server.server_close()
