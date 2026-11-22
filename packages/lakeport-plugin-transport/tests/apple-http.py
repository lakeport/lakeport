# Real URLSession executable integration fixtures, no simulator interaction.
import base64, http.server, subprocess, sys, threading, time, ssl, tempfile, pathlib
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def do_GET(self):
        if self.path == '/slow': time.sleep(.3)
        if self.path == '/redirect':
            self.send_response(302); self.send_header('Location','/binary'); self.end_headers(); return
        if self.path == '/drop': self.connection.close(); return
        if self.path == '/truncated':
            self.send_response(200); self.send_header('Content-Length','1024'); self.end_headers();self.wfile.write(b'xx');self.wfile.flush();self.connection.close();return
        self.send_response(418); self.send_header('X-Test','yes'); self.end_headers()
        try: self.wfile.write(b'x'*2048 if self.path == '/large' else bytes(range(256)))
        except (BrokenPipeError, ConnectionResetError): pass
    def do_POST(self):
        body=self.rfile.read(int(self.headers.get('content-length',0)))
        self.send_response(200); self.end_headers(); self.wfile.write(body)
    def do_HEAD(self): self.send_response(200); self.end_headers()
s=http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler)
threading.Thread(target=s.serve_forever,daemon=True).start()
def pack(a,b): return a.replace('\\','\\\\').replace('|','\\p')+'|'+b
def join(xs):
    out=xs[-1]
    for x in reversed(xs[:-1]): out=pack(x,out)
    return out
def take(s):
    out=''; i=0
    while i<len(s):
        if s[i]=='|': return out,s[i+1:]
        if s[i]=='\\': i+=1; out+= '|' if s[i]=='p' else '\\'
        else: out+=s[i]
        i+=1
    raise ValueError(s)
def response(raw):
    assert raw.startswith('OK:'),raw
    raw=base64.b64decode(raw[3:]).decode(); out=[]
    for _ in range(3): a,raw=take(raw); out.append(a)
    return out+[raw]
def call(path,method='GET',body='',timeout='2000',limit='4096',redirect='error',cancel=False,headers=''):
    raw=join(['probe',method,f'http://127.0.0.1:{s.server_port}'+path,headers,body,timeout,limit,redirect,'omit'])
    return subprocess.check_output([sys.argv[1],'request.v1',raw]+(['probe'] if cancel else []),text=True).strip()
try:
    assert base64.b64decode(response(call('/binary'))[3])==bytes(range(256)); print('PASS binary response/non-2xx')
    assert base64.b64decode(response(call('/echo','POST',base64.b64encode(bytes(range(256))).decode()))[3])==bytes(range(256)); print('PASS binary request')
    assert response(call('/binary','HEAD'))[3]==''; print('PASS HEAD')
    assert 'REDIRECT_DISALLOWED' in call('/redirect'); assert response(call('/redirect',redirect='follow'))[0]=='418'; print('PASS redirect policies')
    assert 'RESPONSE_LIMIT' in call('/large',limit='1024'); print('PASS response limit')
    assert 'TIMEOUT_UNKNOWN_OUTCOME' in call('/slow',timeout='30'); print('PASS deadline')
    assert 'ERR:5:CANCELLED_UNKNOWN_OUTCOME' == call('/slow',cancel=True); print('PASS cancel')
    assert 'NETWORK_OR_TLS' in call('/drop'); print('PASS disconnect')
    truncated=call('/truncated');assert 'NETWORK_OR_TLS' in truncated or 'TRUNCATED_HTTP_BODY' in truncated,truncated;print('PASS truncated body is an error, never partial HTTP success')
    assert call('/echo','POST','Zh==').startswith('ERR:3:'); print('PASS malformed binary')
    assert call('/echo',headers=pack('Cookie',pack('x=y',''))).startswith('ERR:4:'); print('PASS rejected credentials')
    with tempfile.TemporaryDirectory(prefix='transport-tls-') as directory:
        root=pathlib.Path(directory)
        (root/'openssl.cnf').write_text('[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n[dn]\nCN=localhost\n[ext]\nsubjectAltName=DNS:localhost,IP:127.0.0.1\n')
        subprocess.run(['openssl','req','-x509','-newkey','rsa:2048','-nodes','-days','1','-keyout',str(root/'key.pem'),'-out',str(root/'cert.pem'),'-config',str(root/'openssl.cnf')],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        tls=http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler)
        context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);context.load_cert_chain(root/'cert.pem',root/'key.pem')
        tls.socket=context.wrap_socket(tls.socket,server_side=True)
        threading.Thread(target=tls.serve_forever,daemon=True).start()
        try:
            raw=join(['tls','GET',f'https://127.0.0.1:{tls.server_port}/binary','','','3000','4096','error','omit'])
            outcome=subprocess.check_output([sys.argv[1],'request.v1',raw],text=True).strip()
            assert 'NETWORK_OR_TLS_FAILURE' in outcome,outcome
            print('PASS rejects untrusted TLS certificate without trust bypass')
        finally: tls.shutdown();tls.server_close()
finally: s.shutdown(); s.server_close()
