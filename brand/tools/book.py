import sys, base64, json
import os
BRAND=os.path.abspath(os.path.join(os.path.dirname(__file__),'..'))
_OUT=sys.argv[1] if len(sys.argv)>1 else 'brand-book.html'
sys.argv=[sys.argv[0], BRAND]
import io, contextlib
with contextlib.redirect_stdout(io.StringIO()):
    import gen
from gen import UP, REFL, WD, WB, X0, X1, XR, MY0, MY1, WL, FAV_UP, FAV_REFL, FAV_TAIL, C, FOAM, LOGO_UP, LOGO_LO, LOGO_VB, LM
from colors import R, contrast
OUT=_OUT
og=base64.b64encode(open(BRAND+'/social/og-default.png','rb').read()).decode()
icon_svg=open(BRAND+'/icon/app-icon.svg').read().split('<title>Lakeport app icon</title>')[1].replace('</svg>','').strip()

def mark(cls_up='mu', cls_r='mr', extra='', filt=''):
    return f'<path class="{cls_up}" d="{UP}"/><g{filt}><path class="{cls_r}" d="{REFL}"/></g>{extra}'
LOCK_VB=f"{X0} {MY0} {WB[2]-X0:.2f} {MY1-MY0}"
def logotype(cls='lt'):
    return f'<svg class="{cls}" viewBox="{LOGO_VB}" role="img" aria-label="Lakeport"><path class="mu" d="{LOGO_UP}"/><path class="mr" d="{LOGO_LO}"/></svg>'
def lockup(cls='lk'):
    return f'<svg class="{cls}" viewBox="{LOCK_VB}" role="img" aria-label="Lakeport"><path class="mu" d="{UP}"/><path class="mr" d="{REFL}"/><path class="mu" d="{WD}"/></svg>'

def swatch_ramp(name, label):
    cells=''.join(f'<button class="rc" style="background:{c};color:{"#fff" if contrast(c,"#ffffff")>contrast(c,"#000000") else "#000"}" data-copy="{c}" aria-label="Copy {name}-{s} {c}"><span>{s}</span><code>{c}</code></button>' for s,c in R[name].items())
    return f'<div class="ramp"><div class="rl"><b>{label}</b><code>--lp-{name}-*</code></div><div class="rcs">{cells}</div></div>'

core=[('Abyss',C['abyss'],'stone-950','Deep water. Hero grounds, dark mode background, code blocks.'),
      ('Deep',C['deep'],'stone-900','Ink. The standing L, headings and text on light grounds.'),
      ('Lake',C['lake'],'lake-600','Brand on light: the reflection, links, primary buttons. 5.3:1 on Mist.'),
      ('Shallows',C['shallows'],'lake-300','Brand on dark: the reflection, links, primary buttons. 10.3:1 on Abyss.'),
      ('Foam',FOAM,'foam','Text and the standing L on dark grounds. 16.2:1 on Abyss.'),
      ('Mist',C['paper'],'stone-50','Light ground. Docs pages, light README headers.'),
      ('Beacon',C['beacon'],'beacon-300','The harbour light. One highlight per view: a key phrase, a live cursor, a new badge.')]
core_html=''.join(f'<button class="core" data-copy="{h}" aria-label="Copy {n} {h}"><span class="chip" style="background:{h}"></span><span class="cn">{n}</span><code>{h}</code><code class="tok">{t}</code><span class="cd">{d}</span></button>' for n,h,t,d in core)

ev=[('proved','Proved','●','Checked by the Lean kernel against the named statement. Show the statement and the axiom set.'),
    ('trusted','Trusted','◐','Assumed and inventoried: FFI, platform glue, compiler. Never hidden, always listed.'),
    ('unknown','Unknown','○','Not established yet. Incomplete gates stay visible instead of disappearing.'),
    ('failed','Failed','✕','A gate ran and did not pass. Report it plainly with the output.')]
ev_html=''.join(f'<div class="ev ev-{k}"><span class="evp"><span class="evg" aria-hidden="true">{g}</span>{n}</span><p>{d}</p><code>--{k}</code></div>' for k,n,g,d in ev)

