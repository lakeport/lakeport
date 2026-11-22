#!/usr/bin/env python3
"""Generate isolated real Tailwind placeholder CSS and a browser-colour fixture."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess

ROOT=Path(__file__).resolve().parents[3]
HERE=Path(__file__).resolve().parent
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--tailwind',required=True,type=Path)
p.add_argument('--output',type=Path,default=Path('/home/ubuntu/.cache/lakeport/tasks/css-placeholder/census'))
p.add_argument('--previous-report',required=True,type=Path)
a=p.parse_args();a.output=a.output.resolve();a.tailwind=a.tailwind.absolute()
if str(a.output).startswith('/dev/shm/') or shutil.disk_usage(a.output.parent).free<128*1024**2:
 p.error('disk-backed output with at least128MiB free required')
a.output.mkdir(parents=True,exist_ok=True);tmp=a.output.parent/'tmp';tmp.mkdir(exist_ok=True)
env=dict(os.environ,TMPDIR=str(tmp))
modules=next((x for x in a.tailwind.parents if x.name=='node_modules'),None)
if modules is None:p.error('select installed official CLI in node_modules/.bin')
extractor=HERE/'tailwind_default_inventory.mjs'
subprocess.run(['node',str(extractor),str(modules),str(a.output/'inventory.json')],env=env,check=True,timeout=45)
inventory=json.loads((a.output/'inventory.json').read_text())
candidates=[e['candidate'] for e in inventory['entries'] if e['candidate'].startswith('placeholder-')]
previous=json.loads(a.previous_report.read_text())
if set(candidates)!=set(previous['missingNativeRuleReferences']) or len(candidates)!=291:
 raise SystemExit('The placeholder scope differs from the diagnosed291-candidate gap; preserve and review it instead of silently changing scope.')
if len(inventory['entries'])!=previous['candidateCount']:
 raise SystemExit('Default candidate universe changed.')
(a.output/'candidates.txt').write_text('\n'.join(candidates)+'\n')
(a.output/'input.css').write_text('@import "tailwindcss" source(none);\n@source "./candidates.txt";\n')
link=a.output/'node_modules'
if not link.exists():link.symlink_to(modules,target_is_directory=True)
commands={}
for mode,flags in [('nested',[]),('optimized',['--optimize'])]:
 cmd=[str(a.tailwind),'-i',str(a.output/'input.css'),'-o',str(a.output/(mode+'.css')),*flags]
 r=subprocess.run(cmd,env=env,capture_output=True,text=True,timeout=45)
 (a.output/(mode+'.stdout.log')).write_text(r.stdout);(a.output/(mode+'.stderr.log')).write_text(r.stderr)
 commands[mode]=dict(command=cmd,exit=r.returncode)
 if r.returncode:raise SystemExit(r.returncode)
 if (a.output/(mode+'.css')).stat().st_size>512*1024:raise SystemExit('Targeted output exceeds512KiB cap')
shutil.copyfile(HERE/'fixtures/placeholder-reference/reference.js',a.output/'reference.js')
for mode in ('nested','optimized'):
 (a.output/(mode+'.html')).write_text('<!doctype html><meta charset="utf-8"><meta name="color-scheme" content="light"><title>Placeholder colour reference '+mode+'</title><link rel="stylesheet" href="'+mode+'.css"><h1>Placeholder colour reference</h1><script>window.placeholderCandidates='+json.dumps(candidates)+';</script><script src="reference.js"></script>\n')
files=['candidates.txt','input.css','nested.css','optimized.css','nested.html','optimized.html','reference.js','inventory.json']
manifest=dict(schema='lakeport.placeholder-css-reference-fixture.v1',candidateCount=len(candidates),tags=['input','textarea'],
 candidateUniverseCount=len(inventory['entries']),previousCensusReport=str(a.previous_report),previousReportSha256=hashlib.sha256(a.previous_report.read_bytes()).hexdigest(),
 scope='291 diagnosed finite base suggestions only; modifiers/variants/infinite candidates excluded.',commands=commands,
 fileHashes={name:hashlib.sha256((a.output/name).read_bytes()).hexdigest() for name in files},
 methodHashes={str(x.relative_to(ROOT)):hashlib.sha256(x.read_bytes()).hexdigest() for x in (Path(__file__),extractor,HERE/'fixtures/placeholder-reference/reference.js')},
 packageVersions={k:v['version'] for k,v in inventory['packages'].items()})
(a.output/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
print(json.dumps({k:manifest[k] for k in ('candidateCount','candidateUniverseCount','commands')},indent=2))
