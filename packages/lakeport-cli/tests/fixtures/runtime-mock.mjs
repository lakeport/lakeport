/** Synthetic host ABI model for coordinator tests. It is not compiled Lean evidence. */
import {CanonicalHost} from './canonical-host.mjs';
import {fixtureRequest as decodeRequest2} from './schema3.mjs';
import { LP, LIFECYCLE as LIFE, STATUS as S } from '../../web-runtime/runtime-abi.mjs';
export function createMockRuntime({ root, initFails = false } = {}) {
  const memory = new WebAssembly.Memory({ initial: 64, maximum: 4096 });
  const instances = new Map(); let nextId = 1, nextPtr = 1024, latest;
  const heap = () => new Uint8Array(memory.buffer);
  function alloc(n) {
    const p = nextPtr; const end = p + n;
    if (end > memory.buffer.byteLength) memory.grow(Math.ceil((end - memory.buffer.byteLength) / 65536));
    nextPtr = end; return n ? p : 0;
  }
  function invalidate(m) { m.packet = null; }
  function guard(m) {
    if (!m) return S.E_BAD_INPUT_LENGTH;
    if (m.busy) { m.lifecycle = LIFE.RETIRED; invalidate(m); return S.E_RETIRED; }
    if (m.lifecycle === LIFE.DISPOSED) return S.E_DISPOSED;
    if (m.lifecycle === LIFE.RETIRED) return S.E_RETIRED;
    if (m.lifecycle === LIFE.INIT_FAILED) return m.sticky;
    return 0;
  }
  function packet(id, token) { const m = instances.get(id); return m && m.lifecycle === LIFE.READY && !m.busy && token && m.packet?.token === token ? m : null; }
  const module = {
    get HEAPU8() { return heap(); }, memory,
    get __model() { return latest; },
    _lp_glue_abi: () => LP.GLUE_ABI, _lp_wire_schema: () => LP.WIRE_SCHEMA,
    _lp_ptr_bytes: () => 4, _lp_min_public_cap: () => LP.MIN_PUBLIC_CAP,
    _lp_open() { const m = { lifecycle: LIFE.UNINIT, token: 0, busy: false, ctx: null, canonical: new CanonicalHost(), packet: null, caps: { input: 0, public: 0, held: 0 }, pointers: {} }; const id = nextId++; instances.set(id, m); latest = m; return id; },
    _lp_reserve(id, input, pub, held) {
      const m = instances.get(id); const g = guard(m); if (g) return g;
      if (![input, pub, held].every(n => Number.isInteger(n) && n >= 0 && n <= 0x7fffffff) || pub < LP.MIN_PUBLIC_CAP) return S.E_BAD_CAPS;
      const caps = { input, public: pub, held }; const pointers = {};
      for (const key of Object.keys(caps)) pointers[key] = alloc(caps[key]);
      m.caps = caps; m.pointers = pointers; invalidate(m); return 0;
    },
    _lp_release(id) { const m = instances.get(id); if (!m || m.lifecycle === LIFE.READY || m.busy) return S.E_CONTRACT; instances.delete(id); return 0; },
    _lp_in_cap: id => instances.get(id)?.caps.input ?? 0,
    _lp_public_cap: id => instances.get(id)?.caps.public ?? 0,
    _lp_held_cap: id => instances.get(id)?.caps.held ?? 0,
    _lp_in_buf: id => instances.get(id)?.pointers.input ?? 0,
    _lp_lifecycle(id) { const m = instances.get(id); if (m?.busy) { m.lifecycle = LIFE.RETIRED; invalidate(m); } return m?.lifecycle ?? LIFE.DISPOSED; },
    _lp_init(id) {
      const m = instances.get(id); const g = guard(m); if (g) return g;
      if (m.lifecycle === LIFE.READY) return S.E_ALREADY_READY;
      if (initFails) { m.lifecycle = LIFE.INIT_FAILED; return m.sticky = S.E_INIT_FAILED; }
      m.busy = true; const created = root.create(); m.busy = false;
      if (!created.ok) { m.lifecycle = LIFE.INIT_FAILED; return m.sticky = created.stage === 'mount' ? S.E_CONTEXT_MOUNT : S.E_CONTEXT_GENESIS; }
      m.ctx = created.ctx; m.lifecycle = LIFE.READY; return 0;
    },
    _lp_dispose(id) { const m = instances.get(id); const g = guard(m); if (g) return g; if (m.lifecycle !== LIFE.READY) return S.E_NOT_READY; invalidate(m); m.ctx = null; m.lifecycle = LIFE.DISPOSED; return 0; },
    _lp_dispatch(id, length, pubCap, heldCap) {
      const m = instances.get(id); const g = guard(m); if (g) return g;
      if (m.lifecycle !== LIFE.READY) return S.E_NOT_READY;
      invalidate(m);
      if (m.token === 0xffffffff) { m.lifecycle = LIFE.RETIRED; return S.E_TOKEN_EXHAUSTED; }
      m.token++;
      if (length > m.caps.input) return S.E_BAD_INPUT_LENGTH;
      if (pubCap < LP.MIN_PUBLIC_CAP || pubCap > m.caps.public || heldCap > m.caps.held) return S.E_BAD_CAPS;
      m.request=decodeRequest2(heap().slice(m.pointers.input,m.pointers.input+length));
      m.busy = true;
      const result = root.step(m.ctx, heap().slice(m.pointers.input, m.pointers.input + length), pubCap, heldCap);
      if (m.lifecycle === LIFE.RETIRED) { m.busy = false; return S.E_RETIRED; }
      const pub = result.pub ?? new Uint8Array(), held = result.held ?? new Uint8Array();
      const refused = result.kind === 1 || result.kind === 2;
      if (result.kind === 4 || (result.kind !== 3 && !refused) || pub.length > pubCap || held.length > heldCap ||
          (refused && (pub.length !== LP.MIN_PUBLIC_CAP || held.length))) {
        m.lifecycle = LIFE.RETIRED; m.busy = false; return result.kind === 4 ? S.E_TERMINAL : S.E_CONTRACT;
      }
      heap().set(pub, m.pointers.public); heap().set(held, m.pointers.held);
      if (!refused) m.ctx = result.next;
      m.packet = { token: m.token, status: refused ? S.FRAME_REFUSED : S.FRAME_INSTALLED, pubLen: pub.length, heldLen: held.length };
      m.busy = false; return m.packet.status;
    },
    _lp_web_observe_input(id,node,gen,n) {const m=instances.get(id);try{m.canonical.canonicalObserveInput(node,gen,new TextDecoder().decode(heap().slice(m.pointers.input,m.pointers.input+n)));return 0;}catch{return S.E_CONTRACT;}},
    _lp_web_accept(id,token) {const m=packet(id,token);if(!m)return S.E_STALE_TOKEN;try{m.canonical.accept(heap().slice(m.pointers.public,m.pointers.public+m.packet.pubLen),heap().slice(m.pointers.held,m.pointers.held+m.packet.heldLen),m.request.epoch,m.request.transportSeq,m.packet.status===S.FRAME_REFUSED);return 0;}catch(e){m.canonicalError=e;return S.E_CONTRACT;}},
    _lp_web_project(id,kind,arg){const m=instances.get(id);if(!m)return 0;try{const bytes=new TextEncoder().encode(JSON.stringify(m.canonical.query(kind,arg)));m.projection={ptr:alloc(bytes.length),len:bytes.length,nonce:(m.projection?.nonce??0)+1};heap().set(bytes,m.projection.ptr);return m.projection.nonce;}catch{return 0;}},
    _lp_web_json_ptr(id,nonce){const p=instances.get(id)?.projection;return p?.nonce===nonce?p.ptr:0;},
    _lp_web_json_len(id,nonce){const p=instances.get(id)?.projection;return p?.nonce===nonce?p.len:0;},
    _lp_call_token: id => instances.get(id)?.token ?? 0,
    _lp_output_status: (id, token) => packet(id, token)?.packet.status ?? S.E_STALE_TOKEN,
    _lp_public_len: (id, token) => packet(id, token)?.packet.pubLen ?? 0,
    _lp_held_len: (id, token) => packet(id, token)?.packet.heldLen ?? 0,
    _lp_public_buf: (id, token) => packet(id, token)?.pointers.public ?? 0,
    _lp_held_buf: (id, token) => packet(id, token)?.packet.heldLen ? packet(id, token).pointers.held : 0,
  };
  // Opt-in synthetic checkpoint boundary for ownership/coordinator tests.
  // Real compiled Lean migration is exercised separately by hmr_checkpoint.
  if (root.checkpoint && root.restore) {
    module._lp_hmr_save = id => {
      const m=instances.get(id); if(!m || guard(m) || m.lifecycle!==LIFE.READY)return -1;
      const bytes=root.checkpoint(m.ctx); if(!(bytes instanceof Uint8Array)||bytes.length>m.caps.input)return -1;
      heap().set(bytes,m.pointers.input);return bytes.length;
    };
    module._lp_hmr_restore = (id,length,reload) => {
      const m=instances.get(id);if(!m||guard(m)||m.lifecycle!==LIFE.READY||m.token||length>m.caps.input||!reload)return -1;
      const ctx=root.restore(heap().slice(m.pointers.input,m.pointers.input+length),reload);
      if(ctx===null)return -1;m.ctx=ctx;return 0;
    };
  }
  for (const n of ['reset','code','term','handle','data','frame','record','number','text','raw','decode','get','span','ptr','len'])
    module[`_lp_codec_${n}`] = () => { throw new Error(`unused mock codec export ${n}`); };
  return module;
}
