// End-to-end `lakeport dev --platform linux`: one resident native process.
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {readFileSync,writeFileSync,renameSync,mkdirSync,copyFileSync,existsSync,unlinkSync} from 'node:fs';
import {resolve,join,dirname} from 'node:path';
import {fileURLToPath} from 'node:url';
const app=resolve(process.argv[2]??'');
if(!process.argv[2])throw new Error('usage: node native_dev_session.test.mjs <disposable-starter>');
const cli=fileURLToPath(new URL('../bin/lakeport',import.meta.url));
const stop=join(app,'native-dev-stop');if(existsSync(stop))unlinkSync(stop);
const files=['src/Counter.lean','src/CounterLaws.lean','src/Hmr.lean','src/app.css'].map(p=>join(app,p));
const original=files.map(p=>readFileSync(p,'utf8'));
const p=spawn(cli,['dev',app,'--platform','linux','--host','127.0.0.1','--port','0','--no-mcp','--stop-flag-file',stop],{
 env:{...process.env,LAKEPORT_DEV_HEADLESS:'1'},detached:true,stdio:['pipe','pipe','pipe']});
let stdout='',stderr='',buffer='',requestId=0,nativePid=null,artifact=null;
const events=[],waiters=new Set();
function receive(event){events.push(event);for(const w of [...waiters])if(w.pred(event)){clearTimeout(w.timer);waiters.delete(w);w.resolve(event);}}
p.stdout.on('data',chunk=>{const s=chunk.toString();stdout+=s;process.stdout.write(s);buffer+=s;let i;
 while((i=buffer.indexOf('\n'))>=0){const line=buffer.slice(0,i);buffer=buffer.slice(i+1);try{receive(JSON.parse(line));}catch{}}
});
p.stderr.on('data',chunk=>{stderr+=chunk;process.stderr.write(chunk);});
p.on('exit',(code,signal)=>{if(code!==0)for(const w of [...waiters]){clearTimeout(w.timer);waiters.delete(w);w.reject(new Error('CLI exited '+code+' '+signal+'\n'+stderr));}});
function waitEvent(pred,from=0,ms=240000){const old=events.slice(from).find(pred);if(old)return Promise.resolve(old);if(p.exitCode!==null||p.signalCode!==null)return Promise.reject(new Error('CLI exited before native event: '+p.exitCode+' '+stderr));
 return new Promise((resolve,reject)=>{const w={pred,resolve,reject};w.timer=setTimeout(()=>{waiters.delete(w);reject(new Error('native event timeout\n'+stderr.slice(-3000)));},ms);waiters.add(w);});}
