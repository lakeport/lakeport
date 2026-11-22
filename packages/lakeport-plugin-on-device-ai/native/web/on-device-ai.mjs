// @lakeport/on-device-ai — Browser on-device LanguageModel bridge
// Rejects deterministically with UNAVAILABLE (4) when browser built-in AI APIs are absent.

function escSeg(s) {
  let out = '';
  for (let i = 0; i < s.length; i++) {
    const ch = s[i];
    if (ch === '\\') out += '\\\\';
    else if (ch === '|') out += '\\p';
    else out += ch;
  }
  return out + '|';
}

function unescSeg(s) {
  let first = '';
  for (let i = 0; i < s.length; i++) {
    const ch = s[i];
    if (ch === '\\' && i + 1 < s.length) {
      const nxt = s[i + 1];
      if (nxt === '\\') { first += '\\'; i++; continue; }
      if (nxt === 'p') { first += '|'; i++; continue; }
    }
    if (ch === '|') return [first, s.slice(i + 1)];
    first += ch;
  }
  return [first, ''];
}

const packPair = (a, b) => escSeg(a) + b;

// Native properties retain authored order and duplicates across every host.
// This view resolves repeated keys by their final assignment.
function stringProperty(properties, key, fallback) {
  for (let i = properties.length - 1; i >= 0; i--) {
    const [name, value] = properties[i];
    if (name === key) return typeof value === 'string' ? value : fallback;
  }
  return fallback;
}

function pluginError(code, message) {
  const err = new Error(message);
  err.code = code;
  return err;
}

function getWebAiGlobal() {
  const api = globalThis.LanguageModel;
  return api && typeof api.create === 'function' && typeof api.availability === 'function'
    ? { kind: 'LanguageModel', api } : null;
}

async function readyModel() {
  const found = getWebAiGlobal();
  // Downloadable/downloading models are not ready. Never initiate hidden downloads.
  if (!found || await found.api.availability() !== 'available') {
    throw pluginError(4, 'Browser on-device LanguageModel is not ready');
  }
  return found;
}

const destroyedSessions = new WeakSet();
function destroySession(session) {
  if (session && !destroyedSessions.has(session)) {
    destroyedSessions.add(session);
    session.destroy?.();
  }
}

async function withSession(operation) {
  const found = await readyModel();
  const session = await found.api.create();
  try { return await operation(session); }
  finally { destroySession(session); }
}

export default {
  id: 'dev.lakeport.on-device-ai',
  methods: {
    async availability() {
      try {
        return await withSession(async session => {
          if (typeof session.prompt !== 'function') throw pluginError(4, 'LanguageModel.prompt is absent');
          return packPair('1', packPair('web-builtin-ai', packPair(
            typeof session.promptStreaming === 'function' ? '1' : '0', 'Web LanguageModel')));
        });
      } catch (error) {
        return packPair('0', packPair('unavailable', packPair('0', error?.message || String(error))));
      }
    },

    async summarize(payload) {
      const [maxStr, text] = unescSeg(payload || '');
      const maxSentences = Number(maxStr);
      if (!/^[0-9]+$/.test(maxStr) || !Number.isInteger(maxSentences) || maxSentences < 1 || maxSentences > 8) {
        throw pluginError(3, 'maxSentences must be 1...8');
      }
      return withSession(async session => packPair('web-builtin-ai', String(await session.prompt(
        `Summarize in at most ${maxSentences} sentence(s):\n${text}`))));
    },

    async rewrite(payload) {
      const [tone, text] = unescSeg(payload || '');
      if (!['concise', 'friendly', 'professional', 'proofread'].includes(tone)) {
        throw pluginError(3, 'Invalid rewrite tone');
      }
      return withSession(async session => packPair('web-builtin-ai', String(await session.prompt(
        `Rewrite with this instruction: ${tone}. Return only rewritten text:\n${text}`))));
    }
  },

  streams: {
    streamPrompt(payload, emit, onError) {
      let cancelled = false;
      let activeSession;
      (async () => {
        try {
          await withSession(async session => {
            activeSession = session;
            if (cancelled) return;
            if (typeof session.promptStreaming !== 'function') {
              throw pluginError(4, 'Browser LanguageModel streaming is unavailable');
            }
            for await (const chunk of session.promptStreaming(payload || '')) {
              if (cancelled) return;
              emit(packPair('0', String(chunk)));
            }
            if (!cancelled) emit(packPair('1', ''));
          });
        } catch (e) {
          if (!cancelled) onError(e?.code ?? 6, e?.message || String(e));
        }
      })();
      return () => { cancelled = true; destroySession(activeSession); };
    }
  },

  views: {
    'dev.lakeport.on-device-ai.badge': {
      mount(hostEl, props) {
        const pill = hostEl.ownerDocument.createElement('span');
        pill.setAttribute('data-on-device-ai-pill', '1');
        pill.style.cssText = 'display:inline-flex;align-items:center;padding:3px 10px;border-radius:999px;font-size:12px;font-weight:600;background:rgba(79,70,229,0.12);border:1px solid rgba(79,70,229,0.45);color:#4f46e5;';
        const lbl = stringProperty(props, 'label', 'Web Built-in AI');
        const st = stringProperty(props, 'status', 'unverified');
        pill.textContent = `✦ ${lbl} · ${st}`;
        hostEl.replaceChildren(pill);
      },
      update(hostEl, props) {
        const pill = hostEl.querySelector('[data-on-device-ai-pill="1"]');
        if (!pill) return;
        const lbl = stringProperty(props, 'label', 'Web Built-in AI');
        const st = stringProperty(props, 'status', 'unverified');
        pill.textContent = `✦ ${lbl} · ${st}`;
      }
    }
  }
};
