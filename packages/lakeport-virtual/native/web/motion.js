/**
 * Lakeport Web Motion Runtime — 60/120Hz UI-Thread Spring, Timing, Interpolation & Gesture Driver
 *
 * Mirrors `packages/lakeport-native-motion/src/lp_gesture_spring.c` using the same RK4 sub-stepped
 * damped harmonic oscillator solver (500Hz internal substep), velocity tracker, rubber-band
 * resistance, detent snap projection, and discrete event dispatch.
 *
 * Drives GPU-composited `transform`, `opacity`, and `clip-path` directly on DOM elements inside
 * `requestAnimationFrame` with ZERO per-frame Lean Wasm round-trips, notifying Lean ONLY on
 * discrete state transitions (gesture start/end, snap threshold crossed, detent changed,
 * sheet dismissed, swipe-back committed/cancelled, spring settled, long-press triggered).
 */

const MAX_DT_SEC = 0.050;
const SPRING_SUBSTEP = 0.002;
const EPS = 1e-9;

export const SpringPresets = Object.freeze({
  default: Object.freeze({ stiffness: 180, damping: 20, mass: 1.0, restDisplacementThreshold: 0.5, restSpeedThreshold: 0.5, overshootClamping: false }),
  bouncy:  Object.freeze({ stiffness: 260, damping: 14, mass: 1.0, restDisplacementThreshold: 0.5, restSpeedThreshold: 0.5, overshootClamping: false }),
  snappy:  Object.freeze({ stiffness: 380, damping: 30, mass: 0.9, restDisplacementThreshold: 0.5, restSpeedThreshold: 0.5, overshootClamping: false }),
  gentle:  Object.freeze({ stiffness: 120, damping: 18, mass: 1.2, restDisplacementThreshold: 0.5, restSpeedThreshold: 0.5, overshootClamping: false }),
});

function clamp(v, lo, hi) {
  return v < lo ? lo : v > hi ? hi : v;
}

export function rubberBand(overscroll, dimension, factor = 0.55) {
  if (dimension <= 0 || factor <= 0) return 0;
  const sign = overscroll < 0 ? -1 : 1;
  const d = Math.abs(overscroll);
  return sign * (1 - 1 / ((d * factor) / dimension + 1)) * dimension;
}

export function projectDetent(pos, velocity, detents, decelSec = 0.16) {
  if (!detents || detents.length === 0) return -1;
  const projected = pos + velocity * decelSec;
  let best = 0;
  let bestDist = Math.abs(projected - detents[0]);
  for (let i = 1; i < detents.length; i++) {
    const d = Math.abs(projected - detents[i]);
    if (d < bestDist) {
      bestDist = d;
      best = i;
    }
  }
  return best;
}

function bezierSample(a1, a2, t) {
  const c = 3 * a1;
  const b = 3 * (a2 - a1) - c;
  const a = 1 - c - b;
  return ((a * t + b) * t + c) * t;
}

function bezierSlope(a1, a2, t) {
  const c = 3 * a1;
  const b = 3 * (a2 - a1) - c;
  const a = 1 - c - b;
  return (3 * a * t + 2 * b) * t + c;
}

export function solveCubicBezier(x1, y1, x2, y2, x) {
  const cx = clamp(x, 0, 1);
  if (cx <= 0) return 0;
  if (cx >= 1) return 1;
  let t = cx;
  for (let i = 0; i < 8; i++) {
    const err = bezierSample(x1, x2, t) - cx;
    if (Math.abs(err) < 1e-6) break;
    const d = bezierSlope(x1, x2, t);
    if (Math.abs(d) < 1e-6) break;
    t = clamp(t - err / d, 0, 1);
  }
  return bezierSample(y1, y2, t);
}

