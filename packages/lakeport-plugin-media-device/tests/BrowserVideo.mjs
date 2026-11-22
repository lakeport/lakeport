// Real Chromium decoder + canonical DOM renderer fixture; not a Harbor/LP2 app claim.
import assert from 'node:assert/strict';
import {readFile,writeFile,mkdir} from 'node:fs/promises';
import {createServer} from 'node:http';
import {pathToFileURL} from 'node:url';
import {createHash} from 'node:crypto';
const repo=process.env.LAKEPORT_REPO??process.cwd(),task=process.env.LAKEPORT_MEDIA_TASK;
if(!task||!process.env.LAKEPORT_VIDEO_FIXTURE)throw Error('Task and actual H264 fixture required');
const {chromium}=await import(pathToFileURL(process.env.LAKEPORT_PLAYWRIGHT));
const clip=await readFile(process.env.LAKEPORT_VIDEO_FIXTURE);
await mkdir(task,{recursive:true});
const server=createServer(async(req,res)=>{
  try{
    const path=new URL(req.url,'http://127.0.0.1').pathname;
    if(path==='/'){res.setHeader('Content-Type','text/html');res.end('<style>#root{width:320px;height:180px}#root div{width:100%;height:100%}</style><div id="root"></div>');return;}
    if(path==='/assets/clip.mp4'){
      res.setHeader('Content-Type','video/mp4');res.setHeader('Accept-Ranges','bytes');
      if(req.headers.range){
        const m=/^bytes=(\d+)-(\d*)$/.exec(req.headers.range);
        const start=m?Number(m[1]):-1,end=m&&m[2]?Math.min(Number(m[2]),clip.length-1):clip.length-1;
        if(start<0||start> end||start>=clip.length){res.writeHead(416,{'Content-Range':`bytes */${clip.length}`});res.end();return;}
        res.writeHead(206,{'Content-Range':`bytes ${start}-${end}/${clip.length}`,'Content-Length':end-start+1});res.end(clip.subarray(start,end+1));return;
      }
      res.setHeader('Content-Length',clip.length);res.end(clip);return;
    }
    let file;
    if(['/plugin/media-device.mjs','/plugin/video-view.mjs'].includes(path))file=`${repo}/packages/lakeport-plugin-media-device/native/web/${path.split('/').pop()}`;
    if(['/runtime/dom-renderer.mjs','/runtime/element.mjs'].includes(path))file=`${repo}/packages/lakeport-cli/web-runtime/${path.split('/').pop()}`;
    if(!file){res.writeHead(404);res.end();return;}
    res.setHeader('Content-Type','text/javascript');res.end(await readFile(file));
  }catch(e){res.writeHead(500);res.end(String(e));}
});
await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
const origin=`http://127.0.0.1:${server.address().port}`,errors=[];
let browser;
try{
  browser=await chromium.launch({executablePath:process.env.LAKEPORT_CHROMIUM,headless:true,args:['--disable-dev-shm-usage','--no-sandbox']});
  const page=await browser.newPage();page.on('pageerror',e=>errors.push(e.message));await page.goto(origin);
  await page.evaluate(async()=>{
    window.plugin=(await import('/plugin/media-device.mjs')).default;
    const {DomRenderer}=await import('/runtime/dom-renderer.mjs');
    const {decodeElementProps}=await import('/runtime/element.mjs');
    window.element=content=>decodeElementProps([content,'',true,[],null,null,['',[],[]],null,null]);
    window.nativeValue=v=>v===null?[0]:typeof v==='boolean'?[1,v]:typeof v==='bigint'?[2,String(v)]:typeof v==='string'?[3,v]:[4,v.map(nativeValue)];
    window.events=[];window.failures=[];
    window.createOwner=()=>new Promise((resolve,reject)=>{
      window.cancelOwner=plugin.streams['media.owner.v1']('{}',raw=>{
        const e=JSON.parse(raw);if(e.owner)resolve(e.owner);else events.push(e);
      },(code,message)=>{failures.push({code,message});reject(Error(message));});
    });
    window.owner=await createOwner();
    window.renderer=new DomRenderer(document.querySelector('#root'),{nativeViews:plugin.views});
    window.props={owner,id:'fixture',src:'asset:/clip.mp4',paused:true,muted:true,progressMs:50n};
    window.authored=[];
    window.patch=()=>({op:{type:'setElement',id:3,valueWrite:[0],props:element([5,['dev.lakeport.media.video',[...Object.entries(props),...authored].map(([k,v])=>[k,nativeValue(v)])]])}});
    window.update=p=>{props={...props,...p};renderer.commit([patch()]);};
    renderer.commit([1,2,3,4].map(id=>({op:{type:'createElement',id,props:id===3?patch().op.props:element(id===4?[1]:[0,0])}})).concat([
      {op:{type:'createText',id:5,value:'Play'}},
      {op:{type:'place',id:4,parent:null,index:0}},
      {op:{type:'place',id:5,parent:4,index:0}},
      {op:{type:'place',id:1,parent:null,index:1}},
      {op:{type:'place',id:2,parent:null,index:2}},
      {op:{type:'place',id:3,parent:1,index:0}}
    ]));
    window.initialVideo=document.querySelector('video');
    document.querySelector('button').onclick=()=>update({paused:false});
  });
  await page.waitForFunction(()=>events.some(e=>e.type==='load'),{timeout:10000});
  const loaded=await page.evaluate(()=>({caps:JSON.parse(plugin.methods['media.capabilities.v1']('{}')),events,
    paused:initialVideo.paused,width:initialVideo.videoWidth,height:initialVideo.videoHeight,src:initialVideo.currentSrc}));
  assert.equal(loaded.paused,true);assert.equal(loaded.width,160);assert.equal(loaded.height,90);
  assert(loaded.caps.views.includes('dev.lakeport.media.video'));
  await page.locator('button').click();
  await page.waitForFunction(()=>events.some(e=>e.type==='renderingStart')&&events.some(e=>e.type==='progress'&&e.positionMs>50));
  const pixels=await page.evaluate(()=>{
    const c=document.createElement('canvas');c.width=160;c.height=90;const ctx=c.getContext('2d');ctx.drawImage(initialVideo,0,0);
    const result=[];for(const [x,y]of [[20,45],[80,45],[140,45]])result.push([...ctx.getImageData(x,y,1,1).data]);return result;
  });
  assert(pixels.some(p=>p[0]>80||p[1]>80||p[2]>80),'No decoded colored frame');
  const reparent=await page.evaluate(()=>{
    const before=events.filter(e=>e.type==='loadStart').length;
    renderer.commit([{op:{type:'place',id:3,parent:2,index:0}}],[]);
    return {same:document.querySelector('video')===initialVideo,before,after:events.filter(e=>e.type==='loadStart').length};
  });
  assert.equal(reparent.same,true);assert.equal(reparent.before,reparent.after);
  await page.evaluate(()=>update({paused:true,volumePermille:250n,ratePermille:1500n,fit:'cover',controls:true,seekId:'fixture-seek',seekMillis:200n}));
  await page.waitForFunction(()=>events.some(e=>e.type==='seeked'&&e.seekId==='fixture-seek'));
  const paused=await page.evaluate(()=>({paused:initialVideo.paused,volume:initialVideo.volume,rate:initialVideo.playbackRate,fit:initialVideo.style.objectFit,controls:initialVideo.controls,time:initialVideo.currentTime}));
  await writeFile(`${task}/seek-observation.json`,JSON.stringify({paused,events:await page.evaluate(()=>events)},null,2)+'\n');
  assert.equal(paused.paused,true);assert.equal(paused.volume,.25);assert.equal(paused.rate,1.5);assert.equal(paused.fit,'cover');assert.equal(paused.controls,true);assert(Math.abs(paused.time-.2)<.05,JSON.stringify(paused));
  const typed=await page.evaluate(()=>{
    const results=[];
    for(const [key,min,max] of [['volumePermille',0n,1000n],['ratePermille',0n,4000n],['progressMs',50n,5000n],['seekMillis',0n,86400000n]]) {
      for(const value of [min-1n,max+1n,2n**100n,-(2n**100n)]) {
        const before=events.length;authored=[[key,value]];update({});
        results.push(events.slice(before).some(e=>e.type==='error'&&e.code===3));
      }
    }
    authored=[['volumePermille',2n**100n],['volumePermille',250n]];update({});
    const volume=document.querySelector('video').volume;authored=[];update({});
    return {results,volume};
  });
  assert(typed.results.every(Boolean));assert.equal(typed.volume,.25);
  await page.waitForFunction(()=>document.querySelector('video')?.readyState>=2);
  await page.evaluate(()=>update({paused:false,ratePermille:1000n}));
  await page.waitForFunction(()=>events.some(e=>e.type==='end'));
  await page.evaluate(()=>{window.beforeBad=events.length;update({volumePermille:1001n});});
  await page.waitForFunction(()=>events.slice(beforeBad).some(e=>e.type==='error'&&e.code===3));
  await page.evaluate(()=>update({volumePermille:1000n,src:'asset:/missing.mp4'}));
  await page.waitForFunction(()=>events.some(e=>e.type==='error'&&e.code===4));
  await page.evaluate(()=>{update({src:'asset:/clip.mp4',paused:true});});
  await page.waitForFunction(()=>document.querySelector('video')?.readyState>=2);
  const revoked=await page.evaluate(()=>{
    const video=document.querySelector('video');cancelOwner();cancelOwner();
    return {count:events.length,src:video.currentSrc,attribute:video.getAttribute('src'),paused:video.paused,remaining:document.querySelectorAll('video').length};
  });
  await new Promise(resolve=>setTimeout(resolve,200));
  assert.equal(await page.evaluate(()=>events.length),revoked.count);assert.equal(revoked.attribute,null);assert.equal(revoked.paused,true);assert.equal(revoked.remaining,0);
  await page.evaluate(()=>{renderer.releaseNativeViews();renderer.reset();renderer.reset();});
  await page.evaluate(async()=>{
    owner=await createOwner();props={owner,id:'fixture',src:'asset:/clip.mp4',paused:true,muted:true,progressMs:50n};
    renderer.commit([{op:{type:'createElement',id:3,props:patch().op.props}},{op:{type:'place',id:3,parent:null,index:0}}]);
  });
  await page.waitForFunction(()=>document.querySelector('video')?.readyState>=2);
  const hmr=await page.evaluate(()=>{
    const old=document.querySelector('video');renderer.releaseNativeViews();
    const result={paused:old.paused,source:old.getAttribute('src'),remaining:document.querySelectorAll('video').length};
    renderer.commit([patch()]);return result;
  });
  assert.equal(hmr.paused,true);assert.equal(hmr.source,null);assert.equal(hmr.remaining,0);
  await page.waitForFunction(()=>document.querySelector('video')?.readyState>=2);
  const unmounted=await page.evaluate(()=>{
    const old=document.querySelector('video');renderer.commit([{op:{type:'remove',id:3},removed:[3]}],[]);
    renderer.reset();renderer.reset();
    return {count:events.length,paused:old.paused,source:old.getAttribute('src'),remaining:document.querySelectorAll('video').length};
  });
  await new Promise(resolve=>setTimeout(resolve,200));
  assert.equal(await page.evaluate(()=>events.length),unmounted.count);assert.equal(unmounted.paused,true);assert.equal(unmounted.source,null);assert.equal(unmounted.remaining,0);
  await page.evaluate(()=>cancelOwner());
  assert.deepEqual(errors,[]);
  const receipt={status:'PASS actual Chromium H264 decode + canonical renderer fixture',browser:browser.version(),origin,
    fixtureSha256:createHash('sha256').update(clip).digest('hex'),loaded,paused,typed,pixels,reparent,revoked,hmr,unmounted,events:await page.evaluate(()=>events),
    sourceHashes:Object.fromEntries(await Promise.all(['packages/lakeport-plugin-media-device/native/web/media-device.mjs','packages/lakeport-plugin-media-device/native/web/video-view.mjs','packages/lakeport-cli/web-runtime/dom-renderer.mjs','packages/lakeport-cli/web-runtime/element.mjs','packages/lakeport-plugin-media-device/tests/BrowserVideo.mjs'].map(async path=>[path,createHash('sha256').update(await readFile(`${repo}/${path}`)).digest('hex')]))),
    limits:['Renderer fixture supplies explicit operations; no LP2/Harbor app or audible output claim','No full codec/browser/background playback/PiP parity claim','Owner revoke suppresses callbacks and closes decoder; layout reparent retains decoder']};
  await writeFile(`${task}/receipt.json`,JSON.stringify(receipt,null,2)+'\n');console.log(JSON.stringify(receipt,null,2));
}finally{if(browser)await browser.close();await new Promise(resolve=>server.close(resolve));}
