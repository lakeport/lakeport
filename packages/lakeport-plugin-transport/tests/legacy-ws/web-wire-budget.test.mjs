import test from 'node:test';
import assert from 'node:assert/strict';
import {LegacyWebSockets} from '../../../lakeport-cli/web-runtime/legacy-websockets.mjs';
import {encodeEffectResponse,decodeEffectResponse,truncateEffectText} from '../../../lakeport-cli/web-runtime/lpst.mjs';
const enc=new TextEncoder();
function fixture(){
 const frames=[],events=[];
 const ws={readyState:1,bufferedAmount:0,protocol:'',send(){},close(){}};
 const adapter=new LegacyWebSockets({createSocket:()=>ws,encodeBinary:b=>Buffer.from(b).toString('base64'),decodeBinary:t=>new Uint8Array(Buffer.from(t,'base64')),
 emit:(tag,id,code,payload)=>{const frame=encodeEffectResponse(tag,id,code,payload);frames.push(frame);const decoded=decodeEffectResponse(frame);assert.equal(decoded.payload,payload,'effect encoder changed the admitted message');events.push(decoded)},
 });adapter.execute(9,1,'ws://localhost/','');ws.onopen();return{adapter,ws,frames,events};
}
test('admission fits actual effect encoder at64000text/48000binary; next byte closes',()=>{
 for(const [data,tag] of [['x'.repeat(64000),8],[new Uint8Array(48000).buffer,15]]){
  const f=fixture();f.ws.onmessage({data});assert.equal(f.events.at(-1).respTag,tag);assert.equal(enc.encode(f.events.at(-1).payload).length,64000);assert.ok(f.frames.at(-1).length<65536);f.adapter.dispose();
 }
 for(const data of ['x'.repeat(64001),new Uint8Array(48001).buffer]){
  const f=fixture();f.ws.onmessage({data});assert.equal(f.events.at(-1).respTag,10);assert.equal(f.events.at(-1).statusOrFound,1009);assert.equal(f.events.filter(e=>e.respTag===8||e.respTag===15).length,0);f.adapter.dispose();
 }
});
test('BOM is message data through actual effectcodec, including truncation boundary',()=>{
 for(const text of ['\uFEFF','\uFEFFmessage','\uFEFF'+'x'.repeat(63997)]){
  const f=fixture();f.ws.onmessage({data:text});assert.equal(f.events.at(-1).payload,text);f.adapter.dispose();
 }
 assert.equal(truncateEffectText('\uFEFF'+'x'.repeat(63996)+'🚀'),'\uFEFF'+'x'.repeat(63996));
});
