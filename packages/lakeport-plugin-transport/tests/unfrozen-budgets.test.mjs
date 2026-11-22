import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createTransport, join, fields, bytes64, from64 } from '../native/web/transport.mjs';
const request = bytes => join(['boundary','POST','https://example.test/echo','',bytes64(bytes),'30000','1048576','error','omit']);
for (const size of [63999,64000,64001,65535,65536,65537,131071]) {
  test(`complete buffered and scoped binary/Unicode payload ${size}`, async () => {
    const bytes = Uint8Array.from({length:size}, (_,i) => i%256);
    // Includes NUL, every byte value, and an explicit valid multibyte suffix.
    bytes.set(new TextEncoder().encode('λ🌊'), size-6);
    const plugin = createTransport(async (_url, options) => new Response(options.body, {status:200}));
    const result = fields(await plugin.methods['request.v1'](request(bytes)),4);
    assert.deepEqual(from64(result[3]), bytes);
    let owner;
    const close = plugin.streams['owner.stream.v2']('', raw => owner=JSON.parse(raw), assert.fail);
    assert.ok(owner.maxReadBytes > 65536);
    const opened = JSON.parse(await plugin.methods['open.scoped.stream.v2'](JSON.stringify({schema:'lakeport.http.open/2',ownerEpoch:owner.ownerEpoch,request:request(bytes)})));
    const read = offset => plugin.methods['read.scoped.stream.v2'](JSON.stringify({schema:'lakeport.resource.read/1',ownerEpoch:owner.ownerEpoch,id:opened.resource.id,offset,maxBytes:owner.maxReadBytes})).then(JSON.parse);
    const chunk = await read(0);
    assert.deepEqual(from64(chunk.dataBase64),bytes);
    const eof = await read(size); assert.equal(eof.eof,true); assert.equal(eof.dataBase64,'');
    close();
    await assert.rejects(read(size), e=>e.code===5);
  });
}
test('wire refusal is explicit before fetch; canonical base64 remains strict at large sizes', async () => {
  let calls=0;const p=createTransport(async()=>{calls++;throw Error('unexpected');});
  await assert.rejects(p.methods['request.v1']('x'.repeat(1047553)),e=>e.code===3);
  assert.equal(calls,0);
  assert.throws(()=>from64('AB=='),/noncanonical/);
});
test('explicit header, timer and connection policies at their boundaries', async () => {
  const { request: parse } = await import('../native/web/transport.mjs');
  const raw = (headers,timeout='300000',limit='8388608') => join(['policy','GET','https://example.test/',headers,'',timeout,limit,'error','omit']);
  const headers = n => Array.from({length:n},(_,i)=>join(['X-'+i,'v',''])).join('');
  assert.equal(parse(raw(headers(128))).headers.length,128);
  assert.throws(()=>parse(raw(headers(129))),e=>e.code===3);
  assert.equal(parse(raw(join(['X','v'.repeat(65533),'']))).headers.length,1);
  assert.throws(()=>parse(raw(join(['X','v'.repeat(65534),'']))),e=>e.code===3);
  assert.throws(()=>parse(raw('','300001')),e=>e.code===3);
  assert.throws(()=>parse(raw('','0')),e=>e.code===3);
  assert.throws(()=>parse(raw('','300000','8388609')),e=>e.code===3);
});
