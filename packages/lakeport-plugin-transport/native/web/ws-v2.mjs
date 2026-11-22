// Versioned WebSocket v2 (Web/ESM) with binary/text frames, subprotocols, and Connection header normalization helpers.

export function normalizeConnectionTokens(raw) {
  return String(raw || '')
    .split(',')
    .map(s => s.trim().toLowerCase())
    .filter(Boolean);
}

export function normalizeConnectionHeader(raw) {
  return [...new Set(normalizeConnectionTokens(raw))].join(', ');
}

export function hasUpgradeToken(raw) {
  return normalizeConnectionTokens(raw).includes('upgrade');
}

export function createWebSocketV2({ WebSocketImpl = globalThis.WebSocket, bytes64, from64, error }) {
  const sockets = new Map();
  const listeners = new Set();

  function emitEvent(ev) {
    const raw = JSON.stringify(ev);
    for (const emit of listeners) {
      try { emit(raw); } catch {}
    }
  }

  function parseObj(raw) {
    let p;
    try { p = JSON.parse(raw); } catch { throw error(3, 'invalid JSON'); }
    if (!p || typeof p !== 'object' || Array.isArray(p)) throw error(3, 'JSON object required');
    return p;
  }

  return {
    streams: {
      'ws.events.v2'(_raw, emit) {
        listeners.add(emit);
        return () => listeners.delete(emit);
      },
    },
    methods: {
      'ws.capabilities.v2'() {
        return typeof WebSocketImpl === 'function' ? 'ws.v2' : '';
      },
      'ws.connect.v2'(raw) {
        if (typeof WebSocketImpl !== 'function') throw error(4, 'WebSocket unavailable');
        const p = parseObj(raw);
        if (typeof p.id !== 'string' || !p.id || p.id.length > 64) throw error(3, 'invalid ws id');
        if (typeof p.url !== 'string' || !/^wss?:\/\//.test(p.url)) throw error(3, 'ws/wss URL required');
        if (sockets.has(p.id)) throw error(3, 'duplicate active ws id');
        if (sockets.size >= 8) throw error(4, 'ws connection limit');
        const protos = Array.isArray(p.protocols) ? p.protocols.map(String) : [];
        const ws = protos.length ? new WebSocketImpl(p.url, protos) : new WebSocketImpl(p.url);
        ws.binaryType = 'arraybuffer';
        sockets.set(p.id, ws);
        ws.addEventListener('open', () => {
          emitEvent({ id: p.id, type: 'open', protocol: ws.protocol || '' });
        });
        ws.addEventListener('message', async (ev) => {
          if (typeof ev.data === 'string') {
            emitEvent({ id: p.id, type: 'text', data: ev.data });
          } else if (ev.data instanceof ArrayBuffer) {
            emitEvent({ id: p.id, type: 'binary', dataBase64: bytes64(new Uint8Array(ev.data)) });
          } else if (ev.data && typeof ev.data.arrayBuffer === 'function') {
            const buf = await ev.data.arrayBuffer();
            emitEvent({ id: p.id, type: 'binary', dataBase64: bytes64(new Uint8Array(buf)) });
          }
        });
        ws.addEventListener('error', () => {
          emitEvent({ id: p.id, type: 'error', message: 'WebSocket transport error' });
        });
        ws.addEventListener('close', (ev) => {
          sockets.delete(p.id);
          emitEvent({ id: p.id, type: 'close', code: ev.code ?? 1006, reason: ev.reason ?? '' });
        });
        return '1';
      },
      'ws.send.v2'(raw) {
        const p = parseObj(raw);
        const ws = sockets.get(p.id);
        if (!ws || ws.readyState !== 1) throw error(4, 'socket not open');
        if (p.kind === 'text') {
          if (typeof p.data !== 'string') throw error(3, 'text data required');
          ws.send(p.data);
          return '1';
        }
        if (p.kind === 'binary') {
          const bytes = from64(p.dataBase64 || '');
          ws.send(bytes);
          return '1';
        }
        throw error(3, 'invalid frame kind');
      },
      'ws.close.v2'(raw) {
        const p = parseObj(raw);
        const ws = sockets.get(p.id);
        if (!ws) return '0';
        sockets.delete(p.id);
        try { ws.close(Number(p.code || 1000), String(p.reason || '')); } catch {}
        return '1';
      },
    },
  };
}
