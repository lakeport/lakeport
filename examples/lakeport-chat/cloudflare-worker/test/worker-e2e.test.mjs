// Real workerd + D1 + Durable Objects on an ephemeral port with an isolated, disk-backed database.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { rm, mkdir, readFile } from 'node:fs/promises';
import { spawn } from 'node:child_process';
import { createServer } from 'node:net';
import { setTimeout as delay } from 'node:timers/promises';
import { WebSocket } from 'undici';
import { buildSeed } from '../scripts/gen-seed-data.mjs';

const tmp = '/home/ubuntu/.cache/lakeport/tasks/cf-worker-v3';
const esc = v => String(v).replace(/\\/g, '\\\\').replace(/\t/g, '\\t').replace(/\n/g, '\\n');
const unesc = s => s.replace(/\\([\s\S])/g, (_, c) => c === 't' ? '\t' : c === 'n' ? '\n' : c);
const rec = (...f) => f.map(esc).join('\t');
const fields = l => l.split('\t').map(unesc);

test('Harbor Chat v3 on real workerd / D1 / hibernating WebSockets', { timeout: 180000 }, async t => {
  await mkdir(tmp, { recursive: true });
  const server = createServer(); await new Promise(r => server.listen(0, '127.0.0.1', r));
  const port = server.address().port; await new Promise(r => server.close(r));
  const state = tmp + '/state-' + Date.now();
  const child = spawn(process.execPath, ['node_modules/wrangler/bin/wrangler.js', 'dev', '--local', '--ip', '127.0.0.1', '--port', String(port), '--persist-to', state, '--show-interactive-dev-session=false'],
    { env: { ...process.env, TMPDIR: tmp, WRANGLER_SEND_METRICS: 'false', CI: '1' }, detached: true, stdio: ['ignore', 'pipe', 'pipe'] });
  let logs = ''; child.stdout.on('data', b => logs += b); child.stderr.on('data', b => logs += b);
  const sockets = [];
  t.after(async () => {
    for (const s of sockets) try { s.close(); } catch {}
    try { process.kill(-child.pid, 'SIGTERM'); } catch {}
    await Promise.race([new Promise(r => child.once('exit', r)), delay(5000)]);
    try { process.kill(-child.pid, 'SIGKILL'); } catch {}
    await rm(state, { recursive: true, force: true });
  });
  const base = 'http://127.0.0.1:' + port;
  let ready = false;
  for (let i = 0; i < 300; i++) { try { const healthResponse = await fetch(base + '/api/health'); if (healthResponse.ok) { ready = true; break; } if (healthResponse.status === 400) { logs += '\nHealth error: ' + await healthResponse.text(); break; } } catch {} if (child.exitCode !== null) break; await delay(200); }
  assert.ok(ready, logs);
  const get = async path => { const r = await fetch(base + path); assert.equal(r.status, 200, await r.clone().text()); return r; };
  const post = (path, body, type = 'application/json') => fetch(base + path, { method: 'POST', headers: { 'Content-Type': type }, body: typeof body === 'string' ? body : JSON.stringify(body) });

  // Health and the seeded catalog, identical to the offline client seed.
  const health = await (await get('/api/health')).json();
  assert.deepEqual(health, { ok: true, service: 'lakeport-harbor-chat', runtime: 'cloudflare-workerd', d1: true, durableObjects: true, schema: 3, formats: ['json', 'lp1', 'lp1v2'], policy: { engine: 'compiled-lean-wasm', abi: 1, fallback: false } });
  assert.equal(await (await get('/api/capabilities')).text(), 'CAPS\t1\tlp1,lp1v2\tthreads,forum,reactions,pins,solved,typing');
  const seed = buildSeed(await readFile(new URL('../../src/Domain/ChatSeed.lean', import.meta.url), 'utf8'));
  const boot = await (await get('/api/bootstrap?user=walter')).json();
  assert.equal(boot.users.length, 8); assert.equal(boot.guilds.length, 3); assert.equal(boot.channels.length, 24); assert.equal(boot.threads.length, 18);
  assert.deepEqual(boot.messages.map(m => [m.seq, m.id, m.channel_id, m.thread_id]), seed.messages.map(m => [m.seq, m.id, m.channel, m.thread]));
  assert.deepEqual(boot.users.map(u => [u.id, u.avatar, u.color]), seed.users.map(u => [u.id, u.avatar, u.color]));
  const fire = boot.messages.find(m => m.id === 'g10').reactions.find(r => r.emoji === 'fire');
  assert.deepEqual([fire.count, fire.me], [4, 1]);
  assert.deepEqual(boot.threads.find(x => x.id === 'p-erasure'), { ...boot.threads.find(x => x.id === 'p-erasure'), tags: 'proof,perf', solved: 1, parent_id: 'p-erasure' });

  // LP1 v2 bootstrap: under the cap, parents before threads before replies, client arities.
  const lp2 = await (await get('/api/bootstrap?format=lp1v2&user=walter')).text();
  assert.ok(Buffer.byteLength(lp2) < 48000);
  const lines = lp2.split('\n');
  const arity = { USER: 10, GUILD: 6, CHAN: 7, MSG: 13, THREAD: 12 };
  for (const l of lines) assert.equal(l.split('\t').length, arity[l.split('\t')[0]], l.slice(0, 60));
  assert.deepEqual(fields(lines[0]), ['USER', 'walter', 'Walter Lim', 'Walter', 'Founder · Release Lead', 'LEAD', '#f59e0b', 'avatars/walter.png', 'online', 'Shipping Lakeport v0.4']);
  const at = id => lines.findIndex(l => l.startsWith(id));
  assert.ok(at('MSG\t10\tg10\t') < at('THREAD\tt-avatars\t') && at('THREAD\tt-avatars\t') < at('MSG\t19\tg10-r1\t'));
  assert.match(await (await get('/api/bootstrap?format=lp1')).text(), /^GUILD\tlakeport\tLakeport Core\tLC\t#5865f2\tinitials/);

  async function connect(format, user, route = '/ws') {
    const ws = new WebSocket(base.replace('http', 'ws') + route + '?format=' + format + '&user=' + user + '&name=' + user);
    sockets.push(ws);
    const inbox = []; ws.addEventListener('message', e => inbox.push(format === 'json' ? JSON.parse(e.data) : e.data));
    await new Promise((r, j) => { ws.addEventListener('open', r, { once: true }); ws.addEventListener('error', j, { once: true }); });
    return { ws, inbox, async next(pred) {
      for (let i = 0; i < 240; i++) { const n = inbox.findIndex(pred); if (n >= 0) return inbox.splice(n, 1)[0]; await delay(25); }
      throw new Error('Missing event; inbox:\n' + inbox.map(x => JSON.stringify(x)).join('\n'));
    } };
  }
  // Hub sockets following every room (SUB *), one LP1 v2 and one JSON.
  const a = await connect('lp1v2', 'walter'), b = await connect('json', 'maya');
  a.ws.send(rec('SUB', '*', 'walter', 'Walter')); b.ws.send(JSON.stringify({ type: 'sub', channelId: '*' }));
  await b.next(x => x.type === 'presence' && x.channelId === '*' && x.onlineCount === 2);

  // Send: the client id becomes the message id, escaping survives, retries are idempotent.
  const body = 'Hello \t world\nwith \\ escapes';
  const send = rec('SEND', 'general', 'c-walter-5001', '', 'g8', 'walter', body);
  a.ws.send(send);
  const ack = await a.next(x => x.startsWith('ACK\tgeneral\tc-walter-5001\t'));
  assert.equal(fields(ack)[4], 'c-walter-5001');
  const msg = fields(await a.next(x => x.startsWith('MSG\t') && x.includes('c-walter-5001')));
  assert.deepEqual([msg[2], msg[3], msg[4], msg[5], msg[6], msg[12]], ['c-walter-5001', 'general', 'c-walter-5001', '', 'g8', body]);
  const bm = await b.next(x => x.type === 'msg' && x.message.id === 'c-walter-5001');
  assert.equal(bm.message.body, body); assert.equal(bm.message.reply_to, 'g8');
  a.ws.send(send); assert.equal(await a.next(x => x.startsWith('ACK\tgeneral\tc-walter-5001\t')), ack);
  const hist = await (await get('/api/channels/general/messages?limit=100')).json();
  assert.equal(hist.messages.filter(m => m.client_msg_id === 'c-walter-5001').length, 1);

  // Threads: create on a root message, reply inside, reject unknown threads, one thread per message.
  a.ws.send(rec('THREAD_NEW', 't-walter-5002', 'general', 'g11', 'Direct2D clipping', 'walter'));
  assert.equal(await a.next(x => x.startsWith('ACK\tgeneral\tthread:t-walter-5002\t')), rec('ACK', 'general', 'thread:t-walter-5002', 0, 't-walter-5002'));
  assert.deepEqual(fields(await a.next(x => x.startsWith('THREAD\tt-walter-5002\t'))).slice(0, 6), ['THREAD', 't-walter-5002', 'general', 'g11', 'Direct2D clipping', 'walter']);
  assert.equal((await b.next(x => x.type === 'thread')).thread.parent_id, 'g11');
  a.ws.send(rec('SEND', 'general', 'c-walter-5003', 't-walter-5002', '', 'walter', 'First reply'));
  assert.equal(fields(await a.next(x => x.startsWith('MSG\t') && x.includes('c-walter-5003')))[5], 't-walter-5002');
  assert.equal((await (await get('/api/channels/general/messages?thread=t-walter-5002')).json()).messages.length, 1);
  a.ws.send(rec('SEND', 'general', 'c-walter-5004', 't-nope', '', 'walter', 'lost'));
  assert.match(await a.next(x => x.startsWith('ERROR\t')), /Unknown thread/);
  a.ws.send(rec('THREAD_NEW', 't-walter-5005', 'general', 'g11', 'Duplicate', 'walter'));
  assert.equal(fields(await a.next(x => x.startsWith('ACK\tgeneral\tthread:t-walter-5005\t')))[4], 't-walter-5002');

  // Forum posts: starter + thread with tags, solved toggles twice, plain sends rejected in forums.
  a.ws.send(rec('POST_NEW', 'p-walter-5006', 'lean-proofs', 'c-walter-5006', 'Budget for kernel decide', 'proof,perf', 'walter', 'How long may it run?'));
  assert.equal(fields(await a.next(x => x.startsWith('ACK\tlean-proofs\tc-walter-5006\t')))[4], 'c-walter-5006');
  const thread = fields(await a.next(x => x.startsWith('THREAD\tp-walter-5006\t')));
  assert.deepEqual([thread[3], thread[6], thread[7]], ['c-walter-5006', 'proof,perf', '0']);
  const listed = (await (await get('/api/threads?channel=lean-proofs')).json()).threads.find(x => x.id === 'p-walter-5006');
  assert.deepEqual(listed.tags, ['proof', 'perf']);
  a.ws.send(rec('TOGGLE_SOLVED', 'lean-proofs', 'p-walter-5006', 'walter'));
  assert.equal(await a.next(x => x.startsWith('SOLVED\t')), 'SOLVED\tlean-proofs\tp-walter-5006\t1');
  a.ws.send(rec('TOGGLE_SOLVED', 'lean-proofs', 'p-walter-5006', 'walter'));
  assert.equal(await a.next(x => x.startsWith('SOLVED\t')), 'SOLVED\tlean-proofs\tp-walter-5006\t0');
  assert.equal((await b.next(x => x.type === 'solved' && !x.solved)).threadId, 'p-walter-5006');
  a.ws.send(rec('SEND', 'lean-proofs', 'c-walter-5007', '', '', 'walter', 'not a post'));
  assert.match(await a.next(x => x.startsWith('ERROR\t')), /POST_NEW/);

  // Pins and reactions (per-recipient `me` bits).
  a.ws.send(rec('TOGGLE_PIN', 'general', 'g9', 'walter'));
  assert.equal(await a.next(x => x.startsWith('PIN\t')), 'PIN\tgeneral\tg9\t1');
  a.ws.send(rec('TOGGLE_PIN', 'general', 'g9', 'walter'));
  assert.equal(await a.next(x => x.startsWith('PIN\t')), 'PIN\tgeneral\tg9\t0');
  a.ws.send(rec('TOGGLE_REACT', 'general', 'c-walter-5001', 'fire', 'walter'));
  assert.equal(await a.next(x => x.startsWith('REACT\t')), 'REACT\tgeneral\tc-walter-5001\tfire:1:1');
  const br = await b.next(x => x.type === 'react' && x.messageId === 'c-walter-5001');
  assert.deepEqual([br.reactions[0].count, br.reactions[0].me], [1, 0]);

  // Typing reaches every follower of the room.
  a.ws.send(rec('TYPING', 'general', 'walter', 'Walter', '1'));
  assert.equal((await b.next(x => x.type === 'typing')).active, true);

  // v1 compatibility: a legacy room socket with the eight-field SEND gets v1 records.
  const legacy = await connect('lp1', 'legacy', '/ws/room/general');
  legacy.ws.send(rec('SEND', 'general', 'legacy-1', '', 'legacy', 'Legacy', 'Tester', '#6366f1', 'v1 still works'));
  const lack = await legacy.next(x => x.startsWith('ACK\tgeneral\tlegacy-1\t'));
  const lmsg = fields(await legacy.next(x => x.startsWith('MSG\t') && x.includes('legacy-1')));
  assert.equal(lmsg.length, 13); assert.equal(lmsg[8], 'Tester'); assert.equal(lmsg[12], 'v1 still works');
  assert.equal((await b.next(x => x.type === 'msg' && x.message.client_msg_id === 'legacy-1')).message.author_name, 'legacy', 'socket identity wins over claimed names');

  // REST: JSON send fan-out, LP1 retry fallback, reactions, pins, posts and solved endpoints.
  assert.equal((await post('/api/channels/general/messages', { clientMsgId: 'rest-1', authorId: 'diego', body: 'REST fan-out' })).status, 200);
  assert.equal((await b.next(x => x.type === 'msg' && x.message.client_msg_id === 'rest-1')).message.author_name, 'Diego Alvarez');
  const fb = await post('/api/lp1', send, 'text/plain');
  assert.equal((await fb.text()).split('\n')[0], ack);
  const lfb = await post('/api/lp1', rec('SEND', 'general', 'legacy-1', '', 'legacy', 'Legacy', 'Tester', '#6366f1', 'v1 still works'), 'text/plain');
  assert.equal((await lfb.text()).split('\n')[0], lack);
  assert.equal((await (await post('/api/messages/g9/reactions', { emoji: 'rocket', userId: 'walter' })).json()).reactions[0].emoji, 'rocket');
  assert.equal((await (await post('/api/messages/g9/pin', { userId: 'walter' })).json()).pinned, true);
  const restPost = await (await post('/api/posts', { id: 'p-rest-1', channelId: 'bug-triage', clientMsgId: 'c-rest-1', title: 'REST post', tags: ['bug', 'nope'], authorId: 'aria', body: 'Repro inside' })).json();
  assert.deepEqual([restPost.message.id, restPost.thread.tags, restPost.thread.parent_id], ['c-rest-1', 'bug', 'c-rest-1']);
  assert.equal((await (await post('/api/threads/p-rest-1/solved', { userId: 'aria' })).json()).solved, true);
  const restThread = await (await post('/api/threads', { id: 't-rest-1', channelId: 'general', parentId: 'g13', title: 'Mobile captures', authorId: 'maya' })).json();
  assert.equal(restThread.parent_id, 'g13');
  assert.equal((await fetch(base + '/api/channels/nope/messages')).status, 400);

  b.ws.close(); await a.next(x => x.startsWith('PRESENCE\t*\t1')); a.ws.close(); legacy.ws.close();
});