function command(type,extra={}){const id=++requestId;const result=waitEvent(e=>e.lakeportNativeDev===1&&e.id===id&&e.event==='command');p.stdin.write(JSON.stringify({id,type,...extra})+'\n');return result;}
async function until(pred,ms=120000){const start=Date.now();while(!pred()){if(Date.now()-start>ms)throw new Error('condition timed out\n'+stderr.slice(-3000));await new Promise(r=>setTimeout(r,50));}}
function state(e,count){assert.equal(e.pid,nativePid,'no host relaunch');assert.equal(e.ok,true,e.reason);assert.ok(e.texts.includes(String(count)),JSON.stringify(e));}
function manifest(){return JSON.parse(readFileSync(artifact.manifest,'utf8'));}
try{
 artifact=await waitEvent(e=>e.schema==='lakeport.dev-artifacts/1');
 const ready=await waitEvent(e=>e.lakeportNativeDev===1&&e.event==='ready');nativePid=ready.pid;state(ready,0);
 state(await command('click',{label:'Increment'}),1);state(await command('click',{label:'Increment'}),2);
 const white=await command('pixel',{x:2,y:2});assert.deepEqual(white.pixelPremultipliedRgba,[255,255,255,255]);
 let from=events.length;
 writeFileSync(files[3],original[3].replace('#ffffff','#123456'));
 const css=await waitEvent(e=>e.lakeportNativeDev===1&&e.event==='css',from);state(css,2);assert.equal(css.reload,ready.reload);
 assert.deepEqual((await command('pixel',{x:2,y:2})).pixelPremultipliedRgba,[18,52,86,255]);
 const beforeProof=manifest(),failureStart=stderr.length;
 writeFileSync(files[0],original[0].replace('count + 1','count'));
 state(await command('click',{label:'Increment'}),3);
 await until(()=>stderr.slice(failureStart).includes('[hmr] rebuild failed'));
 assert.deepEqual(manifest(),beforeProof,'failed proof cannot publish a candidate');
 state(await command('snapshot'),3);
 from=events.length;
 writeFileSync(files[0],original[0].replace('count + 1','count + 2'));
 writeFileSync(files[1],original[1].replace('Nat.lt_succ_self count','Nat.lt_trans (Nat.lt_succ_self count) (Nat.lt_succ_self (count+1))').replace('increment 0 = 1','increment 0 = 2'));
 const changed=await waitEvent(e=>e.lakeportNativeDev===1&&e.event==='admitted',from);state(changed,3);assert.equal(changed.reload,ready.reload+1);
 state(await command('stale'),3);state(await command('click',{label:'Increment'}),5);
 from=events.length;writeFileSync(files[2],original[2].replace('n+1) 0','n+1) 1'));
 const refused=await waitEvent(e=>e.lakeportNativeDev===1&&e.event==='refused',from);assert.equal(refused.pid,nativePid);assert.equal(refused.reload,changed.reload);assert.ok(refused.texts.includes('5'));
 assert.equal(refused.moduleSha256,changed.moduleSha256);
 from=events.length;writeFileSync(files[3],original[3].replace('#ffffff','#abcdef'));
 const cssRefused=await waitEvent(e=>e.lakeportNativeDev===1&&e.event==='refused',from);
 assert.equal(cssRefused.styleSha256,changed.styleSha256,'CSS for rejected code cannot enter old app');
 assert.deepEqual((await command('pixel',{x:2,y:2})).pixelPremultipliedRgba,[18,52,86,255]);
 from=events.length;writeFileSync(files[2],original[2]);
 const recovered=await waitEvent(e=>e.lakeportNativeDev===1&&e.event==='admitted',from);state(recovered,5);assert.equal(recovered.reload,changed.reload+1);
 assert.deepEqual((await command('pixel',{x:2,y:2})).pixelPremultipliedRgba,[171,205,239,255]);
 state(await command('click',{label:'Increment'}),7);
 // A new owned fixture under this session root has a deliberately wrong hash.
 // Never mutate a mapped library or an accepted immutable artifact.
 const good=manifest(),badDir=join(dirname(artifact.manifest),'hash-refusal-fixture');mkdirSync(badDir,{recursive:true});
 const badModule=join(badDir,'generation.so'),badStyles=join(badDir,'bundle.lpcss');
 copyFileSync(good.module,badModule);copyFileSync(good.styles,badStyles);
 const bad={...good,sequence:good.sequence+1,module:badModule,styles:badStyles,moduleSha256:'0'.repeat(64)};
 from=events.length;writeFileSync(artifact.manifest+'.test-next',JSON.stringify(bad));renameSync(artifact.manifest+'.test-next',artifact.manifest);
 const hashRefused=await waitEvent(e=>e.lakeportNativeDev===1&&e.event==='refused',from);assert.match(hashRefused.reason,/hash mismatch/);assert.equal(hashRefused.moduleSha256,recovered.moduleSha256);assert.ok(hashRefused.texts.includes('7'));
 state(await command('snapshot'),7);
 from=events.length;writeFileSync(artifact.manifest+'.test-next','{"schema":"lakeport.dev-native-generation/1","platform":"linux","sequence":8,"sequence":9}');renameSync(artifact.manifest+'.test-next',artifact.manifest);
 const malformed=await waitEvent(e=>e.lakeportNativeDev===1&&e.event==='refused',from);assert.match(malformed.reason,/manifest/);assert.ok(malformed.texts.includes('7'));
 state(await command('quit'),7);await until(()=>p.exitCode!==null,15000);assert.equal(p.exitCode,0);
 console.log('PASS persistent lakeport dev linux: same PID, actual Lean +1→+2, retained state, proof failure/recovery, CSS pixels, incompatible/base/hash refusal, stale epoch; no relaunch');
}finally{
 for(const w of waiters){clearTimeout(w.timer);w.reject(new Error('test ended'));}waiters.clear();
 writeFileSync(stop,'stop');
 if(p.exitCode===null){await Promise.race([new Promise(r=>p.once('exit',r)),new Promise(r=>setTimeout(r,10000))]);
  if(p.exitCode===null){try{process.kill(-p.pid,'SIGTERM');}catch{}}}
 files.forEach((f,i)=>writeFileSync(f,original[i]));
}
