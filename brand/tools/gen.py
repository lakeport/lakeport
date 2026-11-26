"""Lakeport brand asset generator. Source of truth for geometry, colors and wordmark outlines.
Run: venv/bin/python gen.py <out-brand-dir>"""
import sys, os, json
from wm import shape_path, glyph_bounds
from colors import R, hexc, contrast
OUT=sys.argv[1]
def w(p,s):
    p=os.path.join(OUT,p); os.makedirs(os.path.dirname(p),exist_ok=True); open(p,'w').write(s)

# ---------------- palette ----------------
FOAM=hexc(.955,.022,185)
C=dict(abyss=R['stone'][950], deep=R['stone'][900], paper=R['stone'][50], foam=FOAM,
       lake=R['lake'][600], shallows=R['lake'][300], beacon=R['beacon'][300], beaconInk=R['beacon'][600])
INK=C['deep']
LIGHT=dict(up=INK, refl=C['lake'], text=INK)
DARK=dict(up=FOAM, refl=C['shallows'], text=FOAM)

# ---------------- mark geometry (Origami Vessel on a 64-unit canvas) ----------------
import lpmark as LM
X0, XR, X1 = LM.X0, LM.X1, LM.X1
MY0, MY1 = LM.Y0, LM.Y1
WL = LM.WL
UP = LM.UPPER_PATH
REFL = LM.REFL_PATH
FAV_UP = LM.FAV_UPPER
FAV_REFL = LM.FAV_REFL

def r2(v): return f"{v:.2f}".rstrip('0').rstrip('.')

def mark_g(up, refl, cls=None):
    if cls: return f'<path class="{cls[0]}" d="{UP}"/><path class="{cls[1]}" d="{REFL}"/>'
    return f'<path d="{UP}" fill="{up}"/><path d="{REFL}" fill="{refl}"/>'

def svg(vb, body, title='Lakeport', extra=''):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{vb}" role="img" aria-label="{title}"{extra}><title>{title}</title>{body}</svg>\n'

# ---------------- wordmark (Geist SemiBold) ----------------
WFONT='Geist[wght].ttf'
WLOC={'wght':600}
TRACK=-0.023
WREL=0.68                      # 'l' ascender = 68% of the 44u vessel height (~30u)
lh=-glyph_bounds('l',font=WFONT,loc=WLOC)[1]
WS=LM.HEIGHT*WREL/lh
# Optically center the wordmark against the vessel height (10..54, center 32)
_, _, _wb_probe = shape_path('lakeport',font=WFONT,loc=WLOC,size=WS,x=0,y=0,track=TRACK)
W_BASE = (MY0 + MY1) / 2.0 - (_wb_probe[1] + _wb_probe[3]) / 2.0 + 0.8
WX = XR + 14.0
WD, WADV, WB = shape_path('lakeport',font=WFONT,loc=WLOC,size=WS,x=WX,y=W_BASE,track=TRACK)
wm_x0, wm_y0, wm_x1, wm_y1 = WB
WD0, _, WB0 = shape_path('lakeport',font=WFONT,loc=WLOC,size=WS,x=0,y=W_BASE,track=TRACK)

LOGO_W = wm_x1 - X0
LOGO_H = MY1 - MY0
HVB = f"{r2(X0)} {r2(MY0)} {LOGO_W:.2f} {LOGO_H:.2f}"
LOGO_VB = HVB

def lockup_h(theme, mono=False):
    if mono:
        body = f'<g fill="currentColor"><path d="{UP}"/><path d="{REFL}"/><path d="{WD}"/></g>'
    else:
        body = mark_g(theme['up'], theme['refl']) + f'<path d="{WD}" fill="{theme["text"]}"/>'
    return svg(HVB, body)

def wordmark(color):
    vb = f"{WB0[0]:.2f} {WB0[1]:.2f} {WB0[2]-WB0[0]:.2f} {WB0[3]-WB0[1]:.2f}"
    return svg(vb, f'<path d="{WD0}" fill="{color}"/>')

