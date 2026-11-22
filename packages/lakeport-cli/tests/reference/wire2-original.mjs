/** HISTORICAL TEST ORACLE ONLY. Independent codec reference; never production wire acceptance. */
import { elementEventToTerm } from './element.mjs';
/**
 * Request construction, generic LPDT values and diagnostic/test helpers for
 * glue ABI5 / structural Raw v2 / semantic schema3.
 *
 * Production reply/held decoding, binding and mirror installation use the
 * shared canonical C host through RuntimeClient. This module still contains
 * separate JavaScript Raw/DataCodec construction and generic payload decoding;
 * their consolidation remains an open item in implementation plan214. Recorded
 * vectors are conformance tests, never a kernel proof of this JavaScript.
 */

export const RAW_MAGIC = 0x5452504c; // "LPRT" little-endian
export const FRAME_VERSION = 2;
export const SCHEMA_VERSION = 3;
export const RAW_MAX_BYTES = 2 ** 31 - 1;
export const REJECTX_BYTES = 56;
export const DATA_MAGIC = 0x5444504c; // "LPDT"
export const DATA_GRAMMAR_VERSION = 1;

export const TAG = Object.freeze({
  capture: 0x2400, ack: 0x2401, presentationFailed: 0x2402, recoverHostInvariant: 0x2403,
  elementCapture: 0x2408, named: 0x2404, drain: 0x2405, retire: 0x2406, initialize: 0x2407,
  rejectX: 0x2500,
  header: 0x2600, createText: 0x2610, createButton: 0x2611, createInput: 0x2612, createGroup: 0x2613,
  remove: 0x2614, place: 0x2615, setText: 0x2616, setButton: 0x2617, setInputMetadata: 0x2618,
  setValue: 0x2619, createElement: 0x261a, setElement: 0x261b, presented: 0x2620, metadata: 0x2630, appInfo: 0x2640,
  snapshotHeader: 0x2700, snapshotImage: 0x2701,
});

const NS = Object.freeze({
  raw: 'Lakeport.Web.Wire.Raw', pack: 'Lakeport.Web.Wire2.Pack', req: 'Lakeport.Web.Wire2.Request2',
  reply: 'Lakeport.Web.Wire2.Reply2', snap: 'Lakeport.Web.Wire2.Snapshot',
  reject: 'Lakeport.Web.Wire2.Reject', rejectX: 'Lakeport.Web.Wire2.RejectX',
  data: 'Lakeport.DataCodec', signals: 'Lakeport.Signals',
});

/** Typed decode/encode failure. `lean` is the Lean `repr` of the corresponding Lean error value. */
export class Wire2Error extends Error {
  constructor(layer, code, lean) {
    super(`${layer}: ${code}`);
    this.name = 'Wire2Error';
    this.layer = layer;
    this.code = code;
    this.lean = lean ?? code;
  }
}
const rawErr = code => new Wire2Error('raw', code, `${NS.raw}.Error.${code}`);
const packErr = code => new Wire2Error('pack', code, `${NS.pack}.Error.${code}`);
const dataErr = code => new Wire2Error('data', code, `${NS.data}.Error.${code}`);
function wrap(layer, ns, inner) {
  // Lean `Error.raw (Lakeport.Web.Wire.Raw.Error.truncated)` style nesting.
  const ctor = inner.layer === 'raw' ? 'raw' : inner.layer === 'pack' ? 'pack' : 'code';
  return new Wire2Error(layer, `${ctor}.${inner.code}`, `${ns}.Error.${ctor} (${inner.lean})`);
}
function rethrow(layer, ns, fn) {
  try { return fn(); } catch (e) {
    if (e instanceof Wire2Error && e.layer !== layer) throw wrap(layer, ns, e);
    throw e;
  }
}

/* ------------------------------------------------------------------------------------------- */
/* Small helpers                                                                                */
/* ------------------------------------------------------------------------------------------- */

const MAX_U32 = 0xffffffff;
export function isU32(n) { return typeof n === 'number' && Number.isInteger(n) && n >= 0 && n <= MAX_U32; }
function u32(n, what) {
  if (!isU32(n)) throw new Wire2Error('encode', 'notU32', `${what} is not a UInt32: ${String(n)}`);
  return n;
}
const enc = new TextEncoder();
const dec = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true });
export function utf8(s) {
  if (typeof s !== 'string') throw new Wire2Error('encode', 'notString', 'text is not a string');
  if (!s.isWellFormed()) throw new Wire2Error('encode', 'malformedUTF16', 'lone surrogate in text');
  return enc.encode(s);
}
function parseUtf8(bytes) {
  try { return dec.decode(bytes); } catch { return null; }
}
export function toHex(bytes) {
  let s = '';
  for (const b of bytes) s += b.toString(16).padStart(2, '0');
  return s;
}
export function fromHex(hex) {
  if (typeof hex !== 'string' || hex.length % 2 !== 0 || /[^0-9a-f]/i.test(hex))
    throw new Wire2Error('hex', 'malformed', 'malformed hex');
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(hex.slice(2 * i, 2 * i + 2), 16);
  return out;
}
export function bytesEqual(a, b) {
  if (a.length !== b.length) return false;
  for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return false;
  return true;
}

class Writer {
  constructor() { this.parts = []; this.length = 0; }
  u8(b) { this.parts.push(Uint8Array.of(b)); this.length += 1; }
  u32(n) {
    const b = new Uint8Array(4);
    new DataView(b.buffer).setUint32(0, n >>> 0, true);
    this.parts.push(b); this.length += 4;
  }
  bytes(bs) { this.parts.push(Uint8Array.from(bs)); this.length += bs.length; }
  finish() {
    const out = new Uint8Array(this.length);
    let o = 0;
    for (const p of this.parts) { out.set(p, o); o += p.length; }
    return out;
  }
}
function read32(bytes, off) {
  return (bytes[off] | (bytes[off + 1] << 8) | (bytes[off + 2] << 16) | (bytes[off + 3] << 24)) >>> 0;
}

