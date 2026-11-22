// Actual C-compiled Lean codecs/cursor -> real fetch -> local HTTP response.
import { spawn, execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { setTimeout as delay } from 'node:timers/promises';
import { createInterface } from 'node:readline';
import { writeFile } from 'node:fs/promises';
import http from 'node:http';
import { createTransport, join, fields } from '../native/web/transport.mjs';
const nativeTask='/home/ubuntu/.cache/lakeport/tasks/transport-20261115/scoped-v2';
const task=process.env.LAKEPORT_EVENTSOURCE_TASK;
if(!task)throw Error('LAKEPORT_EVENTSOURCE_TASK required');
const kind=process.argv[2]||'web',mode=process.argv[3]||'normal',declaredLength=process.argv[4]==='declared-length',exec=promisify(execFile);
let readRequests=0,readCounts=[];
let connections=0,liveBeforeEof=false,heldResponse,expired=false;
const headersObserved=[];
function sendBounded(res,text){
  let at=0;
  const send=()=>{if(res.destroyed)return;if(at>=text.length){res.end();return;}
    res.write(text.slice(at,at+16384));at+=16384;setTimeout(send,2);};send();
}
const server=http.createServer((req,res)=>{
  if(req.url==='/ready'){res.end('ready');return;}
  connections++;headersObserved.push({lastId:req.headers['last-event-id']??null,accept:req.headers.accept,cacheControl:req.headers['cache-control']});
  if(mode==='terminal'){res.writeHead(200,{'Content-Type':'text/event-stream'});sendBounded(res,'data:ok\n\n'+'x'.repeat(1048577));return;}
  if(mode==='batch' && connections===2){res.writeHead(204);res.end();return;}
  if(mode==='batch'){res.writeHead(200,{'Content-Type':'text/event-stream'});res.end('data:x\n\n'.repeat(1000));return;}
  if(mode==='wire-budget'){res.writeHead(200,{'Content-Type':'text/event-stream'});sendBounded(res,'retry:7\nid:'+'\\'.repeat(270000)+'\n\n');return;}
  if(mode==='mime'){res.writeHead(200,{'Content-Type':'application/json'});res.end('{}');return;}
  if(mode==='network'){
    if(connections===1){res.writeHead(200,{'Content-Type':'text/event-stream',...(declaredLength?{'Content-Length':'10000'}:{})});heldResponse=res;res.write('retry:7\nid:network\ndata:before\n\n');return;}
    if(req.headers['last-event-id']!=='network')throw Error('network retry lost dispatched ID');
    if(connections===2){res.writeHead(200,{'Content-Type':'text/event-stream'});res.end('data:after\n\n');return;}
    if(connections===3){res.writeHead(204);res.end();return;}
    throw Error('network retry continued after204');
  }
  if(connections===1){
    if(req.headers['last-event-id'])throw Error('unexpected initial event ID');
    res.writeHead(200,{'Content-Type':'TEXT/EVENT-STREAM; charset=ignored'});
    const first=Buffer.from('\uFEFF:comment\rretry:7\r\nid:first\nevent:custom\ndata:hello\ndata:world\n\n');
    heldResponse=res;let at=0;
    const send=()=>{if(res.destroyed)return;if(at===first.length)return;res.write(first.subarray(at,++at));setTimeout(send,1);};send();
  }else if(connections===2){
    if(req.headers['last-event-id']!=='carry')throw Error('Last-Event-ID did not carry dispatched state');
    res.writeHead(200,{'Content-Type':'text/event-stream'});res.end('id:\ndata:second\n\n');
  }else if(connections===3){
    if(req.headers['last-event-id'])throw Error('Last-Event-ID reset did not omit header');
    res.writeHead(204);res.end();
  }else throw Error('204 connection unexpectedly retried');
});
const deadline=setTimeout(()=>{expired=true;server.closeAllConnections();},360000);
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
}else if(kind==='java')native=spawn(nativeTask+'/java-scoped-probe',[],{stdio:['pipe','pipe','inherit']});
else if(kind==='linux'){if(!process.env.LAKEPORT_EVENTSOURCE_NATIVE)throw Error('LAKEPORT_EVENTSOURCE_NATIVE required');native=spawn(process.env.LAKEPORT_EVENTSOURCE_NATIVE,['--server'],{stdio:['pipe','pipe','inherit']});}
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
const client=spawn(task+'/EventSourceFlowProbe',[`http://127.0.0.1:${server.address().port}/sse`,mode],{stdio:['pipe','pipe','inherit']});
const ended=new Promise(r=>client.once('exit',r));
try {
  for await(const line of createInterface({input:client.stdout})) {
    const [id,method,body]=fields(line,3),payload=Buffer.from(body,'base64').toString('utf8');
    if(method==='observed'){
      if(mode==='network'&&payload==='before'){
        if(!heldResponse||heldResponse.writableEnded)throw Error('network fixture was not live');
        liveBeforeEof=true;heldResponse.destroy();
      }
      if(payload==='hello\nworld'){
        if(!heldResponse||heldResponse.writableEnded)throw Error('first event was delayed until EOF');
        liveBeforeEof=true;heldResponse.end(Buffer.concat([Buffer.from('id:carry\n\ndata:'),Buffer.from([0xc2,0x41]),Buffer.from('\n\ndata:discarded')]));
      }
      continue;
    }
    let code='ok',result;
    if(method==='read.scoped.stream.v2'){const n=JSON.parse(payload).maxBytes;readRequests++;readCounts.push(n);if(n<=1)throw Error('one-byte host read');}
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
  if(expired||(!['mime','wire-budget','batch','terminal'].includes(mode)&&!liveBeforeEof)||connections!==(['mime','wire-budget','batch','terminal'].includes(mode)?(mode==='batch'?2:1):3))throw Error('real SSE lifecycle mismatch');
  await writeFile(task+'/network-'+kind+'-'+mode+(declaredLength?'-declared-length':'')+'.json',JSON.stringify({host:kind,mode,declaredLength,connections,headersObserved,readRequests,readCounts,liveEventBeforeEof:liveBeforeEof,serverEndedOnlyAfterActualLeanMessage:['mime','wire-budget','batch','terminal'].includes(mode)?null:true,limits:'Native compiled Lean client, not full app/device or Wasm network receipt; credentials/nonASCII reconnect ID explicitly unavailable'},null,2)+'\n');
  console.log('PASS C-compiled Lean EventSource through '+kind+' mode='+mode+': '+(mode==='batch'?'1000 messages, bounded read demand, EOF reconnect and 204 stop':mode==='terminal'?'completed prefix before LINE_LIMIT, owner disposed, no reconnect':mode==='wire-budget'?'oversized escaped server ID rejects before reconnect effect':mode==='mime'?'bad MIME stops with one connection/no events':mode==='network'?'live delivery before socket loss,native failure reconnect,Last-Event-ID carry,204 stop':'live delivery before EOF,retry,Last-Event-ID carry/reset,204 stop')+',subscription disposal');
} finally {
  clearTimeout(deadline);
  for(const unsubscribe of subscriptions.values())unsubscribe();
  if(client.exitCode===null)client.kill('SIGTERM');
  if(native){native.stdin.end();if(native.exitCode===null)native.kill('SIGTERM');}
  if(forward&&forward.exitCode===null)forward.kill('SIGTERM');
  server.closeAllConnections();await new Promise(r=>server.close(r));
}
