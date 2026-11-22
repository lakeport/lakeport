# Native adapter against actual Harbor Chat compiled-Lean/R2 attachment service.
# This is network integration evidence, not a simulator UI assertion.
import base64, hashlib, pathlib, subprocess, sys, uuid
probe, origin, image = sys.argv[1:4]
def pack(a,b): return a.replace('\\','\\\\').replace('|','\\p')+'|'+b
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
    raise ValueError('missing field')
def call(method,path,body=b'',headers='',cancel=False,base=origin):
    raw=join(['native-app',method,base+path,headers,base64.b64encode(body).decode(),'3000','32768','error','omit'])
    out=subprocess.check_output([probe,'request.v1',raw]+(['native-app'] if cancel else []),text=True).strip()
    if not out.startswith('OK:'):return out
    s=base64.b64decode(out[3:]).decode();fields=[]
    for _ in range(3):v,s=take(s);fields.append(v)
    return fields+[base64.b64decode(s)]
cap=call('GET','/api/attachments/v1/capabilities')
assert cap[0]=='200' and cap[3]==b'harbor-attachments.v1',cap
body=pathlib.Path(image).read_bytes();assert len(body)<=32768
identifier='native-'+str(uuid.uuid4());path='/api/attachments/v1/'+identifier
headers=pack('Content-Type',pack('image/png',pack('X-Harbor-Filename',pack(base64.b64encode('native photo.png'.encode()).decode(),''))))
put=call('PUT',path,body,headers);assert put[0]=='201' and put[3].decode()==identifier,put
get=call('GET',path);assert get[0]=='200' and get[3]==body,get
assert call('PUT',path,body,headers)[0]=='200'
assert call('PUT',path,b'changed',headers)[0]=='409'
assert call('GET','/api/attachments/v1/missing-native-file')[0]=='404'
assert call('GET',path,cancel=True)=='ERR:5:CANCELLED_UNKNOWN_OUTCOME'
assert 'NETWORK_OR_TLS_FAILURE' in call('GET',path,base='http://127.0.0.1:19789')
print('PASS native transport -> actual chat compiled-Lean/R2 service: capability, binary upload/download, idempotency, conflicting bytes, missing file, cancellation and unavailable endpoint')
print('Downloaded bytes',len(body),'SHA256',hashlib.sha256(get[3]).hexdigest())
