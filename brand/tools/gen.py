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

# ---------------- mark geometry (from lpmark: one 2.25u grid shared with the logotype) ----------------
import lpmark as LM
MX=(64-LM.C)/2; MY=(64-LM.HEIGHT)/2            # centre the mark on the 64-unit grid
X0=MX; XR=MX+LM.C; X1=XR
MY0=MY; MY1=MY+LM.HEIGHT
BASE=MY+LM.C                                   # bottom of the L = the waterline's upper edge
WL=MY+LM.C+LM.WATER/2                          # waterline (centre of the gap)
UP=LM.svgd(LM.mark_L(),MX,MY)
REFL=LM.svgd(LM.mark_P(),MX,MY)
_lu,_ll=LM.logotype()
LOGO_UP=LM.svgd(_lu,MX,MY); LOGO_LO=LM.svgd(_ll,MX,MY)
LOGO_VB=f"{X0} {MY0} {LM.WIDTH:.3f} {LM.HEIGHT:.3f}"
def r2(v): return f"{v:.2f}".rstrip('0').rstrip('.')

def mark_g(up, refl, cls=None):
    if cls: return f'<path class="{cls[0]}" d="{UP}"/><path class="{cls[1]}" d="{REFL}"/>'
    return f'<path d="{UP}" fill="{up}"/><path d="{REFL}" fill="{refl}"/>'

def svg(vb, body, title='Lakeport', extra=''):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{vb}" role="img" aria-label="{title}"{extra}><title>{title}</title>{body}</svg>\n'

# favicon grid (16 units, pixel-snapped): L in a 7x7 cell with 2px strokes, 1px water, P bar, two fading dots
FAV_UP="M5 2C5 1.45 5.45 1 6 1C6.55 1 7 1.45 7 2V6H11C11.55 6 12 6.45 12 7C12 7.55 11.55 8 11 8H5Z"
FAV_REFL="M5 9H11C11.55 9 12 9.45 12 10C12 10.55 11.55 11 11 11H5ZM5.6 12H6.4C6.73 12 7 12.27 7 12.6C7 12.93 6.73 13.2 6.4 13.2H5.6C5.27 13.2 5 12.93 5 12.6C5 12.27 5.27 12 5.6 12Z"
FAV_TAIL="M5.4 14.1H6.6C6.82 14.1 7 14.28 7 14.5C7 14.72 6.82 14.9 6.6 14.9H5.4C5.18 14.9 5 14.72 5 14.5C5 14.28 5.18 14.1 5.4 14.1Z"

# ---------------- wordmark ----------------
WFONT='Geist[wght].ttf'
WLOC={'wght':600}
TRACK=-0.023
WREL=0.70                 # 'l' ascender = 70% of the L
lh=-glyph_bounds('l',font=WFONT,loc=WLOC)[1]
WS=(BASE-MY0)*WREL/lh     # baseline == the L's foot, i.e. the wordmark stands on the waterline
WX=XR+6.5
WD,WADV,WB=shape_path('lakeport',font=WFONT,loc=WLOC,size=WS,x=WX,y=BASE,track=TRACK)
wm_x0,wm_y0,wm_x1,wm_y1=WB
WD0,_,WB0=shape_path('lakeport',font=WFONT,loc=WLOC,size=WS,x=0,y=BASE,track=TRACK)

def lockup_h(theme, mono=False):
    vb=f"{X0} {MY0} {wm_x1-X0:.2f} {MY1-MY0}"
    if mono: body=f'<g fill="currentColor"><path d="{UP}"/><path d="{REFL}"/><path d="{WD}"/></g>'
    else: body=mark_g(theme['up'],theme['refl'])+f'<path d="{WD}" fill="{theme["text"]}"/>'
    return svg(vb,body)

