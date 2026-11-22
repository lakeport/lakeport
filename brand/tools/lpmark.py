"""Lakeport mark and 'Lake / Port' logotype as exact Bézier outlines (skia-pathops booleans).
Grid: u = 2.25; every glyph is a 12u x 12u cell (27 x 27); strokes 3.5u; counters 5u squares;
outer corner radius 4.5u, inner 1u; 1u of water between rows; 2u between letters.
Each column meets the water with a square left edge; free ends are half-circles.
The fading dots under the P are free of the grid. Origin: top-left of the L's cell, y down."""
import math, pathops
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
K=0.5522847498
U=2.25; C=12*U; S=3.5*U; RI=1*U; RO=S+RI; WATER=1*U; GAP=2*U
KERN=[0,0,-1*U]          # optical spacing per column after L/P (a/o, k/r, e/t)
_R=[(5.4,2.2),(3.7,2.0),(2.3,1.8),(1.2,1.65)]
_k=(C-S)/sum(h+g for h,g in _R); DOTS=[(h*_k,g*_k) for h,g in _R]
def P(): return pathops.Path()
def U_(a,b): return pathops.op(a,b,pathops.PathOp.UNION)
def D_(a,b): return pathops.op(a,b,pathops.PathOp.DIFFERENCE)
def I_(a,b): return pathops.op(a,b,pathops.PathOp.INTERSECTION)
def union(*ps):
    out=ps[0]
    for p in ps[1:]: out=U_(out,p)
    return out
def rect(x0,y0,x1,y1):
    p=P(); pen=p.getPen(); pen.moveTo((x0,y0)); pen.lineTo((x1,y0)); pen.lineTo((x1,y1)); pen.lineTo((x0,y1)); pen.closePath(); return p
def rr(x0,y0,x1,y1,tl=0,tr=0,br=0,bl=0):
    p=P(); pen=p.getPen()
    pen.moveTo((x0+tl,y0)); pen.lineTo((x1-tr,y0))
    if tr: pen.curveTo((x1-tr+K*tr,y0),(x1,y0+tr-K*tr),(x1,y0+tr))
    pen.lineTo((x1,y1-br))
    if br: pen.curveTo((x1,y1-br+K*br),(x1-br+K*br,y1),(x1-br,y1))
    pen.lineTo((x0+bl,y1))
    if bl: pen.curveTo((x0+bl-K*bl,y1),(x0,y1-bl+K*bl),(x0,y1-bl))
    pen.lineTo((x0,y0+tl))
    if tl: pen.curveTo((x0,y0+tl-K*tl),(x0+tl-K*tl,y0),(x0+tl,y0))
    pen.closePath(); return p
def circle(cx,cy,r): return rr(cx-r,cy-r,cx+r,cy+r,r,r,r,r)
def hcap(xa,xb,y0,y1,left=False,right=False):
    r=(y1-y0)/2; return rr(xa,y0,xb,y1,tl=r if left else 0,bl=r if left else 0,tr=r if right else 0,br=r if right else 0)
def vcap(x0,x1,ya,yb,top=False,bot=False):
    r=(x1-x0)/2; return rr(x0,ya,x1,yb,tl=r if top else 0,tr=r if top else 0,bl=r if bot else 0,br=r if bot else 0)
def seg(p0,p1,hw):
    dx,dy=p1[0]-p0[0],p1[1]-p0[1]; L=math.hypot(dx,dy); nx,ny=-dy/L*hw,dx/L*hw
    p=P(); pen=p.getPen()
    pen.moveTo((p0[0]+nx,p0[1]+ny)); pen.lineTo((p1[0]+nx,p1[1]+ny)); pen.lineTo((p1[0]-nx,p1[1]-ny)); pen.lineTo((p0[0]-nx,p0[1]-ny)); pen.closePath(); return p
def capsule(p0,p1,hw): return union(seg(p0,p1,hw),circle(*p0,hw),circle(*p1,hw))
# ---- the mark
def mark_L(): return union(vcap(0,S,0,C,top=True), hcap(0,C,C-S,C,right=True))
def mark_P():
    y=C+WATER; parts=[hcap(0,C,y,y+S,right=True)]; y+=S
    for h,g in DOTS:
        y+=g; parts.append(hcap(0,S,y,y+h,left=True,right=True)); y+=h
    return union(*parts)
# ---- Lake row (water below each cell)
def g_a(): return D_(rr(0,0,C,C,tl=RO), rr(S,S,C-S,C-S,tl=RI))
def g_k():
    stem=vcap(0,S,0,C,top=True)
    arm=capsule((S*0.6,7.0*U),(C-S/2,S/2),S/2)
    leg=seg((4.3*U,5.0*U),(C-1.6*U,C+0.6*U),S/2)
    return I_(union(stem,arm,leg), rect(0,0,C,C))
def g_e(eye=1.5,bar=2):
    yb=S+eye*U; yl=yb+bar*U
    ring=D_(rr(0,0,C,C,tl=RO,tr=RO,bl=RO), rr(S,S,C-S,C-S,tl=RI,tr=RI,bl=RI))
    body=U_(ring, rect(S,yb,C,yl))
    body=D_(body, rect(C-S-0.01,yl,C+1,C-S))
    body=D_(body, rect(RO,C-S,C+1,C+1))
    return U_(body, hcap(RO,C,C-S,C,right=True))
# ---- Port row (water above each cell)
def g_o(): return D_(rr(0,0,C,C,tr=RO,br=RO,bl=RO), rr(S,S,C-S,C-S,tr=RI,br=RI,bl=RI))
def g_r(): return union(vcap(0,S,0,C,bot=True), hcap(0,C,0,S,right=True))
def g_t(x0=3*U, foot_end=C):
    bar=hcap(0,C,0,S,left=True,right=True)
    body=D_(rr(x0,S-0.01,foot_end,C,bl=RO), rr(x0+S,S-0.02,C+1,C-S,bl=RI))
    body=U_(I_(body, rect(x0,0,foot_end-S/2,C)), circle(foot_end-S/2,C-S/2,S/2))
    return U_(bar,body)
def moved(path,dx,dy):
    out=P(); path.draw(TransformPen(out.getPen(),(1,0,0,1,dx,dy))); return out
def logotype():
    up=[mark_L()]; lo=[mark_P()]
    for i,(a,b) in enumerate(zip([g_a,g_k,g_e],[g_o,g_r,g_t])):
        x=(i+1)*(C+GAP)+sum(KERN[:i+1])
        up.append(moved(a(),x,0)); lo.append(moved(b(),x,C+WATER))
    return union(*up), union(*lo)
WIDTH=4*C+3*GAP+sum(KERN); HEIGHT=2*C+WATER
def svgd(path,dx=0,dy=0):
    path=moved(path,dx,dy); path.simplify()
    pen=SVGPathPen(None, lambda v:('%.3f'%v).rstrip('0').rstrip('.')); path.draw(pen); return pen.getCommands()
