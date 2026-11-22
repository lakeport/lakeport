#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
L="$ROOT/packages/lakeport-desktop/linux"
N="$ROOT/packages/lakeport-host/native"
TASK="${M8T_ORACLE_DIR:-$HOME/.cache/lakeport/tasks/css-m8t-scroll-state-v1/oracle}"
CLI="${M8T_CLI_BIN:-$ROOT/packages/lakeport-cli/bin/lakeport}"
CHROME="${CHROME_BIN:-/home/ubuntu/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome}"
TW_NODE="/home/ubuntu/.cache/lakeport/tasks/tw-probe/node_modules"
TW="$TW_NODE/.bin/tailwindcss"
FONTS_DIR="$ROOT/packages/lakeport-style/fonts"
mkdir -p "$TASK/build" "$TASK/tmp"
export TMPDIR="$TASK/tmp"

cat > "$TASK/tw_in.html" <<'HTML'
<div class="relative w-[174px] h-[88px] bg-slate-100 rounded">
  <div class="tw-sc absolute top-[6px] left-[6px] w-[78px] h-[76px] overflow-auto bg-slate-200 [container-type:scroll-state]">
    <div class="h-[200px]">
      <div class="sticky top-0 h-[28px] p-[4px] bg-slate-300 [container-type:scroll-state]">
        <div class="h-[20px] rounded-sm bg-slate-500 stuck-top:bg-emerald-500"></div>
      </div>
      <div class="sticky top-[34px] mx-[4px] h-[24px] rounded-sm bg-slate-500 sc-bot:bg-blue-600 sc-top:bg-amber-500"></div>
    </div>
  </div>
  <div class="tw-sc absolute top-[6px] left-[90px] w-[78px] h-[76px] overflow-auto bg-slate-200 [container-type:scroll-state]"></div>
</div>
HTML

cat > "$TASK/tw_in.css" <<EOF
@import "$TW_NODE/tailwindcss" source(none);
@source "$TASK/tw_in.html";
@custom-variant stuck-top (@container scroll-state(stuck: top));
@custom-variant sc-bot (@container scroll-state(scrollable: bottom));
@custom-variant sc-top (@container scroll-state(scrollable: top));
EOF
"$TW" -i "$TASK/tw_in.css" -o "$TASK/tw_out.css" --minify

