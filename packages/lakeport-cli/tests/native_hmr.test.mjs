// Actual Linux native executable + dynamically loaded compiled Lean generation.
import assert from 'node:assert/strict';
import {readFileSync,writeFileSync,mkdirSync,cpSync} from 'node:fs';
import {resolve,join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
const app=resolve(process.argv[2]??'');
if(!process.argv[2])throw new Error('usage: node native_hmr.test.mjs <disposable-starter>');
const cli=fileURLToPath(new URL('../bin/lakeport',import.meta.url));
const stop=join(app,'stop-dev');writeFileSync(stop,'stop');
const src=join(app,'src/Counter.lean'),laws=join(app,'src/CounterLaws.lean'),codec=join(app,'src/Hmr.lean');
const original=readFileSync(src,'utf8'),proof=readFileSync(laws,'utf8'),codecSource=readFileSync(codec,'utf8');
function build(ok=true){const r=spawnSync(cli,['dev',app,'--platform','linux','--host','127.0.0.1','--port','0','--no-mcp','--stop-flag-file',stop],{encoding:'utf8'});process.stdout.write(r.stdout);process.stderr.write(r.stderr);assert.equal(r.status===0,ok);if(!ok)return null;const artifact=r.stdout.split('\n').flatMap(line=>{try{return [JSON.parse(line)];}catch{return [];}}).find(v=>v.schema==='lakeport.dev-artifacts/1');assert.ok(artifact,'native artifact receipt');return artifact;}
function save(name,dist){const dest=join(app,name);mkdirSync(dest,{recursive:true});cpSync(dist,dest,{recursive:true});return dest;}
function hash(p){return createHash('sha256').update(readFileSync(p)).digest('hex');}
try{
 const first=build();const v1=save('native-v1',first.distDir);const liveModule=join(first.distDir,'starter.lpdev.so');const oldHash=hash(liveModule);
 writeFileSync(src,original.replace('count + 1','count'));build(false);
 assert.equal(hash(liveModule),oldHash,'failed proof preserves last good module');
 writeFileSync(src,original.replace('count + 1','count + 2'));
 writeFileSync(laws,proof.replace('Nat.lt_succ_self count','Nat.lt_trans (Nat.lt_succ_self count) (Nat.lt_succ_self (count+1))').replace('increment 0 = 1','increment 0 = 2'));
 const second=build();const v2=save('native-v2',second.distDir);
 writeFileSync(codec,codecSource.replace('n+1) 0','n+1) 1'));const third=build();const bad=save('native-incompatible',third.distDir);
 const run=spawnSync(join(v1,'starter'),['--smoke','--click-text','Increment','--expect-text','1',
  '--dev-module',join(bad,'starter.lpdev.so'),'--expect-text','1',
  '--click-text','Increment','--expect-text','2','--dev-module',join(v2,'starter.lpdev.so'),
  '--expect-text','2','--expect-stale-epoch','--click-text','Increment','--expect-text','4'],{encoding:'utf8'});
 process.stdout.write(run.stdout);process.stderr.write(run.stderr);
 assert.equal(run.status,0);assert.match(run.stderr,/admitted reload=2/);assert.match(run.stderr,/refused:/);
 const nm=spawnSync('nm',['-D','--defined-only',join(v2,'starter.lpdev.so')],{encoding:'utf8'});
 assert.equal(nm.status,0);assert.match(nm.stdout,/lp_dev_module_api/);
 assert.ok(!/\b(?:lean_|lakeport_|initialize_|lp_open)/m.test(nm.stdout),'application/runtime state symbols are localized');
 console.log('PASS one native process: +1 -> +2 changed Lean behavior; retained state; incompatible migration refusal; old epoch refusal; proof failure retains module');
}finally{writeFileSync(src,original);writeFileSync(laws,proof);writeFileSync(codec,codecSource);}
