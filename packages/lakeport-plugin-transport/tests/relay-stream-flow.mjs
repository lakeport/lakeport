// Actual native-C Lean cursor -> selected real transport -> local HTTP bytes.
import { spawn, execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { createInterface } from 'node:readline';
import { mkdir, writeFile } from 'node:fs/promises';
import { setTimeout as delay } from 'node:timers/promises';
import http from 'node:http';
import { createTransport, join, fields } from '../native/web/transport.mjs';
const exec=promisify(execFile),kind=process.argv[2]||'web';
const task='/home/ubuntu/.cache/lakeport/tasks/transport-20261115/pull-stream';
await mkdir(task+'/tmp',{recursive:true});
const bytes=Buffer.from(Uint8Array.from({length:524291},(_,i)=>i%251));
await writeFile(task+'/fixture.bin',bytes);
const server=http.createServer((req,res)=>{
  if(req.url==='/ready'){res.end('ready');return;}
  res.writeHead(200,{'Content-Type':'application/octet-stream','Content-Length':String(bytes.length)});
  let at=0;const send=()=>{if(res.destroyed)return;if(at===bytes.length){res.end();return;}const end=Math.min(at+16384,bytes.length);res.write(bytes.subarray(at,end));at=end;setTimeout(send,2);};send();
});
await new Promise(r=>server.listen(0,'127.0.0.1',r));
const port=server.address().port;
let native,forward,client;
const pending=new Map();
try {
  if(kind==='apple') {
    let logs='';forward=spawn('ssh',['-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-N','-R',`127.0.0.1:${port}:127.0.0.1:${port}`,'macos-vm'],{stdio:['ignore','ignore','pipe']});forward.stderr.on('data',b=>logs+=b);
    let ready=false;
    for(let i=0;i<30;i++){
      if(forward.exitCode!==null)throw Error('test-only forward failed: '+logs);
      try{const r=await exec('ssh',['-o','BatchMode=yes','macos-vm',`curl --fail --silent --max-time 1 http://127.0.0.1:${port}/ready`]);if(r.stdout==='ready'){ready=true;break;}}catch{}
      await delay(100);
    }
    if(!ready)throw Error('test-only forward not ready');
    native=spawn('ssh',['-o','BatchMode=yes','macos-vm','.cache/lakeport/tasks/transport-20261115/pull-stream/stream-probe'],{stdio:['pipe','pipe','inherit']});
  } else if(kind==='java') native=spawn(task+'/java-stream-probe',[],{stdio:['pipe','pipe','inherit']});
  else if(kind==='linux') native=spawn('/home/ubuntu/.cache/lakeport/tasks/transport-20261115/linux-pull/probe',['--server'],{stdio:['pipe','pipe','inherit']});
  else if(kind==='windows') {
    let logs='';forward=spawn('ssh',['-o','BatchMode=yes','-o','ExitOnForwardFailure=yes','-N','-R',`127.0.0.1:${port}:127.0.0.1:${port}`,'windows-dev'],{stdio:['ignore','ignore','pipe']});forward.stderr.on('data',b=>logs+=b);
    let ready=false;
    for(let i=0;i<10;i++){
      if(forward.exitCode!==null)throw Error('Windows test-only forward failed: '+logs);
      try{const r=await exec('ssh',['-o','BatchMode=yes','windows-dev','curl.exe','--fail','--silent','--max-time','1',`http://127.0.0.1:${port}/ready`]);if(r.stdout==='ready'){ready=true;break;}}catch{}
      await delay(100);
    }
    if(!ready)throw Error('Windows test-only forward not ready');
    const script="$ProgressPreference='SilentlyContinue'; $task=Join-Path $env:USERPROFILE '.cache/lakeport/tasks/transport-20261115/windows-pull'; $env:TMPDIR=Join-Path $task 'tmp'; $env:TMP=$env:TMPDIR; $env:TEMP=$env:TMPDIR; & (Join-Path $task 'probe.exe') --server; exit $LASTEXITCODE";
    native=spawn('ssh',['-o','BatchMode=yes','windows-dev','powershell','-NoProfile','-EncodedCommand',Buffer.from(script,'utf16le').toString('base64')],{stdio:['pipe','pipe','inherit']});
  }
  else if(kind!=='web')throw Error('unknown host');
  const methods=createTransport().methods;
  if(native){
    createInterface({input:native.stdout}).on('line',line=>{
      const [id,code,body]=fields(Buffer.from(line,'base64').toString('utf8'),3);
      const waiter=pending.get(id);if(!waiter)throw Error('unmatched native response');pending.delete(id);waiter.resolve({code,body});
    });
    native.on('exit',code=>{for(const waiter of pending.values())waiter.reject(Error('native host exited '+code));pending.clear();});
  }
  client=spawn(task+'/client/stream-flow',[`http://127.0.0.1:${port}/binary`,task+'/fixture.bin'],{stdio:['pipe','pipe','inherit']});
  const ended=new Promise(r=>client.once('exit',r));
  for await(const line of createInterface({input:client.stdout})) {
    const [id,method,body]=fields(line,3),payload=Buffer.from(body,'base64').toString('utf8');
    let response;
    if(native)response=await new Promise((resolve,reject)=>{pending.set(id,{resolve,reject});native.stdin.write(Buffer.from(join([id,method,payload])).toString('base64')+'\n');});
    else {
      try {response={code:'ok',body:await methods[method](payload)};}
      catch(error){response={code:String(error.code||6),body:error.message};}
    }
    client.stdin.write(Buffer.from(join([response.code,response.body])).toString('base64')+'\n');
  }
  const code=await ended;if(code!==0)throw Error('compiled Lean client failed '+code);
  console.log('PASS compiled Lean stream client through '+kind+' host: real524291-byte response');
} finally {
  if(client&&client.exitCode===null)client.kill('SIGTERM');
  if(native){native.stdin.end();if(native.exitCode===null)native.kill('SIGTERM');}
  if(forward&&forward.exitCode===null)forward.kill('SIGTERM');
  server.closeAllConnections();await new Promise(r=>server.close(r));
}
