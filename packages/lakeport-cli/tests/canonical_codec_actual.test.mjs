import fs from 'node:fs';
import assert from 'node:assert/strict';
import {pathToFileURL} from 'node:url';
import {attachRuntime} from '../web-runtime/runtime-abi.mjs';
import {Code,Term,encodeRawFrame,encodeDataPayload} from './reference/wire2-original.mjs';
const base=process.env.LAKEPORT_CODEC_RUNTIME_FIXTURE ?? '/home/ubuntu/.cache/lakeport/tasks/pre-release-unfreeze/web-codec-runtime/';
const appJs=process.env.LAKEPORT_CODEC_APP_JS,appWasm=process.env.LAKEPORT_CODEC_APP_WASM;
assert.equal(Boolean(appJs),Boolean(appWasm),'select both current application JS and Wasm');
const {default:factory}=await import(appJs?pathToFileURL(appJs).href:base+'root-runtime.mjs');
const m=await factory({wasmBinary:fs.readFileSync(appWasm??base+'current-fixture/dist/web/wasm/app_lp2.wasm')});
const a=attachRuntime(m),b=attachRuntime(m),c=a.codec;
const data={moduleEpoch:2n**100n,code:Code.prod(Code.nat,Code.string),term:Term.pair(Term.nat(2n**120n),Term.string('a\0é'))};
assert.deepEqual(c.encodeDataPayload(data),encodeDataPayload(data,{maxBytes:1048576,maxDepth:32,maxNatBytes:16}));
assert.deepEqual(c.decodeDataPayload(c.encodeDataPayload(data)),{...data});
const h={outputCode:Code.nat};for(const k of ['graphEpoch','moduleEpoch','namespaceId','owner','index','generation'])h[k]=2n**100n;
const frame={schemaVersion:3,records:[{tag:0xffffffff,numbers:[0,0xffffffff,42],texts:['x\0é','\ufeff'],payload:Term.pair(Term.handle(h),Term.ctor(2n**150n,2,Term.bytes(Uint8Array.of(0,255))))}]};
const raw=c.encodeRawFrame(frame);assert.deepEqual(raw,encodeRawFrame(frame));assert.deepEqual(c.decodeRawFrame(raw),frame);
assert.deepEqual(b.codec.decodeRawFrame(raw),frame);
for(const n of [NaN,Infinity,-1,1.1,2**32])assert.throws(()=>c.encodeRawFrame({...frame,records:[{tag:1,numbers:[n],texts:[]}]}));
for(const n of [NaN,Infinity,1.1,Number.MAX_SAFE_INTEGER+1])assert.throws(()=>c.encodeDataPayload({code:Code.nat,term:Term.nat(n)}));
assert.throws(()=>c.encodeRawFrame({...frame,records:[{tag:1,numbers:[],texts:['\ud800']}]}));
const cyc=Term.some(null);cyc.a=cyc;assert.throws(()=>c.encodeRawFrame({schemaVersion:3,records:[{tag:1,numbers:[],texts:[],payload:cyc}]}));
let deep=Term.unit;for(let i=0;i<511;i++)deep=Term.some(deep);
const df={schemaVersion:3,records:[{tag:1,numbers:[],texts:[],payload:deep}]};assert.deepEqual(c.decodeRawFrame(c.encodeRawFrame(df)),df);
assert.throws(()=>c.encodeRawFrame({...df,records:[{...df.records[0],payload:Term.some(deep)}]}));
assert.throws(()=>c.encodeDataPayload(data,{maxDepth:1}));assert.throws(()=>c.decodeDataPayload(c.encodeDataPayload(data),{maxNatBytes:1}));
assert.throws(()=>c.decodeRawFrame(Uint8Array.of(0)));assert.throws(()=>c.decodeDataPayload(Uint8Array.of(0)));
assert.throws(()=>c.encodeRawFrame({...df,records:[{...df.records[0],payload:Term.handle({...h,owner:2n**128n})}]}));
// Primitive capability adversaries on a separate real C instance.
const f=b.fn;assert(f.lp_codec_reset());const id=f.lp_codec_code(2,0,0,0,0);assert(id);assert.equal(f.lp_codec_term(8,id,id,0,0,0,0),0);assert.equal(f.lp_codec_code(8,0xffffffff,0,0,0),0);
assert(f.lp_codec_frame(3));assert(f.lp_codec_record(1,0));assert(f.lp_codec_number(0xffffffff));const nonce=f.lp_codec_raw();assert(nonce);const p=f.lp_codec_ptr(nonce),n=f.lp_codec_len(nonce),saved=m.HEAPU8.slice(p,p+n);
assert.equal(f.lp_codec_data(0xffffffff,0xffffffff,0,0),0);assert.deepEqual(m.HEAPU8.slice(f.lp_codec_ptr(nonce),f.lp_codec_ptr(nonce)+n),saved);
assert.equal(f.lp_codec_decode(0,0xffffffff),0);assert(f.lp_codec_reset());assert.equal(f.lp_codec_ptr(nonce),0);assert.equal(f.lp_codec_get(id,1,0),0);
// Capacity growth preserves other capacities and decoded binary remains owned.
const big={schemaVersion:3,records:[{tag:1,numbers:[],texts:['z'.repeat(70000)],payload:null}]};const caps={...a.info.caps};assert.deepEqual(c.decodeRawFrame(c.encodeRawFrame(big)),big);assert.equal(a.info.caps.public,caps.public);assert.equal(a.info.caps.held,caps.held);
// A valid small value must not make an unsupported requested limit succeed by
// silently clamping configuration to a different codec domain.
for (const [name, over] of [['maxBytes',1048577],['maxDepth',33],['maxNatBytes',17]]) {
  assert.throws(()=>c.encodeDataPayload(data,{[name]:over}),new RegExp(`unsupported ${name}`));
  assert.throws(()=>c.decodeDataPayload(c.encodeDataPayload(data),{[name]:over}),new RegExp(`unsupported ${name}`));
}
assert.deepEqual(c.decodeDataPayload(c.encodeDataPayload(data)),data);

assert.equal(a.callToken(),0);assert.equal(a.release(),0);assert.equal(b.release(),0);
console.log('PASS actual application Wasm: four methods, depth512, binary, BigInt, stricter limits, two instances, growth, C primitive adversaries');

