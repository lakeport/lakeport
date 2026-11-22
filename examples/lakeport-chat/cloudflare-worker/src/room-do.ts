import { DurableObject } from 'cloudflare:workers';
import type { Env, Row, Command, Format } from './types';
import { ensureSeeded } from './seed';
import { eventLine, parseCommand } from './lp1';
import { send, createThread, createPost, toggleReact, togglePin, toggleSolved, hydrate, reactions, channelOf } from './data';

type Attachment = { userId: string; userName: string; format: Format; channelId: string; fixed?: boolean };
const formatOf = (v: string | null): Format => v === 'lp1v2' ? 'lp1v2' : v === 'lp1' ? 'lp1' : 'json';

/**
 * One object per channel serialises that channel's mutations and fans out to its room sockets
 * (`/ws/room/<channel>`). The `harbor-hub` object multiplexes `/ws` sockets: `SUB <channel>` follows one
 * room and `SUB *` follows every room (live unread counts). Socket identity comes from the connection.
 */
export class ChatRoomDO extends DurableObject<Env> {
  /** Commands run one at a time in arrival order (a thread is created before its first reply).
      Hub notifications bypass the chain: the hub waits on rooms, so they must never wait on it. */
  private chain: Promise<unknown> = Promise.resolve();
  private serial<T>(f: () => Promise<T>): Promise<T> {
    const run = this.chain.then(f);
    this.chain = run.catch(() => undefined);
    return run;
  }
  private emit(ws: WebSocket, event: Row) {
    try {
      const a = ws.deserializeAttachment() as Attachment;
      const text = a.format === 'json' ? JSON.stringify(event) : eventLine(event, a.format);
      if (text !== null) ws.send(text);
    } catch { /* closing peer */ }
  }
  private peers(channel: string) {
    return this.ctx.getWebSockets().filter(ws => { const a = ws.deserializeAttachment() as Attachment; return a.channelId === channel || a.channelId === '*'; });
  }
  private presence(channel: string, exclude?: WebSocket) {
    const users = new Map<string, string>();
    const peers = this.peers(channel).filter(ws => ws !== exclude);
    for (const ws of peers) { const a = ws.deserializeAttachment() as Attachment; users.set(a.userId, a.userName); }
    for (const ws of peers) this.emit(ws, { type: 'presence', channelId: channel, onlineCount: users.size, userNames: [...users.values()] });
  }
  /** Deliver events to every socket following `channel`, deriving each recipient's reaction `me` bits. */
  private async fanout(channel: string, events: Row[]) {
    for (const ws of this.peers(channel)) {
      const user = (ws.deserializeAttachment() as Attachment).userId;
      for (const e of events) {
        if (e.type === 'msg') this.emit(ws, { type: 'msg', message: await hydrate(this.env.DB, e.message, user) });
        else if (e.type === 'react') this.emit(ws, { ...e, reactions: await reactions(this.env.DB, e.messageId, user) });
        else this.emit(ws, e);
      }
    }
  }
  private hub() { return this.env.CHAT_ROOM.get(this.env.CHAT_ROOM.idFromName('harbor-hub')); }

  /** Apply one mutation; returns the requester's reply and fans the change out to rooms and the hub. */
  private async publish(c: Command): Promise<Row[]> {
    const db = this.env.DB;
    let reply: Row[];
    let broadcast: Row[];
    switch (c.type) {
      case 'send': {
        const m = await send(db, c);
        reply = [{ type: 'ack', channelId: c.channelId, clientMsgId: c.clientMsgId, seq: m.seq, messageId: m.id }, { type: 'msg', message: await hydrate(db, m, c.authorId!) }];
        broadcast = [{ type: 'msg', message: m }];
        break;
      }
      case 'thread_new': {
        const thread = await createThread(db, c);
        reply = [{ type: 'ack', channelId: c.channelId, clientMsgId: 'thread:' + c.id, seq: 0, messageId: thread.id }, { type: 'thread', thread }];
        broadcast = [{ type: 'thread', thread }];
        break;
      }
      case 'post_new': {
        const { message, thread } = await createPost(db, c);
        reply = [{ type: 'ack', channelId: c.channelId, clientMsgId: c.clientMsgId, seq: message.seq, messageId: message.id },
          { type: 'msg', message: await hydrate(db, message, c.authorId!) }, { type: 'thread', thread }];
        broadcast = [{ type: 'msg', message }, { type: 'thread', thread }];
        break;
      }
      case 'toggle_react': {
        await toggleReact(db, c);
        reply = [{ type: 'react', channelId: c.channelId, messageId: c.messageId, reactions: await reactions(db, c.messageId!, c.userId!) }];
        broadcast = [{ type: 'react', channelId: c.channelId, messageId: c.messageId }];
        break;
      }
      case 'toggle_pin': {
        const e = { type: 'pin', channelId: c.channelId, messageId: c.messageId, pinned: await togglePin(db, c) };
        reply = [e]; broadcast = [e];
        break;
      }
      case 'toggle_solved': {
        const t = await toggleSolved(db, c);
        const e = { type: 'solved', channelId: c.channelId, threadId: t.id, solved: !!t.solved };
        reply = [e]; broadcast = [e];
        break;
      }
      default: throw new Error('Unsupported command ' + c.type);
    }
    await this.fanout(c.channelId!, broadcast);
    await this.hub().fetch('https://internal/notify', { method: 'POST', body: JSON.stringify({ channelId: c.channelId, events: broadcast }) });
    return reply;
  }

