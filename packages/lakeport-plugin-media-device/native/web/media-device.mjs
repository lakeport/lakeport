// Trusted browser glue only. Application transitions continue to execute compiled Lean.
import {installVideo} from './video-view.mjs';
import {installCanvas} from './canvas-view.mjs';
import {installWebView} from './webview-view.mjs';
import {installCameraAndPicker} from './camera-picker.mjs';
const error = (code, message) => Object.assign(new Error(message), { code });
function args(raw) {
  let p;
  try { p = JSON.parse(raw); } catch { throw error(3, 'Expected JSON object'); }
  if (!p || Array.isArray(p) || typeof p !== 'object') throw error(3, 'Expected JSON object');
  return p;
}
const json = JSON.stringify;
function mapped(e) {
  return e?.code !== undefined && typeof e.code === 'number' && e.code <= 6 ? e :
    error(['NotAllowedError', 'SecurityError'].includes(e?.name) ? 2 :
      ['NotFoundError', 'NotSupportedError'].includes(e?.name) ? 4 : 6, e?.message ?? String(e));
}
function scope(emit, fail) {
  let closed = false;
  const cleanup = [];
  return {
    get closed() { return closed; },
    own(f) { if (closed) f(); else cleanup.push(f); },
    send(v) { if (!closed) emit(json(v)); },
    reject(e) { if (!closed) { const m = mapped(e); closed = true; try { fail(m.code, m.message); } finally { this.dispose(); } } },
    dispose() { for (const f of cleanup.splice(0).reverse()) { try { f(); } catch {} } },
    close() { closed = true; this.dispose(); }
  };
}
function listen(s, target, name, f) {
  target.addEventListener(name, f); s.own(() => target.removeEventListener(name, f));
}
const plugin = {
  id: 'dev.lakeport.media-device',
  methods: {
    'v1.capabilities'(raw) {
      args(raw);
      const methods = ['v1.capabilities'];
      const streams = [];
      if (globalThis.document) { methods.push('v1.appState'); streams.push('v1.appState'); }
      if (typeof globalThis.navigator?.onLine === 'boolean' && globalThis.addEventListener) streams.push('v1.network');
      if (globalThis.navigator?.geolocation) streams.push('v1.location');
      if (globalThis.navigator?.mediaDevices?.getUserMedia) streams.push('v1.capture');
      if (globalThis.navigator?.permissions?.query) methods.push('v1.permission');
      if (typeof globalThis.Audio === 'function') streams.push('v1.audio');
      if (typeof globalThis.navigator?.vibrate === 'function') methods.push('v1.vibrate');
      return json({ version: 1, methods, streams, networkMeaning: 'Browser online hint; not internet validation' });
    },
    'v1.appState'(raw) {
      args(raw); if (!globalThis.document) throw error(4, 'Document unavailable');
      return json({ active: document.visibilityState === 'visible' });
    },
    async 'v1.permission'(raw) {
      const p = args(raw);
      if (!['camera', 'microphone', 'geolocation'].includes(p.kind) || p.request !== false)
        throw error(3, 'Permission query requires kind and request:false; capture/location prompt through streams');
      if (!globalThis.navigator?.permissions?.query) throw error(4, 'Permissions query unavailable');
      try { return json({ state: (await navigator.permissions.query({ name: p.kind })).state }); }
      catch (e) { if (e instanceof TypeError) throw error(4, 'Browser does not expose this permission query'); throw mapped(e); }
    },
    'v1.vibrate'(raw) {
      const p = args(raw);
      if (!Number.isInteger(p.duration) || p.duration < 0 || p.duration > 10000) throw error(3, 'duration must be 0..10000 ms');
      if (!globalThis.navigator?.vibrate) throw error(4, 'Vibration API unavailable');
      if (!navigator.vibrate(p.duration)) throw error(4, 'Browser refused vibration');
      return '{}'; // OS acceptance, never a claim that hardware physically moved.
    }
  },
  events: Object.fromEntries(['v1.appState', 'v1.network', 'v1.location', 'v1.capture', 'v1.audio'].map(event => [event,
    (raw, emit, fail) => {
      const s = scope(emit, fail);
      try {
        const p = args(raw);
        switch (event) {
        case 'v1.appState': {
          if (!globalThis.document) throw error(4, 'Document unavailable');
          const send = () => s.send({ active: document.visibilityState === 'visible' });
          listen(s, document, 'visibilitychange', send); send(); break;
        }
        case 'v1.network': {
          if (typeof globalThis.navigator?.onLine !== 'boolean' || !globalThis.addEventListener) throw error(4, 'Online hints unavailable');
          const send = () => s.send({ connected: navigator.onLine, connectionType: navigator.onLine ? 'unknown' : 'none' });
          listen(s, globalThis, 'online', send); listen(s, globalThis, 'offline', send); send(); break;
        }
        case 'v1.location': {
          if (typeof p.highAccuracy !== 'boolean') throw error(3, 'highAccuracy boolean required');
          if (!globalThis.navigator?.geolocation) throw error(4, 'Geolocation unavailable');
          const id = navigator.geolocation.watchPosition(pos => s.send({ latitude: pos.coords.latitude,
            longitude: pos.coords.longitude, accuracy: pos.coords.accuracy, timestamp: pos.timestamp }),
            e => s.reject(error(e.code === 1 ? 2 : e.code === 2 ? 4 : 6, e.message)),
            { enableHighAccuracy: p.highAccuracy, timeout: 10000, maximumAge: 0 });
          s.own(() => navigator.geolocation.clearWatch(id)); break;
        }
        case 'v1.capture': {
          if (!['camera', 'microphone'].includes(p.kind)) throw error(3, 'kind camera/microphone required');
          if (!globalThis.navigator?.mediaDevices?.getUserMedia) throw error(4, 'Media capture unavailable in this context');
          navigator.mediaDevices.getUserMedia({ video: p.kind === 'camera', audio: p.kind === 'microphone' }).then(stream => {
            // Permission may settle after owner disposal. Stop late tracks immediately.
            s.own(() => stream.getTracks().forEach(t => t.stop()));
            if (s.closed) return;
            for (const track of stream.getTracks()) listen(s, track, 'ended', () => { s.send({ state: 'ended' }); s.close(); });
            s.send({ state: 'capturing', kind: p.kind });
          }).catch(e => s.reject(e));
          break; // raw frames/recorded files are a separate unfinished contract, not fabricated here.
        }
        case 'v1.audio': {
          if (typeof p.uri !== 'string' || !/^(blob:|data:audio\/)/.test(p.uri)) throw error(3, 'Local blob or audio data URI required');
          if (typeof globalThis.Audio !== 'function') throw error(4, 'Audio unavailable');
          const a = new Audio(p.uri);
          s.own(() => { a.pause(); a.removeAttribute('src'); a.load(); });
          listen(s, a, 'playing', () => s.send({ state: 'playing', duration: Number.isFinite(a.duration) ? a.duration : null }));
          listen(s, a, 'ended', () => { s.send({ state: 'ended' }); s.close(); });
          listen(s, a, 'error', () => s.reject(error(6, 'Audio decode/playback failed')));
          Promise.resolve(a.play()).catch(e => s.reject(e)); break;
        }
        }
      } catch (e) { s.reject(e); }
      return () => s.close();
    }]))
};

