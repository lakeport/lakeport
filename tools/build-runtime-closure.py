#!/usr/bin/env python3
"""Build current repository runtime modules; never read historical Lakeport oleans.

Outputs a hash-bound receipt, native/Wasm archives, and fresh oleans. A failed
compilation leaves no accepted receipt. Use --root to build an independent subset.
"""
import argparse, hashlib, json, os, pathlib, re, shlex, shutil, subprocess, sys, time
P = pathlib.Path
p = argparse.ArgumentParser(__doc__)
p.add_argument('--config', default=os.environ.get('LAKEPORT_TOOLCHAIN_CONFIG', str(P(__file__).resolve().parents[1]/'.lakeport/toolchain.json')))
def _default_cache_home():
    xdg = os.environ.get('XDG_CACHE_HOME')
    if xdg:
        return P(xdg)
    home = os.environ.get('HOME') or os.environ.get('USERPROFILE')
    return (P(home) if home else P.home()) / '.cache'

p.add_argument('--out', default=str(_default_cache_home()/'lakeport/tasks/runtime-closure'))
p.add_argument('--cli-olean', help='fresh CLI olean directory containing WasmNatLit')
p.add_argument('--olean-only', action='store_true', help='compile Lean modules for editor use without emitting runtime archives')
p.add_argument('--root', action='append')
a = p.parse_args(); repo = P(__file__).resolve().parents[1]; cfg = json.loads(P(a.config).read_text(encoding='utf-8')); out = P(a.out).resolve()
if out == P('/dev/shm') or P('/dev/shm') in out.parents: raise RuntimeError('runtime closure requires disk-backed task storage')
out.mkdir(parents=True, exist_ok=True); (out/'tmp').mkdir(exist_ok=True)
os.environ['TMPDIR'] = str(out/'tmp'); os.environ['EMCC_CORES'] = '1'
tc = P(cfg['leanTcDir'])
legacy_locks = (P('/dev/shm/lakeport-pure-compile.lock'), P('/tmp/lakeport-lean-build.lock'))
if os.environ.get('LAKEPORT_LOCK_DIR'):
    lock_dir = P(os.environ['LAKEPORT_LOCK_DIR'])
    lock_dir.mkdir(parents=True, exist_ok=True)
    locks = (lock_dir/'pure-compile.lock', lock_dir/'lean-build.lock')
elif os.environ.get('LAKEPORT_HERMETIC') != '1' and all(lock.is_file() for lock in legacy_locks):
    locks = legacy_locks
else:
    lock_dir = _default_cache_home() / 'lakeport/locks'
    lock_dir.mkdir(parents=True, exist_ok=True)
    locks = (lock_dir/'pure-compile.lock', lock_dir/'lean-build.lock')

def sha(p): return hashlib.sha256(P(p).read_bytes()).hexdigest()

def _pid_alive(pid):
    if pid <= 0: return False
    if sys.platform == 'win32':
        import ctypes
        k32 = ctypes.windll.kernel32
        h = k32.OpenProcess(0x1000, False, pid)
        if not h:
            return False
        try:
            code = ctypes.c_ulong(0)
            if not k32.GetExitCodeProcess(h, ctypes.byref(code)):
                return False
            return code.value == 259
        finally:
            k32.CloseHandle(h)
    try:
        os.kill(pid, 0)
        return True
    except PermissionError:
        return True
    except OSError:
        return False

def _lockdir_for(lp):
    s = str(lp)
    return P(s[:-5] + '.lockdir') if s.endswith('.lock') else P(s + '.lockdir')

def _acquire_lockdir(ld):
    ld.parent.mkdir(parents=True, exist_ok=True)
    mypid = os.getpid()
    while True:
        try:
            os.mkdir(ld)
            tmp = ld / f'.pid.{mypid}.tmp'
            tmp.write_text(f'{mypid}\n', encoding='utf-8')
            os.replace(tmp, ld / 'pid')
            return
        except FileExistsError:
            pid_file = ld / 'pid'
            holder = None
            for _ in range(5):
                if pid_file.is_file():
                    raw = pid_file.read_text(encoding='utf-8').strip()
                    if raw.isdigit():
                        holder = int(raw)
                        break
                time.sleep(0.02)
            if holder is not None and not _pid_alive(holder):
                rec = P(str(ld) + '.recover')
                try:
                    os.mkdir(rec)
                    try:
                        raw2 = pid_file.read_text(encoding='utf-8').strip() if pid_file.is_file() else ''
                        if raw2.isdigit() and int(raw2) == holder and not _pid_alive(holder):
                            shutil.rmtree(ld, ignore_errors=True)
                    finally:
                        shutil.rmtree(rec, ignore_errors=True)
                    continue
                except FileExistsError:
                    pass
            time.sleep(0.1)

