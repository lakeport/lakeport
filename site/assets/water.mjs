// Trusted presentation glue: the lakeport.dev hero water surface.
//
// Mounted by the Lakeport DOM renderer as native view `dev.lakeport.www.water`
// (see `assets/entry.mjs`). It is decorative only: it reads no app state, emits no
// events into the Lean session, and the page is complete without it. If WebGL2 or
// float render targets are unavailable it leaves the host's CSS background showing.
//
// Model: a 2D wave-equation height field (ping-pong RGBA16F textures) driven by
// pointer wakes and light rain, rendered top-down over a deep lake and harbor
// bathymetry floor with organic sediment ripples, refraction, caustics, and glints.

const MAX_DROPS = 16;
const DPR_CAP = 1.5;

const VS = `#version 300 es
in vec2 a_pos;
out vec2 v_uv;
void main() { v_uv = a_pos * 0.5 + 0.5; gl_Position = vec4(a_pos, 0.0, 1.0); }`;

const STEP_FS = `#version 300 es
precision highp float;
uniform sampler2D u_state;
uniform vec2 u_texel;
in vec2 v_uv;
out vec4 o;
void main() {
  vec4 s = texture(u_state, v_uv);
  float avg = 0.25 * (
    texture(u_state, v_uv + vec2(u_texel.x, 0.0)).r +
    texture(u_state, v_uv - vec2(u_texel.x, 0.0)).r +
    texture(u_state, v_uv + vec2(0.0, u_texel.y)).r +
    texture(u_state, v_uv - vec2(0.0, u_texel.y)).r);
  s.g += (avg - s.r) * 2.0;
  s.g *= 0.994;
  s.r += s.g;
  // Viscosity: a little diffusion toward the neighbour average. It barely touches
  // real waves but kills grid-scale (checkerboard) ripples within a few steps.
  s.r += (avg - s.r) * 0.06;
  s.r *= 0.9985;
  o = s;
}`;

// Each disturbance is a segment (a drop is a segment of zero length): a smooth
// bump of radius r around the segment. Applied along the pointer's path every
// frame, it moves through the water like a hull and sheds a wake.
const DROP_FS = `#version 300 es
precision highp float;
uniform sampler2D u_state;
uniform vec4 u_seg[${MAX_DROPS}];   // a.xy, b.xy in CSS px (y down)
uniform vec2 u_par[${MAX_DROPS}];   // radius px, strength
uniform int u_count;
uniform vec2 u_css;
in vec2 v_uv;
out vec4 o;
void main() {
  vec4 s = texture(u_state, v_uv);
  vec2 p = vec2(v_uv.x, 1.0 - v_uv.y) * u_css;
  for (int i = 0; i < ${MAX_DROPS}; i++) {
    if (i >= u_count) break;
    vec2 a = u_seg[i].xy, b = u_seg[i].zw;
    float r = u_par[i].x;
    vec2 ab = b - a;
    float len = length(ab);
    float x, w = 1.0;
    if (len < 1.0) {
      x = max(0.0, 1.0 - length(p - a) / r);          // a drop: round bump
    } else {
      // A path segment: across the path, the same round profile; along it, a
      // smooth ramp over one radius at each end. Ramps of consecutive segments
      // sum to exactly 1 (smoothstep(t) + smoothstep(1 - t) = 1), so the path is
      // pushed evenly with no hard edges and no double-pushed joints.
      vec2 dir = ab / len;
      float along = dot(p - a, dir);
      float across = abs(dot(p - a, vec2(-dir.y, dir.x)));
      x = max(0.0, 1.0 - across / r);
      w = smoothstep(-r, r, along) - smoothstep(len - r, len + r, along);
    }
    x = 0.5 - 0.5 * cos(x * 3.14159265);
    s.r += x * w * u_par[i].y;
  }
  o = s;
}`;