  async fetch(req: Request): Promise<Response> {
    await ensureSeeded(this.env.DB);
    const url = new URL(req.url);
    if (req.method === 'POST' && url.pathname === '/notify') {
      const data = await req.json<{ channelId: string; events: Row[] }>();
      await this.fanout(data.channelId, data.events);
      return new Response('ok');
    }
    if (req.method === 'POST') {
      const c = await req.json<Command>();
      return this.serial(async () => {
        try { return Response.json(await this.publish(c)); }
        catch (e) { return Response.json({ error: String(e) }, { status: 400 }); }
      });
    }
    const channelId = url.searchParams.get('channel') || 'general';
    if (channelId !== '*') await channelOf(this.env.DB, channelId);
    if (req.headers.get('Upgrade')?.toLowerCase() !== 'websocket') return new Response('WebSocket required', { status: 426 });
    const pair = new WebSocketPair(); const [client, server] = Object.values(pair);
    this.ctx.acceptWebSocket(server);
    const a: Attachment = { userId: url.searchParams.get('user') || 'guest', userName: url.searchParams.get('name') || 'Guest',
      format: formatOf(url.searchParams.get('format')), fixed: url.searchParams.get('fixed') === '1', channelId };
    server.serializeAttachment(a);
    this.presence(channelId);
    return new Response(null, { status: 101, webSocket: client });
  }

  async webSocketMessage(ws: WebSocket, message: string | ArrayBuffer) {
    await this.serial(() => this.handleSocket(ws, message));
  }

  private async handleSocket(ws: WebSocket, message: string | ArrayBuffer) {
    try {
      if (typeof message !== 'string' || message.length > 16000) throw new Error('Invalid frame');
      const c = parseCommand(message);
      const a = ws.deserializeAttachment() as Attachment;
      if (c.type === 'ping') { this.emit(ws, { type: 'pong' }); return; }
      if (c.type === 'sub') {
        if (a.fixed && c.channelId !== a.channelId) throw new Error('Reconnect to /ws/room/' + c.channelId + ' or use /ws for SUB');
        if (c.channelId !== '*') await channelOf(this.env.DB, c.channelId);
        ws.serializeAttachment({ ...a, channelId: c.channelId! });
        this.presence(a.channelId); this.presence(c.channelId!);
        return;
      }
      if (a.channelId !== '*' && c.channelId !== a.channelId) throw new Error('Subscribe before sending to another room');
      if (c.type === 'typing') {
        for (const p of this.peers(c.channelId!)) this.emit(p, { type: 'typing', channelId: c.channelId, userId: a.userId, userName: a.userName, active: !!c.active });
        return;
      }
      if (c.type === 'send' || c.type === 'post_new' || c.type === 'thread_new') { c.authorId = a.userId; c.authorName = a.userName; }
      else c.userId = a.userId;
      let reply: Row[];
      if (a.fixed) reply = await this.publish(c);
      else {
        const r = await this.env.CHAT_ROOM.get(this.env.CHAT_ROOM.idFromName(c.channelId!)).fetch('https://internal/command', { method: 'POST', body: JSON.stringify(c) });
        const data = await r.json<any>();
        if (!r.ok) throw new Error(data.error);
        reply = data;
      }
      // Changes reach this socket through fan-out; the acknowledgement is personal.
      if (reply[0]?.type === 'ack') this.emit(ws, reply[0]);
    } catch (e) { this.emit(ws, { type: 'error', error: String(e) }); }
  }

  webSocketClose(ws: WebSocket, code: number) {
    const a = ws.deserializeAttachment() as Attachment;
    for (const p of this.peers(a.channelId)) if (p !== ws) this.emit(p, { type: 'typing', channelId: a.channelId, userId: a.userId, userName: a.userName, active: false });
    this.presence(a.channelId, ws);
    ws.close(code === 1006 ? 1000 : code);
  }
  webSocketError(ws: WebSocket) { this.webSocketClose(ws, 1011); }
}
