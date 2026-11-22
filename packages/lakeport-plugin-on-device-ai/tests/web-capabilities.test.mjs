import { test } from 'node:test';
import assert from 'node:assert/strict';
import plugin from '../native/web/on-device-ai.mjs';

test('capabilities require readiness; missing/downloadable APIs never create a model', async () => {
  const original = globalThis.LanguageModel;
  try {
    for (const status of [undefined, 'unavailable', 'downloadable', 'downloading']) {
      let creates = 0;
      globalThis.LanguageModel = {
        ...(status ? { availability: async () => status } : {}),
        create: async () => { creates++; throw Error('must not create'); },
      };
      assert.match(await plugin.methods.availability(), /^0\|unavailable\|0\|/);
      await assert.rejects(plugin.methods.summarize('2|Some text'), error => error.code === 4);
      assert.equal(creates, 0);
    }
  } finally { globalThis.LanguageModel = original; }
});

test('reports actual streaming support and destroys sessions on failure', async () => {
  const original = globalThis.LanguageModel;
  let destroyed = 0;
  try {
    globalThis.LanguageModel = {
      availability: async () => 'available',
      create: async () => ({
        prompt: async () => { throw Error('inference failed'); },
        destroy: () => { destroyed++; },
      }),
    };
    assert.equal(await plugin.methods.availability(), '1|web-builtin-ai|0|Web LanguageModel');
    assert.equal(destroyed, 1);
    await assert.rejects(plugin.methods.rewrite('friendly|Some text'), /inference failed/);
    assert.equal(destroyed, 2);
    await new Promise((resolve, reject) => plugin.streams.streamPrompt('text',
      () => reject(Error('Must not fake streaming')),
      code => { assert.equal(code, 4); resolve(); }));
    assert.equal(destroyed, 3);
    for (const payload of ['2junk|text', '-1|text', '0|text', '9|text']) {
      await assert.rejects(plugin.methods.summarize(payload), error => error.code === 3);
    }
    await assert.rejects(plugin.methods.rewrite('unknown|text'), error => error.code === 3);
  } finally { globalThis.LanguageModel = original; }
});