const RENDER_FS = `#version 300 es
precision highp float;
uniform sampler2D u_state;
uniform vec2 u_texel;
uniform vec2 u_css;      // canvas size in CSS px
uniform float u_time;
in vec2 v_uv;
out vec4 o;

const vec3 ABYSS = vec3(0.0, 0.094, 0.106);
const vec3 DEEP = vec3(0.067, 0.141, 0.141);
const vec3 LAKE = vec3(0.024, 0.451, 0.416);
const vec3 SHALLOWS = vec3(0.329, 0.835, 0.792);
const vec3 FOAM = vec3(0.882, 0.961, 0.949);

float h(vec2 uv) { return texture(u_state, uv).r; }

vec2 hash2(vec2 p) {
  p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
  return fract(sin(p) * 43758.5453);
}

float hash1(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash1(i);
  float b = hash1(i + vec2(1.0, 0.0));
  float c = hash1(i + vec2(0.0, 1.0));
  float d = hash1(i + vec2(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
  float v = 0.0;
  float amp = 0.5;
  mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
  for (int i = 0; i < 4; i++) {
    v += amp * vnoise(p);
    p = rot * p * 2.04 + vec2(17.1, 9.3);
    amp *= 0.5;
  }
  return v;
}

// Distance between the nearest and second-nearest animated cell points:
// zero along cell borders, which is where refracted light bunches up.
float cellEdge(vec2 x, float t) {
  vec2 n = floor(x), f = fract(x);
  float d1 = 9.0, d2 = 9.0;
  for (int j = -1; j <= 1; j++)
  for (int i = -1; i <= 1; i++) {
    vec2 g = vec2(float(i), float(j));
    vec2 p = 0.5 + 0.42 * sin(t + 6.2831853 * hash2(n + g));
    vec2 r = g + p - f;
    float d = dot(r, r);
    if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
  }
  return sqrt(d2) - sqrt(d1);
}

float caustics(vec2 p, float t) {
  vec2 w = vec2(
    fbm(p / 140.0 + vec2(t * 0.08, -t * 0.05)),
    fbm(p / 140.0 + vec2(-t * 0.06 + 5.2, t * 0.07 + 1.8))
  ) - 0.5;
  vec2 wp = p + w * 58.0;
  float a = cellEdge(wp / 195.0, t * 0.36);
  float b = cellEdge(wp / 128.0 + vec2(3.7, 1.3), t * 0.52 + 1.7);
  float ca = pow(1.0 - smoothstep(0.0, 0.30, a), 2.5);
  float cb = pow(1.0 - smoothstep(0.0, 0.26, b), 2.5);
  return ca * 0.65 + cb * 0.42 + ca * cb * 0.85;
}

// Ambient harbor swell so the surface breathes calmly: slope (xy) and curvature (z).
vec3 swell(vec2 p, float t) {
  vec3 acc = vec3(0.0);
  vec2 dirs[4] = vec2[](vec2(0.94, 0.33), vec2(-0.51, 0.86), vec2(0.24, -0.97), vec2(-0.98, -0.2));
  float fr[4] = float[](0.015, 0.025, 0.039, 0.061);
  float am[4] = float[](1.0, 0.60, 0.36, 0.18);
  float sp[4] = float[](0.42, 0.64, 0.88, 1.18);
  for (int i = 0; i < 4; i++) {
    float ph = dot(dirs[i], p) * fr[i] + t * sp[i];
    acc.xy += am[i] * fr[i] * dirs[i] * cos(ph);
    acc.z -= am[i] * fr[i] * fr[i] * sin(ph);
  }
  return acc;
}

void main() {
  vec2 uv = v_uv;
  vec2 px = vec2(uv.x, 1.0 - uv.y) * u_css;  // CSS px, y down
  vec2 c = px / u_css;

  float hc = h(uv);
  float hl = h(uv - vec2(u_texel.x, 0.0));
  float hr = h(uv + vec2(u_texel.x, 0.0));
  float hd = h(uv - vec2(0.0, u_texel.y));
  float hu = h(uv + vec2(0.0, u_texel.y));

  // Slope in screen space (y down) and curvature of the simulated surface.
  vec2 slope = vec2(hr - hl, hd - hu) * 4.0;
  float curv = (hl + hr + hd + hu - 4.0 * hc);
  vec3 sw = swell(px, u_time);
  slope += sw.xy * 0.58;
  vec3 n = normalize(vec3(-slope, 1.0));

  // Natural harbor bathymetry: shallower rocky/sandy shelf toward upper-right,
  // shelving smoothly into deep dark lake water toward lower-left.
  float basinSlope = clamp(0.18 + 0.56 * c.x + 0.34 * (1.0 - c.y), 0.0, 1.0);
  float roughDepth = mix(115.0, 52.0, basinSlope);
  vec2 fp = px + n.xy * roughDepth;

  // Organic lakebed terrain: broad silt/stone banks + soft submerged sand ripples.
  float terrain = fbm(fp / 240.0 + vec2(2.3, 1.1));
  float grain = fbm(fp / 68.0 - vec2(4.1, 6.7));
  float warp = fbm(fp / 150.0 + vec2(8.4, 3.2));
  float sandRipples = 0.5 + 0.5 * sin(dot(fp, vec2(0.028, 0.046)) + warp * 5.2);
  float elev = clamp(basinSlope * 0.62 + terrain * 0.44 + (grain - 0.5) * 0.14, 0.0, 1.0);

  // Subtle submerged bathymetric depth shading (no geometric tiles or grid).
  vec3 deepSilt = vec3(0.004, 0.068, 0.078);
  vec3 lakeBed = vec3(0.016, 0.132, 0.138);
  vec3 shoalStone = vec3(0.030, 0.215, 0.208);
  vec3 floorCol = mix(deepSilt, lakeBed, smoothstep(0.18, 0.62, elev));
  floorCol = mix(floorCol, shoalStone, smoothstep(0.58, 0.94, elev) * 0.72);
  floorCol += vec3(0.008, 0.036, 0.035) * sandRipples * smoothstep(0.32, 0.85, elev);
  // Very faint natural depth contours (organic harbor chart feel, softly submerged).
  float contourPhase = fract(elev * 6.5);
  float contourLine = (1.0 - smoothstep(0.0, 0.045, contourPhase)) * smoothstep(0.25, 0.85, elev);
  floorCol += LAKE * contourLine * 0.055;

  // Sunlit open-water sheen drifting slowly over the upper-right harbor shelf.
  vec2 sun = vec2(0.72, 0.28) + 0.04 * vec2(sin(u_time * 0.06), cos(u_time * 0.045));
  vec2 dc = (c - sun) * vec2(1.2, 1.0);
  float pool = exp(-2.7 * dot(dc, dc));
  float shallowFactor = smoothstep(0.15, 0.88, elev);
  float light = 0.44 + 0.78 * pool * (0.55 + 0.45 * shallowFactor);

  // Refracted lake caustics: strongest over the shallower shoal, attenuating cleanly into deep water.
  float cr = caustics(px + n.xy * (roughDepth - 5.0), u_time);
  float cb = caustics(px + n.xy * (roughDepth + 5.0), u_time);
  vec3 caus = vec3(cr, 0.5 * (cr + cb), cb);
  float ring = clamp(-curv * 155.0 - sw.z * 13.0, -0.6, 2.8);
  vec3 col = floorCol * light;
  col += SHALLOWS * caus * 0.08 * (0.20 + pool) * (0.35 + 0.65 * shallowFactor);
  col += SHALLOWS * max(ring, 0.0) * 0.19 * (0.32 + pool);
  col *= 1.0 - 0.22 * clamp(-ring, 0.0, 1.0);

  // Water surface reflection: directional slopes, deep teal Fresnel sheen, and crisp glints.
  vec3 L = normalize(vec3(0.45, -0.55, 1.0));
  float facing = dot(n, L) - L.z;
  col += mix(LAKE, SHALLOWS, 0.42) * clamp(facing, 0.0, 0.25) * 1.45 * (0.48 + pool);
  col *= 1.0 - clamp(-facing, 0.0, 0.25) * 1.3;
  float fres = pow(1.0 - n.z, 2.0) * 8.5;
  col = mix(col, mix(DEEP, LAKE, 0.30), clamp(fres, 0.0, 0.42));
  vec3 H = normalize(L + vec3(0.0, 0.0, 1.0));
  float spec = pow(max(dot(n, H), 0.0), 340.0);
  col += FOAM * spec * (0.65 + 1.15 * pool);

  // Water-column depth absorption into Abyss at the edges and bottom margin.
  float vy = smoothstep(1.0, 0.70, c.y);
  float vx = smoothstep(0.0, 0.16, c.x) * smoothstep(1.0, 0.86, c.x);
  col = mix(ABYSS, col, vy * mix(0.72, 1.0, vx));

  o = vec4(col, 1.0);
}`;

