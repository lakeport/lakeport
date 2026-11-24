#!/usr/bin/env python3
"""Bounded full-CLI split admission checks against an observed build receipt."""
from pathlib import Path
import argparse
import os,sys,shutil,json
parser=argparse.ArgumentParser(description=__doc__)
for option in ['work-dir','cli-bin','receipt','toolchain','build-manifest','em-cache-source']:
 parser.add_argument('--'+option, required=True, type=Path)
args=parser.parse_args()
repo=Path(__file__).resolve().parents[3]
base=Path('/home/ubuntu/.cache/lakeport/tasks').resolve()
out=args.work_dir.resolve()
if base not in out.parents or out.exists():
 raise ValueError('work-dir must be fresh and under the disk-backed task root')
sys.path.insert(0,str(repo/'tools/proof-audit'));import audit
initial=audit.check_resource_guard(11,base);cap=384*1024**2
assert shutil.disk_usage(base).free-cap>=10*1024**3
out.mkdir(exist_ok=False);(out/'tmp').mkdir()
cli=args.cli_bin.resolve();cli_sha=audit.sha256_file(cli)
original_config=args.toolchain.resolve()
config=json.loads(original_config.read_text());config['emCacheSource']=str(out/'em-cache')
shutil.copytree(args.em_cache_source.resolve(),out/'em-cache',symlinks=True)
(out/'toolchain.json').write_text(json.dumps(config,indent=2)+'\n')
source=repo/'examples/benchmark-conformance'
assert source.exists()
project=out/'project'
shutil.copytree(source,project,ignore=shutil.ignore_patterns('.lakeport','dist','node_modules','.git'))
env=os.environ.copy()
for k in list(env):
 if k.startswith('LAKEPORT_') or k in ['LEAN_PATH','LEAN_CC','LD_PRELOAD','LD_AUDIT','CPATH','C_INCLUDE_PATH','CPLUS_INCLUDE_PATH','EM_CACHE','NODE_OPTIONS']:env.pop(k,None)
env.update(TMPDIR=str(out/'tmp'),LEAN_NUM_THREADS='1',OMP_NUM_THREADS='1',OPENBLAS_NUM_THREADS='1',EMCC_CORES='1',LAKEPORT_JOBS='1',LAKEPORT_LEAN_JOBS='1',LAKEPORT_REPO=str(repo),LAKEPORT_CLI_DIR=str(repo/'packages/lakeport-cli'),LAKEPORT_TOOLCHAIN_CONFIG=str(out/'toolchain.json'),LAKEPORT_RUNTIME_CACHE_DIR=str(out/'runtime-cache'),LAKEPORT_TASK_DIR=str(out/'cli-task'))
def guard():
 audit.check_resource_guard(initial['cgroup_oom_kill'],out)
 used=sum(p.stat().st_blocks*512 for p in out.rglob('*') if p.is_file() and not p.is_symlink())
 assert used<=cap and shutil.disk_usage(out).free-(cap-used)>=10*1024**3
 assert audit.sha256_file(cli)==cli_sha
 return True
def run(name,args,ok=True):
 r=audit.run_bounded(list(map(str,args)),env,timeout_s=300,rss_limit_mb=3072,cwd=repo,resource_guard=guard)
 (out/(name+'.json')).write_text(json.dumps(r,indent=2)+'\n');print(name,r['ok'],r['stdout'][-1000:],r['stderr'][-1000:],flush=True)
 assert r['ok']==ok and not r.get('killed_reason'),name
 return r
run('strict-cli-receipt',['node','packages/lakeport-cli/tests/check_initializer_cli_receipt.mjs',repo,cli,args.receipt.resolve(),original_config,args.build_manifest.resolve()])
r=run('version',[cli,'--version']);assert 'Lean 4.35.0 native' in r['stdout'] and 'ELF' not in r['stdout']
run('binaryen-framework',[cli,'test','--framework','-k','split_multi_chunk_binaryen'])
# Exercise the real productive application split before injecting a tool refusal.
run('disabled-build',[cli,'build','web',project,'--no-split'])
manifest=project/'dist/web/hydration-manifest.json'
assert json.loads(manifest.read_text())['splitting_mode']=='eager-core'
run('productive-required-build',[cli,'build','web',project,'--split'])
assert json.loads(manifest.read_text())['splitting_mode']=='wasm-split-deferred'
# Facade the SDK with read-only symlinks; replace only wasm-split in this private facade.
real_sdk=Path(config['emsdkDir']);facade=out/'failing-sdk';facade.mkdir();(facade/'upstream').mkdir()
for child in real_sdk.iterdir():
 if child.name != 'upstream':(facade/child.name).symlink_to(child,target_is_directory=child.is_dir())
for child in (real_sdk/'upstream').iterdir():
 if child.name != 'bin':(facade/'upstream'/child.name).symlink_to(child,target_is_directory=child.is_dir())
(facade/'upstream/bin').mkdir()
for child in (real_sdk/'upstream/bin').iterdir():
 if child.name != 'wasm-split':(facade/'upstream/bin'/child.name).symlink_to(child,target_is_directory=child.is_dir())
failing=facade/'upstream/bin/wasm-split'
failing.write_text('#!/bin/sh\nif [ "${1-}" = "--version" ]; then echo "controlled Binaryen split failure"; exit 0; fi\necho "intentional CLI split refusal" >&2\nexit 47\n');failing.chmod(0o700)
config['emsdkDir']=str(facade);(out/'toolchain.json').write_text(json.dumps(config,indent=2)+'\n')
manifest.unlink()
r=run('required-build-refused',[cli,'build','web',project,'--split'],False)
combined=r['stdout']+r['stderr'];assert 'hydration manifest failed: required Wasm split was not produced: split-failed' in combined and 'intentional CLI split refusal' in combined
assert not manifest.exists() and 'lakeport build web (debug): ok' not in combined
with (project/'lakefile.toml').open('a') as f:f.write('\nsplit = true\n')
r=run('configured-required-build-refused',[cli,'build','web',project],False)
assert 'required Wasm split was not produced: split-failed' in r['stdout']+r['stderr']
assert not manifest.exists()
run('override-disabled-build',[cli,'build','web',project,'--no-split'])
assert json.loads(manifest.read_text())['splitting_mode']=='eager-core'
(out/'acceptance.json').write_text(json.dumps({'ok':True,'cli_sha256':cli_sha,'source_sha':__import__('subprocess').check_output(['git','rev-parse','HEAD'],cwd=repo,text=True).strip(),'resources_after':audit.read_resources(out),'scope':'observed full CLI; real Binaryen emitter plus real WebBuild productive split, required/configured tool refusal and disabled override'},indent=2)+'\n')
