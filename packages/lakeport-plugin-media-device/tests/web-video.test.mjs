import test from 'node:test';
import assert from 'node:assert/strict';
import {installVideo} from '../native/web/video-view.mjs';
test('typed video schema bounds, final assignments and owner disposal',()=>{
  const previous=globalThis.document;
  const events=[],videos=[];
  globalThis.document={baseURI:'https://fixture.test/',visibilityState:'visible',addEventListener(){},removeEventListener(){},createElement(){
    const v={style:{},listeners:{},paused:true,addEventListener(k,f){this.listeners[k]=f;},removeEventListener(k){delete this.listeners[k];},pause(){this.paused=true;},play(){this.paused=false;},load(){},remove(){this.removed=true;},removeAttribute(){this.src=null;}};videos.push(v);return v;
  }};
  globalThis.HTMLVideoElement=function(){};
  const plugin={methods:{},events:{}};
  installVideo(plugin,{error:(code,message)=>Object.assign(Error(message),{code}),parseArgs(){},subscribeFiles(raw,ready){ready('{"owner":"owner"}');return ()=>{};},ownedBlob(){throw Error('unexpected blob');}});
  const cancel=plugin.events['media.owner.v1']('{}',raw=>events.push(JSON.parse(raw)),()=>assert.fail());
  const view=plugin.views['dev.lakeport.media.video'],host={appendChild(){},setAttribute(){}};
  const props=[['owner','owner'],['id','video'],['src','asset:/clip.mp4'],['paused',true]];
  try {
    view.mount(host,[...props,['volumePermille',-1n],['volumePermille',250n],['ratePermille',4000n],['progressMs',50n],['ignored',[['nested',999999999999999999999n]]]]);
    assert.equal(videos.at(-1).volume,.25);assert.equal(videos.at(-1).playbackRate,4);
    for(const [key,min,max] of [['volumePermille',0n,1000n],['ratePermille',0n,4000n],['progressMs',50n,5000n],['seekMillis',0n,86400000n]]) {
      for(const value of [min,max]) {view.update(host,[...props,['seekId','seek'],[key,value]]);assert.notEqual(events.at(-1).type,'error');}
      for(const value of [min-1n,max+1n,2n**100n,-(2n**100n),Number(min),'1',true,null,[],[['x',1n]]]) {
        view.update(host,[...props,['seekId','seek'],[key,value]]);assert.equal(events.at(-1).code,3,`${key}: ${String(value)}`);
      }
    }
    view.update(host,[...props,['paused',false],['paused',null]]);assert.equal(events.at(-1).code,3);
    view.update(host,[...props,['owner','revoked']]);assert.equal(events.at(-1).code,5);
    view.update(host,props);const v=videos.at(-1);cancel();cancel();assert.equal(v.removed,true);assert.equal(v.src,null);
    const count=events.length;view.update(host,props);view.dispose(host);view.dispose(host);assert.equal(events.length,count);
  } finally {view.dispose(host);globalThis.document=previous;delete globalThis.HTMLVideoElement;}
});
