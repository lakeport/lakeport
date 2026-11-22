// Real Chromium File, image decoding, Blob and IndexedDB. Routing only supplies
// local fixture HTML/module bytes; this is not a backend/network or full Wasm app test.
import assert from 'node:assert/strict';
import {readFile,mkdir,writeFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {pathToFileURL} from 'node:url';
const repo=process.env.LAKEPORT_REPO ?? process.cwd();
const task=process.env.LAKEPORT_MEDIA_TASK;
if(!task || !process.env.LAKEPORT_PLAYWRIGHT || !process.env.LAKEPORT_CHROMIUM)throw Error('Task, Playwright and Chromium paths required');
const {chromium}=await import(pathToFileURL(process.env.LAKEPORT_PLAYWRIGHT));
const module=await readFile(`${repo}/packages/lakeport-plugin-media-device/native/web/media-device.mjs`,'utf8');
const videoModule=await readFile(`${repo}/packages/lakeport-plugin-media-device/native/web/video-view.mjs`,'utf8');
const original=await readFile(`${repo}/examples/lakeport-chat/assets/avatars/walter.png`);
const origin='https://lakeport-media.test';
await mkdir(task,{recursive:true});
async function launch(){
  const context=await chromium.launchPersistentContext(`${task}/profile`,{
    executablePath:process.env.LAKEPORT_CHROMIUM,headless:true,args:['--disable-dev-shm-usage','--no-sandbox']
  });
  await context.route(`${origin}/**`,route=>route.fulfill({
    contentType:route.request().url().endsWith('.mjs')?'text/javascript':'text/html',
    body:route.request().url().endsWith('/plugin.mjs')?module:route.request().url().endsWith('/video-view.mjs')?videoModule:'<button id="pick">Choose photo</button>'
  }));
  const page=context.pages()[0];await page.goto(origin);
  await page.evaluate(async()=>{
    window.media=(await import('/plugin.mjs')).default;
    window.owners=new Map();
    window.invoke=async(method,p)=>{
      try{return {ok:true,value:JSON.parse(await media.methods[`attachment.${method}.v1`](JSON.stringify(p)))};}
      catch(e){return {ok:false,code:e.code,message:e.message};}
    };
    window.owner=()=>new Promise((resolve,reject)=>{
      let cancel;
      cancel=media.streams['attachment.owner.v1']('{}',raw=>{
        const id=JSON.parse(raw).owner;owners.set(id,cancel);resolve(id);
      },(code,message)=>reject(Error(`${code}:${message}`)));
    });
    document.querySelector('#pick').onclick=()=>{
      window.picked=invoke('pick',{owner:window.currentOwner,source:'library'});
    };
  });
  return {context,page};
}
async function call(page,method,p){return page.evaluate(([m,p])=>invoke(m,p),[method,p]);}
async function readAll(page,owner,handle){
  let offset=0;const chunks=[];
  for(;;){
    const result=await call(page,'read',{owner,handle,offset,maxBytes:24576});assert.equal(result.ok,true,JSON.stringify(result));
    const v=result.value,chunk=Buffer.from(v.base64,'base64');assert.equal(v.offset,offset);assert.equal(v.byteLength,chunk.length);
    chunks.push(chunk);offset+=chunk.length;if(v.eof)return Buffer.concat(chunks);
  }
}
async function choose(page,path){
  const pending=page.waitForEvent('filechooser');await page.locator('#pick').click();
  await(await pending).setFiles(path);return page.evaluate(()=>picked);
}
let active;
try{
  active=await launch();let {page,context}=active;
  const caps=await page.evaluate(()=>JSON.parse(media.methods['attachment.capabilities.v1']('{}')));
  assert.equal(caps.maxBytes,32768);assert.equal(caps.cameraThumbnail,false);
  const first=await page.evaluate(()=>owner());await page.evaluate(o=>{currentOwner=o;},first);
  const selected=await choose(page,`${repo}/examples/lakeport-chat/assets/avatars/walter.png`);
  assert.equal(selected.ok,true,JSON.stringify(selected));assert.equal(selected.value.byteLength,27741);
  const handle=selected.value.handle;
  assert.deepEqual(await readAll(page,first,handle),original);
  const second=await page.evaluate(()=>owner());
  assert.equal((await call(page,'read',{owner:second,handle,offset:0,maxBytes:3})).ok,false);
  assert.equal((await call(page,'read',{owner:first,handle,offset:0,maxBytes:65535})).code,3);
  const competing=await page.evaluate(async({owner,handle})=>Promise.all([
    invoke('read',{owner,handle,offset:0,maxBytes:24576}),invoke('read',{owner,handle,offset:0,maxBytes:24576})
  ]),{owner:first,handle});
  assert.equal(competing[0].ok,true);assert.equal(competing[1].code,4);
  const persistent=await call(page,'persist',{owner:first,handle});assert.equal(persistent.ok,true);
  const id=persistent.value.id;
  assert.equal((await call(page,'draft.save',{owner:first,text:'Browser process restart fixture',attachment:id})).ok,true);
  assert.equal((await call(page,'release',{owner:first,handle})).ok,true);
  assert.equal((await call(page,'release',{owner:first,handle})).ok,true);
  assert.equal((await call(page,'read',{owner:first,handle,offset:0,maxBytes:3})).code,4);
  await page.evaluate(o=>owners.get(o)(),first);
  assert.equal((await call(page,'draft.load',{owner:first})).code,5);
  await context.close();active=null;
  active=await launch();({page,context}=active);
  const third=await page.evaluate(()=>owner());assert.notEqual(first,third);
  const draft=await call(page,'draft.load',{owner:third});assert.equal(draft.ok,true);
  assert.deepEqual(draft.value,{text:'Browser process restart fixture',attachment:id});
  const restored=await call(page,'restore',{owner:third,id});assert.equal(restored.ok,true);
  assert.notEqual(restored.value.handle,handle);
  const bytes=await readAll(page,third,restored.value.handle);assert.deepEqual(bytes,original);
  assert.equal((await call(page,'restore',{owner:third,id:'../../private'})).code,3);
  assert.equal((await call(page,'import',{owner:third,mime:'image/png',name:'bad.png',base64:'AA=='})).code,3);
  assert.equal((await call(page,'draft.save',{owner:third,text:'x'.repeat(8193),attachment:null})).code,3);
  assert.equal((await call(page,'pick',{owner:third,source:'camera-thumbnail'})).code,1);
  const cdp=await context.newCDPSession(page);
  // Native browser quota policy fixture, not a mocked IndexedDB implementation.
  await cdp.send('Storage.overrideQuotaForOrigin',{origin,quotaSize:1});
  try{
    const noSpace=await call(page,'persist',{owner:third,handle:restored.value.handle});
    assert.equal(noSpace.ok,false,JSON.stringify(noSpace));assert.equal(noSpace.code,4);
  }finally{await cdp.send('Storage.overrideQuotaForOrigin',{origin});}
  assert.equal((await call(page,'persist',{owner:third,handle:restored.value.handle})).ok,true);
  const quotaOwner=await page.evaluate(()=>owner());
  const limit=await page.evaluate(async({owner,base64})=>{
    for(let i=0;i<64;i++){
      const added=await invoke('import',{owner,base64,mime:'image/png',name:'fixture.png'});
      if(!added.ok)throw Error(`Handle${i}: ${JSON.stringify(added)}`);
    }
    return invoke('import',{owner,base64,mime:'image/png',name:'fixture.png'});
  },{owner:quotaOwner,base64:original.toString('base64')});
  assert.equal(limit.code,4);await page.evaluate(o=>owners.get(o)(),quotaOwner);
  const writeOwner=await page.evaluate(()=>owner());
  const writeDescriptor=await call(page,'restore',{owner:writeOwner,id});assert.equal(writeDescriptor.ok,true);
  const cancelledWrite=await page.evaluate(async({owner,handle})=>{
    const pending=invoke('persist',{owner,handle});owners.get(owner)();return pending;
  },{owner:writeOwner,handle:writeDescriptor.value.handle});
  assert.equal(cancelledWrite.code,5);
  await page.evaluate(o=>{currentOwner=o;},third);
  const oversized=await choose(page,`${repo}/brand/icon/app-icon-1024.png`);assert.equal(oversized.code,3);
  // Genuine owner cancellation releases a pending browser picker and its promise.
  // Headless setFiles is not a claim of native OS dialog Cancel UI.
  const pending=page.waitForEvent('filechooser');await page.locator('#pick').click();await pending;
  await page.evaluate(o=>owners.get(o)(),third);
  assert.equal((await page.evaluate(()=>picked)).code,5);
  assert.equal(await page.locator('input[type=file]').count(),0);
  const receipt={
    browser:context.browser()?.version(),status:'PASS actual Chromium File/image/Blob/IndexedDB; separate browser-process restart',
    bytes:bytes.length,sha256:createHash('sha256').update(bytes).digest('hex'),
    gates:['real file chooser input selection of fixture','bounded exact reads','one pending read','cross-owner refusal','read bound refusal','persist/draft/restart/restore exact bytes','idempotent release','revoked owner refusal','invalid IDs/image/oversize/draft refusal','explicit unfinished camera rejection','owner revoke settles pending picker and removes DOM input','native Chromium quota override refusal and recovery','64 live handle quota refusal','revoked in-flight native storage admission'],
    open:['OS dialog cancellation UI','full compiled Wasm Harbor app flow','storage eviction/durability beyond browser transaction completion','other browser permission policies','other browser engines/physical camera']
  };
  await writeFile(`${task}/receipt.json`,JSON.stringify(receipt,null,2)+'\n');console.log(JSON.stringify(receipt,null,2));
}finally{if(active)await active.context.close();}