def _release_lockdir(ld):
    try:
        pid_file = ld / 'pid'
        if not pid_file.is_file() or pid_file.read_text(encoding='utf-8').strip() == str(os.getpid()):
            shutil.rmtree(ld, ignore_errors=True)
    except OSError:
        pass

def run(cmd, **kw):
    print(shlex.join(map(str, cmd)), flush=True)
    if os.path.exists('/usr/bin/flock'):
        subprocess.run(['/usr/bin/flock', str(locks[0]), '/usr/bin/flock', str(locks[1]), *map(str, cmd)],
                       check=True, **kw)
    else:
        ld0, ld1 = _lockdir_for(locks[0]), _lockdir_for(locks[1])
        _acquire_lockdir(ld0)
        try:
            _acquire_lockdir(ld1)
            try:
                subprocess.run(list(map(str, cmd)), check=True, **kw)
            finally:
                _release_lockdir(ld1)
        finally:
            _release_lockdir(ld0)

def _pstr(path):
    return P(path).as_posix()

IS_WIN = sys.platform == 'win32'
EXE_EXT = '.exe' if IS_WIN else ''
BAT_EXT = '.bat' if IS_WIN else ''
LEAN_BIN = tc / ('bin/lean' + EXE_EXT)
mods = {}
for pkg in sorted((repo/'packages').iterdir()):
    if not pkg.is_dir(): continue
    for base in (pkg, pkg/'src'):
        if not base.is_dir(): continue
        for top in base.glob('Lakeport*'):
            files = [top] if top.suffix == '.lean' else sorted(top.rglob('*.lean')) if top.is_dir() else []
            for src in files:
                name = '.'.join(src.relative_to(base).with_suffix('').parts)
                if name in mods and mods[name] != src: raise RuntimeError('duplicate module '+name)
                mods[name] = src
upstream = {}; imports = {}; snapshots = {}; order = []; visiting = set(); split_modules = {}
def visit(m):
    if m == 'Lean' or m.startswith('Lean.'): raise RuntimeError('runtime Lean import: '+m)
    if m in imports: return
    if m not in mods:
        if m == 'Init' or m.startswith('Init.') or m == 'Std' or m.startswith('Std.'):
            f = tc/'lib/lean'/P(*m.split('.')).with_suffix('.olean')
            if not f.exists(): raise RuntimeError('missing upstream '+m)
            if _pstr(f) in upstream: return
            upstream[_pstr(f)] = sha(f)
            for companion in (P(str(f)+'.private'), P(str(f)+'.server'), f.with_suffix('.ir'), f.with_suffix('.ir.sig')):
                if companion.exists(): upstream[_pstr(companion)] = sha(companion)
            upstream_src = tc/'src/lean'/P(*m.split('.')).with_suffix('.lean')
            if not upstream_src.exists(): raise RuntimeError('missing upstream source inventory '+m)
            upstream[_pstr(upstream_src)] = sha(upstream_src)
            text = upstream_src.read_text(encoding='utf-8')
            # Installed upstream sources are audited as well as their oleans.
            text = re.sub(r'/\-.*?\-/', '', text, flags=re.S)
            for line in text.splitlines():
                match = re.match(r'\s*(?:(?:public|private|meta)\s+)*import\s+(.+)', line)
                if match:
                    for dep in match[1].split('--')[0].split():
                        if dep != 'all': visit(dep)
            return
        raise RuntimeError('no actual repository source: '+m)
    if m in visiting: raise RuntimeError('import cycle '+m)
    visiting.add(m); src = mods[m]; text = src.read_text(encoding='utf-8'); snapshots[m] = sha(src)
    # Lean nested comments are removed before recognizing header import commands.
    text = re.sub(r'--[^\n]*', '', text); depth=0; i=0; clean=''
    while i < len(text):
        if text[i:i+2]=='/-': depth+=1; i+=2
        elif depth and text[i:i+2]=='-/': depth-=1; i+=2
        else:
            if not depth: clean+=text[i]
            elif text[i]=='\n': clean+='\n'
            i+=1
    split_modules[m] = bool(re.search(r'^\s*module\s*$', clean, re.M))
    deps=[]
    for line in clean.splitlines():
        match=re.match(r'\s*(?:public\s+|private\s+)?import\s+(.+)',line)
        if match: deps += match[1].split()
    for dep in deps: visit(dep)
    imports[m]=deps; visiting.remove(m); order.append(m)