export function evalEasing(easing, t, bezier = [0.42, 0, 0.58, 1]) {
  const ct = clamp(t, 0, 1);
  switch (easing) {
    case 'linear': return ct;
    case 'easeIn': return solveCubicBezier(0.42, 0, 1, 1, ct);
    case 'easeOut': return solveCubicBezier(0, 0, 0.58, 1, ct);
    case 'easeInOut': return solveCubicBezier(0.42, 0, 0.58, 1, ct);
    case 'cubicBezier': return solveCubicBezier(bezier[0], bezier[1], bezier[2], bezier[3], ct);
    default: return ct;
  }
}

export function interpolate(value, inputRange, outputRange, opts = {}) {
  const n = Math.min(inputRange.length, outputRange.length);
  if (n < 2) return value;
  const leftMode = opts.extrapolateLeft ?? opts.extrapolate ?? 'clamp';
  const rightMode = opts.extrapolateRight ?? opts.extrapolate ?? 'clamp';

  if (value < inputRange[0]) {
    if (leftMode === 'clamp') return outputRange[0];
    if (leftMode === 'identity') return value;
    const dx = inputRange[1] - inputRange[0];
    if (Math.abs(dx) < EPS) return outputRange[0];
    return outputRange[0] + ((value - inputRange[0]) / dx) * (outputRange[1] - outputRange[0]);
  }
  if (value > inputRange[n - 1]) {
    if (rightMode === 'clamp') return outputRange[n - 1];
    if (rightMode === 'identity') return value;
    const dx = inputRange[n - 1] - inputRange[n - 2];
    if (Math.abs(dx) < EPS) return outputRange[n - 1];
    return outputRange[n - 2] + ((value - inputRange[n - 2]) / dx) * (outputRange[n - 1] - outputRange[n - 2]);
  }
  for (let i = 0; i + 1 < n; i++) {
    if (value >= inputRange[i] && value <= inputRange[i + 1]) {
      const dx = inputRange[i + 1] - inputRange[i];
      if (Math.abs(dx) < EPS) return outputRange[i];
      const t = (value - inputRange[i]) / dx;
      return outputRange[i] + t * (outputRange[i + 1] - outputRange[i]);
    }
  }
  return outputRange[n - 1];
}

function springRK4Step(state, target, cfg, h) {
  const k = cfg.stiffness;
  const d = cfg.damping;
  const invM = 1 / cfg.mass;

  const x1 = state.value - target;
  const v1 = state.velocity;
  const a1 = (-k * x1 - d * v1) * invM;

  const x2 = x1 + 0.5 * h * v1;
  const v2 = v1 + 0.5 * h * a1;
  const a2 = (-k * x2 - d * v2) * invM;

  const x3 = x1 + 0.5 * h * v2;
  const v3 = v1 + 0.5 * h * a2;
  const a3 = (-k * x3 - d * v3) * invM;

  const x4 = x1 + h * v3;
  const v4 = v1 + h * a3;
  const a4 = (-k * x4 - d * v4) * invM;

  state.value = target + x1 + (h / 6) * (v1 + 2 * v2 + 2 * v3 + v4);
  state.velocity = v1 + (h / 6) * (a1 + 2 * a2 + 2 * a3 + a4);
}

export class SharedValue {
  constructor(id, initialValue = 0) {
    this.id = id;
    this.value = initialValue;
    this.velocity = 0;
    this.target = initialValue;
    this.mode = 'idle'; // 'idle' | 'spring' | 'timing' | 'decay'
    this.spring = { ...SpringPresets.default };
    this.timing = { durationMs: 250, easing: 'easeInOut', bezier: [0.42, 0, 0.58, 1] };
    this.timingStart = initialValue;
    this.timingElapsedMs = 0;
    this.decay = { deceleration: 0.998, clampMin: null, clampMax: null };
    this.threshold = null;
    this.thresholdCrossed = false;
  }
}

export class MotionDriver {
  constructor({ onDiscreteEvent = null, reducedMotion = undefined } = {}) {
    this.values = new Map();
    this.surfaces = new Map();
    this.onDiscreteEvent = onDiscreteEvent;
    this._followSystemReducedMotion = reducedMotion === undefined;
    this.reducedMotion = reducedMotion === undefined
      ? readWebSystemChrome().reducedMotion
      : Boolean(reducedMotion);
    this.frameCount = 0;
    this.discreteEventCount = 0;
    this._rafId = null;
    this._lastTimeMs = 0;
  }

