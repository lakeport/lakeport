import { attachments } from './attachments';
import type { Env, Row, Command, Format } from './types';
import { ensureSeeded, SEED_VERSION } from './seed';
import { userLine, guildLine2, channelLine2, messageLine2, threadLine, guildLine, channelLine, messageLine, eventsText, parseCommand } from './lp1';
import { hydrate, channelOf } from './data';
import { capabilities, policyHealth } from './policy';
export { ChatRoomDO } from './room-do';

const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS', 'Access-Control-Allow-Headers': 'Content-Type, Accept' };
const BOOTSTRAP_CAP = 48000;
const respond = (value: unknown, text = false, status = 200) =>
  new Response(text ? String(value) : JSON.stringify(value), { status, headers: { ...cors, 'Content-Type': text ? 'text/plain; charset=utf-8' : 'application/json' } });
const formatParam = (url: URL): Format => { const f = url.searchParams.get('format'); return f === 'lp1v2' ? 'lp1v2' : f === 'lp1' ? 'lp1' : 'json'; };
const bytes = (s: string) => new TextEncoder().encode(s).length;

async function dispatch(env: Env, c: Command): Promise<Row[]> {
  const r = await env.CHAT_ROOM.get(env.CHAT_ROOM.idFromName(c.channelId!)).fetch('https://internal/command', { method: 'POST', body: JSON.stringify(c) });
  const events = await r.json<any>();
  if (!r.ok) throw new Error(events.error);
  return events as Row[];
}

/** Root messages first, then threads, then thread replies, so a client always meets a thread's parent before
    the thread and the thread before its replies. The newest history is kept under the byte cap. */
async function bootstrap(env: Env, user: string, format: Format) {
  const db = env.DB;
  const users = (await db.prepare('SELECT * FROM users ORDER BY sort_order').all<Row>()).results;
  const guilds = (await db.prepare('SELECT * FROM guilds ORDER BY sort_order').all<Row>()).results;
  const channels = (await db.prepare('SELECT * FROM channels ORDER BY sort_order').all<Row>()).results;
  const threads = (await db.prepare('SELECT * FROM threads ORDER BY created').all<Row>()).results;
  const rows = (await db.prepare("SELECT * FROM (SELECT *, ROW_NUMBER() OVER(PARTITION BY channel_id, thread_id ORDER BY seq DESC) AS rn FROM messages) WHERE rn<=40 ORDER BY seq").all<Row>()).results;
  const messages = await Promise.all(rows.map(r => hydrate(db, r, user)));
  if (format === 'json') return respond({ schema: Number(SEED_VERSION), users, guilds, channels, threads, messages });
  if (format === 'lp1') {
    const lines = [...guilds.map(guildLine), ...channels.map(channelLine)];
    let size = bytes(lines.join('\n'));
    for (const m of [...messages].reverse()) { const l = messageLine(m); const n = bytes(l) + 1; if (size + n < BOOTSTRAP_CAP) { lines.push(l); size += n; } }
    return respond(lines.join('\n'), true);
  }
  const head = [...users.map(userLine), ...guilds.map(guildLine2), ...channels.map(channelLine2)];
  let size = bytes(head.join('\n'));
  // Newest first within the cap, then emit in dependency order.
  const keptRoots: Row[] = []; const keptReplies: Row[] = [];
  const known = new Set(threads.map(t => t.id));
  for (const m of [...messages].reverse()) {
    const l = messageLine2(m); const n = bytes(l) + 1;
    if (size + n >= BOOTSTRAP_CAP - 4000) continue;
    if (m.thread_id && !known.has(m.thread_id)) continue;
    (m.thread_id ? keptReplies : keptRoots).push(m); size += n;
  }
  const rootIds = new Set(keptRoots.map(m => m.id));
  const keptThreads = threads.filter(t => rootIds.has(t.parent_id));
  const threadIds = new Set(keptThreads.map(t => t.id));
  const lines = [...head, ...keptRoots.reverse().map(messageLine2), ...keptThreads.map(threadLine),
    ...keptReplies.reverse().filter(m => threadIds.has(m.thread_id)).map(messageLine2)];
  return respond(lines.join('\n'), true);
}