def lockup_stacked(theme, mono=False):
    ww=WB0[2]-WB0[0]; mw=XR-X0; ms=1.0
    W=max(ww, mw*ms); cx=W/2
    mx=cx-(mw*ms)/2-X0*ms; my=-MY0*ms
    mh=(MY1-MY0)*ms; gap=10
    ty=mh+gap-WB0[1]
    tx=cx-ww/2-WB0[0]
    H=mh+gap+(WB0[3]-WB0[1])
    if mono:
        body=f'<g fill="currentColor"><g transform="translate({mx:.2f} {my:.2f}) scale({ms})"><path d="{UP}"/><path d="{REFL}"/></g><path transform="translate({tx:.2f} {ty:.2f})" d="{WD0}"/></g>'
    else:
        body=f'<g transform="translate({mx:.2f} {my:.2f}) scale({ms})">{mark_g(theme["up"],theme["refl"])}</g><path transform="translate({tx:.2f} {ty:.2f})" d="{WD0}" fill="{theme["text"]}"/>'
    return svg(f"0 0 {W:.2f} {H:.2f}",body)

def wordmark(color):
    vb=f"{WB0[0]:.2f} {WB0[1]:.2f} {WB0[2]-WB0[0]:.2f} {WB0[3]-WB0[1]:.2f}"
    return svg(vb,f'<path d="{WD0}" fill="{color}"/>')

# ---------------- write logos ----------------
def logotype(theme, mono=False):
    if mono: return svg(LOGO_VB, f'<g fill="currentColor"><path d="{LOGO_UP}"/><path d="{LOGO_LO}"/></g>')
    return svg(LOGO_VB, f'<path d="{LOGO_UP}" fill="{theme["up"]}"/><path d="{LOGO_LO}" fill="{theme["refl"]}"/>')
ADAPT=f'<style>.u{{fill:{LIGHT["up"]}}}.r{{fill:{LIGHT["refl"]}}}.t{{fill:{LIGHT["text"]}}}@media (prefers-color-scheme:dark){{.u{{fill:{DARK["up"]}}}.r{{fill:{DARK["refl"]}}}.t{{fill:{DARK["text"]}}}}}</style>'
w('logo/lakeport-mark.svg', svg("0 0 64 64", mark_g(LIGHT['up'],LIGHT['refl'])))
w('logo/lakeport-mark-reverse.svg', svg("0 0 64 64", mark_g(DARK['up'],DARK['refl'])))
w('logo/lakeport-mark-mono.svg', svg("0 0 64 64", f'<g fill="currentColor"><path d="{UP}"/><path d="{REFL}"/></g>'))
w('logo/lakeport-mark-adaptive.svg', svg("0 0 64 64", ADAPT+mark_g(None,None,('u','r'))))
# primary: the Lake / Port logotype
w('logo/lakeport-logo.svg', logotype(LIGHT))
w('logo/lakeport-logo-reverse.svg', logotype(DARK))
w('logo/lakeport-logo-mono.svg', logotype(None,mono=True))
w('logo/lakeport-logo-adaptive.svg', svg(LOGO_VB, ADAPT+f'<path class="u" d="{LOGO_UP}"/><path class="r" d="{LOGO_LO}"/>'))
# secondary: mark + Geist wordmark, for tight horizontal spaces (site nav, footers)
HVB=f"{X0} {MY0} {wm_x1-X0:.2f} {MY1-MY0}"
w('logo/lakeport-logo-horizontal.svg', lockup_h(LIGHT))
w('logo/lakeport-logo-horizontal-reverse.svg', lockup_h(DARK))
w('logo/lakeport-logo-horizontal-mono.svg', lockup_h(None,mono=True))
w('logo/lakeport-logo-horizontal-adaptive.svg', svg(HVB, ADAPT+mark_g(None,None,('u','r'))+f'<path class="t" d="{WD}"/>'))
w('logo/lakeport-wordmark.svg', wordmark(INK))
w('logo/lakeport-wordmark-reverse.svg', wordmark(FOAM))

# ---------------- icons ----------------
w('icon/favicon.svg', svg("0 0 16 16", ADAPT+f'<path class="u" d="{FAV_UP}"/><path class="r" d="{FAV_REFL}"/><path class="r" opacity=".55" d="{FAV_TAIL}"/>'))
w('icon/favicon-16-grid.svg', svg("0 0 16 16", f'<rect width="16" height="16" rx="3" fill="{C["abyss"]}"/><path d="{FAV_UP}" fill="{FOAM}"/><path d="{FAV_REFL}" fill="{C["shallows"]}"/><path opacity=".55" d="{FAV_TAIL}" fill="{C["shallows"]}"/>'))

