import createBackend from './compiled/backend.js';
import wasm from './compiled/backend.wasm';
import type { Command, Row } from './types';

type Module = { HEAPU8: Uint8Array; _malloc(n: number): number; _free(p: number): void; _hb_init(): number; _hb_begin(): void; _hb_push(p: number, n: number): void; _hb_run(): number; _hb_field(i: number): number; _hb_length(i: number): number };
const encoder = new TextEncoder(), decoder = new TextDecoder();
// Compilation is done at build time. The imported module executes locally in workerd.
const ready: Promise<Module> = createBackend({ locateFile: () => 'harbor-backend-local-only.wasm', wasmBinary: new Uint8Array(0), instantiateWasm(imports: WebAssembly.Imports, receive: (i: WebAssembly.Instance) => void) { const instance = new WebAssembly.Instance(wasm, imports); receive(instance); return instance.exports; } });
// Runtime initialization must occur inside a request. A failed generated initializer is sticky.
let initialized = false;
let initializationFailure: Error | undefined;
async function moduleReady(): Promise<Module> {
  const m: Module = await ready;
  if (initializationFailure) throw initializationFailure;
  if (!initialized) {
    try { if (m._hb_init() !== 1) throw Error('Lean backend initialization failed'); initialized = true; }
    catch (error) { initializationFailure = error instanceof Error ? error : Error(String(error)); throw initializationFailure; }
  }
  return m;
}
export async function evaluate(fields: string[]): Promise<string[]> {
  const m = await moduleReady();
  // No awaits while the instance owns the input/output buffers.
  m._hb_begin();
  for (const field of fields) {
    const bytes = encoder.encode(field), p = m._malloc(bytes.length + 1);
    try { m.HEAPU8.set(bytes, p); m._hb_push(p, bytes.length); } finally { m._free(p); }
  }
  const count = m._hb_run(), out: string[] = [];
  for (let i = 0; i < count; i++) { const p = m._hb_field(i); out.push(decoder.decode(m.HEAPU8.subarray(p, p + m._hb_length(i)))); }
  return out;
}
export type Plan = { effect: string; thread: string; reply: string; preferredId: boolean; tags: string; reuse: boolean };
export type Snapshot = { channel?: Row | null; thread?: Row | null; parent?: Row | null; existing?: Row | null; reply?: Row | null; message?: Row | null };
const str = (v: unknown) => typeof v === 'string' ? v : '';
export async function authorize(c: Command, s: Snapshot): Promise<Plan> {
  const out = await evaluate([c.type, str(c.channelId), str(c.clientMsgId), str(c.authorId), str(c.body), str(c.threadId), str(c.replyTo), str(c.id), str(c.parentId), str(c.title), str(c.emoji), str(c.userId), Array.isArray(c.tags) ? c.tags.filter(t => typeof t === 'string' && !t.includes(',')).join(',') : '',
    s.channel?.kind ?? '', s.thread ? '1' : '0', s.thread?.channel_id ?? '', s.parent ? '1' : '0', s.parent?.thread_id ?? '', s.existing ? '1' : '0', s.existing?.channel_id ?? '', s.existing?.parent_id ?? '', s.reply ? '1' : '0', s.message ? '1' : '0', s.message?.channel_id ?? '', s.message?.id ?? '', str(c.messageId), '', '']);
  if (out[0] !== 'ok') throw Error(out[1] ?? 'Invalid Lean policy result');
  return { effect: out[1], thread: out[2], reply: out[3], preferredId: out[4] === '1', tags: out[5], reuse: out[6] === '1' };
}
export async function policyHealth() { await moduleReady(); return { engine: 'compiled-lean-wasm', abi: 1, fallback: false }; }

export async function capabilities() { return (await evaluate(["capabilities"])).join("\t"); }
