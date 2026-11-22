// Actual C-compiled Lean codecs/cursor -> real fetch -> local HTTP response.
import { spawn, execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { setTimeout as delay } from 'node:timers/promises';
import { createInterface } from 'node:readline';
import { writeFile } from 'node:fs/promises';
import http from 'node:http';
import { createTransport, join, fields } from '../native/web/transport.mjs';
const task='/home/ubuntu/.cache/lakeport/tasks/transport-20261115/scoped-v2';
const kind=process.argv[2]||'web',exec=promisify(execFile);
const bytes=Buffer.from(Uint8Array.from({length:524291},(_,i)=>i%251));
await writeFile(task+'/fixture.bin',bytes);
const server=http.createServer((_req,res)=>{
  if(_req.url==='/ready'){res.end('ready');return;}
  res.writeHead(200,{'Content-Type':'application/octet-stream','Content-Length':String(bytes.length)});
  let at=0; const send=()=>{
    if(res.destroyed)return;
    if(at===bytes.length){res.end();return;}
    const end=Math.min(at+8192,bytes.length);res.write(bytes.subarray(at,end));at=end;setTimeout(send,1);
  }; send();
});
await new Promise(r=>server.listen(0,'127.0.0.1',r));
const plugin=createTransport(),subscriptions=new Map();
let native,forward;
const pending=new Map();
if(kind==='apple'){
  const port=server.address().port;
  forward=spawn('ssh',['-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-N','-R',`127.0.0.1:${port}:127.0.0.1:${port}`,'macos-vm'],{stdio:['ignore','ignore','inherit']});
  let ready=false;
  for(let i=0;i<30;i++){
    if(forward.exitCode!==null)throw Error('test-only forward exited');
    try{const r=await exec('ssh',['-o','BatchMode=yes','macos-vm',`curl --fail --silent --max-time 1 http://127.0.0.1:${port}/ready`]);if(r.stdout==='ready'){ready=true;break;}}catch{}
    await delay(100);
  }
  if(!ready)throw Error('test-only forward unavailable');
  native=spawn('ssh',['-o','BatchMode=yes','macos-vm','.cache/lakeport/tasks/transport-20261115/scoped-v2/scoped-probe'],{stdio:['pipe','pipe','inherit']});
}else if(kind==='java')native=spawn(task+'/java-scoped-probe',[],{stdio:['pipe','pipe','inherit']});
else if(kind==='linux')native=spawn('/home/ubuntu/.cache/lakeport/tasks/transport-20261115/desktop-scoped-v2/linux/scoped-probe',['--server'],{stdio:['pipe','pipe','inherit']});
else if(kind==='windows'){
  const port=server.address().port;
  forward=spawn('ssh',['-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-N','-R',`127.0.0.1:${port}:127.0.0.1:${port}`,'windows-dev'],{stdio:['ignore','ignore','inherit']});
  let ready=false;
  for(let i=0;i<10;i++){
    if(forward.exitCode!==null)throw Error('Windows test-only forward exited');
    try{const r=await exec('ssh',['-o','BatchMode=yes','windows-dev','curl.exe','--fail','--silent','--max-time','1',`http://127.0.0.1:${port}/ready`]);if(r.stdout==='ready'){ready=true;break;}}catch{}
    await delay(100);
  }
  if(!ready)throw Error('Windows test-only forward unavailable');
  const script="$ProgressPreference='SilentlyContinue'; $task=Join-Path $env:USERPROFILE '.cache/lakeport/tasks/transport-20261115/desktop-scoped-v2'; $env:TMPDIR=Join-Path $task 'tmp'; $env:TMP=$env:TMPDIR; $env:TEMP=$env:TMPDIR; & (Join-Path $task 'scoped-probe.exe') --server; exit $LASTEXITCODE";
  native=spawn('ssh',['-o','BatchMode=yes','windows-dev','powershell','-NoProfile','-EncodedCommand',Buffer.from(script,'utf16le').toString('base64')],{stdio:['pipe','pipe','inherit']});
}
else if(kind!=='web')throw Error('unknown host');
if(native){
  createInterface({input:native.stdout}).on('line',line=>{
    const [id,code,body]=fields(Buffer.from(line,'base64').toString('utf8'),3);
    const waiter=pending.get(id);if(!waiter)throw Error('unmatched native completion');pending.delete(id);waiter.resolve({code,body});
  });
  native.on('exit',code=>{for(const waiter of pending.values())waiter.reject(Error('native host exited '+code));pending.clear();});
}
const client=spawn(task+'/scoped-stream-flow',[`http://127.0.0.1:${server.address().port}/binary`,task+'/fixture.bin'],{stdio:['pipe','pipe','inherit']});
const ended=new Promise(r=>client.once('exit',r));
try {
  for await(const line of createInterface({input:client.stdout})) {
    const [id,method,body]=fields(line,3),payload=Buffer.from(body,'base64').toString('utf8');
    let code='ok',result;
    try {
      if(native){
        const reply=await new Promise((resolve,reject)=>{pending.set(id,{resolve,reject});native.stdin.write(Buffer.from(join([id,method,payload])).toString('base64')+'\n');});
        code=reply.code;result=reply.body;
      }else if(method.startsWith('subscribe:')) {
        code='event';
        const unsubscribe=plugin.streams[method.slice(10)](payload,event=>{result=event;},(tag,message)=>{throw Object.assign(new Error(message),{code:tag});});
        subscriptions.set(id,unsubscribe);
      } else if(method==='unsubscribe') { subscriptions.get(payload)?.();subscriptions.delete(payload);result=''; }
      else result=await plugin.methods[method](payload);
    } catch(error) { code=String(error.code||6);result=error.message; }
    client.stdin.write(Buffer.from(join([code,result])).toString('base64')+'\n');
  }
  const code=await ended;if(code!==0)throw Error('compiled scoped Lean client failed '+code);
  console.log('PASS C-compiled Lean scoped client through '+kind+': real524291-byte HTTP and subscription disposal, no JS semantic fallback');
} finally {
  for(const unsubscribe of subscriptions.values())unsubscribe();
  if(client.exitCode===null)client.kill('SIGTERM');
  if(native){native.stdin.end();if(native.exitCode===null)native.kill('SIGTERM');}
  if(forward&&forward.exitCode===null)forward.kill('SIGTERM');
  server.closeAllConnections();await new Promise(r=>server.close(r));
}
