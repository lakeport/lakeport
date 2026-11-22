from pathlib import Path
import os,subprocess,socket,threading,json,base64,hashlib
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);MIXED=b'\xef\xbb\xbfA\x00|\\B\xf0\x9f\x99\x82';env=dict(os.environ,TMPDIR=str(T/'tmp'),ASAN_OPTIONS='detect_leaks=0:abort_on_error=1',UBSAN_OPTIONS='halt_on_error=1');results=[]
def run(name,response,status=200):
 s=socket.socket();s.bind(('127.0.0.1',0));s.listen(1);s.settimeout(5);port=s.getsockname()[1];peer={}
 def serve():
  try:
   c,_=s.accept();c.settimeout(5)
   with c:
    head=b''
    while not head.endswith(b'\r\n\r\n'):
     b=c.recv(1)
     if not b:raise EOFError()
     head+=b
    length=int(next((x.split(b':',1)[1] for x in head.split(b'\r\n') if x.lower().startswith(b'content-length:')),b'0'));body=b''
    while len(body)<length:
     b=c.recv(length-len(body))
     if not b:raise EOFError()
     body+=b
    peer.update(bodyHex=body.hex(),method=head.split(b' ',1)[0].decode());c.sendall(b'HTTP/1.1 '+str(status).encode()+b' Test\r\nConnection: close\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: '+str(len(response)).encode()+b'\r\n\r\n'+response)
  except Exception as e:peer['error']=repr(e)
  finally:s.close()
 th=threading.Thread(target=serve);th.start();p=subprocess.run([str(T/'candidate-probe'),'syncpost',f'http://127.0.0.1:{port}/'],env=env,capture_output=True,text=True,timeout=10);th.join(6);(T/('candidate-'+name+'.log')).write_text(p.stdout+p.stderr);p.check_returncode();code,n,b64=p.stdout.rstrip('\r\n').split(' ',2);body=base64.b64decode(b64);assert len(body)==int(n);assert peer.get('bodyHex')==MIXED.hex() and 'error' not in peer
 if name=='invalidUTF8':ok=int(code)==0 and b'invalid_utf8_response' in body
 elif name=='oversize':ok=int(code)==0 and b'response_body_limit' in body
 else:ok=int(code)==status and body==response
 row={'case':name,'status':int(code),'bodyBytes':len(body),'bodySha256':hashlib.sha256(body).hexdigest(),'requestBodyHex':peer['bodyHex'],'pass':ok};results.append(row);assert ok,row
for name,body,status in [('mixed',MIXED,200),('allASCII',bytes(range(128))*300,200),('large',b'x'*29499+b'\0'+b'x'*29496+b'\xf0\x9f\x99\x82',200),('empty',b'',200),('non2xx',MIXED,404),('boundary',b'x'*32499+b'\0'+b'x'*32496+b'\xf0\x9f\x99\x82',200),('invalidUTF8',b'\xff',200),('formerLimitPlusOne',b'x'*65001,200),('largerNul',b'x'*80000+b'\0'+b'y'*20000,200),('oversize',b'x'*1048576,200)]:run(name,body,status)
s=socket.socket();s.bind(('127.0.0.1',0));port=s.getsockname()[1];s.close()
for name,url in [('closed',f'http://127.0.0.1:{port}/'),('scheme','ftp://127.0.0.1/anything')]:
 p=subprocess.run([str(T/'candidate-probe'),'failure',url],env=env,capture_output=True,text=True,timeout=10);p.check_returncode();code,n,b64=p.stdout.rstrip('\r\n').split(' ',2);body=base64.b64decode(b64);ok=int(code)==0 and b'"ok":false' in body and b'offline' not in body;results.append({'case':name,'status':int(code),'body':body.decode(),'pass':ok});assert ok
(T/'candidate-sync-verification.json').write_text(json.dumps({'scope':'task-local synchronous native helper, not app/async acceptance','cases':results},indent=2)+'\n');print('PASS8 real native synchronous HTTP span/status/UTF8/limit/error cases')
