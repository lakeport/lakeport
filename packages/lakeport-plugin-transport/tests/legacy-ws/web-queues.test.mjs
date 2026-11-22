import test from 'node:test';
import assert from 'node:assert/strict';
import {LegacyWebSockets} from '../../../lakeport-cli/web-runtime/legacy-websockets.mjs';
const wait=()=>new Promise(resolve=>setTimeout(resolve,10));
function harness(extra={}) {
 const events=[],sockets=[];const adapter=new LegacyWebSockets({
  createSocket:()=>{const ws={readyState:1,bufferedAmount:0,protocol:'',sent:[],send(data){this.sent.push(data)},close(code,reason){this.closeCode=code;this.closeReason=reason}};sockets.push(ws);return ws},
  encodeBinary:b=>Buffer.from(b).toString('base64'),decodeBinary:t=>new Uint8Array(Buffer.from(t,'base64')),
  emit:(...event)=>events.push(event),...extra,
 });adapter.execute(9,1,'ws://localhost/','');sockets[0].onopen();
 return {adapter,events,ws:sockets[0]};
}
test('Blob conversion preserves mixed message order and view byte offsets',async()=>{
 const h=harness();let resolve;
 h.ws.onmessage({data:{size:2,arrayBuffer:()=>new Promise(r=>{resolve=r})}});
 h.ws.onmessage({data:'second'});h.ws.onmessage({data:Uint8Array.of(9,3,4,8).subarray(1,3)});
 await wait();assert.equal(h.events.length,1);resolve(Uint8Array.of(1,2).buffer);await wait();
 assert.deepEqual(h.events.slice(1),[[15,1,0,'AQI='],[8,1,0,'second'],[15,1,1,'AwQ=']]);h.adapter.dispose();
});
test('late Blob result after close or owner disposal cannot emit success',async()=>{
 for(const dispose of [false,true]){
  const h=harness();let resolve;h.ws.onmessage({data:{size:2,arrayBuffer:()=>new Promise(r=>{resolve=r})}});await wait();
  if(dispose)h.adapter.dispose();else h.adapter.execute(11,2,'1','bye');
  const before=h.events.length;resolve(Uint8Array.of(1,2).buffer);await wait();assert.equal(h.events.length,before);h.adapter.dispose();
 }
});
test('bounded pending conversion, sendbuffer and canonical binary rejection',async()=>{
 let release;const h=harness();
 h.ws.onmessage({data:{size:2,arrayBuffer:()=>new Promise(r=>{release=r})}});await wait();
 for(let i=0;i<17;i++)h.ws.onmessage({data:'queued'});
 assert.deepEqual(h.events.at(-1),[10,1,1013,'conversion_queue_full']);assert.equal(h.ws.closeCode,4013);
 release(new ArrayBuffer(2));await wait();assert.equal(h.events.filter(e=>e[0]===8||e[0]===15).length,0);h.adapter.dispose();
 for(const text of ['AB==','AAB=','AA=A','A','AA==x','éééé']){
  const p=harness();p.adapter.execute(15,2,'1',text);assert.equal(p.events.at(-1)[2],1003);assert.equal(p.ws.sent.length,0);p.adapter.dispose();
 }
 const p=harness();p.ws.bufferedAmount=262144;p.adapter.execute(10,2,'1','x');assert.deepEqual(p.events.at(-1),[10,1,1013,'send_buffer_full']);assert.equal(p.ws.sent.length,0);p.adapter.dispose();
});
test('four tracked connections and queued event ceiling fail explicitly',async()=>{
 let allow=true;const h=harness({canDeliver:()=>allow});allow=false;
 for(let i=0;i<100;i++)h.ws.onmessage({data:'queued'});
 assert.ok(h.adapter.events.length<=64);assert.ok(h.adapter.eventBytes<=1048576+123);
 allow=true;h.adapter.drain();assert.equal(h.events.at(-1)[2],1013);h.adapter.dispose();
 const p=harness();for(let i=2;i<=5;i++)p.adapter.execute(9,i,'ws://localhost/','');assert.deepEqual(p.events.at(-1),[10,5,1013,'connection_limit']);assert.equal(p.adapter.physical.size,4);p.adapter.dispose();
});

test('stalled conversion deadline fails locally and late success stays suppressed',async()=>{
 const h=harness({conversionTimeoutMs:10});let resolve;
 h.ws.onmessage({data:{size:1,arrayBuffer:()=>new Promise(r=>{resolve=r})}});
 await new Promise(r=>setTimeout(r,25));assert.deepEqual(h.events.at(-1),[10,1,1006,'binary_read_timeout']);
 resolve(new ArrayBuffer(1));await wait();assert.equal(h.events.filter(e=>e[0]===15).length,0);h.adapter.dispose();
});