# ---------------- write logos ----------------
ADAPT=f'<style>.u{{fill:{LIGHT["up"]}}}.r{{fill:{LIGHT["refl"]}}}.t{{fill:{LIGHT["text"]}}}@media (prefers-color-scheme:dark){{.u{{fill:{DARK["up"]}}}.r{{fill:{DARK["refl"]}}}.t{{fill:{DARK["text"]}}}}}</style>'
w('logo/lakeport-mark.svg', svg("0 0 64 64", mark_g(LIGHT['up'],LIGHT['refl'])))
w('logo/lakeport-mark-reverse.svg', svg("0 0 64 64", mark_g(DARK['up'],DARK['refl'])))
w('logo/lakeport-mark-mono.svg', svg("0 0 64 64", f'<g fill="currentColor"><path d="{UP}"/><path d="{REFL}"/></g>'))
w('logo/lakeport-mark-adaptive.svg', svg("0 0 64 64", ADAPT+mark_g(None,None,('u','r'))))

# primary: Origami Vessel mark + Geist SemiBold wordmark
w('logo/lakeport-logo.svg', lockup_h(LIGHT))
w('logo/lakeport-logo-reverse.svg', lockup_h(DARK))
w('logo/lakeport-logo-mono.svg', lockup_h(None, mono=True))
w('logo/lakeport-logo-adaptive.svg', svg(HVB, ADAPT+mark_g(None,None,('u','r'))+f'<path class="t" d="{WD}"/>'))

# horizontal aliases (identical to primary, kept for compatibility)
w('logo/lakeport-logo-horizontal.svg', lockup_h(LIGHT))
w('logo/lakeport-logo-horizontal-reverse.svg', lockup_h(DARK))
w('logo/lakeport-logo-horizontal-mono.svg', lockup_h(None, mono=True))
w('logo/lakeport-logo-horizontal-adaptive.svg', svg(HVB, ADAPT+mark_g(None,None,('u','r'))+f'<path class="t" d="{WD}"/>'))

w('logo/lakeport-wordmark.svg', wordmark(INK))
w('logo/lakeport-wordmark-reverse.svg', wordmark(FOAM))

# ---------------- icons ----------------
w('icon/favicon.svg', svg("0 0 16 16", ADAPT+f'<path class="u" d="{FAV_UP}"/><path class="r" d="{FAV_REFL}"/>'))
w('icon/favicon-16-grid.svg', svg("0 0 16 16", f'<rect width="16" height="16" rx="3" fill="{C["abyss"]}"/><path d="{FAV_UP}" fill="{FOAM}"/><path d="{FAV_REFL}" fill="{C["shallows"]}"/>'))

def app_icon(rounded=True, size=1024):
    s = size / 64.0
    rx = f' rx="{0.2237*size:.1f}"' if rounded else ''
    k = 0.56 * 64.0 / LM.HEIGHT       # vessel height = 56% of tile
    mw = LM.WIDTH; mh = LM.HEIGHT
    tx = (size - mw * s * k) / 2.0 - X0 * s * k
    ty = (size - mh * s * k) / 2.0 - MY0 * s * k
    wl = ty + WL * s * k
    return svg(f"0 0 {size} {size}",
      f'<defs><linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{C["abyss"]}"/><stop offset="1" stop-color="{R["lake"][900]}"/></linearGradient>'
      f'<linearGradient id="lake" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{R["lake"][800]}"/><stop offset="1" stop-color="{C["abyss"]}"/></linearGradient>'
      f'<linearGradient id="rf" x1="0" x2="0" gradientUnits="userSpaceOnUse" y1="{WL}" y2="{MY1}"><stop offset="0" stop-color="{C["shallows"]}"/><stop offset="1" stop-color="{R["lake"][400]}"/></linearGradient>'
      f'<radialGradient id="glow"><stop offset="0" stop-color="{C["shallows"]}" stop-opacity=".22"/><stop offset="1" stop-color="{C["shallows"]}" stop-opacity="0"/></radialGradient>'
      f'<clipPath id="c"><rect width="{size}" height="{size}"{rx}/></clipPath></defs>'
      f'<g clip-path="url(#c)"><rect width="{size}" height="{wl:.1f}" fill="url(#sky)"/><rect y="{wl:.1f}" width="{size}" height="{size-wl:.1f}" fill="url(#lake)"/>'
      f'<ellipse cx="{size*0.5:.1f}" cy="{wl:.1f}" rx="{size*0.62:.1f}" ry="{size*0.16:.1f}" fill="url(#glow)"/>'
      f'<rect y="{wl-0.3*s*k:.1f}" width="{size}" height="{0.6*s*k:.1f}" fill="{C["shallows"]}" opacity=".35"/>'
      f'<g transform="translate({tx:.1f} {ty:.1f}) scale({s*k:.3f})"><path d="{UP}" fill="{FOAM}"/><path d="{REFL}" fill="url(#rf)"/></g></g>', 'Lakeport app icon')