const states = new WeakMap();

// Shaders are compiled and linked without asking for the result straight away, so a
// browser with KHR_parallel_shader_compile can do it off the main thread while the
// app hydrates. Status is only read once the driver reports completion.
function startProgram(gl, vs, fsSrc) {
  const p = gl.createProgram();
  const fs = gl.createShader(gl.FRAGMENT_SHADER);
  gl.shaderSource(fs, fsSrc);
  gl.compileShader(fs);
  gl.attachShader(p, vs);
  gl.attachShader(p, fs);
  gl.bindAttribLocation(p, 0, 'a_pos');
  gl.linkProgram(p);
  return { p, fs };
}

function finishProgram(gl, { p, fs }) {
  if (!gl.getProgramParameter(p, gl.LINK_STATUS)) {
    throw new Error(`water shader: ${gl.getShaderInfoLog(fs) || gl.getProgramInfoLog(p)}`);
  }
  gl.deleteShader(fs);
  const uniforms = {};
  const n = gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS);
  for (let i = 0; i < n; i++) {
    const name = gl.getActiveUniform(p, i).name.replace(/\[0\]$/, '');
    uniforms[name] = gl.getUniformLocation(p, name);
  }
  return { p, u: uniforms };
}

async function whenLinked(gl, ext, progs) {
  if (!ext) return;
  while (!progs.every(x => gl.getProgramParameter(x.p, ext.COMPLETION_STATUS_KHR))) {
    await new Promise(r => setTimeout(r, 32));
  }
}