/* ------------------------------------------------------------------------------------------- */
/* Raw frame (Wire/Raw.lean)                                                                    */
/* ------------------------------------------------------------------------------------------- */

/** Raw.encodeBody: magic, frameVersion, schemaVersion, record count, records. */
export function encodeRawFrame({ schemaVersion, records }) {
  const w = new Writer();
  w.u32(RAW_MAGIC); w.u32(FRAME_VERSION); w.u32(u32(schemaVersion, 'schemaVersion'));
  w.u32(records.length);
  for (const r of records) {
    w.u32(u32(r.tag, 'tag'));
    w.u32(r.numbers.length);
    for (const n of r.numbers) w.u32(u32(n, 'number'));
    w.u32(r.texts.length);
    for (const t of r.texts) { const b = utf8(t); w.u32(b.length); w.bytes(b); }
    if (r.payload == null) w.u32(0);
    else { const value = encodeValueTerm(r.payload); w.u32(1); w.u32(value.length); w.bytes(value); }
  }
  if (w.length > RAW_MAX_BYTES) throw rawErr('tooLarge');
  return w.finish();
}

/** Raw.decodeCount with the exact error precedence of the Lean decoder. */
export function decodeRawFrame(bytes) {
  if (!(bytes instanceof Uint8Array)) throw new TypeError('decodeRawFrame expects a Uint8Array');
  const n = bytes.length;
  if (n > RAW_MAX_BYTES) throw rawErr('tooLarge');
  if (n < 4) throw rawErr('truncated');
  if (read32(bytes, 0) !== RAW_MAGIC) throw rawErr('badMagic');
  if (n < 8) throw rawErr('truncated');
  if (read32(bytes, 4) !== FRAME_VERSION) throw rawErr('badVersion');
  if (n < 16) throw rawErr('truncated');
  const schemaVersion = read32(bytes, 8);
  const nRecords = read32(bytes, 12);
  let off = 16;
  if (nRecords * 16 > n - off) throw rawErr('impossibleCount');
  const records = [];
  for (let i = 0; i < nRecords; i++) {
    if (n - off < 4) throw rawErr('truncated');
    const tag = read32(bytes, off); off += 4;
    if (n - off < 4) throw rawErr('truncated');
    const nNum = read32(bytes, off); off += 4;
    if (nNum * 4 + 4 > n - off) throw rawErr('impossibleCount');
    const numbers = [];
    for (let k = 0; k < nNum; k++) { numbers.push(read32(bytes, off)); off += 4; }
    const nText = read32(bytes, off); off += 4;
    if (nText * 4 > n - off) throw rawErr('impossibleCount');
    const texts = [];
    for (let k = 0; k < nText; k++) {
      if (n - off < 4) throw rawErr('truncated');
      const len = read32(bytes, off); off += 4;
      if (len > n - off) throw rawErr('truncated');
      const s = parseUtf8(bytes.subarray(off, off + len));
      if (s === null) throw rawErr('malformedUTF8');
      texts.push(s); off += len;
    }
    if (n - off < 4) throw rawErr('truncated');
    const flag = read32(bytes, off); off += 4;
    let payload = null;
    if (flag === 1) {
      if (n - off < 4) throw rawErr('truncated');
      const length = read32(bytes, off); off += 4;
      if (length > n - off) throw rawErr('truncated');
      payload = decodeValueTerm(bytes.subarray(off, off + length)); off += length;
    } else if (flag !== 0) throw rawErr('invalidPayload');
    records.push({ tag, numbers, texts, payload });
  }
  if (off !== n) throw rawErr('trailingBytes');
  return { schemaVersion, records };
}

/* ------------------------------------------------------------------------------------------- */
/* Pack (Wire2/Pack.lean)                                                                       */
/* ------------------------------------------------------------------------------------------- */

export function packWordCount(n) { return Math.floor((n + 3) / 4); }
export function encodePack(bytes) {
  if (bytes.length >= 2 ** 32) throw packErr('outOfRange');
  const words = [];
  for (let i = 0; i < bytes.length; i += 4)
    words.push(((bytes[i] ?? 0) | ((bytes[i + 1] ?? 0) << 8) | ((bytes[i + 2] ?? 0) << 16) |
      ((bytes[i + 3] ?? 0) << 24)) >>> 0);
  return { byteLength: bytes.length, words };
}
export function decodePack({ byteLength, words }) {
  if (words.length !== packWordCount(byteLength)) throw packErr('wrongCount');
  const all = new Uint8Array(words.length * 4);
  const dv = new DataView(all.buffer);
  words.forEach((w, i) => dv.setUint32(4 * i, w, true));
  for (let i = byteLength; i < all.length; i++) if (all[i] !== 0) throw packErr('nonzeroPadding');
  return all.slice(0, byteLength);
}

/* ------------------------------------------------------------------------------------------- */
/* Request2 (Wire2/Request2.lean)                                                               */
/* ------------------------------------------------------------------------------------------- */

export const EVENT_KINDS = Object.freeze(['click', 'input', 'compositionStart', 'compositionUpdate', 'compositionEnd']);
export const ORIGINS = Object.freeze(['captured', 'resync']);
const reqErr = code => new Wire2Error('Request2', code, `${NS.req}.Error.${code}`);

function epochWords(e) {
  if (!e || typeof e !== 'object') throw new Wire2Error('encode', 'epoch', 'missing host epoch');
  return [u32(e.owner, 'epoch.owner'), u32(e.lifetime, 'epoch.lifetime'), u32(e.reload, 'epoch.reload')];
}