w('icon/app-icon.svg', app_icon(True))
w('icon/app-icon-square.svg', app_icon(False))   # full-bleed for iOS/Android adaptive masks
w('social/avatar.svg', app_icon(False, 512))

# ---------------- social cards ----------------
def stripes(y0, h, frac=((0,.30),(.37,.55),(.62,.73),(.80,.87),(.93,.97))):
    """Horizontal ripple bands below a waterline, thinning with depth."""
    return ''.join(f'<rect x="0" y="{y0+a*h:.1f}" width="100%" height="{(b-a)*h:.1f}"/>' for a,b in frac)

def lockup_placed(x, y, h, theme):
    s = h / LOGO_H
    return (
        f'<g transform="translate({x - X0*s:.1f} {y - MY0*s:.1f}) scale({s:.4f})">'
        f'<path d="{UP}" fill="{theme["up"]}"/><path d="{REFL}" fill="{theme["refl"]}"/>'
        f'<path d="{WD}" fill="{theme["text"]}"/></g>'
    )

def card(W,H,tag="Apps your agents can prove.",sub="The Lean 4 app framework, with machine-checked guarantees.",label="lakeport.dev"):
    f=W/1200
    lx=80*f; ly=58*f; lh_logo=60*f
    fs=74*f; base=H*0.59
    TLOC={'wght':600}
    td,tadv,tb=shape_path(tag,font=WFONT,loc=TLOC,size=fs,x=lx,y=base,track=-0.035)
    desc=tb[3]-base
    wl=base+desc+0.06*fs
    k=0.9; rh=(tb[3]-tb[1])*k
    sd,_,_=shape_path(sub,font='SchibstedGrotesk[wght].ttf',loc={'wght':400},size=24*f,x=lx,y=H-54*f)
    dd,dadv,db=shape_path(label,font='JetBrainsMono[wght].ttf',loc={'wght':400},size=19*f,x=0,y=0)
    label_y = ly + (lh_logo / 2.0) - (db[1] + db[3]) / 2.0
    return svg(f"0 0 {W} {H}",
      f'<defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="{H}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="{C["abyss"]}"/><stop offset="{wl/H:.3f}" stop-color="{R["lake"][900]}"/><stop offset="1" stop-color="{C["abyss"]}"/></linearGradient>'
      f'<linearGradient id="fg" x1="0" y1="{wl:.1f}" x2="0" y2="{wl+rh:.1f}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#fff" stop-opacity=".55"/><stop offset="1" stop-color="#fff" stop-opacity=".04"/></linearGradient>'
      f'<mask id="rip" maskUnits="userSpaceOnUse" x="0" y="0" width="{W}" height="{H}"><g fill="url(#fg)">{stripes(wl+2*f,rh)}</g></mask>'
      f'<filter id="wave" x="0" y="0" width="{W}" height="{H}" filterUnits="userSpaceOnUse"><feTurbulence type="fractalNoise" baseFrequency="0.006 0.035" numOctaves="1" seed="11"/><feDisplacementMap in="SourceGraphic" scale="{6*f:.1f}" xChannelSelector="R" yChannelSelector="G"/></filter>'
      f'<linearGradient id="hz" x1="0" x2="1"><stop offset="0" stop-color="{C["shallows"]}" stop-opacity="0"/><stop offset=".1" stop-color="{C["shallows"]}" stop-opacity=".6"/><stop offset=".9" stop-color="{C["shallows"]}" stop-opacity=".6"/><stop offset="1" stop-color="{C["shallows"]}" stop-opacity="0"/></linearGradient></defs>'
      f'<rect width="{W}" height="{H}" fill="url(#bg)"/>'
      + lockup_placed(lx, ly, lh_logo, DARK)
      + f'<path transform="translate({W-lx-dadv:.1f} {label_y:.1f})" d="{dd}" fill="{C["shallows"]}"/>'
      f'<path d="{td}" fill="{FOAM}"/>'
      f'<rect y="{wl:.1f}" width="{W}" height="{1.2*f:.1f}" fill="url(#hz)"/>'
      f'<g mask="url(#rip)"><g filter="url(#wave)"><g transform="translate(0 {wl+(wl)*k:.1f}) scale(1 {-k})"><path d="{td}" fill="{C["shallows"]}"/></g></g></g>'
      f'<path d="{sd}" fill="{R["stone"][300]}"/>', 'Lakeport')

