import { createCanonicalCodec } from './canonical-codec.mjs';
export const LP = Object.freeze({
  GLUE_ABI: 5,
  WIRE_SCHEMA: 3,
  MIN_PUBLIC_CAP: 56,
  MIN_HELD_CAP: 0,
  MAX_FRAME_BYTES: 2147483647,
  PROVISIONAL: Object.freeze({ input: 65536, public: 1048576, held: 1048576 }),
  UINT32_MAX: 0xffffffff,
});

export const LIFECYCLE = Object.freeze({ UNINIT: 0, READY: 1, DISPOSED: 2, INIT_FAILED: 3, RETIRED: 4 });
export const LIFECYCLE_NAME = Object.freeze(['LP_UNINIT', 'LP_READY', 'LP_DISPOSED', 'LP_INIT_FAILED', 'LP_RETIRED']);

export const STATUS = Object.freeze({
  OK: 0, FRAME_REFUSED: 1, FRAME_INSTALLED: 2,
  E_NOT_READY: -1, E_BAD_INPUT_LENGTH: -2, E_BAD_CAPS: -3, E_INIT_FAILED: -4, E_ALREADY_READY: -5,
  E_DISPOSED: -6, E_RETIRED: -7, E_CONTRACT: -8, E_STALE_TOKEN: -9, E_TOKEN_EXHAUSTED: -10,
  E_TERMINAL: -11, E_CONTEXT_MOUNT: -12, E_CONTEXT_GENESIS: -13,
  E_INVALID_HANDLE: -14, E_ALLOCATION: -15,
});
export const STATUS_NAME = Object.freeze(Object.fromEntries(Object.entries(STATUS).map(([k, v]) => [v, `LP_${k}`])));

/** ResultClass `kind` numerals and their dispatch statuses (status-table-v2 `kind_to_dispatch`). */
export const KIND = Object.freeze({ preflight: 0, undecoded: 1, refused: 2, installed: 3, terminal: 4 });
export const KIND_TO_DISPATCH = Object.freeze({ 0: -8, 1: 1, 2: 1, 3: 2, 4: -11 });

/** The current per-instance export surface. */
export const FUNCTIONS = Object.freeze(['lp_open', 'lp_reserve', 'lp_release', 'lp_glue_abi', 'lp_wire_schema', 'lp_ptr_bytes', 'lp_in_cap',
  'lp_public_cap', 'lp_held_cap', 'lp_min_public_cap', 'lp_in_buf', 'lp_lifecycle', 'lp_init',
  'lp_dispose', 'lp_dispatch', 'lp_call_token', 'lp_output_status', 'lp_public_len', 'lp_held_len',
  'lp_public_buf', 'lp_held_buf', 'lp_web_observe_input', 'lp_web_accept', 'lp_web_project', 'lp_web_json_ptr', 'lp_web_json_len', ...['reset','code','term','handle','data','frame','record','number','text','raw','decode','get','span','ptr','len'].map(n => `lp_codec_${n}`)]);

/** Statuses after which the instance is sticky RETIRED (status-table-v2 `errors[*].effect`). */
const RETIRING = new Set([STATUS.E_RETIRED, STATUS.E_CONTRACT, STATUS.E_TOKEN_EXHAUSTED, STATUS.E_TERMINAL]);
/** Statuses that leave READY and the prior context untouched (token still advanced). */
const PREFLIGHT = new Set([STATUS.E_BAD_INPUT_LENGTH, STATUS.E_BAD_CAPS]);
const INIT_FAILURE = new Set([STATUS.E_INIT_FAILED, STATUS.E_CONTEXT_MOUNT, STATUS.E_CONTEXT_GENESIS]);

export class RuntimeError extends Error {
  /** @param {string} code  machine code, e.g. 'LP_E_CONTEXT_MOUNT', 'GlueAbiMismatch', 'HostContract' */
  constructor(code, detail = {}) {
    super(detail.message ?? code);
    this.name = 'RuntimeError';
    this.code = code;
    Object.assign(this, detail);
  }
}

const isU32 = n => typeof n === 'number' && Number.isInteger(n) && n >= 0 && n <= LP.UINT32_MAX;
const s32 = n => n | 0;
const EMPTY = () => new Uint8Array(0);