async function createWater(host) {
  const canvas = document.createElement('canvas');
  canvas.className = 'water-canvas';
  canvas.setAttribute('aria-hidden', 'true');
  const gl = canvas.getContext('webgl2', { alpha: false, antialias: false, depth: false, stencil: false, premultipliedAlpha: false, powerPreference: 'low-power' });
  if (!gl || !gl.getExtension('EXT_color_buffer_float')) return null;
  // On a software renderer every full-screen frame costs the main thread far more than
  // the app's own work, so keep the static gradient instead.
  const dbg = gl.getExtension('WEBGL_debug_renderer_info');
  const renderer = String(dbg ? gl.getParameter(dbg.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER));
  if (/swiftshader|llvmpipe|softpipe|software|basic render/i.test(renderer)) {
    gl.getExtension('WEBGL_lose_context')?.loseContext();
    return null;
  }

  const parallel = gl.getExtension('KHR_parallel_shader_compile');
  const vs = gl.createShader(gl.VERTEX_SHADER);
  gl.shaderSource(vs, VS);
  gl.compileShader(vs);
  const pending = [STEP_FS, DROP_FS, RENDER_FS].map(src => startProgram(gl, vs, src));
  await whenLinked(gl, parallel, pending);
  if (!host.isConnected) { gl.getExtension('WEBGL_lose_context')?.loseContext(); return null; }
  const [step, drop, render] = pending.map(x => finishProgram(gl, x));
  gl.deleteShader(vs);

  const quad = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, quad);
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
  gl.enableVertexAttribArray(0);
  gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);

  const reduceMotion = globalThis.matchMedia?.('(prefers-reduced-motion: reduce)');
  let sim = null;            // { tex: [a, b], fbo: [a, b], w, h, cur }
  let cssW = 0, cssH = 0;
  let raf = 0, running = false, visible = true, destroyed = false, shown = false;
  let drops = [];
  let last = 0, clock = 0, nextRain = 0, detachedFrames = 0;
  let scale = 1, slowFrames = 0, sampled = 0;  // drops render resolution on slow GPUs

  function makeSim(w, h) {
    if (sim) for (let i = 0; i < 2; i++) { gl.deleteTexture(sim.tex[i]); gl.deleteFramebuffer(sim.fbo[i]); }
    const tex = [], fbo = [];
    for (let i = 0; i < 2; i++) {
      const t = gl.createTexture();
      gl.bindTexture(gl.TEXTURE_2D, t);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA16F, w, h, 0, gl.RGBA, gl.HALF_FLOAT, null);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
      const f = gl.createFramebuffer();
      gl.bindFramebuffer(gl.FRAMEBUFFER, f);
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0);
      gl.clearColor(0, 0, 0, 0);
      gl.clear(gl.COLOR_BUFFER_BIT);
      tex.push(t); fbo.push(f);
    }
    if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) throw new Error('water: framebuffer incomplete');
    sim = { tex, fbo, w, h, cur: 0 };
  }

  function resize() {
    const r = host.getBoundingClientRect();
    const w = Math.max(1, Math.round(r.width)), hgt = Math.max(1, Math.round(r.height));
    const dpr = Math.min(globalThis.devicePixelRatio || 1, DPR_CAP) * scale;
    const pw = Math.round(w * dpr), ph = Math.round(hgt * dpr);
    if (canvas.width !== pw || canvas.height !== ph) { canvas.width = pw; canvas.height = ph; }
    if (w === cssW && hgt === cssH) return;
    cssW = w; cssH = hgt;
    const sw = Math.max(96, Math.min(560, Math.round(w / 2.4)));
    makeSim(sw, Math.max(48, Math.round(sw * hgt / w)));
  }

  function pass(prog, setup) {
    const src = sim.cur, dst = 1 - sim.cur;
    gl.bindFramebuffer(gl.FRAMEBUFFER, sim.fbo[dst]);
    gl.viewport(0, 0, sim.w, sim.h);
    gl.useProgram(prog.p);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, sim.tex[src]);
    gl.uniform1i(prog.u.u_state, 0);
    setup(prog.u);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    sim.cur = dst;
  }

  // Disturbances are queued in CSS px and flushed once per frame.
  function addSegment(ax, ay, bx, by, radiusPx, strength) {
    if (drops.length >= MAX_DROPS) drops.shift();
    drops.push([ax, ay, bx, by, radiusPx, strength]);
  }
  function addDrop(x, y, radiusPx, strength) { addSegment(x, y, x, y, radiusPx, strength); }

  function flushDrops() {
    if (!drops.length) return;
    const seg = new Float32Array(MAX_DROPS * 4), par = new Float32Array(MAX_DROPS * 2);
    drops.forEach((d, i) => { seg.set(d.slice(0, 4), i * 4); par.set(d.slice(4), i * 2); });
    const count = drops.length;
    drops = [];
    pass(drop, u => {
      gl.uniform4fv(u.u_seg, seg);
      gl.uniform2fv(u.u_par, par);
      gl.uniform1i(u.u_count, count);
      gl.uniform2f(u.u_css, cssW, cssH);
    });
  }

  // The hull: where the pointer was at the last frame and where it is now.
  let hull = null, hullPrev = null;
  function wake(dt) {
    if (!hull) { hullPrev = null; return; }
    if (!hullPrev) { hullPrev = { ...hull }; return; }
    const dx = hull.x - hullPrev.x, dy = hull.y - hullPrev.y;
    const dist = Math.hypot(dx, dy);
    if (dist > 0.5) {
      // A hull displaces about the same depth whatever its speed; slow drifts press lighter.
      const speed = dist / Math.max(dt, 1 / 240);           // CSS px per second
      // Scale by frame time so the wake has the same strength at 30, 60 or 120fps.
      const depth = -0.05 * Math.min(1, 0.25 + speed / 900) * Math.min(2, dt * 60);
      addSegment(hullPrev.x, hullPrev.y, hull.x, hull.y, 14, depth);
    }
    hullPrev = { ...hull };
  }

  function stepSim(n) {
    for (let i = 0; i < n; i++) pass(step, u => gl.uniform2f(u.u_texel, 1 / sim.w, 1 / sim.h));
  }

  function draw() {
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.viewport(0, 0, canvas.width, canvas.height);
    gl.useProgram(render.p);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, sim.tex[sim.cur]);
    gl.uniform1i(render.u.u_state, 0);
    gl.uniform2f(render.u.u_texel, 1 / sim.w, 1 / sim.h);
    gl.uniform2f(render.u.u_css, cssW, cssH);
    gl.uniform1f(render.u.u_time, clock);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    if (!shown) { shown = true; canvas.classList.add('is-live'); }
  }

  function rain(now) {
    if (now < nextRain) return;
    nextRain = now + 260 + Math.random() * 900;
    const big = Math.random() < 0.12;
    addDrop(Math.random() * cssW, Math.random() * cssH * 0.92,
      big ? 22 + Math.random() * 10 : 7 + Math.random() * 7,
      (big ? 0.16 : 0.035 + Math.random() * 0.05) * (Math.random() < 0.5 ? -1 : 1));
  }

  function frame(now) {
    raf = 0;
    if (destroyed) return;
    if (!canvas.isConnected) {
      // The renderer dropped our host without dispose (e.g. a replaced node): stop after a grace period.
      if (++detachedFrames > 120) { destroy(); return; }
    } else detachedFrames = 0;
    const raw = last ? (now - last) / 1000 : 1 / 60;
    if (last && scale > 0.5 && ++sampled > 30) {
      // After warm-up, sustained frames over ~28ms mean the GPU is struggling: render fewer pixels.
      slowFrames = raw > 0.028 ? slowFrames + 1 : Math.max(0, slowFrames - 1);
      if (slowFrames > 45) { scale = Math.max(0.5, scale * 0.7); slowFrames = 0; sampled = 0; }
    }
    const dt = last ? Math.min(0.05, raw) : 1 / 60;
    last = now;
    clock += dt;
    resize();
    rain(now);
    wake(dt);
    flushDrops();
    stepSim(2);
    draw();
    schedule();
  }

  function schedule() {
    if (!raf && running && visible && !document.hidden && !destroyed) raf = requestAnimationFrame(frame);
  }

  function still() {
    // Reduced motion: settle a few rings once and draw a single frame.
    resize();
    [[0.72, 0.38, 46, 0.5], [0.58, 0.62, 30, -0.3], [0.86, 0.7, 24, 0.25]].forEach(([x, y, r, s]) => addDrop(x * cssW, y * cssH, r, s));
    flushDrops();
    stepSim(70);
    clock = 7.0;
    draw();
  }

  function start() {
    if (reduceMotion?.matches) { running = false; if (raf) cancelAnimationFrame(raf); raf = 0; still(); return; }
    running = true;
    last = 0;
    schedule();
  }

  // Text over the water stays selectable: a press that starts on text or a control
  // makes no splash, and dragging out a selection leaves no wake.
  let selecting = false;
  const onText = ev => !!ev.target?.closest?.('h1, h2, p, a, button, input, textarea, [data-node]:not(.water-surface)');
  const onPointerMove = ev => {
    if (!running || !sim) return;
    if (selecting) { hull = null; return; }
    const r = host.getBoundingClientRect();
    const x = ev.clientX - r.left, y = ev.clientY - r.top;
    hull = (x < 0 || y < 0 || x > r.width || y > r.height) ? null : { x, y };
  };
  const onPointerDown = ev => {
    if (!running || !sim) return;
    if (onText(ev)) { selecting = true; hull = null; return; }
    const r = host.getBoundingClientRect();
    const x = ev.clientX - r.left, y = ev.clientY - r.top;
    if (x < 0 || y < 0 || x > r.width || y > r.height) return;
    addDrop(x, y, 30, 0.42);
  };
  const onPointerUp = () => { selecting = false; };
  const onVisibility = () => { if (document.hidden) last = 0; schedule(); };
  const io = typeof IntersectionObserver === 'function'
    ? new IntersectionObserver(entries => { visible = entries.some(e => e.isIntersecting); if (visible) { last = 0; schedule(); } })
    : null;
  const ro = typeof ResizeObserver === 'function' ? new ResizeObserver(() => { if (!running && sim) still(); }) : null;
  const onMotionChange = () => start();
  const onLost = ev => { ev.preventDefault(); destroy(); };

  function destroy() {
    if (destroyed) return;
    destroyed = true;
    running = false;
    if (raf) cancelAnimationFrame(raf);
    globalThis.removeEventListener('pointermove', onPointerMove);
    globalThis.removeEventListener('pointerdown', onPointerDown);
    globalThis.removeEventListener('pointerup', onPointerUp);
    globalThis.removeEventListener('pointercancel', onPointerUp);
    document.removeEventListener('visibilitychange', onVisibility);
    reduceMotion?.removeEventListener?.('change', onMotionChange);
    canvas.removeEventListener('webglcontextlost', onLost);
    io?.disconnect();
    ro?.disconnect();
    gl.getExtension('WEBGL_lose_context')?.loseContext();
    canvas.remove();
    states.delete(host);
  }

  host.appendChild(canvas);
  resize();
  globalThis.addEventListener('pointermove', onPointerMove, { passive: true });
  globalThis.addEventListener('pointerdown', onPointerDown, { passive: true });
  globalThis.addEventListener('pointerup', onPointerUp, { passive: true });
  globalThis.addEventListener('pointercancel', onPointerUp, { passive: true });
  document.addEventListener('visibilitychange', onVisibility);
  reduceMotion?.addEventListener?.('change', onMotionChange);
  canvas.addEventListener('webglcontextlost', onLost);
  io?.observe(host);
  ro?.observe(host);

  // An opening drop so the first thing a visitor sees is a ring crossing the hero.
  if (!reduceMotion?.matches) addDrop(cssW * 0.7, cssH * 0.42, 34, 0.32);
  start();
  return { canvas, destroy };
}

const creating = new WeakSet();

export function mount(host) {
  const existing = states.get(host);
  if (existing) {
    // Hydration clears the host's children before mounting; keep the live surface.
    if (existing.canvas.parentNode !== host) host.appendChild(existing.canvas);
    return;
  }
  if (creating.has(host)) return;
  creating.add(host);
  // Decoration waits for the app: start when the browser is idle, never during hydration.
  const idle = globalThis.requestIdleCallback ?? (fn => setTimeout(fn, 300));
  idle(() => {
    if (!creating.has(host)) return;
    createWater(host).then(water => {
      if (!water) { creating.delete(host); return; }
      if (!creating.has(host)) { water.destroy(); return; }  // disposed while compiling
      creating.delete(host);
      states.set(host, water);
    }).catch(error => { creating.delete(host); console.warn(error); });
  }, { timeout: 2000 });
}

export function update() {}

export function dispose(host) {
  creating.delete(host);
  states.get(host)?.destroy();
}
