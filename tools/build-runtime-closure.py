#!/usr/bin/env python3
"""Build current repository runtime modules; never read historical Lakeport oleans.

Outputs a hash-bound receipt, native/Wasm archives, and fresh oleans. A failed
compilation leaves no accepted receipt. Use --root to build an independent subset.
"""
import argparse, contextlib, errno, hashlib, json, os, pathlib, re, shlex, shutil, subprocess, sys, time, uuid
try:
    import fcntl  # POSIX only; Windows always uses the lockdir backend
except ImportError:  # pragma: no cover - Windows
    fcntl = None
IS_WIN = sys.platform == 'win32'

P = pathlib.Path

DEFAULT_LOCK_WAIT_SEC = 900
DEFAULT_LOCK_REPORT_SEC = 10
DEFAULT_YIELD_EVERY = 10
DEFAULT_YIELD_SEC = 1.0


def _assert_disk_backed_abs_dir(raw, label):
    p = P(raw)
    if not p.is_absolute():
        raise ValueError(f'{label} must be an absolute path: {raw!r}')
    norm = P(os.path.normpath(str(p)))
    if norm == P('/dev/shm') or P('/dev/shm') in norm.parents:
        raise ValueError(f'refusing /dev/shm path for {label}: {raw!r}')
    resolved = p.resolve()
    if resolved == P('/dev/shm') or P('/dev/shm') in resolved.parents:
        raise ValueError(f'refusing /dev/shm path for {label}: {raw!r} -> {resolved}')
    return norm


def canonical_compile_locks(env=None):
    env = os.environ if env is None else env
    override = (env.get('LAKEPORT_LOCK_DIR') or '').strip()
    if override:
        lock_dir = _assert_disk_backed_abs_dir(override, 'LAKEPORT_LOCK_DIR')
    else:
        cache_home_raw = (env.get('XDG_CACHE_HOME') or '').strip() or str(P.home() / '.cache')
        cache_home = _assert_disk_backed_abs_dir(cache_home_raw, 'XDG_CACHE_HOME')
        lock_dir = cache_home / 'lakeport/locks'
    return (lock_dir / 'pure-compile.lock', lock_dir / 'lean-build.lock')


def canonical_compile_lockdirs(locks):
    return tuple(
        P(str(lp)[:-5] + '.lockdir') if str(lp).endswith('.lock') else P(str(lp) + '.lockdir')
        for lp in locks
    )


def _lock_wait_sec(override=None):
    if override is not None:
        return max(0, int(override))
    raw = os.environ.get('LAKEPORT_COMPILE_LOCK_WAIT_SEC', '').strip()
    if raw:
        val = int(raw)
        if val < 0:
            raise ValueError(f'invalid LAKEPORT_COMPILE_LOCK_WAIT_SEC={raw!r}')
        return val
    return DEFAULT_LOCK_WAIT_SEC


def _lock_report_sec():
    raw = os.environ.get('LAKEPORT_COMPILE_LOCK_REPORT_WAIT_SEC', '').strip()
    if raw:
        try:
            return max(0, int(raw))
        except ValueError:
            pass
    return DEFAULT_LOCK_REPORT_SEC


def _yield_config():
    every = DEFAULT_YIELD_EVERY
    raw_every = os.environ.get('LAKEPORT_LOCK_YIELD_EVERY', '').strip()
    if raw_every:
        every = max(1, int(raw_every))
    sec = DEFAULT_YIELD_SEC
    raw_sec = os.environ.get('LAKEPORT_LOCK_YIELD_SEC', '').strip()
    if raw_sec:
        sec = max(1.0, float(raw_sec))
    return every, sec


