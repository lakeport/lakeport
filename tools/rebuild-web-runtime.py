#!/usr/bin/env python3
"""Copy trusted runtime inputs and correct Wasm32 List.nil in owned source."""
import pathlib, json, shutil, subprocess, shlex, os, hashlib, fcntl, argparse
P=pathlib.Path
parser=argparse.ArgumentParser(__doc__)
parser.add_argument('--config', default=os.environ.get('LAKEPORT_TOOLCHAIN_CONFIG',str(P(__file__).resolve().parents[1]/'.lakeport/toolchain.json')))
parser.add_argument('--out', default=str(P(os.environ.get('XDG_CACHE_HOME',str(P.home()/'.cache')))/'lakeport/tasks/runtime-closure'))
args=parser.parse_args()
cfg=json.loads(P(args.config).read_text()); base=P(args.out).resolve()
if base==P('/dev/shm') or P('/dev/shm') in base.parents: raise RuntimeError('runtime rebuild requires disk-backed task storage')
(base/'tmp').mkdir(parents=True,exist_ok=True)
out=base/'runtime'; shared=P(cfg.get('webRuntimeSource',cfg['webrtDir'])); em=P(cfg['emsdkDir'])/'upstream/emscripten'
cache=base/'em-cache'
if not cache.exists(): shutil.copytree(cfg['emCacheSource'],cache)
os.environ.update(TMPDIR=str(base/'tmp'),EM_CACHE=str(cache),EMCC_CORES='1')
def sha(p): return hashlib.sha256(P(p).read_bytes()).hexdigest()
def run(args): print(shlex.join(map(str,args)),flush=True); subprocess.run(list(map(str,args)),check=True)
for x in ['build/include','build/leanrt','build/init','build/libuv','src/lean4/src']:
    shutil.copytree(shared/x,out/x,dirs_exist_ok=True)
original_archive_sha256=sha(shared/'build/leanrt/libleanrt.a')
f=out/'src/lean4/src/runtime/object.cpp'; before=sha(f); text=f.read_text(); old='obj_res  r = lean_box_uint32(0);'; assert text.count(old)==1; f.write_text(text.replace(old,'obj_res  r = lean_box(0);'))
locks=[open(x,'a') for x in ['/dev/shm/lakeport-pure-compile.lock','/tmp/lakeport-lean-build.lock']]
for lock in locks: fcntl.flock(lock,fcntl.LOCK_EX)
flags=shlex.split((out/'build/leanrt/cxxflags.txt').read_text()); obj=out/'build/leanrt/object.cpp.o'; archive=out/'build/leanrt/libleanrt.a'
run([em/'em++',*flags,'-I'+str(out/'build/include'),'-I'+str(out/'src/lean4/src'),'-c',f,'-o',obj]); run([em/'emar','rD',archive,obj])
assert obj.read_bytes()[:4] == b'\x00asm', 'expected Wasm object'
assert subprocess.check_output([str(em/'emar'),'p',str(archive),'object.cpp.o']) == obj.read_bytes(), 'archive member mismatch'
# Exercise the rebuilt object itself through the runtime archive, no wrapping.
probe=out/'probe.c'; probe.write_text('''#include <lean/lean.h>
#include <assert.h>
extern void lean_initialize_runtime_module(void);
int main() {
 lean_initialize_runtime_module();
 lean_object *s=lean_mk_string("A\\xce\\xbb\\xf0\\x9f\\x99\\x82");
 lean_object *xs=lean_string_data(s), *p=xs;
 unsigned expected[]={65,955,128578};
 for(unsigned i=0;i<3;i++){assert(!lean_is_scalar(p)); assert(lean_unbox_uint32(lean_ctor_get(p,0))==expected[i]); p=lean_ctor_get(p,1);}
 assert(lean_is_scalar(p)); assert(lean_unbox(p)==0); lean_dec(xs);
 lean_object *empty=lean_string_data(lean_mk_string("")); assert(lean_is_scalar(empty)); assert(lean_unbox(empty)==0);
 return 0;
}
''')
run([em/'emcc','-O2','-fwasm-exceptions','-I'+str(out/'build/include'),probe,out/'build/init/libInit.a',archive,out/'build/libuv/libuv.a','-sENVIRONMENT=node','-sSINGLE_FILE=1','-sEXIT_RUNTIME=1','-o',out/'probe.js'])
run(['node',out/'probe.js'])
(out/'receipt.json').write_text(json.dumps(dict(original_archive_sha256=original_archive_sha256,original_source=str(shared/'src/lean4/src/runtime/object.cpp'),original_source_sha256=before,patched_source_sha256=sha(f),archive_sha256=sha(archive),object_sha256=sha(obj),probe='Unicode A λ 🙂 and empty List.nil scalar passed',trust='Upstream runtime and C++ compiler remain trusted; one source correction, no symbol wrapper'),indent=2)+'\n')