/** Request2.record */
export function request2Record({ epoch, transportSeq, payload }) {
  const h = [...epochWords(epoch), u32(transportSeq, 'transportSeq'), 0];
  switch (payload?.type) {
    case 'elementCapture': return { tag: TAG.elementCapture, numbers: [...h, u32(payload.capturedGen, 'capturedGen'), u32(payload.serial, 'serial')], texts: [], payload: elementEventToTerm(payload.event) };
    case 'capture': {
      const k = EVENT_KINDS.indexOf(payload.kind ?? 'click');
      const o = ORIGINS.indexOf(payload.origin ?? 'captured');
      if (k < 0) throw reqErr('invalidKind');
      if (o < 0) throw reqErr('invalidOrigin');
      return { tag: TAG.capture, numbers: [...h, u32(payload.capturedGen, 'capturedGen'),
        u32(payload.serial, 'serial'), k, u32(payload.compSeq ?? 0, 'compSeq'), o], texts: [payload.text ?? ''] };
    }
    case 'ack':
      return { tag: TAG.ack, numbers: [...h, u32(payload.generation, 'generation'),
        u32(payload.hostDeliveryCommit, 'hostDeliveryCommit')], texts: [] };
    case 'presentationFailed':
      return { tag: TAG.presentationFailed, numbers: [...h, u32(payload.generation, 'generation')], texts: [] };
    case 'recoverHostInvariant':
      return { tag: TAG.recoverHostInvariant, numbers: [...h, u32(payload.generation, 'generation')], texts: [] };
    case 'named': {
      if (!(payload.bytes instanceof Uint8Array)) throw new Wire2Error('encode', 'namedBytes', 'named bytes must be Uint8Array');
      const p = encodePack(payload.bytes);
      return { tag: TAG.named, numbers: [...h, u32(payload.messageId, 'messageId'), p.byteLength, ...p.words], texts: [] };
    }
    case 'drain': return { tag: TAG.drain, numbers: h, texts: [] };
    case 'retire': return { tag: TAG.retire, numbers: h, texts: [] };
    case 'initialize': return { tag: TAG.initialize, numbers: h, texts: [] };
    default: throw new Wire2Error('encode', 'payloadType', `unknown request payload ${payload?.type}`);
  }
}

/** Request2.encode */
export function encodeRequest2(request) {
  return encodeRawFrame({ schemaVersion: SCHEMA_VERSION, records: [request2Record(request)] });
}

/** Request2.parseRecord */
export function parseRequest2Record(r) {
  const n = r.numbers, t = r.texts;
  const epoch = () => ({ owner: n[0], lifetime: n[1], reload: n[2] });
  const z = () => { if (n[4] !== 0) throw reqErr('reservedWord'); };
  const shape = (len, texts) => n.length === len && t.length === texts;
  if (r.tag !== TAG.elementCapture && r.payload != null) throw reqErr('invalidRecord');
  switch (r.tag) {
    case TAG.elementCapture:
      if (!shape(7, 0) || r.payload == null) break; z();
      return { epoch: epoch(), transportSeq: n[3], payload: { type: 'elementCapture', serial: n[6], capturedGen: n[5], event: unsupportedEventDecode(r.payload) } };
    case TAG.capture: {
      if (!shape(10, 1)) break;
      z();
      const kind = EVENT_KINDS[n[7]]; if (kind === undefined) throw reqErr('invalidKind');
      const origin = ORIGINS[n[9]]; if (origin === undefined) throw reqErr('invalidOrigin');
      return { epoch: epoch(), transportSeq: n[3], payload: { type: 'capture', serial: n[6], capturedGen: n[5],
        kind, compSeq: n[8], text: t[0], origin } };
    }
    case TAG.ack:
      if (!shape(7, 0)) break; z();
      return { epoch: epoch(), transportSeq: n[3], payload: { type: 'ack', generation: n[5], hostDeliveryCommit: n[6] } };
    case TAG.presentationFailed:
    case TAG.recoverHostInvariant:
      if (!shape(6, 0)) break; z();
      return { epoch: epoch(), transportSeq: n[3], payload: {
        type: r.tag === TAG.presentationFailed ? 'presentationFailed' : 'recoverHostInvariant', generation: n[5] } };
    case TAG.named: {
      if (n.length < 7 || t.length !== 0) break; z();
      const bytes = rethrow('Request2', NS.req, () => decodePack({ byteLength: n[6], words: n.slice(7) }));
      return { epoch: epoch(), transportSeq: n[3], payload: { type: 'named', messageId: n[5], bytes } };
    }
    case TAG.drain: case TAG.retire: case TAG.initialize:
      if (!shape(5, 0)) break; z();
      return { epoch: epoch(), transportSeq: n[3],
        payload: { type: r.tag === TAG.drain ? 'drain' : r.tag === TAG.retire ? 'retire' : 'initialize' } };
  }
  throw reqErr('invalidRecord');
}

/** Request2.decode */
export function decodeRequest2(bytes) {
  const frame = rethrow('Request2', NS.req, () => decodeRawFrame(bytes));
  if (frame.schemaVersion !== SCHEMA_VERSION) throw reqErr('invalidSchema');
  if (frame.records.length !== 1) throw reqErr('invalidRecord');
  return parseRequest2Record(frame.records[0]);
}

/** Request2.size */
export function request2Size(payload) {
  switch (payload.type) {
    case 'capture': return 76 + utf8(payload.text ?? '').length;
    case 'elementCapture': return 64 + encodeValueTerm(elementEventToTerm(payload.event)).length;
    case 'ack': return 60;
    case 'presentationFailed': case 'recoverHostInvariant': return 56;
    case 'named': return 60 + 4 * packWordCount(payload.bytes.length);
    default: return 52;
  }
}

/* ------------------------------------------------------------------------------------------- */
/* DataCodec (packages/lakeport-data-codec)                                                     */
/* ------------------------------------------------------------------------------------------- */