def _flock_holder_info(paths):
    if not P('/proc/locks').is_file():
        return ''
    targets = set()
    for path in paths:
        try:
            st = os.stat(path)
            targets.add(f'{os.major(st.st_dev):02x}:{os.minor(st.st_dev):02x}:{st.st_ino}')
        except OSError:
            pass
    if not targets:
        return ''
    try:
        with open('/proc/locks', 'r', encoding='utf-8', errors='replace') as fh:
            for line in fh:
                if 'FLOCK' not in line:
                    continue
                parts = line.split()
                if len(parts) < 6 or parts[5] not in targets:
                    continue
                pid = parts[4]
                cmd = ''
                try:
                    raw = P(f'/proc/{pid}/cmdline').read_bytes().rstrip(b'\x00')
                    cmd = raw.replace(b'\x00', b' ').decode('utf-8', 'replace').strip()[:200]
                except OSError:
                    pass
                return f'{pid} {cmd}'.strip()
    except OSError:
        pass
    return ''


def _proc_start_time(pid):
    # Linux /proc/<pid>/stat start-time ticks. On darwin there is no /proc, so
    # this raises FileNotFoundError ('DEAD') and _owner_verified_dead re-checks
    # os.kill(pid, 0), making darwin reclaim safely death-only.
    stat_path = P(f'/proc/{pid}/stat')
    try:
        data = stat_path.read_text(encoding='utf-8', errors='replace')
    except FileNotFoundError:
        return 'DEAD'
    except PermissionError:
        return 'UNKNOWN'
    except OSError as e:
        return 'DEAD' if e.errno in (errno.ENOENT, errno.ESRCH) else 'UNKNOWN'
    rparen = data.rfind(')')
    if rparen < 0 or rparen + 2 >= len(data):
        return 'UNKNOWN'
    fields = data[rparen + 2:].split()
    if len(fields) <= 19:
        return 'UNKNOWN'
    return 'OK:' + fields[19]


def _read_lockdir_owner(owner_path):
    try:
        raw = P(owner_path).read_text(encoding='utf-8', errors='replace')
    except OSError:
        return None
    fields = {}
    for line in raw.splitlines():
        if '=' in line:
            k, v = line.split('=', 1)
            fields[k.strip()] = v.strip()
    try:
        pid = int(fields.get('pid', ''))
    except ValueError:
        return None
    start_time = fields.get('start_time', '')
    token = fields.get('token', '')
    if pid <= 0 or not start_time or not token:
        return None
    pgids = []
    raw_pgids = fields.get('pgids', '').strip()
    if raw_pgids:
        for seg in raw_pgids.split(','):
            s = seg.strip()
            if not s:
                continue
            try:
                pg = int(s)
            except ValueError:
                return None
            if pg <= 0:
                return None
            pgids.append(pg)
    return {'pid': pid, 'start_time': start_time, 'token': token, 'cmd': fields.get('cmd', ''), 'pgids': pgids}


_LSTART_RE = re.compile(r'^[A-Za-z]{3} [A-Za-z]{3} [0-9]{1,2} [0-9]{2}:[0-9]{2}:[0-9]{2} [0-9]{4}$')


def _normalize_start_time_ws(value):
    return ' '.join(str(value or '').split())


def _classify_start_time(value):
    norm = _normalize_start_time_ws(value)
    if not norm:
        return 'unknown'
    if norm.isdigit() and norm.isascii():
        return 'digits'
    if '.' in norm:
        parts = norm.split('.')
        if len(parts) == 2 and all(p and p.isdigit() and p.isascii() for p in parts):
            return 'sec_usec'
    if _LSTART_RE.match(norm):
        return 'lstart'
    return 'unknown'


def _start_time_indicates_reuse(recorded, probed):
    r_norm = _normalize_start_time_ws(recorded)
    p_norm = _normalize_start_time_ws(probed)
    kr = _classify_start_time(r_norm)
    kp = _classify_start_time(p_norm)
    return kr != 'unknown' and kr == kp and r_norm != p_norm


def _win32_pid_is_alive(pid):
    """Windows-safe process liveness probe via OpenProcess/GetExitCodeProcess (never os.kill)."""
    try:
        import ctypes
        PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
        STILL_ACTIVE = 259
        ERROR_INVALID_PARAMETER = 87
        k32 = ctypes.WinDLL('kernel32', use_last_error=True)
        handle = k32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, int(pid))
        if not handle:
            return ctypes.get_last_error() != ERROR_INVALID_PARAMETER
        try:
            code = ctypes.c_ulong(0)
            if not k32.GetExitCodeProcess(handle, ctypes.byref(code)):
                return True
            return code.value == STILL_ACTIVE
        finally:
            k32.CloseHandle(handle)
    except Exception:
        return True


