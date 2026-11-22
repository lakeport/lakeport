// Transport Parity v2 (Web/ESM): binary request/response bodies, multipart FormData uploads,
// chunked uploads, upload & download progress callbacks, AbortController cancellation tokens,
// and RFC 6265 scoped CookieJar (ephemeral in-memory + persistent IndexedDB/storage).

function domainMatches(host, domain) {
  const h = String(host || '').toLowerCase();
  const d = String(domain || '').replace(/^\./, '').toLowerCase();
  if (!d) return false;
  return h === d || h.endsWith('.' + d);
}

function pathMatches(reqPath, cookiePath) {
  if (reqPath === cookiePath) return true;
  if (reqPath.startsWith(cookiePath)) {
    return cookiePath.endsWith('/') || reqPath[cookiePath.length] === '/';
  }
  return false;
}

function parseSetCookie(raw, urlObj, nowMs = Date.now()) {
  const parts = String(raw || '').split(';').map(s => s.trim()).filter(Boolean);
  if (!parts.length) return null;
  const eq = parts[0].indexOf('=');
  if (eq <= 0) return null;
  const name = parts[0].slice(0, eq).trim();
  const value = parts[0].slice(eq + 1).trim();
  if (!name || /[\s;,\r\n]/.test(name)) return null;
  const cookie = {
    name, value,
    domain: urlObj.hostname.toLowerCase(),
    path: urlObj.pathname.includes('/') ? urlObj.pathname.slice(0, urlObj.pathname.lastIndexOf('/') + 1) || '/' : '/',
    expiresEpochMs: null,
    secure: false,
    httpOnly: false,
    sameSite: 'lax',
  };
  for (let i = 1; i < parts.length; i++) {
    const kv = parts[i];
    const sep = kv.indexOf('=');
    const k = (sep >= 0 ? kv.slice(0, sep) : kv).trim().toLowerCase();
    const v = sep >= 0 ? kv.slice(sep + 1).trim() : '';
    if (k === 'domain' && v) {
      const clean = v.replace(/^\./, '').toLowerCase();
      if (domainMatches(urlObj.hostname, clean)) cookie.domain = clean;
    } else if (k === 'path' && v.startsWith('/')) {
      cookie.path = v;
    } else if (k === 'max-age' && /^-?\d+$/.test(v)) {
      const secs = Number(v);
      cookie.expiresEpochMs = secs <= 0 ? 0 : nowMs + secs * 1000;
    } else if (k === 'expires' && cookie.expiresEpochMs === null) {
      const parsed = Date.parse(v);
      if (Number.isFinite(parsed)) cookie.expiresEpochMs = parsed;
    } else if (k === 'secure') {
      cookie.secure = true;
    } else if (k === 'httponly') {
      cookie.httpOnly = true;
    } else if (k === 'samesite') {
      const lv = v.toLowerCase();
      if (['strict', 'lax', 'none'].includes(lv)) cookie.sameSite = lv;
    }
  }
  return cookie;
}

class CookieStore {
  constructor() {
    this.ephemeral = new Map();
    this.persistent = new Map();
  }
  _map(persistent) { return persistent ? this.persistent : this.ephemeral; }
  async _loadPersistent(jarId) {
    if (this.persistent.has(jarId)) return this.persistent.get(jarId);
    const arr = [];
    if (typeof globalThis.localStorage !== 'undefined') {
      try {
        const raw = globalThis.localStorage.getItem('lakeport.cookiejar.v2:' + jarId);
        if (raw) {
          const parsed = JSON.parse(raw);
          if (Array.isArray(parsed)) arr.push(...parsed);
        }
      } catch {}
    }
    this.persistent.set(jarId, arr);
    return arr;
  }
  async _savePersistent(jarId, list) {
    this.persistent.set(jarId, list);
    if (typeof globalThis.localStorage !== 'undefined') {
      try {
        globalThis.localStorage.setItem('lakeport.cookiejar.v2:' + jarId, JSON.stringify(list));
      } catch {}
    }
  }
  async getJar(jarId, persistent) {
    if (persistent) return this._loadPersistent(jarId);
    if (!this.ephemeral.has(jarId)) this.ephemeral.set(jarId, []);
    return this.ephemeral.get(jarId);
  }
  async setCookie(jarId, persistent, cookie, nowMs = Date.now()) {
    const list = (await this.getJar(jarId, persistent)).filter(
      c => !(c.name === cookie.name && c.domain === cookie.domain && c.path === cookie.path)
    );
    if (cookie.expiresEpochMs === null || cookie.expiresEpochMs === undefined || cookie.expiresEpochMs > nowMs) {
      list.push(cookie);
    }
    if (persistent) await this._savePersistent(jarId, list);
    else this.ephemeral.set(jarId, list);
    return true;
  }
  async query(jarId, persistent, urlStr, nowMs = Date.now()) {
    const u = new URL(urlStr);
    const isHttps = u.protocol === 'https:';
    const list = await this.getJar(jarId, persistent);
    return list.filter(c =>
      (!c.secure || isHttps) &&
      (c.expiresEpochMs === null || c.expiresEpochMs === undefined || nowMs < c.expiresEpochMs) &&
      domainMatches(u.hostname, c.domain) &&
      pathMatches(u.pathname || '/', c.path || '/')
    );
  }
  async clear(jarId, persistent) {
    if (persistent) {
      this.persistent.set(jarId, []);
      if (typeof globalThis.localStorage !== 'undefined') {
        try { globalThis.localStorage.removeItem('lakeport.cookiejar.v2:' + jarId); } catch {}
      }
    } else {
      this.ephemeral.delete(jarId);
    }
    return true;
  }
}

