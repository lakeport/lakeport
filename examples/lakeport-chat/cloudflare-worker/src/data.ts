import type { Command, Row } from './types';
import { SEED_EPOCH_MS } from './seed-data';
import { authorize, type Plan } from './policy';

/** Minutes since the seed epoch: the clock the client groups and labels messages by. */
export const nowStamp = () => Math.max(0, Math.floor((Date.now() - SEED_EPOCH_MS) / 60000));


export async function reactions(db: D1Database, id: string, user: string): Promise<Row[]> {
  return (await db.prepare('SELECT emoji, COUNT(*) AS count, MAX(user_id = ?) AS me FROM reactions WHERE message_id = ? GROUP BY emoji ORDER BY MIN(rowid)').bind(user, id).all<Row>()).results;
}
export async function hydrate(db: D1Database, r: Row, user: string): Promise<Row> { return { ...r, reactions: await reactions(db, r.id, user) }; }

export async function channelOf(db: D1Database, id: string | undefined): Promise<Row> {
  const c = id ? await db.prepare('SELECT * FROM channels WHERE id=?').bind(id).first<Row>() : null;
  if (!c) throw new Error('Unknown channel');
  return c;
}
export const userOf = (db: D1Database, id: string) => db.prepare('SELECT * FROM users WHERE id=?').bind(id).first<Row>();
export const threadOf = (db: D1Database, id: string) => db.prepare('SELECT * FROM threads WHERE id=?').bind(id).first<Row>();

/** Insert (or find) a message by its idempotency key `(channel, clientMsgId)`. A URL-safe client id becomes
    the message id, so optimistic copies and server echoes share identity; collisions fall back to a UUID. */
async function insertMessage(db: D1Database, c: Command, threadId: string, replyTo: string, plan: Plan): Promise<Row> {
  const u = await userOf(db, c.authorId!);
  const now = Date.now();
  const ids = plan.preferredId ? [c.clientMsgId!, crypto.randomUUID()] : [crypto.randomUUID()];
  for (const id of ids) {
    try {
      await db.prepare('INSERT INTO messages (id,channel_id,client_msg_id,parent_id,author_id,author_name,author_role,author_color,body,created_label,created_ms,thread_id,reply_to,stamp,pinned) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,0) ON CONFLICT(channel_id, client_msg_id) DO NOTHING')
        .bind(id, c.channelId, c.clientMsgId, '', c.authorId, u?.name ?? c.authorName ?? c.authorId, u?.role ?? c.authorRole ?? 'MEMBER',
          u?.color ?? c.authorColor ?? '#949ba4', c.body, new Date(now).toISOString().slice(11, 16), now, threadId, replyTo, nowStamp()).run();
      break;
    } catch (e) { if (id !== ids[0] || !/UNIQUE/i.test(String(e))) throw e; }
  }
  return (await db.prepare('SELECT * FROM messages WHERE channel_id=? AND client_msg_id=?').bind(c.channelId, c.clientMsgId).first<Row>())!;
}

export async function send(db: D1Database, c: Command): Promise<Row> {
  const channel = await db.prepare('SELECT * FROM channels WHERE id=?').bind(c.channelId ?? '').first<Row>();
  const thread = await threadOf(db, c.threadId || '');
  const reply = await db.prepare('SELECT id FROM messages WHERE id=? AND channel_id=?').bind(c.replyTo || '', c.channelId ?? '').first<Row>();
  const plan = await authorize(c, { channel, thread, reply });
  const threadId = plan.thread, replyTo = plan.reply;
  const m = await insertMessage(db, c, threadId, replyTo, plan);
  if (threadId) await db.prepare("UPDATE threads SET activity = MAX(activity, ?), last_active = 'just now' WHERE id = ?").bind(m.stamp, threadId).run();
  return m;
}

/** Create a thread on a root message of a text channel (idempotent by thread id; one thread per message). */
export async function createThread(db: D1Database, c: Command): Promise<Row> {
  const channel = await db.prepare('SELECT * FROM channels WHERE id=?').bind(c.channelId ?? '').first<Row>();
  const parent = await db.prepare('SELECT * FROM messages WHERE id=? AND channel_id=?').bind(c.parentId ?? '', c.channelId ?? '').first<Row>();
  const existing = await threadOf(db, c.id || '');
  const plan = await authorize(c, { channel, parent, existing });
  if (plan.reuse) return existing!;
  const stamp = nowStamp();
  await db.prepare("INSERT OR IGNORE INTO threads (id,channel_id,parent_id,title,author_id,tags,solved,pinned,activity,created,last_active) VALUES (?,?,?,?,?,'',0,0,?,?,'just now')")
    .bind(c.id, c.channelId, c.parentId, c.title, c.authorId, stamp, stamp).run();
  return (await threadOf(db, c.id!)) ?? (await db.prepare('SELECT * FROM threads WHERE channel_id=? AND parent_id=?').bind(c.channelId, c.parentId).first<Row>())!;
}

/** Publish a forum post: its starter message plus the thread that carries title, tags and solved bit. */
export async function createPost(db: D1Database, c: Command): Promise<{ message: Row; thread: Row }> {
  const channel = await db.prepare('SELECT * FROM channels WHERE id=?').bind(c.channelId ?? '').first<Row>();
  const plan = await authorize(c, { channel });
  const message = await insertMessage(db, c, '', '', plan);
  const existing = await threadOf(db, c.id || '');
  const finish = await authorize({ ...c, type: 'post_finish' }, { existing, message });
  if (!finish.reuse) await db.prepare("INSERT OR IGNORE INTO threads (id,channel_id,parent_id,title,author_id,tags,solved,pinned,activity,created,last_active) VALUES (?,?,?,?,?,?,0,0,?,?,'just now')")
    .bind(c.id, c.channelId, message.id, c.title, c.authorId, plan.tags, message.stamp, message.stamp).run();
  return { message, thread: (await threadOf(db, c.id!))! };
}

export async function toggleReact(db: D1Database, c: Command) {
  const m = await db.prepare('SELECT * FROM messages WHERE id=?').bind(c.messageId).first<Row>();
  await authorize(c, { message: m });
  // A transactional D1 batch keeps the toggle atomic, including concurrent HTTP requests.
  await db.batch([
    db.prepare('INSERT INTO reactions (channel_id,message_id,emoji,user_id) VALUES (?,?,?,?) ON CONFLICT(message_id,emoji,user_id) DO UPDATE SET channel_id = ?').bind(c.channelId, c.messageId, c.emoji, c.userId, '__remove__'),
    db.prepare("DELETE FROM reactions WHERE message_id=? AND emoji=? AND user_id=? AND channel_id='__remove__'").bind(c.messageId, c.emoji, c.userId),
  ]);
}

/** Atomic pin toggle; returns the new state. */
export async function togglePin(db: D1Database, c: Command): Promise<boolean> {
  const m = await db.prepare('SELECT * FROM messages WHERE id=?').bind(c.messageId).first<Row>();
  await authorize(c, { message: m });
  await db.prepare('UPDATE messages SET pinned = 1 - pinned WHERE id=?').bind(c.messageId).run();
  return !!(await db.prepare('SELECT pinned FROM messages WHERE id=?').bind(c.messageId).first<Row>())!.pinned;
}

/** Atomic solved toggle on a forum post; returns the thread. */
export async function toggleSolved(db: D1Database, c: Command): Promise<Row> {
  const t = await threadOf(db, c.threadId || '');
  await authorize(c, { thread: t });
  await db.prepare('UPDATE threads SET solved = 1 - solved WHERE id=?').bind(t!.id).run();
  return (await threadOf(db, t!.id))!;
}
