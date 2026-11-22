import schemaV1 from '../migrations/0001_init.sql';
import schemaV3 from '../migrations/0002_v3.sql';
import type { Row } from './types';
import { users, guilds, channels, messages, threads, SEED_EPOCH_MS } from './seed-data';

export const SEED_VERSION = '3';
const initialized = new WeakMap<D1Database, Promise<void>>();

/** Create or upgrade the schema and seed the v3 catalog once per database. */
export function ensureSeeded(db: D1Database): Promise<void> {
  let p = initialized.get(db);
  if (!p) { p = seed(db).catch(e => { initialized.delete(db); throw e; }); initialized.set(db, p); }
  return p;
}

const statements = (sql: string) => sql.split(';').map(s => s.trim()).filter(Boolean);

async function migrate(db: D1Database) {
  for (const sql of statements(schemaV1)) await db.prepare(sql).run();
  for (const sql of statements(schemaV3)) {
    const alter = /^ALTER TABLE (\w+) ADD COLUMN (\w+)/i.exec(sql);
    if (alter) {
      const cols = (await db.prepare(`PRAGMA table_info(${alter[1]})`).all<Row>()).results.map(c => c.name);
      if (cols.includes(alter[2])) continue;
    }
    try { await db.prepare(sql).run(); }
    catch (e) { if (!(alter && /duplicate column/i.test(String(e)))) throw e; } // a concurrent isolate won the race
  }
}

/** Multi-row INSERT OR IGNORE statements, chunked under D1's 100 bound parameters. */
function inserts(db: D1Database, table: string, columns: string[], rows: unknown[][]): D1PreparedStatement[] {
  const per = Math.max(1, Math.floor(100 / columns.length));
  const out: D1PreparedStatement[] = [];
  for (let i = 0; i < rows.length; i += per) {
    const chunk = rows.slice(i, i + per);
    const values = chunk.map(() => `(${columns.map(() => '?').join(',')})`).join(',');
    out.push(db.prepare(`INSERT OR IGNORE INTO ${table} (${columns.join(',')}) SELECT * FROM (VALUES ${values}) WHERE NOT EXISTS (SELECT 1 FROM meta WHERE key='seed_version' AND value='${SEED_VERSION}')`).bind(...chunk.flat()));
  }
  return out;
}

/** Reactors for a seeded `code:count:mine` spec: Walter first when the spec is his, then teammates, then fans. */
function reactors(spec: string): [string, string][] {
  const pool = users.map(u => u.id).filter(id => id !== 'walter');
  const out: [string, string][] = [];
  for (const part of spec.split(',').filter(Boolean)) {
    const [emoji, countText, mine] = part.split(':');
    const count = Number(countText) || 0;
    const people = mine === '1' ? ['walter', ...pool] : pool;
    for (let i = 0; i < count; i++) out.push([emoji, people[i] ?? `fan-${i}`]);
  }
  return out;
}

async function seed(db: D1Database) {
  await migrate(db);
  const done = await db.prepare("SELECT value FROM meta WHERE key='seed_version'").first<Row>();
  if (done?.value === SEED_VERSION) return;
  const guard = `WHERE NOT EXISTS (SELECT 1 FROM meta WHERE key='seed_version' AND value='${SEED_VERSION}')`;
  const byId = new Map(users.map(u => [u.id, u]));
  // One transactional batch; every statement re-checks the version, so concurrent cold starts are harmless.
  const batch: D1PreparedStatement[] = ['reactions', 'messages', 'threads', 'channels', 'guilds', 'users']
    .map(t => db.prepare(`DELETE FROM ${t} ${guard}`));
  batch.push(...inserts(db, 'users', ['id', 'name', 'short', 'title', 'role', 'color', 'avatar', 'presence', 'status', 'sort_order'],
    users.map((u, i) => [u.id, u.name, u.short, u.title, u.role, u.color, u.avatar, u.presence, u.status, i])));
  batch.push(...inserts(db, 'guilds', ['id', 'name', 'short_code', 'accent_hex', 'icon_kind', 'sort_order', 'tagline'],
    guilds.map((g, i) => [g.id, g.name, g.code, g.accent, 'initials', i, g.tagline])));
  batch.push(...inserts(db, 'channels', ['id', 'guild_id', 'category', 'name', 'topic', 'kind', 'sort_order'],
    channels.map((c, i) => [c.id, c.guild, c.category, c.name, c.topic, c.kind, i])));
  batch.push(...inserts(db, 'messages', ['seq', 'id', 'channel_id', 'client_msg_id', 'parent_id', 'author_id', 'author_name', 'author_role',
    'author_color', 'body', 'created_label', 'created_ms', 'thread_id', 'reply_to', 'stamp', 'pinned'],
    messages.map(m => {
      const u = byId.get(m.author);
      const ms = SEED_EPOCH_MS + m.stamp * 60000;
      return [m.seq, m.id, m.channel, m.id, '', m.author, u?.name ?? m.author, u?.role ?? 'MEMBER', u?.color ?? '#949ba4', m.body,
        new Date(ms).toISOString().slice(11, 16), ms, m.thread, m.replyTo, m.stamp, m.pinned ? 1 : 0];
    })));
  batch.push(...inserts(db, 'threads', ['id', 'channel_id', 'parent_id', 'title', 'author_id', 'tags', 'solved', 'pinned', 'activity', 'created', 'last_active'],
    threads.map(t => [t.id, t.channel, t.parent, t.title, t.author, t.tags.join(','), t.solved ? 1 : 0, t.pinned ? 1 : 0, t.activity, t.created, t.lastActive])));
  batch.push(...inserts(db, 'reactions', ['channel_id', 'message_id', 'emoji', 'user_id'],
    messages.flatMap(m => reactors(m.reactions).map(([emoji, user]) => [m.channel, m.id, emoji, user]))));
  batch.push(db.prepare(`INSERT OR REPLACE INTO meta (key, value) VALUES ('seed_version', '${SEED_VERSION}')`));
  await db.batch(batch);
}
