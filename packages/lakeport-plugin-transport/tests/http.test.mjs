import { test } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { createTransport, join, pack, fields, bytes64, from64 } from '../native/web/transport.mjs';
const bytes = Uint8Array.from({length:256},(_,i)=>i);
const server = http.createServer(async (req,res) => {
  if (req.url === '/slow') { setTimeout(()=>res.end('late'), 300); return; }
  if (req.url === '/redirect') { res.writeHead(302, {location:'/binary'}).end(); return; }
  if (req.url === '/large') { res.end(Buffer.alloc(2048)); return; }
  if (req.url === '/drop') { req.socket.destroy(); return; }
  if (req.url === '/echo') { const chunks=[]; for await(const c of req) chunks.push(c); res.end(Buffer.concat(chunks)); return; }
  res.writeHead(418, {'content-type':'application/octet-stream','x-test':'yes'}).end(bytes);
});
await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
const base = `http://127.0.0.1:${server.address().port}`;
const plugin = createTransport();
const request = (id, path, options={}) => join([id, options.method||'GET',base+path, options.headers||'',options.body||'',String(options.timeout||2000),String(options.limit||4096),options.redirect||'error','omit']);
try {
  await test('real HTTP octets/non-2xx and response headers', async()=>{
    const [status,url,headers,body] = fields(await plugin.methods['request.v1'](request('a','/binary')),4);
    assert.equal(status,'418'); assert.equal(url,base+'/binary'); assert.match(headers,/x-test/); assert.deepEqual(from64(body),bytes);
  });
  await test('binary POST and HEAD',async()=>{
    const r=fields(await plugin.methods['request.v1'](request('b','/echo',{method:'POST',body:bytes64(bytes)})),4);
    assert.deepEqual(from64(r[3]),bytes);
    assert.equal(fields(await plugin.methods['request.v1'](request('c','/binary',{method:'HEAD'})),4)[3],'');
  });
  await test('redirect policy',async()=>{
    await assert.rejects(plugin.methods['request.v1'](request('d','/redirect')));
    assert.equal(fields(await plugin.methods['request.v1'](request('e','/redirect',{redirect:'follow'})),4)[0],'418');
  });
  await test('bounded response/network failure/deadline',async()=>{
    await assert.rejects(plugin.methods['request.v1'](request('f','/large',{limit:1024})),/RESPONSE_LIMIT/);
    await assert.rejects(plugin.methods['request.v1'](request('g','/drop')),/NETWORK_OR_TLS/);
    await assert.rejects(plugin.methods['request.v1'](request('h','/slow',{timeout:30})),/TIMEOUT_UNKNOWN_OUTCOME/);
  });
  await test('cancel and duplicate id do not replace active operation',async()=>{
    const pending=plugin.methods['request.v1'](request('i','/slow'));
    const rejected=assert.rejects(pending,e=>e.code===5);
    await assert.rejects(plugin.methods['request.v1'](request('i','/binary')),e=>e.code===3);
    assert.equal(plugin.methods['cancel.v1']('i'),'1'); await rejected;
    assert.equal(plugin.methods['cancel.v1']('i'),'0');
  });
  await test('malformed/credential headers/noncanonical binary/old method',async()=>{
    await assert.rejects(plugin.methods['request.v1'](request('j','/echo',{body:'Zh==',method:'POST'})),e=>e.code===3);
    await assert.rejects(plugin.methods['request.v1'](request('k','/echo',{headers:pack('Cookie',pack('x=y',''))})),e=>e.code===4);
    assert.equal(plugin.methods['request.v0'],undefined);
  });
} finally { server.closeAllConnections(); await new Promise(resolve=>server.close(resolve)); }