def app_icon(rounded=True, size=1024):
    s=size/64; rx=f' rx="{0.2237*size:.1f}"' if rounded else ''
    k=0.5*64/(MY1-MY0)          # mark height = half the tile
    mw=XR-X0; mh=MY1-MY0
    tx=(size-mw*s*k)/2 - X0*s*k; ty=(size-mh*s*k)/2 - MY0*s*k
    wl=ty+WL*s*k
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
    """Horizontal ripple bands below a waterline, thinning with depth (the mark's ripple rhythm)."""
    return ''.join(f'<rect x="0" y="{y0+a*h:.1f}" width="100%" height="{(b-a)*h:.1f}"/>' for a,b in frac)
def card(W,H,tag="Apps your agents can prove.",sub="The Lean 4 app framework, with machine-checked guarantees.",label="lakeport.dev"):
    f=W/1200
    lx=80*f; ly=56*f; ls=96*f/LM.HEIGHT
    fs=74*f; base=H*0.60
    TLOC={'wght':600}
    td,tadv,tb=shape_path(tag,font=WFONT,loc=TLOC,size=fs,x=lx,y=base,track=-0.035)
    desc=tb[3]-base                     # deepest descender below the baseline
    wl=base+desc+0.06*fs                # waterline sits under the descenders, never through them
    k=0.9; rh=(tb[3]-tb[1])*k           # reflection height
    sd,_,_=shape_path(sub,font='SchibstedGrotesk[wght].ttf',loc={'wght':400},size=24*f,x=lx,y=H-54*f)
    dd,dadv,_=shape_path(label,font='JetBrainsMono[wght].ttf',loc={'wght':400},size=19*f,x=0,y=0)
    return svg(f"0 0 {W} {H}",
      f'<defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="{H}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="{C["abyss"]}"/><stop offset="{wl/H:.3f}" stop-color="{R["lake"][900]}"/><stop offset="1" stop-color="{C["abyss"]}"/></linearGradient>'
      f'<linearGradient id="fg" x1="0" y1="{wl:.1f}" x2="0" y2="{wl+rh:.1f}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#fff" stop-opacity=".55"/><stop offset="1" stop-color="#fff" stop-opacity=".04"/></linearGradient>'
      f'<mask id="rip" maskUnits="userSpaceOnUse" x="0" y="0" width="{W}" height="{H}"><g fill="url(#fg)">{stripes(wl+2*f,rh)}</g></mask>'
      f'<filter id="wave" x="0" y="0" width="{W}" height="{H}" filterUnits="userSpaceOnUse"><feTurbulence type="fractalNoise" baseFrequency="0.006 0.035" numOctaves="1" seed="11"/><feDisplacementMap in="SourceGraphic" scale="{6*f:.1f}" xChannelSelector="R" yChannelSelector="G"/></filter>'
      f'<linearGradient id="hz" x1="0" x2="1"><stop offset="0" stop-color="{C["shallows"]}" stop-opacity="0"/><stop offset=".1" stop-color="{C["shallows"]}" stop-opacity=".6"/><stop offset=".9" stop-color="{C["shallows"]}" stop-opacity=".6"/><stop offset="1" stop-color="{C["shallows"]}" stop-opacity="0"/></linearGradient></defs>'
      f'<rect width="{W}" height="{H}" fill="url(#bg)"/>'
      f'<g transform="translate({lx-X0*ls:.1f} {ly-MY0*ls:.1f}) scale({ls:.3f})"><path d="{LOGO_UP}" fill="{FOAM}"/><path d="{LOGO_LO}" fill="{C["shallows"]}"/></g>'
      f'<path transform="translate({W-lx-dadv:.1f} {ly+LM.C*ls:.1f})" d="{dd}" fill="{C["shallows"]}"/>'
      f'<path d="{td}" fill="{FOAM}"/>'
      f'<rect y="{wl:.1f}" width="{W}" height="{1.2*f:.1f}" fill="url(#hz)"/>'
      f'<g mask="url(#rip)"><g filter="url(#wave)"><g transform="translate(0 {wl+(wl)*k:.1f}) scale(1 {-k})"><path d="{td}" fill="{C["shallows"]}"/></g></g></g>'
      f'<path d="{sd}" fill="{R["stone"][300]}"/>', 'Lakeport')
w('social/og-default.svg', card(1200,630))
w('social/github-social-preview.svg', card(1280,640))