/** DataCode constructors (Lakeport.Signals.DataCode). */
export const Code = Object.freeze({
  unit: Object.freeze({ tag: 'unit' }), bool: Object.freeze({ tag: 'bool' }), nat: Object.freeze({ tag: 'nat' }),
  int: Object.freeze({ tag: 'int' }), string: Object.freeze({ tag: 'string' }), bytes: Object.freeze({ tag: 'bytes' }),
  prod: (a, b) => ({ tag: 'prod', a, b }), sum: (a, b) => ({ tag: 'sum', a, b }),
  list: a => ({ tag: 'list', a }), option: a => ({ tag: 'option', a }), handle: a => ({ tag: 'handle', a }),
  named: id => ({ tag: 'named', id }),
});
/** Term constructors (Lakeport.Signals.Term). Nats are JS numbers when safe, otherwise BigInt. */
export const Term = Object.freeze({
  unit: Object.freeze({ tag: 'unit' }), nil: Object.freeze({ tag: 'nil' }), none: Object.freeze({ tag: 'none' }),
  bool: v => ({ tag: 'bool', value: !!v }), nat: n => ({ tag: 'nat', n }),
  int: i => ({ tag: 'int', i }), string: s => ({ tag: 'string', s }), bytes: b => ({ tag: 'bytes', bytes: b }),
  pair: (a, b) => ({ tag: 'pair', a, b }), left: a => ({ tag: 'left', a }), right: a => ({ tag: 'right', a }),
  cons: (a, b) => ({ tag: 'cons', a, b }), some: a => ({ tag: 'some', a }),
  handle: h => ({ tag: 'handle', h }), ctor: (id, ctorTag, a) => ({ tag: 'ctor', id, ctorTag, a }),
});

export const VALUE_TERM_DEPTH = 512;
export function encodeValueTerm(term) {
  if (termDepth(term) > VALUE_TERM_DEPTH) throw dataErr('tooDeep');
  if (termWidth(term) > RAW_MAX_BYTES || termSize(term) > RAW_MAX_BYTES) throw dataErr('tooLarge');
  const writer = new Writer(); termInto(writer, term); return writer.finish();
}
export function decodeValueTerm(bytes) {
  if (bytes.length > RAW_MAX_BYTES) throw dataErr('tooLarge');
  const cursor = new Cursor(bytes);
  const value = readTerm(VALUE_TERM_DEPTH, RAW_MAX_BYTES, RAW_MAX_BYTES, cursor);
  if (cursor.remaining !== 0) throw dataErr('trailingBytes');
  return value;
}

/** Deployment limits ⟨maxBytes, maxDepth, maxNatBytes⟩; ComponentEntry2Root.limits = ⟨512, 32, 16⟩. */
export const COMPONENT_LIMITS = Object.freeze({ maxBytes: 512, maxDepth: 32, maxNatBytes: 16 });

function big(n) {
  if (typeof n === 'bigint') { if (n < 0n) throw dataErr('tooLarge'); return n; }
  if (typeof n === 'number' && Number.isSafeInteger(n) && n >= 0) return BigInt(n);
  throw new Wire2Error('encode', 'notNat', `not a Nat: ${String(n)}`);
}
function natOut(b) { return b <= BigInt(Number.MAX_SAFE_INTEGER) ? Number(b) : b; }
/** DataCodec.magnitude: little-endian, empty for zero, last byte nonzero. */
export function magnitude(n) {
  let v = big(n); const out = [];
  while (v > 0n) { out.push(Number(v & 0xffn)); v >>= 8n; }
  return Uint8Array.from(out);
}
export function natWidth(n) { return magnitude(n).length; }
function blobInto(w, bs) { w.u32(bs.length); w.bytes(bs); }

function codeInto(w, c) {
  switch (c.tag) {
    case 'unit': return w.u8(0); case 'bool': return w.u8(1); case 'nat': return w.u8(2);
    case 'int': return w.u8(3); case 'string': return w.u8(4); case 'bytes': return w.u8(5);
    case 'prod': w.u8(6); codeInto(w, c.a); return codeInto(w, c.b);
    case 'sum': w.u8(7); codeInto(w, c.a); return codeInto(w, c.b);
    case 'list': w.u8(8); return codeInto(w, c.a);
    case 'option': w.u8(9); return codeInto(w, c.a);
    case 'handle': w.u8(10); return codeInto(w, c.a);
    case 'named': w.u8(11); return blobInto(w, magnitude(c.id));
    default: throw new Wire2Error('encode', 'code', `unknown DataCode ${c?.tag}`);
  }
}
export function codeBytes(c) { const w = new Writer(); codeInto(w, c); return w.finish(); }
export function codeSize(c) {
  switch (c.tag) {
    case 'prod': case 'sum': return 1 + codeSize(c.a) + codeSize(c.b);
    case 'list': case 'option': case 'handle': return 1 + codeSize(c.a);
    case 'named': return 5 + natWidth(c.id);
    default: return 1;
  }
}
export function codeDepth(c) {
  switch (c.tag) {
    case 'prod': case 'sum': return 1 + Math.max(codeDepth(c.a), codeDepth(c.b));
    case 'list': case 'option': case 'handle': return 1 + codeDepth(c.a);
    default: return 1;
  }
}
export function codeWidth(c) {
  switch (c.tag) {
    case 'prod': case 'sum': return Math.max(codeWidth(c.a), codeWidth(c.b));
    case 'list': case 'option': case 'handle': return codeWidth(c.a);
    case 'named': return natWidth(c.id);
    default: return 0;
  }
}
export function codeEqual(a, b) {
  if (a.tag !== b.tag) return false;
  switch (a.tag) {
    case 'prod': case 'sum': return codeEqual(a.a, b.a) && codeEqual(a.b, b.b);
    case 'list': case 'option': case 'handle': return codeEqual(a.a, b.a);
    case 'named': return big(a.id) === big(b.id);
    default: return true;
  }
}

const HANDLE_FIELDS = ['graphEpoch', 'moduleEpoch', 'namespaceId', 'owner', 'index', 'generation'];
function handleInto(w, h) {
  for (const k of HANDLE_FIELDS) blobInto(w, magnitude(h[k]));
  codeInto(w, h.outputCode);
}
function handleSize(h) { return 24 + HANDLE_FIELDS.reduce((s, k) => s + natWidth(h[k]), 0) + codeSize(h.outputCode); }
function handleWidth(h) { return Math.max(...HANDLE_FIELDS.map(k => natWidth(h[k])), codeWidth(h.outputCode)); }

