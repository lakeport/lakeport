// Real compiled Lean input app: edit is denied, Counter changes +1 to +2.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {resolve,join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {loadPage,createEvent} from '../web-runtime/ssg-prerender.mjs';
import {mount} from '../web-runtime/boot.mjs';
if(process.argv.length!==4)throw Error('usage: node hmr_input_state.test.mjs <input-web-v1> <input-web-v2>');
const [v1,v2]=process.argv.slice(2).map(p=>resolve(p));
async function factory(path){return (await import(pathToFileURL(join(path,'wasm/app_lp2.js')).href)).default;}
const next=await factory(v2),doc=loadPage(readFileSync(join(v1,'index.html'),'utf8'));
const session=await mount({document:doc,wasmFactory:await factory(v1),hmr:false});assert.ok(session);
try{
 const root=doc.getElementById('lakeport-root');
 const click=()=>root.querySelectorAll('button')[0].dispatchEvent(createEvent('click'));
 click();let input=root.querySelectorAll('input')[0];assert.equal(input.value,'1');
 input.value='rejected😀';input.dispatchEvent(createEvent('input'));
 assert.equal(session.terminal,null);assert.equal(input.value,'1','actual Lean denial restores its committed value');
 const client=session.client,epoch=session.hostEpoch.reload;
 input.value='unreported';const token=client.callToken();
 const unreported=await session.hotSwapWasm(next);assert.equal(unreported.ok,false);assert.match(unreported.error.message,/input state/);
 assert.equal(session.client,client);assert.equal(client.callToken(),token);assert.equal(root.querySelectorAll('input')[0],input);assert.equal(input.value,'unreported');
 input.dispatchEvent(createEvent('input'));assert.equal(input.value,'1');
 input.dispatchEvent(createEvent('compositionstart'));input.value='draft😀';input.dispatchEvent(createEvent('input',{isComposing:true}));
 const composingToken=client.callToken();
 assert.equal((await session.hotSwapWasm(next)).ok,false);assert.equal(session.client,client);assert.equal(client.callToken(),composingToken);
 assert.equal(root.querySelectorAll('input')[0],input);assert.equal(input.value,'draft😀');
 input.dispatchEvent(createEvent('compositionend'));assert.equal(input.value,'1');assert.equal(session.terminal,null);
 // A synchronous DOM primitive hook changes only physical input state at the
 // publication cut. Root tokens remain unchanged: admission must still abort.
 const replace=root.replaceChildren.bind(root);let intercept=true;
 root.replaceChildren=(...children)=>{
  replace(...children);
  if(intercept){intercept=false;input.dispatchEvent(createEvent('compositionstart'));input.value='publication draft';}
 };
 const changed=await session.hotSwapWasm(next);assert.equal(changed.ok,false);assert.match(changed.error.message,/input state/);
 root.replaceChildren=replace;
 assert.equal(session.client,client);assert.equal(session.hostEpoch.reload,epoch);assert.equal(root.querySelectorAll('input')[0],input);assert.equal(input.value,'publication draft');
 input.dispatchEvent(createEvent('compositionend'));assert.equal(input.value,'1');
 const retired=input;assert.equal((await session.hotSwapWasm(next)).state,'retained');
 assert.equal(session.hostEpoch.reload,epoch+1);assert.equal(root.querySelectorAll('input')[0].value,'1');
 const after=session.client.callToken();retired.value='retired';retired.dispatchEvent(createEvent('input'));
 assert.equal(session.client.callToken(),after);click();assert.equal(root.querySelectorAll('input')[0].value,'3');assert.equal(session.terminal,null);
 console.log('PASS actual Lean Wasm: denied-edit correction, unreported/IME draft retention, publication-cut input rollback, completed input permits retained1->new3 HMR, retired input callback refusal');
}finally{session.dispose('test');}
