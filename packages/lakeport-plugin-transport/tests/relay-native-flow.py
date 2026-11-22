# Relay actual compiled Lean app helper effects to the real native adapter process.
import base64, pathlib, shlex, subprocess, sys, uuid
flow, endpoint, image, host = sys.argv[1:5]
if host=='apple':
    native=['ssh','-o','BatchMode=yes','macos-vm']
else: native=[host]
def pack(a,b):return a.replace('\\','\\\\').replace('|','\\p')+'|'+b
def take(s):
    out='';i=0
    while i<len(s):
        if s[i]=='|':return out,s[i+1:]
        if s[i]=='\\':i+=1;out+='|' if s[i]=='p' else '\\'
        else:out+=s[i]
        i+=1
    raise ValueError('wire')
p=subprocess.Popen([flow,endpoint,image,'lean-native-'+str(uuid.uuid4())],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
try:
    for line in p.stdout:
        rid,rest=take(line.rstrip('\n'));method,payload=take(rest)
        payload=base64.b64decode(payload).decode()
        command=native+[shlex.join(['.cache/lakeport/tasks/transport-20261115/transport-probe',method,payload])] if host=='apple' else native+[method,payload]
        output=subprocess.check_output(command,text=True).strip()
        if output.startswith('OK:'):
            wire=pack('ok',base64.b64decode(output[3:]).decode())
        elif output.startswith('ERR:'):
            _,code,message=output.split(':',2);wire=pack(code,message)
        else:raise ValueError(output)
        p.stdin.write(base64.b64encode(wire.encode()).decode()+'\n');p.stdin.flush()
    if p.wait(timeout=10)!=0:raise RuntimeError('compiled client rejected flow')
finally:
    if p.poll() is None:p.kill();p.wait()
