#!/usr/bin/env python3
"""Real Android dev build/publication regression on a disposable counter starter.

Both NDK ABIs and production Java authentication run. This does not execute
Android ELF on the host, install an APK, or certify Activity/device HMR.
Evidence and source variants remain under disk-backed Lakeport task storage.
"""
from pathlib import Path
import hashlib
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import urllib.request
import zipfile

repo = Path(__file__).resolve().parents[3]
if len(sys.argv) != 2:
    raise SystemExit("usage: python3 packages/lakeport-cli/tests/android_native_dev.test.py <disposable-starter>")
app = Path(sys.argv[1]).resolve()
parent = Path.home() / ".cache/lakeport/tasks"
parent.mkdir(parents=True, exist_ok=True)
task = Path(tempfile.mkdtemp(prefix="android-native-dev-", dir=parent))
print("Evidence:", task, flush=True)
assert shutil.disk_usage(task).free > 3 * 1024**3, "insufficient disk space"
env = os.environ.copy()
env.update(TMPDIR=str(task / "tmp"), LAKEPORT_TASK_DIR=str(task / "builds"))
Path(env["TMPDIR"]).mkdir()
sdk = Path(env.get("ANDROID_HOME", env.get("ANDROID_SDK_ROOT", str(Path.home() / "Android/Sdk"))))
jar = sdk / "platforms/android-35/android.jar"
if not jar.is_file():
    jar = Path.home() / ".cache/lakeport-android-sdk/platforms/android-35/android.jar"
assert jar.is_file(), "Android API35 SDK required"
classes = task / "classes"
classes.mkdir()
android = repo / "packages/lakeport-android"
helpers = android / "test/dev/lakeport/runtime/session"
# Compile dependencies to completion before launching any dependent checks.
subprocess.run(["javac", "-Xlint:all,-serial,-options", "-Werror", "--release", "11", "-encoding", "UTF-8",
                "-classpath", str(jar), "-d", str(classes), *map(str, sorted((android / "java").rglob("*.java"))),
                str(helpers / "SignedPublicationTest.java"), str(helpers / "SignedDownloadTest.java")], check=True, env=env)
ready, stop, logpath = task / "port", task / "stop", task / "dev.log"
src, law, css = app / "src/Counter.lean", app / "src/CounterLaws.lean", app / "src/app.css"
original, proof, sheet = src.read_bytes(), law.read_bytes(), css.read_bytes()
assert b"count + 1" in original and b"increment 0 = 1" in proof, "expected disposable starter source"
for name, data in [("original-Counter.lean", original), ("original-CounterLaws.lean", proof), ("original-app.css", sheet)]:
    (task / name).write_bytes(data)
log = logpath.open("wb")
process = subprocess.Popen([str(repo / "packages/lakeport-cli/bin/lakeport"), "dev", str(app), "--platform", "android",
                            "--host", "127.0.0.1", "--port", "0", "--no-mcp", "--ready-port-file", str(ready),
                            "--stop-flag-file", str(stop)], stdout=log, stderr=subprocess.STDOUT, env=env, start_new_session=True)

def wait(predicate, seconds=60):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if predicate():
            return
        if process.poll() is not None:
            raise AssertionError(f"dev exited {process.returncode}; see {logpath}")
        time.sleep(.25)
    raise AssertionError(f"timed out; see {logpath}")

def java(name, args):
    subprocess.run(["java", "-cp", str(classes) + ":" + str(jar), "dev.lakeport.runtime.session." + name,
                    *map(str, args)], check=True, env=env)

try:
    wait(ready.exists, 420)
    artifact = next(json.loads(line) for line in logpath.read_text().splitlines()
                    if line.startswith("{") and json.loads(line).get("schema") == "lakeport.dev-artifacts/1")
    build, apk = Path(artifact["distDir"]), Path(artifact["apk"])
    with zipfile.ZipFile(apk) as archive:
        key = archive.read("assets/lakeport-dev-public.der")
    assert hashlib.sha256(key).hexdigest() == artifact["developerPublicKeySha256"]
    keypath = task / "apk-pinned-public.der"
    keypath.write_bytes(key)
    origin = "http://127.0.0.1:" + ready.read_text().strip()

    def manifest(abi):
        raw = (build / "__lakeport_native" / abi / "current.lpdev").read_bytes()
        return raw, dict(line.split("=", 1) for line in raw.decode("ascii").splitlines()[1:])

    def verify(label, download=False):
        result = {}
        for abi in ["x86_64", "arm64-v8a"]:
            raw, fields = manifest(abi)
            path = task / (label + "-" + abi + ".lpdev")
            path.write_bytes(raw)
            assert urllib.request.urlopen(origin + "/__lakeport_native/" + abi + "/current.lpdev", timeout=10).read() == raw
            java("SignedPublicationTest", [keypath, path, abi, build])
            if download:
                java("SignedDownloadTest", [origin, abi, keypath, task / ("download-" + label + "-" + abi)])
            result[abi] = raw, fields
        return result

    before = verify("initial", True)
    apksha = hashlib.sha256(apk.read_bytes()).hexdigest()
    css.write_bytes(sheet + b"\nbody { background-color: #13579b; }\n")
    wait(lambda: manifest("x86_64")[1]["sequence"] != before["x86_64"][1]["sequence"])
    styled = verify("css")
    for abi, (_, fields) in styled.items():
        assert fields["kind"] == "styles"
        assert fields["moduleSha256"] == before[abi][1]["moduleSha256"]
        assert fields["baseModuleSha256"] == before[abi][1]["moduleSha256"]
        assert fields["stylesSha256"] != before[abi][1]["stylesSha256"]
    src.write_bytes(original.replace(b"count + 1", b"count"))
    wait(lambda: "[hmr] rebuild failed" in logpath.read_text(), 90)
    for abi, (raw, _) in styled.items():
        assert manifest(abi)[0] == raw, "failed proof changed signed last-good publication"
    assert hashlib.sha256(apk.read_bytes()).hexdigest() == apksha, "failed proof replaced host APK"
    print("PASS broken Lean proof retains signed last-good generations and host APK", flush=True)
    changed = original.replace(b"count + 1", b"count + 2")
    changed_proof = proof.replace(b"Nat.lt_succ_self count", b"Nat.lt_trans (Nat.lt_succ_self count) (Nat.lt_succ_self (count+1))")
    changed_proof = changed_proof.replace(b"increment 0 = 1", b"increment 0 = 2")
    (task / "changed-Counter.lean").write_bytes(changed)
    (task / "changed-CounterLaws.lean").write_bytes(changed_proof)
    src.write_bytes(changed)
    law.write_bytes(changed_proof)
    wait(lambda: manifest("x86_64")[1]["sequence"] != styled["x86_64"][1]["sequence"], 420)
    fixed = verify("proof-recovery", True)
    for abi, (_, fields) in fixed.items():
        assert fields["kind"] == "module" and fields["moduleSha256"] != before[abi][1]["moduleSha256"]
    print("PASS real Android dev command: both ABI modules, APK-pinned authentication/download, CSS base binding, proof failure/recovery; device admission NOT claimed", flush=True)
finally:
    stop.write_text("stop owned verification server\n")
    src.write_bytes(original)
    law.write_bytes(proof)
    css.write_bytes(sheet)
    try:
        code = process.wait(timeout=20)
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGTERM)
        try:
            code = process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            code = process.wait()
    log.close()
assert code == 0, f"dev shutdown {code}; see {logpath}"
