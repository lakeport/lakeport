// Concrete Harbor Chat attachment routes on real local workerd/R2 and compiled Lean.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { createServer } from 'node:net';
import { setTimeout as delay } from 'node:timers/promises';
import { createTransport, join, fields, bytes64, from64 } from '../../../../packages/lakeport-plugin-transport/native/web/transport.mjs';
const task = '/home/ubuntu/.cache/lakeport/tasks/transport-20261115/worker';
test('chat attachment storage: real upload/download, idempotency, errors, restart and disabled capability', {timeout:120000}, async t => {
  await mkdir(task+'/tmp',{recursive:true});
  const net=createServer(); await new Promise(r=>net.listen(0,'127.0.0.1',r)); const port=net.address().port; await new Promise(r=>net.close(r));
  const state=task+'/state-'+Date.now(); let child; let logs='';
  const base=`http://127.0.0.1:${port}`;
  async function start(enabled) {
    child=spawn(process.execPath,['node_modules/wrangler/bin/wrangler.js','dev','--local','--ip','127.0.0.1','--port',String(port),'--persist-to',state,'--var',`ATTACHMENTS_V1:${enabled?'enabled':'disabled'}`,'--show-interactive-dev-session=false'],{detached:true,env:{...process.env,TMPDIR:task+'/tmp',WRANGLER_SEND_METRICS:'false',CI:'1'},stdio:['ignore','pipe','pipe']});
    child.stdout.on('data',b=>logs+=b);child.stderr.on('data',b=>logs+=b);
    for(let i=0;i<200;i++) {
      if(child.exitCode!==null)throw Error('worker exited: '+logs);
      try { const r=await fetch(base+'/api/attachments/v1/capabilities');if([200,503].includes(r.status))return; }catch{}
      await delay(100);
    }
    throw Error('worker readiness: '+logs);
  }
  async function stop() {
    if(!child)return;const p=child; child=null;
    const ended=new Promise(r=>p.once('exit',r));
    try {process.kill(-p.pid,'SIGTERM');}catch{}
    await Promise.race([ended,delay(3000)]);
    try {process.kill(-p.pid,'SIGKILL');}catch{}
  }
  t.after(async()=>{await stop();await writeFile(task+'/worker.log',logs);});
  await start(true);
  const transport=createTransport(); let serial=0;
  const req=async(method,path,body=new Uint8Array(),headers='')=>fields(await transport.methods['request.v1'](join(['chat-'+(++serial),method,base+path,headers,bytes64(body),'5000','8388608','error','omit'])),4);
  assert.equal(new TextDecoder().decode(from64((await req('GET','/api/attachments/v1/capabilities'))[3])),'harbor-attachments.v1');
  const png=new Uint8Array(await readFile('../assets/avatars/walter.png'));
  const id='draft-native-photo-1';const path='/api/attachments/v1/'+id;
  const packHeaders=join(['Content-Type','image/png','X-Harbor-Filename',bytes64(new TextEncoder().encode('Walter.png')),'']);
  const put=await req('PUT',path,png,packHeaders); assert.equal(put[0],'201');assert.equal(new TextDecoder().decode(from64(put[3])),id);
  const get=await req('GET',path);assert.equal(get[0],'200');assert.deepEqual(from64(get[3]),png);
  assert.equal((await req('PUT',path,png,packHeaders))[0],'200');
  assert.equal((await req('PUT',path,new Uint8Array([0,1,2]),packHeaders))[0],'409');
  assert.equal((await req('GET','/api/attachments/v1/missing-file'))[0],'404');
  assert.equal((await req('PUT','/api/attachments/v1/bad-name',png,join(['Content-Type','bad type',''])))[0],'400');
  assert.equal((await req('PUT','/api/attachments/v1/oversize',new Uint8Array(32769),packHeaders))[0],'413');
  await stop();await start(true);
  assert.deepEqual(from64((await req('GET',path))[3]),png);
  await stop();await start(false);
  assert.equal((await req('GET','/api/attachments/v1/capabilities'))[0],'503');
  assert.equal((await req('PUT',path,png,packHeaders))[0],'503');
});
