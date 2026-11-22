import type { Command, Format, Row } from './types';
/*
 * LP1 framing: one record per line, tab-separated fields, and inside a field `\\`, `\t`, `\n` escapes.
 * v2 records mirror `Harbor.Wire.Frame.fields` in the client (src/Domain/WireLp1.lean), whose
 * `decode (encode f) = some f` law is kernel-checked; v1 records are kept for older clients.
 */
export const escapeField = (v: unknown) =>
  String(v ?? '').replace(/\\/g, '\\\\').replace(/\t/g, '\\t').replace(/\n/g, '\\n');
/** Inverse of `escapeField` (same rule as the client: `\x` decodes to `x`, except `\t` and `\n`). */
export const unescapeField = (s: string) => s.replace(/\\([\s\S])/g, (_, c: string) => c === 't' ? '\t' : c === 'n' ? '\n' : c);
export const line = (...fields: unknown[]) => fields.map(escapeField).join('\t');
const bit = (b: unknown) => (b ? '1' : '0');
export const reactionsSpec = (rs: Row[] = []) => rs.map(r => `${r.emoji}:${r.count}:${r.me ? 1 : 0}`).join(',');
export const TAGS = ['proof', 'rfc', 'bug', 'perf', 'native-ui'];

/* ---------------------------------------------------------------- v2 records */
export const userLine = (u: Row) => line('USER', u.id, u.name, u.short, u.title, u.role, u.color, u.avatar, u.presence, u.status);
export const guildLine2 = (g: Row) => line('GUILD', g.id, g.name, g.short_code, g.accent_hex, g.tagline ?? '');
export const channelLine2 = (c: Row) => line('CHAN', c.id, c.guild_id, c.category, c.name, c.topic, c.kind);
export const messageLine2 = (m: Row) => line('MSG', m.seq, m.id, m.channel_id, m.client_msg_id, m.thread_id ?? '', m.reply_to ?? '',
  m.author_id, m.stamp ?? 0, '', reactionsSpec(m.reactions), bit(m.pinned), m.body);
export const threadLine = (t: Row) => line('THREAD', t.id, t.channel_id, t.parent_id, t.title, t.author_id, t.tags ?? '',
  bit(t.solved), bit(t.pinned), t.activity ?? 0, t.created ?? 0, t.last_active ?? '');

/* ---------------------------------------------------------------- v1 records (legacy clients) */
export const guildLine = (r: Row) => line('GUILD', r.id, r.name, r.short_code, r.accent_hex, r.icon_kind);
export const channelLine = (r: Row) => line('CHAN', r.id, r.guild_id, r.category, r.name, r.topic, r.kind);
export const messageLine = (r: Row) => line('MSG', r.seq, r.id, r.channel_id, r.client_msg_id, r.reply_to || r.parent_id || '',
  r.author_id, r.author_name, r.author_role, r.author_color, r.created_label, reactionsSpec(r.reactions) || '-', r.body);

/** Encode one event for a socket or response; `null` when the event has no v1 form. */
export function eventLine(r: Row, format: Format): string | null {
  const v2 = format === 'lp1v2';
  switch (r.type) {
    case 'msg': return v2 ? messageLine2(r.message) : messageLine(r.message);
    case 'thread': return v2 ? threadLine(r.thread) : null;
    case 'ack': return line('ACK', r.channelId, r.clientMsgId, r.seq, r.messageId);
    case 'react': return line('REACT', r.channelId, r.messageId, reactionsSpec(r.reactions) || (v2 ? '' : '-'));
    case 'pin': return v2 ? line('PIN', r.channelId, r.messageId, bit(r.pinned)) : null;
    case 'solved': return v2 ? line('SOLVED', r.channelId, r.threadId, bit(r.solved)) : null;
    case 'typing': return line('TYPING', r.channelId, r.userId, r.userName, bit(r.active));
    case 'presence': return line('PRESENCE', r.channelId, r.onlineCount, r.userNames.join(','));
    case 'pong': return 'PONG';
    default: return line('ERROR', r.error ?? r.type);
  }
}
export const eventsText = (events: Row[], format: Format) =>
  events.map(e => eventLine(e, format)).filter((l): l is string => l !== null).join('\n');

const V2: Record<string, (keyof Command)[]> = {
  SEND: ['channelId', 'clientMsgId', 'threadId', 'replyTo', 'authorId', 'body'],
  THREAD_NEW: ['id', 'channelId', 'parentId', 'title', 'authorId'],
  POST_NEW: ['id', 'channelId', 'clientMsgId', 'title', 'tags', 'authorId', 'body'],
  TOGGLE_REACT: ['channelId', 'messageId', 'emoji', 'userId'],
  TOGGLE_PIN: ['channelId', 'messageId', 'userId'],
  TOGGLE_SOLVED: ['channelId', 'threadId', 'userId'],
  TYPING: ['channelId', 'userId', 'userName', 'active'],
  SUB: ['channelId', 'userId', 'userName'],
  PING: [],
};
const V1_SEND: (keyof Command)[] = ['channelId', 'clientMsgId', 'replyTo', 'authorId', 'authorName', 'authorRole', 'authorColor', 'body'];

/** Parse a JSON command or one LP1 record (v1 SEND is recognised by its eight fields). */
export function parseCommand(text: string): Command {
  if (text.trimStart().startsWith('{')) {
    const c = JSON.parse(text);
    if (!c || typeof c !== 'object') throw new Error('Expected command');
    c.type = String(c.type).toLowerCase();
    if (c.active !== undefined) c.active = c.active === true || c.active === 1 || c.active === '1';
    if (c.parentId && !c.replyTo && c.type === 'send') c.replyTo = c.parentId;
    return c;
  }
  const [type, ...v] = text.replace(/\r?\n$/, '').split('\t').map(unescapeField);
  const keys = type === 'SEND' && v.length === V1_SEND.length ? V1_SEND : V2[type];
  if (!keys || v.length !== keys.length) throw new Error('Invalid LP1 command');
  const c: Command = { type: type.toLowerCase(), legacy: keys === V1_SEND };
  keys.forEach((k, i) => {
    if (k === 'active') c.active = v[i] === '1';
    else if (k === 'tags') c.tags = v[i] ? v[i].split(',') : [];
    else (c as unknown as Record<string, unknown>)[k] = v[i];
  });
  return c;
}