w('social/og-default.svg', card(1200,630))
w('social/github-social-preview.svg', card(1280,640))

# ---------------- GitHub: org profile banner, per-repo social previews and README headers ----------------
REPOS={
  'lakeport':     dict(head="Apps your agents can prove.", desc="The Lean 4 app framework, with machine-checked guarantees.",
                       tag="Apps your agents can prove.", sub="The Lean 4 app framework, with machine-checked guarantees."),
  'lakeport-www': dict(head="lakeport.dev", desc="The website and engineering manual, built in Lakeport.",
                       tag="The site and the manual.", sub="lakeport.dev and the Lakeport engineering manual, built in Lakeport."),
}

def reflect(d, wl, k, color, mask):
    return f'<g mask="url(#{mask})"><g transform="translate(0 {wl+wl*k:.1f}) scale(1 {-k})"><path d="{d}" fill="{color}"/></g></g>'

def banner(W=1280,H=320,tag="Apps your agents can prove.",label="lakeport.dev"):
    """Org profile header: Origami Vessel lockup and tagline share one waterline."""
    pad = 72
    lh_logo = 96.0
    s = lh_logo / LOGO_H
    lw = LOGO_W * s
    lx = pad
    # Place the vessel's waterline cleanly at H * 0.54
    wl = H * 0.54
    ly = wl - (WL - MY0) * s
    tx = lx + lw + 56
    _, a1, _ = shape_path(tag, font=WFONT, loc={'wght':600}, size=1, track=-0.03)
    fs = min(54.0, (W - pad - tx) / a1)
    td, _, tb = shape_path(tag, font=WFONT, loc={'wght':600}, size=fs, x=tx, y=0, track=-0.03)
    base = wl - tb[3] - 4.0
    td, _, tb = shape_path(tag, font=WFONT, loc={'wght':600}, size=fs, x=tx, y=base, track=-0.03)
    k = 0.85; rh = (tb[3] - tb[1]) * k
    dd, dadv, _ = shape_path(label, font='JetBrainsMono[wght].ttf', loc={'wght':400}, size=17, x=0, y=0)
    return svg(f"0 0 {W} {H}",
      f'<defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="{H}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="{C["abyss"]}"/><stop offset="{wl/H:.3f}" stop-color="{R["lake"][900]}"/><stop offset="1" stop-color="{C["abyss"]}"/></linearGradient>'
      f'<linearGradient id="fg" x1="0" y1="{wl:.1f}" x2="0" y2="{wl+rh:.1f}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#fff" stop-opacity=".55"/><stop offset="1" stop-color="#fff" stop-opacity=".04"/></linearGradient>'
      f'<mask id="rip" maskUnits="userSpaceOnUse" x="0" y="0" width="{W}" height="{H}"><g fill="url(#fg)">{stripes(wl+3,rh)}</g></mask>'
      f'<linearGradient id="hz" x1="0" x2="1"><stop offset="0" stop-color="{C["shallows"]}" stop-opacity="0"/><stop offset=".06" stop-color="{C["shallows"]}" stop-opacity=".55"/><stop offset=".94" stop-color="{C["shallows"]}" stop-opacity=".55"/><stop offset="1" stop-color="{C["shallows"]}" stop-opacity="0"/></linearGradient>'
      f'<clipPath id="cl"><rect width="{W}" height="{H}" rx="16"/></clipPath></defs>'
      f'<g clip-path="url(#cl)"><rect width="{W}" height="{H}" fill="url(#bg)"/>'
      f'<rect x="{tx-12:.1f}" y="{wl-0.6:.1f}" width="{W-tx+12:.1f}" height="1.2" fill="url(#hz)"/>'
      + lockup_placed(lx, ly, lh_logo, DARK)
      + f'<path d="{td}" fill="{FOAM}"/>' + reflect(td, wl, k, C["shallows"], 'rip')
      + f'<path transform="translate({W-pad-dadv:.1f} {H-30:.1f})" d="{dd}" fill="{C["shallows"]}"/></g>', 'Lakeport: apps your agents can prove.')

