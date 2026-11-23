"""Bounded source-review controls; never executes Lean or an object file."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import unittest

ROOT = Path('/home/ubuntu/.cache/lakeport/tasks/init-semantic-production-review-20261123')
SRC = ROOT / 'source/packages/lakeport-cli/src/LakeportCli'

class ProductionReviewControls(unittest.TestCase):
    def test_bridge_has_no_compilation_observation(self):
        text = (SRC / 'WasmCache.lean').read_text()
        loader = text.split('private def loadVerifiedBundleForArchive', 1)[1].split('/-- Assemble', 1)[0]
        self.assertIn('item.getObjVal? "observed_compile_recipe"', loader)
        self.assertIn('objSha256 := actualObjSha', loader)
        self.assertIn('cSha256 := parsedUnit.sourceSha256', loader)
        self.assertNotIn('IO.Process.output', loader)
        self.assertNotIn('sha256File compPath', loader)

    def test_forged_apple_receipt_admitted(self):
        from init_semantic_wave_fixtures import extract_v2_apple_shell_lines
        script = '\n'.join(extract_v2_apple_shell_lines((SRC / 'NativeOpt.lean').read_text()))
        work = ROOT / 'apple-forged-control'
        work.mkdir(exist_ok=True)
        obj = work / 'arbitrary.o'
        obj.write_bytes(b'NOT AN OBJECT; NO COMPILER OR RECIPE')
        receipt = work / 'forged.json'
        receipt.write_text(json.dumps({'schema': 'lakeport-init-stub/3', 'obj_sha256': hashlib.sha256(obj.read_bytes()).hexdigest()}))
        env = {'PATH': '/usr/bin:/bin', 'WORK': str(work), 'TMPDIR': str(ROOT / 'tmp'),
               'LAKEPORT_APPLE_VERIFIED_STUB_OBJ': str(obj), 'LAKEPORT_APPLE_VERIFIED_STUB_RECEIPT': str(receipt)}
        proc = subprocess.run(['sh'], input='set -eu\n' + script, text=True, capture_output=True, env=env)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        decision = json.loads((work / 'treeshake/init_treeshake_decision.json').read_text())
        self.assertEqual(decision['decision'], 'admitted_pruned')
        (work / 'control-result.json').write_text(json.dumps(decision, indent=2) + '\n')

if __name__ == '__main__':
    unittest.main()
