#!/usr/bin/env python3
"""Generate typed test inputs from frozen cases and independently captured pixels."""
import json,pathlib,sys
fixture=json.loads(pathlib.Path(sys.argv[1]).read_text()); refs=pathlib.Path(sys.argv[2]);out=pathlib.Path(sys.argv[3])
expect={}
for p in refs.glob('batch-*.expected.json'):
 j=json.loads(p.read_text())
 for c in j['cases']:expect[c['id']]=(j['dpr'],c)
def color(c):return (int(c[3]*255+.5)<<24)|(c[0]<<16)|(c[1]<<8)|c[2]
s=['static void run_matrix(const char *directory) {']
for idx,c in enumerate(fixture['cases']):
 dpr,e=expect[c['id']];s.append('{ LpComputedStyle cs={0};float radii[4]={'+','.join(map(str,c['radiusX']))+'};')
 s.append(f'cs.background_color=0x{color(c["background"]):08x}u;cs.shadow_count={len(c["shadows"])};')
 for name,v in zip(['top','right','bottom','left'],c['border']):s.append(f'cs.border_{name}={v};cs.border_{name}_color=0x{color(c["borderColor"]):08x}u;cs.border_{name}_style=LP_BORDER_SOLID;')
 for i,h in enumerate(c['shadows']):
  for field,key in [('offset_x','x'),('offset_y','y'),('blur','blur'),('spread','spread')]:s.append(f'cs.shadows[{i}].{field}={h[key]};')
  s.append(f'cs.shadows[{i}].color=0x{color(h["color"]):08x}u;cs.shadows[{i}].inset={str(h["inset"]).lower()};')
 fraction=c.get('originFraction',[0,0]); origin_x=104+fraction[0];origin_y=80+fraction[1]
 # Paint callbacks receive used border-box dimensions, not authored CSS widths.
 # A border-box cannot be smaller than its opposing borders. Layout itself is
 # outside this isolated paint test; use the independently captured used box.
 s.append(f'begin_case("{c["id"]}",&cs,{e["box"]["width"]},{e["box"]["height"]},radii,{dpr},{origin_x},{origin_y});')
 # Move the browser cell to the native cell without discarding its device
 # phase. Subtracting int(box*dpr) would erase a fractional box origin.
 shift_x=(e['box']['x']-origin_x)*dpr;shift_y=(e['box']['y']-origin_y)*dpr
 assert abs(shift_x-round(shift_x))<1e-6 and abs(shift_y-round(shift_y))<1e-6, 'Case packing must preserve device phase'
 for p in e['samples']:
  x=p['device']['x']-round(shift_x);y=p['device']['y']-round(shift_y)
  s.append(f'probe("{p["id"]}",{x},{y},0x{color([*p["rgba"][:3],p["rgba"][3]/255]):08x}u);')
 s.append('end_case(directory);}')
s.append('}');out.write_text('\n'.join(s)+'\n')
