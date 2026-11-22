import { Code, Term } from './wire2.mjs';
export const DRAG_DROP_ID = 2;
export const NAVIGATE_ID = 3;
export const BACK_ID = 4;
export const ROUTER_MESSAGE_ID = NAVIGATE_ID;
export const NAV_PUSH = 1;
export const NAV_REPLACE = 2;
export const NAV_BACK = 3;

export const EFFECT_RESPONSE_ID = 5;
export const EFFECT_MODULE_EPOCH = 1;

export const ROUTE_LIMITS = Object.freeze({ maxBytes: 4096, maxDepth: 32, maxNatBytes: 16 });
export const EFFECT_LIMITS = Object.freeze({ maxBytes: 1048576, maxDepth: 32, maxNatBytes: 16 });

export const EFFECT_OP = Object.freeze({
  HTTP_GET: 1,
  HTTP_POST: 2,
  KV_GET: 3,
  KV_SET: 4,
  KV_DELETE: 5,
  SLEEP_MS: 6,
  CLIPBOARD_WRITE: 7,
  HAPTIC: 8,
  WS_CONNECT: 9, WS_SEND: 10, WS_CLOSE: 11,
  HTTP_REQUEST: 12,
  HTTP_STREAM: 13,
  HTTP_CANCEL: 14,
  WS_SEND_BYTES: 15,
  PLUGIN_INVOKE: 16,
  PLUGIN_SUBSCRIBE: 17,
  PLUGIN_UNSUBSCRIBE: 18,
});

export const EFFECT_RESP = Object.freeze({
  HTTP_RESULT: 1,
  KV_VALUE: 2,
  KV_ACK: 3,
  TIMER_FIRED: 4,
  CLIPBOARD_ACK: 5,
  HAPTIC_ACK: 6,
  WS_OPENED: 7, WS_MESSAGE: 8, WS_SENT: 9, WS_CLOSED: 10,
  HTTP_RESPONSE: 11,
  HTTP_STREAM_CHUNK: 12,
  HTTP_STREAM_END: 13,
  HTTP_CANCELLED: 14,
  WS_BINARY: 15,
  PLUGIN_RESULT: 16,
  PLUGIN_ERROR: 17,
  PLUGIN_EVENT: 18,
});

export const PLUGIN_ERROR_CODE = Object.freeze({
  UNSUPPORTED_PLATFORM: 0,
  NOT_IMPLEMENTED: 1,
  PERMISSION_DENIED: 2,
  INVALID_ARGS: 3,
  UNAVAILABLE: 4,
  CANCELLED: 5,
  RUNTIME_ERROR: 6,
});

export const EFFECT_REQ_CODE = Code.prod(Code.nat, Code.prod(Code.nat, Code.prod(Code.string, Code.string)));
export const EFFECT_RESP_CODE = Code.prod(Code.nat, Code.prod(Code.nat, Code.prod(Code.nat, Code.string)));

const dec = new TextDecoder('utf-8', {fatal:true});
export class MessageError extends Error {
  constructor(code, message) { super(message ?? code); this.name = 'MessageError'; this.code = code; }
}

/**
 * Canonical bijective ASCII-escaped field & header wire packing (`LakeportEffects.WirePack`).
 */
export function escSeg(s) {
  const str = String(s ?? '');
  let out = '';
  for (let i = 0; i < str.length; i++) {
    const ch = str[i];
    if (ch === '\\') out += '\\\\';
    else if (ch === '|') out += '\\p';
    else out += ch;
  }
  return out + '|';
}

export function unescSeg(s, opts = false) {
  const strict = typeof opts === 'boolean' ? opts : Boolean(opts?.strict);
  const str = String(s ?? '');
  let first = '';
  for (let i = 0; i < str.length; i++) {
    const ch = str[i];
    if (ch === '|') return [first, str.slice(i + 1)];
    if (ch === '\\') {
      if (i + 1 >= str.length) return strict ? null : [str, ''];
      const nxt = str[i + 1];
      if (nxt === '\\') { first += '\\'; i++; continue; }
      if (nxt === 'p') { first += '|'; i++; continue; }
      return strict ? null : [str, ''];
    }
    first += ch;
  }
  return strict ? null : [str, ''];
}

export function packPair(a, b) {
  return escSeg(a) + String(b ?? '');
}

export function unpackPair(s, opts = false) {
  return unescSeg(s, opts);
}

