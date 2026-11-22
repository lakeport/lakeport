#!/usr/bin/env python3
"""Emit the exact required Windows host metadata from typed project configuration."""
import json, os, pathlib, re, sys, tomllib
project, output = map(pathlib.Path, sys.argv[1:])
external = os.environ.get('LAKEPORT_WIN_METADATA')
def unique_object(pairs):
    obj = {}
    for key, value in pairs:
        if key in obj: raise ValueError('duplicate metadata key: '+key)
        obj[key] = value
    return obj
def reject_constant(value):
    raise ValueError('non-finite JSON number: '+value)
if external:
    supplied = json.loads(pathlib.Path(external).read_text(), object_pairs_hook=unique_object,
                          parse_constant=reject_constant)
    if supplied.get('schema') != 'lakeport.windows-app/2':
        raise ValueError('complete lakeport.windows-app/2 metadata required from caller')
    name, title, bundle = (supplied[k] for k in ('name','title','bundleId'))
    if supplied['stylesheet'] != 'bundle.lpcss':
        raise ValueError('production package stylesheet must be bundle.lpcss')
    lp = {'hostEpoch': supplied['hostEpoch']}
    web = {'caps': {'publicCap': supplied['publicCap'], 'heldCap': supplied['heldCap']}}
else:
    c = tomllib.loads((project/'lakefile.toml').read_text())
    lp = c.get('lakeport', {})
    web = lp.get('web', {})
    name, title, bundle = c['name'], web.get('title', c['name']), lp['bundleId']
for k, v in [('name',name),('title',title),('bundleId',bundle)]:
    if not isinstance(v,str) or not v or '\0' in v:
        raise ValueError('invalid '+k)
    v.encode('utf-8',errors='strict')
if not re.fullmatch(r'[A-Za-z0-9_-]+',name):
    raise ValueError('name must be an executable-safe slug; refusing lossy sanitization')
def u32(v):
    if type(v) is not int or not 0 <= v <= 4294967295: raise ValueError('invalid uint32')
    return v
def dimension(key, default):
    v = os.environ.get(key, str(supplied['width' if key.endswith('WIDTH') else 'height']) if external else str(default))
    if not re.fullmatch('[0-9]+',v): raise ValueError('invalid '+key)
    n = int(v)
    if not 64 <= n <= 16384: raise ValueError('viewport resource limit: '+key)
    return n
def capacity(value, minimum):
    value = u32(value)
    if not minimum <= value <= 2147483647: raise ValueError('invalid capacity')
    return value
epoch = lp['hostEpoch']
if not isinstance(epoch,list) or len(epoch)!=3: raise ValueError('invalid hostEpoch')
caps = web['caps']
meta = dict(schema='lakeport.windows-app/2',name=name,title=title,bundleId=bundle,
            hostEpoch=[u32(x) for x in epoch],publicCap=capacity(caps['publicCap'],56),heldCap=capacity(caps['heldCap'],0),
            width=dimension('LAKEPORT_WIN_WIDTH',1280),height=dimension('LAKEPORT_WIN_HEIGHT',800),stylesheet='bundle.lpcss')
output.write_text(json.dumps(meta,ensure_ascii=False,indent=2)+'\n')
