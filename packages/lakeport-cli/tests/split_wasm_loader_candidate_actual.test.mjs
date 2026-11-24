/** Research candidate actual-compiled-Lean gate, not production boot admission.
 * Uses an existing, source-bound dist. No compiler, browser or network provisioning.
 * Run under the resource watchdog with LAKEPORT_REQUIRE_VERIFIED_SPLIT=1 and
 * LAKEPORT_SPLIT_WASM_DIST. The Emscripten JS factory remains explicitly trusted.
 */
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {createHash, webcrypto} from 'node:crypto';
import {createCandidateSplitHook} from './split_wasm_loader_candidate.mjs';
import {instantiateWasmModule} from '../web-runtime/hydration-scheduler.mjs';
import {attachRuntime} from '../web-runtime/runtime-abi.mjs';
import {LakeportSession} from '../web-runtime/boot.mjs';

const dist = process.env.LAKEPORT_SPLIT_WASM_DIST;
if (process.env.LAKEPORT_REQUIRE_VERIFIED_SPLIT === '1') assert(dist, 'LAKEPORT_SPLIT_WASM_DIST is required');
const sha = bytes => createHash('sha256').update(bytes).digest('hex');
await test('[actual Lean Wasm candidate] pinned eager partitions match reference; missing/corrupt secondary settle failure',
  {skip: !dist, timeout: 120000}, async () => {
    const root = resolve(dist), manifestBytes = readFileSync(root + '/hydration-manifest.json');
    const manifest = JSON.parse(manifestBytes);
    const js = readFileSync(root + '/wasm/app_lp2.js');
    assert.equal(sha(js), manifest.core_chunk.js_sha256, 'observed trusted factory bytes match manifest before import');
    const {default: factory} = await import(pathToFileURL(root + '/wasm/app_lp2.js'));
    const config = JSON.parse(readFileSync(root + '/index.html', 'utf8').match(/id="lakeport-config"[^>]*>(.*?)<\/script>/s)[1]);
    config.hmr = false;
    const monolithic = readFileSync(root + '/wasm/app_lp2.wasm');
    assert.equal(sha(monolithic), manifest.core_chunk.monolithic_fallback_sha256);
    const files = new Map([
      ['/hydration-manifest.json', manifestBytes],
      [manifest.core_chunk.wasm, readFileSync(root + manifest.core_chunk.wasm)],
      [manifest.deferred_chunks[0].wasm, readFileSync(root + manifest.deferred_chunks[0].wasm)],
      [manifest.deferred_chunks[0].placeholder_map, readFileSync(root + manifest.deferred_chunks[0].placeholder_map)],
    ]);
    async function transcript(module) {
      const session = new LakeportSession({client: attachRuntime(module), config, keepFrames: true});
      const rows = [];
      try {
        for (const route of [null, '/motion', '/router', '/', '/motion']) {
          const result = route === null ? session.start() : session.navigate(route);
          assert.equal(result.class, 'installed'); assert.equal(session.terminal, null);
          const nodes = session.mirror.roots().flatMap(node => session.mirror.preorder(node.id));
          assert(nodes.length > 0);
          rows.push(structuredClone({message: result.message, nodes}));
        }
        return rows;
      } finally { session.dispose('verified-split-candidate-differential'); }
    }
    const reference = await transcript(await factory({wasmBinary: monolithic, print() {}, printErr() {}}));
    const reports = [];
    for (const mode of ['verified-joint', 'missing-secondary', 'corrupt-secondary']) {
      const requests = [];
      const hook = createCandidateSplitHook({url: '/hydration-manifest.json', sha256: sha(manifestBytes)}, {
        baseUrl: 'https://candidate.invalid/', crypto: webcrypto, logError: false,
        fetch: async url => {
          const path = new URL(url).pathname; requests.push(path);
          assert(files.has(path), 'only the manifest and three admitted split artifacts may be requested');
          if (path === manifest.deferred_chunks[0].wasm && mode === 'missing-secondary') return new Response('missing', {status: 404});
          let bytes = files.get(path);
          if (path === manifest.deferred_chunks[0].wasm && mode === 'corrupt-secondary') {
            bytes = Uint8Array.from(bytes); bytes[bytes.length - 1] ^= 1;
          }
          return new Response(bytes);
        },
      });
      const pending = instantiateWasmModule(factory, {print() {}, printErr() {}}, {streamingHook: hook});
      if (mode === 'verified-joint') {
        const actual = await transcript(await pending);
        assert.deepEqual(actual, reference, 'typed messages and canonical trees match all five reference steps');
        assert.equal(hook.patches, manifest.deferred_chunks[0].placeholder_count);
        assert.equal(hook.placeholderCalls, 0); assert.equal(hook.deliverCount, 1);
        reports.push({mode, state: hook.state, patches: hook.patches, nodes: actual.map(row => row.nodes.length)});
      } else {
        await assert.rejects(pending, mode === 'missing-secondary' ? /fetch failed/ : /digest mismatch/);
        assert.equal(hook.state, 'failed'); assert.equal(hook.deliverCount, 0); assert.equal(hook.placeholderCalls, 0);
        reports.push({mode, state: hook.state, deliverCount: hook.deliverCount});
      }
      assert(!requests.includes('/wasm/app_lp2.wasm'), 'no monolithic fallback');
      assert.equal(new Set(requests).size, requests.length, 'no duplicate artifact fetch');
    }
    console.log(JSON.stringify({status: 'CANDIDATE_VERIFIED_EAGER_SPLIT_DIFFERENTIAL_PASS',
      scope: 'actual retained compiled-Lean Node differential only; not production boot, browser, progressive scheduler or proof admission',
      manifest_sha256: sha(manifestBytes), reports}));
  });