cat > "$TASK/base.css" <<'CSS'
@layer base {
  * { box-sizing: border-box; margin: 0; padding: 0; }
}
html, body { width: 640px; height: 480px; background: #ffffff; overflow: hidden; }
.stage {
  position: relative;
  width: 640px;
  height: 480px;
  display: grid;
  grid-template-columns: 192px 192px 192px;
  grid-template-rows: 106px 106px 106px 106px;
  column-gap: 16px;
  row-gap: 12px;
  padding: 12px 16px;
  background: #f8fafc;
}
.panel {
  position: relative;
  background: #ffffff;
  border: 1px solid #cbd5e1;
  border-radius: 6px;
  overflow: hidden;
  padding: 8px;
}
.track {
  position: relative;
  width: 174px;
  height: 88px;
  background: #f1f5f9;
  border-radius: 4px;
}
.tw-sc { scrollbar-width: none; }

/* P1: Vertical scrollable @ 0, mid, max */
.p1-sc {
  position: absolute; top: 6px; width: 50px; height: 76px;
  overflow: auto; scrollbar-width: none;
  container-type: scroll-state;
  background: #e2e8f0; border-radius: 3px;
}
.p1-a { left: 6px; }
.p1-b { left: 62px; }
.p1-c { left: 118px; }
.p1-tall { width: 50px; height: 200px; }
.p1-pin { position: sticky; top: 6px; padding: 0 5px; }
.bar { height: 16px; margin-bottom: 6px; border-radius: 2px; background: #94a3b8; }
@container scroll-state(scrollable: top)   { .b-top { background: #10b981; } }
@container scroll-state(scrollable: bottom){ .b-bot { background: #2563eb; } }
@container scroll-state(scrollable: block) { .b-blk { background: #f59e0b; } }

/* P2: Horizontal scrollable + hidden vs clip vs auto-fit */
.p2-h {
  position: absolute; top: 6px; width: 78px; height: 34px;
  overflow: auto; scrollbar-width: none;
  container-type: scroll-state;
  background: #e2e8f0; border-radius: 3px;
}
.p2-h1 { left: 6px; }
.p2-h2 { left: 90px; }
.p2-wide { width: 158px; height: 34px; }
.p2-hpin { position: sticky; left: 6px; width: 66px; height: 34px; display: flex; align-items: center; gap: 6px; }
.hbar { width: 30px; height: 20px; border-radius: 2px; background: #94a3b8; }
@container scroll-state(scrollable: left)  { .h-left  { background: #10b981; } }
@container scroll-state(scrollable: right) { .h-right { background: #2563eb; } }

.p2-ov {
  position: absolute; top: 46px; width: 50px; height: 36px;
  container-type: scroll-state;
  background: #e2e8f0; border-radius: 3px;
}
.p2-ov-hid { left: 6px;   overflow: hidden; }
.p2-ov-clp { left: 62px;  overflow: clip; }
.p2-ov-fit { left: 118px; overflow: auto; scrollbar-width: none; }
.p2-tall  { width: 50px; height: 120px; padding: 8px; }
.p2-short { width: 50px; height: 28px;  padding: 8px; }
.ov-dot { width: 34px; height: 20px; border-radius: 2px; background: #94a3b8; }
@container scroll-state(scrollable: bottom) { .ov-dot { background: #10b981; } }
@container scroll-state(scrollable: none)   { .ov-dot { background: #f59e0b; } }

/* P3: stuck:top boundary@0 vs stuck@48 + self-exclusion + ::before */
.p3-sc {
  position: absolute; top: 6px; width: 78px; height: 76px;
  overflow: auto; scrollbar-width: none;
  background: #e2e8f0; border-radius: 3px;
}
.p3-a { left: 6px; }
.p3-b { left: 90px; }
.p3-hdr {
  position: sticky; top: 0; height: 32px; padding: 4px;
  container-type: scroll-state;
  background: #cbd5e1;
  display: flex; align-items: center; gap: 4px;
}
.p3-hdr::before { content: ""; display: block; width: 14px; height: 20px; border-radius: 2px; background: #64748b; }
.p3-badge { width: 50px; height: 20px; border-radius: 2px; background: #94a3b8; }
.p3-body { height: 140px; }
@container scroll-state(stuck: top) {
  .p3-hdr { background: #ef4444; } /* self-exclusion: must NOT apply! */
  .p3-hdr::before { background: #8b5cf6; }
  .p3-badge { background: #10b981; }
}
@container scroll-state(stuck: none) {
  .p3-badge { background: #3b82f6; }
}

/* P4: stuck:bottom (@0 stuck, @max unstuck) + stuck:left (@48 stuck) */
.p4-sc {
  position: absolute; top: 6px; width: 50px; height: 76px;
  overflow: auto; scrollbar-width: none;
  background: #e2e8f0; border-radius: 3px;
}
.p4-a { left: 6px; }
.p4-b { left: 62px; }
.p4-sp { height: 140px; }
.p4-ftr { position: sticky; bottom: 0; height: 32px; padding: 6px; container-type: scroll-state; background: #cbd5e1; }
.p4-bdot { width: 38px; height: 20px; border-radius: 2px; background: #94a3b8; }
@container scroll-state(stuck: bottom) { .p4-bdot { background: #10b981; } }
@container scroll-state(stuck: none)   { .p4-bdot { background: #3b82f6; } }

.p4-sch {
  position: absolute; top: 6px; left: 118px; width: 50px; height: 76px;
  overflow: auto; scrollbar-width: none;
  background: #e2e8f0; border-radius: 3px;
}
.p4-track { width: 160px; height: 76px; }
.p4-left { position: sticky; left: 0; width: 34px; height: 76px; padding: 6px; container-type: scroll-state; background: #cbd5e1; }
.p4-ldot { width: 22px; height: 64px; border-radius: 2px; background: #94a3b8; }
@container scroll-state(stuck: inline-start) { .p4-ldot { background: #f59e0b; } }

/* P5: 1D mandatory scroll-snap */
.p5-sc {
  position: absolute; top: 6px; width: 78px; height: 76px;
  overflow: auto; scrollbar-width: none;
  scroll-snap-type: y mandatory;
  background: #e2e8f0; border-radius: 3px;
}
.p5-a { left: 6px; }
.p5-b { left: 90px; }
.p5-it { height: 44px; padding: 4px; scroll-snap-align: start; container-type: scroll-state; }
.p5-card { height: 36px; border-radius: 3px; background: #94a3b8; }
@container scroll-state(snapped: y)    { .p5-card { background: #10b981; } }
@container scroll-state(snapped: none) { .p5-card { background: #64748b; } }

/* P6: 2D mandatory scroll-snap (both / y / x / none simultaneously) */
.p6-sc {
  position: absolute; top: 6px; left: 6px; width: 162px; height: 76px;
  overflow: auto; scrollbar-width: none;
  scroll-snap-type: both mandatory;
  background: #e2e8f0; border-radius: 3px;
}
.p6-grid { display: grid; grid-template-columns: 100px 100px; grid-template-rows: 48px 48px; width: 200px; height: 96px; }
.p6-cell { width: 100px; height: 48px; padding: 4px; scroll-snap-align: start start; container-type: scroll-state; }
.p6-in { width: 92px; height: 40px; border-radius: 3px; background: #94a3b8; }
@container scroll-state(snapped: x)    { .p6-in { background: #f59e0b; } }
@container scroll-state(snapped: y)    { .p6-in { background: #3b82f6; } }
@container scroll-state(snapped: both) { .p6-in { background: #10b981; } }
@container scroll-state(snapped: none) { .p6-in { background: #64748b; } }

/* P7: Mixed inline-size scroll-state vs split + skip size-only + shadow non-sticky */
.p7-same {
  position: absolute; top: 6px; left: 6px; width: 50px; height: 76px;
  overflow: auto; scrollbar-width: none;
  container-type: inline-size scroll-state;
  background: #e2e8f0; border-radius: 3px;
}
.p7-split-o {
  position: absolute; top: 6px; left: 62px; width: 50px; height: 76px;
  container-type: inline-size;
}
.p7-split-i {
  width: 50px; height: 76px;
  overflow: auto; scrollbar-width: none;
  container-type: scroll-state;
  background: #e2e8f0; border-radius: 3px;
}
.p7-tall { width: 50px; height: 160px; padding: 8px; }
.p7-mix { width: 34px; height: 60px; border-radius: 3px; background: #3b82f6; }
@container (width >= 45px) and scroll-state(scrollable: bottom) { .p7-mix { background: #10b981; } }

.p7-nest-sc {
  position: absolute; top: 6px; left: 118px; width: 50px; height: 76px;
  overflow: auto; scrollbar-width: none;
  background: #e2e8f0; border-radius: 3px;
}
.p7-sticky {
  position: sticky; top: 0; padding: 4px;
  container-type: scroll-state;
  background: #cbd5e1;
}
.p7-szonly { container-type: inline-size; margin-bottom: 4px; }
.p7-shadow { container-type: scroll-state; }
.p7-sdot { height: 22px; border-radius: 2px; background: #94a3b8; }
@container scroll-state(stuck: top)  { .p7-sdot { background: #10b981; } }
@container scroll-state(stuck: none) { .p7-sdot { background: #64748b; } }

/* P8: RTL horizontal scrollable @ 0, -50, -100 */
.p8-rtl {
  position: absolute; top: 6px; width: 50px; height: 76px;
  overflow: auto; scrollbar-width: none;
  direction: rtl;
  container-type: scroll-state;
  background: #e2e8f0; border-radius: 3px;
}
.p8-a { left: 6px; }
.p8-b { left: 62px; }
.p8-c { left: 118px; }
.p8-wide { width: 150px; height: 76px; }
.p8-pin { position: sticky; right: 0; width: 50px; height: 76px; padding: 8px 6px; }
.rbar { height: 26px; margin-bottom: 8px; border-radius: 2px; background: #94a3b8; }
@container scroll-state(scrollable: inline-start) { .r-is { background: #10b981; } }
@container scroll-state(scrollable: inline-end)   { .r-ie { background: #2563eb; } }

/* P9: vertical-rl 2D scrollable @ (0,0) and (-84, 84) */
.p9-vrl {
  position: absolute; top: 6px; width: 78px; height: 76px;
  overflow: auto; scrollbar-width: none;
  writing-mode: vertical-rl;
  container-type: scroll-state;
  background: #e2e8f0; border-radius: 3px;
}
.p9-a { left: 6px; }
.p9-b { left: 90px; }
.p9-big { width: 162px; height: 160px; }
.p9-pin { position: sticky; top: 0; right: 0; width: 78px; height: 76px; padding: 6px; writing-mode: horizontal-tb; display: grid; grid-template-columns: 30px 30px; grid-template-rows: 29px 29px; gap: 6px; }
.vbar { border-radius: 2px; background: #94a3b8; }
@container scroll-state(scrollable: block-start)  { .v-bs { background: #10b981; } }
@container scroll-state(scrollable: block-end)    { .v-be { background: #2563eb; } }
@container scroll-state(scrollable: inline-start) { .v-is { background: #f59e0b; } }
@container scroll-state(scrollable: inline-end)   { .v-ie { background: #ec4899; } }

/* P10: Compound + named + comma + mixed style() + scroll-state() */
.p10-sc {
  position: absolute; top: 6px; width: 78px; height: 76px;
  overflow: auto; scrollbar-width: none;
  container: nb / inline-size scroll-state;
  --theme: dark;
  background: #e2e8f0; border-radius: 3px;
}
.p10-a { left: 6px; }
.p10-b { left: 90px; }
.p10-tall { width: 78px; height: 180px; }
.p10-pin { position: sticky; top: 6px; padding: 0 6px; }
.p10-c1, .p10-c2, .p10-c3 { height: 16px; margin-bottom: 6px; border-radius: 2px; background: #94a3b8; }
@container scroll-state((scrollable: bottom) and (not (scrollable: top))) { .p10-c1 { background: #10b981; } }
@container (width >= 70px) and style(--theme: dark) and scroll-state(scrollable: bottom) { .p10-c2 { background: #f59e0b; } }
@container hdr scroll-state(stuck: top), nb scroll-state(scrollable: top) { .p10-c3 { background: #8b5cf6; } }

/* P11: @supports + unknown when no scroll-state ancestor */
.p11-b { position: absolute; width: 22px; height: 32px; top: 8px; border-radius: 3px; background: #3b82f6; }
.p11-1 { left: 6px; }   .p11-2 { left: 34px; }  .p11-3 { left: 62px; }
.p11-4 { left: 90px; }  .p11-5 { left: 118px; } .p11-6 { left: 146px; }
@supports (container-type: scroll-state)             { .p11-1 { background: #10b981; } }
@supports (container-type: inline-size scroll-state) { .p11-2 { background: #10b981; } }
@supports (container-type: size scroll-state)        { .p11-3 { background: #10b981; } }
@supports (container-type: normal scroll-state)      { .p11-4 { background: #ef4444; } }
@supports (container-type: size inline-size)         { .p11-5 { background: #ef4444; } }
@supports (container-type: scroll-state scroll-state){ .p11-6 { background: #ef4444; } }

.p11-u { position: absolute; width: 50px; height: 32px; top: 48px; border-radius: 3px; background: #3b82f6; }
.p11-u1 { left: 6px; } .p11-u2 { left: 62px; } .p11-u3 { left: 118px; }
@container scroll-state(scrollable: bottom)     { .p11-u1 { background: #ef4444; } }
@container scroll-state(scrollable: none)       { .p11-u2 { background: #ef4444; } }
@container not scroll-state(scrollable: bottom) { .p11-u3 { background: #ef4444; } }
CSS

cat "$TASK/base.css" "$TASK/tw_out.css" > "$TASK/oracle.css"

cat > "$TASK/oracle.html" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><link rel="stylesheet" href="oracle.css"></head>
<body>
<div class="stage">
  <div class="panel p1"><div class="track">
    <div class="p1-sc p1-a"><div class="p1-tall"><div class="p1-pin"><div class="bar b-top"></div><div class="bar b-bot"></div><div class="bar b-blk"></div></div></div></div>
    <div class="p1-sc p1-b" id="s108"><div class="p1-tall"><div class="p1-pin"><div class="bar b-top"></div><div class="bar b-bot"></div><div class="bar b-blk"></div></div></div></div>
    <div class="p1-sc p1-c" id="s114"><div class="p1-tall"><div class="p1-pin"><div class="bar b-top"></div><div class="bar b-bot"></div><div class="bar b-blk"></div></div></div></div>
  </div></div>
  <div class="panel p2"><div class="track">
    <div class="p2-h p2-h1"><div class="p2-wide"><div class="p2-hpin"><div class="hbar h-left"></div><div class="hbar h-right"></div></div></div></div>
    <div class="p2-h p2-h2" id="s127"><div class="p2-wide"><div class="p2-hpin"><div class="hbar h-left"></div><div class="hbar h-right"></div></div></div></div>
    <div class="p2-ov p2-ov-hid"><div class="p2-tall"><div class="ov-dot"></div></div></div>
    <div class="p2-ov p2-ov-clp"><div class="p2-tall"><div class="ov-dot"></div></div></div>
    <div class="p2-ov p2-ov-fit"><div class="p2-short"><div class="ov-dot"></div></div></div>
  </div></div>
  <div class="panel p3"><div class="track">
    <div class="p3-sc p3-a"><div class="p3-hdr"><div class="p3-badge"></div></div><div class="p3-body"></div></div>
    <div class="p3-sc p3-b" id="s156"><div class="p3-hdr"><div class="p3-badge"></div></div><div class="p3-body"></div></div>
  </div></div>
  <div class="panel p4"><div class="track">
    <div class="p4-sc p4-a"><div class="p4-sp"></div><div class="p4-ftr"><div class="p4-bdot"></div></div></div>
    <div class="p4-sc p4-b" id="s166"><div class="p4-sp"></div><div class="p4-ftr"><div class="p4-bdot"></div></div></div>
    <div class="p4-sch p4-c" id="s170"><div class="p4-track"><div class="p4-left"><div class="p4-ldot"></div></div></div></div>
  </div></div>
  <div class="panel p5"><div class="track">
    <div class="p5-sc p5-a"><div class="p5-it"><div class="p5-card"></div></div><div class="p5-it"><div class="p5-card"></div></div><div class="p5-it"><div class="p5-card"></div></div></div>
    <div class="p5-sc p5-b" id="s189"><div class="p5-it"><div class="p5-card"></div></div><div class="p5-it"><div class="p5-card"></div></div><div class="p5-it"><div class="p5-card"></div></div></div>
  </div></div>
  <div class="panel p6"><div class="track">
    <div class="p6-sc"><div class="p6-grid">
      <div class="p6-cell"><div class="p6-in"></div></div>
      <div class="p6-cell"><div class="p6-in"></div></div>
      <div class="p6-cell"><div class="p6-in"></div></div>
      <div class="p6-cell"><div class="p6-in"></div></div>
    </div></div>
  </div></div>
  <div class="panel p7"><div class="track">
    <div class="p7-same"><div class="p7-tall"><div class="p7-mix"></div></div></div>
    <div class="p7-split-o"><div class="p7-split-i"><div class="p7-tall"><div class="p7-mix"></div></div></div></div>
    <div class="p7-nest-sc" id="s229"><div class="p7-sticky"><div class="p7-szonly"><div class="p7-sdot"></div></div><div class="p7-shadow"><div class="p7-sdot"></div></div></div><div class="p7-tall"></div></div>
  </div></div>
  <div class="panel p8"><div class="track">
    <div class="p8-rtl p8-a"><div class="p8-wide"><div class="p8-pin"><div class="rbar r-is"></div><div class="rbar r-ie"></div></div></div></div>
    <div class="p8-rtl p8-b" id="s247"><div class="p8-wide"><div class="p8-pin"><div class="rbar r-is"></div><div class="rbar r-ie"></div></div></div></div>
    <div class="p8-rtl p8-c" id="s252"><div class="p8-wide"><div class="p8-pin"><div class="rbar r-is"></div><div class="rbar r-ie"></div></div></div></div>
  </div></div>
  <div class="panel p9"><div class="track">
    <div class="p9-vrl p9-a"><div class="p9-big"><div class="p9-pin"><div class="vbar v-bs"></div><div class="vbar v-be"></div><div class="vbar v-is"></div><div class="vbar v-ie"></div></div></div></div>
    <div class="p9-vrl p9-b" id="s269"><div class="p9-big"><div class="p9-pin"><div class="vbar v-bs"></div><div class="vbar v-be"></div><div class="vbar v-is"></div><div class="vbar v-ie"></div></div></div></div>
  </div></div>
  <div class="panel p10"><div class="track">
    <div class="p10-sc p10-a"><div class="p10-tall"><div class="p10-pin"><div class="p10-c1"></div><div class="p10-c2"></div><div class="p10-c3"></div></div></div></div>
    <div class="p10-sc p10-b" id="s288"><div class="p10-tall"><div class="p10-pin"><div class="p10-c1"></div><div class="p10-c2"></div><div class="p10-c3"></div></div></div></div>
  </div></div>
  <div class="panel p11"><div class="track">
    <div class="p11-b p11-1"></div><div class="p11-b p11-2"></div><div class="p11-b p11-3"></div>
    <div class="p11-b p11-4"></div><div class="p11-b p11-5"></div><div class="p11-b p11-6"></div>
    <div class="p11-u p11-u1"></div><div class="p11-u p11-u2"></div><div class="p11-u p11-u3"></div>
  </div></div>
  <div class="panel p12">
    <div class="relative w-[174px] h-[88px] bg-slate-100 rounded">
      <div class="tw-sc absolute top-[6px] left-[6px] w-[78px] h-[76px] overflow-auto bg-slate-200 [container-type:scroll-state]">
        <div class="h-[200px]">
          <div class="sticky top-0 h-[28px] p-[4px] bg-slate-300 [container-type:scroll-state]">
            <div class="h-[20px] rounded-sm bg-slate-500 stuck-top:bg-emerald-500"></div>
          </div>
          <div class="sticky top-[34px] mx-[4px] h-[24px] rounded-sm bg-slate-500 sc-bot:bg-blue-600 sc-top:bg-amber-500"></div>
        </div>
      </div>
      <div class="tw-sc absolute top-[6px] left-[90px] w-[78px] h-[76px] overflow-auto bg-slate-200 [container-type:scroll-state]" id="s327">
        <div class="h-[200px]">
          <div class="sticky top-0 h-[28px] p-[4px] bg-slate-300 [container-type:scroll-state]">
            <div class="h-[20px] rounded-sm bg-slate-500 stuck-top:bg-emerald-500"></div>
          </div>
          <div class="sticky top-[34px] mx-[4px] h-[24px] rounded-sm bg-slate-500 sc-bot:bg-blue-600 sc-top:bg-amber-500"></div>
        </div>
      </div>
    </div>
  </div>
</div>
<script>
  document.getElementById('s108').scrollTop = 60;
  document.getElementById('s114').scrollTop = 124;
  document.getElementById('s127').scrollLeft = 80;
  document.getElementById('s156').scrollTop = 48;
  document.getElementById('s166').scrollTop = 140;
  document.getElementById('s170').scrollLeft = 48;
  document.getElementById('s189').scrollTop = 44;
  document.getElementById('s229').scrollTop = 40;
  document.getElementById('s247').scrollLeft = -50;
  document.getElementById('s252').scrollLeft = -100;
  document.getElementById('s269').scrollLeft = -84;
  document.getElementById('s269').scrollTop = 84;
  document.getElementById('s288').scrollTop = 40;
  document.getElementById('s327').scrollTop = 48;
  requestAnimationFrame(() => requestAnimationFrame(() => {
    document.body.dataset.ready = '1';
  }));
</script>
</body></html>
HTML

"$CLI" compile-lpcss "$TASK/oracle.css" "$TASK/oracle.lpcss" >"$TASK/compile.log" 2>&1

mapfile -t GTK_FLAGS < <(pkg-config --cflags --libs gtk4 pangocairo pangoft2 cairo fontconfig freetype2 | tr ' ' '\n' | sed '/^$/d')

cc -std=c11 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all \
  -Wall -Wextra -Werror -Wno-unused-function \
  -I "$ROOT/packages/lakeport-web/host" -I "$L" -I "$N" \
  "$L/tests/css_m8t_scroll_state_cairo_oracle_test.c" \
  "$L/lpcss_native.c" "$L/layout_native.c" "$L/text_pango_native.c" \
  "$L/lp_native_pure.c" "$L/lp2_wire_native.c" \
  "$N/native_style_engine.c" "$N/native_text.c" "$N/json_mini.c" \
  "${GTK_FLAGS[@]}" -lm -o "$TASK/build/cairo_oracle"

ASAN_OPTIONS=detect_leaks=0:halt_on_error=1 UBSAN_OPTIONS=halt_on_error=1 \
  "$TASK/build/cairo_oracle" "$TASK/oracle.lpcss" "$TASK" "$FONTS_DIR" "$TASK/lakeport.png"

CHROME_TMP="$HOME/.cache/lakeport/tasks/m8t-t"
mkdir -p "$CHROME_TMP"
TMPDIR="$CHROME_TMP" "$CHROME" --headless=new --disable-gpu --no-sandbox \
  --window-size=640,480 --force-device-scale-factor=2 --virtual-time-budget=1000 \
  --screenshot="$TASK/chrome.png" "file://$TASK/oracle.html" 2>"$TASK/chrome.err"
rm -rf "$CHROME_TMP"

python3 - "$TASK" <<'PY'
import sys, os
from PIL import Image

task = sys.argv[1]
lp = Image.open(os.path.join(task, "lakeport.png")).convert("RGB")
ch = Image.open(os.path.join(task, "chrome.png")).convert("RGB")
assert lp.size == ch.size == (1280, 960), f"size mismatch: {lp.size} vs {ch.size}"

lp_px, ch_px = lp.load(), ch.load()
diff_img = Image.new("RGB", lp.size)
df_px = diff_img.load()
for y in range(lp.size[1]):
    for x in range(lp.size[0]):
        a, b = lp_px[x, y], ch_px[x, y]
        d = max(abs(a[0]-b[0]), abs(a[1]-b[1]), abs(a[2]-b[2]))
        if d > 8:
            df_px[x, y] = (255, max(0, 255 - d), 0)
        else:
            df_px[x, y] = (a[0]//3 + 170, a[1]//3 + 170, a[2]//3 + 170)
diff_img.save(os.path.join(task, "diff.png"))

def box_mae(box):
    x0, y0, x1, y1 = [v * 2 for v in box]
    total = 0
    count = 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            a, b = lp_px[x, y], ch_px[x, y]
            total += abs(a[0]-b[0]) + abs(a[1]-b[1]) + abs(a[2]-b[2])
            count += 3
    return total / count

checks = [
    ("p1-scroll-vert",    (16,  12,  208, 118), 2.0),
    ("p2-scroll-h-ov",    (224, 12,  416, 118), 2.0),
    ("p3-stuck-top",      (432, 12,  624, 118), 2.0),
    ("p4-stuck-bot-left", (16,  130, 208, 236), 2.0),
    ("p5-snapped-1d",     (224, 130, 416, 236), 2.0),
    ("p6-snapped-2d",     (432, 130, 624, 236), 2.0),
    ("p7-mixed-nesting",  (16,  248, 208, 354), 2.0),
    ("p8-rtl-logical",    (224, 248, 416, 354), 2.0),
    ("p9-vrl-logical",    (432, 248, 624, 354), 2.0),
    ("p10-compound-style",(16,  366, 208, 472), 2.0),
    ("p11-supports-unk",  (224, 366, 416, 472), 2.0),
    ("p12-tailwind-v4",   (432, 366, 624, 472), 2.0),
]

full_mae = box_mae((0, 0, 640, 480))
print(f"Full-image 1280x960 MAE = {full_mae:.4f} ({full_mae/255.0*100:.3f}%)")
failed = 0
for name, box, limit in checks:
    m = box_mae(box)
    ok = m <= limit
    if not ok:
        failed += 1
    print(f"  [{'PASS' if ok else 'FAIL'}] {name:18s} MAE={m:.4f} (limit {limit:.1f})")
sys.exit(1 if failed else 0)
PY