function intParts(i) {
  const v = typeof i === 'bigint' ? i : BigInt(i);
  return v >= 0n ? { neg: false, n: v } : { neg: true, n: -v - 1n }; // Int.negSucc n = -(n+1)
}
function termInto(w, t) {
  switch (t.tag) {
    case 'unit': return w.u8(0);
    case 'bool': return w.u8(t.value ? 2 : 1);
    case 'nat': w.u8(3); return blobInto(w, magnitude(t.n));
    case 'int': { const p = intParts(t.i); w.u8(p.neg ? 5 : 4); return blobInto(w, magnitude(p.n)); }
    case 'string': w.u8(6); return blobInto(w, utf8(t.s));
    case 'bytes': w.u8(7); return blobInto(w, t.bytes);
    case 'pair': w.u8(8); termInto(w, t.a); return termInto(w, t.b);
    case 'left': w.u8(9); return termInto(w, t.a);
    case 'right': w.u8(10); return termInto(w, t.a);
    case 'nil': return w.u8(11);
    case 'cons': w.u8(12); termInto(w, t.a); return termInto(w, t.b);
    case 'none': return w.u8(13);
    case 'some': w.u8(14); return termInto(w, t.a);
    case 'handle': w.u8(15); return handleInto(w, t.h);
    case 'ctor': w.u8(16); blobInto(w, magnitude(t.id)); blobInto(w, magnitude(t.ctorTag)); return termInto(w, t.a);
    default: throw new Wire2Error('encode', 'term', `unknown Term ${t?.tag}`);
  }
}
export function termBytes(t) { const w = new Writer(); termInto(w, t); return w.finish(); }
export function termSize(t) {
  switch (t.tag) {
    case 'nat': return 5 + natWidth(t.n);
    case 'int': return 5 + natWidth(intParts(t.i).n);
    case 'string': return 5 + utf8(t.s).length;
    case 'bytes': return 5 + t.bytes.length;
    case 'pair': case 'cons': return 1 + termSize(t.a) + termSize(t.b);
    case 'left': case 'right': case 'some': return 1 + termSize(t.a);
    case 'handle': return 1 + handleSize(t.h);
    case 'ctor': return 9 + natWidth(t.id) + natWidth(t.ctorTag) + termSize(t.a);
    default: return 1;
  }
}
export function termDepth(t) {
  switch (t.tag) {
    case 'pair': case 'cons': return 1 + Math.max(termDepth(t.a), termDepth(t.b));
    case 'left': case 'right': case 'some': case 'ctor': return 1 + termDepth(t.a);
    case 'handle': return 1 + codeDepth(t.h.outputCode);
    default: return 1;
  }
}
export function termWidth(t) {
  switch (t.tag) {
    case 'nat': return natWidth(t.n);
    case 'int': return natWidth(intParts(t.i).n);
    case 'pair': case 'cons': return Math.max(termWidth(t.a), termWidth(t.b));
    case 'left': case 'right': case 'some': return termWidth(t.a);
    case 'handle': return handleWidth(t.h);
    case 'ctor': return Math.max(natWidth(t.id), natWidth(t.ctorTag), termWidth(t.a));
    default: return 0;
  }
}

/** Cursor over a byte array (DataCodec.Cursor). */
class Cursor {
  constructor(bytes, off = 0) { this.bytes = bytes; this.off = off; }
  get remaining() { return this.bytes.length - this.off; }
  tag() { if (this.remaining < 1) throw dataErr('truncated'); return this.bytes[this.off++]; }
  u32() { if (this.remaining < 4) throw dataErr('truncated'); const v = read32(this.bytes, this.off); this.off += 4; return v; }
  blob(cap, excess) {
    const n = this.u32();
    if (n > this.remaining) throw dataErr('truncated');
    if (n > cap) throw dataErr(excess);
    const out = this.bytes.slice(this.off, this.off + n); this.off += n; return out;
  }
  nat(width) {
    const bs = this.blob(width, 'natTooWide');
    if (bs.length > 0 && bs[bs.length - 1] === 0) throw dataErr('nonCanonicalNat');
    let v = 0n;
    for (let i = bs.length - 1; i >= 0; i--) v = (v << 8n) | BigInt(bs[i]);
    return natOut(v);
  }
  string(cap) { const s = parseUtf8(this.blob(cap, 'tooLarge')); if (s === null) throw dataErr('malformedUTF8'); return s; }
}

function readCode(depth, width, c) {
  if (depth === 0) throw dataErr('tooDeep');
  const d = depth - 1;
  switch (c.tag()) {
    case 0: return Code.unit; case 1: return Code.bool; case 2: return Code.nat;
    case 3: return Code.int; case 4: return Code.string; case 5: return Code.bytes;
    case 6: { const a = readCode(d, width, c); return Code.prod(a, readCode(d, width, c)); }
    case 7: { const a = readCode(d, width, c); return Code.sum(a, readCode(d, width, c)); }
    case 8: return Code.list(readCode(d, width, c));
    case 9: return Code.option(readCode(d, width, c));
    case 10: return Code.handle(readCode(d, width, c));
    case 11: return Code.named(c.nat(width));
    default: throw dataErr('badTag');
  }
}
function readTerm(depth, width, cap, c) {
  if (depth === 0) throw dataErr('tooDeep');
  const d = depth - 1;
  switch (c.tag()) {
    case 0: return Term.unit;
    case 1: return Term.bool(false);
    case 2: return Term.bool(true);
    case 3: return Term.nat(c.nat(width));
    case 4: return Term.int(c.nat(width));
    case 5: { const n = c.nat(width); return Term.int(typeof n === 'bigint' ? -n - 1n : -n - 1); }
    case 6: return Term.string(c.string(cap));
    case 7: return Term.bytes(c.blob(cap, 'tooLarge'));
    case 8: { const a = readTerm(d, width, cap, c); return Term.pair(a, readTerm(d, width, cap, c)); }
    case 9: return Term.left(readTerm(d, width, cap, c));
    case 10: return Term.right(readTerm(d, width, cap, c));
    case 11: return Term.nil;
    case 12: { const a = readTerm(d, width, cap, c); return Term.cons(a, readTerm(d, width, cap, c)); }
    case 13: return Term.none;
    case 14: return Term.some(readTerm(d, width, cap, c));
    case 15: {
      const h = {};
      for (const k of HANDLE_FIELDS) h[k] = c.nat(width);
      h.outputCode = readCode(d, width, c);
      return Term.handle(h);
    }
    case 16: {
      const id = c.nat(width), ctorTag = c.nat(width);
      return Term.ctor(id, ctorTag, readTerm(d, width, cap, c));
    }
    default: throw dataErr('badTag');
  }
}

