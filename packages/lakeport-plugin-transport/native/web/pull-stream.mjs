// Resource policy: canonical effects admit 1048576 bytes; reserve 1024
// bytes for LPDT/plugin metadata. Scoped base64 reads reserve another 512
// bytes: wire permits 785280 decoded bytes; the 1MiB owner queue divided
// across four handles permits 262144, so advertised reads use their minimum.
// Owner/queue caps
// remain independent; exceeding a budget refuses the whole operation.
// Trusted fetch/ReadableStream glue. Pulls only when the Lean consumer asks.
// Existing request.v1/capabilities.v1 remain unchanged. No host-owner ABI change.
export function createPullStreamController({ fetchImpl, request, join, fields, bytes64, error }) {
  const streams = new Map(), failures = new Map();
  const limitChunk = 131072, limitRead = 262144;
  let ownedLeases = 0;
  const releaseLease = op => {
    if (op.owned && op.closed && op.inflight === 0 && op.cleanupDone && !op.leaseReleased) {
      op.leaseReleased = true; ownedLeases--;
    }
  };
  const retire = (op, failure, remember = true) => {
    if (op.closed) return;
    op.closed = true; op.failure = failure; streams.delete(op.id); clearTimeout(op.timer);
    op.unregister?.(); op.unregister = null;
    if (failure && remember) {
      failures.set(op.id, failure);
      if (failures.size > 16) failures.delete(failures.keys().next().value);
    }
    if (failure) { op.waiter?.(failure); op.waiter = null; op.ac.abort(); }
    if (op.reader) {
      const reader = op.reader;
      Promise.resolve().then(() => reader.cancel()).catch(() => {}).finally(() => {
        try { reader.releaseLock(); } catch { /* in-progress read retains its lock until settled */ }
        op.cleanupDone = true; releaseLease(op);
      });
    } else op.cleanupDone = true;
    op.buffer = null;
    releaseLease(op);
  };
  // Only one waiter exists. Unlike repeatedly racing a never-settled promise,
  // this does not accumulate one cancellation reaction per chunk.
  const waiting = (op, promise) => new Promise((resolve, reject) => {
    op.inflight++;
    op.waiter = reject;
    Promise.resolve(promise).then(async value => {
      op.waiter = null;
      if (op.failure) {
        if (value?.body?.cancel) { try { await value.body.cancel(); } catch { /* original cancellation retained */ } }
        reject(op.failure);
      } else resolve(value);
    }, e => { op.waiter = null; reject(op.failure ?? e); }).finally(() => {
      op.inflight--; releaseLease(op);
    });
  });
  const available = () => typeof fetchImpl === 'function' && typeof globalThis.ReadableStream === 'function' && typeof globalThis.crypto?.randomUUID === 'function';
  const methods = {
    'capabilities.stream.v1'() { return available() ? 'http-pull.v1' : ''; },
    'open.stream.v1'(raw) { return open(raw); },
    async 'read.stream.v1'(raw) {
      return read(raw);
    },
    'close.stream.v1'(id) {
      const op = streams.get(id); if (!op) { failures.delete(id); return '0'; }
      retire(op, error(5, 'CANCELLED_UNKNOWN_OUTCOME'), false); return '1';
    },
  };
  async function open(raw, owner) {
      const r = request(raw);
      if (!available()) throw error(4, 'pull streaming unavailable');
      if (streams.size >= 4) throw error(4, 'STREAM_HANDLE_LIMIT');
      if (owner && ownedLeases >= 4) throw error(4, 'STREAM_CLEANUP_PENDING_LIMIT');
      const op = { id: globalThis.crypto.randomUUID(), ac: new AbortController(), reader: null,
        closed: false, failure: null, waiter: null, pending: false, buffer: null,
        offset: 0, received: 0, delivered: 0, maxBytes: r.maxBytes, timer: null,
        owned: !!owner, inflight: 1, cleanupDone: false, leaseReleased: false, unregister: null };
      if (owner) ownedLeases++;
      streams.set(op.id, op);
      op.timer = setTimeout(() => retire(op, error(6, 'TIMEOUT_UNKNOWN_OUTCOME')), r.timeoutMs);
      // Registration is synchronous and may revoke immediately. No request starts
      // if disposal won before registration; the lease survives until cleanup.
      if (owner) op.unregister = owner.register(() => retire(op, error(5, 'OWNER_REVOKED_UNKNOWN_OUTCOME'), false));
      try {
        if (op.failure) throw op.failure;
        const res = await waiting(op, fetchImpl(r.url, { method: r.method, headers: r.headers,
          body: ['GET','HEAD'].includes(r.method) ? undefined : r.bytes,
          credentials: 'omit', redirect: r.redirect, signal: op.ac.signal }));
        if (op.failure) {
          try { await res.body?.cancel(); } catch { /* preserve owner/deadline failure */ }
          throw op.failure;
        }
        op.reader = res.body?.getReader() ?? null;
        const headers = [];
        res.headers.forEach((v,k) => { if (k.toLowerCase() !== 'set-cookie') headers.push(join([k,v,''])); });
        const wire = join([op.id, String(res.status), res.url, headers.join('')]);
        if (new TextEncoder().encode(wire).length > 1047552) throw error(6, 'RESPONSE_HEADERS_LIMIT');
        return wire;
      } catch (e) {
        const failure = op.failure ?? (e?.code === 6 ? e : error(6, 'NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME'));
        retire(op, failure); throw failure;
      } finally { op.inflight--; releaseLease(op); }
    }
    async function read(raw) {
      if (raw.length > 256) throw error(3, 'read wire limit');
      const [id, count] = fields(raw, 2);
      if (!/^[1-9][0-9]*$/.test(count) || !Number.isSafeInteger(+count) || +count > limitRead) throw error(3, 'read maxBytes must be 1...262144');
      const op = streams.get(id);
      if (!op || op.closed) {
        const failure = failures.get(id); failures.delete(id);
        throw failure ?? error(4, 'UNKNOWN_OR_RETIRED_STREAM');
      }
      if (op.pending) throw error(3, 'ONE_PENDING_READ_PER_STREAM');
      op.pending = true;
      try {
        let emptyChunks = 0;
        while (!op.buffer || op.offset === op.buffer.length) {
          op.buffer = null; op.offset = 0;
          const part = op.reader ? await waiting(op, op.reader.read()) : { done: true };
          if (op.failure) throw op.failure;
          if (part.done) {
            const offset = op.delivered; retire(op, null);
            return join([String(offset), '1', '']);
          }
          if (!(part.value instanceof Uint8Array)) throw error(6, 'INVALID_BINARY_CHUNK');
          if (part.value.byteLength > limitChunk || part.value.buffer.byteLength > limitChunk) throw error(6, 'STREAM_BUFFER_LIMIT');
          if (part.value.length === 0 && ++emptyChunks > 16) throw error(6, 'STREAM_EMPTY_CHUNK_LIMIT');
          op.received += part.value.length;
          if (op.received > op.maxBytes) throw error(6, 'RESPONSE_LIMIT');
          op.buffer = part.value;
        }
        const offset = op.delivered;
        const end = Math.min(op.offset + +count, op.buffer.length);
        const body = bytes64(op.buffer.subarray(op.offset, end));
        op.delivered += end - op.offset; op.offset = end;
        return join([String(offset), '0', body]);
      } catch (e) {
        const failure = op.failure ?? ([3,4,6].includes(e?.code) ? e : error(6, 'NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME'));
        retire(op, failure); throw failure;
      } finally { op.pending = false; }
    }
  return { methods, openOwned: open };
}

export function createPullStreamMethods(config) { return createPullStreamController(config).methods; }
