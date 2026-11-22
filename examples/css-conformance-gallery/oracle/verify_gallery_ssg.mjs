#!/usr/bin/env node
// Run from the repository root after a release SSG build. Artifacts stay in LAKEPORT_EVIDENCE.
// Console errors deliberately fail this gate, including production HMR probe errors.
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {spawn} from 'node:child_process';
import {mkdirSync,writeFileSync} from 'node:fs';
import {readTypedFlipIdentity,typedFlipReachedLane} from './typed_flip_identity.mjs';
const out=process.env.LAKEPORT_EVIDENCE??'/home/ubuntu/.cache/lakeport/tasks/web-test-agent/gallery';
mkdirSync(out,{recursive:true});
const {chromium}=createRequire(`${process.env.PLAYWRIGHT_CORE_FROM??'/home/ubuntu/site-review/tools'}/package.json`)('playwright-core');
const server=spawn('./packages/lakeport-cli/bin/lakeport',['serve','examples/css-conformance-gallery/dist/web','--host','127.0.0.1','--port','18772'],{stdio:['ignore','pipe','pipe']});
let browser; const result={gzip:false,viewports:[]};
try {
 await new Promise((resolve,reject)=>{const t=setTimeout(()=>reject(Error('serve startup timeout')),20000);server.stdout.on('data',d=>{if(d.toString().includes('http://')){clearTimeout(t);resolve();}});server.on('exit',c=>reject(Error(`serve exited ${c}`)));});
 const base='http://127.0.0.1:18772';
 const res=await fetch(`${base}/wasm/app_lp2.wasm`,{headers:{'Accept-Encoding':'gzip'}});
 assert.equal(res.headers.get('content-encoding'),'gzip');result.gzip=true;
 browser=await chromium.launch({executablePath:'/home/ubuntu/.cache/ms-playwright/chromium_headless_shell-1254/chrome-headless-shell-linux64/chrome-headless-shell',args:['--no-sandbox','--disable-dev-shm-usage']});
 for(const viewport of [{width:1440,height:900},{width:390,height:844}]) {
  const context=await browser.newContext({viewport,deviceScaleFactor:1});const page=await context.newPage();const errors=[];
  page.on('pageerror',e=>errors.push(String(e)));page.on('console',m=>{if(m.type()==='error')errors.push(m.text());});
  // Hold module execution until the parser has installed the actual SSG markup.
  let release;const gate=new Promise(r=>release=r);
  await page.route('**/runtime/boot.mjs',async route=>{await gate;await route.continue();});
  const nav=page.goto(`${base}/canaries/`,{waitUntil:'domcontentloaded'});
  await page.waitForSelector('.reftest-canary',{state:'attached'});
  const initial=await page.evaluate(()=>{globalThis.__before=[...document.querySelectorAll('[data-node]')];return __before.length;});assert.ok(initial>0);
  release();await nav;
  await page.waitForFunction(()=>globalThis.__LAKEPORT__?.hydration!=null);
  const hydration=await page.evaluate(()=>({count:__before.length,preserved:__before.every(e=>e.isConnected&&document.querySelector(`[data-node="${e.getAttribute('data-node')}"]`)===e),detail:__LAKEPORT__.hydration,terminal:__LAKEPORT__.terminal}));
  assert.equal(hydration.preserved,true);assert.equal(hydration.terminal,null);
  await page.evaluate(()=>document.fonts.ready);assert.equal(await page.locator('.reftest-canary').count(),16);
  const canaries=[];
  for(const canary of await page.locator('.reftest-canary').all()) {
   await canary.scrollIntoViewIfNeeded();await page.waitForTimeout(450);
   const png=await canary.screenshot({animations:'disabled'});
   const redPixelCount=await page.evaluate(async b64=>{const img=new Image();img.src=`data:image/png;base64,${b64}`;await img.decode();const c=document.createElement('canvas');c.width=img.width;c.height=img.height;const x=c.getContext('2d');x.drawImage(img,0,0);const d=x.getImageData(0,0,c.width,c.height).data;let n=0;for(let i=0;i<d.length;i+=4)if(d[i]>=200&&d[i+1]<=45&&d[i+2]<=45)n++;return n;},png.toString('base64'));
   const id=await canary.getAttribute('data-canary-id');writeFileSync(`${out}/${viewport.width}-${id}.png`,png);canaries.push({id,redPixelCount});assert.equal(redPixelCount,0,id);
  }
  await page.goto(`${base}/interactions/`);await page.waitForFunction(()=>globalThis.__LAKEPORT__?.hydration!=null);
  assert.ok(await page.locator('svg path').count()>0);
  const features=await page.evaluate(()=>({sticky:[...document.querySelectorAll('*')].filter(e=>getComputedStyle(e).position==='sticky').length,animations:document.getAnimations().length,text:document.body.innerText}));
  assert.ok(features.sticky>0);assert.ok(features.animations>0);assert.match(features.text,/1,000/);
  await page.getByRole('button',{name:'Row #990',exact:true}).click();await page.waitForFunction(()=>document.querySelector('[data-virtual-start="988"]'));assert.match(await page.locator('body').innerText(),/989/);
  const card=page.locator('[draggable="true"]').first();await card.scrollIntoViewIfNeeded();const lane=await card.getAttribute('data-lane');const target=page.locator(`section[data-lane]:not([data-lane="${lane}"])`).first();
  const moved=await card.evaluate(readTypedFlipIdentity);const targetLane=await target.getAttribute('data-lane');assert.notEqual(targetLane,null);assert.notEqual(targetLane,lane);const cb=await card.boundingBox();await card.dispatchEvent('pointerdown',{pointerId:7,pointerType:'touch',isPrimary:true,clientX:cb.x+20,clientY:cb.y+12,bubbles:true});await page.waitForTimeout(350);
  await target.scrollIntoViewIfNeeded();const point=await target.evaluate(el=>{for(let y=100;y<innerHeight-10;y+=10)for(let x=10;x<innerWidth-10;x+=10)if(el.contains(document.elementFromPoint(x,y)))return {x,y};throw Error('no visible drop target')});await page.evaluate(({x,y})=>{for(const type of ['pointermove','pointermove','pointerup'])window.dispatchEvent(new PointerEvent(type,{bubbles:true,cancelable:true,pointerId:7,pointerType:'touch',isPrimary:true,clientX:x,clientY:y}));},point);
  await page.waitForFunction(typedFlipReachedLane,{identity:moved,lane:targetLane});
  result.viewports.push({viewport,hydration,canaries,interactions:{svg:true,sticky:features.sticky,animations:features.animations,virtualRows:1000,pointerDrop:true},errors});await context.close();
 }
 result.ok=result.viewports.every(v=>v.errors.length===0);
 assert.equal(result.ok,true,'console/page errors; see verification.json');
} finally {await browser?.close();server.kill();writeFileSync(`${out}/verification.json`,JSON.stringify(result,null,2)+'\n');}
console.log(JSON.stringify(result,null,2));
