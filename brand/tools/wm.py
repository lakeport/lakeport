import uharfbuzz as hb
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.boundsPen import BoundsPen
import os
V=os.environ.get('LAKEPORT_FONT_SRC', os.path.join(os.path.dirname(__file__),'..','fonts','source'))+'/'
_cache={}
def shape_path(text, font='Geist[wght].ttf', loc=None, size=1.0, x=0, y=0, track=0.0, feats=None):
    """Return (svg path d, advance width in output units, bounds) for text with baseline at y. size = em -> units."""
    loc=loc or {}
    key=(font,tuple(sorted(loc.items())))
    if key not in _cache:
        tt=TTFont(V+font); blob=hb.Blob.from_file_path(V+font)
        _cache[key]=(tt,hb.Font(hb.Face(blob)),tt.getGlyphSet(location=loc),tt['head'].unitsPerEm)
    tt,hf,gs,upm=_cache[key]
    hf.set_variations(loc)
    buf=hb.Buffer(); buf.add_str(text); buf.guess_segment_properties()
    hb.shape(hf,buf,feats or {"kern":True,"liga":True})
    order=tt.getGlyphOrder(); s=size/upm
    pen=SVGPathPen(gs, lambda v: ('%.2f'%v).rstrip('0').rstrip('.'))
    bp=BoundsPen(gs)
    cx=0
    for info,pos in zip(buf.glyph_infos,buf.glyph_positions):
        g=order[info.codepoint]
        t=(s,0,0,-s,x+(cx+pos.x_offset)*s,y-pos.y_offset*s)
        gs[g].draw(TransformPen(pen,t)); gs[g].draw(TransformPen(bp,t))
        cx+=pos.x_advance+track*upm
    return pen.getCommands(), (cx-track*upm)*s, bp.bounds
def glyph_bounds(ch, font='Geist[wght].ttf', loc=None):
    _,_,b=shape_path(ch,font,loc,1.0); return b  # in em units, y-down
