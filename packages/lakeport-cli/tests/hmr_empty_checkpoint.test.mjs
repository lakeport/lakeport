// Real checked Lean Unit roots with empty canonical encodings; no replay/reset.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {join,resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {loadPage,createEvent} from '../web-runtime/ssg-prerender.mjs';
import {mount} from '../web-runtime/boot.mjs';

if(process.argv.length!==5)throw Error('usage: node hmr_empty_checkpoint.test.mjs <web-v1> <web-v2> <web-incompatible>');
const [v1,v2,bad]=process.argv.slice(2).map(p=>resolve(p));
async function factory(path){return (await import(pathToFileURL(join(path,'wasm/app_lp2.js')).href)).default;}
const doc=loadPage(readFileSync(join(v1,'index.html'),'utf8'));
const session=await mount({document:doc,wasmFactory:await factory(v1),hmr:false});
assert.ok(session,doc.getElementById('lakeport-status')?.textContent);
try{
 const root=doc.getElementById('lakeport-root');
 assert.match(root.textContent,/Empty checkpoint v1/);
 const retired=root.querySelectorAll('button')[0];
 const checkpoint=session.client.checkpoint();assert.equal(checkpoint.length,0);
 const firstEpoch=session.hostEpoch.reload;
 assert.equal((await session.hotSwapWasm(await factory(v2))).state,'retained');
 assert.equal(session.hostEpoch.reload,firstEpoch+1);
 assert.match(root.textContent,/Empty checkpoint v2/);
 assert.equal(session.client.checkpoint().length,0);
 const token=session.client.callToken();
 retired.dispatchEvent(createEvent('click'));assert.equal(session.client.callToken(),token);
 root.querySelectorAll('button')[0].dispatchEvent(createEvent('click'));
 assert.ok(session.client.callToken()>token,'new-generation event runs real Lean');
 const live=session.client,epoch=session.hostEpoch.reload;
 const refused=await session.hotSwapWasm(await factory(bad));
 assert.equal(refused.ok,false);assert.equal(session.client,live);assert.equal(session.hostEpoch.reload,epoch);
 assert.match(root.textContent,/Empty checkpoint v2/);
 const before=live.callToken();root.querySelectorAll('button')[0].dispatchEvent(createEvent('click'));
 assert.ok(live.callToken()>before,'last good empty-encoding app remains interactive');
 assert.equal(live.checkpoint().length,0);
 console.log('PASS actual Lean Unit/Wasm: zero-byte checkpoint, changed compiled view, empty restore, incompatible refusal, old callback rejection, last-good interactivity');
}finally{session.dispose('test');}