  _isReducedMotion() {
    if (this.reducedMotion) return true;
    if (this._followSystemReducedMotion) {
      return readWebSystemChrome().reducedMotion;
    }
    return false;
  }

  setReducedMotion(flag) {
    this._followSystemReducedMotion = false;
    this.reducedMotion = Boolean(flag);
    if (this.reducedMotion) {
      let snappedAny = false;
      for (const sv of this.values.values()) {
        if (sv.mode !== 'idle') {
          sv.value = sv.target;
          sv.velocity = 0;
          sv.mode = 'idle';
          this._checkThreshold(sv);
          this._emit({ type: 'springSettled', sourceId: sv.id, value: sv.value });
          snappedAny = true;
        }
      }
      if (snappedAny) {
        for (const surface of this.surfaces.values()) {
          surface.applyVisual();
        }
      }
    }
  }

  createValue(id, initialValue = 0) {
    let sv = this.values.get(id);
    if (!sv) {
      sv = new SharedValue(id, initialValue);
      this.values.set(id, sv);
    }
    return sv;
  }

  setValue(id, value) {
    const sv = this.values.get(id);
    if (!sv) return;
    sv.value = value;
    sv.target = value;
    sv.velocity = 0;
    sv.mode = 'idle';
    this._checkThreshold(sv);
  }

  withSpring(id, target, cfg = {}) {
    const sv = this.createValue(id, 0);
    const spring = {
      ...SpringPresets.default,
      ...cfg,
    };
    if (this._isReducedMotion()) {
      sv.value = target;
      sv.target = target;
      sv.velocity = 0;
      sv.mode = 'idle';
      this._checkThreshold(sv);
      for (const surface of this.surfaces.values()) {
        surface.applyVisual();
      }
      this._emit({ type: 'springSettled', sourceId: id, value: target });
      return;
    }
    sv.target = target;
    sv.spring = spring;
    if (typeof cfg.initialVelocity === 'number' && Math.abs(cfg.initialVelocity) > EPS) {
      sv.velocity = cfg.initialVelocity;
    }
    sv.mode = 'spring';
    this._ensureRaf();
  }

  withTiming(id, target, cfg = {}) {
    const sv = this.createValue(id, 0);
    const durationMs = cfg.durationMs ?? 250;
    if (this._isReducedMotion() || durationMs <= 0) {
      sv.value = target;
      sv.target = target;
      sv.velocity = 0;
      sv.mode = 'idle';
      this._checkThreshold(sv);
      for (const surface of this.surfaces.values()) {
        surface.applyVisual();
      }
      this._emit({ type: 'springSettled', sourceId: id, value: target });
      return;
    }
    sv.timing = { durationMs, easing: cfg.easing ?? 'easeInOut', bezier: cfg.bezier ?? [0.42, 0, 0.58, 1] };
    sv.timingStart = sv.value;
    sv.timingElapsedMs = 0;
    sv.target = target;
    sv.velocity = 0;
    sv.mode = 'timing';
    this._ensureRaf();
  }

  _checkThreshold(sv) {
    if (sv.threshold === null) return;
    const crossed = sv.value >= sv.threshold;
    if (crossed !== sv.thresholdCrossed) {
      sv.thresholdCrossed = crossed;
      this._emit({ type: 'snapThresholdCrossed', sourceId: sv.id, crossed, value: sv.value });
    }
  }

  _emit(ev) {
    this.discreteEventCount++;
    if (typeof this.onDiscreteEvent === 'function') {
      this.onDiscreteEvent({ ...ev, frames: this.frameCount, discreteEvents: this.discreteEventCount });
    }
  }