// Browser storage belongs to the origin security principal, not a URL path.
// No File System Access path, caller-selected storage key or public blob URL is
// admitted. Only subscription-owned random handles cross the effect boundary.
const attachmentOwners = new Map();
const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const utf8Size = value => new TextEncoder().encode(value).length;
const attachmentMethods = ['pick', 'read', 'release', 'persist', 'restore', 'import', 'draft.save', 'draft.load'];
function attachmentAvailable() {
  return !!globalThis.document?.body && !!globalThis.indexedDB &&
    typeof globalThis.crypto?.randomUUID === 'function' && typeof globalThis.createImageBitmap === 'function';
}
function attachmentOwner(token) {
  if (typeof token !== 'string' || !uuidPattern.test(token)) throw error(3, 'Opaque attachment owner required');
  const o = attachmentOwners.get(token);
  if (!o || o.closed) throw error(5, 'Attachment owner revoked');
  return o;
}
function opaque(value) {
  if (typeof value !== 'string' || !uuidPattern.test(value)) throw error(3, 'Invalid opaque attachment ID');
  return value;
}
function storageError(e) {
  return e?.code >= 0 && e?.code <= 6 ? e : error(4, `Origin-private storage unavailable: ${e?.name ?? 'storage error'}`);
}
async function attachmentDB(o, mode, operation) {
  const db = await new Promise((resolve, reject) => {
    let request;
    try { request = indexedDB.open('lakeport.attachments.v1', 1); }
    catch (e) { reject(storageError(e)); return; }
    let rejected = false;
    request.onupgradeneeded = () => request.result.createObjectStore('records');
    request.onsuccess = () => { if (rejected) request.result.close(); else resolve(request.result); };
    request.onerror = () => reject(storageError(request.error));
    request.onblocked = () => { rejected = true; reject(error(4, 'Attachment storage upgrade blocked')); };
  });
  try {
    attachmentOwner(o.token);
    return await new Promise((resolve, reject) => {
      const tx = db.transaction('records', mode);
      const abort = () => { try { tx.abort(); } catch {} };
      o.cleanup.add(abort);
      let result, failure;
      tx.oncomplete = () => { o.cleanup.delete(abort); resolve(result); };
      tx.onabort = () => { o.cleanup.delete(abort); reject(failure ?? storageError(tx.error)); };
      tx.onerror = () => { failure = storageError(tx.error); };
      try {
        const request = operation(tx.objectStore('records'));
        request.onsuccess = () => { result = request.result; };
      } catch (e) { failure = storageError(e); abort(); }
    });
  } catch (e) { if (o.closed) throw error(5, 'Media owner cancelled'); throw storageError(e); }
  finally { db.close(); }
}
function descriptor(handle, value) {
  return { handle, name: value.name, mime: value.mime, byteLength: value.blob.size };
}
function attachmentEntry(o, handle) {
  const value = o.files.get(opaque(handle));
  if (!value) throw error(4, 'Attachment handle unavailable');
  return value;
}
function imageDimensions(bytes, mime) {
  if (mime === 'image/png') {
    if (bytes.length < 24 || ![137,80,78,71,13,10,26,10].every((b,i) => bytes[i] === b)) throw error(3, 'Invalid PNG');
    const v = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    return [v.getUint32(16), v.getUint32(20)];
  }
  if (mime !== 'image/jpeg' || bytes[0] !== 255 || bytes[1] !== 216) throw error(3, 'PNG/JPEG required');
  let i = 2;
  while (i < bytes.length) {
    if (bytes[i++] !== 255) throw error(3, 'Invalid JPEG marker');
    while (bytes[i] === 255) i++;
    const marker = bytes[i++];
    if (marker === 1 || (marker >= 208 && marker <= 217)) continue;
    if (i + 2 > bytes.length) break;
    const length = bytes[i] * 256 + bytes[i+1];
    if (length < 2 || i + length > bytes.length) break;
    if (marker >= 192 && marker <= 207 && ![196,200,204].includes(marker) && length >= 8)
      return [bytes[i+5]*256+bytes[i+6], bytes[i+3]*256+bytes[i+4]];
    i += length;
  }
  throw error(3, 'JPEG dimensions unavailable');
}
async function addAttachment(o, blob, mime, name) {
  if (!(blob instanceof Blob) || blob.size === 0 || blob.size > 32768) throw error(3, 'Photo must contain1..32768 bytes');
  if (!['image/png','image/jpeg'].includes(mime) || typeof name !== 'string' || utf8Size(name) > 255) throw error(3, 'PNG/JPEG and bounded filename required');
  const bytes = new Uint8Array(await blob.arrayBuffer());
  const [width,height] = imageDimensions(bytes, mime);
  if (!width || !height || width > 8192 || height > 8192 || width*height > 16777216) throw error(3, 'Image dimensions exceed this backend limit');
  // Decode for validation; preserve the selected bytes, orientation and metadata.
  let bitmap;
  try { bitmap = await createImageBitmap(blob); } catch { throw error(3, 'Image decode failed'); }
  bitmap.close(); attachmentOwner(o.token);
  if (o.files.size >= 64 || o.bytes + blob.size > 16*1024*1024) throw error(4, 'Live attachment quota exceeded');
  const handle = crypto.randomUUID(), value = { blob, mime, name };
  o.files.set(handle, value); o.bytes += blob.size;
  return descriptor(handle, value);
}
function pickAttachment(o, p) {
  if (p.source !== 'library') throw error(1, 'Browser camera thumbnail capture unfinished; choose a PNG/JPEG photo');
  if (document.visibilityState !== 'visible') throw error(4, 'No foreground document');
  if (o.picking) throw error(4, 'Selection already pending');
  const input = document.createElement('input'); input.type = 'file'; input.accept = 'image/png,image/jpeg';
  if (!('oncancel' in input)) throw error(4, 'Browser lacks explicit file-picker cancellation events');
  return new Promise((resolve, reject) => {
    o.picking = true;
    input.hidden = true; document.body.appendChild(input);
    let settled = false;
    const close = () => { input.removeEventListener('change', changed); input.removeEventListener('cancel', cancelled); input.remove(); o.picking = false; o.cleanup.delete(revoked); };
    const finish = (value, failure) => { if (settled) return; settled = true; close(); if (failure) reject(failure); else resolve(value); };
    const revoked = () => finish(null, error(5, 'Media owner cancelled'));
    const cancelled = () => finish(null, error(5, 'Selection cancelled'));
    const changed = async () => {
      try {
        const file = input.files?.[0]; if (!file) { cancelled(); return; }
        const value = await addAttachment(o, file, file.type, file.name);
        if (settled) {
          // A revoke raced decoding; it cannot leave a live result behind.
          if (o.files.delete(value.handle)) o.bytes -= value.byteLength;
        } else finish(value);
      } catch (e) { finish(null, mapped(e)); }
    };
    input.addEventListener('change', changed); input.addEventListener('cancel', cancelled); o.cleanup.add(revoked);
    try { input.click(); } catch (e) { finish(null, mapped(e)); }
  });
}
async function attachmentInvoke(method, raw) {
  const p = args(raw), o = attachmentOwner(p.owner);
  switch (method) {
  case 'pick': return json(await pickAttachment(o,p));
  case 'release': {
    const id = opaque(p.handle), value = o.files.get(id);
    if (value) { o.files.delete(id); o.bytes -= value.blob.size; }
    return '{}';
  }
  case 'read': {
    if (o.reading) throw error(4, 'One read already pending');
    const value = attachmentEntry(o,p.handle);
    if (!Number.isSafeInteger(p.offset) || p.offset < 0 || p.offset > value.blob.size ||
        !Number.isSafeInteger(p.maxBytes) || p.maxBytes < 1 || p.maxBytes > 24576) throw error(3, 'Invalid read bounds');
    o.reading = true;
    try {
      const bytes = new Uint8Array(await value.blob.slice(p.offset,p.offset+p.maxBytes).arrayBuffer());
      attachmentOwner(o.token);
      return json({ offset:p.offset, byteLength:bytes.length, base64:btoa(String.fromCharCode(...bytes)), eof:p.offset+bytes.length===value.blob.size });
    } finally { o.reading = false; }
  }
  case 'persist': {
    const value = attachmentEntry(o,p.handle), id = crypto.randomUUID();
    await attachmentDB(o,'readwrite',store => store.put(value,`saved:${id}`)); attachmentOwner(o.token); return json({id});
  }
  case 'restore': {
    const value = await attachmentDB(o,'readonly',store => store.get(`saved:${opaque(p.id)}`));
    if (!value) throw error(4, 'Persistent attachment unavailable');
    return json(await addAttachment(o,value.blob,value.mime,value.name));
  }
  case 'import': {
    if (typeof p.base64 !== 'string' || p.base64.length > 43692) throw error(3, '32KiB photo limit');
    let decoded;
    try { decoded = atob(p.base64); if (btoa(decoded) !== p.base64) throw error(3,'Noncanonical base64'); }
    catch { throw error(3, 'Invalid canonical base64'); }
    return json(await addAttachment(o,new Blob([Uint8Array.from(decoded,c=>c.charCodeAt(0))],{type:p.mime}),p.mime,p.name));
  }
  case 'draft.save': {
    if (typeof p.text !== 'string' || utf8Size(p.text) > 8192) throw error(3,'Draft text exceeds8192 UTF8 bytes');
    const id = p.attachment == null ? null : opaque(p.attachment);
    if (id && !(await attachmentDB(o,'readonly',store=>store.get(`saved:${id}`)))) throw error(4,'Draft attachment unavailable');
    await attachmentDB(o,'readwrite',store=>store.put({text:p.text,attachment:id},'draft')); attachmentOwner(o.token); return '{}';
  }
  case 'draft.load': {
    const value = await attachmentDB(o,'readonly',store=>store.get('draft')); attachmentOwner(o.token);
    if (!value) return json({text:'',attachment:null});
    if (typeof value.text !== 'string' || utf8Size(value.text)>8192 || (value.attachment!==null && !uuidPattern.test(value.attachment))) throw error(3,'Corrupt draft record');
    return json(value);
  }
  default: throw error(1, 'Unknown attachment command');
  }
}
Object.assign(plugin.methods, Object.fromEntries(attachmentMethods.map(method=>[
  `attachment.${method}.v1`, raw=>attachmentInvoke(method,raw)
])));
plugin.methods['attachment.capabilities.v1'] = raw => {
  args(raw); if (!attachmentAvailable()) throw error(4,'Browser File/IndexedDB APIs unavailable');
  return json({version:1,maxBytes:32768,readMaxBytes:24576,ownerMaxBytes:16777216,maxHandles:64,storagePrincipal:'web-origin',formats:['image/png','image/jpeg'],cameraThumbnail:false});
};
plugin.events['attachment.owner.v1'] = (raw,emit,fail) => {
  let o;
  try {
    args(raw); if (!attachmentAvailable()) throw error(4,'Browser File/IndexedDB APIs unavailable');
    o = {token:crypto.randomUUID(),files:new Map(),cleanup:new Set(),bytes:0,closed:false,reading:false,picking:false};
    attachmentOwners.set(o.token,o);
    attachmentDB(o,'readonly',store=>store.get('draft')).then(()=>{
      if (!o.closed) emit(json({owner:o.token}));
    }).catch(e=>{ if (!o.closed) { revoke(); const m=storageError(e); fail(m.code,m.message); } });
  } catch (e) { const m=mapped(e); fail(m.code,m.message); }
  function revoke() {
    if (!o || o.closed) return; o.closed=true; attachmentOwners.delete(o.token);
    const cleanup=Array.from(o.cleanup); o.cleanup.clear(); o.files.clear(); o.bytes=0;
    for (const close of cleanup) close();
  }
  return revoke;
};
// The stabilized SDK subscription surface is `streams`. Keep the earlier local
// `events` alias source-compatible, but actual host dispatch uses this table.
installVideo(plugin, {
  error, parseArgs: args,
  subscribeFiles: (...parameters) => plugin.events['attachment.owner.v1'](...parameters),
  ownedBlob: (owner,handle) => attachmentEntry(attachmentOwner(owner),handle).blob
});
installCanvas(plugin);
installWebView(plugin);
installCameraAndPicker(plugin);
plugin.streams = plugin.events;
export default plugin;
