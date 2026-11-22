import { test } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { setTimeout as delay } from 'node:timers/promises';
import { createTransport, join } from '../native/web/transport.mjs';

const fixture = Buffer.from(Array.from({length:524291}, (_,i) => i % 251));
const server = http.createServer((req,res) => {
  if (req.url === '/headers') { setTimeout(() => res.end('late'),200); return; }
  if (req.url === '/pending') { res.writeHead(200); res.flushHeaders(); setTimeout(() => res.end('late'),200); return; }
  if (req.url === '/drop') { res.writeHead(200); res.flushHeaders(); setTimeout(() => res.destroy(),20); return; }
  res.writeHead(200, {'content-type':'application/octet-stream'});
  let offset = 0;
  const send = () => {
    if (res.destroyed) return;
    if (offset === fixture.length) { res.end(); return; }
    const end = Math.min(offset+8192, fixture.length); res.write(fixture.subarray(offset,end)); offset=end;
    setTimeout(send,1);
  }; send();
});
await new Promise(resolve => server.listen(0,'127.0.0.1',resolve));
const base = `http://127.0.0.1:${server.address().port}`;
const req = (path='/binary', timeout=3000) => join(['owned','GET',base+path,'','',''+timeout,'1048576','error','omit']);
const session = plugin => {
  let info;
  const close = plugin.streams['owner.stream.v2']('', raw => { info=JSON.parse(raw); }, (code,message) => { throw Object.assign(new Error(message),{code}); });
  return { info, close };
};
const open = (plugin, owner, path='/binary', timeout=3000) => plugin.methods['open.scoped.stream.v2'](JSON.stringify({schema:'lakeport.http.open/2', ownerEpoch:owner.info.ownerEpoch, request:req(path,timeout)})).then(JSON.parse);
const read = (plugin, owner, resource, offset=0, maxBytes=24576) => plugin.methods['read.scoped.stream.v2'](JSON.stringify({schema:'lakeport.resource.read/1', ownerEpoch:owner.info.ownerEpoch,id:resource.id,offset,maxBytes})).then(JSON.parse);
const release = (plugin, owner, resource) => plugin.methods['release.scoped.stream.v2'](JSON.stringify({schema:'lakeport.resource.release/1',ownerEpoch:owner.info.ownerEpoch,id:resource.id}));
try {
  await test('real scoped HTTP524291 bytes: descriptor, exact bounded chunks, EOF and distinct v1 namespace', async () => {
    const p=createTransport(), owner=session(p);
    assert.equal(p.methods['capabilities.scoped.stream.v2'](),'http-pull-owned.v2');
    assert.deepEqual(Object.keys(owner.info).sort(),['schema','ownerEpoch','maxHandles','maxReadBytes','maxBufferedBytes'].sort());
    const opened=await open(p,owner), resource=opened.resource;
    assert.equal(opened.status,200); assert.equal(resource.kind,'stream'); assert.equal(resource.byteLength,null);
    assert.equal(resource.ownerEpoch,owner.info.ownerEpoch); assert.equal(resource.mime,'application/octet-stream');
    await assert.rejects(p.methods['read.stream.v1'](join([resource.id,'1'])),e=>e.code===4);
    const parts=[]; let offset=0;
    for (;;) {
      const chunk=await read(p,owner,resource,offset);
      assert.equal(chunk.ownerEpoch,owner.info.ownerEpoch); assert.equal(chunk.id,resource.id); assert.equal(chunk.offset,offset);
      assert.ok(Buffer.byteLength(JSON.stringify(chunk))<60000);
      const bytes=Buffer.from(chunk.dataBase64,'base64'); assert.ok(bytes.length<=24576);
      if(chunk.eof) { assert.equal(bytes.length,0); break; }
      assert.ok(bytes.length>0); parts.push(bytes); offset+=bytes.length;
    }
    assert.deepEqual(Buffer.concat(parts),fixture);
    assert.equal(release(p,owner,resource),'0');
    await assert.rejects(read(p,owner,resource,offset),e=>e.code===4);
    owner.close();
  });
  await test('actual subscription disposal aborts open before headers and pending read; fresh owner rejects stale resource', async () => {
    const p=createTransport(), owner=session(p), opening=open(p,owner,'/headers');
    const cancelled=assert.rejects(opening,e=>e.code===5); owner.close(); owner.close(); await cancelled;
    await assert.rejects(open(p,owner),e=>e.code===5);
    const next=session(p), opened=await open(p,next,'/pending'); assert.notEqual(next.info.ownerEpoch,owner.info.ownerEpoch);
    const pending=read(p,next,opened.resource,0,5), rejected=assert.rejects(pending,e=>e.code===5);
    next.close(); await rejected;
    const fresh=session(p); await assert.rejects(read(p,fresh,opened.resource,0,5),e=>e.code===4); fresh.close();
  });
  await test('one pending read, release idempotence, bad offsets and bounded/strict arguments', async () => {
    const p=createTransport(), owner=session(p), other=session(p), {resource}=await open(p,owner,'/pending');
    await assert.rejects(read(p,other,resource),e=>e.code===4);
    for (const size of [0,262145,true,1.5,'1']) await assert.rejects(read(p,owner,resource,0,size),e=>e.code===3);
    await assert.rejects(read(p,owner,resource,1,1),e=>e.code===3);
    const pending=read(p,owner,resource,0,5), cancelled=assert.rejects(pending,e=>e.code===5);
    await assert.rejects(read(p,owner,resource,0,5),/ONE_PENDING_READ/);
    assert.equal(release(p,owner,resource),'1'); assert.equal(release(p,owner,resource),'0'); await cancelled;
    const input={schema:'lakeport.http.open/2',ownerEpoch:owner.info.ownerEpoch,request:req(),extra:true};
    await assert.rejects(p.methods['open.scoped.stream.v2'](JSON.stringify(input)),e=>e.code===3);
    await assert.rejects(p.methods['open.scoped.stream.v2'](' '.repeat(60001)),e=>e.code===3);
    owner.close(); other.close();
  });
  await test('deadlines/network error retire resource, owner/handle quotas and reuse', async () => {
    const p=createTransport(), owner=session(p), others=[session(p),session(p),session(p)];
    assert.throws(()=>session(p),/OWNER_SESSION_LIMIT/);
    others.forEach(x=>x.close());
    await assert.rejects(open(p,owner,'/headers',20),/TIMEOUT_UNKNOWN_OUTCOME/);
    const idle=await open(p,owner,'/pending',25); await delay(50);
    await assert.rejects(read(p,owner,idle.resource,0,5),/TIMEOUT_UNKNOWN_OUTCOME/);
    const drop=await open(p,owner,'/drop'); await assert.rejects(read(p,owner,drop.resource),/NETWORK_OR_TLS/);
    const resources=[]; for(let i=0;i<4;i++) resources.push((await open(p,owner,'/pending')).resource);
    await assert.rejects(open(p,owner,'/pending'),/OWNER_RESOURCE_LIMIT/);
    resources.forEach(r=>release(p,owner,r)); await delay(0);
    const next=await open(p,owner,'/pending'); release(p,owner,next.resource); owner.close();
  });
  await test('noncooperative fetch: physical open leases remain bounded after owner disposal, late response cancelled', async () => {
    const resolvers=[], signals=[]; let cancelled=0;
    const p=createTransport((_url,options)=>{signals.push(options.signal);return new Promise(resolve=>resolvers.push(resolve));});
    const owner=session(p), pending=[];
    for(let i=0;i<4;i++) pending.push(assert.rejects(open(p,owner),e=>e.code===5));
    owner.close(); await Promise.all(pending); assert.equal(signals.length,4); assert.ok(signals.every(s=>s.aborted));
    const next=session(p); await assert.rejects(open(p,next),/STREAM_CLEANUP_PENDING_LIMIT/); assert.equal(signals.length,4);
    for(const resolve of resolvers) resolve(new Response(new ReadableStream({cancel(){cancelled++;}})));
    await delay(0); assert.equal(cancelled,4);
    // New underlying fetch is now admitted; cancellation still owns its lease.
    const opening=open(p,next); const rejected=assert.rejects(opening,e=>e.code===5);
    assert.equal(signals.length,5); next.close(); await rejected;
    resolvers[4](new Response(new ReadableStream({cancel(){cancelled++;}}))); await delay(0); assert.equal(cancelled,5);
  });
} finally { server.closeAllConnections(); await new Promise(resolve=>server.close(resolve)); }
