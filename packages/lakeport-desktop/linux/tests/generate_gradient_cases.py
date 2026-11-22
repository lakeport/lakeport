import pathlib,json,sys,math
fixture=json.loads(pathlib.Path(sys.argv[1]).read_text());refs=pathlib.Path(sys.argv[2]);out=pathlib.Path(sys.argv[3]);cases={}
for p in refs.glob('batch-*.expected.json'):
 j=json.loads(p.read_text())
 for c in j['cases']:cases[c['id']]=(j['dpr'],c)
s=['static void run_matrix(void){']
for i,f in enumerate(fixture['cases']):
 dpr,c=cases[f['id']];box=c['box'];phase_x=(box['x']*dpr)%1;phase_y=(box['y']*dpr)%1
 s.append(f'begin_case("{f["id"]}","gradient-reference-{i}",{box["width"]},{box["height"]},{dpr},{phase_x},{phase_y});')
 for p in c['samples']:
  x=p['device']['x']-math.floor(box['x']*dpr);y=p['device']['y']-math.floor(box['y']*dpr);r,g,b,a=p['rgba'];argb=(a<<24)|(r<<16)|(g<<8)|b
  s.append(f'probe("{p["id"]}",{x},{y},0x{argb:08x}u);')
 s.append('end_case();')
s.append('}');out.write_text('\n'.join(s)+'\n')
