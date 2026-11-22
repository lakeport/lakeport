import assert from 'node:assert/strict';
import {mkdtempSync,readFileSync,writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {spawnSync} from 'node:child_process';
import {loadPage,createEvent} from '../web-runtime/ssg-prerender.mjs';
import {mount} from '../web-runtime/boot.mjs';
const cli=fileURLToPath(new URL('../bin/lakeport',import.meta.url));
const root=mkdtempSync(join(process.env.TMPDIR??tmpdir(),'starter-'));
const app=join(root,'my-app');
function run(args,ok=true){const r=spawnSync(cli,args,{encoding:'utf8'});process.stdout.write(r.stdout);process.stderr.write(r.stderr);assert.equal(r.status===0,ok);}
run(['init',app]);
const original=readFileSync(join(app,'src/Counter.lean'),'utf8');
run(['init',app],false);
assert.equal(readFileSync(join(app,'src/Counter.lean'),'utf8'),original);
run(['check',app]);
writeFileSync(join(app,'src/Counter.lean'),original.replace('count + 1','count'));
run(['check',app],false);
writeFileSync(join(app,'src/Counter.lean'),original);
run(['build','web',app]);
const dist=join(app,'dist/web');
const doc=loadPage(readFileSync(join(dist,'index.html'),'utf8'));
const factory=(await import(pathToFileURL(join(dist,'wasm/app_lp2.js')).href)).default;
const session=await mount({document:doc,wasmFactory:factory,hmr:false});
assert.ok(session,doc.getElementById('lakeport-status')?.textContent);
try {
const main=doc.getElementById('lakeport-root');
assert.match(main.textContent,/0/);
main.querySelectorAll('button')[0].dispatchEvent(createEvent('click'));
await new Promise(r=>setTimeout(r,50));
assert.match(main.textContent,/1/);
console.log('PASS starter actual Wasm increment 0 -> 1; broken reducer rejected');
} finally {session.dispose('test');}
console.log('Starter evidence: '+root);