def _owner_verified_dead(owner):
    if os.name == 'nt' or sys.platform == 'win32':
        if owner.get('pgids'):
            return False
        return not _win32_pid_is_alive(owner['pid'])
    for pg in owner.get('pgids', ()):
        try:
            os.kill(-pg, 0)
            return False
        except ProcessLookupError:
            continue
        except PermissionError:
            return False
        except OSError as e:
            if e.errno == errno.ESRCH:
                continue
            return False
    pid = owner['pid']
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return True
    except PermissionError:
        return False
    except OSError as e:
        return e.errno == errno.ESRCH
    probe = _proc_start_time(pid)
    if probe == 'DEAD':
        # On darwin there is no /proc so _proc_start_time returns 'DEAD'; this
        # second os.kill(pid, 0) re-check keeps darwin start-time reclaim death-only.
        try:
            os.kill(pid, 0)
            return False
        except ProcessLookupError:
            return True
        except OSError:
            return False
    if probe.startswith('OK:'):
        cur = probe[3:]
        return _start_time_indicates_reuse(owner['start_time'], cur)
    return False


def _remove_lockdir_if_token(ld, expected_token, is_release=False):
    owner_path = ld / 'owner'
    obs = _read_lockdir_owner(owner_path)
    if is_release and obs is None:
        for _ in range(20):
            if not ld.exists():
                return False
            time.sleep(0.01)
            obs = _read_lockdir_owner(owner_path)
            if obs is not None:
                break
    if obs is None or obs['token'] != expected_token:
        return False
    cid = f'{os.getpid()}-{uuid.uuid4().hex[:12]}'
    claim_path = ld / f'.owner.claim.{cid}'
    try:
        os.rename(owner_path, claim_path)
    except OSError:
        return False
    claimed = _read_lockdir_owner(claim_path)
    if claimed is None or claimed['token'] != expected_token:
        try:
            os.rename(claim_path, owner_path)
        except OSError:
            pass
        return False
    tomb = P(f'{ld}.tombstone.{cid}')
    try:
        os.rename(ld, tomb)
    except OSError:
        return False
    shutil.rmtree(tomb, ignore_errors=True)
    return True


def _try_acquire_lockdir_once(ld, token, my_start):
    try:
        os.mkdir(ld)
    except OSError:
        return False
    tmp_owner = ld / f'.owner.tmp.{token}'
    try:
        tmp_owner.write_text(
            f'pid={os.getpid()}\nstart_time={my_start}\ntoken={token}\ncmd=build-runtime-closure.py\n',
            encoding='utf-8',
        )
        os.rename(tmp_owner, ld / 'owner')
        return True
    except OSError:
        shutil.rmtree(ld, ignore_errors=True)
        return False


class CompileLockTimeout(RuntimeError):
    """Raised when compile-lock acquisition exceeds the single bounded deadline (exit 75)."""


