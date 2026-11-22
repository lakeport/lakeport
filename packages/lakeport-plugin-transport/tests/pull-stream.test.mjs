import { test } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { setTimeout as delay } from 'node:timers/promises';
import { createTransport, join, fields, from64 } from '../native/web/transport.mjs';
const bytes=Uint8Array.from({length:524291},(_,i)=>i%251);
const server=http.createServer((req,res)=>{
  if(req.url==='/slowheaders'){setTimeout(()=>res.end('late'),200);return;}
  if(req.url==='/pending'){res.writeHead(200);res.flushHeaders();setTimeout(()=>res.end('late'),300);return;}
  if(req.url==='/drop'){res.writeHead(200);res.flushHeaders();setTimeout(()=>res.destroy(),30);return;}
  res.writeHead(req.url==='/error'?418:200,{'content-type':'application/octet-stream'});
  if(req.method==='HEAD'){res.end();return;}
  let offset=0;
  const send=()=>{
    if(res.destroyed)return;
    if(offset>=bytes.length){res.end();return;}
    const end=Math.min(offset+16384,bytes.length);res.write(bytes.subarray(offset,end));offset=end;setTimeout(send,2);
  };send();
});
await new Promise(r=>server.listen(0,'127.0.0.1',r));
const base=`http://127.0.0.1:${server.address().port}`;
const raw=(path,{method='GET',timeout=3000,limit=1048576}={})=>join(['stream-request',method,base+path,'','',String(timeout),String(limit),'error','omit']);
const make=()=>createTransport().methods;
try {
  await test('real binary response larger than LPDT crosses bounded pull chunks with exact offsets',async()=>{
    const m=make();assert.equal(m['capabilities.v1'](),'http-binary.v1');assert.equal(m['capabilities.stream.v1'](),'http-pull.v1');
    const [handle,status]=fields(await m['open.stream.v1'](raw('/binary')),4);assert.equal(status,'200');
    const chunks=[];let offset=0;
    for(;;){
      const wire=await m['read.stream.v1'](join([handle,'24576']));assert.ok(Buffer.byteLength(wire)<65536);
      const [at,eof,body]=fields(wire,3);assert.equal(+at,offset);const chunk=from64(body);
      if(eof==='1'){assert.equal(chunk.length,0);break;}
      assert.ok(chunk.length>0&&chunk.length<=24576);chunks.push(chunk);offset+=chunk.length;
    }
    assert.deepEqual(Buffer.concat(chunks),Buffer.from(bytes));assert.equal(m['close.stream.v1'](handle),'0');
    await assert.rejects(m['read.stream.v1'](join([handle,'1'])),e=>e.code===4);
  });
  await test('HEAD EOF, non-2xx metadata and total response quota',async()=>{
    const m=make();const [head]=fields(await m['open.stream.v1'](raw('/binary',{method:'HEAD'})),4);
    assert.deepEqual(fields(await m['read.stream.v1'](join([head,'1'])),3),['0','1','']);
    const [error,status]=fields(await m['open.stream.v1'](raw('/error')),4);assert.equal(status,'418');m['close.stream.v1'](error);
    const [small]=fields(await m['open.stream.v1'](raw('/binary',{limit:1024})),4);
    await assert.rejects(m['read.stream.v1'](join([small,'1024'])),/RESPONSE_LIMIT/);
  });
  await test('single pending read, explicit cancellation, idle expiry and failed network',async()=>{
    const m=make();const [h]=fields(await m['open.stream.v1'](raw('/pending')),4);
    const read=m['read.stream.v1'](join([h,'5']));const cancelled=assert.rejects(read,e=>e.code===5);
    await assert.rejects(m['read.stream.v1'](join([h,'5'])),/ONE_PENDING_READ/);
    assert.equal(m['close.stream.v1'](h),'1');assert.equal(m['close.stream.v1'](h),'0');await cancelled;
    await assert.rejects(m['open.stream.v1'](raw('/slowheaders',{timeout:25})),/TIMEOUT_UNKNOWN_OUTCOME/);
    const [idle]=fields(await m['open.stream.v1'](raw('/pending',{timeout:25})),4);await delay(50);
    await assert.rejects(m['read.stream.v1'](join([idle,'5'])),/TIMEOUT_UNKNOWN_OUTCOME/);
    const [drop]=fields(await m['open.stream.v1'](raw('/drop')),4);
    await assert.rejects(m['read.stream.v1'](join([drop,'5'])),/NETWORK_OR_TLS_FAILURE/);
  });
  await test('four handle bound, read size validation and release reclaim slots',async()=>{
    const m=make();const hs=[];for(let i=0;i<4;i++)hs.push(fields(await m['open.stream.v1'](raw('/pending')),4)[0]);
    await assert.rejects(m['open.stream.v1'](raw('/pending')),/STREAM_HANDLE_LIMIT/);
    for(const size of ['0','262145','-1','1x'])await assert.rejects(m['read.stream.v1'](join([hs[0],size])),e=>e.code===3);
    hs.forEach(h=>m['close.stream.v1'](h));
    const [h]=fields(await m['open.stream.v1'](raw('/pending')),4);m['close.stream.v1'](h);
  });
  await test('independent reader trace: no read before demand, leftovers drain before more pull, oversized chunk rejects',async()=>{
    let pulls=0,cancels=0;
    const body=new ReadableStream({pull(c){pulls++;c.enqueue(new Uint8Array(32768));},cancel(){cancels++;}},{highWaterMark:0});
    const m=createTransport(async()=>new Response(body)).methods;
    const [h]=fields(await m['open.stream.v1'](raw('/trace')),4);assert.equal(pulls,0);
    for(let i=0;i<4;i++){const [at,,b]=fields(await m['read.stream.v1'](join([h,'8192'])),3);assert.equal(+at,i*8192);assert.equal(from64(b).length,8192);assert.equal(pulls,1);}
    m['close.stream.v1'](h);await delay(0);assert.equal(cancels,1);
    const big=createTransport(async()=>new Response(new ReadableStream({start(c){c.enqueue(new Uint8Array(131073));c.close();}}))).methods;
    const [b]=fields(await big['open.stream.v1'](raw('/largechunk')),4);
    await assert.rejects(big['read.stream.v1'](join([b,'24576'])),/STREAM_BUFFER_LIMIT/);
  });
} finally {server.closeAllConnections();await new Promise(r=>server.close(r));}