html=f'''<title>Lakeport Brand</title>
<meta name="claude:viewport-fit-sides" content="cover">
<link rel="preconnect" href="https://fonts.googleapis.com"><link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Geist:wght@300..800&family=Schibsted+Grotesk:ital,wght@0,400..800;1,400..800&family=JetBrains+Mono:wght@400..700&display=swap">
<style>
/* Layout: a single long scroll that starts underwater-dark and surfaces into the guide; every section is a numbered page of the brand standard. */
:root{{
  --abyss:{C['abyss']}; --deep:{C['deep']}; --lake:{C['lake']}; --shallows:{C['shallows']}; --foam:{FOAM}; --mist:{C['paper']}; --beacon:{C['beacon']};
  --bg:{C['paper']}; --surface:#FFFFFF; --surface2:{R['stone'][100]}; --fg:{R['stone'][900]}; --muted:{R['stone'][600]}; --line:{R['stone'][200]};
  --brand:{C['lake']}; --accent:{C['beaconInk']}; --mu:{C['deep']}; --mr:{C['lake']};
  --proved:{R['proved'][600]}; --proved-s:{R['proved'][50]}; --trusted:{R['trusted'][600]}; --trusted-s:{R['trusted'][50]};
  --unknown:{R['unknown'][600]}; --unknown-s:{R['unknown'][50]}; --failed:{R['failed'][600]}; --failed-s:{R['failed'][50]};
  --display:"Geist",ui-sans-serif,system-ui,sans-serif; --sans:"Schibsted Grotesk",ui-sans-serif,system-ui,sans-serif; --mono:"JetBrains Mono",ui-monospace,Menlo,monospace;
}}
@media (prefers-color-scheme:dark){{:root:not([data-theme="light"]){{color-scheme:dark;
  --bg:{C['abyss']}; --surface:{R['stone'][900]}; --surface2:{R['stone'][800]}; --fg:{FOAM}; --muted:{R['stone'][300]}; --line:{R['stone'][800]};
  --brand:{C['shallows']}; --accent:{C['beacon']}; --mu:{FOAM}; --mr:{C['shallows']};
  --proved:{R['proved'][300]}; --proved-s:{R['proved'][900]}; --trusted:{R['trusted'][300]}; --trusted-s:{R['trusted'][900]};
  --unknown:{R['unknown'][300]}; --unknown-s:{R['unknown'][900]}; --failed:{R['failed'][300]}; --failed-s:{R['failed'][900]};}}}}
:root[data-theme="dark"]{{color-scheme:dark;
  --bg:{C['abyss']}; --surface:{R['stone'][900]}; --surface2:{R['stone'][800]}; --fg:{FOAM}; --muted:{R['stone'][300]}; --line:{R['stone'][800]};
  --brand:{C['shallows']}; --accent:{C['beacon']}; --mu:{FOAM}; --mr:{C['shallows']};
  --proved:{R['proved'][300]}; --proved-s:{R['proved'][900]}; --trusted:{R['trusted'][300]}; --trusted-s:{R['trusted'][900]};
  --unknown:{R['unknown'][300]}; --unknown-s:{R['unknown'][900]}; --failed:{R['failed'][300]}; --failed-s:{R['failed'][900]};}}
*{{box-sizing:border-box}}
body{{background:var(--bg);color:var(--fg);font:16px/1.6 var(--sans);-webkit-font-smoothing:antialiased}}
.wrap{{max-width:1120px;margin:0 auto;padding-left:max(16px,env(safe-area-inset-left,0px));padding-right:max(16px,env(safe-area-inset-right,0px))}}
.mu{{fill:var(--mu)}} .mr{{fill:var(--mr)}}
code{{font-family:var(--mono);font-size:.8125em}}
h2{{font:600 clamp(2rem,4.6vw,3.2rem)/1.05 var(--display);letter-spacing:-.03em;margin:0;text-wrap:balance}}
h3{{font:600 1.5rem/1.2 var(--display);letter-spacing:-.02em;margin:0}}
.eyebrow{{font:600 .75rem var(--mono);letter-spacing:.1em;text-transform:uppercase;color:var(--brand)}}
.lede{{font-size:1.125rem;color:var(--muted);max-width:62ch;margin:0}}
section{{padding-block:clamp(56px,9vw,112px);border-top:1px solid var(--line)}}
.sh{{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1.2fr);gap:24px 56px;align-items:end;margin-bottom:48px}}
.sh>div{{display:grid;gap:14px}}
@media (max-width:800px){{.sh{{grid-template-columns:minmax(0,1fr)}}}}

/* ---------- hero: always underwater ---------- */
.hero{{background:radial-gradient(90% 60% at 30% 62%, {R['lake'][900]} 0%, {C['abyss']} 70%);color:{FOAM};position:relative;overflow:hidden}}
.hero .wrap{{padding-block:28px 64px}}
.hero nav{{display:flex;align-items:center;gap:16px;justify-content:space-between;font:500 .8125rem var(--mono);color:{R['stone'][300]}}}
.hero nav .lk{{height:44px;width:auto}} .hero .mu{{fill:{FOAM}}} .hero .mr{{fill:{C['shallows']}}}
.stage{{display:grid;grid-template-columns:minmax(0,1.1fr) minmax(0,1fr);gap:24px 48px;align-items:center;margin-top:40px}}
@media (max-width:820px){{.stage{{grid-template-columns:minmax(0,1fr)}}}}
.bigmark{{width:100%;max-width:440px;height:auto;display:block;cursor:crosshair;touch-action:none}}
.hero h1{{font:600 clamp(2.6rem,5.8vw,4.6rem)/1 var(--display);letter-spacing:-.04em;margin:0;text-wrap:balance}}
.hero h1 em{{font-style:normal;color:{C['shallows']}}}
.hero h1 .tt{{display:inline-block;height:.7em;width:auto;vertical-align:-.02em;margin-left:.08em}} .hero h1 .tt path{{fill:{C['beacon']}}}
.hero p{{color:{R['stone'][200]};font-size:1.125rem;max-width:44ch;margin:24px 0 0}}
.hero .meta{{display:flex;flex-wrap:wrap;gap:8px 20px;margin-top:28px;font:.75rem var(--mono);color:{R['lake'][300]};letter-spacing:.06em;text-transform:uppercase}}
.hint{{font:.75rem var(--mono);color:{R['stone'][400]};margin-top:10px}}

/* ---------- mark construction ---------- */
.cons{{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:20px}}
@media (max-width:760px){{.cons{{grid-template-columns:minmax(0,1fr)}}}}
.panel{{background:var(--surface);border:1px solid var(--line);border-radius:14px;padding:20px;min-width:0}}
.panel svg{{width:100%;height:auto;display:block}}
.panel figcaption{{font-size:.875rem;color:var(--muted);margin-top:12px}}
.gridl{{stroke:var(--line);stroke-width:.12}} .ann{{font:2.1px var(--mono);fill:var(--muted)}} .annl{{stroke:var(--accent);stroke-width:.18}} .annd{{fill:var(--accent)}}
.sqo{{fill:none;stroke:var(--accent);stroke-width:.25;stroke-dasharray:.8 .8}}

/* ---------- lockups ---------- */
.locks{{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:16px}}
.lock{{border-radius:14px;min-height:200px;display:grid;place-items:center;padding:28px;position:relative;min-width:0}}
.lock .cap{{position:absolute;left:14px;bottom:10px;font:.6875rem var(--mono);letter-spacing:.04em;opacity:.7}}
.lock svg{{max-width:100%;height:auto}} .lock .lt{{width:100%;max-width:420px}}
.l-light{{background:{C['paper']};color:{R['stone'][900]};border:1px solid {R['stone'][200]}}} .l-light .mu{{fill:{C['deep']}}} .l-light .mr{{fill:{C['lake']}}}
.l-dark{{background:{C['abyss']};color:{FOAM};box-shadow:inset 0 0 0 1px {R['stone'][800]}}} .l-dark .mu{{fill:{FOAM}}} .l-dark .mr{{fill:{C['shallows']}}}
.l-lake{{background:{C['lake']};color:#fff}} .l-lake .mu,.l-lake .mr{{fill:#fff}}
.l-beacon{{background:{C['beacon']};color:{C['abyss']}}} .l-beacon .mu,.l-beacon .mr{{fill:{C['abyss']}}}
.span4{{grid-column:span 4}} .span2{{grid-column:span 2}} .span3{{grid-column:span 3}}
@media (max-width:760px){{.locks{{grid-template-columns:minmax(0,1fr)}} .span4,.span2,.span3{{grid-column:auto}}}}
.rules{{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:16px;margin-top:16px}}
@media (max-width:760px){{.rules{{grid-template-columns:repeat(2,minmax(0,1fr))}}}}
.dont{{background:var(--surface);border:1px solid var(--line);border-radius:12px;padding:14px;min-width:0}}
.dont svg{{width:72px;height:72px;display:block;margin:6px auto 10px}}
.dont p{{font-size:.8125rem;margin:0;color:var(--muted)}} .dont b{{color:var(--failed);font:600 .6875rem var(--mono);letter-spacing:.08em;text-transform:uppercase;display:block;margin-bottom:2px}}
.specs{{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:16px;margin-top:16px}}
@media (max-width:760px){{.specs{{grid-template-columns:minmax(0,1fr)}}}}
.spec{{border-top:2px solid var(--fg);padding-top:12px}} .spec h4{{margin:0 0 6px;font:600 .9375rem var(--sans)}} .spec p{{margin:0;font-size:.875rem;color:var(--muted)}}

/* ---------- color ---------- */
.cores{{display:grid;grid-template-columns:repeat(auto-fill,minmax(200px,1fr));gap:12px}}
.core{{all:unset;cursor:pointer;display:grid;grid-template-columns:auto minmax(0,1fr);gap:2px 12px;align-items:center;padding:12px;border-radius:12px;border:1px solid var(--line);background:var(--surface);min-width:0}}
.core:focus-visible,.rc:focus-visible{{outline:2px solid var(--brand);outline-offset:2px}}
.core .chip{{grid-row:span 3;width:44px;height:44px;border-radius:10px;box-shadow:inset 0 0 0 1px color-mix(in srgb,var(--fg) 22%,transparent)}}
.core .cn{{font-weight:600}} .core code{{color:var(--muted)}} .core .tok{{grid-column:2;font-size:.6875rem}}
.core .cd{{grid-column:1/-1;grid-row:4;font-size:.8125rem;color:var(--muted);margin-top:6px;line-height:1.45}}
.ramps{{display:grid;gap:10px;margin-top:28px}}
.ramp{{display:grid;grid-template-columns:150px minmax(0,1fr);gap:12px;align-items:center}}
@media (max-width:640px){{.ramp{{grid-template-columns:minmax(0,1fr)}}}}
.rl{{display:grid}} .rl code{{color:var(--muted);font-size:.6875rem}}
.rcs{{display:grid;grid-template-columns:repeat(11,minmax(0,1fr));border-radius:10px;overflow:hidden}}
.rc{{all:unset;cursor:pointer;height:54px;padding:6px;display:flex;flex-direction:column;justify-content:space-between;font:.625rem var(--mono);min-width:0;overflow:hidden}}
.rc code{{font-size:.5625rem;opacity:.8;white-space:nowrap}}
@media (max-width:640px){{.rc code{{display:none}}}}
.evs{{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:12px;margin-top:28px}}
@media (max-width:860px){{.evs{{grid-template-columns:repeat(2,minmax(0,1fr))}}}} @media (max-width:480px){{.evs{{grid-template-columns:minmax(0,1fr)}}}}
.ev{{border-radius:12px;padding:16px;display:grid;gap:8px;align-content:start;min-width:0}}
.ev p{{margin:0;font-size:.8125rem;line-height:1.5}} .ev code{{font-size:.6875rem;opacity:.75}}
.evp{{display:inline-flex;align-items:center;gap:6px;font:600 .8125rem var(--mono);justify-self:start;padding:3px 10px 3px 8px;border-radius:99px;border:1px solid currentColor}}
.ev-proved{{background:var(--proved-s);color:var(--proved)}} .ev-trusted{{background:var(--trusted-s);color:var(--trusted)}}
.ev-unknown{{background:var(--unknown-s);color:var(--unknown)}} .ev-failed{{background:var(--failed-s);color:var(--failed)}}
.ev-unknown .evp{{border-style:dashed}}
.toast{{position:fixed;left:50%;bottom:calc(20px + env(safe-area-inset-bottom,0px));transform:translateX(-50%);background:var(--fg);color:var(--bg);font:.8125rem var(--mono);padding:8px 14px;border-radius:8px;opacity:0;transition:opacity .2s;pointer-events:none}}
.toast.on{{opacity:1}}

/* ---------- type ---------- */
.typ{{display:grid;grid-template-columns:minmax(0,1.3fr) minmax(0,1fr);gap:20px}}
@media (max-width:860px){{.typ{{grid-template-columns:minmax(0,1fr)}}}}
.face{{background:var(--surface);border:1px solid var(--line);border-radius:14px;padding:24px;min-width:0;display:grid;gap:10px;align-content:start}}
.face .role{{display:flex;justify-content:space-between;gap:12px;font:.75rem var(--mono);color:var(--muted);flex-wrap:wrap}}
.f-disp{{font:600 clamp(2.8rem,6.5vw,4.8rem)/1 var(--display);letter-spacing:-.04em}} .f-disp i{{font-style:normal;color:var(--brand)}}
.f-sans{{font:600 2.4rem/1.1 var(--sans);letter-spacing:-.02em}}
.f-body{{font-size:1rem;color:var(--fg);max-width:60ch;margin:0}}
.codeblk{{background:{C['abyss']};color:{R['stone'][100]};border-radius:12px;padding:18px 20px 0;font:13.5px/1.7 var(--mono);overflow-x:auto;min-width:0}}
.codeblk pre{{margin:0;font:inherit}}
.k{{color:{R['trusted'][300]}}} .t{{color:{R['lake'][300]}}} .c{{color:{R['stone'][400]};font-style:italic}} .s{{color:{R['beacon'][300]}}} .tac{{color:{R['proved'][300]}}}
.wl{{margin:14px -20px 0;border-top:1px solid {R['lake'][700]};padding:10px 20px 12px;display:flex;gap:16px;flex-wrap:wrap;font-size:12px;background:linear-gradient({R['lake'][950]},{C['abyss']})}}
.wl .p{{color:{R['proved'][300]}}} .wl .tr{{color:{R['trusted'][300]}}} .wl .u{{color:{R['unknown'][300]}}}
.scale{{display:grid;gap:6px;margin-top:20px}}
.scale div{{display:grid;grid-template-columns:72px minmax(0,1fr);gap:16px;align-items:baseline;border-bottom:1px solid var(--line);padding-bottom:6px;min-width:0}}
.scale code{{color:var(--muted);font-size:.6875rem}} .scale span{{font-family:var(--display);font-weight:600;letter-spacing:-.03em;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}}

/* ---------- waterline ---------- */
.reflect{{background:radial-gradient(80% 90% at 50% 100%, {R['lake'][900]}, {C['abyss']} 70%);border-radius:18px;padding:clamp(24px,5vw,56px) clamp(16px,4vw,48px) 12px;color:{FOAM};overflow:hidden;position:relative}}
.reflect label{{font:.75rem var(--mono);color:{R['stone'][300]};display:block;margin-bottom:8px}}
.reflect input{{width:100%;max-width:420px;background:rgba(255,255,255,.06);border:1px solid {R['stone'][700]};color:{FOAM};font:1rem var(--sans);padding:10px 12px;border-radius:8px}}
.reflect input:focus-visible{{outline:2px solid {C['shallows']};outline-offset:2px}}
.rtxt{{font:500 clamp(2.4rem,7.4vw,5.6rem)/1.08 var(--display);letter-spacing:-.035em;margin-top:32px;white-space:nowrap;overflow:hidden;text-overflow:clip;padding-bottom:.02em}}
.rline{{height:1px;background:linear-gradient(90deg,transparent,{C['shallows']} 15%,{C['shallows']} 85%,transparent);opacity:.7}}
.rref{{font:500 clamp(2.4rem,7.4vw,5.6rem)/1.08 var(--display);letter-spacing:-.035em;white-space:nowrap;overflow:hidden;color:{C['shallows']};transform:translateY(.92em) scaleY(-.85);transform-origin:top;opacity:.6;margin-top:.12em;
  -webkit-mask-image:linear-gradient(to top,#000 0 30%,transparent 30% 37%,rgba(0,0,0,.75) 37% 55%,transparent 55% 62%,rgba(0,0,0,.5) 62% 73%,transparent 73% 80%,rgba(0,0,0,.3) 80% 87%,transparent 87% 93%,rgba(0,0,0,.15) 93% 97%,transparent 97%);mask-image:linear-gradient(to top,#000 0 30%,transparent 30% 37%,rgba(0,0,0,.75) 37% 55%,transparent 55% 62%,rgba(0,0,0,.5) 62% 73%,transparent 73% 80%,rgba(0,0,0,.3) 80% 87%,transparent 87% 93%,rgba(0,0,0,.15) 93% 97%,transparent 97%);filter:url(#ripple-html);height:1.08em;margin-bottom:-.1em}}
.rref span{{display:block}}
.princ{{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:16px;margin-top:20px}}
@media (max-width:760px){{.princ{{grid-template-columns:minmax(0,1fr)}}}}

/* ---------- voice ---------- */
.voice{{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:16px}}
@media (max-width:760px){{.voice{{grid-template-columns:minmax(0,1fr)}}}}
.vcard{{background:var(--surface);border:1px solid var(--line);border-radius:14px;padding:20px;display:grid;gap:12px;align-content:start;min-width:0}}
.vcard h4{{margin:0;font:600 1rem var(--sans)}}
.pair{{display:grid;gap:6px;font-size:.9375rem}}
.pair .y,.pair .n{{display:grid;grid-template-columns:52px minmax(0,1fr);gap:8px}}
.pair .y b{{color:var(--proved);font:600 .6875rem/1.9 var(--mono)}} .pair .n b{{color:var(--failed);font:600 .6875rem/1.9 var(--mono)}} .pair .n span{{color:var(--muted);text-decoration:line-through;text-decoration-color:color-mix(in srgb,var(--failed) 60%,transparent)}}
.tags{{display:grid;gap:10px}}
.tagline{{font:600 1.6rem/1.15 var(--display);letter-spacing:-.03em}} .tagline small{{display:block;font:.75rem var(--mono);color:var(--muted);letter-spacing:0;margin-top:4px}}

/* ---------- applications ---------- */
.apps{{display:grid;grid-template-columns:repeat(12,minmax(0,1fr));gap:16px}}
.apps>*{{min-width:0}}
.a-og{{grid-column:span 8}} .a-icon{{grid-column:span 4;align-self:start}} .a-tab{{grid-column:span 6}} .a-gh{{grid-column:span 6}}
@media (max-width:860px){{.apps>*{{grid-column:1/-1}}}}
.a-og img{{width:100%;height:auto;border-radius:12px;display:block;box-shadow:0 1px 0 var(--line)}}
.a-icon .row{{display:flex;gap:14px;align-items:end;flex-wrap:wrap}}
.a-icon svg{{display:block;flex:none}} .a-icon .s128{{width:128px;height:128px}} .a-icon .s64{{width:64px;height:64px}} .a-icon .s32{{width:32px;height:32px}}
.browser{{background:var(--surface2);border-radius:12px 12px 0 0;padding:10px 10px 0;border:1px solid var(--line)}}
.tabs{{display:flex;gap:4px}}
.tab{{display:flex;align-items:center;gap:8px;background:var(--surface);border-radius:8px 8px 0 0;padding:8px 12px;font-size:.8125rem;min-width:0}} .tab.dim{{background:transparent;color:var(--muted)}}
.tab svg{{width:16px;height:16px;flex:none}}
.urlbar{{background:var(--surface);border:1px solid var(--line);border-top:0;border-radius:0 0 12px 12px;padding:10px 14px;font:.8125rem var(--mono);color:var(--muted)}}
.urlbar b{{color:var(--fg);font-weight:500}}
.ghmock{{border:1px solid var(--line);border-radius:12px;overflow:hidden;background:var(--surface)}}
.ghmock .bar{{padding:10px 14px;border-bottom:1px solid var(--line);font:.8125rem var(--mono);color:var(--muted)}}
.ghmock .bd{{padding:22px}} .ghmock .lt{{height:64px;width:auto;display:block}} .ghmock p{{margin:12px 0 0;font-size:.9375rem;color:var(--muted)}}
.badges{{display:flex;gap:6px;flex-wrap:wrap;margin-top:12px}}
.badge{{font:600 .6875rem var(--mono);border-radius:4px;overflow:hidden;display:inline-flex}} .badge span{{padding:3px 7px;background:{R['stone'][700]};color:#fff}} .badge span+span{{background:{C['lake']}}}
.cap2{{font:.75rem var(--mono);color:var(--muted);margin-top:10px}}

/* ---------- files ---------- */
.files{{width:100%;border-collapse:collapse;font-size:.875rem}}
.files td{{padding:10px 8px;border-bottom:1px solid var(--line);vertical-align:top}}
.files td:first-child{{font-family:var(--mono);font-size:.8125rem;white-space:nowrap;color:var(--brand)}}
.tablewrap{{overflow-x:auto}}
footer{{padding-block:48px 64px;border-top:1px solid var(--line);color:var(--muted);font-size:.875rem;display:flex;gap:16px;justify-content:space-between;flex-wrap:wrap;align-items:center}}
footer .lk{{height:36px;width:auto}}
@media (prefers-reduced-motion:reduce){{*{{transition:none!important;animation:none!important}}}}
</style>

<svg width="0" height="0" style="position:absolute" aria-hidden="true"><symbol id="appicon" viewBox="0 0 1024 1024">{icon_svg}</symbol>
  <filter id="ripple-html" x="-5%" y="-20%" width="110%" height="140%"><feTurbulence id="rt2" type="fractalNoise" baseFrequency="0.004 0.06" numOctaves="1" seed="3"/><feDisplacementMap in="SourceGraphic" scale="5" xChannelSelector="R" yChannelSelector="G"/></filter>
</svg>

<header class="hero">
 <div class="wrap">
  <nav>{lockup()}<span>Brand standard · v1 · lakeport.dev</span></nav>
  <div class="stage">
   <div>
    <svg class="bigmark" id="bigmark" viewBox="0 0 64 64" role="img" aria-label="The Lakeport mark: an L standing on a waterline above its rippling reflection">
     <defs>
      <filter id="ripple" x="-30%" y="0" width="160%" height="110%" filterUnits="objectBoundingBox"><feTurbulence id="rt" type="fractalNoise" baseFrequency="0.02 0.5" numOctaves="1" seed="5"/><feDisplacementMap id="rd" in="SourceGraphic" scale="1.4" xChannelSelector="R" yChannelSelector="G"/></filter>
      <linearGradient id="hzn" x1="0" x2="1"><stop offset="0" stop-color="{C['shallows']}" stop-opacity="0"/><stop offset=".5" stop-color="{C['shallows']}" stop-opacity=".9"/><stop offset="1" stop-color="{C['shallows']}" stop-opacity="0"/></linearGradient>
      <linearGradient id="rfade" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{C['shallows']}"/><stop offset="1" stop-color="{R['lake'][500]}"/></linearGradient>
     </defs>
     <rect x="0" y="31.85" width="64" height=".3" fill="url(#hzn)"/>
     <path d="{UP}" fill="{FOAM}"/>
     <g filter="url(#ripple)"><path d="{REFL}" fill="url(#rfade)"/></g>
    </svg>
    <div class="hint">Move across the water.</div>
   </div>
   <div>
    <div class="eyebrow" style="color:{C['shallows']}">The Lakeport mark</div>
    <h1 style="margin-top:14px">An L on the lake,<br><em>and its reflection.</em></h1>
    <p>Lean's L stands on the waterline. Below it lies the same shape, rounded by the water and breaking into ripples as it deepens. What you write stands above the line. What was checked lies beneath it.</p>
    <div class="meta"><span>Lean 4</span><span>Wasm</span><span>iOS</span><span>Android</span><span>Desktop</span></div>
   </div>
  </div>
 </div>
</header>

<main class="wrap">
<section style="border-top:0">
 <div class="sh"><div><span class="eyebrow">01 · Mark</span><h2>Built on a <span style="white-space:nowrap">64-unit</span> grid.</h2></div>
  <p class="lede">The mark lives on a 2.25-unit grid. The L and its reflection each fill a 12-unit square, every stroke is 3.5 units, and one unit of open water runs between them. Free ends are half-circles; where a shape meets the water its left edge is cut square. Only the fading dots under the reflection are free of the grid. Curves are cubic Béziers, so the mark renders on every Lakeport target, native renderers included.</p></div>
 <div class="cons">
  <figure class="panel" style="margin:0">
   <svg viewBox="0 0 100 64" role="img" aria-label="Construction grid of the mark with annotations">
    <g>{''.join(f'<line class="gridl" x1="{X0+i*LM.U:.3f}" y1="{MY0:.3f}" x2="{X0+i*LM.U:.3f}" y2="{MY1:.3f}"/>' for i in range(13))}{''.join(f'<line class="gridl" x1="{X0:.3f}" y1="{MY0+j*LM.U:.3f}" x2="{XR:.3f}" y2="{MY0+j*LM.U:.3f}"/>' for j in range(26))}</g>
    {mark()}
    <line class="annl" x1="26.4" y1="14" x2="62" y2="14"/><circle class="annd" cx="26.4" cy="14" r=".6"/><text class="ann" x="63.5" y="14.7">L · 3.5u stem and foot</text>
    <line class="annl" x1="45.5" y1="32" x2="98" y2="32" stroke-dasharray=".6 .6"/><text class="ann" x="63.5" y="30.6">waterline · 1u of water</text>
    <line class="annl" x1="45.5" y1="37.06" x2="62" y2="37.06"/><circle class="annd" cx="45.5" cy="37.06" r=".6"/><text class="ann" x="63.5" y="37.76">reflection · half-circle end</text>
    <line class="annl" x1="26.4" y1="50" x2="62" y2="50"/><circle class="annd" cx="26.4" cy="50" r=".6"/><text class="ann" x="63.5" y="50.7">fading dots · off the grid</text>
   </svg>
   <figcaption>Upper path <code>{UP}</code>. The full geometry ships in <code>brand/tokens/lakeport-tokens.json</code>.</figcaption>
  </figure>
  <figure class="panel" style="margin:0">
   <svg viewBox="0 0 100 64" role="img" aria-label="The mark with its two 27-unit squares outlined">
    <g transform="translate(18 0)">{mark()}
    <rect class="sqo" x="18.5" y="3.875" width="27" height="27"/><rect class="sqo" x="18.5" y="33.125" width="27" height="27"/>
    <text class="ann" x="48" y="18">12u × 12u</text><text class="ann" x="48" y="47.2">12u × 12u</text><text class="ann" x="48" y="32.7">1u water</text></g>
   </svg>
   <figcaption>Two equal squares, one above the water and one below. Every letter of the logotype is drawn in the same square, from the same parts.</figcaption>
  </figure>
 </div>
</section>

<section>
 <div class="sh"><div><span class="eyebrow">02 · Logo</span><h2>The mark spells its own name.</h2></div>
  <p class="lede">The logotype carries on from the mark: its L begins <i>Lake</i> and its reflection begins <i>Port</i>. Every letter fills the same 12-unit cell with the same 3.5-unit strokes and square 5-unit counters. The tops of P, o, r and t run along one band at the water, and the bottoms of L, a and e along another. Where space is tight and horizontal, such as a site nav or footer, use the mark beside a Geist SemiBold wordmark instead.</p></div>
 <div class="locks">
  <div class="lock l-light span4">{logotype()}<span class="cap">Primary · on Mist</span></div>
  <div class="lock l-dark span2"><svg viewBox="0 0 64 64" width="120">{mark()}</svg><span class="cap">Mark · on Abyss</span></div>
  <div class="lock l-dark span3">{logotype()}<span class="cap">Reverse · on Abyss</span></div>
  <div class="lock l-lake span2" style="grid-column:span 2">{lockup()}<span class="cap">Horizontal · tight spaces</span></div>
  <div class="lock l-beacon span1" style="grid-column:span 1"><svg viewBox="0 0 64 64" width="64">{mark()}</svg><span class="cap">Mono</span></div>
 </div>
 <div class="specs">
  <div class="spec"><h4>Clear space</h4><p>Keep one stroke (3.5 grid units) clear on every side of the mark or logotype. Nothing enters the water below the reflection.</p></div>
  <div class="spec"><h4>Minimum size</h4><p>Logotype: 56px tall on screen, 14mm in print. Below that, use the horizontal lockup or the mark alone. Below 24px, use the pixel-snapped favicon drawing.</p></div>
  <div class="spec"><h4>Two tones, fixed order</h4><p>Ink or Foam stands above; Lake or Shallows lies below. Single-colour versions keep the waterline gap and the ripples, so the reflection still reads.</p></div>
 </div>
 <div class="rules">
  <div class="dont"><svg viewBox="0 0 64 64"><g transform="translate(0 64) scale(1 -1)">{mark()}</g></svg><b>Don't</b><p>Flip it. The reflection never rises above the waterline.</p></div>
  <div class="dont"><svg viewBox="0 0 64 64">{mark('mr','mu')}</svg><b>Don't</b><p>Swap the tones. The standing L is always the stronger colour.</p></div>
  <div class="dont"><svg viewBox="0 0 64 64"><g transform="translate(32 32) scale(1.35 .75) translate(-32 -32)">{mark()}</g></svg><b>Don't</b><p>Stretch or redraw it. Scale it as a whole.</p></div>
  <div class="dont"><svg viewBox="0 0 64 64"><path class="mu" d="{UP}"/><g transform="translate(0 8)"><path class="mr" d="{REFL}"/></g></svg><b>Don't</b><p>Drop the reflection away from the line. The two halves always touch the water.</p></div>
 </div>
</section>

<section>
 <div class="sh"><div><span class="eyebrow">03 · Colour</span><h2>From the shore to deep water.</h2></div>
  <p class="lede">The neutral ramp starts as pale stone at the shore and turns teal as it deepens. Lake is the only brand hue. Beacon, the harbour light, is used once per view at most. Select any swatch to copy its value.</p></div>
 <div class="cores">{core_html}</div>
 <div class="ramps">{swatch_ramp('stone','Stone')}{swatch_ramp('lake','Lake')}{swatch_ramp('beacon','Beacon')}</div>
 <div class="sh" style="margin:72px 0 0"><div><span class="eyebrow">Evidence colours</span><h3 style="font-size:2rem">Four states, each with a shape and a word.</h3></div>
  <p class="lede">Lakeport reports what was actually checked. These colours belong to evidence and never decorate anything else. Colour never carries a status alone; the glyph and the word go with it.</p></div>
 <div class="evs">{ev_html}</div>
 <div class="ramps">{swatch_ramp('proved','Proved')}{swatch_ramp('trusted','Trusted')}{swatch_ramp('unknown','Unknown')}{swatch_ramp('failed','Failed')}</div>
</section>

<section>
 <div class="sh"><div><span class="eyebrow">04 · Type</span><h2>Set like a proof, read like a manual.</h2></div>
  <p class="lede">Geist sets headings and the horizontal wordmark: a precise, neutral grotesque that holds together at display sizes. Schibsted Grotesk, warmer and more open, does the long reading in the interface and the docs. JetBrains Mono sets Lean, with JuliaMono filling in the rarer symbols such as <code>⦃ ⦄</code> and <code>⟹</code>. All four are under the SIL Open Font License.</p></div>
 <div class="typ">
  <div class="face"><div class="role"><span>Display · Geist 500–700</span><span>headings, wordmark, pull quotes</span></div>
   <div class="f-disp">Check it <i>before</i> it ships.</div>
   <div class="scale">
    <div><code>6xl 76px</code><span style="font-size:3rem;font-weight:700">Lakeport</span></div>
    <div><code>4xl 39px</code><span style="font-size:2.2rem">Contracts at the edge</span></div>
    <div><code>2xl 25px</code><span style="font-size:1.5rem">Release the frontend first</span></div>
   </div>
  </div>
  <div class="face"><div class="role"><span>Text · Schibsted Grotesk 400–700</span><span>UI, body, docs</span></div>
   <div class="f-sans">Getting started</div>
   <p class="f-body">A contract says what may happen at the edge of your app. You write it once, as a union of versioned cases, and compile both sides of the wire against it. When the backend changes, the frontend learns about it first.</p>
   <div class="role" style="margin-top:8px"><span>Code · JetBrains Mono + JuliaMono</span><span>Lean, CLI, tokens</span></div>
   <div class="codeblk"><pre><span class="k">theorem</span> <span class="t">step_preserves</span> (s : <span class="t">Wallet</span>) (e : <span class="t">Event</span>)
    (h : s.<span class="t">Valid</span>) : (s.step e).<span class="t">Valid</span> := <span class="k">by</span>
  <span class="tac">cases</span> e <span class="k">&lt;;&gt;</span> <span class="tac">simp_all</span> [<span class="s">Wallet.step</span>, <span class="s">Wallet.Valid</span>]
<span class="c">-- ⊢ ∀ e, s.Valid → (s.step e).Valid</span></pre>
    <div class="wl"><span class="p">● proved · step_preserves</span><span class="tr">◐ trusted · Lean core axioms</span><span class="u">○ unknown · iOS runtime</span></div></div>
  </div>
 </div>
</section>

<section>
 <div class="sh"><div><span class="eyebrow">05 · The waterline</span><h2>Our one signature device.</h2></div>
  <p class="lede">Anything can stand on the waterline: a headline, a code sample, a screenshot of an app. Above the line is what someone wrote. Below it, the reflection holds what was checked about it. Use the device once per page, at the moment that matters most. Try it.</p></div>
 <div class="reflect">
  <label for="rin">Type a phrase to set it on the water</label>
  <input id="rin" type="text" value="Release the frontend first." maxlength="48" autocomplete="off">
  <div class="rtxt" id="rtxt">Release the frontend first.</div>
  <div class="rline"></div>
  <div class="rref" aria-hidden="true"><span id="rref">Release the frontend first.</span></div>
 </div>
 <div class="princ">
  <div class="spec"><h4>On the homepage</h4><p>The hero headline stands on the waterline. Its reflection resolves into the theorem that backs it, with its evidence status.</p></div>
  <div class="spec"><h4>In the docs</h4><p>Every Lean sample ends at a waterline footer listing what was proved, what is trusted and what is still unknown.</p></div>
  <div class="spec"><h4>In repos and talks</h4><p>Section breaks are a single Shallows hairline. End of a chapter or a release note: the tombstone <code>∎</code>.</p></div>
 </div>
</section>

<section>
 <div class="sh"><div><span class="eyebrow">06 · Voice</span><h2>Claim exactly what was checked.</h2></div>
  <p class="lede">We write like the best documentation from before 2020: second person, present tense, an example before the abstraction. We are precise about evidence because that precision is the product.</p></div>
 <div class="voice">
  <div class="vcard"><h4>Taglines</h4><div class="tags">
   <div class="tagline">Apps your agents can prove.<small>primary · homepage, social cards</small></div>
   <div class="tagline">Check it before it ships.<small>docs, CLI banner, talks</small></div>
   <div class="tagline">Write it in Lean. Run it everywhere.<small>platform pages, once support gates pass</small></div>
  </div></div>
  <div class="vcard"><h4>Say it this way</h4>
   <div class="pair"><div class="y"><b>DO</b><span>The balance invariant is proved for every event in the wallet model.</span></div><div class="n"><b>DON'T</b><span>Lakeport apps can't have bugs.</span></div></div>
   <div class="pair"><div class="y"><b>DO</b><span>Android: runtime probe executed in the emulator. Framework support is not yet claimed.</span></div><div class="n"><b>DON'T</b><span>Runs on every platform today.</span></div></div>
   <div class="pair"><div class="y"><b>DO</b><span>Release the frontend first, then let the backend advertise the new capability.</span></div><div class="n"><b>DON'T</b><span>Just deploy and it works.</span></div></div>
  </div>
 </div>
</section>

<section>
 <div class="sh"><div><span class="eyebrow">07 · In use</span><h2>Site, repos, devices.</h2></div>
  <p class="lede">The same three colours and one device carry from a 16-pixel favicon to the social card that appears when someone shares lakeport.dev.</p></div>
 <div class="apps">
  <div class="a-og"><img alt="Lakeport social card: Apps your agents can prove, reflected in water" src="data:image/png;base64,{og}"><div class="cap2">social/og-default.png · 1200×630</div></div>
  <div class="a-icon panel"><div class="row">
    <svg class="s128" viewBox="0 0 1024 1024" role="img" aria-label="App icon, 128 pixels"><use href="#appicon"/></svg>
    <svg class="s64" viewBox="0 0 1024 1024" role="img" aria-label="App icon, 64 pixels"><use href="#appicon"/></svg>
    <svg class="s32" viewBox="0 0 1024 1024" role="img" aria-label="App icon, 32 pixels"><use href="#appicon"/></svg></div>
    <div class="cap2">icon/app-icon.svg · horizon glow on the waterline</div></div>
  <div class="a-tab"><div class="browser"><div class="tabs"><div class="tab"><svg viewBox="0 0 16 16"><path class="mu" d="{FAV_UP}"/><path class="mr" d="{FAV_REFL}"/><path class="mr" opacity=".55" d="{FAV_TAIL}"/></svg>Lakeport · Getting started</div><div class="tab dim">Reservoir</div></div></div>
    <div class="urlbar"><b>lakeport.dev</b>/docs/getting-started</div><div class="cap2">icon/favicon.svg · a separate pixel-snapped drawing that follows the system theme</div></div>
  <div class="a-gh"><div class="ghmock"><div class="bar">lakeport / lakeport · README.md</div><div class="bd">{logotype()}<p>The Lean 4 app framework. Views, state and business rules with machine-checked guarantees.</p>
    <div class="badges"><span class="badge"><span>lean</span><span>4.35</span></span><span class="badge"><span>web</span><span>wasm</span></span><span class="badge"><span>proofs</span><span>kernel-checked</span></span></div></div></div>
    <div class="cap2">logo/lakeport-logo-adaptive.svg follows GitHub's light and dark themes</div></div>
 </div>
</section>

<section>
 <div class="sh"><div><span class="eyebrow">08 · Files</span><h2>Everything is in <code style="font-size:.7em">brand/</code>.</h2></div>
  <p class="lede">All marks are generated from one script, so geometry, colour and outlines cannot drift apart. Change the source, rerun it, commit the output.</p></div>
 <div class="tablewrap"><table class="files"><tbody>
  <tr><td>logo/</td><td>Mark, Lake / Port logotype (primary), horizontal lockup and Geist wordmark, each in primary, reverse, mono and adaptive SVG. PNG renders in <code>png/</code>.</td></tr>
  <tr><td>icon/</td><td><code>favicon.svg</code> (adaptive), <code>favicon.ico</code>, 16/32/48 PNG, <code>apple-touch-icon.png</code>, 192/512 and maskable PWA icons, <code>app-icon.svg</code>.</td></tr>
  <tr><td>social/</td><td>Open Graph card, GitHub social preview, organisation avatar.</td></tr>
  <tr><td>tokens/lakeport.css</td><td>@font-face, all ramps, semantic light and dark tokens, evidence colours, type scale, Lean syntax colours.</td></tr>
  <tr><td>tokens/lakeport-tokens.json</td><td>The same values plus mark geometry, for native apps and tools.</td></tr>
  <tr><td>fonts/</td><td>Variable WOFF2 for Geist, Schibsted Grotesk and JetBrains Mono; a math-only JuliaMono subset; licences.</td></tr>
  <tr><td>tools/</td><td>The generator: the grid geometry (lpmark.py, exact Bézier booleans), OKLCH ramps, wordmark outlining with HarfBuzz, SVG and PNG export.</td></tr>
 </tbody></table></div>
</section>
<footer>{lockup()}<span>Lakeport brand standard, version 1 · November 2026</span></footer>
</main>
<div class="toast" id="toast" role="status" aria-live="polite"></div>

<script>
(()=>{{
 const reduce=matchMedia('(prefers-reduced-motion: reduce)').matches;
 // hero: ambient ripple, stronger where the pointer stirs the water
 const rt=document.getElementById('rt'), rd=document.getElementById('rd'), rt2=document.getElementById('rt2');
 const mk=document.getElementById('bigmark');
 let stir=0, t0=performance.now();
 const kick=()=>{{stir=Math.min(1,stir+.05)}};
 mk.addEventListener('pointermove',kick); mk.addEventListener("pointerdown",()=>{{stir=Math.min(1,stir+.3)}});
 function frame(now){{
   const t=(now-t0)/1000;
   stir*=.975;
   const fx=.02+.006*Math.sin(t*.7), fy=.5+.12*Math.sin(t*1.3)+stir*.12;
   rt.setAttribute('baseFrequency',fx.toFixed(4)+' '+fy.toFixed(4));
   rd.setAttribute('scale',(1.2+stir*1.1).toFixed(2));
   rt2.setAttribute('baseFrequency',(.004+.0015*Math.sin(t*.6)).toFixed(4)+' '+(.06+.015*Math.sin(t*1.1)).toFixed(4));
   requestAnimationFrame(frame);
 }}
 if(!reduce) requestAnimationFrame(frame);
 // waterline tester
 const rin=document.getElementById('rin'), rtxt=document.getElementById('rtxt'), rref=document.getElementById('rref');
 rin.addEventListener('input',()=>{{const v=rin.value||' ';rtxt.textContent=v;rref.textContent=v}});
 // copy swatches
 const toast=document.getElementById('toast'); let tid;
 const show=m=>{{toast.textContent=m;toast.classList.add('on');clearTimeout(tid);tid=setTimeout(()=>toast.classList.remove('on'),1400)}};
 document.querySelectorAll('[data-copy]').forEach(b=>b.addEventListener('click',()=>{{
   const v=b.dataset.copy;
   (navigator.clipboard?navigator.clipboard.writeText(v):Promise.reject()).then(()=>show('Copied '+v)).catch(()=>show(v));
 }}));
}})();
</script>
'''
open(OUT,'w').write(html)
print(len(html))
