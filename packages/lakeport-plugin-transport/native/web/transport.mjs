// Resource policy: canonical effects admit 1048576 bytes; reserve 1024
// bytes for LPDT/plugin metadata. Scoped base64 reads reserve another 512
// bytes: wire permits 785280 decoded bytes; the 1MiB owner queue divided
// across four handles permits 262144, so advertised reads use their minimum.
// Owner/queue caps
// remain independent; exceeding a budget refuses the whole operation.
import { createPullStreamController } from './pull-stream.mjs';
import { createScopedStream } from './scoped-stream.mjs';
import { createTransferV2 } from './transfer-v2.mjs';
import { createWebSocketV2 } from './ws-v2.mjs';
// Versioned transport host glue; app decisions still execute in compiled Lean.
export const pack = (a, b) => a.replaceAll('\\', '\\\\').replaceAll('|', '\\p') + '|' + b;
export function take(s) {
  let a = '';
  for (let i = 0; i < s.length; i++) {
    const c = s[i];
    if (c === '|') return [a, s.slice(i + 1)];
    if (c === '\\') {
      const n = s[++i];
      if (n !== '\\' && n !== 'p') throw error(3, 'invalid wire escape');
      a += n === 'p' ? '|' : '\\';
    } else a += c;
  }
  throw error(3, 'missing wire field');
}
export function fields(s, count) {
  const out = [];
  for (let i = 1; i < count; i++) { const [a, rest] = take(s); out.push(a); s = rest; }
  return [...out, s];
}
export const join = a => a.reduceRight((tail, x, i) => i === a.length - 1 ? x : pack(x, tail), '');
export const error = (code, message) => Object.assign(new Error(message), { code });
export function bytes64(bytes) {
  let s = '';
  for (let i = 0; i < bytes.length; i += 8192) s += String.fromCharCode(...bytes.subarray(i, i + 8192));
  return btoa(s);
}
export function from64(s) {
  if (s.length % 4 || !/^[A-Za-z0-9+/]*={0,2}$/.test(s)) throw error(3, 'invalid base64');
  const b = Uint8Array.from(atob(s), c => c.charCodeAt(0));
  if (bytes64(b) !== s) throw error(3, 'noncanonical base64');
  return b;
}
export function request(raw) {
  if (new TextEncoder().encode(raw).length > 1047552) throw error(3, 'request wire limit');
  const [id, method, url, headers, body, timeout, limit, redirect, cookies] = fields(raw, 9);
  if (!/^[A-Za-z0-9_-]{1,64}$/.test(id) || !['GET','HEAD','POST','PUT','PATCH','DELETE','OPTIONS'].includes(method)) throw error(3, 'invalid id or method');
  let u; try { u = new URL(url); } catch { throw error(3, 'invalid URL'); }
  if (!['https:', 'http:'].includes(u.protocol) || u.username || u.password) throw error(3, 'HTTP URL required without userinfo');
  const number = (v, max) => {
    if (!/^[1-9][0-9]*$/.test(v) || !Number.isSafeInteger(+v) || +v > max) throw error(3, 'invalid bound');
    return +v;
  };
  const timeoutMs = number(timeout, 300000), maxBytes = number(limit, 8388608);
  if (!['follow','error'].includes(redirect) || cookies !== 'omit') throw error(4, 'v1 supports follow/error and isolated omit cookies only');
  const hs = [];
  let rest = headers;
  while (rest) {
    let k, v; [k, rest] = take(rest); [v, rest] = take(rest);
    if (!/^[!#$%&'*+.^_`|~0-9A-Za-z-]+$/.test(k) || /[\r\n\x00]/.test(v)) throw error(3, 'invalid header');
    if (/^(cookie|cookie2|host|content-length|connection|transfer-encoding|authorization|proxy-authorization)$/i.test(k)) throw error(4, 'v1 rejects ambient/security-sensitive headers');
    hs.push([k, v]);
  }
  if (hs.length > 128 || headers.length > 65536) throw error(3, 'header limit');
  const bytes = from64(body);
  if (bytes.length > maxBytes || (['GET','HEAD'].includes(method) && bytes.length)) throw error(3, 'body limit or GET/HEAD body');
  return { id, method, url, headers: hs, bytes, timeoutMs, maxBytes, redirect };
}
export function createTransport(fetchImpl = globalThis.fetch, WebSocketImpl = globalThis.WebSocket) {
  const active = new Map();
  const pull = createPullStreamController({ fetchImpl, request, join, fields, bytes64, error });
  const scoped = createScopedStream({ controller:pull, fields, join, error });
  const transferV2 = createTransferV2({ fetchImpl, bytes64, from64, error });
  const wsV2 = createWebSocketV2({ WebSocketImpl, bytes64, from64, error });
  return {
    id: 'dev.lakeport.transport',
    streams: { ...scoped.streams, ...transferV2.streams, ...wsV2.streams },
    methods: {
      ...pull.methods,
      ...scoped.methods,
      ...transferV2.methods,
      ...wsV2.methods,
      'capabilities.v1'() { return typeof fetchImpl === 'function' ? 'http-binary.v1' : ''; },
      'cancel.v1'(id) { const op = active.get(id); if (op) { op.cancelled = true; op.ac.abort(); } return op ? '1' : '0'; },
      async 'request.v1'(raw) {
        const r = request(raw);
        if (typeof fetchImpl !== 'function') throw error(4, 'fetch unavailable');
        if (active.has(r.id)) throw error(3, 'duplicate active request id');
        if (active.size >= 4) throw error(4, 'HTTP concurrency limit');
        const op = { ac: new AbortController(), cancelled: false, timedOut: false };
        active.set(r.id, op);
        const timer = setTimeout(() => { op.timedOut = true; op.ac.abort(); }, r.timeoutMs);
        let reader;
        try {
          const response = await fetchImpl(r.url, { method:r.method, headers:r.headers,
            body: ['GET','HEAD'].includes(r.method) ? undefined : r.bytes,
            credentials:'omit', redirect:r.redirect, signal:op.ac.signal });
          const chunks = []; let length = 0;
          if (response.body) {
            reader = response.body.getReader();
            while (true) {
              const { done, value } = await reader.read();
              if (done) break;
              length += value.byteLength;
              if (length > r.maxBytes) throw error(6, 'RESPONSE_LIMIT');
              chunks.push(value);
            }
          }
          if (op.cancelled || op.timedOut) throw error(op.cancelled ? 5 : 6, op.cancelled ? 'CANCELLED_UNKNOWN_OUTCOME' : 'TIMEOUT_UNKNOWN_OUTCOME');
          const bytes = new Uint8Array(length); let offset = 0;
          for (const c of chunks) { bytes.set(c, offset); offset += c.length; }
          const headers = []; response.headers.forEach((v,k) => { if (k.toLowerCase() !== 'set-cookie') headers.push(pack(k, pack(v, ''))); });
          if (headers.join('').length > 65536) throw error(6, 'RESPONSE_HEADERS_LIMIT');
          const wire = join([String(response.status), response.url, headers.join(''), bytes64(bytes)]);
          if (new TextEncoder().encode(wire).length > 1047552) throw error(6, 'RESPONSE_WIRE_LIMIT');
          return wire;
        } catch (e) {
          if (op.cancelled) throw error(5, 'CANCELLED_UNKNOWN_OUTCOME');
          if (op.timedOut) throw error(6, 'TIMEOUT_UNKNOWN_OUTCOME');
          throw e?.code === 3 || e?.code === 4 || e?.code === 6 ? e : error(6, 'NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME');
        } finally {
          clearTimeout(timer); active.delete(r.id);
          if (reader) { try { await reader.cancel(); } catch { /* original outcome retained */ } reader.releaseLock(); }
        }
      },
    },
  };
}
export default createTransport();