  tick(dtSec) {
    const dt = clamp(Number.isFinite(dtSec) ? dtSec : 0, 0, MAX_DT_SEC);
    this.frameCount++;
    const reduced = this._isReducedMotion();
    let anyActive = false;

    for (const sv of this.values.values()) {
      if (sv.mode === 'idle') continue;
      if (reduced) {
        sv.value = sv.target;
        sv.velocity = 0;
        sv.mode = 'idle';
        this._checkThreshold(sv);
        this._emit({ type: 'springSettled', sourceId: sv.id, value: sv.value });
        continue;
      }
      if (sv.mode === 'spring') {
        const before = sv.value - sv.target;
        let rem = dt;
        while (rem > EPS) {
          const h = rem > SPRING_SUBSTEP ? SPRING_SUBSTEP : rem;
          springRK4Step(sv, sv.target, sv.spring, h);
          rem -= h;
        }
        const after = sv.value - sv.target;
        const overshot = sv.spring.overshootClamping && ((before < 0 && after > 0) || (before > 0 && after < 0));
        if (overshot || (Math.abs(sv.target - sv.value) <= sv.spring.restDisplacementThreshold &&
            Math.abs(sv.velocity) <= sv.spring.restSpeedThreshold)) {
          sv.value = sv.target;
          sv.velocity = 0;
          sv.mode = 'idle';
          this._checkThreshold(sv);
          this._emit({ type: 'springSettled', sourceId: sv.id, value: sv.value });
        } else {
          this._checkThreshold(sv);
          anyActive = true;
        }
      } else if (sv.mode === 'timing') {
        sv.timingElapsedMs += dt * 1000;
        const p = sv.timing.durationMs > 0 ? sv.timingElapsedMs / sv.timing.durationMs : 1;
        if (p >= 1) {
          sv.value = sv.target;
          sv.velocity = 0;
          sv.mode = 'idle';
          this._checkThreshold(sv);
          this._emit({ type: 'springSettled', sourceId: sv.id, value: sv.value });
        } else {
          const e = evalEasing(sv.timing.easing, p, sv.timing.bezier);
          sv.value = sv.timingStart + e * (sv.target - sv.timingStart);
          this._checkThreshold(sv);
          anyActive = true;
        }
      }
    }

    for (const surface of this.surfaces.values()) {
      surface.applyVisual();
    }
    return anyActive;
  }

  _ensureRaf() {
    if (this._rafId !== null || typeof globalThis.requestAnimationFrame !== 'function') return;
    this._lastTimeMs = globalThis.performance?.now?.() ?? Date.now();
    const step = (now) => {
      this._rafId = null;
      const dtSec = (now - this._lastTimeMs) / 1000;
      this._lastTimeMs = now;
      if (this.tick(dtSec)) {
        this._rafId = globalThis.requestAnimationFrame(step);
      }
    };
    this._rafId = globalThis.requestAnimationFrame(step);
  }

