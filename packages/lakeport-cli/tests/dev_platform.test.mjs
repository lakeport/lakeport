import {spawn} from 'node:child_process';
import {existsSync,readFileSync,writeFileSync,openSync,unlinkSync,mkdtempSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import assert from 'node:assert/strict';
const dir=mkdtempSync(join(process.env.TMPDIR??tmpdir(),'dev-platform-'));
if(!process.argv[2])throw new Error('usage: node dev_platform.test.mjs <disposable-starter>');
const app=resolve(process.argv[2]),ready=dir+'/web-port',stop=dir+'/web-stop',css=app+'/src/app.css';
for(const p of [ready,stop])if(existsSync(p))unlinkSync(p);
const original=readFileSync(css,'utf8');
const log=openSync(dir+'/web-dev.log','w');
const p=spawn(fileURLToPath(new URL('../bin/lakeport',import.meta.url)),['dev',app,'--platform','web','--host','127.0.0.1','--port','0','--no-mcp','--ready-port-file',ready,'--stop-flag-file',stop],{stdio:['ignore',log,log]});
const pause=ms=>new Promise(r=>setTimeout(r,ms));
const ac=new AbortController();
try{
 for(let i=0;i<1800&&!existsSync(ready);i++){assert.equal(p.exitCode,null,'dev exited early');await pause(200);}
 assert.ok(existsSync(ready),'dev ready');const base='http://127.0.0.1:'+readFileSync(ready,'utf8').trim();
 assert.equal((await fetch(base+'/')).status,200);
 assert.ok((await (await fetch(base+'/bundle.lpcss')).arrayBuffer()).byteLength>24);
 const r=await fetch(base+'/__lakeport_hmr',{signal:ac.signal});const reader=r.body.getReader();
 writeFileSync(css,original.replace('#ffffff','#abcdef'));
 let events='';const timer=setTimeout(()=>ac.abort(),30000);
 try{while(!events.includes('"type":"css"')){const v=await reader.read();if(v.done)break;events+=new TextDecoder().decode(v.value);}}
 finally{clearTimeout(timer);}
 assert.match(events,/"type":"css"/);
 assert.match(await (await fetch(base+'/bundle.css')).text(),/#abcdef/);
 console.log('PASS dev --platform web: ready, HTTP app/lpcss, actual CSS mutation SSE and served stylesheet');
 console.log('Dev evidence: '+dir);
}finally{ac.abort();writeFileSync(css,original);writeFileSync(stop,'stop');await pause(500);if(p.exitCode===null)p.kill('SIGTERM');}
