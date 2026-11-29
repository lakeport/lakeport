import test from 'node:test';
import assert from 'node:assert/strict';
import * as W from '../web-runtime/wire2.mjs';
import { LakeportSession } from '../web-runtime/boot.mjs';
import { LIFECYCLE } from '../web-runtime/runtime-abi.mjs';
import { actualCodec } from './fixtures/actual-codec.mjs';

test('describeReject names StyledApp.profile fields, defaults, override syntax, and docs slug', () => {
  const inputCount = W.describeReject({ kind: 'commandTooMany' }, { payloadType: 'elementCapture' });
  assert.match(inputCount, /StyledApp\.profile\.input\.maxCount/);
  assert.match(inputCount, /default 64/);
  assert.match(inputCount, /profile :=/);
  assert.match(inputCount, /lakeport docs command-limits/);

  const drainCount = W.describeReject({ kind: 'commandTooMany' }, { payloadType: 'drain' });
  assert.match(drainCount, /StyledApp\.profile\.drain\.maxCount/);
  assert.match(drainCount, /default 64/);
  assert.match(drainCount, /lakeport docs command-limits/);

  const inputBytes = W.describeReject({ kind: 'commandTotalTooLarge' }, { payloadType: 'named' });
  assert.match(inputBytes, /StyledApp\.profile\.input\.maxTotalBytes/);
  assert.match(inputBytes, /default 131072 bytes/);
  assert.match(inputBytes, /profile :=/);
  assert.match(inputBytes, /lakeport docs command-limits/);

  const drainBytes = W.describeReject({ kind: 'commandTotalTooLarge' }, { payloadType: 'drain' });
  assert.match(drainBytes, /StyledApp\.profile\.drain\.maxTotalBytes/);
  assert.match(drainBytes, /default 131072 bytes/);
  assert.match(drainBytes, /lakeport docs command-limits/);

  // Backwards-compatible single-argument call still names both input and drain fields.
  const generic = W.describeReject({ kind: 'commandTooMany' });
  assert.match(generic, /StyledApp\.profile\.input\.maxCount/);
  assert.match(generic, /StyledApp\.profile\.drain\.maxCount/);
  assert.match(generic, /lakeport docs command-limits/);
});

test('LakeportSession logs commandTooMany and commandTotalTooLarge to console.error and records named-field lastRefusal', () => {
  const errors = [];
  const devReports = [];
  const origConsoleError = console.error;
  console.error = (...args) => errors.push(args.join(' '));
  try {
    let nextReject = [4, 0, 0, 0];
    const client = {
      codec: actualCodec(),
      init: () => ({ ok: true }),
      dispatch: () => ({ class: 'refused', token: 1, publicBytes: new Uint8Array(56) }),
      acceptCanonical: () => ({ status: 'refused', rejectDTO: nextReject }),
      lifecycle: () => LIFECYCLE.READY,
      dispose: () => ({ ok: true }),
      canonicalNode: () => null,
      canonicalRoots: () => [],
      canonicalIds: () => [],
      canonicalRouters: () => [],
    };
    const session = new LakeportSession({ client, container: null });
    session._onDevRefusal = ref => devReports.push(ref);
    session.session.started = true;

    const r1 = session.send({ type: 'named', messageId: 3, bytes: new Uint8Array(0) });
    assert.equal(r1.class, 'refused');
    assert.equal(r1.reject.kind, 'commandTooMany');
    assert.match(session.lastRefusal.text, /StyledApp\.profile\.input\.maxCount/);
    assert.match(session.lastRefusal.text, /lakeport docs command-limits/);
    assert.equal(errors.length, 1);
    assert.match(errors[0], /\[lakeport\] commandTooMany:/);
    assert.match(errors[0], /StyledApp\.profile\.input\.maxCount/);
    assert.equal(devReports.length, 1);
    assert.equal(devReports[0].text, session.lastRefusal.text);

    nextReject = [7, 0, 0, 0];
    const r2 = session.send({ type: 'drain' });
    assert.equal(r2.class, 'refused');
    assert.equal(r2.reject.kind, 'commandTotalTooLarge');
    assert.match(session.lastRefusal.text, /StyledApp\.profile\.drain\.maxTotalBytes/);
    assert.match(session.lastRefusal.text, /default 131072 bytes/);
    assert.match(session.lastRefusal.text, /lakeport docs command-limits/);
    assert.equal(errors.length, 2);
    assert.match(errors[1], /\[lakeport\] commandTotalTooLarge:/);
    assert.match(errors[1], /StyledApp\.profile\.drain\.maxTotalBytes/);
    assert.equal(devReports.length, 2);
  } finally {
    console.error = origConsoleError;
  }
});
