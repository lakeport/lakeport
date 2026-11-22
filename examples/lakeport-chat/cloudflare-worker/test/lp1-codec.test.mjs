// Unit laws for the Worker's LP1 codec (mirrors the kernel-checked client codec in src/Domain/WireLp1.lean).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { escapeField, unescapeField, line, parseCommand, eventLine, messageLine2, threadLine } from '../src/lp1.ts';

const alphabet = ['a', 'Z', '7', ' ', '\t', '\n', '\\', 't', 'n', '`', 'é', '→', '"', ','];
function* samples(n = 400) {
  let seed = 7;
  for (let i = 0; i < n; i++) {
    let s = ''; const len = (seed = (seed * 1103515245 + 12345) % 2147483648) % 24;
    for (let j = 0; j < len; j++) s += alphabet[(seed = (seed * 1103515245 + 12345) % 2147483648) % alphabet.length];
    yield s;
  }
}

test('escaping is lossless and delimiter-free, preserving CR like shared Lean', () => {
  for (const s of samples()) {
    const e = escapeField(s);
    assert.equal(unescapeField(e), s);
    assert.ok(!e.includes('\t') && !e.includes('\n'));
  }
  assert.equal(escapeField('a\r\nb'), 'a\r\\nb');
});

test('records split back into their fields', () => {
  for (const s of samples(100)) {
    const fields = ['MSG', s, s + '\t', '\\' + s];
    assert.deepEqual(line(...fields).split('\t').map(unescapeField), fields);
  }
});

test('v2 commands parse in the client field order', () => {
  assert.deepEqual(parseCommand(line('SEND', 'general', 'c-walter-1', 't-1', 'g8', 'walter', 'hi\tthere')),
    { type: 'send', legacy: false, channelId: 'general', clientMsgId: 'c-walter-1', threadId: 't-1', replyTo: 'g8', authorId: 'walter', body: 'hi\tthere' });
  assert.deepEqual(parseCommand(line('POST_NEW', 'p-1', 'lean-proofs', 'c-1', 'Title', 'proof,perf', 'walter', 'Body')).tags, ['proof', 'perf']);
  assert.deepEqual(parseCommand(line('POST_NEW', 'p-1', 'lean-proofs', 'c-1', 'Title', '', 'walter', 'Body')).tags, []);
  assert.equal(parseCommand(line('THREAD_NEW', 't-1', 'general', 'g1', 'Name', 'walter')).parentId, 'g1');
  assert.equal(parseCommand(line('TOGGLE_SOLVED', 'lean-proofs', 'p-wf', 'walter')).threadId, 'p-wf');
  assert.equal(parseCommand(line('TOGGLE_PIN', 'general', 'g1', 'walter')).messageId, 'g1');
  assert.equal(parseCommand(line('TYPING', 'general', 'walter', 'Walter', '1')).active, true);
  assert.throws(() => parseCommand(line('SEND', 'general')), /Invalid LP1 command/);
});

test('v1 SEND is recognised by its eight fields and keeps legacy framing', () => {
  const c = parseCommand(line('SEND', 'general', 'cid', 'g1', 'alice', 'Alice', 'Tester', '#6366f1', 'Hello'));
  assert.equal(c.legacy, true); assert.equal(c.replyTo, 'g1'); assert.equal(c.authorName, 'Alice');
});

test('v2 records have the arity the client decoder expects', () => {
  const m = { seq: 9, id: 'm', channel_id: 'general', client_msg_id: 'm', thread_id: 't', reply_to: '', author_id: 'walter', stamp: 1500,
    reactions: [{ emoji: 'fire', count: 2, me: 1 }], pinned: 1, body: 'multi\nline' };
  const msg = messageLine2(m).split('\t');
  assert.equal(msg.length, 13); assert.equal(msg[0], 'MSG'); assert.equal(msg[10], 'fire:2:1'); assert.equal(msg[11], '1');
  const t = threadLine({ id: 'p', channel_id: 'lean-proofs', parent_id: 'p', title: 'T', author_id: 'priya', tags: 'proof,perf', solved: 1, pinned: 0, activity: 3, created: 2, last_active: 'now' }).split('\t');
  assert.equal(t.length, 12); assert.equal(t[6], 'proof,perf'); assert.equal(t[7], '1');
  assert.equal(eventLine({ type: 'thread', thread: {} }, 'lp1'), null);
  assert.equal(eventLine({ type: 'react', channelId: 'c', messageId: 'm', reactions: [] }, 'lp1'), 'REACT\tc\tm\t-');
  assert.equal(eventLine({ type: 'react', channelId: 'c', messageId: 'm', reactions: [] }, 'lp1v2'), 'REACT\tc\tm\t');
});