roots=a.root or ['LakeportWeb.Entry2.Root','LakeportStyle']
for root in roots: visit(root)
if a.olean_only:
    if (out/'receipt.json').exists() or (out/'progress.json').exists():
        p.error('--olean-only requires an output directory separate from runtime archives')
    lib = out/'lib'
    env = dict(os.environ, LEAN_PATH=str(lib))
    for m in order:
        src = mods[m]
        rel = P(*m.split('.'))
        ole = (lib/rel).with_suffix('.olean')
        ole.parent.mkdir(parents=True, exist_ok=True)
        run([LEAN_BIN, '-j1', '--root='+str(src.parents[len(rel.parts)-1]), '-o', ole, src], env=env)
    for m, digest in snapshots.items():
        if sha(mods[m]) != digest:
            raise RuntimeError('source changed: '+m)
    print(f'Compiled {len(order)} Lean modules for editor use in {lib}')
    raise SystemExit(0)

if not a.cli_olean:
    p.error('--cli-olean is required when building runtime archives')
cache = out/'em-cache'
if not cache.exists():
    shutil.copytree(cfg['emCacheSource'], cache)
os.environ['EM_CACHE'] = str(cache)
em = P(cfg['emsdkDir'])/'upstream/emscripten'
em_cfg = P(cfg['emsdkDir'])/'.emscripten'
if em_cfg.is_file() and 'EM_CONFIG' not in os.environ:
    os.environ['EM_CONFIG'] = str(em_cfg)
node_dir = P(cfg['emsdkDir'])/'node/16.20.0_64bit/bin'
if node_dir.is_dir():
    os.environ['PATH'] = str(node_dir)+os.pathsep+os.environ['PATH']

for d in ('lib','c','w32','obj','native/obj/plain','archives'): (out/d).mkdir(parents=True,exist_ok=True)
receipt=out/'receipt.json'
progress=out/'progress.json'
previous = json.loads((receipt if receipt.exists() else progress).read_text(encoding='utf-8')) if receipt.exists() or progress.exists() else {}
previous_rows = {r['module']:r for r in previous.get('modules',[])}
if receipt.exists(): receipt.unlink()
runner=out/'Lower.lean'; runner.write_text('import LakeportCli.WasmNatLit\ndef main (args : List String) : IO Unit := do\n  match args with\n  | [i, o] => let _ ← LakeportCli.WasmNatLit.lowerFile i o; pure ()\n  | _ => throw (IO.userError "input output required")\n', encoding='utf-8')
flags_raw = (P(cfg['webrtDir'])/'build/init/cflags.txt').read_text(encoding='utf-8').replace('/dev/shm/lakeport-web-runtime', _pstr(cfg['webrtDir'])).replace('\\', '/')
flags = shlex.split(flags_raw)
if sys.platform == 'darwin':
    lean_shared = tc/'lib/lean/libleanshared.dylib'
elif IS_WIN:
    lean_shared = tc/'bin/libleanshared.dll'
else:
    lean_shared = tc/'lib/lean/libleanshared.so'
emcc_bin = em / ('emcc.py' if IS_WIN else 'emcc')
emar_bin = em / ('emar.py' if IS_WIN else 'emar')
emcc_cmd = [sys.executable, str(emcc_bin)] if IS_WIN else [str(emcc_bin)]
emar_cmd = [sys.executable, str(emar_bin)] if IS_WIN else [str(emar_bin)]
em_clang = em.parent / ('bin/clang' + EXE_EXT)
cc_bin = None if IS_WIN else shutil.which('cc')
tool_inputs = [LEAN_BIN, lean_shared, emcc_bin, emar_bin, em_clang, P(a.cli_olean)/'LakeportCli/WasmNatLit.olean', repo/'packages/lakeport-cli/src/LakeportCli/WasmNatLit.lean']
if cc_bin:
    tool_inputs.append(P(cc_bin))
tool_inputs += [P(cfg['webrtDir'])/'build/init/cflags.txt']
for include in (tc/'include', P(cfg['webrtDir'])/'build/include'):
    tool_inputs += sorted(f for f in include.rglob('*') if f.is_file())
tool_hashes = {_pstr(f):sha(f) for f in tool_inputs}
rows=[]
dep_keys={}
for m in order:
    dep_keys[m]=hashlib.sha256(json.dumps([snapshots[m], [(d,dep_keys.get(d,upstream)) for d in imports[m]]],sort_keys=True).encode()).hexdigest()
