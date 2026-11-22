import test from 'node:test';
import assert from 'node:assert/strict';
import plugin from '../native/web/media-device.mjs';
const invoke = (m,p={}) => plugin.methods[m](JSON.stringify(p));
const sub = (e,p={}) => {
  const events=[], errors=[];
  const cancel=plugin.events[e](JSON.stringify(p),v=>events.push(JSON.parse(v)),(code,message)=>errors.push({code,message}));
  return {events,errors,cancel};
};
test('strict shape and capabilities never advertise absent APIs', () => {
  assert.throws(()=>plugin.methods['v1.capabilities']('[]'),{code:3});
  const c=JSON.parse(invoke('v1.capabilities'));
  assert.equal(c.version,1); assert(!c.streams.includes('v1.audio'));
  assert.throws(()=>plugin.methods['media.capabilities.v1']('not json'),{code:3});
  assert.throws(()=>plugin.methods['media.capabilities.v1']('{}'),{code:4});
});
test('location passes options, rejects permission, clears exactly once; late callbacks suppressed', () => {
  let ok, bad, cleared=0;
  Object.defineProperty(globalThis,'navigator',{configurable:true,value:{geolocation:{
    watchPosition(a,b,o){ok=a;bad=b;assert.equal(o.enableHighAccuracy,true);return 71;},
    clearWatch(id){assert.equal(id,71);cleared++;}
  }}});
  const s=sub('v1.location',{highAccuracy:true});
  ok({coords:{latitude:1,longitude:2,accuracy:3},timestamp:4});
  assert.deepEqual(s.events,[{latitude:1,longitude:2,accuracy:3,timestamp:4}]);
  bad({code:1,message:'denied'}); assert.equal(s.errors[0].code,2); assert.equal(cleared,1);
  ok({coords:{},timestamp:5});s.cancel();assert.equal(s.events.length,1);assert.equal(cleared,1);
  assert.equal(sub('v1.location',{}).errors[0].code,3);
  delete globalThis.navigator;
});
test('capture disposal before permission grant stops every late track without emitting', async () => {
  let resolve, stopped=0;
  Object.defineProperty(globalThis,'navigator',{configurable:true,value:{mediaDevices:{getUserMedia:()=>new Promise(r=>resolve=r)}}});
  const s=sub('v1.capture',{kind:'microphone'}); s.cancel();
  resolve({getTracks:()=>[{stop(){stopped++;}}]});await new Promise(r=>setImmediate(r));
  assert.equal(stopped,1);assert.equal(s.events.length,0);delete globalThis.navigator;
});
test('capture permission denial is structured; never emits capture success', async () => {
  Object.defineProperty(globalThis,'navigator',{configurable:true,value:{mediaDevices:{getUserMedia:()=>Promise.reject(Object.assign(new Error('denied'),{name:'NotAllowedError'}))}}});
  const s=sub('v1.capture',{kind:'camera'});await new Promise(r=>setImmediate(r));
  assert.equal(s.errors[0].code,2);assert.deepEqual(s.events,[]);delete globalThis.navigator;
});
test('app listener disposal removes registration and suppresses queued callbacks', () => {
  const doc=new EventTarget();doc.visibilityState='visible';globalThis.document=doc;
  const s=sub('v1.appState');doc.visibilityState='hidden';doc.dispatchEvent(new Event('visibilitychange'));
  assert.deepEqual(s.events,[{active:true},{active:false}]);s.cancel();doc.dispatchEvent(new Event('visibilitychange'));
  assert.equal(s.events.length,2);delete globalThis.document;
});
test('audio rejection, end and cancellation release player once', async () => {
  let player;
  globalThis.Audio=class extends EventTarget {
    constructor(){super();player=this;this.stops=0;this.loads=0;this.duration=2;}
    play(){return Promise.resolve();} pause(){this.stops++;} removeAttribute(){} load(){this.loads++;}
  };
  const s=sub('v1.audio',{uri:'data:audio/wav;base64,AA=='});
  player.dispatchEvent(new Event('playing')); player.dispatchEvent(new Event('ended'));s.cancel();
  assert.deepEqual(s.events,[{state:'playing',duration:2},{state:'ended'}]);assert.equal(player.stops,1);assert.equal(player.loads,1);
  assert.equal(sub('v1.audio',{uri:'https://example.org/a.wav'}).errors[0].code,3);
  delete globalThis.Audio;
});