export function encodeHeaders(pairs) {
  if (!pairs) return '';
  let out = '';
  const iter = Array.isArray(pairs) || typeof pairs[Symbol.iterator] === 'function'
    ? pairs
    : Object.entries(pairs);
  for (const [k, v] of iter) {
    out += escSeg(k) + escSeg(v);
  }
  return out;
}

export function decodeHeaders(s, opts = false) {
  const strict = typeof opts === 'boolean' ? opts : Boolean(opts?.strict);
  let rem = String(s ?? '');
  const out = [];
  while (rem.length > 0) {
    const kSeg = unescSeg(rem, true);
    if (!kSeg) return strict ? null : out;
    const [k, r1] = kSeg;
    const vSeg = unescSeg(r1, true);
    if (!vSeg) return strict ? null : out;
    const [v, r2] = vSeg;
    out.push([k, v]);
    rem = r2;
  }
  return out;
}

export const WirePack = Object.freeze({
  escSeg,
  unescSeg,
  packPair,
  unpackPair,
  encodeHeaders,
  decodeHeaders,
});


export function createMessages(codec) {
 const { encodeDataPayload, decodeDataPayload } = codec;
 if (typeof encodeDataPayload !== "function" || typeof decodeDataPayload !== "function") throw new TypeError("required canonical data codec");
/** DataCodec body of named message 2: (.prod .nat .nat, .pair (.nat payload) (.nat zone)), epoch 0. */
function encodeDragDrop(dragPayloadId, dropZoneId) {
  return encodeDataPayload({ moduleEpoch: 0, code: Code.prod(Code.nat, Code.nat),
    term: Term.pair(Term.nat(dragPayloadId), Term.nat(dropZoneId)) });
}
function decodeDragDrop(bytes) {
  const p = decodeDataPayload(bytes);
  if (p.moduleEpoch !== 0 || p.code.tag !== 'prod' || p.code.a.tag !== 'nat' || p.code.b.tag !== 'nat' ||
    p.term.tag !== 'pair' || p.term.a.tag !== 'nat' || p.term.b.tag !== 'nat') throw new MessageError('dragDrop', 'not a drag-drop body');
  return { dragPayloadId: p.term.a.n, dropZoneId: p.term.b.n };
}

/** DataCodec body of named message 3 (router navigate): (.string, .string url), epoch 0. */
function encodeNavigate(url) {
  return encodeDataPayload({ moduleEpoch: 0, code: Code.string, term: Term.string(String(url ?? '/')) }, ROUTE_LIMITS);
}
function decodeNavigate(bytes) {
  let p;
  try { p = decodeDataPayload(bytes, ROUTE_LIMITS); }
  catch { throw new MessageError('navigate', 'not a router navigate body'); }
  if (p.moduleEpoch !== 0 || p.code.tag !== 'string' || p.term.tag !== 'string')
    throw new MessageError('navigate', 'not a router navigate body');
  return p.term.s;
}
const encodeRoutePayload = encodeNavigate;
const decodeRoutePayload = decodeNavigate;

/** DataCodec body of named message 4 (router back): (.unit, .unit), epoch 0. */
function encodeBack() {
  return encodeDataPayload({ moduleEpoch: 0, code: Code.unit, term: Term.unit }, ROUTE_LIMITS);
}
function decodeBack(bytes) {
  let p;
  try { p = decodeDataPayload(bytes, ROUTE_LIMITS); }
  catch { throw new MessageError('back', 'not a router back body'); }
  if (p.moduleEpoch !== 0 || p.code.tag !== 'unit' || p.term.tag !== 'unit')
    throw new MessageError('back', 'not a router back body');
  return null;
}

function decodeTextField(codeNode, termNode) {
  if (codeNode?.tag === 'string' && termNode?.tag === 'string') return termNode.s;
  if (codeNode?.tag === 'bytes' && termNode?.tag === 'bytes') {
    try { return dec.decode(termNode.bytes); } catch { return null; }
  }
  return null;
}

/** Outbound router navigation command (`moduleEpoch = 0`, `prod nat string`). */
function encodeNavCmd(cmd, url = '') {
  return encodeDataPayload({
    moduleEpoch: 0,
    code: Code.prod(Code.nat, Code.string),
    term: Term.pair(Term.nat(cmd), Term.string(String(url ?? ''))),
  }, ROUTE_LIMITS);
}
function decodeNavCmd(bytes) {
  if (!(bytes instanceof Uint8Array)) return null;
  let p;
  try { p = decodeDataPayload(bytes, ROUTE_LIMITS); } catch { return null; }
  if (p.moduleEpoch !== 0 || p.code.tag !== 'prod' || p.code.a.tag !== 'nat' ||
    p.term.tag !== 'pair' || p.term.a.tag !== 'nat') return null;
  const cmd = Number(p.term.a.n);
  if (cmd !== NAV_PUSH && cmd !== NAV_REPLACE && cmd !== NAV_BACK) return null;
  const url = decodeTextField(p.code.b, p.term.b);
  if (url === null) return null;
  const kind = cmd === NAV_PUSH ? 'push' : cmd === NAV_REPLACE ? 'replace' : 'back';
  return { cmd, kind, url };
}

function toNonNegBigInt(v, errCode, label) {
  if (typeof v === 'bigint') {
    if (v < 0n) throw new MessageError(errCode, `${label} must be non-negative`);
    return v;
  }
  if (typeof v === 'number' && Number.isSafeInteger(v) && v >= 0) return BigInt(v);
  throw new MessageError(errCode, `${label} must be a non-negative integer`);
}

function natTermArg(b) {
  return b <= BigInt(Number.MAX_SAFE_INTEGER) ? Number(b) : b;
}

/**
 * Encode an outbound LakeportEffects request (`moduleEpoch = 1`, `EFFECT_LIMITS`).
 * Shape: `Code.prod(Code.nat, Code.prod(Code.nat, Code.prod(Code.string, Code.string)))`
 *        `Term.pair(Term.nat(opTag), Term.pair(Term.nat(reqId), Term.pair(Term.string(arg1), Term.string(arg2))))`.
 */
function encodeEffectRequest(opTag, reqId, arg1 = '', arg2 = '') {
  const op = toNonNegBigInt(opTag, 'effectOp', 'opTag');
  if (op < 1n || op > 18n) throw new MessageError('effectOp', `effect opTag out of range: ${String(opTag)}`);
  const id = toNonNegBigInt(reqId, 'effectReqId', 'reqId');
  return encodeDataPayload({
    moduleEpoch: EFFECT_MODULE_EPOCH,
    code: EFFECT_REQ_CODE,
    term: Term.pair(
      Term.nat(Number(op)),
      Term.pair(Term.nat(natTermArg(id)), Term.pair(Term.string(String(arg1 ?? '')), Term.string(String(arg2 ?? '')))),
    ),
  }, EFFECT_LIMITS);
}

/**
 * Decode an outbound LakeportEffects request (`moduleEpoch = 1`).
 * Returns `{ opTag: Number, reqId: BigInt, arg1: string, arg2: string } | null` cleanly without throwing.
 */
function decodeEffectRequest(bytes) {
  if (!(bytes instanceof Uint8Array)) return null;
  let p;
  try { p = decodeDataPayload(bytes, EFFECT_LIMITS); } catch { return null; }
  if (BigInt(p.moduleEpoch) !== BigInt(EFFECT_MODULE_EPOCH)) return null;
  if (p.code.tag !== 'prod' || p.code.a.tag !== 'nat' ||
    p.code.b.tag !== 'prod' || p.code.b.a.tag !== 'nat' ||
    p.code.b.b.tag !== 'prod') return null;
  if (p.term.tag !== 'pair' || p.term.a.tag !== 'nat' ||
    p.term.b.tag !== 'pair' || p.term.b.a.tag !== 'nat' ||
    p.term.b.b.tag !== 'pair') return null;
  const opBig = BigInt(p.term.a.n);
  if (opBig < 1n || opBig > 18n) return null;
  const reqId = BigInt(p.term.b.a.n);
  if (reqId < 0n) return null;
  const arg1 = decodeTextField(p.code.b.b.a, p.term.b.b.a);
  const arg2 = decodeTextField(p.code.b.b.b, p.term.b.b.b);
  if (arg1 === null || arg2 === null) return null;
  const opTag = Number(opBig);
  if (opTag === EFFECT_OP.HTTP_REQUEST || opTag === EFFECT_OP.HTTP_STREAM) {
    const p1 = unpackPair(arg1, true);
    const p2 = unpackPair(arg2, true);
    if (!p1 || !p1[0] || !p2 || decodeHeaders(p2[0], true) === null) return null;
  } else if (opTag === EFFECT_OP.HTTP_CANCEL || opTag === EFFECT_OP.PLUGIN_UNSUBSCRIBE) {
    if (arg2 !== '' || !/^\d+$/.test(arg1)) return null;
  } else if (opTag === EFFECT_OP.WS_SEND_BYTES) {
    if (!/^\d+$/.test(arg1)) return null;
  } else if (opTag === EFFECT_OP.PLUGIN_INVOKE || opTag === EFFECT_OP.PLUGIN_SUBSCRIBE) {
    if (!unpackPair(arg1, true)) return null;
  }
  return { opTag, reqId, arg1, arg2 };
}

function validEffectOutcome(tag, status, body) {
  if (tag === 2n) return status <= 5n && (status === 1n || body === '');
  if (tag === 3n) return status <= 4n;
  if (tag === 5n || tag === 6n) return status <= 4n && body === '';
  return true;
}

/**
 * Encode an inbound host Effect response (`moduleEpoch = 1`, `EFFECT_LIMITS`, `EFFECT_RESPONSE_ID = 5`).
 * Shape: `Code.prod(Code.nat, Code.prod(Code.nat, Code.prod(Code.nat, Code.string)))`
 *        `Term.pair(Term.nat(respTag), Term.pair(Term.nat(reqId), Term.pair(Term.nat(statusOrFound), Term.string(payload))))`.
 */
function encodeEffectResponse(respTag, reqId, statusOrFound, payload = '') {
  const tag = toNonNegBigInt(respTag, 'effectResp', 'respTag');
  if (tag < 1n || tag > 18n) throw new MessageError('effectResp', `effect respTag out of range: ${String(respTag)}`);
  const id = toNonNegBigInt(reqId, 'effectResp', 'reqId');
  const status = toNonNegBigInt(statusOrFound ?? 0, 'effectResp', 'statusOrFound');
  if (!validEffectOutcome(tag, status, String(payload ?? ''))) throw new MessageError('effectResp', 'noncanonical effect outcome');
  return encodeDataPayload({
    moduleEpoch: EFFECT_MODULE_EPOCH,
    code: EFFECT_RESP_CODE,
    term: Term.pair(
      Term.nat(Number(tag)),
      Term.pair(Term.nat(natTermArg(id)), Term.pair(Term.nat(natTermArg(status)), Term.string(String(payload ?? '')))),
    ),
  }, EFFECT_LIMITS);
}

/**
 * Decode an inbound host Effect response (`moduleEpoch = 1`).
 * Returns `{ respTag: Number, reqId: BigInt, statusOrFound: Number, payload: string } | null` cleanly without throwing.
 */
function decodeEffectResponse(bytes) {
  if (!(bytes instanceof Uint8Array)) return null;
  let p;
  try { p = decodeDataPayload(bytes, EFFECT_LIMITS); } catch { return null; }
  if (BigInt(p.moduleEpoch) !== BigInt(EFFECT_MODULE_EPOCH)) return null;
  if (p.code.tag !== 'prod' || p.code.a.tag !== 'nat' ||
    p.code.b.tag !== 'prod' || p.code.b.a.tag !== 'nat' ||
    p.code.b.b.tag !== 'prod' || p.code.b.b.a.tag !== 'nat') return null;
  if (p.term.tag !== 'pair' || p.term.a.tag !== 'nat' ||
    p.term.b.tag !== 'pair' || p.term.b.a.tag !== 'nat' ||
    p.term.b.b.tag !== 'pair' || p.term.b.b.a.tag !== 'nat') return null;
  const tagBig = BigInt(p.term.a.n);
  if (tagBig < 1n || tagBig > 18n) return null;
  const reqId = BigInt(p.term.b.a.n);
  const statusBig = BigInt(p.term.b.b.a.n);
  if (reqId < 0n || statusBig < 0n) return null;
  const payload = decodeTextField(p.code.b.b.b, p.term.b.b.b);
  if (payload === null || !validEffectOutcome(tagBig, statusBig, payload)) return null;
  const statusOrFound = statusBig <= BigInt(Number.MAX_SAFE_INTEGER) ? Number(statusBig) : statusBig;
  return { respTag: Number(tagBig), reqId, statusOrFound, payload };
}




return Object.freeze({encodeDragDrop, decodeDragDrop, encodeNavigate, decodeNavigate, encodeRoutePayload, decodeRoutePayload, encodeBack, decodeBack, encodeNavCmd, decodeNavCmd, encodeEffectRequest, decodeEffectRequest, encodeEffectResponse, decodeEffectResponse});
}
