#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M9E_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m9e-view-transitions-v1/oracle}"
CLI="${M9E_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
mkdir -p "$TASK/build" "$TASK/tmp" "$TASK/fonts"

# 1. Generate live Tailwind CSS v4.3.5 utilities for P12 (without Preflight)
cat > "$TASK/tw_p12.html" <<'HTML'
<div class="[view-transition-name:tw-card] [view-transition-class:tw-cls]"></div>
HTML
cat > "$TASK/tw_in.css" <<CSS
@import "$TW_NODE/tailwindcss/utilities.css" source(none);
@source "$TASK/tw_p12.html";
CSS
"$TW" -i "$TASK/tw_in.css" -o "$TASK/tw_p12.css" --minify

cat > "$TASK/base.css" <<'CSS'
* { box-sizing: border-box; }
html, body {
  margin: 0; padding: 0;
  width: 640px; height: 480px;
  background-color: #f1f5f9;
  overflow: hidden;
}

.stage {
  position: relative;
  width: 640px; height: 480px;
  background-color: #f1f5f9;
}
.panel {
  position: absolute;
  width: 192px; height: 106px;
  background-color: #ffffff;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  overflow: hidden;
}
.p1  { left: 16px;  top: 12px;  }
.p2  { left: 224px; top: 12px;  }
.p3  { left: 432px; top: 12px;  }
.p4  { left: 16px;  top: 130px; }
.p5  { left: 224px; top: 130px; }
.p6  { left: 432px; top: 130px; }
.p7  { left: 16px;  top: 248px; }
.p8  { left: 224px; top: 248px; }
.p9  { left: 432px; top: 248px; }
.p10 { left: 16px;  top: 366px; }
.p11 { left: 224px; top: 366px; }
.p12 { left: 432px; top: 366px; }

/* Deterministic 400ms linear timing across all groups & snapshots */
::view-transition-group(*) {
  animation-duration: 400ms;
  animation-timing-function: linear;
}
::view-transition-old(*),
::view-transition-new(*) {
  animation-timing-function: linear;
}

