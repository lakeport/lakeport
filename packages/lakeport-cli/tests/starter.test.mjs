import assert from 'node:assert/strict';
import {mkdtempSync,readFileSync,writeFileSync,mkdirSync,existsSync,realpathSync,readdirSync,lstatSync,openSync,readSync,fsyncSync,closeSync,unlinkSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {homedir} from 'node:os';
import {join,resolve,dirname,basename,relative} from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {spawnSync} from 'node:child_process';
import {loadPage,createEvent} from '../web-runtime/ssg-prerender.mjs';
import {mount} from '../web-runtime/boot.mjs';
const cli=process.env.LAKEPORT_CLI||fileURLToPath(new URL('../bin/lakeport',import.meta.url));
function diskTempRoot(raw) {
  const requested=resolve(raw);let existing=requested;const tail=[];
  while(!existsSync(existing)) {
    const parent=dirname(existing);assert.notEqual(parent,existing,'temporary parent must exist');
    tail.unshift(basename(existing));existing=parent;
  }
  const canonical=resolve(realpathSync(existing),...tail);
  assert(canonical!=='/dev/shm'&&!canonical.startsWith('/dev/shm/'),'starter fixtures require disk-backed storage');
  mkdirSync(canonical,{recursive:true});return canonical;
}
const tempRoot=diskTempRoot(process.env.TMPDIR??join(homedir(),'.cache/lakeport/tasks/starter'));
const root=mkdtempSync(join(tempRoot,'starter-'));
const app=join(root,'my-app');
function run(args,ok=true){const r=spawnSync(cli,args,{encoding:'utf8'});process.stdout.write(r.stdout);process.stderr.write(r.stderr);assert.equal(r.status===0,ok);}
run(['init',app]);
const original=readFileSync(join(app,'src/Model.lean'),'utf8');
run(['init',app],false);
assert.equal(readFileSync(join(app,'src/Model.lean'),'utf8'),original);
run(['check',app]);
assert(original.includes('s.count + 1'),'default model must contain its proved increment');
writeFileSync(join(app,'src/Model.lean'),original.replace('s.count + 1','s.count'));
run(['check',app],false);
writeFileSync(join(app,'src/Model.lean'),original);
run(['build','web',app]);
const dist=join(app,'dist/web');
const doc=loadPage(readFileSync(join(dist,'index.html'),'utf8'));
const factory=(await import(pathToFileURL(join(dist,'wasm/app_lp2.js')).href)).default;
const session=await mount({document:doc,wasmFactory:factory,hmr:false});
assert.ok(session,doc.getElementById('lakeport-status')?.textContent);
try {
const main=doc.getElementById('lakeport-root');
const readCount=()=>main.querySelectorAll('p').find(p=>(p.getAttribute('class')??'').split(/\s+/).includes('text-4xl'))?.textContent.trim();
assert.equal(readCount(),'0');
const increment=main.querySelectorAll('button').find(b=>b.textContent.trim()==='+ Increment');
assert(increment,'default counter increment control must be present');
increment.dispatchEvent(createEvent('click'));
const deadline=Date.now()+3000;
while(readCount()!=='1'&&!session.terminal&&Date.now()<deadline)await new Promise(r=>setTimeout(r,5));
assert.equal(session.terminal,null);
assert.equal(readCount(),'1');

} finally {session.dispose('test');}
// Successful private fixture outputs are no longer compiler inputs. Keep source,
// generated C, Wasm, receipts and logs; retire copied intermediates with hashes.
const retired=[],buffer=Buffer.alloc(1024*1024);
function collect(dir) {
  if(!existsSync(dir))return;
  for(const entry of readdirSync(dir,{withFileTypes:true})) {
    const file=join(dir,entry.name);
    if(entry.isSymbolicLink())continue;
    if(entry.isDirectory()){collect(file);continue;}
    if(!entry.isFile()||!['.o','.bc','.olean','.olean.private','.olean.server','.ilean','.ir','.ir.private','.ir.server'].some(s=>entry.name.endsWith(s)))continue;
    const stat=lstatSync(file),hash=createHash('sha256'),fd=openSync(file,'r');
    try {let n;while((n=readSync(fd,buffer,0,buffer.length,null))>0)hash.update(buffer.subarray(0,n));}
    finally{closeSync(fd);}
    retired.push({path:relative(root,file),bytes:stat.size,sha256:hash.digest('hex')});
  }
}
collect(join(app,'.lakeport'));
const journal=join(root,'compiler-output-retirement.json'),fd=openSync(journal,'wx');
try{writeFileSync(fd,JSON.stringify({reason:'completed private starter compiler intermediates; rebuild for replay',files:retired},null,2)+'\n');fsyncSync(fd);}
finally{closeSync(fd);}
for(const file of retired)unlinkSync(join(root,file.path));
writeFileSync(join(root,'compiler-output-retirement.complete.json'),JSON.stringify({files:retired.length,logicalBytes:retired.reduce((n,f)=>n+f.bytes,0)})+'\n');
console.log('PASS starter actual Wasm increment 0 -> 1; broken reducer rejected');
console.log('Starter evidence: '+root);
