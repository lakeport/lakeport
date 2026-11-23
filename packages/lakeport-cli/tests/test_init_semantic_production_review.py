"""Frozen before-controls, not admission tests for the current candidate.

Reconstructs the SHA-bound historical source in memory. All shell outputs use
owned temporary directories; historical review sources and evidence stay read-only.
"""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

import initializer_cache_fixtures as icf
import init_semantic_wave_fixtures as wf

REPO = Path(__file__).resolve().parents[3]
FROZEN_PATCH = Path('/home/ubuntu/.cache/lakeport/tasks/init-semantic-impl-20261123/initializer-semantic-production-tranche.patch')
FROZEN_SHA256 = 'bfddc59b78acd9984eeb96a074bf9c91f4e4607127477cf850dd6ff3534a23e7'


class ProductionReviewControls(unittest.TestCase):
    def setUp(self):
        self.assertEqual(hashlib.sha256(FROZEN_PATCH.read_bytes()).hexdigest(), FROZEN_SHA256)
        chunks = wf.parse_unified_patch_file_diffs(FROZEN_PATCH.read_text())
        self.sources = {name: wf.reconstruct_patched_file(REPO, rel, chunks[rel])
                        for name in ('NativeOpt', 'WasmCache')
                        for rel in ['packages/lakeport-cli/src/LakeportCli/' + name + '.lean']}
        base = Path(os.environ.get('TMPDIR', '/home/ubuntu/.cache/lakeport/tasks/init-semantic-review-controls'))
        icf.assert_not_dev_shm(base)
        base.mkdir(parents=True, exist_ok=True)
        self.tmp = tempfile.TemporaryDirectory(prefix='historical-review-', dir=base)
        self.work = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_historical_bridge_has_no_compilation_observation(self):
        loader = self.sources['WasmCache'].split('private def loadVerifiedBundleForArchive', 1)[1].split('/-- Assemble', 1)[0]
        self.assertIn('item.getObjVal? "observed_compile_recipe"', loader)
        self.assertIn('objSha256 := actualObjSha', loader)
        self.assertIn('cSha256 := parsedUnit.sourceSha256', loader)
        self.assertNotIn('IO.Process.output', loader)
        self.assertNotIn('sha256File compPath', loader)

    def test_historical_forged_apple_receipt_admitted(self):
        script = '\n'.join(wf.extract_v2_apple_shell_lines(self.sources['NativeOpt']))
        obj = self.work / 'arbitrary.o'
        obj.write_bytes(b'NOT AN OBJECT; NO COMPILER OR RECIPE')
        receipt = self.work / 'forged.json'
        receipt.write_text(json.dumps({'schema': 'lakeport-init-stub/3', 'obj_sha256': hashlib.sha256(obj.read_bytes()).hexdigest()}))
        env = {'PATH': '/usr/bin:/bin', 'WORK': str(self.work), 'TMPDIR': str(self.work),
               'LAKEPORT_APPLE_VERIFIED_STUB_OBJ': str(obj), 'LAKEPORT_APPLE_VERIFIED_STUB_RECEIPT': str(receipt)}
        proc = subprocess.run(['sh'], input='set -eu\n' + script, text=True, capture_output=True, env=env, timeout=5)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        decision = json.loads((self.work / 'treeshake/init_treeshake_decision.json').read_text())
        self.assertEqual(decision['decision'], 'admitted_pruned')


if __name__ == '__main__':
    unittest.main()
