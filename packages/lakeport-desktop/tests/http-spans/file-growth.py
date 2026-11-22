from pathlib import Path
import os,subprocess
T=Path(os.environ['LAKEPORT_HTTP_TEST_TASK']);p=T/'growth-fixture.dat';p.write_bytes(b'x'*65000)
r=subprocess.run([str(T/'linux-file-growth-probe'),str(p)],env={**os.environ,'ASAN_OPTIONS':'detect_leaks=1:abort_on_error=1','UBSAN_OPTIONS':'halt_on_error=1'},check=True)
assert p.stat().st_size==65001
