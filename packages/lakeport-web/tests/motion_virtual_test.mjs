import assert from 'node:assert/strict';
import {
  MotionDriver,
  SpringPresets,
  interpolate,
  evalEasing,
  rubberBand,
  projectDetent,
  readWebSystemChrome,
} from '../src/motion.js';
import { VirtualViewportController } from '../src/virtual.js';

let passed = 0;

// 1. RK4 Spring convergence at 120Hz (bouncy overshoot + discrete settle event)
{
  const events = [];
  const driver = new MotionDriver({ onDiscreteEvent: (ev) => events.push(ev) });
  driver.createValue('x', 0);
  driver.withSpring('x', 300, SpringPresets.bouncy);

  let maxVal = 0;
  let frames = 0;
  while (driver.tick(1 / 120) && frames < 1200) {
    const v = driver.values.get('x').value;
    if (v > maxVal) maxVal = v;
    frames++;
  }
  assert.ok(Math.abs(driver.values.get('x').value - 300) < 1e-6, 'bouncy spring settles at 300');
  assert.ok(maxVal > 300, 'underdamped spring overshoots');
  assert.equal(events.length, 1, 'ONLY 1 discrete settle event across all 120Hz frames');
  assert.equal(events[0].type, 'springSettled');
  passed++;
}

// 2. Reduced motion snaps immediately with 0 animation frames
{
  const events = [];
  const driver = new MotionDriver({ reducedMotion: true, onDiscreteEvent: (ev) => events.push(ev) });
  driver.createValue('y', 0);
  driver.withSpring('y', 240, SpringPresets.bouncy);
  assert.equal(driver.values.get('y').value, 240);
  assert.equal(events.length, 1);
  assert.equal(events[0].type, 'springSettled');
  passed++;
}

// 3. Timing curve & piecewise-linear interpolation / extrapolation
{
  assert.ok(Math.abs(evalEasing('easeInOut', 0.5) - 0.5) < 0.01);
  assert.equal(evalEasing('linear', 0.25), 0.25);
  assert.equal(interpolate(-50, [0, 100, 200], [1, 0.5, 0], { extrapolateLeft: 'clamp', extrapolateRight: 'extend' }), 1);
  assert.equal(interpolate(50, [0, 100, 200], [1, 0.5, 0]), 0.75);
  assert.equal(interpolate(300, [0, 100, 200], [1, 0.5, 0], { extrapolateRight: 'extend' }), -0.5);
  assert.equal(interpolate(-25, [0, 100], [10, 20], { extrapolateLeft: 'identity' }), -25);
  passed++;
}

// 4. Rubber-band overdrag & velocity-aware detent projection
{
  const rb = rubberBand(-100, 400, 0.55);
  assert.ok(rb < 0 && rb > -100, 'rubber-band resists overscroll');
  assert.equal(projectDetent(200, -1000, [48, 240, 380], 0.16), 0, 'upward fling snaps to top detent');
  assert.equal(projectDetent(200, 1000, [48, 240, 380], 0.16), 2, 'downward fling snaps to bottom detent');
  passed++;
}

// 5. Attached DOM surface updates transform directly without emitting per-frame events
{
  const listeners = new Map();
  const fakeEl = {
    style: {},
    dataset: {},
    addEventListener(name, fn) { listeners.set(name, fn); },
    removeEventListener(name) { listeners.delete(name); },
  };
  const events = [];
  const driver = new MotionDriver({ onDiscreteEvent: (ev) => events.push(ev) });
  const handle = driver.attachSurface(fakeEl, { surfaceId: 7, gestureKind: 'pan', maxDragPx: 200, snapThresholdPx: 100 });

  listeners.get('pointerdown')({ button: 0, pointerId: 1, clientX: 100, clientY: 100 });
  assert.equal(events.length, 1);
  assert.equal(events[0].type, 'gestureStart');

  // 20 drag frames on UI thread => ZERO extra discrete events to Lean!
  for (let i = 1; i <= 20; i++) {
    listeners.get('pointermove')({ clientX: 100 + i * 6, clientY: 100 + i * 2 });
  }
  assert.equal(events.length, 1, '0 discrete events during 20 drag frames');
  assert.ok(fakeEl.style.transform.includes('translate3d(120.00px, 40.00px, 0)'));

  listeners.get('pointerup')({});
  assert.ok(events.some(e => e.type === 'swipeDetected' && e.direction === 1));
  assert.ok(events.some(e => e.type === 'gestureEnd'));
  handle.dispose();
  passed++;
}

// 6. VirtualViewportController prepend scroll-anchoring
{
  const fakeViewport = {
    scrollTop: 1200,
    scrollLeft: 0,
    dataset: { lpAnchorEpoch: '0', lpAnchorDelta: '0' },
  };
  const ctrl = new VirtualViewportController(fakeViewport, { orientation: 'vertical' });
  assert.equal(ctrl.syncAnchor(), false);
  fakeViewport.dataset.lpAnchorEpoch = '1';
  fakeViewport.dataset.lpAnchorDelta = '2800';
  assert.equal(ctrl.syncAnchor(), true);
  assert.equal(fakeViewport.scrollTop, 4000, 'scrollTop anchored by +2800px on prepend');
  assert.equal(ctrl.syncAnchor(), false, 'same epoch does not double-apply');
  ctrl.dispose();
  passed++;
}

// 7. System chrome reader works headlessly
{
  const chrome = readWebSystemChrome();
  assert.ok(chrome.colorScheme === 'dark' || chrome.colorScheme === 'light');
  assert.equal(typeof chrome.reducedMotion, 'boolean');
  passed++;
}

console.log(`[PASS] motion_virtual_test.mjs: ${passed}/7 web runtime suites passed`);
