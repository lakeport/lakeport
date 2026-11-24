#!/usr/bin/env python3
"""
Pure-Python unit tests for the VD-NFIE (`vd-nfie/2`) source-only production tranche fixtures,
patch preflight audit, 12-case differential corpus materialization, and `init-desc/1` /
`symgraph/4` / `stub/3` / clean-env / Apple-fallback invariants.

Runs strictly without invoking Lean, C/C++, clang, emcc, nm, ar, readobj, or linkers.
"""

from __future__ import annotations

import json
import os
import pathlib
import subprocess
import hashlib
import sys
import tempfile
import unittest

THIS_DIR = pathlib.Path(__file__).resolve().parent
REPO_ROOT = THIS_DIR.parents[2]
if str(THIS_DIR) not in sys.path:
    sys.path.insert(0, str(THIS_DIR))

import init_semantic_wave_fixtures as wf  # noqa: E402
import initializer_cache_fixtures as icf  # noqa: E402

DEFAULT_PATCH_PATH = pathlib.Path(
    "/home/ubuntu/.cache/lakeport/tasks/init-semantic-apple-repair-20261123/initializer-semantic-production-v2.patch"
)
DEFAULT_TASK_TMP = pathlib.Path(
    os.environ.get(
        "TMPDIR",
        "/home/ubuntu/.cache/lakeport/tasks/init-semantic-impl-20261123/tmp",
    )
)


