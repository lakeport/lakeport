// Real compiled Lean instances: use an existing checked starter and rebuild mutations.
import assert from 'node:assert/strict';
import {readFileSync,writeFileSync,cpSync,mkdirSync} from 'node:fs';
import {join} from 'node:path';
import {pathToFileURL,fileURLToPath} from 'node:url';
import {spawnSync} from 'node:child_process';
import {loadPage,createEvent} from '../web-runtime/ssg-prerender.mjs';
import {mount} from '../web-runtime/boot.mjs';
const app=process.argv[2];
if(!app)throw new Error('usage: node hmr_checkpoint.test.mjs <checked-starter>');
const cli=fileURLToPath(new URL('../bin/lakeport',import.meta.url));
const src=join(app,'src/Counter.lean'),laws=join(app,'src/CounterLaws.lean');
const original=readFileSync(src,'utf8'),proof=readFileSync(laws,'utf8');
function build(ok=true){const r=spawnSync(cli,['build','web',app],{encoding:'utf8'});process.stdout.write(r.stdout);process.stderr.write(r.stderr);assert.equal(r.status===0,ok);}
function save(name){const d=join(app,name);mkdirSync(d,{recursive:true});cpSync(join(app,'dist/web'),d,{recursive:true});return d;}
async function factory(d){return (await import(pathToFileURL(join(d,'wasm/app_lp2.js')).href)).default;}
let session;
try{
 build();const v1=save('v1');
 const doc=loadPage(readFileSync(join(v1,'index.html'),'utf8'));
 session=await mount({document:doc,wasmFactory:await factory(v1),hmr:false});assert.ok(session);
 const root=doc.getElementById('lakeport-root');
 function click(){root.querySelectorAll('button')[0].dispatchEvent(createEvent('click'));}
 click();click();assert.match(root.textContent,/2/);
 const oldButton=root.querySelectorAll('button')[0];
 const oldEpoch=session.hostEpoch;
 // A failing universal theorem leaves the actual old instance interactive.
 writeFileSync(src,original.replace('count + 1','count'));build(false);
 click();assert.match(root.textContent,/3/);
 writeFileSync(src,original.replace('count + 1','count + 2'));
 writeFileSync(laws,proof.replace('Nat.lt_succ_self count','Nat.lt_trans (Nat.lt_succ_self count) (Nat.lt_succ_self (count+1))').replace('increment 0 = 1','increment 0 = 2'));
 build();const v2=save('v2');
 assert.equal((await session.hotSwapWasm(await factory(v2))).state,'retained');
 assert.match(root.textContent,/3/,'checkpoint retains 3');
 assert.equal(session.hostEpoch.reload,oldEpoch.reload+1,'new code has a distinct admission epoch');
 const stale=session.wire.encodeRequest2({...session.request({type:'drain'}),epoch:oldEpoch});
 assert.equal(session.client.dispatch(stale,session.caps).status,1,'old-epoch frame refused by compiled Lean');
 oldButton.dispatchEvent(createEvent('click'));assert.match(root.textContent,/3/,'old-generation DOM event refused');
 click();assert.match(root.textContent,/5/,'new compiled behavior adds 2');
 // A decoder for a different schema must refuse; no reset or command replay.
 const codec=join(app,'src/Hmr.lean'),codecSource=readFileSync(codec,'utf8');
 try{writeFileSync(codec,codecSource.replace('n+1) 0','n+1) 1'));build();const bad=save('incompatible');
 const r=await session.hotSwapWasm(await factory(bad));assert.equal(r.ok,false);assert.match(root.textContent,/5/);click();assert.match(root.textContent,/7/);
 }finally{writeFileSync(codec,codecSource);}
 console.log('PASS actual Lean Wasm: changed behavior, retained state, stale DOM, proof failure/recovery, incompatible decoder refusal');
}finally{session?.dispose('test');writeFileSync(src,original);writeFileSync(laws,proof);}
