#!/usr/bin/env python3
"""Reject changed sources, dependencies or artifact bytes in a closure receipt."""
import hashlib, json, pathlib, sys
p=pathlib.Path; r=json.loads(p(sys.argv[1]).read_text(encoding='utf-8'))
def check(path,want):
    got=hashlib.sha256(p(path).read_bytes()).hexdigest()
    if got!=want: raise SystemExit('SHA256 mismatch: '+path)
for row in r['modules']:
    check(row['source'],row['source_sha256'])
    for path,h in row['artifacts'].items(): check(path,h)
for key in ('archives','upstream_olean_sha256','tools_sha256'):
    for path,h in r.get(key,{}).items(): check(path,h)
if r['lean_imports']: raise SystemExit('runtime has Lean imports')
print('verified',len(r['modules']),'current modules')
