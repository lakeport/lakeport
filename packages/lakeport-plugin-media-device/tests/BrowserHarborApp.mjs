// Actual compiled Lean Wasm Harbor app. A real static HTTP fixture serves the
// exact build; API and WebSocket requests connect to the real local worker.
import assert from 'node:assert/strict';
import {readFile,writeFile,mkdir} from 'node:fs/promises';
import {resolve,extname} from 'node:path';
import {pathToFileURL} from 'node:url';
import {createHash} from 'node:crypto';
import {createServer} from 'node:http';
const task=process.env.LAKEPORT_MEDIA_TASK;
const repo=process.env.LAKEPORT_REPO ?? process.cwd();
const dist=resolve(process.env.LAKEPORT_WEB_DIST ?? '');
if(!task||!process.env.LAKEPORT_WEB_DIST)throw Error('Task and exact web dist required');
const {chromium}=await import(pathToFileURL(process.env.LAKEPORT_PLAYWRIGHT));
const endpointOrigin='http://127.0.0.1:18789';
const mime={'.html':'text/html','.mjs':'text/javascript','.js':'text/javascript','.wasm':'application/wasm','.css':'text/css','.png':'image/png','.ttf':'font/ttf'};
const consoleErrors=[],appErrors=[],wasmLoads=[],network=[];
await mkdir(task,{recursive:true});
// A real loopback HTTP response preserves browser address-space classification.
// Intercepted synthetic document responses triggered Chromium LNA refusal for WS;
// retain that failed run rather than disabling browser security checks.
const server=createServer(async(request,response)=>{
  const path=new URL(request.url,'http://127.0.0.1').pathname;
  const file=resolve(dist,`.${decodeURIComponent(path==='/'?'/index.html':path)}`);
  if(!file.startsWith(`${dist}/`)){response.writeHead(403);response.end();return;}
  try{
    const body=await readFile(file);
    if(file.endsWith('.wasm'))wasmLoads.push(createHash('sha256').update(body).digest('hex'));
    response.writeHead(200,{'Content-Type':mime[extname(file)]??'application/octet-stream'});response.end(body);
  }catch{response.writeHead(404);response.end('Not found');}
});
await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
const origin=`http://127.0.0.1:${server.address().port}`;
async function launch(){
  const context=await chromium.launchPersistentContext(`${task}/profile`,{
    executablePath:process.env.LAKEPORT_CHROMIUM,headless:true,args:['--disable-dev-shm-usage','--no-sandbox'],viewport:{width:1280,height:1000}
  });
  const page=context.pages()[0];page.on('pageerror',e=>appErrors.push(e.message));
  page.on('console',e=>{if(e.type()==='error')consoleErrors.push(e.text());});
  page.on('requestfailed',request=>network.push({type:'failed',url:request.url(),error:request.failure()}));
  page.on('response',response=>{if(response.url().includes('/api/'))network.push({type:'response',url:response.url(),status:response.status()});});
  page.on('websocket',socket=>{
    network.push({type:'websocket',url:socket.url()});
    socket.on('socketerror',error=>network.push({type:'websocket-error',url:socket.url(),error}));
    socket.on('close',()=>network.push({type:'websocket-close',url:socket.url()}));
  });
  await page.goto(origin);await page.getByRole('button',{name:'Attach photo (up to 32 KiB)',exact:true}).waitFor({timeout:60000});
  const initial=await page.evaluate(()=>({client:__LAKEPORT__.client.constructor.name,stats:__LAKEPORT__.stats,terminal:__LAKEPORT__.terminal}));
  assert.equal(initial.client,'Lp2Client');assert.equal(initial.terminal,null);
  await page.evaluate(()=>{
    const client=__LAKEPORT__.client,dispatch=client.dispatch;
    window.lp2Trace=[];
    client.dispatch=function(...args){
      const result=dispatch.apply(this,args);
      lp2Trace.push({status:result.status,statusName:result.statusName,class:result.class,lifecycle:result.lifecycle,
        publicLength:result.publicBytes?.length,heldLength:result.heldBytes?.length,fault:this.fault,
        heapBytes:this.heap().byteLength,error:result.error?.message});
      return result;
    };
  });
  return {context,page};
}
async function text(page,value){await page.getByText(value,{exact:true}).waitFor({timeout:30000});}
async function choose(page,path){
  const pending=page.waitForEvent('filechooser');
  await page.getByRole('button',{name:'Attach photo (up to 32 KiB)',exact:true}).click();
  await(await pending).setFiles(path);
}
let active;
try{
  active=await launch();let {page,context}=active;
  await choose(page,`${repo}/examples/lakeport-chat/assets/avatars/walter.png`);
  await text(page,'Photo ready. Save draft or upload.');
  const image=await page.locator('.attachment-preview').evaluate(el=>({source:el.getAttribute('data-lp-img'),width:el.getBoundingClientRect().width,height:el.getBoundingClientRect().height}));
  assert(image.width>0&&image.height>0);assert(image.source?.startsWith('data:image/png;base64,'));
  const original=await readFile(`${repo}/examples/lakeport-chat/assets/avatars/walter.png`);
  assert.deepEqual(Buffer.from(image.source.split(',')[1],'base64'),original);
  await page.locator('.composer-input').first().fill('Compiled Wasm media draft fixture');
  await page.getByRole('button',{name:'Save draft',exact:true}).click();await text(page,'Draft saved on this device');
  await context.close();active=null;
  active=await launch();({page,context}=active);
  await page.getByRole('button',{name:'Restore draft',exact:true}).click();await text(page,'Saved photo restored');
  assert.equal(await page.locator('.composer-input').first().inputValue(),'Compiled Wasm media draft fixture');
  const restored=await page.locator('.attachment-preview').getAttribute('data-lp-img');assert.equal(restored,image.source);
  await page.getByRole('button',{name:'User settings',exact:true}).click();
  const endpoint=page.getByRole('textbox',{name:'Worker endpoint',exact:true});await endpoint.fill(endpointOrigin);
  await page.getByRole('button',{name:'Apply & Connect',exact:true}).click();
  await text(page,'Live · LP1 v2 over WebSocket');
  await page.getByRole('button',{name:'Close settings',exact:true}).click();
  await page.getByRole('button',{name:'Check upload support',exact:true}).click();await text(page,'Attachments ready');
  await page.getByRole('button',{name:'Upload attachment',exact:true}).click();await text(page,'Uploaded');
  await page.getByRole('button',{name:'Download uploaded attachment',exact:true}).click();
  await text(page,'Downloaded bytes match the uploaded photo exactly');
  await page.getByRole('button',{name:'Include link in Send: confirm recipients can access this origin (loopback is local test only)',exact:true}).click();
  await page.getByRole('button',{name:'Send',exact:true}).click();
  await text(page,'Attachment link queued in message; delivery and recipient download are separate');
  const body=await page.locator('#lakeport-root').innerText();
  const links=body.match(/http:\/\/127\.0\.0\.1:18789\/api\/attachments\/v1\/[a-f0-9-]{36}/g)??[];
  assert(links.length>0,'No actual message attachment URL rendered');
  await page.getByRole('button',{name:'Animate photo preview',exact:true}).click();
  await page.getByRole('button',{name:'Disable preview motion',exact:true}).waitFor();
  const animation=await page.locator('.attachment-preview').evaluate(el=>({motion:el.getAttribute('data-motion'),name:getComputedStyle(el).animationName}));
  assert.equal(animation.motion,'true');assert.equal(animation.name,'harbor-photo-in');
  await choose(page,`${repo}/brand/icon/app-icon-1024.png`);
  await text(page,'Photo must contain1..32768 bytes');
  const pending=page.waitForEvent('filechooser');
  await page.getByRole('button',{name:'Attach photo (up to 32 KiB)',exact:true}).click();await pending;
  await page.getByRole('button',{name:'Cancel media',exact:true}).click();
  await text(page,'Media session cancelled; saved draft retained');
  await page.getByRole('button',{name:'Take thumbnail (160px)',exact:true}).click();
  await text(page,'Browser camera thumbnail capture unfinished; choose a PNG/JPEG photo');
  const state=await page.evaluate(()=>({client:__LAKEPORT__.client.constructor.name,stats:__LAKEPORT__.stats,terminal:__LAKEPORT__.terminal}));
  assert.equal(state.terminal,null);assert.equal(state.client,'Lp2Client');assert(wasmLoads.length===2);
  const receipt={
    status:'PASS actual compiled Lean Wasm Harbor + native Chromium File/IndexedDB + actual local worker',browser:context.browser()?.version(),
    frontendOrigin:origin,backendEndpoint:endpointOrigin,browserHost:'local Linux Chromium launched by project test runner',
    wasmLoads,artifactSha256:createHash('sha256').update(await readFile(`${dist}/wasm/app_lp2.wasm`)).digest('hex'),
    bytes:original.length,sha256:createHash('sha256').update(original).digest('hex'),messageLinks:[...new Set(links)],state,animation,
    appErrors,consoleErrors,network,
    gates:['actual app file chooser/read/persist/preview bytes','draft+photo browser-process restart/restore','actual host+server negotiation/upload/download/exact byte UI','actual named-link Send through compiled App/outbox','opt-in CSS animation configured in actual app','real oversize file rejected in compiled app','compiled app Cancel revokes pending browser picker','explicit unfinished browser camera error'],
    boundaries:['Exact static build served by actual loopback HTTP fixture; API+WebSocket connect directly to actual worker, no network mocks or disabled browser security','Local loopback only; no deployment/remote recipient claim','Second protocol-client receipt and sender ACK remain separately observed','Browser OS dialog Cancel UI unverified; app cancellation is verified','No storage eviction/general browser/heap-growth/full parity claim']
  };
  await writeFile(`${task}/receipt.json`,JSON.stringify(receipt,null,2)+'\n');console.log(JSON.stringify(receipt,null,2));
}catch(e){
  if(active){
    await writeFile(`${task}/failure-body.txt`,await active.page.locator('body').innerText()).catch(()=>{});
    const state=await active.page.evaluate(()=>({terminal:globalThis.__LAKEPORT__?.terminal,stats:globalThis.__LAKEPORT__?.stats,
      clientFault:globalThis.__LAKEPORT__?.client?.fault,trace:window.lp2Trace,
      inputs:Array.from(document.querySelectorAll('input')).map(el=>({label:el.getAttribute('aria-label'),value:el.value}))})).catch(()=>null);
    await writeFile(`${task}/failure-diagnostics.json`,JSON.stringify({frontendOrigin:origin,backendEndpoint:endpointOrigin,appErrors,consoleErrors,network,state},null,2)+'\n');
  }
  throw e;
}finally{if(active)await active.context.close();await new Promise(resolve=>server.close(resolve));}
