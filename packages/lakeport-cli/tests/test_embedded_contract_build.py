#!/usr/bin/env python3
"""Run the actual build.sh Lean-stage body with a recording compiler shim.

Checks embedded-file invalidation only; does not claim real Lean compilation/linking.
"""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

BUILD = Path(__file__).resolve().parents[1] / 'build.sh'


class EmbeddedContractBuildTests(unittest.TestCase):
    def test_contract_bytes_invalidate_setup_and_downstream_with_preserved_mtime(self):
        source = BUILD.read_text()
        # Execute the production stage verbatim up to object compilation.
        body = source[source.index('run_build() {'):source.index('  O_FILES=()')]
        with tempfile.TemporaryDirectory(prefix='cli-contract-', dir='/home/ubuntu/.cache/lakeport/tasks') as name:
            root = Path(name)
            cli = root / 'cli'
            (cli / 'src/LakeportCli').mkdir(parents=True)
            for module in ['Setup', 'Following']:
                (cli / f'src/LakeportCli/{module}.lean').write_text('-- shim fixture\n')
            (cli / 'src/Main.lean').write_text('-- shim fixture\n')
            contract = cli / 'src/LakeportCli/runtime-bundle-contract.json'
            contract.write_text('{"contract":1}\n')
            (root / 'tc/bin').mkdir(parents=True)
            shim = root / 'tc/bin/lean'
            shim.write_text('''#!/usr/bin/env python3
import os,pathlib,sys
args=sys.argv[1:]
name=pathlib.Path(args[-1]).stem
with open(os.environ['CALLS'],'a') as log: log.write(name+'\\n')
if os.environ.get('FAIL_SETUP')=='1' and name=='Setup': sys.exit(17)
for flag in ['-o','-c']:
 p=pathlib.Path(args[args.index(flag)+1]); p.parent.mkdir(parents=True,exist_ok=True); p.write_text('shim '+name)
''')
            shim.chmod(0o755)
            driver = root / 'driver.sh'
            driver.write_text('''set -euo pipefail
CLI_DIR="$1/cli"
BUILD_DIR="$1/build"
TC="$1/tc"
MODULES=(Setup Following)
sha256_file() { sha256sum "$1" | awk '{print $1}'; }
''' + body + '}\nrun_build\n')
            calls = root / 'calls'
            env = {**os.environ, 'CALLS': str(calls), 'PYTHONDONTWRITEBYTECODE': '1'}

            def run(expected, fail=False):
                calls.write_text('')
                process = subprocess.run(['bash', str(driver), name],
                                         env={**env, 'FAIL_SETUP': '1' if fail else '0'},
                                         capture_output=True, text=True, timeout=10)
                self.assertEqual(process.returncode, expected, process.stderr)
                return calls.read_text().splitlines()

            self.assertEqual(run(0), ['Setup', 'Following', 'Main'])
            self.assertEqual(run(0), [])
            stamp = root / 'build/olean/LakeportCli/Setup.contract.sha256'
            prior = stamp.read_bytes()
            original_time = contract.stat().st_mtime_ns
            contract.write_text('{"contract":2}\n')
            os.utime(contract, ns=(original_time, original_time))
            self.assertEqual(run(17, fail=True), ['Setup'])
            self.assertEqual(stamp.read_bytes(), prior)
            self.assertEqual(run(0), ['Setup', 'Following', 'Main'])
            self.assertNotEqual(stamp.read_bytes(), prior)
            self.assertEqual(run(0), [])


if __name__ == '__main__':
    unittest.main()
