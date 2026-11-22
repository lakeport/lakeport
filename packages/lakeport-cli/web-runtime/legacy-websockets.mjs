import { EFFECT_LIMITS } from './messages.mjs';
// Effect tuple tags; all business/reconnect decisions remain in compiled Lean.
const OPEN = 7, TEXT = 8, SENT = 9, CLOSE = 10, BINARY = 15;
const utf8 = new TextEncoder();
const bytes = value => utf8.encode(value).byteLength;

/** Bounded adapter queues, not a bound on browser/OS networking allocations.
 * close1009/1013 are local reasons. Web API permits only1000/3000..4999 on wire,
 * so local failures use4009/4013 on wire. There is no automatic reconnect/replay. */
export class LegacyWebSockets {
  constructor({ encodeEffectResponse, entries = new Map(), createSocket, encodeBinary, decodeBinary,
    emit, canDeliver = () => true, isActive = () => true, fatal = error => { throw error; }, offline = false, baseUrl, conversionTimeoutMs = 10000 }) {
    Object.assign(this, { encodeEffectResponse, entries, createSocket, encodeBinary, decodeBinary, emit, canDeliver, isActive, fatal, offline, baseUrl, conversionTimeoutMs });
    this.physical = new Set(); this.events = []; this.eventBytes = 0; this.timer = null; this.draining = false; this.stopped = false;
  }
  active() { return !this.stopped && this.isActive(); }
  release(entry) { if (entry.nativeClosed && entry.terminalDelivered && !entry.processing) this.physical.delete(entry); }
  notice(tag, id, code, payload = '', entry = null) {
    if (!this.active()) return;
    try { this.encodeEffectResponse(tag, id, code, payload); }
    catch (error) {
      if (tag !== CLOSE && entry) this.finish(entry, 1009, 'message_too_large');
      else this.fatal(error);
      return;
    }
    const length = bytes(payload);
    if (tag !== CLOSE && (this.events.length >= 60 || this.eventBytes + length > 1048576)) {
      this.finish(entry, 1013, 'event_queue_full'); return;
    }
    if (this.events.length >= 64) {
      this.dispose(); this.fatal(new Error('WEBSOCKET_EFFECT_QUEUE_FULL')); return;
    }
    this.events.push({ tag, id, code, payload, length, entry }); this.eventBytes += length; this.drain();
  }
  drain() {
    if (this.draining || !this.active()) return;
    this.draining = true;
    try {
      while (this.active() && this.events.length && this.canDeliver()) {
        const e = this.events.shift(); this.eventBytes -= e.length;
        this.emit(e.tag, e.id, e.code, e.payload);
        if (e.tag === CLOSE && e.entry) { e.entry.terminalDelivered = true; this.release(e.entry); }
      }
    } finally { this.draining = false; }
    if (this.events.length && !this.timer && this.active()) this.timer = setTimeout(() => { this.timer = null; this.drain(); }, 5);
  }
  nativeClose(entry, code, reason) {
    // WHATWG WebSocket.close forbids sending1009/1013 directly.
    const wire = code === 1000 || (code >= 3000 && code <= 4999) ? code : 4000 + (code % 1000);
    try { entry.ws.close(wire, reason); } catch { try { entry.ws.close(); } catch { /* native failure already reported */ } }
  }
  finish(entry, code, reason = '', closeNative = true) {
    if (!entry || entry.closed) return;
    reason = String(reason ?? '');
    if (bytes(reason) > 123) { code = 1009; reason = 'close_reason_too_large'; }
    entry.closed = true; entry.pending.length = 0; entry.pendingBytes = 0;
    if (entry.readTimer) clearTimeout(entry.readTimer); entry.readTimer = null;
    if (this.entries.get(entry.id) === entry) this.entries.delete(entry.id);
    this.notice(CLOSE, entry.id, code, reason, entry);
    if (closeNative) this.nativeClose(entry, code, reason);
    this.release(entry);
  }
  connect(id, address, protocol = '') {
    if (!this.active() || this.entries.has(id)) return;
    if (this.offline) { this.notice(CLOSE, id, 1001, 'ssg_offline'); return; }
    if (this.physical.size >= 4) { this.notice(CLOSE, id, 1013, 'connection_limit'); return; }
    let entry;
    try {
      const url = new URL(address, this.baseUrl?.());
      if (address.startsWith('/')) url.protocol = url.protocol === 'https:' ? 'wss:' : 'ws:';
      if (!['ws:', 'wss:'].includes(url.protocol) || url.username || url.password || url.hash ||
        !/^[!#$%&'*+.^_`|~0-9A-Za-z-]*$/.test(protocol)) throw new Error('invalid_url_or_protocol');
      const ws = this.createSocket(url.href, protocol);
      entry = { id, ws, seq: 0, binarySeq: 0, closed: false, nativeClosed: false, terminalDelivered: false,
        pending: [], pendingBytes: 0, processing: false, readTimer: null, pendingClose: null };
      this.entries.set(id, entry); this.physical.add(entry); ws.binaryType = 'arraybuffer';
      ws.onopen = () => {
        if (!this.active() || entry.closed) return;
        const selected = ws.protocol || '';
        if (selected && selected !== protocol) { this.finish(entry, 1002, 'unexpected_protocol'); return; }
        this.notice(OPEN, id, 101, selected, entry);
      };
      ws.onmessage = event => this.incoming(entry, event.data);
      ws.onclose = event => {
        entry.nativeClosed = true;
        if (!entry.closed) {
          entry.pendingClose = [event?.code || 1006, event?.reason || ''];
          this.process(entry);
        }
        this.release(entry);
      };
      ws.onerror = () => {
        entry.nativeClosed = ws.readyState === 3;
        this.finish(entry, 1006, 'connection_error');
      };
    } catch {
      if (entry) this.finish(entry, 1006, 'connection_error');
      else this.notice(CLOSE, id, 1006, 'invalid_url_or_protocol');
    }
  }
  incoming(entry, data) {
    if (!this.active() || entry.closed || entry.nativeClosed) return;
    let length, type;
    if (typeof data === 'string') { type = TEXT; length = bytes(data); }
    else if (data instanceof ArrayBuffer || ArrayBuffer.isView(data)) { type = BINARY; length = data.byteLength; }
    else if (data && typeof data.arrayBuffer === 'function' && Number.isSafeInteger(data.size) && data.size >= 0) { type = BINARY; length = data.size; }
    else { this.finish(entry, 1003, 'unsupported_message'); return; }
    if (length > (type === TEXT ? EFFECT_LIMITS.maxBytes : Math.floor(EFFECT_LIMITS.maxBytes * 3 / 4))) { this.finish(entry, 1009, 'message_too_large'); return; }
    if (entry.pending.length >= 16 || entry.pendingBytes + length > 1048576) { this.finish(entry, 1013, 'conversion_queue_full'); return; }
    entry.pending.push({ data, type, length }); entry.pendingBytes += length; this.process(entry);
  }
  process(entry) {
    if (!this.active() || entry.closed || entry.processing) return;
    while (entry.pending.length) {
      const item = entry.pending.shift(); entry.pendingBytes -= item.length;
      if (item.type === TEXT) this.notice(TEXT, entry.id, entry.seq++, item.data, entry);
      else if (item.data instanceof ArrayBuffer || ArrayBuffer.isView(item.data)) {
        const view = item.data instanceof ArrayBuffer ? new Uint8Array(item.data) : new Uint8Array(item.data.buffer, item.data.byteOffset, item.data.byteLength);
        this.notice(BINARY, entry.id, entry.binarySeq++, this.encodeBinary(view), entry);
      } else {
        entry.processing = true;
        entry.readTimer = setTimeout(() => this.finish(entry, 1006, 'binary_read_timeout'), this.conversionTimeoutMs);
        Promise.resolve().then(() => item.data.arrayBuffer()).then(buffer => {
          if (!this.active() || entry.closed) return;
          if (!(buffer instanceof ArrayBuffer) || buffer.byteLength !== item.length) { this.finish(entry, 1003, 'invalid_binary_length'); return; }
          this.notice(BINARY, entry.id, entry.binarySeq++, this.encodeBinary(new Uint8Array(buffer)), entry);
        }).catch(() => this.finish(entry, 1006, 'binary_read_error')).finally(() => {
          if (entry.readTimer) clearTimeout(entry.readTimer); entry.readTimer = null;
          entry.processing = false; this.process(entry); this.release(entry);
        });
        return;
      }
      if (entry.closed || !this.active()) return;
    }
    if (entry.pendingClose) this.finish(entry, ...entry.pendingClose, false);
  }
  execute(op, req, arg1, arg2 = '') {
    if (op === 9) { this.connect(Number(req), arg1, arg2); return; }
    if (!this.active()) return;
    const id = Number(arg1), entry = this.entries.get(id);
    if (!entry || entry.closed || (op !== 11 && entry.ws.readyState !== 1)) {
      if (entry) this.finish(entry, 1006, 'not_open'); else this.notice(CLOSE, id, 1006, 'not_open');
      return;
    }
    if (op === 11) { this.finish(entry, 1000, arg2); return; }
    try {
      let data = arg2;
      if (op === 15) {
        const clean = arg2.replace(/[\t\r\n ]/g, '');
        if (clean.length > EFFECT_LIMITS.maxBytes) { this.finish(entry, 1009, 'message_too_large'); return; }
        if ((clean.length % 4) !== 0 || !/^[A-Za-z0-9+/]*={0,2}$/.test(clean)) throw new Error('invalid_base64');
        data = this.decodeBinary(clean);
        if (this.encodeBinary(data) !== clean) throw new Error('invalid_base64');
      }
      const length = op === 15 ? data.byteLength : bytes(data);
      if (length > EFFECT_LIMITS.maxBytes) { this.finish(entry, 1009, 'message_too_large'); return; }
      const buffered = Number(entry.ws.bufferedAmount ?? 0);
      if (!Number.isFinite(buffered) || buffered < 0 || buffered + length > 262144) { this.finish(entry, 1013, 'send_buffer_full'); return; }
      entry.ws.send(data); this.notice(SENT, Number(req), id, '', entry);
    } catch { this.finish(entry, op === 15 ? 1003 : 1006, op === 15 ? 'invalid_base64' : 'send_error'); }
  }
  dispose() {
    if (this.stopped) return; this.stopped = true;
    if (this.timer) clearTimeout(this.timer); this.timer = null;
    for (const entry of this.physical) { entry.closed = true; entry.pending.length = 0; if (entry.readTimer) clearTimeout(entry.readTimer); this.nativeClose(entry, 1000, 'disposed'); }
    this.physical.clear(); this.entries.clear(); this.events.length = 0; this.eventBytes = 0;
  }
}