# ---------------- GitHub: org profile banner, per-repo social previews and README headers ----------------
# Add a repo here and rerun; see github/README.md for where each file goes.
REPOS={
  'lakeport':     dict(head="Apps your agents can prove.", desc="The Lean 4 app framework, with machine-checked guarantees.",
                       tag="Apps your agents can prove.", sub="The Lean 4 app framework, with machine-checked guarantees."),
  'lakeport-www': dict(head="lakeport.dev", desc="The website and engineering manual, built in Lakeport.",
                       tag="The site and the manual.", sub="lakeport.dev and the Lakeport engineering manual, built in Lakeport."),
}
def reflect(d, wl, k, color, mask):
    return f'<g mask="url(#{mask})"><g transform="translate(0 {wl+wl*k:.1f}) scale(1 {-k})"><path d="{d}" fill="{color}"/></g></g>'
def banner(W=1280,H=320,tag="Apps your agents can prove.",label="lakeport.dev"):
    """Org profile header: logotype and tagline stand on one waterline; the tagline reflects like Port."""
    pad=72; ls=H*0.54/LM.HEIGHT; lw=LM.WIDTH*ls
    lx=pad; ly=(H-LM.HEIGHT*ls)/2
    top=ly+LM.WATER*0                    # Lake row top
    wl=ly+(LM.C+LM.WATER/2)*ls          # centre of the logotype's water gap
    tx=lx+lw+4*LM.S*ls/3.5*1.0          # gap after the logotype = 4u... scaled
    _,a1,_=shape_path(tag,font=WFONT,loc={'wght':600},size=1,track=-0.03)
    fs=min(0.62*LM.C*ls, (W-pad-tx)/a1)
    td,_,tb=shape_path(tag,font=WFONT,loc={'wght':600},size=fs,x=tx,y=0,track=-0.03)
    base=ly+LM.C*ls - tb[3]             # deepest descender rests on the water, like the L's foot
    td,_,tb=shape_path(tag,font=WFONT,loc={'wght':600},size=fs,x=tx,y=base,track=-0.03)
    k=0.9; rh=(tb[3]-tb[1])*k
    dd,dadv,db=shape_path(label,font='JetBrainsMono[wght].ttf',loc={'wght':400},size=17,x=0,y=0)
    return svg(f"0 0 {W} {H}",
      f'<defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="{H}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="{C["abyss"]}"/><stop offset="{wl/H:.3f}" stop-color="{R["lake"][900]}"/><stop offset="1" stop-color="{C["abyss"]}"/></linearGradient>'
      f'<linearGradient id="fg" x1="0" y1="{wl:.1f}" x2="0" y2="{wl+rh:.1f}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#fff" stop-opacity=".55"/><stop offset="1" stop-color="#fff" stop-opacity=".04"/></linearGradient>'
      f'<mask id="rip" maskUnits="userSpaceOnUse" x="0" y="0" width="{W}" height="{H}"><g fill="url(#fg)">{stripes(wl+LM.WATER/2*ls,rh)}</g></mask>'
      f'<linearGradient id="hz" x1="0" x2="1"><stop offset="0" stop-color="{C["shallows"]}" stop-opacity="0"/><stop offset=".08" stop-color="{C["shallows"]}" stop-opacity=".5"/><stop offset=".92" stop-color="{C["shallows"]}" stop-opacity=".5"/><stop offset="1" stop-color="{C["shallows"]}" stop-opacity="0"/></linearGradient>'
      f'<clipPath id="cl"><rect width="{W}" height="{H}" rx="16"/></clipPath></defs>'
      f'<g clip-path="url(#cl)"><rect width="{W}" height="{H}" fill="url(#bg)"/>'
      f'<rect y="{wl-0.6:.1f}" width="{W}" height="1.2" fill="url(#hz)"/>'
      f'<g transform="translate({lx-X0*ls:.1f} {ly-MY0*ls:.1f}) scale({ls:.3f})"><path d="{LOGO_UP}" fill="{FOAM}"/><path d="{LOGO_LO}" fill="{C["shallows"]}"/></g>'
      f'<path d="{td}" fill="{FOAM}"/>'+reflect(td,wl,k,C["shallows"],'rip')+
      f'<path transform="translate({W-pad-dadv:.1f} {H-34:.1f})" d="{dd}" fill="{C["shallows"]}"/></g>', 'Lakeport: apps your agents can prove.')
