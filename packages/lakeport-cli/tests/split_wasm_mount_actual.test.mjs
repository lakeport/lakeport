/** Actual compiled-Lean split execution through production mount(), with a virtual
 * DOM and file-backed fetch. The host import capability verifies the blob bytes
 * then imports the pinned on-disk factory; native browser Blob import is a separate gate.
 */
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {createHash} from 'node:crypto';
import {mount, unmount, listSessions} from '../web-runtime/boot.mjs';
import {loadPage} from '../web-runtime/ssg-prerender.mjs';
const dist = process.env.LAKEPORT_SPLIT_WASM_DIST;
if (process.env.LAKEPORT_REQUIRE_VERIFIED_SPLIT === '1') assert(dist, 'required compiled-Lean dist missing');
const sha = bytes => createHash('sha256').update(bytes).digest('hex');
await test('[actual Lean + virtual DOM] production split mount matches reference and refuses tamper without fallback',
  {skip: !dist, timeout: 120000}, async () => {
    const root = resolve(dist), manifestBytes = readFileSync(root+'/hydration-manifest.json');
    const manifest = JSON.parse(manifestBytes), js = readFileSync(root+manifest.core_chunk.js);
    assert.equal(sha(js), manifest.core_chunk.js_sha256);
    const factory = (await import(pathToFileURL(root+manifest.core_chunk.js))).default;
    const config = JSON.parse(readFileSync(root+'/index.html','utf8').match(/id="lakeport-config"[^>]*>(.*?)<\/script>/s)[1]);
    const emittedDescriptor = config.splitStartup; delete config.splitStartup;
    config.hmr = false; config.manageHistory = false;
    const descriptor = emittedDescriptor ?? {schema:'lakeport-split-startup/1',mode:'verified-eager',initializationChunks:['core','deferred'],progressive:false,url:'/hydration-manifest.json',sha256:sha(manifestBytes)};
    assert.equal(descriptor.sha256,sha(manifestBytes));
    const files = new Map([
      [descriptor.url, manifestBytes], [manifest.core_chunk.js, js],
      ['/wasm/app_lp2.wasm', readFileSync(root+'/wasm/app_lp2.wasm')],
      [manifest.core_chunk.wasm, readFileSync(root+manifest.core_chunk.wasm)],
      [manifest.deferred_chunks[0].wasm, readFileSync(root+manifest.deferred_chunks[0].wasm)],
      [manifest.deferred_chunks[0].placeholder_map, readFileSync(root+manifest.deferred_chunks[0].placeholder_map)],
    ]);
    assert.equal(sha(files.get('/wasm/app_lp2.wasm')), manifest.core_chunk.monolithic_fallback_sha256);
    const snapshot = session => ({state: structuredClone(session.session),
      nodes: structuredClone(session.mirror.roots().flatMap(n => session.mirror.preorder(n.id)))});
    const initialSessionCount = listSessions().length;
    const reports = []; let reference;
    for (const mode of ['reference', 'split', 'missing-secondary', 'corrupt-secondary', 'corrupt-factory', 'corrupt-manifest']) {
      const doc = loadPage('<html><head></head><body><div id="lakeport-root"></div><div id="lakeport-status"></div></body></html>', {url:'https://app.example/'});
      const calls = [], errors = []; let imports = 0;
      const fetchFiles = async url => {
        const path = new URL(url).pathname; calls.push(path);
        assert(files.has(path), 'fetch must use only declared fixture artifacts');
        if (mode === 'missing-secondary' && path === manifest.deferred_chunks[0].wasm) return new Response('missing', {status:404});
        let bytes = files.get(path);
        if ((mode === 'corrupt-secondary' && path === manifest.deferred_chunks[0].wasm) ||
            (mode === 'corrupt-factory' && path === manifest.core_chunk.js) ||
            (mode === 'corrupt-manifest' && path === descriptor.url)) {
          bytes = Uint8Array.from(bytes); bytes[bytes.length-1] ^= 1;
        }
        return new Response(bytes, {headers:{'Content-Type': path.endsWith('.wasm') ? 'application/wasm' : 'application/octet-stream'}});
      };
      const splitOptions = mode === 'reference' ? {wasmFactory:factory, wasmBinaryUrl:'/wasm/app_lp2.wasm'} : {
        splitStartup:descriptor,
        importWasmFactory:async url => {
          imports++;
          assert.deepEqual(new Uint8Array(await (await fetch(url)).arrayBuffer()), new Uint8Array(js));
          return {default:factory};
        },
      };
      const session = await mount({...config,...splitOptions,document:doc,fetch:fetchFiles,
        logError:false,onError:error=>errors.push(error)});
      if (mode === 'reference' || mode === 'split') {
        assert(session, errors.map(e=>e.message).join('\n')); assert.equal(session.terminal,null);
        const rows = [snapshot(session)];
        for (const route of ['/motion','/router','/','/motion']) {
          const result = session.navigate(route); assert.equal(result.class,'installed');
          rows.push({...snapshot(session),message:structuredClone(result.message)});
        }
        if (mode === 'reference') reference = rows;
        else assert.deepEqual(rows,reference,'accepted session, canonical trees and four typed route replies match');
        reports.push({mode,nodes:rows.map(r=>r.nodes.length),imports,requests:calls});
        unmount(doc.getElementById('lakeport-root'));
      } else {
        assert.equal(session,null); assert.equal(errors.length,1);
        assert.equal(doc.getElementById('lakeport-status').getAttribute('data-state'),'error');
        assert.equal(imports,['corrupt-factory','corrupt-manifest'].includes(mode)?0:1);
        reports.push({mode,imports,error:errors[0].message,requests:calls});
      }
      if (mode !== 'reference') assert(!calls.includes('/wasm/app_lp2.wasm'),'no monolithic request');
      assert.equal(listSessions().length,initialSessionCount,'no leaked mounted session');
    }
    console.log(JSON.stringify({status:'ACTUAL_SPLIT_MOUNT_PASS',scope:'Node + virtual DOM; trusted host factory import capability; no browser/progressive claim',reports}));
  });