  /**
   * Bind an interactive draggable/spring DOM surface directly to the UI-thread driver.
   * Updates GPU transform/opacity inside pointer & rAF callbacks (0 Lean round-trips/frame!).
   */
  attachSurface(el, cfg = {}) {
    const driver = this;
    const surfaceId = cfg.surfaceId ?? 1;
    const svX = driver.createValue(`s${surfaceId}:x`, 0);
    const svY = driver.createValue(`s${surfaceId}:y`, 0);
    const svScale = driver.createValue(`s${surfaceId}:scale`, 1);
    const svRot = driver.createValue(`s${surfaceId}:rot`, 0);

    const record = {
      el,
      cfg: { ...cfg },
      springCfg: {
        stiffness: (cfg.stiffnessMilli ?? 260000) / 1000,
        damping: (cfg.dampingMilli ?? 14000) / 1000,
        mass: Math.max(0.1, (cfg.massMilli ?? 1000) / 1000),
      },
      gestureKind: cfg.gestureKind ?? 'pan',
      maxDrag: cfg.maxDragPx ?? 220,
      snapThreshold: cfg.snapThresholdPx ?? 110,
      detents: Array.isArray(cfg.detentsPx) ? [...cfg.detentsPx] : [],
      dismissible: cfg.dismissible !== false,
      applyVisual: null,
    };

    if (typeof cfg.reducedMotion === 'boolean') {
      driver.setReducedMotion(cfg.reducedMotion);
    }

    const applyVisual = () => {
      const tx = svX.value;
      const ty = svY.value;
      const rot = record.gestureKind === 'pan' || record.gestureKind === 'swipe'
        ? interpolate(tx, [-record.maxDrag, 0, record.maxDrag], [-14, 0, 14])
        : svRot.value;
      const opacity = record.gestureKind === 'swipe'
        ? interpolate(Math.abs(tx), [0, record.maxDrag], [1, 0.35])
        : 1;
      el.style.transform = `translate3d(${tx.toFixed(2)}px, ${ty.toFixed(2)}px, 0) scale(${svScale.value.toFixed(3)}) rotate(${rot.toFixed(2)}deg)`;
      el.style.opacity = opacity.toFixed(3);
      if (el.dataset) {
        el.dataset.lpFrames = String(driver.frameCount);
      }
    };

    record.applyVisual = applyVisual;
    driver.surfaces.set(surfaceId, record);

    let tracking = false;
    let pointerId = null;
    let startX = 0, startY = 0, baseX = 0, baseY = 0;
    const history = [];

    const onDown = (e) => {
      if (e.button !== undefined && e.button !== 0) return;
      tracking = true;
      pointerId = e.pointerId ?? 0;
      startX = e.clientX;
      startY = e.clientY;
      baseX = svX.value;
      baseY = svY.value;
      history.length = 0;
      history.push({ x: startX, y: startY, t: globalThis.performance?.now?.() ?? Date.now() });
      svX.mode = 'idle';
      svY.mode = 'idle';
      el.setPointerCapture?.(pointerId);
      el.style.willChange = 'transform, opacity';
      driver._emit({ type: 'gestureStart', surfaceId, gestureKind: record.gestureKind });
    };

    const onMove = (e) => {
      if (!tracking) return;
      const dx = e.clientX - startX;
      const dy = e.clientY - startY;
      const now = globalThis.performance?.now?.() ?? Date.now();
      history.push({ x: e.clientX, y: e.clientY, t: now });
      if (history.length > 8) history.shift();

      if (record.gestureKind === 'dragToDismiss') {
        const nextY = baseY + dy;
        svY.value = nextY < 0 ? rubberBand(nextY, record.maxDrag, 0.55) : nextY;
      } else if (record.gestureKind === 'edgeSwipeBack') {
        svX.value = clamp(dx, 0, record.maxDrag);
      } else {
        svX.value = clamp(baseX + dx, -record.maxDrag, record.maxDrag);
        svY.value = clamp(baseY + dy, -record.maxDrag, record.maxDrag);
      }
      driver.frameCount++;
      applyVisual();
    };

    const finish = (cancelled) => {
      if (!tracking) return;
      tracking = false;
      el.releasePointerCapture?.(pointerId);
      let vx = 0, vy = 0;
      if (history.length >= 2) {
        const a = history[0];
        const b = history[history.length - 1];
        const dt = (b.t - a.t) / 1000;
        if (dt > 1e-4) {
          vx = (b.x - a.x) / dt;
          vy = (b.y - a.y) / dt;
        }
      }
      if (record.gestureKind === 'dragToDismiss') {
        if (!cancelled && record.dismissible && (svY.value >= record.snapThreshold || vy >= 800)) {
          driver.withSpring(svY.id, record.maxDrag, { ...record.springCfg, initialVelocity: vy });
          driver._emit({ type: 'sheetDismissed', surfaceId, value: svY.value, velocity: vy });
        } else if (record.detents.length > 0) {
          const idx = projectDetent(svY.value, vy, record.detents, 0.16);
          driver.withSpring(svY.id, record.detents[idx], { ...record.springCfg, initialVelocity: vy });
          driver._emit({ type: 'detentChanged', surfaceId, detentIdx: idx, value: record.detents[idx] });
        } else {
          driver.withSpring(svY.id, 0, { ...record.springCfg, initialVelocity: vy });
        }
      } else if (record.gestureKind === 'edgeSwipeBack') {
        const commit = !cancelled && (svX.value >= record.snapThreshold || vx >= 650);
        driver.withSpring(svX.id, commit ? record.maxDrag : 0, { ...record.springCfg, initialVelocity: vx });
        driver._emit({ type: commit ? 'swipeBackCommitted' : 'swipeBackCancelled', surfaceId, value: svX.value, velocity: vx });
      } else {
        if (!cancelled && Math.abs(svX.value) >= record.snapThreshold) {
          driver._emit({ type: 'swipeDetected', surfaceId, direction: svX.value > 0 ? 1 : -1, value: svX.value, velocity: vx });
        }
        driver.withSpring(svX.id, 0, { ...record.springCfg, initialVelocity: vx });
        driver.withSpring(svY.id, 0, { ...record.springCfg, initialVelocity: vy });
      }
      driver._emit({ type: 'gestureEnd', surfaceId, value: Math.hypot(svX.value, svY.value), velocity: Math.hypot(vx, vy) });
    };

    const onUp = () => finish(false);
    const onCancel = () => finish(true);

    el.style.touchAction = 'none';
    el.addEventListener('pointerdown', onDown);
    el.addEventListener('pointermove', onMove);
    el.addEventListener('pointerup', onUp);
    el.addEventListener('pointercancel', onCancel);
    applyVisual();

    return {
      update(nextCfg = {}) {
        record.cfg = { ...record.cfg, ...nextCfg };
        record.springCfg = {
          stiffness: (nextCfg.stiffnessMilli ?? record.cfg.stiffnessMilli ?? 260000) / 1000,
          damping: (nextCfg.dampingMilli ?? record.cfg.dampingMilli ?? 14000) / 1000,
          mass: Math.max(0.1, (nextCfg.massMilli ?? record.cfg.massMilli ?? 1000) / 1000),
        };
        if (typeof nextCfg.gestureKind === 'string') record.gestureKind = nextCfg.gestureKind;
        if (typeof nextCfg.maxDragPx === 'number') record.maxDrag = nextCfg.maxDragPx;
        if (typeof nextCfg.snapThresholdPx === 'number') record.snapThreshold = nextCfg.snapThresholdPx;
        if (Array.isArray(nextCfg.detentsPx)) record.detents = [...nextCfg.detentsPx];
        if (typeof nextCfg.dismissible === 'boolean') record.dismissible = nextCfg.dismissible;
        if (typeof nextCfg.reducedMotion === 'boolean') {
          driver.setReducedMotion(nextCfg.reducedMotion);
        }
        applyVisual();
      },
      dispose() {
        el.removeEventListener('pointerdown', onDown);
        el.removeEventListener('pointermove', onMove);
        el.removeEventListener('pointerup', onUp);
        el.removeEventListener('pointercancel', onCancel);
        if (driver.surfaces.get(surfaceId) === record) {
          driver.surfaces.delete(surfaceId);
        }
      },
    };
  }

  dispose() {
    if (this._rafId !== null && typeof globalThis.cancelAnimationFrame === 'function') {
      globalThis.cancelAnimationFrame(this._rafId);
      this._rafId = null;
    }
    this.surfaces.clear();
  }
}

/** Query live browser system chrome preferences (color scheme, reduced motion, high contrast, safe-area insets). */
export function readWebSystemChrome() {
  const mq = typeof globalThis.matchMedia === 'function' ? globalThis.matchMedia.bind(globalThis) : null;
  const dark = mq ? Boolean(mq('(prefers-color-scheme: dark)')?.matches) : true;
  const reducedMotion = mq ? Boolean(mq('(prefers-reduced-motion: reduce)')?.matches) : false;
  const highContrast = mq ? Boolean(mq('(prefers-contrast: more)')?.matches) : false;
  return {
    colorScheme: dark ? 'dark' : 'light',
    reducedMotion,
    highContrast,
    safeArea: { top: 0, right: 0, bottom: 0, left: 0 },
    displayRefreshHz: 120,
    refreshHz: 120,
  };
}