def header(theme, head, desc, muted, h=96):
    """README header: logotype, then a headline standing on the water and a note in the reflection row."""
    s=h/LM.HEIGHT; lw=LM.WIDTH*s; gap=3*LM.S*s/3.5*2.0
    tx=lw+gap; row1=LM.C*s; row2=(LM.C+LM.WATER)*s
    hl=-glyph_bounds('l',font=WFONT,loc={'wght':600})[1]
    hfs=row1*0.58/hl; pd=glyph_bounds('p',font=WFONT,loc={'wght':600})[3]*hfs
    hd,ha,hb_=shape_path(head,font=WFONT,loc={'wght':600},size=hfs,x=tx,y=row1-pd-0.03*row1,track=-0.02)  # descenders rest on the water
    dl=-glyph_bounds('l',font='SchibstedGrotesk[wght].ttf',loc={'wght':400})[1]
    dfs=row1*0.40/dl
    _,_,b0=shape_path(desc,font='SchibstedGrotesk[wght].ttf',loc={'wght':400},size=dfs,x=0,y=0)
    dd,da,db=shape_path(desc,font='SchibstedGrotesk[wght].ttf',loc={'wght':400},size=dfs,x=tx,y=row2+0.12*row1-b0[1])
    W=max(hb_[2],db[2])+2; wl=(LM.C+LM.WATER/2)*s
    return svg(f"0 0 {W:.1f} {h}",
      f'<defs><linearGradient id="hz" x1="0" x2="1"><stop offset="0" stop-color="{theme["refl"]}" stop-opacity=".55"/><stop offset="1" stop-color="{theme["refl"]}" stop-opacity="0"/></linearGradient></defs>'
      f'<g transform="translate({-X0*s:.2f} {-MY0*s:.2f}) scale({s:.4f})"><path d="{LOGO_UP}" fill="{theme["up"]}"/><path d="{LOGO_LO}" fill="{theme["refl"]}"/></g>'
      f'<rect x="{tx:.1f}" y="{wl-0.5:.2f}" width="{W-tx:.1f}" height="1" fill="url(#hz)"/>'
      f'<path d="{hd}" fill="{theme["text"]}"/><path d="{dd}" fill="{muted}"/>', f'Lakeport: {head}')
w('github/profile/banner.svg', banner())
for name,r in REPOS.items():
    w(f'github/{name}/social-preview.svg', card(1280,640,tag=r['tag'],sub=r['sub'],label=f'github.com/lakeport/{name}'))
    w(f'github/{name}/header.svg', header(LIGHT, r['head'], r['desc'], R['stone'][600]))
    w(f'github/{name}/header-dark.svg', header(DARK, r['head'], r['desc'], R['stone'][300]))

# ---------------- tokens ----------------
json.dump({'ramps':R,'core':C,'grid':{'unit':LM.U,'cell':LM.C,'stroke':LM.S,'radius_outer':LM.RO,'radius_inner':LM.RI,'water':LM.WATER,'gap':LM.GAP,'kern':LM.KERN},'logotype':{'viewBox':LOGO_VB,'lake':LOGO_UP,'port':LOGO_LO},'mark':{'grid':64,'upper':UP,'reflection':REFL,'waterline':WL,
  'favicon':{'grid':16,'upper':FAV_UP,'reflection':FAV_REFL,'tail':FAV_TAIL}},
  'wordmark':{'font':'Geist','axes':WLOC,'tracking_em':TRACK}}, open(os.path.join(OUT,'tokens/lakeport-tokens.json'),'w') if os.makedirs(os.path.join(OUT,'tokens'),exist_ok=True) is None else None, indent=2)
print('core', C)
print('contrast lake/paper %.2f shallows/abyss %.2f foam/abyss %.2f ink/paper %.2f beaconInk/paper %.2f' % (
  contrast(C['lake'],C['paper']),contrast(C['shallows'],C['abyss']),contrast(FOAM,C['abyss']),contrast(INK,C['paper']),contrast(C['beaconInk'],C['paper'])))
print('wordmark bounds',WB, 'scale',WS)