export default { async fetch(req: Request, env: Env): Promise<Response> {
  const url = new URL(req.url), path = url.pathname, format = formatParam(url), user = url.searchParams.get('user') || 'guest';
  const text = format !== 'json';
  if (path.startsWith('/api/attachments/v1/')) {
    try { return (await attachments(req, env))!; }
    catch { return respond('Attachment service unavailable; upload outcome may be unknown', true, 503); }
  }
  if (req.method === 'OPTIONS') return new Response(null, { headers: cors });
  try {
    if (path === '/api/capabilities') return respond(await capabilities(), true);
    await ensureSeeded(env.DB);
    if (path === '/api/health') return respond({ ok: true, service: 'lakeport-harbor-chat', runtime: 'cloudflare-workerd', d1: true, durableObjects: true, schema: Number(SEED_VERSION), formats: ['json', 'lp1', 'lp1v2'], policy: await policyHealth() });
    if (path === '/ws' || path.startsWith('/ws/room/')) {
      if (path.startsWith('/ws/room/')) { url.searchParams.set('channel', decodeURIComponent(path.slice(9))); url.searchParams.set('fixed', '1'); }
      // Per-room objects isolate fan-out; /ws is the multiplexing hub (SUB <channel> or SUB *).
      return env.CHAT_ROOM.get(env.CHAT_ROOM.idFromName(path === '/ws' ? 'harbor-hub' : url.searchParams.get('channel')!)).fetch(new Request(url, req));
    }
    if (req.method === 'GET' && path === '/api/bootstrap') return bootstrap(env, user, format);
    if (req.method === 'GET' && path === '/api/threads') {
      const ch = url.searchParams.get('channel');
      const rows = (ch ? await env.DB.prepare('SELECT * FROM threads WHERE channel_id=? ORDER BY activity DESC').bind(ch).all<Row>()
        : await env.DB.prepare('SELECT * FROM threads ORDER BY activity DESC').all<Row>()).results;
      return format === 'lp1v2' ? respond(rows.map(threadLine).join('\n'), true) : respond({ threads: rows.map(t => ({ ...t, tags: t.tags ? String(t.tags).split(',') : [] })) });
    }
    const channel = path.match(/^\/api\/channels\/([^/]+)\/messages$/);
    if (channel) {
      const id = decodeURIComponent(channel[1]); await channelOf(env.DB, id);
      if (req.method === 'GET') {
        const limit = Math.max(1, Math.min(100, Number(url.searchParams.get('limit')) || 50));
        const before = Number(url.searchParams.get('beforeSeq')) || Number.MAX_SAFE_INTEGER;
        const thread = url.searchParams.get('thread');
        const rows = (thread !== null
          ? await env.DB.prepare('SELECT * FROM messages WHERE channel_id=? AND thread_id=? AND seq<? ORDER BY seq DESC LIMIT ?').bind(id, thread, before, limit).all<Row>()
          : await env.DB.prepare('SELECT * FROM messages WHERE channel_id=? AND seq<? ORDER BY seq DESC LIMIT ?').bind(id, before, limit).all<Row>()).results.reverse();
        const messages = await Promise.all(rows.map(r => hydrate(env.DB, r, user)));
        return respond(format === 'lp1v2' ? messages.map(messageLine2).join('\n') : format === 'lp1' ? messages.map(messageLine).join('\n') : { messages }, text);
      }
      if (req.method === 'POST') {
        const c = req.headers.get('content-type')?.includes('text/plain') ? parseCommand(await req.text()) : await req.json<Command>();
        c.type = 'send'; c.channelId = id;
        if (c.parentId && !c.replyTo) c.replyTo = c.parentId;
        const events = await dispatch(env, c);
        return respond(text ? eventsText(events, format) : { ...events[1], ack: events[0] }, text);
      }
    }
    const reaction = path.match(/^\/api\/messages\/([^/]+)\/(reactions|pin)$/);
    if (req.method === 'POST' && reaction) {
      const c = await req.json<Command>(); c.messageId = decodeURIComponent(reaction[1]); c.type = reaction[2] === 'pin' ? 'toggle_pin' : 'toggle_react';
      const m = await env.DB.prepare('SELECT channel_id FROM messages WHERE id=?').bind(c.messageId).first<Row>();
      if (!m) return respond({ error: 'Unknown message' }, false, 404);
      c.channelId = m.channel_id;
      const [event] = await dispatch(env, c);
      return respond(text ? eventsText([event], format) : event, text);
    }
    if (req.method === 'POST' && path === '/api/threads') {
      const c = await req.json<Command>(); c.type = 'thread_new';
      return respond((await dispatch(env, c))[1].thread);
    }
    if (req.method === 'POST' && path === '/api/posts') {
      const c = await req.json<Command>(); c.type = 'post_new'; 
      const events = await dispatch(env, c);
      return respond({ message: events[1].message, thread: events[2].thread, ack: events[0] });
    }
    const solved = path.match(/^\/api\/threads\/([^/]+)\/solved$/);
    if (req.method === 'POST' && solved) {
      const c = await req.json<Command>(); c.type = 'toggle_solved'; c.threadId = decodeURIComponent(solved[1]);
      const t = await env.DB.prepare('SELECT channel_id FROM threads WHERE id=?').bind(c.threadId).first<Row>();
      if (!t) return respond({ error: 'Unknown thread' }, false, 404);
      c.channelId = t.channel_id;
      return respond((await dispatch(env, c))[0]);
    }
    if (req.method === 'POST' && path === '/api/lp1') {
      const c = parseCommand(await req.text());
      const events = await dispatch(env, c);
      return respond(eventsText(events, c.legacy || url.searchParams.get('format') === 'lp1' ? 'lp1' : 'lp1v2'), true);
    }
    return respond({ error: 'Not found' }, false, 404);
  } catch (e) { return respond({ error: String(e) }, false, 400); }
} };