function buildMultipartBytes(boundary, parts, from64, error) {
  if (!boundary || boundary.length < 16 || boundary.length > 70) throw error(3, 'invalid multipart boundary');
  const enc = new TextEncoder();
  const chunks = [];
  let total = 0;
  const esc = s => String(s).replaceAll('\\', '%5C').replaceAll('\r', '%0D').replaceAll('\n', '%0A').replaceAll('"', '%22');
  for (const p of parts) {
    if (!p || typeof p.name !== 'string') throw error(3, 'invalid multipart part');
    if (p.kind !== 'bytes') throw error(4, 'resource-handle multipart requires media bridge');
    const data = from64(p.dataBase64 || '');
    const fn = p.filename ? `; filename="${esc(p.filename)}"` : '';
    const ct = p.contentType || 'application/octet-stream';
    const hdr = enc.encode(`--${boundary}\r\nContent-Disposition: form-data; name="${esc(p.name)}"${fn}\r\nContent-Type: ${ct}\r\n\r\n`);
    const crlf = enc.encode('\r\n');
    total += hdr.byteLength + data.byteLength + crlf.byteLength;
    if (total > 67108864) throw error(3, 'multipart body exceeds 64MiB');
    chunks.push(hdr, data, crlf);
  }
  const end = enc.encode(`--${boundary}--\r\n`);
  total += end.byteLength;
  const out = new Uint8Array(total);
  let off = 0;
  for (const c of chunks) { out.set(c, off); off += c.byteLength; }
  out.set(end, off);
  return { contentType: `multipart/form-data; boundary=${boundary}`, bytes: out };
}

