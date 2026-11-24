/** Actual emitted compiled-Lean startup comparison. Cold means a new HTTP-cache
 * BrowserContext, not a fresh OS/engine. All samples remain raw and attributable.
 * Use the outer resource/RSS watchdog; no compiler or dependency provisioning. */
import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {readFileSync,writeFileSync,appendFileSync,mkdirSync,existsSync,readdirSync} from 'node:fs';
import {resolve,join,extname} from 'node:path';
import {createHash} from 'node:crypto';
import {launchHeadlessChromium,createObservedPage} from './lib/cdp.mjs';
import {assertDiskBackedPath} from './lib/resources.mjs';
import {summarizeDistribution} from './lib/stats.mjs';
const args=process.argv.slice(2), opts={};
for(let i=0;i<args.length;i+=2){assert(args[i]?.startsWith('--')&&args[i+1], 'expected --name value');opts[args[i].slice(2)]=args[i+1];}
for(const key of ['reference','split','out','browser'])assert(opts[key],`missing --${key}`);
const samples=Number(opts.samples??100);assert(Number.isSafeInteger(samples)&&samples>=1&&samples<=1000);
const out=assertDiskBackedPath(resolve(opts.out));assert(!existsSync(out),'use a new output directory');mkdirSync(out,{recursive:true});
const sha=bytes=>createHash('sha256').update(bytes).digest('hex');
const roots={reference:resolve(opts.reference),split:resolve(opts.split)};
const pins={};
function inventory(root){const files=new Map();function visit(dir,rel=''){for(const ent of readdirSync(dir,{withFileTypes:true})){const r=rel?rel+'/'+ent.name:ent.name;assert(!ent.isSymbolicLink(),'fixture symlink refused');if(ent.isDirectory())visit(join(dir,ent.name),r);else if(ent.isFile()){const bytes=readFileSync(join(dir,ent.name));files.set('/'+r,bytes);pins[join(root,r)]=sha(bytes);}}}visit(root);return files;}
const files=Object.fromEntries(Object.entries(roots).map(([mode,root])=>[mode,inventory(root)]));
const cfg=mode=>JSON.parse(files[mode].get('/index.html').toString().match(/id="lakeport-config"[^>]*>(.*?)<\/script>/s)[1]);
assert(!cfg('reference').splitStartup);assert(cfg('split').splitStartup);
assert.equal(sha(files.reference.get('/wasm/app_lp2.wasm')),sha(files.split.get('/wasm/app_lp2.wasm')),'reference Lean Wasm must match pre-split original exactly');
for(const [path,bytes] of files.reference)if(path.startsWith('/runtime/'))assert.equal(sha(bytes),sha(files.split.get(path)),`runtime mismatch ${path}`);
const servers=[],urls={};let browser;
const mime=path=>({'.html':'text/html; charset=utf-8','.mjs':'text/javascript; charset=utf-8','.js':'text/javascript; charset=utf-8','.json':'application/json','.wasm':'application/wasm','.css':'text/css','.woff2':'font/woff2','.svg':'image/svg+xml'}[extname(path)]??'application/octet-stream');
const observer=`(() => {
 const s=window.__splitCost={errors:[],longTasks:[],readyAt:null,readyFrameAt:null,inputAt:null,inputFrameAt:null,clicks:[]};
 addEventListener('error',e=>s.errors.push(String(e.message)));
 addEventListener('unhandledrejection',e=>s.errors.push(String(e.reason?.message??e.reason)));
 try{new PerformanceObserver(list=>{for(const e of list.getEntries())s.longTasks.push({start:e.startTime,duration:e.duration});}).observe({type:'longtask',buffered:true});}catch{}
 const frame=fn=>requestAnimationFrame(()=>requestAnimationFrame(()=>fn(performance.now())));
 addEventListener('click',e=>{s.clicks.push({tag:e.target.tagName,text:e.target.textContent?.slice(0,80)});if(e.target.closest?.('button')?.textContent.trim()==='Shuffle FLIP')s.inputAt=performance.now();},true);
 const check=()=>{
  const root=document.getElementById('lakeport-root'),status=document.getElementById('lakeport-status');
  if(!root||!status)return;
  const session=window.__LAKEPORT__;
  if(s.readyAt===null&&session?.session.started&&!session.terminal&&session.renderer&&root.getAttribute('data-lp-instance')===session.instanceId&&status.hidden&&root.querySelector('button')){s.readyAt=performance.now();frame(t=>s.readyFrameAt=t);}
  if(s.inputAt!==null&&s.inputFrameAt===null&&/1 choreographed transitions/.test(root.textContent))frame(t=>{if(s.inputFrameAt===null)s.inputFrameAt=t;});
 };
 const install=()=>{new MutationObserver(check).observe(document.documentElement,{subtree:true,childList:true,attributes:true,characterData:true});check();};
 if(document.documentElement)install();else addEventListener('DOMContentLoaded',install,{once:true});
})();`;
const rows=[];
const distribution=(values,unit)=>({unit,...Object.fromEntries(Object.entries(summarizeDistribution(values)).map(([k,v])=>[k.endsWith('Ms')?k.slice(0,-2):k,v]))});
try{
 for(const mode of ['reference','split']){
  const table=files[mode];
  const server=createServer((req,res)=>{
   const u=new URL(req.url,'http://127.0.0.1'),path=u.pathname.endsWith('/')?u.pathname+'index.html':u.pathname;
   const bytes=table.get(path);if(!bytes){res.writeHead(404);res.end('missing');return;}
   const gzip=!path.endsWith('.html')&&/gzip/.test(req.headers['accept-encoding']??'')&&table.get(path+'.gz');
   const body=gzip||bytes;
   res.writeHead(200,{'Content-Type':mime(path),'Cache-Control':path.endsWith('.html')?'no-store':'public,max-age=31536000,immutable','Content-Length':body.length,...(gzip?{'Content-Encoding':'gzip'}:{})});res.end(body);
  });
  await new Promise(r=>server.listen(0,'127.0.0.1',r));servers.push(server);urls[mode]=`http://127.0.0.1:${server.address().port}/motion/`;
 }
 browser=await launchHeadlessChromium({binPath:opts.browser,taskDir:join(out,'browser')});
 writeFileSync(join(out,'admission.json'),JSON.stringify({schema:'lakeport-split-startup-cost/1',samples,version:browser.version,pins,urls,order:'alternating reference/split by pair index; each fresh context followed by warm navigation',cacheScope:'cold-context has fresh HTTP cache; browser/OS/engine remain warm/shared; warm is second navigation in same context; gzip for available assets',metricScope:'navigation to DOM ready and double-rAF presentation upper-bound proxies; complete HTTP response timing byte totals, not physical wire traffic; actual trusted CDP mouse input'},null,2));
 for(let pair=0;pair<samples;pair++)for(const mode of pair%2?['split','reference']:['reference','split']){
  const page=await createObservedPage(browser);
  try{
   await browser.cdp.send('Page.addScriptToEvaluateOnNewDocument',{source:observer},page.sessionId);
   for(const cache of ['cold-context','warm-context']){
    await page.navigate(urls[mode]);
    const initial=await page.evalJson(`(async()=>{
      const until=Date.now()+15000;while(window.__splitCost?.readyFrameAt===null&&Date.now()<until)await new Promise(r=>setTimeout(r,5));
      const s=window.__splitCost;if(!s?.readyFrameAt)throw new Error('startup timeout');
      const {getSession}=await import('/runtime/boot.mjs');const session=getSession(document.getElementById('lakeport-root'));
      if(!session||session.terminal)throw new Error('no live Lean session');
      const nodes=session.mirror.roots().flatMap(n=>session.mirror.preorder(n.id));
      const button=[...document.querySelectorAll('button')].find(b=>b.textContent.trim()==='Shuffle FLIP');
      if(!button||button.disabled)throw new Error('missing enabled control');await document.fonts.ready;button.scrollIntoView({block:'center',inline:'center',behavior:'instant'});await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));const rect=button.getBoundingClientRect();if(document.elementFromPoint(rect.x+rect.width/2,rect.y+rect.height/2)?.closest('button')!==button)throw new Error('control is occluded; refusing incorrect input target');
      const resources=[...performance.getEntriesByType('navigation'),...performance.getEntriesByType('resource')].filter(e=>e.name.startsWith(location.origin)&&e.responseEnd<=s.readyFrameAt);
      return {readyMs:s.readyAt,readyFrameMs:s.readyFrameAt,nodes:JSON.parse(JSON.stringify(nodes)),resources:resources.map(e=>({url:e.name,start:e.startTime,end:e.responseEnd,transfer:e.transferSize,encoded:e.encodedBodySize,decoded:e.decodedBodySize})),fonts:document.fonts.status,x:rect.x+rect.width/2,y:rect.y+rect.height/2};
    })()`);
    assert.equal(initial.nodes.length,172);assert(!initial.nodes.some(n=>n===null));
    const nodeDigest=sha(Buffer.from(JSON.stringify(initial.nodes)));delete initial.nodes;
    if(rows.length)assert.equal(nodeDigest,rows[0].nodeDigest,'canonical initial Lean tree changed');
    for(const type of ['mousePressed','mouseReleased'])await browser.cdp.send('Input.dispatchMouseEvent',{type,x:initial.x,y:initial.y,button:'left',clickCount:1},page.sessionId);
    const end=await page.evalJson(`(async()=>{const until=Date.now()+10000;while(window.__splitCost.inputFrameAt===null&&Date.now()<until)await new Promise(r=>setTimeout(r,5));const s=window.__splitCost;if(s.inputFrameAt===null||s.inputAt===null)throw new Error('actual click did not update Lean DOM: '+JSON.stringify({state:s,text:document.getElementById('lakeport-root')?.textContent.slice(0,2400)}));return {inputPresentedMs:s.inputFrameAt-s.inputAt,errors:s.errors,longTasks:s.longTasks.filter(t=>t.start<s.readyFrameAt)};})()`);
    assert.deepEqual(end.errors,[]);
    const paths=initial.resources.map(r=>new URL(r.url).pathname);
    if(mode==='split'){assert(!paths.includes('/wasm/app_lp2.wasm'));assert(paths.some(p=>p.includes('/wasm/deferred-')));}
    else assert(paths.includes('/wasm/app_lp2.wasm'));
    const row={pair,mode,cache,nodeDigest,...initial,...end};rows.push(row);appendFileSync(join(out,'samples.jsonl'),JSON.stringify(row)+'\n');
   }
  }finally{await page.close();}
  if(pair%10===0)console.log(JSON.stringify({pair,mode,completed:rows.length}));
 }
 for(const [path,h] of Object.entries(pins))assert.equal(sha(readFileSync(path)),h,`fixture changed: ${path}`);
 const groups={};
 for(const mode of ['reference','split'])for(const cache of ['cold-context','warm-context']){
  const samples=rows.filter(r=>r.mode===mode&&r.cache===cache),key=mode+':'+cache;
  groups[key]={n:samples.length,readyMs:distribution(samples.map(r=>r.readyMs),'ms'),readyFrameMs:distribution(samples.map(r=>r.readyFrameMs),'ms'),inputPresentedMs:distribution(samples.map(r=>r.inputPresentedMs),'ms'),completeResponseTransferBytes:distribution(samples.map(r=>r.resources.reduce((n,e)=>n+e.transfer,0)),'bytes'),completeResponseEncodedBytes:distribution(samples.map(r=>r.resources.reduce((n,e)=>n+e.encoded,0)),'bytes'),longTaskMs:distribution(samples.map(r=>r.longTasks.reduce((n,e)=>n+e.duration,0)),'ms')};
  assert.equal(samples.length,Number(opts.samples??100));
 }
 writeFileSync(join(out,'summary.json'),JSON.stringify({ok:true,groups,limits:'one app, one headless Chromium build, loopback/gzip, warm browser/OS, observational controlled order, not universal performance or progressive loading'},null,2));
}finally{
 if(browser)await browser.close();
 for(const server of servers){server.closeAllConnections?.();await new Promise(r=>server.close(r));}
}
console.log('SPLIT_STARTUP_COST_COMPLETE');
