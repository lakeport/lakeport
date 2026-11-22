import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import createBackend from '../src/compiled/backend.js';
const dir = new URL('../src/compiled/', import.meta.url);
const bytes = await readFile(new URL('backend.wasm', dir));
const wasm = await WebAssembly.compile(bytes);
const m = await createBackend({ instantiateWasm(imports, receive) { const i = new WebAssembly.Instance(wasm, imports); receive(i); return i.exports; } });
assert.equal(m._hb_init(), 1);
function evaluate(fields) {
  m._hb_begin();
  for (const f of fields) { const b = new TextEncoder().encode(f), p = m._malloc(b.length + 1); m.HEAPU8.set(b, p); m._hb_push(p, b.length); m._free(p); }
  const count = m._hb_run(), out = [];
  for (let i = 0; i < count; i++) { const p = m._hb_field(i); out.push(new TextDecoder().decode(m.HEAPU8.subarray(p, p + m._hb_length(i)))); }
  return out;
}
const base = { 0: 'send', 1: 'general', 2: 'client-1', 3: 'walter', 4: 'hello', 13: 'text' };
const fields = (changes = {}) => Array.from({ length: 28 }, (_, i) => ({ ...base, ...changes })[i] ?? '');
const ok = changes => assert.equal(evaluate(fields(changes))[0], 'ok');
const deny = (changes, error) => assert.deepEqual(evaluate(fields(changes)), ['error', error]);
test('build receipt binds the actual Wasm bytes', async () => {
  const receipt = JSON.parse(await readFile(new URL('receipt.json', dir)));
  assert.equal(receipt.wasmSha256, createHash('sha256').update(bytes).digest('hex'));
  assert.equal(receipt.policyExecution, 'compiled Lean Wasm; no JS or remote fallback');
  const hash = data => createHash('sha256').update(data).digest('hex');
  for (const source of receipt.sources) assert.equal(hash(await readFile(source.path)), source.sha256, source.module + ' has stale compiled policy');
  assert.equal(hash(await readFile(new URL('../../backend/abi.c', import.meta.url))), receipt.abiSha256);
  assert.equal(hash(await readFile(new URL('../../backend/Harbor/Audit.lean', import.meta.url))), receipt.checker.auditSourceSha256);
  assert.equal(receipt.checker.exitCode, 0);
  assert.ok(!receipt.checker.axiomAudit.includes('sorryAx'));
});
test('shared protocol inventory executes in compiled Lean', () => assert.deepEqual(evaluate(['capabilities']), ['CAPS', '1', 'lp1,lp1v2', 'threads,forum,reactions,pins,solved,typing']));
test('send productive allow/deny witnesses, Unicode and bounded bodies', () => {
  ok(); deny({ 4: ' \t\n' }, 'Missing body'); deny({ 4: 'x'.repeat(8001) }, 'Message too large');
  ok({ 4: '😀'.repeat(4000) }); deny({ 4: '😀'.repeat(4001) }, 'Message too large');
  deny({ 13: 'voice' }, 'Voice channels have no timeline'); deny({ 13: 'forum' }, 'Start forum posts with POST_NEW');
  deny({ 5: 'thread', 14: '0' }, 'Unknown thread'); deny({ 5: 'thread', 14: '1', 15: 'other' }, 'Unknown thread');
  ok({ 5: 'thread', 14: '1', 15: 'general' });
  assert.equal(evaluate(fields({ 6: 'missing' }))[3], '');
  assert.equal(evaluate(fields({ 6: 'reply', 21: '1' }))[3], 'reply');
  assert.equal(evaluate(fields({ 2: 'unsafe id' }))[4], '0');
  assert.equal(evaluate(fields())[4], '1');
});
test('thread plans require root parent, same channel identity and a text-like channel', () => {
  const c = { 0: 'thread_new', 7: 't1', 8: 'root', 9: 'title', 16: '1' }; ok(c);
  deny({ ...c, 13: 'forum' }, 'Threads live in text channels'); deny({ ...c, 17: 'nested' }, 'Unknown parent message');
  deny({ ...c, 18: '1', 19: 'elsewhere', 20: 'root' }, 'Thread id in use');
  assert.equal(evaluate(fields({ ...c, 18: '1', 19: 'general', 20: 'root' }))[6], '1');
});
test('posts normalize allowed tags, enforce forum and finish identity', () => {
  const c = { 0: 'post_new', 7: 'p1', 9: 'title', 13: 'forum', 12: 'proof,evil,perf,proof' }; ok(c);
  assert.equal(evaluate(fields(c))[5], 'proof,perf'); deny({ ...c, 13: 'text' }, 'Posts live in forum channels');
  deny({ 0: 'post_finish', 18: '1', 20: 'old', 24: 'new' }, 'Thread id in use');
});
test('reaction, pin and solved plans reject unknown/cross-channel facts', () => {
  for (const kind of ['toggle_react', 'toggle_pin']) {
    const c = { 0: kind, 10: 'fire', 11: 'walter', 22: '1', 23: 'general' }; ok(c);
    deny({ ...c, 23: 'other' }, 'Unknown message'); deny({ ...c, 22: '0' }, 'Unknown message');
  }
  deny({ 0: 'toggle_react', 10: 'FIRE', 11: 'walter' }, 'Invalid reaction');
  ok({ 0: 'toggle_solved', 14: '1', 15: 'general' }); deny({ 0: 'toggle_solved', 14: '1', 15: 'other' }, 'Unknown thread');
  deny({ 0: 'unsupported' }, 'Unsupported command unsupported');
  assert.deepEqual(evaluate([]), ['error', 'Invalid policy ABI arity']);
});
