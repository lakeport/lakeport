/** Typed AST marshaling only. All wire parsing and serialization belongs to C. */
const C = ['unit','bool','nat','int','string','bytes','prod','sum','list','option','handle','named'];
const T = ['unit','bool','bool','nat','int','int','string','bytes','pair','left','right','nil','cons','none','some','handle','ctor'];
const HF = ['graphEpoch','moduleEpoch','namespaceId','owner','index','generation'];
const EMPTY = new Uint8Array();
const fail = message => { throw new Error(`CanonicalCodec: ${message}`); };
const u32 = n => { if (!Number.isInteger(n) || n < 0 || n > 0xffffffff) fail('expected uint32'); return n; };
function integer(n) { if (typeof n === 'bigint') return n; if (!Number.isSafeInteger(n)) fail('expected exact integer'); return BigInt(n); }
function magnitude(n) { n=integer(n); if(n<0n)fail('negative natural'); const a=[]; while(n){a.push(Number(n&255n));n>>=8n;} return Uint8Array.from(a); }
function natural(b) { let n=0n; for(let i=b.length-1;i>=0;i--)n=(n<<8n)|BigInt(b[i]); return n<=BigInt(Number.MAX_SAFE_INTEGER)?Number(n):n; }
function text(s) { if(typeof s!=='string')fail('expected string'); for(let i=0;i<s.length;i++){const c=s.charCodeAt(i);if(c>=0xd800&&c<=0xdbff){const d=s.charCodeAt(++i);if(!(d>=0xdc00&&d<=0xdfff))fail('UTF16');}else if(c>=0xdc00&&c<=0xdfff)fail('UTF16');}return new TextEncoder().encode(s); }
function bytes(b) { if(!(b instanceof Uint8Array))fail('expected Uint8Array'); u32(b.length); return b; }
function limits(l={}) {
 const r={maxBytes:1048576,maxDepth:32,maxNatBytes:16};
 for(const k of Object.keys(r))if(l[k]!==undefined){
  const requested=u32(l[k]);
  if(requested>r[k])fail(`unsupported ${k}: ${requested} exceeds ${r[k]}`);
  r[k]=requested;
 }
 return r;
}
export function createCanonicalCodec(client) {
 const f=client.fn;
 const call=(name,...args)=>{args.forEach(u32);return f['lp_codec_'+name](...args)>>>0;};
 const yes=(name,...args)=>{const n=call(name,...args);if(!n)fail(`C refused ${name}`);return n;};
 function input(b) { bytes(b); const cap=f.lp_in_cap()>>>0;if(b.length>cap && client.reserve(b.length,f.lp_public_cap()>>>0,f.lp_held_cap()>>>0)!==0)fail('reserve'); const p=f.lp_in_buf()>>>0;const h=client.heap();if(!p||p>h.length||b.length>h.length-p)fail('input extent');h.set(b,p); }
 function span(id,field=0,index=0){return output(yes('span',id,field,index));}
 function output(n){const p=call('ptr',n),len=call('len',n);const h=client.heap();if((len&&!p)||p>h.length||len>h.length-p)fail('output extent');const b=h.slice(p,p+len);if(call('ptr',n)!==p||call('len',n)!==len)fail('stale output');return b;}
 function transaction(work){if(client.busy||client.fault)fail('client unavailable');client.busy=true;try{return work();}finally{try{yes('reset');}finally{client.busy=false;}}}
 // Explicit postorder stack: repeated objects are cloned, active-path cycles refuse.
 function build(root,kind,lim=null,emit=true){const stack=[{v:root,k:kind,d:1}],active=new Set();let result=0;
  while(stack.length){const s=stack[stack.length-1];if(!s.enter){if(!s.v||typeof s.v!=='object'||active.has(s.v))fail('invalid AST/cycle');if(s.d>(lim?.maxDepth??512))fail('depth');active.add(s.v);s.enter=true;s.children=[];s.ids=[];s.p=EMPTY;s.q=EMPTY;const v=s.v;
   if(s.k===1){s.tag=C.indexOf(v.tag);if(s.tag<0)fail('Code tag');if(s.tag===11)s.p=magnitude(v.id);if(s.tag===6||s.tag===7)s.children=[[v.a,1],[v.b,1]];else if(s.tag>=8&&s.tag<=10)s.children=[[v.a,1]];}
   else {s.tag=T.indexOf(v.tag);if(s.tag<0)fail('Term tag');if(v.tag==='bool'){if(typeof v.value!=='boolean')fail('bool');s.tag=v.value?2:1;}
    if(v.tag==='nat')s.p=magnitude(v.n);if(v.tag==='int'){let n=integer(v.i);s.tag=n<0n?5:4;s.p=magnitude(n<0n?-n-1n:n);}
    if(v.tag==='string')s.p=text(v.s);if(v.tag==='bytes')s.p=bytes(v.bytes);
    if(['pair','cons'].includes(v.tag))s.children=[[v.a,2],[v.b,2]];
    if(['left','right','some','ctor'].includes(v.tag))s.children=[[v.a,2]];
    if(v.tag==='ctor'){s.p=magnitude(v.id);s.q=magnitude(v.ctorTag);}
    if(v.tag==='handle'){if(!v.h)fail('handle');s.children=[[v.h.outputCode,1]];s.handle=new Uint8Array(102);HF.forEach((k,i)=>{const b=magnitude(v.h[k]);if(b.length>16||b.length>(lim?.maxNatBytes??16))fail('handle width');s.handle.set(b,16*i);s.handle[96+i]=b.length;});}
   }
   if(lim && ((s.k===1&&s.tag===11)||s.k===2&&[3,4,5,16].includes(s.tag)) && Math.max(s.p.length,s.q.length)>lim.maxNatBytes)fail('natural width');
  }
  if(s.ids.length<s.children.length){const [v,k]=s.children[s.ids.length];stack.push({v,k,d:s.d+1});continue;}
  let id=1;if(emit){if(s.handle){input(s.handle);id=yes('handle',s.ids[0],0,102);}else{const b=new Uint8Array(s.p.length+s.q.length);b.set(s.p);b.set(s.q,s.p.length);input(b);id=s.k===1?yes('code',s.tag,s.ids[0]??0,s.ids[1]??0,0,s.p.length):yes('term',s.tag,s.ids[0]??0,s.ids[1]??0,0,s.p.length,s.p.length,s.q.length);}}
  active.delete(s.v);stack.pop();if(stack.length)stack[stack.length-1].ids.push(id);else result=id;
 }return result;}
 function tree(id,kind){let result;const stack=[{id,k:kind,set:v=>{result=v;}}];while(stack.length){const s=stack.pop(),tag=call('get',s.id,1,0),v={tag:(s.k===1?C:T)[tag]};if(!v.tag)fail('C tag');s.set(v);const child=(field,key,k=s.k)=>{const id=call('get',s.id,field,0);if(!id)fail('missing child');stack.push({id,k,set:x=>{v[key]=x;}});};
  if(s.k===1){if(tag===11)v.id=natural(span(s.id));if(tag===6||tag===7){child(2,'a');child(3,'b');}else if(tag>=8&&tag<=10)child(2,'a');}
  else {if(tag===1||tag===2)v.value=tag===2;if(tag===3)v.n=natural(span(s.id));if(tag===4||tag===5){const n=BigInt(natural(span(s.id)));const i=tag===5?-n-1n:n;v.i=i>=BigInt(Number.MIN_SAFE_INTEGER)&&i<=BigInt(Number.MAX_SAFE_INTEGER)?Number(i):i;}
   if(tag===6)v.s=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(span(s.id,2));if(tag===7)v.bytes=span(s.id,2);
   if([8,12].includes(tag)){child(2,'a');child(3,'b');}if([9,10,14,16].includes(tag))child(2,'a');if(tag===16){v.id=natural(span(s.id));v.ctorTag=natural(span(s.id,1));}
   if(tag===15){v.h={};HF.forEach((k,i)=>v.h[k]=natural(span(s.id,3,i)));const id=call('get',s.id,4,0);stack.push({id,k:1,set:x=>{v.h.outputCode=x;}});}
  }
 }return result;}
 return Object.freeze({
 encodeRawFrame(frame){return transaction(()=>{yes('frame',u32(frame.schemaVersion));for(const r of frame.records){const payload=r.payload==null?0:build(r.payload,2);yes('record',u32(r.tag),payload);for(const n of r.numbers)yes('number',u32(n));for(const t of r.texts){const b=text(t);input(b);yes('text',0,b.length);}}return output(yes('raw'));});},
 decodeRawFrame(b){return transaction(()=>{input(b);const root=yes('decode',0,b.length),records=[];for(let i=0,n=call('get',root,6,0);i<n;i++){const id=call('get',root,2,i),r={tag:call('get',id,1,0),numbers:[],texts:[],payload:null};for(let j=0,n=call('get',id,6,0);j<n;j++)r.numbers.push(call('get',id,5,j));for(let j=0,n=call('get',id,7,0);j<n;j++)r.texts.push(new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(span(id,0,j)));const p=call('get',id,4,0);if(p)r.payload=tree(p,2);records.push(r);}return {schemaVersion:call('get',root,1,0),records};});},
 encodeDataPayload({moduleEpoch=0,code,term},l){return transaction(()=>{const lim=limits(l),epoch=magnitude(moduleEpoch);if(epoch.length>lim.maxNatBytes)fail('epoch width');const c=build(code,1,lim),t=build(term,2,lim);input(epoch);const b=output(yes('data',c,t,0,epoch.length));if(b.length>lim.maxBytes)fail('size');return b;});},
 decodeDataPayload(b,l){return transaction(()=>{const lim=limits(l);bytes(b);if(b.length>lim.maxBytes)fail('size');input(b);const id=yes('decode',1,b.length),epoch=span(id);if(epoch.length>lim.maxNatBytes)fail('epoch width');const code=tree(call('get',id,2,0),1),term=tree(call('get',id,3,0),2);build(code,1,lim,false);build(term,2,lim,false);return {moduleEpoch:natural(epoch),code,term};});}
 });
}
