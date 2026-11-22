// Resource policy: canonical effects admit 1048576 bytes; reserve 1024
// bytes for LPDT/plugin metadata. Scoped base64 reads reserve another 512
// bytes: wire permits 785280 decoded bytes; the 1MiB owner queue divided
// across four handles permits 262144, so advertised reads use their minimum.
// Owner/queue caps
// remain independent; exceeding a budget refuses the whole operation.
// Trusted subscription-owned HTTP resources. The UUID selects a real live scope;
// it is not authority for a v1 handle. No shared host or LP2 changes are required.
export function createScopedStream({ controller, fields, join, error }) {
  const owners = new Map();
  const utf8 = new TextEncoder();
  const uuid = () => globalThis.crypto.randomUUID();
  const available = () => controller.methods['capabilities.stream.v1']() === 'http-pull.v1';
  const fail = message => { throw error(3, message); };
  const json = (raw, schema, keys) => {
    if (typeof raw !== 'string' || utf8.encode(raw).length > 1047552) fail('SCOPED_WIRE_LIMIT');
    let value; try { value = JSON.parse(raw); } catch { fail('INVALID_SCOPED_JSON'); }
    if (!value || Array.isArray(value) || typeof value !== 'object' ||
        Object.keys(value).length !== keys.length || !keys.every(k => Object.hasOwn(value, k)) || value.schema !== schema) fail('INVALID_SCOPED_SHAPE');
    return value;
  };
  const live = epoch => {
    const owner = owners.get(epoch);
    if (!owner || !owner.active) throw error(5, 'UNKNOWN_OR_REVOKED_OWNER');
    return owner;
  };
  const resource = (owner, id) => {
    if (typeof id !== 'string') fail('INVALID_RESOURCE_ID');
    const record = owner.resources.get(id);
    if (!record || !record.handle) throw error(4, 'UNKNOWN_OR_RELEASED_RESOURCE');
    return record;
  };
  const retire = (owner, id, record) => {
    if (owner.resources.get(id) !== record) return false;
    owner.resources.delete(id);
    if (record.handle) controller.methods['close.stream.v1'](record.handle);
    return true;
  };
  return {
    methods: {
      'capabilities.scoped.stream.v2'() { return available() ? 'http-pull-owned.v2' : ''; },
      async 'open.scoped.stream.v2'(raw) {
        const input = json(raw, 'lakeport.http.open/2', ['schema','ownerEpoch','request']);
        const owner = live(input.ownerEpoch);
        if (typeof input.request !== 'string') fail('INVALID_SCOPED_REQUEST');
        if (owner.resources.size >= 4) throw error(4, 'OWNER_RESOURCE_LIMIT');
        const id = uuid(), record = { handle: null, offset: 0, pending: false };
        owner.resources.set(id, record);
        try {
          const opened = await controller.openOwned(input.request, owner);
          const [handle, status, url, rawHeaders] = fields(opened, 4);
          record.handle = handle;
          if (!owner.active || owner.resources.get(id) !== record) {
            controller.methods['close.stream.v1'](handle);
            throw error(5, 'OWNER_REVOKED_UNKNOWN_OUTCOME');
          }
          // Public resource IDs are distinct from underlying unscoped handles.
          const headers = []; let rest = rawHeaders;
          while (rest) { const [k,v,tail] = fields(rest, 3); headers.push([k,v]); rest = tail; }
          const candidate = headers.find(([k]) => k.toLowerCase() === 'content-type')?.[1];
          const mime = typeof candidate === 'string' && candidate.length > 0 && utf8.encode(candidate).length <= 255 && !/[\r\n\0]/.test(candidate) ? candidate : 'application/octet-stream';
          // Unknown decoded length: compressed/network Content-Length is not a
          // promise about the bytes exposed by fetch's body decoder.
          const response = JSON.stringify({ schema:'lakeport.http.opened/2', resource: {
            schema:'lakeport.resource/1', ownerEpoch:owner.epoch, id, kind:'stream', mime, byteLength:null,
          }, status:+status, url, headers });
          if (utf8.encode(response).length > 1047552) throw error(6, 'RESPONSE_HEADERS_LIMIT');
          return response;
        } catch (e) { retire(owner, id, record); throw e; }
      },
      async 'read.scoped.stream.v2'(raw) {
        const input = json(raw, 'lakeport.resource.read/1', ['schema','ownerEpoch','id','offset','maxBytes']);
        const owner = live(input.ownerEpoch), record = resource(owner, input.id);
        if (!Number.isSafeInteger(input.offset) || input.offset < 0 || input.offset !== record.offset ||
            !Number.isSafeInteger(input.maxBytes) || input.maxBytes < 1 || input.maxBytes > 262144) fail('INVALID_RESOURCE_READ');
        if (record.pending) fail('ONE_PENDING_READ_PER_RESOURCE');
        record.pending = true;
        try {
          const chunk = await controller.methods['read.stream.v1'](join([record.handle, String(input.maxBytes)]));
          if (!owner.active || owner.resources.get(input.id) !== record) throw error(5, 'OWNER_REVOKED_OR_RESOURCE_RELEASED');
          const [offset,eof,dataBase64] = fields(chunk, 3);
          const response = JSON.stringify({ schema:'lakeport.resource.chunk/1', ownerEpoch:owner.epoch,
            id:input.id, offset:+offset, dataBase64, eof:eof === '1' });
          // Core emits canonical base64; count without another decoded copy.
          record.offset += dataBase64.length / 4 * 3 - (dataBase64.endsWith('==') ? 2 : dataBase64.endsWith('=') ? 1 : 0);
          if (eof === '1') retire(owner, input.id, record);
          return response;
        } catch (e) { retire(owner, input.id, record); throw e; }
        finally { record.pending = false; }
      },
      'release.scoped.stream.v2'(raw) {
        const input = json(raw, 'lakeport.resource.release/1', ['schema','ownerEpoch','id']);
        const owner = live(input.ownerEpoch);
        if (typeof input.id !== 'string') fail('INVALID_RESOURCE_ID');
        const record = owner.resources.get(input.id);
        return record && retire(owner, input.id, record) ? '1' : '0';
      },
    },
    streams: {
      'owner.stream.v2'(raw, emit, onError) {
        if (raw !== '') { onError(3, 'OWNER_SESSION_EXPECTS_EMPTY_CONFIG'); return () => {}; }
        if (!available()) { onError(4, 'SCOPED_STREAM_UNAVAILABLE'); return () => {}; }
        if (owners.size >= 4) { onError(4, 'OWNER_SESSION_LIMIT'); return () => {}; }
        const owner = { epoch:uuid(), active:true, callbacks:new Set(), resources:new Map(),
          register(cancel) {
            if (!this.active) { cancel(); return () => {}; }
            this.callbacks.add(cancel);
            return () => this.callbacks.delete(cancel);
          } };
        owners.set(owner.epoch, owner);
        const close = () => {
          if (!owner.active) return;
          owner.active = false; owners.delete(owner.epoch); owner.resources.clear();
          const callbacks = [...owner.callbacks]; owner.callbacks.clear();
          for (const cancel of callbacks) cancel();
        };
        try { emit(JSON.stringify({ schema:'lakeport.http.owner/2', ownerEpoch:owner.epoch,
          maxHandles:4, maxReadBytes:262144, maxBufferedBytes:1048576 })); }
        catch (e) { close(); throw e; }
        return close;
      },
    },
  };
}