/* P1: Default UA cross-fade in place */
.p1-box {
  position: absolute;
  left: 26px; top: 18px;
  width: 140px; height: 70px;
  border-radius: 8px;
  view-transition-name: vt-p1;
}
.p1-old { background-color: #2563eb; }
.p1-new { background-color: #10b981; }

/* P2: Shared-element geometry & position morph */
.p2-box {
  position: absolute;
  border-radius: 6px;
  view-transition-name: vt-p2;
}
.p2-old { left: 14px; top: 12px; width: 48px; height: 32px; background-color: #dc2626; }
.p2-new { left: 62px; top: 34px; width: 112px; height: 56px; background-color: #f59e0b; }

/* P3: view-transition-name: match-element */
.p3-box {
  position: absolute;
  border-radius: 6px;
  view-transition-name: match-element;
}
.p3-old { left: 16px; top: 44px; width: 56px; height: 40px; background-color: #7c3aed; }
.p3-new { left: 96px; top: 16px; width: 76px; height: 64px; background-color: #0ea5e9; }

/* P4: view-transition-class group styling + faster 250ms duration (80% at 200ms) */
.p4-box {
  position: absolute;
  view-transition-name: vt-p4;
  view-transition-class: vt-ring;
}
.p4-old { left: 16px; top: 18px; width: 50px; height: 40px; background-color: #4f46e5; }
.p4-new { left: 96px; top: 28px; width: 70px; height: 50px; background-color: #059669; }
::view-transition-group(.vt-ring) {
  animation-duration: 250ms;
  outline: 3px solid #0f172a;
}

/* P5: Entering-only (NEW only fade-in) */
.p5-enter {
  position: absolute;
  left: 36px; top: 20px;
  width: 120px; height: 66px;
  background-color: #db2777;
  border-radius: 8px;
  view-transition-name: vt-p5-enter;
}

/* P6: Leaving-only (OLD only fade-out) */
.p6-leave {
  position: absolute;
  left: 36px; top: 20px;
  width: 120px; height: 66px;
  background-color: #0d9488;
  border-radius: 8px;
  view-transition-name: vt-p6-leave;
}

/* P7: Author @keyframes slide-out / slide-in on old / new */
@keyframes vt-slide-out {
  from { transform: translateX(0px); opacity: 1; }
  to   { transform: translateX(-40px); opacity: 0; }
}
@keyframes vt-slide-in {
  from { transform: translateX(40px); opacity: 0; }
  to   { transform: translateX(0px); opacity: 1; }
}
.p7-box {
  position: absolute;
  left: 56px; top: 23px;
  width: 80px; height: 60px;
  view-transition-name: vt-p7;
}
.p7-old { background-color: #1d4ed8; }
.p7-new { background-color: #ea580c; }
::view-transition-old(vt-p7) {
  animation-name: vt-slide-out;
  mix-blend-mode: normal;
}
::view-transition-new(vt-p7) {
  animation-name: vt-slide-in;
  mix-blend-mode: normal;
}

/* P8: Author @keyframes rotate + scale on ::view-transition-image-pair */
@keyframes vt-spin {
  from { transform: rotate(0deg) scale(1); }
  to   { transform: rotate(30deg) scale(1.2); }
}
.p8-box {
  position: absolute;
  left: 56px; top: 23px;
  width: 80px; height: 60px;
  view-transition-name: vt-p8;
}
.p8-old { background-color: #7e22ce; }
.p8-new { background-color: #16a34a; }
::view-transition-image-pair(vt-p8) {
  animation-name: vt-spin;
  animation-timing-function: linear;
}

/* P9: object-fit: cover + object-position: 50% 50% aspect-ratio morph */
.p9-box {
  position: absolute;
  display: flex;
  flex-direction: row;
  view-transition-name: vt-p9;
}
.p9-old { left: 46px; top: 33px; width: 100px; height: 40px; }
.p9-new { left: 66px; top: 13px; width: 60px;  height: 80px; }
.stripe-old-a { width: 50%; height: 100%; background-color: #ef4444; }
.stripe-old-b { width: 50%; height: 100%; background-color: #3b82f6; }
.stripe-new-a { width: 50%; height: 100%; background-color: #22c55e; }
.stripe-new-b { width: 50%; height: 100%; background-color: #eab308; }
::view-transition-old(vt-p9),
::view-transition-new(vt-p9) {
  height: 100%;
  object-fit: cover;
  object-position: 50% 50%;
}

/* P10: object-fit: contain + object-position: 100% 50% aspect-ratio morph */
.p10-box {
  position: absolute;
  display: flex;
  flex-direction: row;
  view-transition-name: vt-p10;
}
.p10-old { left: 46px; top: 33px; width: 100px; height: 40px; }
.p10-new { left: 66px; top: 13px; width: 60px;  height: 80px; }
::view-transition-old(vt-p10),
::view-transition-new(vt-p10) {
  height: 100%;
  object-fit: contain;
  object-position: 100% 50%;
}

/* P11: :active-view-transition-type(slide) conditional styling */
.p11-typed {
  position: absolute;
  left: 14px; top: 18px;
  width: 72px; height: 70px;
  background-color: #94a3b8;
  border-radius: 6px;
}
:root:active-view-transition-type(slide) .p11-typed {
  background-color: #db2777;
}
.p11-badge {
  position: absolute;
  left: 104px; top: 18px;
  width: 72px; height: 70px;
  border-radius: 6px;
  view-transition-name: vt-p11;
}
.p11-bold { background-color: #334155; }
.p11-bnew { background-color: #0284c7; }
:root:active-view-transition-type(slide) .p11-bnew {
  background-color: #16a34a;
}

/* P12: Live Tailwind v4.3.5 arbitrary [view-transition-name:tw-card] [view-transition-class:tw-cls] */
.p12-box {
  position: absolute;
  border-radius: 6px;
}
.p12-old { left: 16px; top: 16px; width: 56px; height: 40px; background-color: #0284c7; }
.p12-new { left: 96px; top: 38px; width: 76px; height: 52px; background-color: #059669; }
::view-transition-group(.tw-cls) {
  outline: 2px solid #f59e0b;
}
CSS

cat "$TASK/base.css" "$TASK/tw_p12.css" > "$TASK/oracle.css"
"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

cat > "$TASK/oracle.html" <<'HTML'
<!doctype html>
<html>
<head>
<meta charset="utf-8" />
<link rel="stylesheet" href="oracle.css" />
</head>
<body>
<div class="stage">
  <div class="panel p1"><div id="n101" class="p1-box p1-old"></div></div>
  <div class="panel p2"><div id="n111" class="p2-box p2-old"></div></div>
  <div class="panel p3"><div id="n121" class="p3-box p3-old"></div></div>
  <div class="panel p4"><div id="n131" class="p4-box p4-old"></div></div>
  <div class="panel p5" id="n140"></div>
  <div class="panel p6" id="n150"><div id="n151" class="p6-leave"></div></div>
  <div class="panel p7"><div id="n161" class="p7-box p7-old"></div></div>
  <div class="panel p8"><div id="n171" class="p8-box p8-old"></div></div>
  <div class="panel p9"><div id="n181" class="p9-box p9-old"><div id="n182" class="stripe-old-a"></div><div id="n183" class="stripe-old-b"></div></div></div>
  <div class="panel p10"><div id="n191" class="p10-box p10-old"><div id="n192" class="stripe-old-a"></div><div id="n193" class="stripe-old-b"></div></div></div>
  <div class="panel p11"><div id="n201" class="p11-typed"></div><div id="n202" class="p11-badge p11-bold"></div></div>
  <div class="panel p12"><div id="n211" class="[view-transition-name:tw-card] [view-transition-class:tw-cls] p12-box p12-old"></div></div>
</div>
<script>
window.__vtReady = false;
window.__vtError = null;
window.startOracleVT = () => {
  const vt = document.startViewTransition({
    update: () => {
      document.getElementById('n101').className = 'p1-box p1-new';
      document.getElementById('n111').className = 'p2-box p2-new';
      document.getElementById('n121').className = 'p3-box p3-new';
      document.getElementById('n131').className = 'p4-box p4-new';
      const e5 = document.createElement('div');
      e5.id = 'n141'; e5.className = 'p5-enter';
      document.getElementById('n140').appendChild(e5);
      document.getElementById('n151').remove();
      document.getElementById('n161').className = 'p7-box p7-new';
      document.getElementById('n171').className = 'p8-box p8-new';
      document.getElementById('n181').className = 'p9-box p9-new';
      document.getElementById('n182').className = 'stripe-new-a';
      document.getElementById('n183').className = 'stripe-new-b';
      document.getElementById('n191').className = 'p10-box p10-new';
      document.getElementById('n192').className = 'stripe-new-a';
      document.getElementById('n193').className = 'stripe-new-b';
      document.getElementById('n202').className = 'p11-badge p11-bnew';
      document.getElementById('n211').className = '[view-transition-name:tw-card] [view-transition-class:tw-cls] p12-box p12-new';
    },
    types: ['slide']
  });
  vt.ready.then(() => {
    for (const a of document.getAnimations({ subtree: true })) {
      a.pause();
      a.currentTime = 200;
    }
    window.__vtReady = true;
  }, (err) => {
    window.__vtError = String(err);
    window.__vtReady = true;
  });
};
</script>
</body>
</html>
HTML

# 2. Capture Chrome 159 headless DPR 2 reference at exact t=200ms via CDP
CHROME_TMP="$HOME/.cache/lakeport/tasks/m9e-t"
rm -rf "$CHROME_TMP"
mkdir -p "$CHROME_TMP"
python3 - "$CHROME" "$TASK/oracle.html" "$TASK/chrome.png" "$CHROME_TMP" <<'PY'
import sys, os, subprocess, json, time, urllib.request, socket, base64, struct

chrome, html_path, out_png, tmp_dir = sys.argv[1:5]

sock = socket.socket()
sock.bind(("127.0.0.1", 0))
port = sock.getsockname()[1]
sock.close()

class SimpleWS:
    def __init__(self, url):
        rest = url[5:]
        hostport, path = rest.split("/", 1)
        host, p = hostport.split(":")
        self.s = socket.create_connection((host, int(p)), timeout=15)
        key = base64.b64encode(os.urandom(16)).decode()
        req = (
            f"GET /{path} HTTP/1.1\r\n"
            f"Host: {hostport}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n\r\n"
        )
        self.s.sendall(req.encode())
        buf = b""
        while b"\r\n\r\n" not in buf:
            buf += self.s.recv(4096)
        self.extra = buf.split(b"\r\n\r\n", 1)[1]
    def _read_exact(self, n):
        while len(self.extra) < n:
            chunk = self.s.recv(65536)
            if not chunk:
                raise EOFError("ws closed")
            self.extra += chunk
        out = self.extra[:n]
        self.extra = self.extra[n:]
        return out
    def send(self, txt):
        data = txt.encode()
        mask = os.urandom(4)
        hdr = bytearray([0x81])
        L = len(data)
        if L < 126:
            hdr.append(0x80 | L)
        elif L < 65536:
            hdr.append(0x80 | 126)
            hdr.extend(struct.pack("!H", L))
        else:
            hdr.append(0x80 | 127)
            hdr.extend(struct.pack("!Q", L))
        hdr.extend(mask)
        masked = bytes(b ^ mask[i & 3] for i, b in enumerate(data))
        self.s.sendall(bytes(hdr) + masked)
    def recv(self):
        while True:
            b1, b2 = self._read_exact(2)
            op = b1 & 0x0f
            L = b2 & 0x7f
            if L == 126:
                L = struct.unpack("!H", self._read_exact(2))[0]
            elif L == 127:
                L = struct.unpack("!Q", self._read_exact(8))[0]
            payload = self._read_exact(L)
            if op == 1:
                return payload.decode()
            if op == 8:
                raise EOFError("ws close frame")
    def close(self):
        self.s.close()

env = os.environ.copy()
env["TMPDIR"] = tmp_dir
proc = subprocess.Popen(
    [
        chrome, "--headless=new", "--disable-gpu", "--no-sandbox",
        f"--remote-debugging-port={port}", "--remote-allow-origins=*",
        f"--user-data-dir={tmp_dir}/prof", "--hide-scrollbars",
        f"file://{html_path}"
    ],
    env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
)
try:
    ws_url = None
    for _ in range(100):
        try:
            tabs = json.loads(urllib.request.urlopen(f"http://127.0.0.1:{port}/json", timeout=2).read())
            for t in tabs:
                if t.get("type") == "page":
                    ws_url = t["webSocketDebuggerUrl"]
                    break
            if ws_url:
                break
        except Exception:
            time.sleep(0.05)
    assert ws_url, "Chrome CDP did not expose page target"
    ws = SimpleWS(ws_url)
    mid = [0]
    def cdp(method, params=None):
        mid[0] += 1
        ws.send(json.dumps({"id": mid[0], "method": method, "params": params or {}}))
        while True:
            msg = json.loads(ws.recv())
            if msg.get("id") == mid[0]:
                return msg.get("result", {})
    cdp("Emulation.setDeviceMetricsOverride", {
        "width": 640, "height": 480, "deviceScaleFactor": 2, "mobile": False
    })
    time.sleep(0.2)
    cdp("Runtime.evaluate", {"expression": "window.startOracleVT()"})
    ready = False
    for _ in range(100):
        res = cdp("Runtime.evaluate", {"expression": "window.__vtReady"})
        if res.get("result", {}).get("value") is True:
            ready = True
            break
        time.sleep(0.05)
    assert ready, "ViewTransition.ready did not settle"
    err = cdp("Runtime.evaluate", {"expression": "window.__vtError"}).get("result", {}).get("value")
    assert err is None, f"ViewTransition failed: {err}"
    time.sleep(0.1)
    shot = cdp("Page.captureScreenshot", {"format": "png"})
    with open(out_png, "wb") as f:
        f.write(base64.b64decode(shot["data"]))
    ws.close()
finally:
    proc.terminate()
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill()
PY
rm -rf "$CHROME_TMP"

# 3. Build & run Lakeport Linux Cairo oracle (ASan + UBSan)
gcc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all -Wall -Wextra -Werror -Wno-unused-function \
  -I"$L" -I"$L/tests" -I"$N" -I"$ROOT/packages/lakeport-web/host" \
  $(pkg-config --cflags gtk4 pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0 harfbuzz) \
  "$L/tests/css_m9e_view_transitions_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$L/text_pango_native.c" "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  -o "$TASK/build/m9e_cairo_oracle" \
  $(pkg-config --libs gtk4 pangocairo pangoft2 pango cairo fontconfig freetype2 glib-2.0 harfbuzz) -lm

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/m9e_cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$TASK/fonts" "$TASK/cairo.png"

# 4. Compare Chrome 159 vs Linux Cairo across all 12 panels + write 4x diff map
python3 - "$TASK/chrome.png" "$TASK/cairo.png" "$TASK/diff_cairo.png" <<'PY'
import sys
from PIL import Image, ImageChops

c_im = Image.open(sys.argv[1]).convert("RGB")
l_im = Image.open(sys.argv[2]).convert("RGB")
assert c_im.size == l_im.size == (1280, 960), f"size mismatch: {c_im.size} vs {l_im.size}"

diff = ImageChops.difference(c_im, l_im)
diff4 = diff.point(lambda x: min(255, x * 4))
diff4.save(sys.argv[3])

def region_mae(a, b, box):
    ca = a.crop(box).tobytes()
    cb = b.crop(box).tobytes()
    total = sum(abs(x - y) for x, y in zip(ca, cb))
    return total / len(ca)

full_mae = region_mae(c_im, l_im, (0, 0, 1280, 960))
print(f"FULL 1280x960 MAE = {full_mae:.4f} ({100.0*(1.0 - full_mae/255.0):.3f}% match)")

panels = [
    ("P1-ua-crossfade",    (16, 12)),
    ("P2-geom-morph",      (224, 12)),
    ("P3-match-element",   (432, 12)),
    ("P4-vt-class-250ms",  (16, 130)),
    ("P5-entering-only",   (224, 130)),
    ("P6-leaving-only",    (432, 130)),
    ("P7-kf-slide",        (16, 248)),
    ("P8-kf-group-spin",   (224, 248)),
    ("P9-objfit-cover",    (432, 248)),
    ("P10-objfit-contain", (16, 366)),
    ("P11-active-type",    (224, 366)),
    ("P12-tw4-utilities",  (432, 366)),
]
worst = 0.0
for name, (x, y) in panels:
    box = (x * 2, y * 2, (x + 192) * 2, (y + 106) * 2)
    m = region_mae(c_im, l_im, box)
    worst = max(worst, m)
    print(f"  {name:20s}: MAE = {m:.4f}")
print(f"WORST_PANEL_MAE = {worst:.4f}")
PY
