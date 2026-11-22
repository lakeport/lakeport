import { evaluate } from './policy';

// Demo app storage, subject to the same public identity/authentication limitation as
// existing chat. R2 and crypto are trusted effects; admission executes Lean Wasm.
export interface AttachmentEnv { ATTACHMENTS?: R2Bucket; ATTACHMENTS_V1?: string }
const prefix = '/api/attachments/v1/';
const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, PUT, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, X-Harbor-Filename',
  'Access-Control-Expose-Headers': 'Content-Type, X-Harbor-Filename, ETag',
};
function text(body: string, status = 200) { return new Response(body, { status, headers: { ...cors, 'Content-Type': 'text/plain; charset=utf-8' } }); }
async function plan(action: string, id: string, mime = '', length = '', digest = '', exists = '', previous = '') {
  return evaluate([action, id, mime, length, digest, exists, previous]);
}
export async function attachments(req: Request, env: AttachmentEnv): Promise<Response | null> {
  const path = new URL(req.url).pathname;
  if (!path.startsWith(prefix)) return null;
  if (req.method === 'OPTIONS') return new Response(null, { headers: cors });
  // Frontend must ship first. Default absent/false never advertises support.
  if (env.ATTACHMENTS_V1 !== 'enabled' || !env.ATTACHMENTS) return text('Attachment storage unavailable', 503);
  const [capability, limitText] = await evaluate(['attachment-capabilities.v1']);
  const maxBytes = Number(limitText);
  if (!Number.isSafeInteger(maxBytes) || maxBytes <= 0) return text('Invalid Lean attachment limit', 503);
  const id = path.slice(prefix.length);
  if (id === 'capabilities' && req.method === 'GET') return text(capability);
  const readPlan = await plan('attachment-read.v1', id);
  if (readPlan[0] !== 'ok') return text(readPlan[1], 400);
  const key = 'attachments/v1/' + id;
  if (req.method === 'GET') {
    const object = await env.ATTACHMENTS.get(key);
    if (!object) return text('Attachment not found', 404);
    const headers = new Headers(cors);
    headers.set('Content-Type', object.httpMetadata?.contentType || 'application/octet-stream');
    headers.set('Content-Disposition', 'attachment');
    headers.set('X-Content-Type-Options', 'nosniff');
    headers.set('X-Harbor-Filename', object.customMetadata?.filename || '');
    headers.set('ETag', object.httpEtag);
    return new Response(object.body, { headers });
  }
  if (req.method !== 'PUT') return text('Method not allowed', 405);
  const mime = req.headers.get('Content-Type') || '';
  const filename = req.headers.get('X-Harbor-Filename') || '';
  // Wire/header parser is glue. Canonical bounded UTF8 filename, never a filesystem path.
  let name: Uint8Array;
  try {
    const decoded = atob(filename); name = Uint8Array.from(decoded, c => c.charCodeAt(0));
    if (btoa(decoded) !== filename || name.length > 1024) return text('Invalid filename', 400);
    new TextDecoder('utf-8', { fatal: true, ignoreBOM: false }).decode(name);
  } catch { return text('Invalid filename', 400); }
  // Read with a bound even for chunked bodies/lying Content-Length.
  const reader = req.body?.getReader();
  const chunks: Uint8Array[] = []; let length = 0;
  try {
    if (reader) for (;;) {
      const part = await reader.read(); if (part.done) break;
      length += part.value.length;
      if (length > maxBytes) { await reader.cancel(); return text('Attachment too large', 413); }
      chunks.push(part.value);
    }
  } catch { return text('Upload interrupted; outcome unknown', 400); }
  finally { reader?.releaseLock(); }
  const bytes = new Uint8Array(length); let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.length; }
  const hash = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', bytes)), b => b.toString(16).padStart(2, '0')).join('');
  const old = await env.ATTACHMENTS.head(key);
  const decision = await plan('attachment-write.v1', id, mime, String(length), hash, old ? '1' : '0', old?.customMetadata?.sha256 || '');
  if (decision[0] !== 'ok') return text(decision[1], old ? 409 : 400);
  if (decision[1] === 'reuse') return text(id);
  const written = await env.ATTACHMENTS.put(key, bytes, {
    onlyIf: { etagDoesNotMatch: '*' },
    httpMetadata: { contentType: mime },
    customMetadata: { sha256: hash, filename },
  });
  if (!written) {
    const raced = await env.ATTACHMENTS.head(key);
    const retry = await plan('attachment-write.v1', id, mime, String(length), hash, raced ? '1' : '0', raced?.customMetadata?.sha256 || '');
    if (retry[0] !== 'ok' || retry[1] !== 'reuse') return text('Attachment id conflict', 409);
  }
  return text(id, 201);
}
