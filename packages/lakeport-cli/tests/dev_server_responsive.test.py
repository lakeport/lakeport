#!/usr/bin/env python3
"""`lakeport dev` must keep serving HTTP while a full Lean rebuild runs.

Native dev clients (Android/Apple) poll their signed manifest over HTTP; a serve
loop blocked by compilation made them time out during every rebuild. This test
starts an actual `lakeport dev --platform web` server on a disposable copy of a
counter app, edits Lean behavior, and probes the server throughout the real
rebuild. It also edits again mid-build and requires exactly one follow-up build
that publishes the final source.

Usage: dev_server_responsive.test.py <lakeport-binary> <counter-app-dir> <task-dir>
The app dir must contain src/App.lp with `<h1>Counter</h1>`; it is copied, never edited.
"""
import json, os, shutil, subprocess, sys, time, urllib.request
from pathlib import Path

cli, source, task = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve(), Path(sys.argv[3]).resolve()
work = task / 'responsive'; shutil.rmtree(work, ignore_errors=True); work.mkdir(parents=True)
app = work / 'app'; shutil.copytree(source, app, ignore=shutil.ignore_patterns('dist', '.lakeport'))
(work / 'tmp').mkdir()
env = dict(os.environ, TMPDIR=str(work / 'tmp'), LAKEPORT_TASK_DIR=str(work / 'target'), LAKEPORT_DISABLE_MCP='1')
port_file, stop_file, log = work / 'port', work / 'stop', work / 'dev.log'
proc = subprocess.Popen([str(cli), 'dev', '.', '--platform', 'web', '--host', '127.0.0.1', '--port', '0',
                         '--ready-port-file', str(port_file), '--stop-flag-file', str(stop_file), '--no-mcp'],
                        cwd=app, env=env, stdout=open(log, 'w'), stderr=subprocess.STDOUT)

def wait(pred, secs, what):
    end = time.monotonic() + secs
    while time.monotonic() < end:
        if proc.poll() is not None: raise AssertionError(f'dev server exited ({proc.returncode}) while waiting for {what}')
        if pred(): return
        time.sleep(0.2)
    raise AssertionError('timeout: ' + what)

def text(): return log.read_text(errors='replace')

try:
    wait(lambda: port_file.exists() and port_file.read_text().strip(), 900, 'initial build/ready port')
    origin = f'http://127.0.0.1:{port_file.read_text().strip()}'
    def probe():
        t = time.monotonic()
        with urllib.request.urlopen(origin + '/index.html', timeout=5) as r: r.read()
        return time.monotonic() - t
    probe()
    counter = app / 'src' / 'App.lp'; original = counter.read_text()
    assert '<h1>Counter</h1>' in original
    candidates0 = text().count('[hmr] web candidate')
    counter.write_text(original.replace('<h1>Counter</h1>', '<h1>Counter v2</h1>'))
    # Wait until the rebuild has started (watcher picked up the edit), then probe while it runs.
    latencies = []
    building_since = time.monotonic()
    second_edit_done = False
    while text().count('[hmr] web candidate') < candidates0 + 2:
        if '[hmr] rebuild failed' in text(): raise AssertionError('rebuild failed; see dev.log')
        if proc.poll() is not None: raise AssertionError('dev server exited during rebuild')
        if time.monotonic() - building_since > 2700: raise AssertionError(f'rebuilds did not finish ({len(latencies)} probes, worst {max(latencies):.2f}s)')
        latencies.append(probe())
        if not second_edit_done and time.monotonic() - building_since > 1.5:
            # Edit again while the first build is in flight: exactly one follow-up build must run.
            counter.write_text(original.replace('<h1>Counter</h1>', '<h1>Counter v3</h1>')); second_edit_done = True
        time.sleep(0.25)
    assert second_edit_done
    worst = max(latencies)
    assert len(latencies) >= 8, f'rebuild too short to observe ({len(latencies)} probes)'
    assert worst < 2.0, f'serve loop blocked during rebuild: worst probe {worst:.2f}s'
    time.sleep(3)
    assert text().count('[hmr] web candidate') == candidates0 + 2, 'unexpected extra rebuilds'
    dist = next(l for l in text().splitlines() if l.startswith('lakeport dev: http://')).split(' -> ')[1].split(' (')[0]
    gens = sorted(Path(dist, '__lakeport_generations').iterdir(), key=lambda p: int(p.name))
    final = (gens[-1] / 'wasm' / 'app_lp2.wasm').read_bytes()
    assert b'Counter v3' in final and b'Counter v2' not in final, 'follow-up build did not publish the final edit'
    print(json.dumps({'probes': len(latencies), 'worstSeconds': round(worst, 3), 'generations': [g.name for g in gens]}))
    print('PASS lakeport dev serves HTTP throughout real Lean rebuilds; mid-build edit yields exactly one follow-up build')
finally:
    stop_file.write_text('stop\n')
    try: proc.wait(timeout=120)
    except subprocess.TimeoutExpired: proc.kill(); raise AssertionError('dev server did not stop within 120s')