for m in order:
    src=mods[m]; rel=P(*m.split('.')); ole=(out/'lib'/rel).with_suffix('.olean'); ole.parent.mkdir(parents=True,exist_ok=True)
    c=out/'c'/(m+'.c'); w=out/'w32'/(m+'.c'); obj=out/'obj'/(m+'.o'); native=out/'native/obj/plain'/(m+'.o')
    companions=(P(str(ole)+'.private'),P(str(ole)+'.server'),ole.with_suffix('.ir'),ole.with_suffix('.ir.sig')) if split_modules[m] else ()
    outputs=(ole,*companions,c,w,obj) if IS_WIN else (ole,*companions,c,w,obj,native)
    cached=previous_rows.get(m,{})
    if previous.get('tools_sha256')==tool_hashes and cached.get('dependency_sha256')==dep_keys[m] and set(cached.get('artifacts',{}))==set(map(_pstr,outputs)) and all(P(f).exists() and sha(f)==h for f,h in cached.get('artifacts',{}).items()):
        print('verified cache '+m,flush=True); cached['dependency_sha256']=dep_keys[m]; rows.append(cached); continue
    env=dict(os.environ,LEAN_PATH=str(out/'lib'))
    run([LEAN_BIN,'-j1','--root='+str(src.parents[len(rel.parts)-1]),'-o',ole,'-c',c,src],env=env)
    run([LEAN_BIN,'--run',runner,c,w],env=dict(os.environ,LEAN_PATH=a.cli_olean))
    run([*emcc_cmd,*flags,'-DLEAN_EMSCRIPTEN','-c',w,'-o',obj])
    if not IS_WIN:
        run(['cc','-O2','-fPIC','-I'+str(tc/'include'),'-c',c,'-o',native])
    if sha(src)!=snapshots[m]: raise RuntimeError('source changed during build: '+m)
    rows.append(dict(module=m,dependency_sha256=dep_keys[m],source=_pstr(src),source_sha256=snapshots[m],imports=imports[m],artifacts={_pstr(f):sha(f) for f in outputs}))
    progress.write_text(json.dumps(dict(modules=rows,tools_sha256=tool_hashes),indent=2)+'\n', encoding='utf-8')
for f,h in tool_hashes.items():
    if sha(f)!=h: raise RuntimeError('build tool changed: '+f)
for m,h in snapshots.items():
    if sha(mods[m])!=h: raise RuntimeError('source changed: '+m)
# Remove only obsolete owned module outputs before exposing a new base directory.
expected = {f for row in rows for f in row['artifacts'] if P(f).is_relative_to(out/'lib')}
for old in (out/'lib').rglob('*'):
    if old.is_file() and _pstr(old) not in expected: old.unlink()
for old in sorted((out/'lib').rglob('*'), key=lambda p: len(p.parts), reverse=True):
    if old.is_dir() and not any(old.iterdir()): old.rmdir()
for old in (out/'native/obj/plain').glob('*.o'):
    if old.name not in {m+'.o' for m in order}: old.unlink()
wasm=out/'archives/libComponentEntry2Closure.a'; native=out/'archives/libComponentEntry2Closure_linux.a'
for archive in (wasm,native):
    if archive.exists(): archive.unlink()
run([*emar_cmd,'rcsD',wasm,*[out/'obj'/(m+'.o') for m in order]])
archives_list = [wasm]
if not IS_WIN:
    if sys.platform == 'darwin':
        run(['libtool','-static','-D','-o',native,*[out/'native/obj/plain'/(m+'.o') for m in order]])
    else:
        run(['ar','rcsD',native,*[out/'native/obj/plain'/(m+'.o') for m in order]])
    archives_list.append(native)
old_arch_cfg = cfg.get('closureArchive')
old_archive = dict(path=old_arch_cfg, sha256=sha(old_arch_cfg)) if old_arch_cfg and P(old_arch_cfg).is_file() else None
receipt.write_text(json.dumps(dict(schema='lakeport.current-runtime-closure/1',roots=roots,modules=rows,lean_imports=[],tools_sha256=tool_hashes,upstream_olean_sha256=upstream,old_archive=old_archive,archives={_pstr(f):sha(f) for f in archives_list},builder_sha256=sha(__file__),proof_validation='Compilation is not an axiom audit; sorry warnings and runtime conformance remain separate gates',trust='Lean compiler, WasmNatLit lowering, native/Wasm compilers and upstream Init/Std runtime remain trusted'),indent=2)+'\n', encoding='utf-8')
print('ACCEPTED '+str(receipt))
