import { elementEventToTerm } from './element.mjs';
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
  header: 0x2600, createText: 0x2610,
  remove: 0x2614, place: 0x2615, setText: 0x2616,
  createElement: 0x261a, setElement: 0x261b, presented: 0x2620, metadata: 0x2630, appInfo: 0x2640,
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
export const EVENT_KINDS = Object.freeze(['click', 'input', 'compositionStart', 'compositionUpdate', 'compositionEnd']);
export const ORIGINS = Object.freeze(['captured', 'resync']);
const reqErr = code => new Wire2Error('Request2', code, `${NS.req}.Error.${code}`);

function epochWords(e) {
  if (!e || typeof e !== 'object') throw new Wire2Error('encode', 'epoch', 'missing host epoch');
  return [u32(e.owner, 'epoch.owner'), u32(e.lifetime, 'epoch.lifetime'), u32(e.reload, 'epoch.reload')];
}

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

export const COMPONENT_LIMITS = Object.freeze({ maxBytes: 512, maxDepth: 32, maxNatBytes: 16 });
export function codeEqual(a, b) {
  if (a.tag !== b.tag) return false;
  switch (a.tag) {
    case 'prod': case 'sum': return codeEqual(a.a, b.a) && codeEqual(a.b, b.b);
    case 'list': case 'option': case 'handle': return codeEqual(a.a, b.a);
    case 'named': return BigInt(a.id) === BigInt(b.id);
    default: return true;
  }
}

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
export const DEFAULT_COMMAND_PROFILE = Object.freeze({
  input: Object.freeze({ maxCount: 64, maxTotalBytes: 131072 }),
  drain: Object.freeze({ maxCount: 64, maxTotalBytes: 131072 }),
});

/** Format a self-explanatory message for RejectX command-limit refusals. */
export function describeCommandLimitReject(kind, context = null) {
  const callClass = context?.callClass ??
    (context?.payloadType === 'drain' ? 'drain' : (context?.payloadType ? 'input' : null));
  if (kind === 'commandTooMany') {
    const field = callClass === 'drain'
      ? 'StyledApp.profile.drain.maxCount'
      : (callClass === 'input'
        ? 'StyledApp.profile.input.maxCount'
        : 'StyledApp.profile.input.maxCount (or StyledApp.profile.drain.maxCount for drain calls)');
    const example = callClass === 'drain'
      ? 'profile := ⟨⟨64, 131072⟩, ⟨128, 131072⟩⟩'
      : 'profile := ⟨⟨128, 131072⟩, ⟨64, 131072⟩⟩';
    return `commandTooMany: step emitted more commands than ${field} (default ${DEFAULT_COMMAND_PROFILE.input.maxCount}). Override \`profile\` on your StyledApp/ReactiveStyledApp/KeyedReactiveStyledApp record (e.g. \`${example}\`); see \`lakeport docs command-limits\`.`;
  }
  if (kind === 'commandTotalTooLarge') {
    const field = callClass === 'drain'
      ? 'StyledApp.profile.drain.maxTotalBytes'
      : (callClass === 'input'
        ? 'StyledApp.profile.input.maxTotalBytes'
        : 'StyledApp.profile.input.maxTotalBytes (or StyledApp.profile.drain.maxTotalBytes for drain calls)');
    const example = callClass === 'drain'
      ? 'profile := ⟨⟨64, 131072⟩, ⟨64, 262144⟩⟩'
      : 'profile := ⟨⟨64, 262144⟩, ⟨64, 131072⟩⟩';
    return `commandTotalTooLarge: step encoded command bytes exceeded ${field} (default ${DEFAULT_COMMAND_PROFILE.input.maxTotalBytes} bytes). Override \`profile\` on your StyledApp/ReactiveStyledApp/KeyedReactiveStyledApp record (e.g. \`${example}\`); see \`lakeport docs command-limits\`.`;
  }
  return null;
}