/** DataCodec.encodePayload (limit precedence: depth, width, size). */
export function encodeDataPayload({ moduleEpoch = 0, code, term }, limits = COMPONENT_LIMITS) {
  const depth = Math.max(codeDepth(code), termDepth(term));
  const width = Math.max(natWidth(moduleEpoch), codeWidth(code), termWidth(term));
  const size = 12 + natWidth(moduleEpoch) + codeSize(code) + termSize(term);
  if (depth > limits.maxDepth) throw dataErr('tooDeep');
  if (width > limits.maxNatBytes) throw dataErr('natTooWide');
  if (size > limits.maxBytes) throw dataErr('tooLarge');
  const w = new Writer();
  w.u32(DATA_MAGIC); w.u32(DATA_GRAMMAR_VERSION); blobInto(w, magnitude(moduleEpoch));
  codeInto(w, code); termInto(w, term);
  return w.finish();
}
/** DataCodec.decodePayload */
export function decodeDataPayload(bytes, limits = COMPONENT_LIMITS) {
  if (bytes.length > limits.maxBytes) throw dataErr('tooLarge');
  const c = new Cursor(bytes);
  if (c.u32() !== DATA_MAGIC) throw dataErr('badMagic');
  if (c.u32() !== DATA_GRAMMAR_VERSION) throw dataErr('badVersion');
  const moduleEpoch = c.nat(limits.maxNatBytes);
  const code = readCode(limits.maxDepth, limits.maxNatBytes, c);
  const term = readTerm(limits.maxDepth, limits.maxNatBytes, limits.maxBytes, c);
  if (c.remaining !== 0) throw dataErr('trailingBytes');
  return { moduleEpoch, code, term };
}

/* ------------------------------------------------------------------------------------------- */
/* Component codecs (ComponentEntry2Root / component-embedding)                                */
/* ------------------------------------------------------------------------------------------- */

/** Embedding.epochCode = nat × (nat × nat), encoding Lakeport.Epoch ⟨owner, lifetime, reload⟩. */
export const epochCode = Code.prod(Code.nat, Code.prod(Code.nat, Code.nat));
/** ComponentEntry2Root.completionCode = epoch × (nat × nat). */
export const completionCode = Code.prod(epochCode, Code.prod(Code.nat, Code.nat));
/** ResourceCodec.commandCode = initialized nat | resumed nat | fetch (nat × string) | cancel nat. */
export const childCommandCode = Code.sum(Code.nat, Code.sum(Code.nat, Code.sum(Code.prod(Code.nat, Code.string), Code.nat)));
/** Embedding.composedCommandCode = noted nat | child (epoch × command). */
export const composedCommandCode = Code.sum(Code.nat, Code.prod(epochCode, childCommandCode));

/** Named transaction ids of ComponentEntry2Root.transactions. */
export const NAMED = Object.freeze({ dirtyTxn: 0, completion: 11 });
/** Child slot owner (childId) used by every child epoch. */
export const CHILD_OWNER = 11;
/** Child epoch of incarnation `n` (`ComponentEntry2RootFixtures.childEpoch`). */
export function childEpoch(incarnation) { return { owner: CHILD_OWNER, lifetime: incarnation, reload: 0 }; }

export function epochTerm(e) { return Term.pair(Term.nat(e.owner), Term.pair(Term.nat(e.lifetime), Term.nat(e.reload))); }
function natOf(t) { if (t?.tag !== 'nat') throw new Wire2Error('component', 'shape', 'expected nat'); return t.n; }
export function epochFromTerm(t) {
  if (t?.tag !== 'pair' || t.b?.tag !== 'pair') throw new Wire2Error('component', 'shape', 'expected epoch triple');
  return { owner: natOf(t.a), lifetime: natOf(t.b.a), reload: natOf(t.b.b) };
}

/** dirtyTxnSpec (id 0) payload: module epoch 0, `.unit` code, `.unit` term. */
export function encodeUnitPayload() { return encodeDataPayload({ moduleEpoch: 0, code: Code.unit, term: Term.unit }); }
/** completionSpec (id 11) payload: `(epoch, serial, value)` under completionCode. */
export function encodeCompletionPayload({ epoch, serial, value }) {
  return encodeDataPayload({ moduleEpoch: 0, code: completionCode,
    term: Term.pair(epochTerm(epoch), Term.pair(Term.nat(serial), Term.nat(value))) });
}
export function decodeCompletionPayload(bytes) {
  const p = decodeDataPayload(bytes);
  if (!codeEqual(p.code, completionCode)) throw new Wire2Error('component', 'code', 'not completionCode');
  const t = p.term;
  if (t.tag !== 'pair' || t.b.tag !== 'pair') throw new Wire2Error('component', 'shape', 'completion shape');
  return { moduleEpoch: p.moduleEpoch, epoch: epochFromTerm(t.a), serial: natOf(t.b.a), value: natOf(t.b.b) };
}
export function decodeUnitPayload(bytes) {
  const p = decodeDataPayload(bytes);
  if (p.code.tag !== 'unit' || p.term.tag !== 'unit') throw new Wire2Error('component', 'code', 'not unit payload');
  return { moduleEpoch: p.moduleEpoch };
}
/** Decode one named request payload by transaction id. */
export function decodeNamedPayload(messageId, bytes) {
  if (messageId === NAMED.dirtyTxn) return { txn: 'dirtyTxn', ...decodeUnitPayload(bytes) };
  if (messageId === NAMED.completion) return { txn: 'completion', ...decodeCompletionPayload(bytes) };
  return { txn: 'unknown', messageId };
}

