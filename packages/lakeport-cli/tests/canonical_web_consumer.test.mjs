import test from 'node:test';
import {actualCodec} from './fixtures/actual-codec.mjs';
import assert from 'node:assert/strict';
import {decodeElementProps,balancedSequence,elementEventToTerm,ELEMENT_EVENTS} from '../web-runtime/element.mjs';
import {CanonicalMirror} from '../web-runtime/view-mirror.mjs';
import {DomRenderer} from '../web-runtime/dom-renderer.mjs';
import {createDocument} from '../web-runtime/ssg-prerender.mjs';
const dto=(content,[label,enabled,presentation]=['',true,['',[],[]]])=>[content,label,enabled,[],null,null,presentation,null,null];
function host(){const document=createDocument(),root=document.createElement('main');document.body.appendChild(root);return {document,root,r:new DomRenderer(root,{document})};}
const create=(id,p)=>({op:{type:'createElement',id,props:decodeElementProps(p)}});
const set=(id,p,valueWrite)=>({op:{type:'setElement',id,props:decodeElementProps(p),valueWrite}});
test('canonical query mirror preserves sparse root order and exact strings without mutable transitions',()=>{
 const data=new Map([[4294967295,{id:4294967295,type:'element',children:[],parent:null,props:dto([6,1,'a\0🦆']),value:'a\0🦆'}],[2,{id:2,type:'text',children:[],parent:null,value:'second'}]]);
 let routers=0; const m=new CanonicalMirror({canonicalNode:id=>data.get(id)??null,canonicalRoots:()=>[4294967295,2],canonicalIds:()=>[2,4294967295],canonicalRouters:()=>{routers++;return [];}});
 m.accepted(1); assert.deepEqual(m.roots().map(n=>n.id),[4294967295,2]);assert.equal(m.get(4294967295).props.content.value,'a\0🦆');assert.equal(m.apply,undefined);assert.equal(m.nodes.set,undefined);assert.throws(()=>{m.get(2).value='bad';});
 assert.deepEqual([...m.routerNodes.values()],[]);assert.equal(routers,1);
 data.set(2,{...data.get(2),value:'updated'});assert.equal(m.get(2).value,'second');m.accepted(2);assert.equal(m.get(2).value,'updated');
});
test('preserve makes zero control writes while full committed props and metadata advance; explicit equal-props write repairs divergence',()=>{
 const {r}=host();const p=dto([2,'initial',null,'before',1]);r.commit([create(7,p)]);const el=r.element(7);let value=el.value,writes=0,defaults=0,texts=0;
 Object.defineProperty(el,'value',{get:()=>value,set:x=>{writes++;value=x;},configurable:true});
 Object.defineProperty(el,'defaultValue',{get:()=>'',set:()=>defaults++,configurable:true});
 Object.defineProperty(el,'textContent',{get:()=>'',set:()=>texts++,configurable:true});
 value='composing';const q=dto([2,'committed','error','after',1],['label',false,['a b',[['--x','1'],['--x','2']],[['owner','user']]]]);
 const creations=r.stats.created;r.commit([set(7,q,[0])]);assert.equal(writes,0);assert.equal(defaults,0);assert.equal(texts,0);assert.equal(r.stats.created,creations);assert.equal(r.element(7),el);assert.equal(value,'composing');assert.equal(el.disabled,true);assert.equal(el.getAttribute('placeholder'),'after');assert.equal(el.getAttribute('class'),'a b');assert.equal(r.node(7).props.content.value,'committed');
 r.commit([set(7,q,[1,'committed'])]);assert.equal(writes,1);assert.equal(value,'committed');
});
test('semantic tags and raw text; incompatible mounts and invalid attributes refuse before mutation',()=>{
 const {r,root}=host();r.commit([create(1,dto([6,1,'Heading'])),{op:{type:'createText',id:2,value:'raw'}}]);assert.equal(r.element(1).tagName,'H1');assert.equal(r.element(2).nodeType,3);assert.equal(root.children.length,1);
 assert.throws(()=>r.commit([set(1,dto([6,2,'changed']),[0])]),/remount/);assert.equal(r.element(1).tagName,'H1');
 for(const name of ['node','bad name','dragging']) assert.throws(()=>r.commit([create(3,dto([0,0],['',true,['',[],[[name,'x']]]]))]),/attribute/);
 assert.equal(r.element(3),null);
});
test('numeric projection keeps ordered duplicate native fields, arbitrary integers, NUL and Unicode',()=>{
 const p=decodeElementProps(dto([5,['v\0🦆',[['x',[2,'123456789012345678901234567890']],['x',[3,'🦆\0']]]]]));
 assert.deepEqual(p.content.properties,[['x',123456789012345678901234567890n],['x','🦆\0']]);
});
test('ten thousand touch contacts use balanced Sequence and all seventeen event kinds remain available',()=>{
 const contact={pointerId:'1',x:'0',y:'0',buttons:'0',pressure:'0',modifiers:{shift:false,control:false,alt:false,meta:false}};
 const term=elementEventToTerm({kind:'touchMove',data:Array(10000).fill(contact)});let count=0,max=0;const stack=[[term.a,0]];while(stack.length){const [t,d]=stack.pop();max=Math.max(max,d);assert.equal(t.id,1);if(t.ctorTag===1)count++;else if(t.ctorTag===2)stack.push([t.a.a,d+1],[t.a.b,d+1]);}assert.equal(count,10000);assert.ok(max<=14);assert.equal(ELEMENT_EVENTS.length,27);assert.equal(balancedSequence([]).ctorTag,0);
});
test('actual standalone Wasm C projection drives canonical queries and DOM with exact root order',async()=>{
 const {execFileSync}=await import('node:child_process');
 const fixture=process.env.LAKEPORT_CANONICAL_FIXTURE;
 assert.ok(fixture,'LAKEPORT_CANONICAL_FIXTURE must name the compiled standalone Wasm fixture');
 const [packet,text,group,roots,ids,routers]=execFileSync(process.execPath,[fixture],{encoding:'utf8'}).trim().split('\n').map(JSON.parse);
 const nodes=new Map([[text.id,text],[group.id,group]]);
 const client={canonicalNode:id=>nodes.get(id)??null,canonicalRoots:()=>roots,canonicalIds:()=>ids,canonicalRouters:()=>routers};
 const mirror=new CanonicalMirror(client);mirror.accepted(packet.header.generation);
 assert.deepEqual(mirror.roots().map(n=>n.id),[17,4000000000]);assert.equal(text.value,'a\0b😀');
 const {buildMountCommit}=await import('../web-runtime/boot.mjs');const {r,root}=host();r.commit(buildMountCommit(mirror).applied);
 assert.equal(root.childNodes[0].nodeType,3);assert.equal(root.childNodes[0].textContent,'a\0b😀');assert.equal(r.element(4000000000).nodeType,1);
});
test('hydration adopts semantic controls, keeps pre-hydration edits and selection, updates presentation',()=>{
 const {r,root,document}=host();root.setAttribute('data-lp-ssg-route','/docs?q=🦆#part');
 const el=document.createElement('textarea');el.setAttribute('data-node','3');el.textContent='old';el.value='typed';root.appendChild(el);el.focus();el.setSelectionRange(1,3);
 const p=dto([2,'committed',null,'hint',1],['Search',true,['hydrated',[],[]]]);
 const result=r.commit([create(3,p),{op:{type:'place',id:3,parent:null,index:0}}]);
 assert.equal(r.element(3),el);assert.equal(el.value,'typed');assert.equal(el.selectionStart,1);assert.equal(el.selectionEnd,3);assert.deepEqual(result.preHydrationEdits,[{id:3,value:'typed'}]);assert.equal(el.getAttribute('class'),'hydrated');assert.equal(el.getAttribute('placeholder'),'hint');
});
test('all seventeen DOM event bindings remain live and authored data cannot redirect event identity',async()=>{
 const {createEvent}=await import('../web-runtime/ssg-prerender.mjs');const {document,root}=host();const received=[];const r=new DomRenderer(root,{document,onElementEvent:(...e)=>received.push(e)});
 const p=dto([0,0]);p[3]=ELEMENT_EVENTS.map((_,i)=>i);r.commit([create(5,p)]);const el=r.element(5);
 const mapping={click:'click',pointerDown:'pointerdown',pointerMove:'pointermove',pointerUp:'pointerup',pointerCancel:'pointercancel',keyDown:'keydown',keyUp:'keyup',focus:'focus',blur:'blur',scroll:'scroll',touchStart:'touchstart',touchMove:'touchmove',touchEnd:'touchend',touchCancel:'touchcancel',pan:'lakeport:pan',pinch:'lakeport:pinch',swipe:'lakeport:swipe',pointerEnter:'pointerenter',pointerLeave:'pointerleave',wheel:'wheel',doubleClick:'dblclick',contextMenu:'contextmenu',longPress:'lakeport:longpress',beforeInput:'beforeinput'};
 for(const [kind,type] of Object.entries(mapping))el.dispatchEvent(createEvent(type,{key:'a',code:'KeyA',clientX:0,clientY:0,deltaX:0,deltaY:12,deltaZ:0,deltaMode:0,inputType:'insertText',data:'x',changedTouches:[],detail:{x:0,y:0,deltaX:0,deltaY:0,scale:1}}));
 for(const [type,pointerId,clientX] of [['pointerdown',1,0],['pointerdown',2,10],['pointermove',2,20],['pointerup',2,30]]) el.dispatchEvent(createEvent(type,{pointerId,clientX,clientY:0}));
 const genericKinds=ELEMENT_EVENTS.filter(k=>!['change','submit','close'].includes(k));
 for(const kind of genericKinds) assert.ok(received.some(x=>x[1]===kind),kind);assert.ok(received.every(x=>x[0]===5));
});
test('keyed reorder retains control identity and selection; explicit remount creates a new semantic control',()=>{
 const {r}=host();const p=dto([2,'x',null,'',0]);r.commit([create(1,p),create(2,dto([0,0]))]);const el=r.element(1);el.focus();el.setSelectionRange(0,1);
 r.commit([{op:{type:'place',id:1,parent:2,index:0}}]);assert.equal(r.element(1),el);assert.equal(el.selectionEnd,1);
 r.commit([{op:{type:'remove',id:1}},create(1,dto([2,'new',null,'',1]))]);assert.notEqual(r.element(1),el);assert.equal(r.element(1).tagName,'TEXTAREA');assert.equal(r.node(1).composing,false);
});
test('native hooks receive ordered properties and dispose on removal; FLIP uses only incremental typed participants',()=>{
 const {r,root}=host();const hooks=[];r.nativeViews={get:()=>({mount:(el,p)=>hooks.push(['mount',p]),dispose:()=>hooks.push(['dispose'])})};
 r.commit([create(1,dto([5,['card',[['x',[3,'a']],['x',[3,'b']]]]]))]);assert.deepEqual(hooks[0],['mount',[['x','a'],['x','b']]]);r.commit([{op:{type:'remove',id:1}}]);assert.deepEqual(hooks.at(-1),['dispose']);
 root.querySelectorAll=()=>{throw Error('unexpected scan');};const p=dto([0,0]);p[5]=['card','100',0];r.commit([create(2,p)]);let left=10;const animations=[];r.element(2).getBoundingClientRect=()=>({left,top:0,width:10,height:10});r.element(2).animate=(...args)=>animations.push(args);
 const q=dto([0,0],['updated',true,['',[],[]]]);q[5]=p[5];const original=r.element(2).getBoundingClientRect;r.element(2).getBoundingClientRect=()=>{const result=original();left=20;return result;};r.commit([set(2,q,[0])]);assert.equal(animations.length,1);assert.equal(r.flipNodes.size,1);
 const noflip=dto([0,0]);r.commit([set(2,noflip,[0])]);assert.equal(r.flipNodes.size,0);
});
test('boot publishes only after canonical installation and records C/DOM distinction on platform refusal',async()=>{
 const {LakeportSession}=await import('../web-runtime/boot.mjs');const {LIFECYCLE}=await import('../web-runtime/runtime-abi.mjs');
 const p=dto([0,0],['',true,['',[],[['bad name','x']]]]);let calls=0;
 const client={codec:actualCodec(),init:()=>({ok:true}),dispatch:()=>({class:'installed',token:1,publicBytes:new Uint8Array([0])}),acceptCanonical:token=>{calls++;assert.equal(token,1);return {status:'installed',header:{generation:9,hostDeliveryCommit:1,nextTransportSeq:1,phase:'idle',readiness:'acceptExternal',outcome:'committed'},ops:[{type:'createElement',id:1,props:p}],presented:[],snapshot:null};},lifecycle:()=>LIFECYCLE.DISPOSED,canonicalNode:()=>null,canonicalRoots:()=>[],canonicalIds:()=>[],canonicalRouters:()=>[]};
 const {root,document}=host();const s=new LakeportSession({client,container:root,document});const result=s.start();assert.equal(result.class,'hostInvariant');assert.equal(result.kind,'dom');assert.equal(calls,1);assert.equal(s.session.generation,0);assert.equal(s.canonicalDomFailure.canonicalGeneration,9);assert.equal(root.childNodes.length,0);assert.equal(s.stats.commands,0);
});
