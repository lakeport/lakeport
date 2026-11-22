#!/usr/bin/env node
// Derive src/seed-data.ts from the client's Lean seed (src/Domain/ChatSeed.lean), so the Worker seeds
// exactly the identifiers, order (sequence numbers), threads and forum posts the offline client ships.
//   node scripts/gen-seed-data.mjs          regenerate src/seed-data.ts
//   node scripts/gen-seed-data.mjs --check  exit 1 when src/seed-data.ts is stale
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const here = new URL('.', import.meta.url);
const leanPath = fileURLToPath(new URL('../../src/Domain/ChatSeed.lean', here));
const outPath = fileURLToPath(new URL('../src/seed-data.ts', here));

/** Read a Lean string literal starting at `i` (which points at the opening quote). */
function readString(src, i) {
  let out = '';
  for (let j = i + 1; j < src.length; j++) {
    const c = src[j];
    if (c === '"') return [out, j + 1];
    if (c === '\\') {
      const n = src[++j];
      out += n === 'n' ? '\n' : n === 't' ? '\t' : n === 'r' ? '\r' : n;
    } else out += c;
  }
  throw new Error('unterminated string at ' + i);
}

/** Split a Lean list body into top-level items (strings and nested brackets/braces/parens are respected). */
function topLevelItems(body) {
  const items = []; let depth = 0, cur = '';
  for (let i = 0; i < body.length; i++) {
    const c = body[i];
    if (c === '"') { const [, j] = readString(body, i); cur += body.slice(i, j); i = j - 1; continue; }
    if (c === '-' && body[i + 1] === '-') { while (i < body.length && body[i] !== '\n') i++; continue; }
    if ('([{'.includes(c)) depth++;
    if (')]}'.includes(c)) depth--;
    if (c === ',' && depth === 0) { if (cur.trim()) items.push(cur.trim()); cur = ''; continue; }
    cur += c;
  }
  if (cur.trim()) items.push(cur.trim());
  return items;
}

/** The bracketed list assigned by `def <name> ... := [ ... ]`. */
function listBody(src, name) {
  const start = src.indexOf(`def ${name} `);
  if (start < 0) throw new Error('missing def ' + name);
  const open = src.indexOf('[', src.indexOf(':=', start));
  let depth = 0;
  for (let i = open; i < src.length; i++) {
    const c = src[i];
    if (c === '"') { i = readString(src, i)[1] - 1; continue; }
    if (c === '[') depth++;
    if (c === ']' && --depth === 0) return src.slice(open + 1, i);
  }
  throw new Error('unterminated list ' + name);
}

const stamp = expr => {
  const m = /^\(?(yd|td) (\d+) (\d+)\)?$/.exec(expr.trim());
  if (!m) throw new Error('bad stamp ' + expr);
  return (m[1] === 'td' ? 1440 : 0) + Number(m[2]) * 60 + Number(m[3]);
};
const slugOfCtor = { nativeUi: 'native-ui' };
const ctor = v => { const k = v.trim().replace(/^\./, ''); return slugOfCtor[k] ?? k; };

/** `{ a := "x", b := .c, ... }` record fields. */
function record(item) {
  const inner = item.trim().replace(/^\{/, '').replace(/\}$/, '');
  const fields = {};
  for (const part of topLevelItems(inner)) {
    const m = /^(\w+)\s*:=\s*([\s\S]*)$/.exec(part.trim());
    if (!m) throw new Error('bad field ' + part);
    const v = m[2].trim();
    fields[m[1]] = v.startsWith('"') ? readString(v, 0)[0] : v.startsWith('.') ? ctor(v) : v;
  }
  return fields;
}

/** Tokens of a call like `say "a" "b" (yd 1 2) "c" (thread := some "t")`. */
function callArgs(item, head) {
  const s = item.trim();
  if (!s.startsWith(head + ' ')) throw new Error(`expected ${head}: ${s.slice(0, 40)}`);
  const pos = [], named = {};
  for (let i = head.length; i < s.length; i++) {
    const c = s[i];
    if (c === '"') { const [v, j] = readString(s, i); pos.push(v); i = j - 1; continue; }
    if (c === '(' || c === '[') {
      const close = c === '(' ? ')' : ']'; let depth = 0, j = i;
      for (; j < s.length; j++) {
        if (s[j] === '"') { j = readString(s, j)[1] - 1; continue; }
        if (s[j] === c) depth++;
        if (s[j] === close && --depth === 0) break;
      }
      const group = s.slice(i, j + 1);
      const nm = /^\((\w+)\s*:=\s*([\s\S]*)\)$/.exec(group);
      if (nm) named[nm[1]] = nm[2].trim(); else pos.push(group);
      i = j; continue;
    }
  }
  return { pos, named };
}
const namedString = v => v === undefined ? undefined : v.startsWith('some ') ? readString(v.slice(5).trim(), 0)[0] : v.startsWith('"') ? readString(v, 0)[0] : v;

