// Trusted HTMLMediaElement glue. Frontend state/admission remains compiled Lean.
// A mount owns its decoder, listeners, timer and any private Blob URL lease.
export function installVideo(plugin, {error, parseArgs, subscribeFiles, ownedBlob}) {
  const owners = new Map(), mounts = new WeakMap();
  const type = 'dev.lakeport.media.video';
  const available = () => !!globalThis.document?.createElement && typeof globalThis.HTMLVideoElement === 'function';
  // Plugin-owned schema access: preserve typed values; final authored key wins.
  const property = (p,k) => {
    for (let i=p.length-1;i>=0;i--) if(p[i][0]===k)return p[i][1];
    return undefined;
  };
  const boolean = (p,k,f) => {
    if (property(p,k) === undefined) return f;
    if (typeof property(p,k) !== 'boolean') throw error(3, `${k} boolean required`);
    return property(p,k);
  };
  const integer = (p,k,f,min,max) => {
    const v = property(p,k) === undefined ? BigInt(f) : property(p,k);
    if (typeof v !== 'bigint' || v < BigInt(min) || v > BigInt(max)) throw error(3, `${k} must be ${min}..${max}`);
    return Number(v);
  };
  const text = (v,max) => typeof v === 'string' && v.length > 0 && new TextEncoder().encode(v).length <= max;
  function source(p) {
    if (property(p,'handle') !== undefined) {
      if (!text(property(p,'handle'),128)) throw error(3,'Opaque file handle required');
      return {key:`handle:${property(p,'handle')}`,blob:ownedBlob(property(p,'owner'),property(p,'handle'))};
    }
    if (!text(property(p,'src'),8192)) throw error(3,'Video source required');
    if (property(p,'src').startsWith('asset:/')) {
      const path=property(p,'src').slice(7);
      if (!path || path.startsWith('/') || path.split('/').some(v=>v==='.'||v==='..') || /[\\%?#\x00-\x1f\x7f]/.test(path))
        throw error(3,'Invalid bundled video path');
      return {key:property(p,'src'),url:new URL(`assets/${path}`,document.baseURI).href};
    }
    let url;
    try { url=new URL(property(p,'src')); } catch { throw error(3,'Absolute HTTP(S) video URL required'); }
    if (!['http:','https:'].includes(url.protocol) || !url.hostname || url.username || url.password)
      throw error(3,'HTTP(S) video URL without credentials required');
    return {key:url.href,url:url.href};
  }
  plugin.methods['media.capabilities.v1'] = raw => {
    parseArgs(raw);
    if (!available()) throw error(4,'HTML video unavailable');
    return JSON.stringify({version:1,views:[type],ownerStream:'media.owner.v1'});
  };
  plugin.events['media.owner.v1'] = (raw,emit,fail) => {
    if (!available()) { fail(4,'HTML video unavailable'); return ()=>{}; }
    let token,closed=false;
    const cancel=subscribeFiles(raw,ready=>{
      if (closed) return;
      token=JSON.parse(ready).owner; owners.set(token,{emit,views:new Map()}); emit(ready);
    },(code,message)=>{ if (!closed) fail(code,message); });
    return ()=>{
      if (closed) return; closed=true;
      const owner=owners.get(token); owners.delete(token); // Suppress events before cleanup.
      for (const view of owner?.views.values() ?? []) view.close();
      cancel();
    };
  };
  function mount(host,props) {
    if (mounts.has(host)) mounts.get(host).close();
    let closed=false,ownerToken='',id='',key='',video=null,objectURL=null,timer=null;
    let handlers=[],frame=null,epoch=0,settings=null,seekId='',seekPending=null,loaded=false;
    const emit=(kind,fields={})=>{
      const owner=owners.get(ownerToken);
      if (!closed && owner?.views.get(id)===state) owner.emit(JSON.stringify({...fields,id,type:kind}));
    };
    const cleanSource=()=>{
      epoch++;
      if (timer!==null) clearInterval(timer);timer=null;
      if (video) {
        for (const [name,f] of handlers) video.removeEventListener(name,f);
        if (frame!==null && video.cancelVideoFrameCallback) video.cancelVideoFrameCallback(frame);
        video.pause();video.removeAttribute('src');video.load();video.remove();
      }
      handlers=[];frame=null;video=null;loaded=false;
      if (objectURL) URL.revokeObjectURL(objectURL);objectURL=null;
    };
    const report=e=>{
      host.setAttribute('aria-label',e?.message??String(e));
      emit('error',{code:Number.isInteger(e?.code)?e.code:e?.name==='NotAllowedError'?2:6,message:e?.message??String(e)});
    };
    const ms=value=>Number.isFinite(value)&&value>=0?Math.round(value*1000):null;
    const play=()=>{
      if (!video || !settings) return;
      if (settings.paused || settings.rate===0 || document.visibilityState==='hidden') { video.pause();return; }
      const current=epoch;
      try { Promise.resolve(video.play()).catch(e=>{if(!closed&&current===epoch)report(e);}); }
      catch(e){report(e);}
    };
    const seek=()=>{
      if (!seekPending || !loaded || !video) return;
      const target=seekPending;seekPending=null;
      try { video.currentTime=target.millis/1000; } catch(e){report(e);}
    };
    const startTimer=()=>{
      if(timer!==null)clearInterval(timer);
      timer=setInterval(()=>{
        if(video&&loaded)emit('progress',{positionMs:ms(video.currentTime),durationMs:ms(video.duration)});
      },settings.interval);
    };
    const state={
      close(){
        if(closed)return;closed=true;
        const owner=owners.get(ownerToken);if(owner?.views.get(id)===state)owner.views.delete(id);
        document.removeEventListener('visibilitychange',visibility);cleanSource();
        if(mounts.get(host)===state)mounts.delete(host);
      },
      update(p){
        if(closed)return;
        try {
          if (!Array.isArray(p) || p.some(entry=>!Array.isArray(entry)||entry.length!==2||typeof entry[0]!=='string') || !text(property(p,'owner'),128) || !text(property(p,'id'),64)) throw error(3,'Video owner/id required');
          const owner=owners.get(property(p,'owner'));
          if(!owner)throw error(5,'Media owner revoked');
          if(ownerToken && (property(p,'owner')!==ownerToken || property(p,'id')!==id))throw error(3,'Mounted video owner/id is immutable');
          if(owner.views.has(property(p,'id'))&&owner.views.get(property(p,'id'))!==state)throw error(3,'Video ID already mounted');
          ownerToken=property(p,'owner');id=property(p,'id');owner.views.set(id,state);
          const next={paused:boolean(p,'paused',true),muted:boolean(p,'muted',false),repeat:boolean(p,'repeat',false),
            controls:boolean(p,'controls',false),volume:integer(p,'volumePermille',1000,0,1000)/1000,
            rate:integer(p,'ratePermille',1000,0,4000)/1000,interval:integer(p,'progressMs',250,50,5000),fit:property(p,'fit')??'contain'};
          if(!['contain','cover','fill'].includes(next.fit))throw error(3,'Invalid video fit');
          let target=null;
          if(property(p,'seekId')!==undefined){
            if(!text(property(p,'seekId'),128))throw error(3,'Nonempty seekId required');
            target={id:property(p,'seekId'),millis:integer(p,'seekMillis',0,0,86400000)};
          }
          const nextSource=source(p);settings=next;
          if(!video || nextSource.key!==key){
            cleanSource();key=nextSource.key;seekId='';seekPending=null;
            const element=document.createElement('video');video=element;
            element.preload='metadata';element.playsInline=true;
            Object.assign(element.style,{display:'block',width:'100%',height:'100%'});
            host.appendChild(element);
            const current=epoch;
            const on=(name,f)=>{
              const guarded=()=>{if(!closed&&epoch===current&&video===element)f();};
              handlers.push([name,guarded]);element.addEventListener(name,guarded);
            };
            on('loadeddata',()=>{loaded=true;emit('load',{durationMs:ms(element.duration),width:element.videoWidth,height:element.videoHeight});seek();play();});
            on('playing',()=>emit('playing'));on('pause',()=>emit('paused'));on('waiting',()=>emit('waiting'));
            on('progress',()=>{
              const ranges=[];for(let i=0;i<element.buffered.length;i++)ranges.push([ms(element.buffered.start(i)),ms(element.buffered.end(i))]);
              emit('buffered',{ranges});
            });
            on('seeked',()=>emit('seeked',{seekId,finished:true,positionMs:ms(element.currentTime)}));
            on('ended',()=>{emit('end');if(settings.repeat){element.currentTime=0;play();}});
            on('error',()=>{
              const e=element.error,failure=error(e?.code===4?4:6,e?.message||'Video load/decode failed');
              cleanSource();report(failure);
            });
            if(element.requestVideoFrameCallback)frame=element.requestVideoFrameCallback(()=>{
              if(!closed&&epoch===current&&video===element)emit('renderingStart');
            });
            if(nextSource.blob){objectURL=URL.createObjectURL(nextSource.blob);element.src=objectURL;}
            else element.src=nextSource.url;
            emit('loadStart');
          }
          video.muted=next.muted;video.volume=next.volume;video.controls=next.controls;video.style.objectFit=next.fit;
          if(next.rate>0)video.playbackRate=next.rate;
          if(target && target.id!==seekId){seekId=target.id;seekPending=target;seek();}
          startTimer();play();
        }catch(e){cleanSource();report(e);}
      }
    };
    function visibility(){play();}
    mounts.set(host,state);document.addEventListener('visibilitychange',visibility);state.update(props);
  }
  plugin.views={...plugin.views,[type]:{
    mount,
    update(host,props){mounts.get(host)?.update(props);},
    dispose(host){mounts.get(host)?.close();}
  }};
}