export function createTransferV2({ fetchImpl = globalThis.fetch, bytes64, from64, error }) {
  const cookies = new CookieStore();
  const abortControllers = new Map();
  const uploads = new Map();
  const progressListeners = new Set();
  let uploadSeq = 0;

  function emitProgress(ev) {
    const raw = JSON.stringify(ev);
    for (const emit of progressListeners) {
      try { emit(raw); } catch {}
    }
  }

  function parseJsonObj(raw) {
    let p;
    try { p = JSON.parse(raw); } catch { throw error(3, 'invalid JSON payload'); }
    if (!p || typeof p !== 'object' || Array.isArray(p)) throw error(3, 'expected JSON object');
    return p;
  }

  return {
    streams: {
      'transfer.progress.v2'(_raw, emit) {
        progressListeners.add(emit);
        return () => progressListeners.delete(emit);
      },
    },
    methods: {
      'capabilities.transfer.v2'() {
        return typeof fetchImpl === 'function' ? 'http-transfer.v2' : '';
      },
      'abort.transfer.v2'(raw) {
        const p = parseJsonObj(raw);
        if (typeof p.tokenId !== 'string' || !p.tokenId) throw error(3, 'tokenId required');
        const entry = abortControllers.get(p.tokenId);
        if (!entry) return '0';
        entry.aborted = true;
        entry.reason = typeof p.reason === 'string' ? p.reason : 'aborted';
        for (const ac of entry.controllers) { try { ac.abort(); } catch {} }
        return '1';
      },
      'upload.open.v2'(raw) {
        const p = parseJsonObj(raw);
        if (uploads.size >= 16) throw error(4, 'too many concurrent chunked uploads');
        const id = `up-${++uploadSeq}-${Date.now().toString(36)}`;
        uploads.set(id, { contentType: String(p.contentType || 'application/octet-stream'), chunks: [], total: 0, finished: false });
        return JSON.stringify({ uploadId: id });
      },
      'upload.chunk.v2'(raw) {
        const p = parseJsonObj(raw);
        const u = uploads.get(p.uploadId);
        if (!u || u.finished) throw error(3, 'unknown or finished uploadId');
        const bytes = from64(p.dataBase64 || '');
        if (u.total + bytes.byteLength > 67108864) throw error(3, 'upload size limit exceeded');
        u.chunks.push(bytes);
        u.total += bytes.byteLength;
        return JSON.stringify({ totalBytes: u.total });
      },
      'upload.finish.v2'(raw) {
        const p = parseJsonObj(raw);
        const u = uploads.get(p.uploadId);
        if (!u) throw error(3, 'unknown uploadId');
        u.finished = true;
        return JSON.stringify({ totalBytes: u.total });
      },
      async 'cookies.set.v2'(raw) {
        const p = parseJsonObj(raw);
        if (typeof p.jarId !== 'string' || !p.jarId || !p.cookie) throw error(3, 'jarId and cookie required');
        await cookies.setCookie(p.jarId, p.persistent !== false, p.cookie);
        return '1';
      },
      async 'cookies.get.v2'(raw) {
        const p = parseJsonObj(raw);
        if (typeof p.jarId !== 'string' || !p.jarId || typeof p.url !== 'string') throw error(3, 'jarId and url required');
        const list = await cookies.query(p.jarId, p.persistent !== false, p.url);
        return JSON.stringify({ cookies: list });
      },
      async 'cookies.clear.v2'(raw) {
        const p = parseJsonObj(raw);
        if (typeof p.jarId !== 'string' || !p.jarId) throw error(3, 'jarId required');
        await cookies.clear(p.jarId, p.persistent !== false);
        return '1';
      },
      async 'transfer.v2'(raw) {
        if (typeof fetchImpl !== 'function') throw error(4, 'fetch unavailable');
        const req = parseJsonObj(raw);
        if (req.schema !== 'lakeport.transfer.request/2') throw error(3, 'invalid transfer.v2 schema');
        if (typeof req.id !== 'string' || !/^[A-Za-z0-9_-]{1,64}$/.test(req.id)) throw error(3, 'invalid transfer id');
        const method = String(req.method || 'GET').toUpperCase();
        if (!['GET','HEAD','POST','PUT','PATCH','DELETE','OPTIONS'].includes(method)) throw error(3, 'invalid method');
        let urlObj;
        try { urlObj = new URL(req.url); } catch { throw error(3, 'invalid URL'); }
        if (!['http:', 'https:'].includes(urlObj.protocol)) throw error(3, 'http/https URL required');

        const timeoutMs = Number(req.timeoutMs || 30000);
        const maxResponseBytes = Number(req.maxResponseBytes || 8388608);
        if (!Number.isInteger(timeoutMs) || timeoutMs < 1 || timeoutMs > 300000) throw error(3, 'invalid timeoutMs');
        if (!Number.isInteger(maxResponseBytes) || maxResponseBytes < 1 || maxResponseBytes > 67108864) throw error(3, 'invalid maxResponseBytes');

        const headers = new Headers();
        if (Array.isArray(req.headers)) {
          for (const pair of req.headers) {
            if (!Array.isArray(pair) || pair.length !== 2) throw error(3, 'invalid header pair');
            headers.append(String(pair[0]), String(pair[1]));
          }
        }

        let bodyBytes = null;
        const bodySpec = req.body || { kind: 'empty' };
        if (bodySpec.kind === 'bytes') {
          bodyBytes = from64(bodySpec.dataBase64 || '');
        } else if (bodySpec.kind === 'multipart') {
          const mp = buildMultipartBytes(bodySpec.boundary, bodySpec.parts || [], from64, error);
          bodyBytes = mp.bytes;
          headers.set('Content-Type', mp.contentType);
        } else if (bodySpec.kind === 'chunkedUpload') {
          const u = uploads.get(bodySpec.uploadId);
          if (!u) throw error(3, 'unknown uploadId');
          bodyBytes = new Uint8Array(u.total);
          let off = 0;
          for (const c of u.chunks) { bodyBytes.set(c, off); off += c.byteLength; }
          if (!headers.has('Content-Type') && u.contentType) headers.set('Content-Type', u.contentType);
          uploads.delete(bodySpec.uploadId);
        }

        const cp = req.cookiePolicy || { mode: 'omit' };
        const useJar = cp.mode === 'ephemeral' || cp.mode === 'persistent';
        if (useJar) {
          const matched = await cookies.query(cp.jarId, cp.mode === 'persistent', urlObj.toString());
          if (matched.length) {
            headers.set('Cookie', matched.map(c => `${c.name}=${c.value}`).join('; '));
          }
        }

        const ac = new AbortController();
        const tokKey = req.abortToken || req.id;
        let tokEntry = abortControllers.get(tokKey);
        if (!tokEntry) {
          tokEntry = { aborted: false, reason: '', controllers: new Set() };
          abortControllers.set(tokKey, tokEntry);
        }
        if (tokEntry.aborted) throw error(5, 'CANCELLED_UNKNOWN_OUTCOME');
        tokEntry.controllers.add(ac);

        let timedOut = false;
        const timer = setTimeout(() => { timedOut = true; ac.abort(); }, timeoutMs);
        const bytesUploaded = bodyBytes ? bodyBytes.byteLength : 0;
        let reader;
        try {
          if (req.reportProgress && bytesUploaded > 0) {
            emitProgress({ transferId: req.id, phase: 'uploading', bytesTransferred: 0, totalBytes: bytesUploaded });
          }
          const resp = await fetchImpl(urlObj.toString(), {
            method,
            headers,
            body: ['GET', 'HEAD'].includes(method) ? undefined : (bodyBytes ?? undefined),
            credentials: 'omit',
            redirect: req.followRedirects === false ? 'error' : 'follow',
            signal: ac.signal,
          });
          if (req.reportProgress && bytesUploaded > 0) {
            emitProgress({ transferId: req.id, phase: 'uploading', bytesTransferred: bytesUploaded, totalBytes: bytesUploaded });
          }

          if (useJar) {
            const finalUrl = new URL(resp.url || urlObj.toString());
            const setCookies = typeof resp.headers.getSetCookie === 'function'
              ? resp.headers.getSetCookie()
              : (resp.headers.has('set-cookie') ? [resp.headers.get('set-cookie')] : []);
            for (const sc of setCookies) {
              const parsed = parseSetCookie(sc, finalUrl);
              if (parsed) await cookies.setCookie(cp.jarId, cp.mode === 'persistent', parsed);
            }
          }

          const cl = resp.headers.get('content-length');
          const totalDown = cl && /^\d+$/.test(cl) ? Number(cl) : null;
          const chunks = [];
          let downloaded = 0;
          if (resp.body) {
            reader = resp.body.getReader();
            while (true) {
              const { done, value } = await reader.read();
              if (done) break;
              downloaded += value.byteLength;
              if (downloaded > maxResponseBytes) throw error(6, 'RESPONSE_LIMIT');
              chunks.push(value);
              if (req.reportProgress) {
                emitProgress({ transferId: req.id, phase: 'downloading', bytesTransferred: downloaded, totalBytes: totalDown });
              }
            }
          }
          if (tokEntry.aborted) throw error(5, 'CANCELLED_UNKNOWN_OUTCOME');
          if (timedOut) throw error(6, 'TIMEOUT_UNKNOWN_OUTCOME');

          const outBytes = new Uint8Array(downloaded);
          let off = 0;
          for (const c of chunks) { outBytes.set(c, off); off += c.byteLength; }
          if (req.reportProgress) {
            emitProgress({ transferId: req.id, phase: 'complete', bytesTransferred: downloaded, totalBytes: totalDown ?? downloaded });
          }

          const respHeaders = [];
          resp.headers.forEach((v, k) => {
            if (k.toLowerCase() !== 'set-cookie') respHeaders.push([k, v]);
          });
          return JSON.stringify({
            status: resp.status,
            url: resp.url || urlObj.toString(),
            headers: respHeaders,
            bodyBase64: bytes64(outBytes),
            bytesUploaded,
            bytesDownloaded: downloaded,
          });
        } catch (e) {
          if (tokEntry.aborted) throw error(5, 'CANCELLED_UNKNOWN_OUTCOME');
          if (timedOut) throw error(6, 'TIMEOUT_UNKNOWN_OUTCOME');
          throw (e?.code >= 0 && e?.code <= 6) ? e : error(6, 'NETWORK_OR_TLS_FAILURE_UNKNOWN_OUTCOME');
        } finally {
          clearTimeout(timer);
          tokEntry.controllers.delete(ac);
          if (tokEntry.controllers.size === 0) abortControllers.delete(tokKey);
          if (reader) { try { await reader.cancel(); } catch {} try { reader.releaseLock(); } catch {} }
        }
      },
    },
  };
}