/** ResourceCodec.commandDecode on a composed command term (Embedding.composedCommandDecode). */
export function componentCommandFromTerm(t) {
  if (t.tag === 'left' && t.a.tag === 'nat') return { type: 'noted', value: t.a.n };
  if (t.tag === 'right' && t.a.tag === 'pair') {
    const epoch = epochFromTerm(t.a.a);
    const c = t.a.b;
    let command = null;
    if (c.tag === 'left' && c.a.tag === 'nat') command = { type: 'initialized', props: c.a.n };
    else if (c.tag === 'right' && c.a.tag === 'left' && c.a.a.tag === 'nat') command = { type: 'resumed', props: c.a.a.n };
    else if (c.tag === 'right' && c.a.tag === 'right' && c.a.a.tag === 'left' && c.a.a.a.tag === 'pair' &&
      c.a.a.a.a.tag === 'nat' && c.a.a.a.b.tag === 'string')
      command = { type: 'fetch', serial: c.a.a.a.a.n, query: c.a.a.a.b.s };
    else if (c.tag === 'right' && c.a.tag === 'right' && c.a.a.tag === 'right' && c.a.a.a.tag === 'nat')
      command = { type: 'cancel', serial: c.a.a.a.n };
    if (command) return { ...command, type: 'child', effect: command.type, epoch, incarnation: epoch.lifetime, command };
  }
  throw new Wire2Error('component', 'command', 'term is not a composed component command');
}
/** Decode one held/presented command image (LPDT payload) into a component command. */
export function decodeComponentCommand(image) {
  const p = decodeDataPayload(image);
  if (!codeEqual(p.code, composedCommandCode)) throw new Wire2Error('component', 'code', 'not composedCommandCode');
  return { moduleEpoch: p.moduleEpoch, ...componentCommandFromTerm(p.term) };
}
export function describeCommand(c) {
  if (c.type === 'noted') return `noted ${c.value}`;
  const at = `child#${c.incarnation}`;
  switch (c.command.type) {
    case 'initialized': return `${at} initialized ${c.command.props}`;
    case 'resumed': return `${at} resumed ${c.command.props}`;
    case 'fetch': return `${at} fetch serial ${c.command.serial} "${c.command.query}"`;
    case 'cancel': return `${at} cancel serial ${c.command.serial}`;
  }
  return 'unknown';
}

/* ------------------------------------------------------------------------------------------- */
/* Reply2 public frames (Wire2/Reply2.lean, Wire2/ReplyDecode.lean)                            */
/* ------------------------------------------------------------------------------------------- */

export const NO_COMMIT = Object.freeze(['denied', 'noHandler', 'observationOnly']);
export const OUTCOMES = Object.freeze(['noCommit', 'committed', 'presented', 'remounting', 'retired']);
export const PHASES = Object.freeze(['idle', 'awaitAck', 'awaitRemountAck', 'retired']);
export const READINESS = Object.freeze(['acceptExternal', 'drainObserver', 'halted']);
export const MODES = Object.freeze(['publicOnly', 'coordinator']);
export const DISPOSITIONS = Object.freeze(['external', 'observer', 'adminConsumed', 'skipped', 'rejected', 'deferred', 'halted', 'hostRejected']);
export const DOMAIN_DIAGNOSTICS = Object.freeze(['denied', 'counterCap', 'formRequired', 'staleEpoch', 'staleReply', 'unsupportedSchema', 'keyReuse', 'duplicate', 'missingOwner']);
export const DECLARATION_DIAGNOSTICS = Object.freeze(['deadOwner', 'unboundOwner', 'deadTarget', 'unboundTarget', 'unknownReaction', 'unknownCode', 'targetCode', 'parameter', 'capacity', 'invariant']);
export const PLAIN_CATEGORIES = Object.freeze({ 2: 'rejected', 3: 'semantic', 4: 'fuel', 5: 'schema', 6: 'invalidView', 7: 'resource' });
export const LEGACY_METADATA = Object.freeze(['accepted', 'denied', 'noHandler']);

const replyErr = code => new Wire2Error('Reply2', code, `${NS.reply}.Error.${code}`);
const bool = w => (w === 0 ? false : w === 1 ? true : undefined);
export const TRANSPORT = Object.freeze(['malformed', 'epoch', 'sequence', 'deadTarget', 'disabled', 'wrongKind',
  'oldValueGeneration', 'compositionSequence', 'busy', 'desync', 'wrongPhase', 'wrongAckPhase', 'wrongAckGeneration',
  'wrongAckCommit', 'wrongRecoveryGeneration', 'retired']);
export const REFUSAL = Object.freeze({ 0: 'busy', 1: 'halted', 2: 'deferred', 3: 'routeWrongCode', 4: 'routeUnknownCode',
  5: 'routeNoncanonical', 6: 'routeStale', 7: 'activationMissingCode', 8: 'activationParameterCode',
  9: 'activationParameterIllTyped', 10: 'unsupportedEvent', 256: 'legacyNoRoute', 257: 'legacyInvalidMappedView', 258: 'legacyEmptyDrain',
  259: 'legacyUnready', 260: 'legacyUnsupportedEvent' });
export const CODEC_ERRORS = Object.freeze(['truncated', 'badMagic', 'badVersion', 'badTag', 'nonCanonicalNat',
  'malformedUTF8', 'trailingBytes', 'tooLarge', 'tooDeep', 'natTooWide']);