def header(theme, head, desc, muted, h=92):
    """README header: Origami Vessel lockup on the left, headline above the waterline and note below."""
    lh_logo = 64.0
    s = lh_logo / LOGO_H
    lw = LOGO_W * s
    ly = (h - lh_logo) / 2.0
    wl = ly + (WL - MY0) * s
    gap = 36.0
    tx = lw + gap
    hl = -glyph_bounds('l', font=WFONT, loc={'wght':600})[1]
    hfs = 26.0 / hl * 0.85
    pd = glyph_bounds('p', font=WFONT, loc={'wght':600})[3] * hfs
    hd, ha, hb_ = shape_path(head, font=WFONT, loc={'wght':600}, size=hfs, x=tx, y=wl - pd - 6.0, track=-0.02)
    dl = -glyph_bounds('l', font='SchibstedGrotesk[wght].ttf', loc={'wght':400})[1]
    dfs = 15.0 / dl * 0.9
    _, _, b0 = shape_path(desc, font='SchibstedGrotesk[wght].ttf', loc={'wght':400}, size=dfs, x=0, y=0)
    dd, da, db = shape_path(desc, font='SchibstedGrotesk[wght].ttf', loc={'wght':400}, size=dfs, x=tx, y=wl + 9.0 - b0[1])
    W = max(hb_[2], db[2]) + 4
    return svg(f"0 0 {W:.1f} {h}",
      f'<defs><linearGradient id="hz" x1="0" x2="1"><stop offset="0" stop-color="{theme["refl"]}" stop-opacity=".55"/><stop offset="1" stop-color="{theme["refl"]}" stop-opacity="0"/></linearGradient></defs>'
      + lockup_placed(0, ly, lh_logo, theme)
      + f'<rect x="{tx:.1f}" y="{wl-0.5:.2f}" width="{W-tx:.1f}" height="1" fill="url(#hz)"/>'
      f'<path d="{hd}" fill="{theme["text"]}"/><path d="{dd}" fill="{muted}"/>', f'Lakeport: {head}')

w('github/profile/banner.svg', banner())
for name,r in REPOS.items():
    w(f'github/{name}/social-preview.svg', card(1280,640,tag=r['tag'],sub=r['sub'],label=f'github.com/lakeport/{name}'))
    w(f'github/{name}/header.svg', header(LIGHT, r['head'], r['desc'], R['stone'][600]))
    w(f'github/{name}/header-dark.svg', header(DARK, r['head'], r['desc'], R['stone'][300]))

# ---------------- tokens ----------------
json.dump({
  'ramps': R,
  'core': C,
  'mark': {
    'name': 'Origami Vessel',
    'grid': LM.GRID,
    'bounds': {'x0': LM.X0, 'y0': LM.Y0, 'x1': LM.X1, 'y1': LM.Y1},
    'waterline': LM.WL,
    'water_gap': LM.WATER,
    'mast_gap': LM.MAST_R - LM.MAST_L,
    'upper': UP,
    'reflection': REFL,
    'favicon': {'grid': 16, 'upper': FAV_UP, 'reflection': FAV_REFL},
  },
  'logo': {
    'viewBox': HVB,
    'wordmark_offset_x': WX,
    'wordmark_baseline_y': W_BASE,
  },
  'wordmark': {'font': 'Geist', 'axes': WLOC, 'tracking_em': TRACK},
}, open(os.path.join(OUT,'tokens/lakeport-tokens.json'),'w') if os.makedirs(os.path.join(OUT,'tokens'),exist_ok=True) is None else None, indent=2)

print('core', C)
print('contrast lake/paper %.2f shallows/abyss %.2f foam/abyss %.2f ink/paper %.2f beaconInk/paper %.2f' % (
  contrast(C['lake'],C['paper']),contrast(C['shallows'],C['abyss']),contrast(FOAM,C['abyss']),contrast(INK,C['paper']),contrast(C['beaconInk'],C['paper'])))
print('wordmark bounds', WB, 'scale', WS, 'logo vb', HVB)
