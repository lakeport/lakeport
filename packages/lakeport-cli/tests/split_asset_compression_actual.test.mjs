/** Producer-artifact gate: encoded aliases must decode to the exact pinned bytes. */
import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {createHash} from 'node:crypto';
import {gunzipSync,brotliDecompressSync} from 'node:zlib';
const dist=process.env.LAKEPORT_SPLIT_WASM_DIST;
if(process.env.LAKEPORT_REQUIRE_SPLIT_COMPRESSION==='1')assert(dist,'required emitted split fixture missing');
await test('actual emitted split factory and both Wasm partitions have exact gzip/Brotli variants and manifest sizes',
  {skip:!dist},()=>{
    const manifest=JSON.parse(readFileSync(join(dist,'hydration-manifest.json'),'utf8'));
    const entries=[['factory',manifest.core_chunk,'js'],['primary',manifest.core_chunk,'wasm'],
      ['secondary',manifest.deferred_chunks[0],'wasm']];
    for(const [name,entry,field] of entries){
      const path=join(dist,entry[field]);const raw=readFileSync(path);
      assert.equal(createHash('sha256').update(raw).digest('hex'),entry[field+'_sha256'],name);
      assert.equal(raw.length,entry[field+'_raw_bytes'],name);
      const gzip=readFileSync(path+'.gz'),brotli=readFileSync(path+'.br');
      assert.deepEqual(gunzipSync(gzip),raw,name+' gzip');
      assert.deepEqual(brotliDecompressSync(brotli),raw,name+' Brotli');
      assert.equal(gzip.length,entry[field+'_gzip_bytes'],name+' gzip size');
      assert.equal(brotli.length,entry[field+'_brotli_bytes'],name+' Brotli size');
    }
    assert.deepEqual(readFileSync(join(dist,manifest.core_chunk.js)+'.gz'),readFileSync(join(dist,'wasm/app_lp2.js.gz')));
  });