/** RejectX.decode */
export function describeReject(reason, context = null) {
  if (!reason) return 'unknown';
  const cmdLimit = describeCommandLimitReject(reason.kind, context);
  if (cmdLimit !== null) return cmdLimit;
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

/** Per-instance binding. Wire serialization and parsing are owned by canonical C. */
export function createWireCodec(codec) {
 for (const name of ["encodeRawFrame", "decodeRawFrame", "encodeDataPayload", "decodeDataPayload"]) if (typeof codec?.[name] !== "function") throw new TypeError(`required canonical codec: ${name}`);
 const {encodeRawFrame, decodeRawFrame} = codec;
 const encodeDataPayload = (value, limits = COMPONENT_LIMITS) => codec.encodeDataPayload(value, limits);
 const decodeDataPayload = (bytes, limits = COMPONENT_LIMITS) => codec.decodeDataPayload(bytes, limits);
function packWordCount(n) { return Math.floor((n + 3) / 4); }
function encodePack(bytes) {
  if (bytes.length >= 2 ** 32) throw packErr('outOfRange');
  const words = [];
  for (let i = 0; i < bytes.length; i += 4)
    words.push(((bytes[i] ?? 0) | ((bytes[i + 1] ?? 0) << 8) | ((bytes[i + 2] ?? 0) << 16) |
      ((bytes[i + 3] ?? 0) << 24)) >>> 0);
  return { byteLength: bytes.length, words };
}
function decodePack({ byteLength, words }) {
  if (words.length !== packWordCount(byteLength)) throw packErr('wrongCount');
  const all = new Uint8Array(words.length * 4);
  const dv = new DataView(all.buffer);
  words.forEach((w, i) => dv.setUint32(4 * i, w, true));
  for (let i = byteLength; i < all.length; i++) if (all[i] !== 0) throw packErr('nonzeroPadding');
  return all.slice(0, byteLength);
}

/* ------------------------------------------------------------------------------------------- */
function request2Record({ epoch, transportSeq, payload }) {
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
function encodeRequest2(request) {
  return encodeRawFrame({ schemaVersion: SCHEMA_VERSION, records: [request2Record(request)] });
}

/** Request2.parseRecord */
function parseRequest2Record(r) {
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
function decodeRequest2(bytes) {
  const frame = rethrow('Request2', NS.req, () => decodeRawFrame(bytes));
  if (frame.schemaVersion !== SCHEMA_VERSION) throw reqErr('invalidSchema');
  if (frame.records.length !== 1) throw reqErr('invalidRecord');
  return parseRequest2Record(frame.records[0]);
}

function encodeUnitPayload() { return encodeDataPayload({ moduleEpoch: 0, code: Code.unit, term: Term.unit }); }
/** completionSpec (id 11) payload: `(epoch, serial, value)` under completionCode. */
function encodeCompletionPayload({ epoch, serial, value }) {
  return encodeDataPayload({ moduleEpoch: 0, code: completionCode,
    term: Term.pair(epochTerm(epoch), Term.pair(Term.nat(serial), Term.nat(value))) });
}
function decodeCompletionPayload(bytes) {
  const p = decodeDataPayload(bytes);
  if (!codeEqual(p.code, completionCode)) throw new Wire2Error('component', 'code', 'not completionCode');
  const t = p.term;
  if (t.tag !== 'pair' || t.b.tag !== 'pair') throw new Wire2Error('component', 'shape', 'completion shape');
  return { moduleEpoch: p.moduleEpoch, epoch: epochFromTerm(t.a), serial: natOf(t.b.a), value: natOf(t.b.b) };
}
function decodeUnitPayload(bytes) {
  const p = decodeDataPayload(bytes);
  if (p.code.tag !== 'unit' || p.term.tag !== 'unit') throw new Wire2Error('component', 'code', 'not unit payload');
  return { moduleEpoch: p.moduleEpoch };
}
/** Decode one named request payload by transaction id. */
function decodeNamedPayload(messageId, bytes) {
  if (messageId === NAMED.dirtyTxn) return { txn: 'dirtyTxn', ...decodeUnitPayload(bytes) };
  if (messageId === NAMED.completion) return { txn: 'completion', ...decodeCompletionPayload(bytes) };
  return { txn: 'unknown', messageId };
}

function decodeComponentCommand(image) {
  const p = decodeDataPayload(image);
  if (!codeEqual(p.code, composedCommandCode)) throw new Wire2Error('component', 'code', 'not composedCommandCode');
  return { moduleEpoch: p.moduleEpoch, ...componentCommandFromTerm(p.term) };
}
function decodeRejectX(bytes) {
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
function encodeRejectX(fields) {
  const [kind, code, a, b] = fields;
  return encodeRawFrame({ schemaVersion: SCHEMA_VERSION, records: [{ tag: TAG.rejectX, numbers: [kind, code, a, b, 0, 0], texts: [] }] });

}
function unsupportedEventDecode() { throw new Error("event decoding belongs to canonical C"); }

return Object.freeze({encodeRawFrame, decodeRawFrame, encodeDataPayload, decodeDataPayload, packWordCount, encodePack, decodePack, request2Record, encodeRequest2, parseRequest2Record, decodeRequest2, encodeUnitPayload, encodeCompletionPayload, decodeCompletionPayload, decodeUnitPayload, decodeNamedPayload, decodeComponentCommand, decodeRejectX, encodeRejectX});
}