/**
 * Resolve export functions from an Emscripten module (`_lp_*` + `HEAPU8`) or a raw instance
 * (`{ exports, memory }` / `lp_*` names). Returns `{ fn, heap }` where heap() re-reads the view.
 */
function resolve(module, heapOption) {
  if (!module || typeof module !== 'object') throw new RuntimeError('InvalidModule');
  const exportsObj = module.exports && typeof module.exports === 'object' ? module.exports : null;
  const fn = {};
  for (const name of FUNCTIONS) {
    const f = module[`_${name}`] ?? module[name] ?? exportsObj?.[name] ?? exportsObj?.[`_${name}`];
    if (typeof f !== 'function') throw new RuntimeError('MissingExport', { export: name, message: `missing export ${name}` });
    fn[name] = f;
  }
  // Optional extensions keep old ABI-5 modules loadable; absence refuses HMR / no-ops deferred activation.
  for (const name of ['lp_hmr_save', 'lp_hmr_restore', 'lp_activate_deferred']) {
    const f = module[`_${name}`] ?? module[name] ?? exportsObj?.[name] ?? exportsObj?.[`_${name}`];
    if (typeof f === 'function') fn[name] = f;
  }
  let heap = heapOption;
  if (!heap) {
    const memory = module.memory ?? exportsObj?.memory ?? module.wasmMemory;
    if ('HEAPU8' in module) heap = () => module.HEAPU8;
    else if (memory instanceof WebAssembly.Memory) heap = () => new Uint8Array(memory.buffer);
    else throw new RuntimeError('MissingHeap', { message: 'module exposes neither HEAPU8 nor a WebAssembly.Memory' });
  }
  return { fn, heap };
}

/**
 * Attach a client to an instantiated module. Version queries are exact-equality contracts and run
 * before any lifecycle call. Capacities are instance-reported; callers must not hardcode them, so
 * the provisional sizes are only enforced when `requireProvisionalCaps` is set.
 */
export function attachRuntime(module, { requireProvisionalCaps = false, expectedPtrBytes = 4, heap = null } = {}) {
  const { fn, heap: heapOf } = resolve(module, heap);
  const glueAbi = fn.lp_glue_abi() >>> 0;
  if (glueAbi !== LP.GLUE_ABI) throw new RuntimeError('GlueAbiMismatch', { glueAbi, message: `lp_glue_abi() = ${glueAbi}, expected 5` });
  const wireSchema = fn.lp_wire_schema() >>> 0;
  if (wireSchema !== LP.WIRE_SCHEMA) throw new RuntimeError('WireSchemaMismatch', { wireSchema, message: `lp_wire_schema() = ${wireSchema}, expected 3` });
  const minPublicCap = fn.lp_min_public_cap() >>> 0;
  if (minPublicCap !== LP.MIN_PUBLIC_CAP) throw new RuntimeError('MinPublicCapMismatch', { minPublicCap });
  const ptrBytes = fn.lp_ptr_bytes() >>> 0;
  if (ptrBytes !== 4) throw new RuntimeError('PtrBytesInvalid', { ptrBytes,
    message: 'this web host requires Wasm32 linear-memory pointers' });
  if (expectedPtrBytes !== null && ptrBytes !== expectedPtrBytes) throw new RuntimeError('PtrBytesMismatch', { ptrBytes });
  const handle = fn.lp_open() >>> 0;
  if (!handle) throw new RuntimeError('OpenFailed');
  const global = new Set(['lp_open','lp_glue_abi','lp_wire_schema','lp_ptr_bytes','lp_min_public_cap','lp_activate_deferred']);
  for (const name of [...FUNCTIONS, 'lp_hmr_save', 'lp_hmr_restore', 'lp_activate_deferred']) if (!global.has(name) && fn[name]) {
    const raw = fn[name]; fn[name] = (...args) => raw(handle, ...args);
  }
  const reserveStatus = fn.lp_reserve(65536, 1048576, 1048576);
  if (reserveStatus !== 0) {
    fn.lp_release();
    throw new RuntimeError('ReserveFailed', { status: reserveStatus });
  }
  const caps = Object.freeze({ input: fn.lp_in_cap() >>> 0, public: fn.lp_public_cap() >>> 0, held: fn.lp_held_cap() >>> 0 });
  if (caps.public < LP.MIN_PUBLIC_CAP) throw new RuntimeError('CapsInvalid', { caps });
  const provisional = caps.input === LP.PROVISIONAL.input && caps.public === LP.PROVISIONAL.public &&
    caps.held === LP.PROVISIONAL.held;
  if (requireProvisionalCaps && !provisional) throw new RuntimeError('CapsNotProvisional', { caps });
  return new RuntimeClient(fn, heapOf, Object.freeze({ glueAbi, wireSchema, ptrBytes, minPublicCap, caps, provisional }));
}