export function buildSeed(src) {
  const users = topLevelItems(listBody(src, 'members')).map(record).map(r => ({
    id: r.id, name: r.name, short: r.short, title: r.title, role: r.role, color: r.color, avatar: r.avatar,
    presence: r.presence ?? 'online', status: r.status ?? '' }));
  const guilds = topLevelItems(listBody(src, 'guilds')).map(record).map(r => ({
    id: r.id, name: r.name, code: r.code, accent: r.accent, tagline: r.tagline ?? '' }));
  const channels = topLevelItems(listBody(src, 'channels')).map(record).map(r => ({
    id: r.id, guild: r.guild, category: r.category, name: r.name, topic: r.topic, kind: r.kind ?? 'text' }));
  const messages = topLevelItems(listBody(src, 'raw')).map((item, i) => {
    const { pos, named } = callArgs(item, 'say');
    const [id, channel, author, at, body, reactions = ''] = pos;
    return { seq: i + 1, id, channel, author, stamp: stamp(at), body, reactions,
      thread: namedString(named.thread) ?? '', replyTo: namedString(named.replyTo) ?? '', pinned: named.pinned === 'true' };
  });
  const threads = topLevelItems(listBody(src, 'threads')).map(item => {
    const { pos, named } = callArgs(item, 'thread');
    const [id, channel, parent, title, author, tagList] = pos;
    const tags = tagList ? topLevelItems(tagList.slice(1, -1)).map(ctor) : [];
    return { id, channel, parent, title, author, tags, solved: named.solved === 'true', pinned: named.pinned === 'true',
      following: named.following === 'true', activity: stamp(named.activity), created: stamp(named.created),
      lastActive: namedString(named.lastActive) ?? '' };
  });
  const voice = topLevelItems(listBody(src, 'voice')).map(item => {
    const m = /^\("([^"]+)",\s*\[(.*)\]\)$/.exec(item.trim());
    return { room: m[1], members: [...m[2].matchAll(/"([^"]+)"/g)].map(x => x[1]) };
  });
  return { users, guilds, channels, messages, threads, voice };
}

export function renderSeed(seed) {
  const block = (name, type, rows) => `export const ${name}: ${type}[] = [\n${rows.map(r => '  ' + JSON.stringify(r)).join(',\n')}\n];\n`;
  return `// GENERATED by scripts/gen-seed-data.mjs from src/Domain/ChatSeed.lean (the offline client seed). Do not edit.
// The Worker seeds the same identifiers in the same order, so sequence numbers match and a live bootstrap
// deduplicates against the client's built-in history.
import type { SeedUser, SeedGuild, SeedChannel, SeedMessage, SeedThread, SeedVoice } from './types';

/** Seed stamps are minutes since 2026-11-13 00:00 UTC. */
export const SEED_EPOCH_MS = Date.UTC(2026, 10, 13);

${block('users', 'SeedUser', seed.users)}
${block('guilds', 'SeedGuild', seed.guilds)}
${block('channels', 'SeedChannel', seed.channels)}
${block('messages', 'SeedMessage', seed.messages)}
${block('threads', 'SeedThread', seed.threads)}
${block('voice', 'SeedVoice', seed.voice)}`;
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const text = renderSeed(buildSeed(readFileSync(leanPath, 'utf8')));
  if (process.argv.includes('--check')) {
    const current = readFileSync(outPath, 'utf8');
    if (current !== text) { console.error('src/seed-data.ts is stale: run node scripts/gen-seed-data.mjs'); process.exit(1); }
    console.log('seed-data.ts matches ChatSeed.lean');
  } else {
    writeFileSync(outPath, text);
    const s = buildSeed(readFileSync(leanPath, 'utf8'));
    console.log(`wrote ${outPath}: ${s.users.length} users, ${s.guilds.length} guilds, ${s.channels.length} channels, ${s.messages.length} messages, ${s.threads.length} threads`);
  }
}