export const RESOURCES = Object.freeze(['allocationExhausted', 'wireValueOutOfRange', 'identifierExhausted']);
export const REQUEST_DECODE = Object.freeze(['rawTooLarge', 'rawTruncated', 'rawBadMagic', 'rawBadVersion',
  'rawMalformedUTF8', 'rawTrailingBytes', 'rawImpossibleCount', 'invalidSchema', 'invalidRecord', 'invalidKind',
  'invalidOrigin', 'reservedWord', 'packWrongCount', 'packNonzeroPadding', 'rawMalformedPayload']);
export const LEGACY_INBOUND = Object.freeze({ 256: 'wrongCode', 257: 'malformed', 258: 'unknownId' });

/** RejectX.parseFields → structured reason. Returns null when the code is invalid. */
export function rejectReasonFromFields(kind, code, a, b) {
  const plain = (k, table, name) => (a === 0 && b === 0 && table[code] !== undefined ? { kind: k, [name]: table[code] } : null);
  switch (kind) {
    case 0: return plain('transport', TRANSPORT, 'reason');
    case 1: return plain('refused', REFUSAL, 'reason');
    case 2: return plain('inboundCodec', CODEC_ERRORS, 'error');
    case 3: return code === 0 && a === 0 && b === 0 ? { kind: 'wrongModuleEpoch' } : null;
    case 4: return code === 0 && a === 0 && b === 0 ? { kind: 'commandTooMany' } : null;
    case 5: return code === 0 && b === 0 ? { kind: 'commandNotCommand', index: a } : null;
    case 6: return b === 0 && CODEC_ERRORS[code] !== undefined ? { kind: 'commandCodec', index: a, error: CODEC_ERRORS[code] } : null;
    case 7: return code === 0 && a === 0 && b === 0 ? { kind: 'commandTotalTooLarge' } : null;
    case 8: return plain('resource', RESOURCES, 'reason');
    case 9: return code === 0 ? { kind: 'capacity', needPublic: a, needHeld: b } : null;
    case 10: return plain('requestDecode', REQUEST_DECODE, 'reason');
    case 11: return plain('legacyInbound', LEGACY_INBOUND, 'reason');
    default: return null;
  }
}
const rjErr = code => new Wire2Error('RejectX', code, `${NS.reject}.Error.${code}`);
/** RejectX.decode */
export function decodeRejectX(bytes) {
  const frame = rethrow('RejectX', NS.reject, () => decodeRawFrame(bytes));
  if (frame.schemaVersion !== SCHEMA_VERSION) throw rjErr('invalidSchema');
  if (frame.records.length !== 1) throw rjErr('invalidRecord');
  const r = frame.records[0];
  if (r.tag !== TAG.rejectX || r.numbers.length !== 6 || r.texts.length !== 0 || r.payload !== null) throw rjErr('invalidRecord');
  const [kind, code, a, b, z1, z2] = r.numbers;
  if (z1 !== 0 || z2 !== 0) throw rjErr('reservedWord');
  const reason = rejectReasonFromFields(kind, code, a, b);
  if (!reason) throw rjErr('invalidCode');
  return { reason, fields: [kind, code, a, b] };
}
/** RejectX.encode (always 52 bytes). */
export function encodeRejectX(fields) {
  const [kind, code, a, b] = fields;
  return encodeRawFrame({ schemaVersion: SCHEMA_VERSION, records: [{ tag: TAG.rejectX, numbers: [kind, code, a, b, 0, 0], texts: [] }] });
}
export function describeReject(reason) {
  switch (reason.kind) {
    case 'capacity': return `capacity(needPublic ${reason.needPublic}, needHeld ${reason.needHeld})`;
    case 'transport': case 'refused': case 'resource': case 'requestDecode': case 'legacyInbound':
      return `${reason.kind}: ${reason.reason}`;
    case 'inboundCodec': return `inboundCodec: ${reason.error}`;
    case 'commandNotCommand': return `commandNotCommand #${reason.index}`;
    case 'commandCodec': return `commandCodec #${reason.index}: ${reason.error}`;
    default: return reason.kind;
  }
}
/** Little-endian word split after the magic (matches the vectors' `public_rejectx.words_after_magic`). */
export function wordsAfterMagic(bytes) {
  const out = [];
  for (let off = 4; off + 4 <= bytes.length; off += 4) out.push(read32(bytes, off));
  return out;
}

/** Classify and decode one public output by its first record tag. */
export function leanQuote(s) {
  let out = '"';
  for (const ch of s) {
    const c = ch.codePointAt(0);
    if (ch === '"') out += '\\"';
    else if (ch === '\\') out += '\\\\';
    else if (ch === '\n') out += '\\n';
    else if (ch === '\t') out += '\\t';
    else if (c < 0x20 || c === 0x7f) out += `\\x${c.toString(16).padStart(2, '0')}`;
    else out += ch;
  }
  return out + '"';
}
const R = `${NS.reply}`;
const paren = s => `(${s})`;
const list = xs => `[${xs.join(', ')}]`;
const bytesRepr = bs => list(Array.from(bs, String));
const optArg = (v, f) => (v === null || v === undefined ? 'none' : paren(`some ${f(v)}`));
const optField = (v, f) => (v === null || v === undefined ? 'none' : `some ${f(v)}`);
const struct = fields => `{ ${fields.map(([k, v]) => `${k} := ${v}`).join(', ')} }`;
const epochRepr = e => struct([['owner', e.owner], ['lifetime', e.lifetime], ['reload', e.reload]]);

export function reprDataCode(c, arg = false) {
  const D = `${NS.signals}.DataCode`;
  let s;
  switch (c.tag) {
    case 'prod': case 'sum': s = `${D}.${c.tag} ${reprDataCode(c.a, true)} ${reprDataCode(c.b, true)}`; break;
    case 'list': case 'option': case 'handle': s = `${D}.${c.tag} ${reprDataCode(c.a, true)}`; break;
    case 'named': s = `${D}.named ${c.id}`; break;
    default: s = `${D}.${c.tag}`;
  }
  return arg ? paren(s) : s;
}
export function normalizeRepr(s) { return s.replace(/\s+/g, ' ').trim(); }

function unsupportedEventDecode() { throw new Error("event decoding belongs to canonical C"); }