/** Convenience: await an Emscripten factory (e.g. `createLakeportRuntime`) and attach. */
export async function loadRuntime(factory, options = {}) {
  if (typeof factory !== 'function') throw new RuntimeError('InvalidFactory');
  return attachRuntime(await factory(options.moduleArgs ?? {}), options);
}

export class RuntimeClient {
  constructor(fn, heap, info) {
    this.fn = fn;
    this.heap = heap;
    this.info = info;
    this.busy = false;
    /** Client-side fault (trap, host-contract violation); the instance must not be trusted afterwards. */
    this.fault = null;
    this.lastToken = 0;
    this.codec = createCanonicalCodec(this);
  }

  #canonical(kind, argument = 0) {
    if (!isU32(argument)) throw new RangeError('canonical argument must be UInt32');
    if (this.fault) throw new RuntimeError('ClientFaulted');
    if (this.busy) { this.#reentry('canonical'); throw new RuntimeError('Reentry'); }
    this.busy = true;
    try {
      if (kind === 0) {
        const status = s32(this.fn.lp_web_accept(argument));
        if (status !== STATUS.OK) throw new RuntimeError(STATUS_NAME[status] ?? 'CanonicalAccept', { status });
      }
      const nonce = this.fn.lp_web_project(kind, argument) >>> 0;
      if (!nonce) throw new RuntimeError('CanonicalProjection');
      const ptr = this.fn.lp_web_json_ptr(nonce) >>> 0;
      const len = this.fn.lp_web_json_len(nonce) >>> 0;
      const heap = this.heap();
      if (!ptr || !len || !(heap instanceof Uint8Array) || ptr > heap.length || len > heap.length - ptr)
        throw new RuntimeError('CanonicalBounds');
      return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(heap.slice(ptr, ptr + len)));
    } catch (error) {
      if (!(error instanceof RuntimeError)) this.fault = { code: 'CanonicalFault', message: String(error?.message ?? error) };
      throw error;
    } finally { this.busy = false; }
  }
  canonicalObserveInput(id, generation, text) {
    if (!isU32(id) || !isU32(generation) || typeof text !== 'string') throw new RuntimeError('ObservationArgument');
    // TextEncoder replaces lone surrogates; reject them before encoding.
    for(let i=0;i<text.length;i++) { const u=text.charCodeAt(i);
      if(u>=0xd800 && u<=0xdbff) { const v=text.charCodeAt(++i);if(!(v>=0xdc00 && v<=0xdfff))throw new RuntimeError('ObservationUTF16'); }
      else if(u>=0xdc00 && u<=0xdfff)throw new RuntimeError('ObservationUTF16');
    }
    if(this.fault || this.busy)throw new RuntimeError('ObservationUnavailable');
    const bytes=new TextEncoder().encode(text);
    if(bytes.length>this.info.caps.input && this.reserve(bytes.length,this.info.caps.public,this.info.caps.held)!==STATUS.OK)throw new RuntimeError('ObservationReserve');
    const ptr=this.fn.lp_in_buf()>>>0, heap=this.heap();
    if(!ptr || ptr>heap.length || bytes.length>heap.length-ptr)throw new RuntimeError('ObservationBounds');
    heap.set(bytes,ptr);
    const status=s32(this.fn.lp_web_observe_input(id,generation,bytes.length));
    if(status!==STATUS.OK)throw new RuntimeError('ObservationRejected',{status});
  }
  acceptCanonical(token) { return this.#canonical(0, token); }
  canonicalNode(id) { return this.#canonical(1, id); }
  canonicalRoots() { return this.#canonical(2); }
  canonicalIds() { return this.#canonical(3); }
  canonicalRouters() { return this.#canonical(4); }

  reserve(input, publicCap, held) {
    if (![input, publicCap, held].every(isU32)) throw new RangeError('capacities must be UInt32');
    const status = this.fn.lp_reserve(input, publicCap, held);
    if (status === STATUS.OK) {
      const caps = Object.freeze({ input, public: publicCap, held });
      const provisional = input === LP.PROVISIONAL.input && publicCap === LP.PROVISIONAL.public && held === LP.PROVISIONAL.held;
      this.info = Object.freeze({ ...this.info, caps, provisional });
    }
    return status;
  }
  checkpoint() {
    if (this.busy || this.fault || !this.fn.lp_hmr_save) throw new RuntimeError('HmrUnavailable');
    this.busy = true;
    try {
      const n = this.fn.lp_hmr_save() | 0;
      if (n < 0 || n > this.info.caps.input) throw new RuntimeError('HmrCheckpointRefused');
      if (n === 0) return EMPTY();
      const ptr = this.fn.lp_in_buf() >>> 0, heap = this.heap();
      if (!ptr || ptr > heap.length || n > heap.length-ptr) throw new RuntimeError('HmrCheckpointBounds');
      return heap.slice(ptr, ptr+n);
    } finally { this.busy = false; }
  }
  restore(bytes, reload) {
    if (this.busy || this.fault || !this.fn.lp_hmr_restore || !isU32(reload) || !reload ||
        !(bytes instanceof Uint8Array) || bytes.length > this.info.caps.input)
      throw new RuntimeError('HmrRestoreRefused');
    this.busy = true;
    try {
      if (bytes.length) {
        const ptr = this.fn.lp_in_buf() >>> 0, heap = this.heap();
        if (!ptr || ptr > heap.length || bytes.length > heap.length-ptr) throw new RuntimeError('HmrRestoreBounds');
        heap.set(bytes, ptr);
      }
      if ((this.fn.lp_hmr_restore(bytes.length, reload)|0) !== 0) throw new RuntimeError('HmrMigrationRefused');
    } finally { this.busy = false; }
  }
  release() { return this.fn.lp_release(); }
  activateDeferred(routeTag = 1) {
    if (this.fault || typeof this.fn.lp_activate_deferred !== 'function') return 0;
    return this.fn.lp_activate_deferred(routeTag >>> 0) | 0;
  }
  lifecycle() {
    const value = this.fn.lp_lifecycle() >>> 0;
    return value;
  }
  lifecycleName(value = this.lifecycle()) { return LIFECYCLE_NAME[value] ?? `LP_LIFECYCLE_${value}`; }
  callToken() { return this.fn.lp_call_token() >>> 0; }

  #status(kind, status, extra = {}) {
    const lifecycle = this.lifecycle();
    const ok = status === STATUS.OK || status === STATUS.FRAME_REFUSED || status === STATUS.FRAME_INSTALLED;
    const result = { kind, status, statusName: STATUS_NAME[status] ?? `LP_STATUS_${status}`, ok,
      lifecycle, lifecycleName: this.lifecycleName(lifecycle), ...extra };
    if (!ok) result.error = new RuntimeError(result.statusName, { status, lifecycle });
    return Object.freeze(result);
  }
  #trap(where, error) {
    this.fault = { code: 'Trap', where, message: String(error?.message ?? error) };
    // A trapped call leaves the C busy flag set; observing lp_lifecycle() retires the instance.
    let lifecycle = null;
    try { lifecycle = this.lifecycle(); } catch { /* still trapping */ }
    return Object.freeze({ kind: where, status: STATUS.E_RETIRED, statusName: 'LP_E_RETIRED', ok: false,
      trapped: true, lifecycle, lifecycleName: lifecycle === null ? 'unknown' : this.lifecycleName(lifecycle),
      error: new RuntimeError('Trap', { where, message: this.fault.message }) });
  }
  #reentry(where) {
    // No BUSY state: lp_lifecycle() retires the instance if observed while busy.
    try { this.fn.lp_lifecycle(); } catch { /* ignore */ }
    this.fault = { code: 'Reentry', where };
    return this.#status(where, STATUS.E_RETIRED, { reentry: true });
  }

  /** lp_init: single-shot. Returns a structured status; with `throwOnError` throws RuntimeError. */
  init({ throwOnError = false } = {}) {
    if (this.busy) return this.#reentry('init');
    this.busy = true;
    let status;
    try { status = s32(this.fn.lp_init()); }
    catch (e) { this.busy = false; return this.#trap('init', e); }
    this.busy = false;
    const r = this.#status('init', status, {
      initFailure: INIT_FAILURE.has(status),
      stage: status === STATUS.E_CONTEXT_MOUNT ? 'mount' : status === STATUS.E_CONTEXT_GENESIS ? 'genesis'
        : status === STATUS.E_INIT_FAILED ? 'moduleInitializer' : null });
    if (status === STATUS.OK && r.lifecycle !== LIFECYCLE.READY) {
      this.fault = { code: 'HostContract', where: 'init', message: 'LP_OK without READY' };
    }
    if (throwOnError && !r.ok) throw r.error;
    return r;
  }

  /** lp_dispose. Protocol-retired replies are decoded by Host2, which then calls this. */
  dispose({ throwOnError = false } = {}) {
    if (this.busy) return this.#reentry('dispose');
    this.busy = true;
    let status;
    try { status = s32(this.fn.lp_dispose()); }
    catch (e) { this.busy = false; return this.#trap('dispose', e); }
    this.busy = false;
    const r = this.#status('dispose', status);
    if (throwOnError && !r.ok) throw r.error;
    return r;
  }

  /**
   * Reserve the complete request and requested outputs before copying. Allocation
   * failure is explicit and preserves the previously published packet.
   */
  dispatch(requestBytes, { publicCap = 65536, heldCap = 65536 } = {}) {
    if (!(requestBytes instanceof Uint8Array)) throw new TypeError('dispatch expects a Uint8Array');
    return this.#dispatch(requestBytes, requestBytes.byteLength, publicCap, heldCap);
  }
  /** Test/inspection helper: dispatch a declared length without copying any bytes (e.g. -2 preflight). */
  dispatchRawLength(length, { publicCap = 65536, heldCap = 65536 } = {}) {
    return this.#dispatch(null, length, publicCap, heldCap);
  }

  #dispatch(bytes, length, publicCap, heldCap) {
    if (!isU32(length) || !isU32(publicCap) || !isU32(heldCap)) throw new RangeError('length and caps must be UInt32');
    if (this.fault) {
      return Object.freeze({ kind: 'dispatch', status: STATUS.E_RETIRED, statusName: 'LP_E_RETIRED', ok: false,
        refusedByClient: true, fault: this.fault, error: new RuntimeError('ClientFaulted', { fault: this.fault }) });
    }
    if (this.busy) return this.#reentry('dispatch');
    this.busy = true;
    const tokenBefore = this.callToken();
    let status, bufferBefore = null;
    try {
      if (bytes && (length > this.fn.lp_in_cap() || publicCap > this.fn.lp_public_cap() || heldCap > this.fn.lp_held_cap())) {
        const r = this.reserve(Math.max(length, this.fn.lp_in_cap()),
          Math.max(publicCap, this.fn.lp_public_cap()), Math.max(heldCap, this.fn.lp_held_cap()));
        if (r !== 0) { this.busy = false; return this.#status('reserve', r); }
      }
      if (bytes && length <= this.fn.lp_in_cap() && length > 0) {
        const inPtr = this.fn.lp_in_buf() >>> 0;
        const view = this.heap(); // fresh view: never hold one across an export call
        if (inPtr === 0 || inPtr + length > view.length) {
          this.busy = false;
          this.fault = { code: 'HostContract', where: 'inputPointer', inPtr };
          return Object.freeze({ kind: 'dispatch', status: STATUS.E_CONTRACT, statusName: 'HOST_INPUT_POINTER', ok: false,
            error: new RuntimeError('HostContract', { where: 'inputPointer', inPtr }) });
        }
        view.set(bytes, inPtr);
      }
      bufferBefore = this.heap().buffer;
      status = s32(this.fn.lp_dispatch(length >>> 0, publicCap >>> 0, heldCap >>> 0));
    } catch (e) { this.busy = false; return this.#trap('dispatch', e); }

    try {
      const token = this.callToken();
      this.lastToken = token;
      const common = { tokenBefore, token, publicCap, heldCap, requestLength: length };
      if (status === STATUS.FRAME_REFUSED || status === STATUS.FRAME_INSTALLED) {
        if (token === 0 || token !== ((tokenBefore + 1) >>> 0)) return this.#hostContract('tokenNotAdvanced', status, common);
        const packet = this.#copyPacket(token, status, publicCap, heldCap);
        if (packet.violation) return this.#hostContract(packet.violation, status, { ...common, ...packet });
        return this.#status('dispatch', status, { ...common, class: status === STATUS.FRAME_REFUSED ? 'refused' : 'installed',
          publicBytes: packet.publicBytes, heldBytes: packet.heldBytes,
          memoryGrew: bufferBefore !== null && bufferBefore !== this.heap().buffer });
      }
      const extra = { ...common, publicBytes: EMPTY(), heldBytes: EMPTY() };
      if (PREFLIGHT.has(status)) {
        extra.class = 'preflight';
        extra.tokenAdvanced = token === ((tokenBefore + 1) >>> 0); // status-table-v2: token advances before preflight
        extra.contextUntouched = true;
      } else if (RETIRING.has(status)) extra.class = 'retired';
      else if (status === STATUS.OK) return this.#hostContract('okFromDispatch', status, common);
      else extra.class = 'error';
      return this.#status('dispatch', status, extra);
    } catch (e) { return this.#trap('dispatchOutputs', e); }
    finally { this.busy = false; }
  }

  #hostContract(where, status, extra) {
    this.fault = { code: 'HostContract', where };
    return Object.freeze({ kind: 'dispatch', status, statusName: STATUS_NAME[status], ok: false, hostContract: where,
      ...extra, error: new RuntimeError('HostContract', { where, status }) });
  }

  /** Token-checked packet copy. Re-reads HEAPU8 after every export call. */
  #copyPacket(token, status, publicCap, heldCap) {
    const before = s32(this.fn.lp_output_status(token));
    if (before !== status) return { violation: 'outputStatusBefore', outputStatus: before };
    const publicLen = this.fn.lp_public_len(token) >>> 0;
    const heldLen = this.fn.lp_held_len(token) >>> 0;
    const publicPtr = this.fn.lp_public_buf(token) >>> 0;
    const heldPtr = this.fn.lp_held_buf(token) >>> 0;
    const sizes = { publicLen, heldLen, publicPtr, heldPtr };
    if (status === STATUS.FRAME_REFUSED) {
      if (publicLen !== LP.MIN_PUBLIC_CAP || heldLen !== 0) return { violation: 'refusedSizes', ...sizes };
    } else if (publicLen < 1 || publicLen > publicCap || heldLen > heldCap ||
      publicLen > this.info.caps.public || heldLen > this.info.caps.held) return { violation: 'installedSizes', ...sizes };
    if (publicPtr === 0) return { violation: 'publicPointer', ...sizes };
    if ((heldLen === 0) !== (heldPtr === 0)) return { violation: 'heldPointer', ...sizes };
    const view = this.heap(); // fresh: lp_dispatch may have grown (and detached) memory
    if (publicPtr + publicLen > view.length || heldPtr + heldLen > view.length) return { violation: 'outOfBounds', ...sizes };
    const publicBytes = view.slice(publicPtr, publicPtr + publicLen);
    const heldBytes = heldLen === 0 ? EMPTY() : view.slice(heldPtr, heldPtr + heldLen);
    const after = s32(this.fn.lp_output_status(token));
    if (after !== status) return { violation: 'outputStatusAfter', outputStatus: after };
    return { publicBytes, heldBytes, ...sizes };
  }

  /** Inspect a token's packet without copying (stale tokens yield -9 and zero lengths/pointers). */
  packet(token) {
    return Object.freeze({ token, outputStatus: s32(this.fn.lp_output_status(token)),
      publicLen: this.fn.lp_public_len(token) >>> 0, heldLen: this.fn.lp_held_len(token) >>> 0,
      publicPtr: this.fn.lp_public_buf(token) >>> 0, heldPtr: this.fn.lp_held_buf(token) >>> 0 });
  }

  telemetry() {
    let lifecycle = null, token = null;
    try { lifecycle = this.lifecycle(); token = this.callToken(); } catch { /* trapped */ }
    return Object.freeze({ glueAbi: this.info.glueAbi, wireSchema: this.info.wireSchema, ptrBytes: this.info.ptrBytes,
      caps: this.info.caps, provisionalCaps: this.info.provisional, lifecycle,
      lifecycleName: lifecycle === null ? 'unknown' : this.lifecycleName(lifecycle), token, fault: this.fault });
  }
}