class TestInitSemanticWaveFixtures(unittest.TestCase):
    def setUp(self) -> None:
        icf.assert_not_dev_shm(DEFAULT_TASK_TMP)
        DEFAULT_TASK_TMP.mkdir(parents=True, exist_ok=True)
        self._tmp = tempfile.TemporaryDirectory(dir=str(DEFAULT_TASK_TMP), prefix="wave-fixtures-")
        self.tmp_dir = pathlib.Path(self._tmp.name)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_historical_patches_untouched(self) -> None:
        verified = wf.verify_historical_patches_untouched()
        self.assertEqual(len(verified), 3)

    def test_build_sh_preserved_at_parent_sha(self) -> None:
        got = wf.sha256_bytes((REPO_ROOT / "packages/lakeport-cli/build.sh").read_bytes())
        self.assertEqual(
            got,
            "e704d01104285e787f80fcbdf46b39f30c00123f40af3a816b187553c682ef8e",
        )

    def test_production_tranche_patch_preflight_audit(self) -> None:
        self.assertTrue(
            DEFAULT_PATCH_PATH.is_file(),
            f"Expected unapplied production tranche patch at {DEFAULT_PATCH_PATH}",
        )
        res = wf.audit_production_tranche_patch(REPO_ROOT, DEFAULT_PATCH_PATH, self.tmp_dir)
        self.assertEqual(res["git_apply_check"], "ok")
        self.assertEqual(res["build_sh_bash_n"], "ok")
        self.assertEqual(res["apple_sh_n"], "ok")
        self.assertEqual(
            set(res["touched_files"]),  # type: ignore[arg-type]
            set(wf.OWNED_PRODUCTION_PATCH_FILES),
        )
        self.assertEqual(
            res["apple_branches_verified"],
            ["default", "forged_handoff", "manual_disable", "tampered_handoff"],
        )
        lex = res["lexical_audit"]
        self.assertIsInstance(lex, dict)
        for rel, info in lex.items():  # type: ignore[union-attr]
            self.assertEqual(info["forbidden_token_hits"], 0, f"Forbidden token in {rel}")
            self.assertEqual(info["non_comment_dev_shm_hits"], 0, f"/dev/shm hit in {rel}")

    def test_apple_external_object_shapes_and_receipts_cannot_admit_pruning(self) -> None:
        chunks = wf.parse_unified_patch_file_diffs(DEFAULT_PATCH_PATH.read_text())
        rel = 'packages/lakeport-cli/src/LakeportCli/NativeOpt.lean'
        source = wf.reconstruct_patched_file(REPO_ROOT, rel, chunks[rel])
        script = '\n'.join(wf.extract_v2_apple_shell_lines(source))
        for i, payload in enumerate((b'NOT AN OBJECT', b'\xcf\xfa\xed\xfe' + b'\0' * 28, b'', b'!<arch>\n')):
            work = self.tmp_dir / ('external-' + str(i)); work.mkdir()
            obj, rcpt = work / 'stub.o', work / 'receipt.json'
            obj.write_bytes(payload)
            rcpt.write_text(json.dumps({'schema': 'lakeport-init-stub/3',
                'obj_sha256': hashlib.sha256(payload).hexdigest(), 'target': 'arm64-apple-ios',
                'compiler_verified': True, 'proof_verified': True}))
            env = {'PATH': '/usr/bin:/bin', 'WORK': str(work),
                   'LAKEPORT_APPLE_VERIFIED_STUB_OBJ': str(obj),
                   'LAKEPORT_APPLE_VERIFIED_STUB_RECEIPT': str(rcpt)}
            run = subprocess.run(['sh'], input='set -eu\n' + script + '\nprintf "TS_OBJ=%s\n" "$TS_OBJ"\n',
                                 text=True, capture_output=True, env=env, timeout=5)
            self.assertEqual(run.returncode, 0, run.stderr)
            self.assertEqual(run.stdout, 'TS_OBJ=\n')
            decision = json.loads((work / 'treeshake/init_treeshake_decision.json').read_text())
            self.assertEqual(decision['decision'], 'fallback_reference')
            self.assertEqual(decision['reason_code'], 'unsupported_target_bridge')
            self.assertFalse((work / 'treeshake/init_treeshake.o').exists())
            self.assertEqual(obj.read_bytes(), payload)

    def test_apple_fallback_does_not_select_or_delete_a_stale_object(self) -> None:
        chunks = wf.parse_unified_patch_file_diffs(DEFAULT_PATCH_PATH.read_text())
        rel = 'packages/lakeport-cli/src/LakeportCli/NativeOpt.lean'
        script = '\n'.join(wf.extract_v2_apple_shell_lines(wf.reconstruct_patched_file(REPO_ROOT, rel, chunks[rel])))
        work = self.tmp_dir / 'stale'; (work / 'treeshake').mkdir(parents=True)
        stale = work / 'treeshake/init_treeshake.o'; stale.write_bytes(b'old-owned-artifact')
        env = {'PATH': '/usr/bin:/bin', 'WORK': str(work), 'TS_OBJ': str(stale),
               'LAKEPORT_APPLE_VERIFIED_STUB_OBJ': str(stale),
               'LAKEPORT_APPLE_VERIFIED_STUB_RECEIPT': str(work / 'missing-receipt.json')}
        run = subprocess.run(['sh'], input='set -eu\n' + script + '\nprintf "TS_OBJ=%s\n" "$TS_OBJ"\n',
                             text=True, capture_output=True, env=env, timeout=5)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(run.stdout, 'TS_OBJ=\n')
        self.assertEqual(stale.read_bytes(), b'old-owned-artifact')

    def test_historical_checksum_only_apple_admission_fails_preflight(self) -> None:
        original = pathlib.Path('/home/ubuntu/.cache/lakeport/tasks/init-semantic-impl-20261123/initializer-semantic-production-tranche.patch')
        with self.assertRaisesRegex(AssertionError, 'unverified Apple handoff was admitted'):
            wf.audit_production_tranche_patch(REPO_ROOT, original, self.tmp_dir)

    def test_expanded_12_case_differential_corpus_materialization_and_parser_parity(self) -> None:
        corpus_dir = self.tmp_dir / "diff-corpus-v2"
        manifest = wf.materialize_expanded_differential_corpus(corpus_dir)
        self.assertEqual(manifest["schema"], "lakeport-init-diff-corpus/2")
        self.assertEqual(manifest["case_count"], 12)
        self.assertEqual(manifest["compiled_execution_status"], "UNRUN_IN_SOURCE_ONLY_LANE")

        case_ids = [c["id"] for c in manifest["cases"]]  # type: ignore[index]
        for required in [
            "02_dead_effectful_via_inert_hub",
            "03_order_preservation_Z_before_A",
            "04_first_error_propagation",
            "05_shared_guard_repeated_roots",
            "06_cycle_mutual_recursion_guard",
            "07_inert_runtime_bootstrap",
            "08_four_phase_init_try",
            "09_init_data_random_io_ref",
            "10_ffi_extern_call_effectful",
            "11_weak_common_whole_archive_lto",
            "12_productive_inert_subset",
        ]:
            self.assertIn(required, case_ids)

        parsed_summary = wf.verify_prototype_agrees_with_corpus_cases(corpus_dir)
        self.assertEqual(len(parsed_summary), 12)

    def test_patch_contains_required_schemas_and_contracts(self) -> None:
        patch_text = DEFAULT_PATCH_PATH.read_text(encoding="utf-8")
        per_file = wf.parse_unified_patch_file_diffs(patch_text)

        spec_src = wf.reconstruct_patched_file(
            REPO_ROOT,
            "packages/lakeport-cli/src/LakeportCli/InitSemanticSpec.lean",
            per_file["packages/lakeport-cli/src/LakeportCli/InitSemanticSpec.lean"],
        )
        for spec_marker in [
            "theorem prunePreservesSimInvariantStrong",
            "theorem prunePreservesAdmissibleObservableTrace",
            "theorem prunePreservesObservableTrace_of_allInertStubbed",
            "theorem buildVerifiedMemberReceipt_sound",
            "deriveCModeVerified",
            "deriveSectionAuditVerified",
            "lakeport-symgraph/4",
            "lakeport-init-desc/1",
            "lakeport-init-stub/3",
            "lakeport-init-stub-key/3",
        ]:
            self.assertIn(spec_marker, spec_src, f"Missing {spec_marker} in InitSemanticSpec.lean")

        wasm_src = wf.reconstruct_patched_file(
            REPO_ROOT,
            "packages/lakeport-cli/src/LakeportCli/WasmCache.lean",
            per_file["packages/lakeport-cli/src/LakeportCli/WasmCache.lean"],
        )
        for required_marker in [
            "symGraphSchemaV4",
            "initDescSchemaV1",
            "stubReceiptSchemaV3",
            "lakeport-init-desc-bundle/1",
            "inheritEnv := false",
            "ensureVerifiedCleanHome",
            "computeCleanEnvKeyDigest",
            "encodeSymGraphKeyV4Preimage_injective",
            "encodeStubCacheKeyV3Preimage_injective",
            "validateStubReceiptV3Pure_rejects_obj_tamper",
            "scanWasmBinarySections_detects_start",
            "-ffile-prefix-map=",
        ]:
            self.assertIn(required_marker, wasm_src, f"Missing {required_marker} in WasmCache.lean")

        native_src = wf.reconstruct_patched_file(
            REPO_ROOT,
            "packages/lakeport-cli/src/LakeportCli/NativeOpt.lean",
            per_file["packages/lakeport-cli/src/LakeportCli/NativeOpt.lean"],
        )
        self.assertIn("inheritEnv := false", native_src)
        self.assertIn("init_treeshake_decision.json", native_src)
        self.assertIn("unsupported_target_bridge", native_src)
        self.assertNotIn("treeshake.awk", native_src.split("def appleShellContainsLegacyAwk")[0])

        proof_test_src = wf.reconstruct_patched_file(
            REPO_ROOT,
            "packages/lakeport-cli/tests/init_semantic_admission_proofs.lean",
            per_file["packages/lakeport-cli/tests/init_semantic_admission_proofs.lean"],
        )
        self.assertIn("#print axioms decideInitTreeshakeWith_sound", proof_test_src)
        self.assertIn("#print axioms prunePreservesObservableTrace_of_allInertStubbed", proof_test_src)
        self.assertIn("#print axioms encodeStubCacheKeyV3Preimage_injective", proof_test_src)


if __name__ == "__main__":
    unittest.main()
