/**
 * Experimental joint-instantiation gate, not a production split loader.
 * Reads an existing CLI SSG dist (no compiler, build or network provisioning).
 * Compares exact emitted messages + canonical trees for five route steps and
 * requires a real placeholder failure with the secondary module omitted.
 * This eagerly instantiates both modules; it makes no progressive-loading,
 * browser, validator, resource-safety or whole-application equivalence claim.
 * Run under the project resource watchdog with LAKEPORT_REQUIRE_SPLIT_WASM=1
 * and LAKEPORT_SPLIT_WASM_DIST pointing to a source-bound current dist.
 */
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {resolve,dirname} from 'node:path';
import {pathToFileURL} from 'node:url';
import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';
const dist=process.env.LAKEPORT_SPLIT_WASM_DIST;
const root=resolve(dirname(fileURLToPath(import.meta.url)),'../../..');
if(process.env.LAKEPORT_REQUIRE_SPLIT_WASM==='1')assert(dist,'LAKEPORT_SPLIT_WASM_DIST is required');
await test('[actual Lean Wasm experiment] eager joint modules match reference; missing secondary refuses initialization', {skip:!dist}, async()=>{
const {default:factory}=await import(pathToFileURL(dist+'/wasm/app_lp2.js'));
const {attachRuntime}=await import(pathToFileURL(root+'/packages/lakeport-cli/web-runtime/runtime-abi.mjs'));
const {LakeportSession}=await import(pathToFileURL(root+'/packages/lakeport-cli/web-runtime/boot.mjs'));
const config=JSON.parse(readFileSync(dist+'/index.html','utf8').match(/id="lakeport-config"[^>]*>(.*?)<\/script>/s)[1]);
config.hmr=false;
const primary=await WebAssembly.compile(readFileSync(dist+'/wasm/core.wasm'));
const secondary=await WebAssembly.compile(readFileSync(dist+'/wasm/chunk-deferred.wasm'));
const pi=WebAssembly.Module.imports(primary);
const result={scope:'experimental eager joint instantiation and exact canonical-state differential; NOT production loader, browser or progressive loading admission',runs:[]};
const transcripts=[];
for(const mode of ['reference','joint','missing-secondary']){
 let placeholderCalls=0,rejectLoad;
 const failed=new Promise((_,reject)=>rejectLoad=reject);
 const opts={print:()=>{},printErr:()=>{}};
 if(mode==='reference')opts.wasmBinary=readFileSync(dist+'/wasm/app_lp2.wasm');
 else opts.instantiateWasm=(imports,receive)=>{
   imports.lakeport_placeholders=Object.fromEntries(pi.filter(i=>i.module==='lakeport_placeholders').map(i=>[i.name,()=>{placeholderCalls++;throw new Error('unpatched split placeholder '+i.name)}]));
   (async()=>{
     const instance=await WebAssembly.instantiate(primary,imports);
     if(mode==='joint')await WebAssembly.instantiate(secondary,{lakeport_primary:instance.exports});
     receive(instance,primary);
   })().catch(rejectLoad);
   return {};
 };
 const mod=await Promise.race([factory(opts),failed]);
 const client=attachRuntime(mod);
 const session=new LakeportSession({client,config,keepFrames:true});
 const rows=[];
 const transcript=[];
 try{
   for(const route of [null,'/motion','/router','/','/motion']){
     const r=route===null?session.start():session.navigate(route);
     const nodes=r.class==='installed'?session.mirror.roots().flatMap(n=>session.mirror.preorder(n.id)):[];
     transcript.push(structuredClone({message:r.message,nodes}));
     const snapshot=JSON.stringify({message:r.message,nodes},(_,v)=>typeof v==='bigint'?v.toString()+'n':v);
     rows.push({route:route??'initialize',class:r.class,sha256:createHash('sha256').update(snapshot).digest('hex'),nodes:nodes.length});
     if(session.terminal)break;
   }
 }finally{session.dispose('joint-differential');}
 result.runs.push({mode,placeholderCalls,rows});
 transcripts.push(transcript);
}
assert.deepEqual(transcripts[0],transcripts[1],'joint modules preserve typed decoded messages and canonical nodes');
assert.deepEqual(result.runs[0].rows,result.runs[1].rows,'joint modules preserve exact message/canonical-node transcript');
assert(result.runs[1].rows.every(r=>r.class==='installed'&&r.nodes>0));
assert.equal(result.runs[1].placeholderCalls,0);
assert(result.runs[2].placeholderCalls>0,'missing secondary must exercise a real placeholder');
assert.equal(result.runs[2].rows[0].class,'initFailed');
result.status='EXPERIMENTAL_JOINT_DIFFERENTIAL_PASS';
console.log(JSON.stringify(result));
});
