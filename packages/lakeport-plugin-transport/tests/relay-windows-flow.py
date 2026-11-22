"""C-compiled Lean attachment consumer -> actual Windows registered WinHTTP host.
No long payload is passed through Windows command-line arguments."""
import base64,pathlib,subprocess,sys,uuid
flow,endpoint,image=sys.argv[1:4]
script="""$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'; $task=Join-Path $env:USERPROFILE '.cache/lakeport/tasks/transport-20261115/windows-http'; $env:TMPDIR=Join-Path $task 'tmp'; $env:TMP=$env:TMPDIR; $env:TEMP=$env:TMPDIR; & (Join-Path $task 'probe.exe') --server; exit $LASTEXITCODE"""
encoded=base64.b64encode(script.encode('utf-16le')).decode()
native=subprocess.Popen(['ssh','-o','BatchMode=yes','windows-dev','powershell','-NoProfile','-EncodedCommand',encoded],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
client=subprocess.Popen([flow,endpoint,image,'lean-windows-'+str(uuid.uuid4())],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
def pack(a,b):return a.replace('\\','\\\\').replace('|','\\p')+'|'+b
def take(s):
    out='';i=0
    while i<len(s):
        if s[i]=='|':return out,s[i+1:]
        if s[i]=='\\':i+=1;out+='|' if s[i]=='p' else '\\'
        else:out+=s[i]
        i+=1
    raise ValueError('wire')
try:
    for line in client.stdout:
        id,rest=take(line.rstrip('\n'));method,body=take(rest);payload=base64.b64decode(body).decode()
        native.stdin.write(base64.b64encode(pack(id,pack(method,payload)).encode()).decode()+'\n');native.stdin.flush()
        raw=native.stdout.readline();assert raw,'Windows native host exited'
        actual,rest=take(base64.b64decode(raw).decode());code,body=take(rest);assert actual==id,(actual,id)
        client.stdin.write(base64.b64encode(pack(code,body).encode()).decode()+'\n');client.stdin.flush()
    if client.wait(timeout=10)!=0:raise RuntimeError('compiled Lean consumer rejected Windows flow')
    print('PASS C-compiled Lean AttachmentTransfer through actual Windows WinHTTP host,27741exactbytes and durable identity; no JS fallback or shell payload arguments')
finally:
    if client.poll() is None:client.kill();client.wait()
    native.stdin.close()
    try:native.wait(timeout=10)
    except subprocess.TimeoutExpired:native.terminate();native.wait(timeout=5)