@contextlib.contextmanager
def acquire_compile_locks_bounded(locks, wait_sec=None, force_lockdir=False):
    """Acquire pure-compile.lock -> lean-build.lock under one bounded deadline.

    Exits/raises CompileLockTimeout (mapped to exit 75) on timeout; reports waits > 10s.
    """
    for lp in locks:
        _assert_disk_backed_abs_dir(str(P(lp).parent), 'compile lock directory')
        _assert_disk_backed_abs_dir(str(lp), 'compile lock path')

    wait_s = _lock_wait_sec(wait_sec)
    report_s = _lock_report_sec()
    flock_bin = shutil.which('flock') or ('/usr/bin/flock' if P('/usr/bin/flock').is_file() else None)
    use_lockdir = (
        force_lockdir
        or os.name == 'nt'
        or fcntl is None
        or os.environ.get('LAKEPORT_COMPILE_LOCK_BACKEND', '').strip().lower() == 'lockdir'
        or not flock_bin
    )

    start = time.monotonic()
    deadline = start + wait_s
    holder = ''

    if not use_lockdir:
        for lp in locks:
            P(lp).parent.mkdir(parents=True, exist_ok=True)
        fd0 = os.open(str(locks[0]), os.O_CREAT | os.O_RDWR, 0o644)
        fd1 = None
        try:
            os.set_inheritable(fd0, True)
            try:
                fcntl.flock(fd0, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                holder = _flock_holder_info(locks)
                rem = deadline - time.monotonic()
                if rem <= 0:
                    waited = int(time.monotonic() - start)
                    h_note = f'; holder: {holder}' if holder else ''
                    raise CompileLockTimeout(f'blocked: compile lock timeout after {waited}s ({locks[0]}{h_note})')
                res = subprocess.run([flock_bin, '-E', '75', '-w', f'{rem:.3f}', str(fd0)], pass_fds=(fd0,))
                if res.returncode != 0:
                    waited = int(time.monotonic() - start)
                    h_note = f'; holder: {holder}' if holder else ''
                    raise CompileLockTimeout(f'blocked: compile lock timeout after {waited}s ({locks[0]}{h_note})')

            fd1 = os.open(str(locks[1]), os.O_CREAT | os.O_RDWR, 0o644)
            os.set_inheritable(fd1, True)
            try:
                fcntl.flock(fd1, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                if not holder:
                    holder = _flock_holder_info(locks)
                rem = deadline - time.monotonic()
                if rem <= 0:
                    waited = int(time.monotonic() - start)
                    h_note = f'; holder: {holder}' if holder else ''
                    raise CompileLockTimeout(f'blocked: compile lock timeout after {waited}s ({locks[1]}{h_note})')
                res = subprocess.run([flock_bin, '-E', '75', '-w', f'{rem:.3f}', str(fd1)], pass_fds=(fd1,))
                if res.returncode != 0:
                    waited = int(time.monotonic() - start)
                    h_note = f'; holder: {holder}' if holder else ''
                    raise CompileLockTimeout(f'blocked: compile lock timeout after {waited}s ({locks[1]}{h_note})')

            waited = time.monotonic() - start
            if waited > report_s:
                if holder:
                    print(f'waited {int(waited)}s for compile locks (holder: {holder})', file=sys.stderr, flush=True)
                else:
                    print(f'waited {int(waited)}s for compile locks', file=sys.stderr, flush=True)
            yield
        finally:
            if fd1 is not None:
                try:
                    fcntl.flock(fd1, fcntl.LOCK_UN)
                except OSError:
                    pass
                os.close(fd1)
            try:
                fcntl.flock(fd0, fcntl.LOCK_UN)
            except OSError:
                pass
            os.close(fd0)
    else:
        lds = canonical_compile_lockdirs(locks)
        for ld in lds:
            ld.parent.mkdir(parents=True, exist_ok=True)
        my_start_probe = _proc_start_time(os.getpid())
        my_start = my_start_probe[3:] if my_start_probe.startswith('OK:') else f'mono-{int(start * 1000)}'
        tok0 = f'{os.getpid()}-{uuid.uuid4().hex[:12]}-0'
        tok1 = f'{os.getpid()}-{uuid.uuid4().hex[:12]}-1'
        held = []

        def acquire_one(ld, tok):
            nonlocal holder
            sleep_s = 0.2
            while True:
                if _try_acquire_lockdir_once(ld, tok, my_start):
                    return
                owner = _read_lockdir_owner(ld / 'owner')
                if owner is not None:
                    holder = f"{owner['pid']} {owner['cmd']}".strip()
                    if _owner_verified_dead(owner):
                        if _remove_lockdir_if_token(ld, owner['token'], is_release=False):
                            if _try_acquire_lockdir_once(ld, tok, my_start):
                                return
                rem = deadline - time.monotonic()
                if rem <= 0:
                    waited = int(time.monotonic() - start)
                    h_note = f'; holder: {holder}' if holder else ''
                    raise CompileLockTimeout(f'blocked: compile lock timeout after {waited}s ({ld}{h_note})')
                time.sleep(min(sleep_s, rem))
                sleep_s = min(1.0, sleep_s + 0.1)

        try:
            acquire_one(lds[0], tok0)
            held.append((lds[0], tok0))
            acquire_one(lds[1], tok1)
            held.append((lds[1], tok1))
            waited = time.monotonic() - start
            if waited > report_s:
                if holder:
                    print(f'waited {int(waited)}s for compile locks (holder: {holder})', file=sys.stderr, flush=True)
                else:
                    print(f'waited {int(waited)}s for compile locks', file=sys.stderr, flush=True)
            yield
        finally:
            for ld, tok in reversed(held):
                _remove_lockdir_if_token(ld, tok, is_release=True)


def maybe_yield_unlocked(compiled_count, yield_every=None, yield_sec=None, sleep_fn=time.sleep):
    """Yield >= 1s unlocked at safe outer boundaries after every N independent module compiles."""
    if yield_every is None or yield_sec is None:
        cfg_every, cfg_sec = _yield_config()
        if yield_every is None:
            yield_every = cfg_every
        if yield_sec is None:
            yield_sec = cfg_sec
    if compiled_count > 0 and compiled_count % yield_every == 0:
        sleep_fn(max(1.0, float(yield_sec)))
        return True
    return False


def sha(path):
    return hashlib.sha256(P(path).read_bytes()).hexdigest()


def run_locked_cmd(locks, cmd, **kw):
    print(shlex.join(map(str, cmd)), flush=True)
    try:
        with acquire_compile_locks_bounded(locks):
            subprocess.run([*map(str, cmd)], check=True, **kw)
    except CompileLockTimeout as exc:
        print(f'build-runtime-closure.py: {exc}', file=sys.stderr, flush=True)
        raise SystemExit(75)


def main():
    p = argparse.ArgumentParser(__doc__)
    p.add_argument('--config', default=os.environ.get('LAKEPORT_TOOLCHAIN_CONFIG', str(P(__file__).resolve().parents[1] / '.lakeport/toolchain.json')))
    _home = os.environ.get('HOME') or os.environ.get('USERPROFILE')
    _cache_home = P(os.environ['XDG_CACHE_HOME']) if os.environ.get('XDG_CACHE_HOME') else ((P(_home) if _home else P.home()) / '.cache')
    p.add_argument('--out', default=str(_cache_home / 'lakeport/tasks/runtime-closure'))
    p.add_argument('--cli-olean', help='fresh CLI olean directory containing WasmNatLit')
    p.add_argument('--olean-only', action='store_true', help='compile Lean modules for editor use without emitting runtime archives')
    p.add_argument('--root', action='append')
    a = p.parse_args()
    repo = P(__file__).resolve().parents[1]
    cfg = json.loads(P(a.config).read_text(encoding='utf-8'))
    out = P(a.out).resolve()
    if out == P('/dev/shm') or P('/dev/shm') in out.parents:
        raise RuntimeError('runtime closure requires disk-backed task storage')
    out.mkdir(parents=True, exist_ok=True)
    (out / 'tmp').mkdir(exist_ok=True)
    os.environ['TMPDIR'] = str(out / 'tmp')
    os.environ['EMCC_CORES'] = '1'
    tc = P(cfg['leanTcDir'])
    EXE_EXT = '.exe' if IS_WIN else ''
    LEAN_BIN = tc / ('bin/lean' + EXE_EXT)
    locks = canonical_compile_locks()
    locks[0].parent.mkdir(parents=True, exist_ok=True)
    yield_every, yield_sec = _yield_config()

    def run(cmd, **kw):
        run_locked_cmd(locks, cmd, **kw)

    # Only direct package sources and src/ are eligible; exclude receipts and caches.
    mods = {}
    for pkg in sorted((repo / 'packages').iterdir()):
        if not pkg.is_dir():
            continue
        for base in (pkg, pkg / 'src'):
            if not base.is_dir():
                continue
            for top in base.glob('Lakeport*'):
                files = [top] if top.suffix == '.lean' else sorted(top.rglob('*.lean')) if top.is_dir() else []
                for src in files:
                    name = '.'.join(src.relative_to(base).with_suffix('').parts)
                    if name in mods and mods[name] != src:
                        raise RuntimeError('duplicate module ' + name)
                    mods[name] = src
    upstream = {}
    imports = {}
    snapshots = {}
    order = []
    visiting = set()
    split_modules = {}

    def visit(m):
        if m == 'Lean' or m.startswith('Lean.'):
            raise RuntimeError('runtime Lean import: ' + m)
        if m in imports:
            return
        if m not in mods:
            if m == 'Init' or m.startswith('Init.') or m == 'Std' or m.startswith('Std.'):
                f = tc / 'lib/lean' / P(*m.split('.')).with_suffix('.olean')
                if not f.exists():
                    raise RuntimeError('missing upstream ' + m)
                if str(f) in upstream:
                    return
                upstream[str(f)] = sha(f)
                for companion in (P(str(f) + '.private'), P(str(f) + '.server'), f.with_suffix('.ir'), f.with_suffix('.ir.sig')):
                    if companion.exists():
                        upstream[str(companion)] = sha(companion)
                upstream_src = tc / 'src/lean' / P(*m.split('.')).with_suffix('.lean')
                if not upstream_src.exists():
                    raise RuntimeError('missing upstream source inventory ' + m)
                upstream[str(upstream_src)] = sha(upstream_src)
                text = upstream_src.read_text(encoding='utf-8')
                # Installed upstream sources are audited as well as their oleans.
                text = re.sub(r'/\-.*?\-/', '', text, flags=re.S)
                for line in text.splitlines():
                    match = re.match(r'\s*(?:(?:public|private|meta)\s+)*import\s+(.+)', line)
                    if match:
                        for dep in match[1].split('--')[0].split():
                            if dep != 'all':
                                visit(dep)
                return
            raise RuntimeError('no actual repository source: ' + m)
        if m in visiting:
            raise RuntimeError('import cycle ' + m)
        visiting.add(m)
        src = mods[m]
        text = src.read_text(encoding='utf-8')
        snapshots[m] = sha(src)
        # Lean nested comments are removed before recognizing header import commands.
        text = re.sub(r'--[^\n]*', '', text)
        depth = 0
        i = 0
        clean = ''
        while i < len(text):
            if text[i:i + 2] == '/-':
                depth += 1
                i += 2
            elif depth and text[i:i + 2] == '-/':
                depth -= 1
                i += 2
            else:
                if not depth:
                    clean += text[i]
                elif text[i] == '\n':
                    clean += '\n'
                i += 1
        split_modules[m] = bool(re.search(r'^\s*module\s*$', clean, re.M))
        deps = []
        for line in clean.splitlines():
            match = re.match(r'\s*(?:public\s+|private\s+)?import\s+(.+)', line)
            if match:
                deps += match[1].split()
        for dep in deps:
            visit(dep)
        imports[m] = deps
        visiting.remove(m)
        order.append(m)

    roots = a.root or ['LakeportWeb.Entry2.Root', 'LakeportStyle']
    for root in roots:
        visit(root)

    if a.olean_only:
        if (out / 'receipt.json').exists() or (out / 'progress.json').exists():
            p.error('--olean-only requires an output directory separate from runtime archives')
        lib = out / 'lib'
        env = dict(os.environ, LEAN_PATH=str(lib))
        compiled_count = 0
        for m in order:
            src = mods[m]
            rel = P(*m.split('.'))
            ole = (lib / rel).with_suffix('.olean')
            ole.parent.mkdir(parents=True, exist_ok=True)
            run([LEAN_BIN, '-j1', '--root=' + str(src.parents[len(rel.parts) - 1]), '-o', ole, src], env=env)
            compiled_count += 1
            # Safe outer boundary: both locks were released when `run()` returned.
            maybe_yield_unlocked(compiled_count, yield_every, yield_sec)
        for m, digest in snapshots.items():
            if sha(mods[m]) != digest:
                raise RuntimeError('source changed: ' + m)
        print(f'Compiled {len(order)} Lean modules for editor use in {lib}')
        raise SystemExit(0)

    if not a.cli_olean:
        p.error('--cli-olean is required when building runtime archives')
    cache = out / 'em-cache'
    if not cache.exists():
        shutil.copytree(cfg['emCacheSource'], cache)
    os.environ['EM_CACHE'] = str(cache)
    em = P(cfg['emsdkDir']) / 'upstream/emscripten'
    em_cfg = P(cfg['emsdkDir']) / '.emscripten'
    if em_cfg.is_file() and 'EM_CONFIG' not in os.environ:
        os.environ['EM_CONFIG'] = str(em_cfg)
    node_dir = P(cfg['emsdkDir']) / 'node/16.20.0_64bit/bin'
    if node_dir.is_dir():
        os.environ['PATH'] = str(node_dir) + ':' + os.environ['PATH']

    for d in ('lib', 'c', 'w32', 'obj', 'native/obj/plain', 'archives'):
        (out / d).mkdir(parents=True, exist_ok=True)
    receipt = out / 'receipt.json'
    progress = out / 'progress.json'
    previous = json.loads((receipt if receipt.exists() else progress).read_text(encoding='utf-8')) if receipt.exists() or progress.exists() else {}
    previous_rows = {r['module']: r for r in previous.get('modules', [])}
    if receipt.exists():
        receipt.unlink()
    runner = out / 'Lower.lean'
    runner.write_text('import LakeportCli.WasmNatLit\ndef main (args : List String) : IO Unit := do\n  match args with\n  | [i, o] => let _ ← LakeportCli.WasmNatLit.lowerFile i o; pure ()\n  | _ => throw (IO.userError "input output required")\n', encoding='utf-8')
    flags = shlex.split((P(cfg['webrtDir']) / 'build/init/cflags.txt').read_text(encoding='utf-8').replace('/dev/shm/lakeport-web-runtime', P(cfg['webrtDir']).as_posix()).replace('\\', '/'))
    lean_shared = tc / 'lib/lean/libleanshared.dylib' if sys.platform == 'darwin' else tc / 'lib/lean/libleanshared.so'
    if IS_WIN:
        lean_shared = tc / 'bin/libleanshared.dll'
    emcc_bin = em / ('emcc.py' if IS_WIN else 'emcc')
    emar_bin = em / ('emar.py' if IS_WIN else 'emar')
    emcc_cmd = [sys.executable, str(emcc_bin)] if IS_WIN else [str(emcc_bin)]
    emar_cmd = [sys.executable, str(emar_bin)] if IS_WIN else [str(emar_bin)]
    tool_inputs = [LEAN_BIN, lean_shared, emcc_bin, emar_bin, em.parent / ('bin/clang' + EXE_EXT), P(a.cli_olean) / 'LakeportCli/WasmNatLit.olean', repo / 'packages/lakeport-cli/src/LakeportCli/WasmNatLit.lean']
    if not IS_WIN:
        tool_inputs.append(P(shutil.which('cc')))
    tool_inputs += [P(cfg['webrtDir']) / 'build/init/cflags.txt']
    for include in (tc / 'include', P(cfg['webrtDir']) / 'build/include'):
        tool_inputs += sorted(f for f in include.rglob('*') if f.is_file())
    tool_hashes = {str(f): sha(f) for f in tool_inputs}
    rows = []
    dep_keys = {}
    for m in order:
        dep_keys[m] = hashlib.sha256(json.dumps([snapshots[m], [(d, dep_keys.get(d, upstream)) for d in imports[m]]], sort_keys=True).encode()).hexdigest()
    compiled_count = 0
    for m in order:
        src = mods[m]
        rel = P(*m.split('.'))
        ole = (out / 'lib' / rel).with_suffix('.olean')
        ole.parent.mkdir(parents=True, exist_ok=True)
        c = out / 'c' / (m + '.c')
        w = out / 'w32' / (m + '.c')
        obj = out / 'obj' / (m + '.o')
        native = out / 'native/obj/plain' / (m + '.o')
        companions = (P(str(ole) + '.private'), P(str(ole) + '.server'), ole.with_suffix('.ir'), ole.with_suffix('.ir.sig')) if split_modules[m] else ()
        outputs = (ole, *companions, c, w, obj) if IS_WIN else (ole, *companions, c, w, obj, native)
        cached = previous_rows.get(m, {})
        if previous.get('tools_sha256') == tool_hashes and cached.get('dependency_sha256') == dep_keys[m] and set(cached.get('artifacts', {})) == set(map(str, outputs)) and all(P(f).exists() and sha(f) == h for f, h in cached.get('artifacts', {}).items()):
            print('verified cache ' + m, flush=True)
            cached['dependency_sha256'] = dep_keys[m]
            rows.append(cached)
            continue
        env = dict(os.environ, LEAN_PATH=str(out / 'lib'))
        run([LEAN_BIN, '-j1', '--root=' + str(src.parents[len(rel.parts) - 1]), '-o', ole, '-c', c, src], env=env)
        run([LEAN_BIN, '--run', runner, c, w], env=dict(os.environ, LEAN_PATH=a.cli_olean))
        run([*emcc_cmd, *flags, '-DLEAN_EMSCRIPTEN', '-c', w, '-o', obj])
        if not IS_WIN:  # Windows desktop links the COFF closure built by the CLI (stage 50)
            run(['cc', '-O2', '-fPIC', '-I' + str(tc / 'include'), '-c', c, '-o', native])
        if sha(src) != snapshots[m]:
            raise RuntimeError('source changed during build: ' + m)
        rows.append(dict(module=m, dependency_sha256=dep_keys[m], source=str(src), source_sha256=snapshots[m], imports=imports[m], artifacts={str(f): sha(f) for f in outputs}))
        progress.write_text(json.dumps(dict(modules=rows, tools_sha256=tool_hashes), indent=2) + '\n', encoding='utf-8')
        compiled_count += 1
        # Safe outer boundary after completing an independent module compile with both locks released.
        maybe_yield_unlocked(compiled_count, yield_every, yield_sec)
    for f, h in tool_hashes.items():
        if sha(f) != h:
            raise RuntimeError('build tool changed: ' + f)
    for m, h in snapshots.items():
        if sha(mods[m]) != h:
            raise RuntimeError('source changed: ' + m)
    # Remove only obsolete owned module outputs before exposing a new base directory.
    expected = {f for row in rows for f in row['artifacts'] if P(f).is_relative_to(out / 'lib')}
    for old in (out / 'lib').rglob('*'):
        if old.is_file() and str(old) not in expected:
            old.unlink()
    for old in sorted((out / 'lib').rglob('*'), key=lambda p: len(p.parts), reverse=True):
        if old.is_dir() and not any(old.iterdir()):
            old.rmdir()
    for old in (out / 'native/obj/plain').glob('*.o'):
        if old.name not in {m + '.o' for m in order}:
            old.unlink()
    wasm = out / 'archives/libComponentEntry2Closure.a'
    native = out / 'archives/libComponentEntry2Closure_linux.a'
    for archive in (wasm, native):
        if archive.exists():
            archive.unlink()
    run([*emar_cmd, 'rcsD', wasm, *[out / 'obj' / (m + '.o') for m in order]])
    archives_list = [wasm]
    if not IS_WIN:
        if sys.platform == 'darwin':
            run(['libtool', '-static', '-D', '-o', native, *[out / 'native/obj/plain' / (m + '.o') for m in order]])
        else:
            run(['ar', 'rcsD', native, *[out / 'native/obj/plain' / (m + '.o') for m in order]])
        archives_list.append(native)
    receipt.write_text(json.dumps(dict(schema='lakeport.current-runtime-closure/1', roots=roots, modules=rows, lean_imports=[], tools_sha256=tool_hashes, upstream_olean_sha256=upstream, old_archive=(dict(path=cfg['closureArchive'], sha256=sha(cfg['closureArchive'])) if cfg.get('closureArchive') and P(cfg['closureArchive']).is_file() else None), archives={P(f).as_posix(): sha(f) for f in archives_list}, builder_sha256=sha(__file__), proof_validation='Compilation is not an axiom audit; sorry warnings and runtime conformance remain separate gates', trust='Lean compiler, WasmNatLit lowering, native/Wasm compilers and upstream Init/Std runtime remain trusted'), indent=2) + '\n', encoding='utf-8')
    print('ACCEPTED ' + str(receipt))


if __name__ == '__main__':
    main()
