/**
 * Self-contained browser runtime for the Lakeport benchmark protocol fixture
 * (PROTOCOL_FIXTURE_NOT_LAKEPORT — validates harness/CDP/HMR protocol plumbing only).
 *
 * Implements Lakeport's documented HMR browser semantics:
 * - CSS-only swap (<link data-lakeport-css> href update + load completion)
 * - Generation-based candidate swap with state checkpoint/migration
 * - Focus, selection (start/end/direction), and scroll capture & restore
 * - IME composition deferral (`compositionstart` -> `compositionend`) with supersession
 * - Generation-scoped effect cancel-and-rebind (0 stale callbacks)
 * - Explicit full page reload on target-restart messages
 */

export function bootFixtureApp(initialCandidate) {
  const root = document.getElementById('lakeport-root');
  const state = {
    count: 0,
    generation: 1,
    stepDelta: initialCandidate.stepDelta || 1,
    viewMarker: initialCandidate.viewMarker,
    logicTag: initialCandidate.logicTag,
    isComposing: false,
    staleEffectCallbacks: 0,
    effectRebindCount: 0,
    activeEffectsBound: 0,
    deferredSupersededCount: 0,
    activatedTags: [initialCandidate.viewMarker],
  };

  let activeTimerId = null;
  let pendingDeferred = null;

  function bindGenerationEffect(gen) {
    if (activeTimerId !== null) {
      clearInterval(activeTimerId);
      activeTimerId = null;
    }
    state.activeEffectsBound = 1;
    state.effectRebindCount += 1;
    const myGen = gen;
    activeTimerId = setInterval(() => {
      if (myGen !== state.generation) {
        state.staleEffectCallbacks += 1;
      }
    }, 10);
  }

  function captureInteractiveState() {
    const input = root.querySelector('[data-bench-id="bench-input"]');
    const scroller = root.querySelector('[data-bench-id="bench-scroll"]');
    const active = document.activeElement;
    return {
      focusId: active?.getAttribute?.('data-bench-id') || null,
      inputValue: input ? input.value : 'lakeport-state-probe',
      selStart: input ? input.selectionStart : null,
      selEnd: input ? input.selectionEnd : null,
      selDir: input ? input.selectionDirection : 'none',
      scrollTop: scroller ? scroller.scrollTop : 0,
      scrollLeft: scroller ? scroller.scrollLeft : 0,
    };
  }

  function restoreInteractiveState(snap) {
    if (!snap) return;
    const input = root.querySelector('[data-bench-id="bench-input"]');
    const scroller = root.querySelector('[data-bench-id="bench-scroll"]');
    if (input) {
      input.value = snap.inputValue;
      if (snap.focusId === 'bench-input') {
        input.focus();
        if (typeof snap.selStart === 'number' && typeof snap.selEnd === 'number') {
          input.setSelectionRange(snap.selStart, snap.selEnd, snap.selDir || 'none');
        }
      }
    }
    if (scroller) {
      scroller.scrollTop = snap.scrollTop;
      scroller.scrollLeft = snap.scrollLeft;
    }
  }

  function renderTree(prevInteractive = null) {
    const main = document.createElement('main');
    main.setAttribute('data-bench-root', 'true');
    main.setAttribute('data-lp-gen', String(state.generation));

    const viewSpan = document.createElement('span');
    viewSpan.setAttribute('data-bench-view-marker', 'true');
    viewSpan.textContent = state.viewMarker;

    const logicSpan = document.createElement('span');
    logicSpan.setAttribute('data-bench-logic-tag', 'true');
    logicSpan.textContent = state.logicTag;

    const btn = document.createElement('button');
    btn.setAttribute('data-bench-inc', 'true');
    btn.textContent = 'Increment';
    btn.addEventListener('click', () => {
      state.count += state.stepDelta;
      stateSpan.textContent = String(state.count);
    });

    const stateSpan = document.createElement('span');
    stateSpan.setAttribute('data-bench-state', 'true');
    stateSpan.textContent = String(state.count);

    const stepSpan = document.createElement('span');
    stepSpan.setAttribute('data-bench-step-delta', 'true');
    stepSpan.textContent = String(state.stepDelta);

    const input = document.createElement('input');
    input.id = 'bench-input';
    input.setAttribute('data-bench-id', 'bench-input');
    input.value = prevInteractive ? prevInteractive.inputValue : 'lakeport-state-probe';
    input.addEventListener('compositionstart', () => {
      state.isComposing = true;
    });
    input.addEventListener('compositionend', () => {
      state.isComposing = false;
      if (pendingDeferred) {
        const nextMsg = pendingDeferred;
        pendingDeferred = null;
        void applyWasmCandidate(nextMsg);
      }
    });

    const scroller = document.createElement('div');
    scroller.id = 'bench-scroll';
    scroller.setAttribute('data-bench-id', 'bench-scroll');
    const inner = document.createElement('div');
    inner.className = 'scroll-inner';
    inner.textContent = 'scroll content';
    scroller.appendChild(inner);

    const probe = document.createElement('div');
    probe.setAttribute('data-bench-style-probe', 'true');
    probe.textContent = 'probe';

    main.append(viewSpan, logicSpan, btn, stateSpan, stepSpan, input, scroller, probe);
    root.replaceChildren(main);
    document.documentElement.dataset.lpGen = String(state.generation);
    restoreInteractiveState(prevInteractive);
  }

  async function applyCssSwap(msg) {
    const t0 = performance.now();
    const link = document.querySelector('link[data-lakeport-css]');
    const nextHref = `./bundle.css?v=${msg.sha256.slice(0, 12)}-${Date.now()}`;
    let tAttrDone = t0;
    await new Promise((resolve) => {
      const done = () => resolve();
      link.addEventListener('load', done, { once: true });
      link.addEventListener('error', done, { once: true });
      link.setAttribute('href', nextHref);
      tAttrDone = performance.now();
    });
    const tLoadDone = performance.now();
    window.__LP_BENCH_OBSERVER__?.recordHmrPhase({
      kind: 'css',
      transferMs: Math.max(0, tLoadDone - tAttrDone),
      publishMs: Math.max(0, tAttrDone - t0),
      domMutatedEpochMs: performance.timeOrigin + tLoadDone,
      transferBytes: msg.cssBytes || 0,
    });
  }

  async function applyWasmCandidate(msg) {
    if (state.isComposing) {
      if (pendingDeferred) {
        state.deferredSupersededCount += 1;
      }
      pendingDeferred = msg;
      return;
    }

    const tFetch0 = performance.now();
    const res = await fetch(msg.url, { cache: 'no-store' });
    const rawText = await res.text();
    const tFetch1 = performance.now();

    const tInst0 = performance.now();
    const cand = JSON.parse(rawText);
    const tInst1 = performance.now();

    const tMig0 = performance.now();
    const checkpoint = { count: state.count };
    const interactiveSnap = captureInteractiveState();
    const nextCount = checkpoint.count;
    const tMig1 = performance.now();

    const tPub0 = performance.now();
    // Cancel superseded generation effect BEFORE adopting new generation
    if (activeTimerId !== null) {
      clearInterval(activeTimerId);
      activeTimerId = null;
    }
    state.generation += 1;
    state.count = nextCount;
    state.stepDelta = cand.stepDelta || 1;
    state.viewMarker = cand.viewMarker;
    state.logicTag = cand.logicTag;
    state.activatedTags.push(cand.viewMarker);
    renderTree(interactiveSnap);
    bindGenerationEffect(state.generation);
    const tPub1 = performance.now();

    window.__LP_BENCH_OBSERVER__?.recordHmrPhase({
      kind: 'wasm',
      reload: msg.reload,
      transferMs: Math.max(0, tFetch1 - tFetch0),
      instantiateMs: Math.max(0, tInst1 - tInst0),
      migrateMs: Math.max(0, tMig1 - tMig0),
      publishMs: Math.max(0, tPub1 - tPub0),
      domMutatedEpochMs: performance.timeOrigin + performance.now(),
      transferBytes: rawText.length,
    });
  }

  renderTree(null);
  bindGenerationEffect(state.generation);

  const es = new EventSource('/__lakeport_hmr');
  let queue = Promise.resolve();
  es.addEventListener('message', (ev) => {
    let msg;
    try { msg = JSON.parse(String(ev.data || '')); } catch { return; }
    if (msg.type === 'css') {
      queue = queue.then(() => applyCssSwap(msg));
    } else if (msg.type === 'wasm') {
      queue = queue.then(() => applyWasmCandidate(msg));
    } else if (msg.type === 'target-restart') {
      window.location.reload();
    }
  });

  window.__LP_BENCH_APP__ = {
    getState: () => ({ ...state }),
  };
}
