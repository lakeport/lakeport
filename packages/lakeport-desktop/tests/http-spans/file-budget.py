from pathlib import Path
import subprocess,os,json,base64,re
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);F=T/'file-fixtures';F.mkdir(exist_ok=True);rows=[]
for n in [63000,64000,64001,65000,65001,1048576]:
 p=F/f'{n}.dat'
 with p.open('wb') as f:f.write(b'x'*n)
for subject,mode,n,expected,readbytes in [('baseline','syncpost',1048576,0,0),('candidate','syncpost',1048576,0,0),('baseline','request',1048576,0,1048576),('candidate','request',1048576,0,0),('baseline','request',63000,200,63000),('candidate','request',63000,200,63000),('baseline','request',64000,0,64000),('candidate','request',64000,200,64000),('candidate','request',64001,200,64001),('baseline','syncpost',65000,200,65000),('candidate','syncpost',65000,200,65000),('candidate','syncpost',65001,200,65001),('candidate','request','fifo',404,0)]:
 if subject=='baseline':continue
 p=F/(str(n)+'.dat')
 if n=='fifo' and not p.exists():os.mkfifo(p,0o600)
 env={**os.environ,'TMPDIR':str(T/'tmp'),'ASAN_OPTIONS':'detect_leaks=0:abort_on_error=1','UBSAN_OPTIONS':'halt_on_error=1'}
 r=subprocess.run([str(T/'linux-file-budget-probe'),mode,'file://'+str(p)],env=env,capture_output=True,text=True,timeout=5);r.check_returncode();code,count,b64=r.stdout.rstrip('\r\n').split(' ',2);body=base64.b64decode(b64);reads=int(re.search(r'native_file_bytes=(\d+)',r.stderr)[1]);assert int(code)==expected and reads==readbytes and len(body)==int(count)
 if expected==200:assert body==b'x'*n
 row={'subject':subject,'mode':mode,'fileBytes':n,'status':int(code),'returnedBodyBytes':len(body),'actualNativeFileReadBytes':reads,'pass':True};rows.append(row);(T/'linux-file-budget-verification.json').write_text(json.dumps(rows,indent=2)+'\n');print(row,flush=True)
print('Linux file ceilings preserved, oversized reads avoided, nonregular source promptly404 PASS')
