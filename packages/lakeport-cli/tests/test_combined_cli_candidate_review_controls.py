#!/usr/bin/env python3
"""Lightweight pure-Python controlled review tests for combined CLI candidate invariants.

Scope:
- Pure Python models and contract assertions ONLY (zero compilers, zero full-archive nm,
  zero /dev/shm writes, zero external worktree dependencies).
- Encodes the exact failure modes confirmed in independent review of combined CLI
  candidate 9ce1362ee2b50735ab03dff64e8be73f3eba4c7a:
    1. Independent-sibling lexicographic reordering in topoSortInitTargets / topo_sort_targets
       (both side-effect order and reverse-alphabetical error short-circuiting).
    2. Harness-only boundary classification vs actual executed production refusal.
    3. Native compiler env sanitization / boundary coverage for LD_PRELOAD, LD_AUDIT,
       GCC_EXEC_PREFIX, and PATH.
    4. Setup closure-archive subset inclusion vs exact 1:1 member bijection.
"""

from __future__ import annotations

import unittest


def model_candidate_topo_sort_init_targets(
    raw_targets: list[str], init_edges: dict[str, list[str]]
) -> list[str]:
    """Pure Python transcription of candidate WasmCache.topoSortInitTargets (lines 2757-2806)."""
    nodes = sorted(set(raw_targets))
    if len(nodes) <= 1:
        return nodes
    node_set = set(nodes)
    in_deg = {n: 0 for n in nodes}
    dependents: dict[str, list[str]] = {n: [] for n in nodes}
    for a in nodes:
        vis: set[str] = set()
        stk = list(init_edges.get(a, []))
        prereqs: set[str] = set()
        while stk:
            u = stk.pop()
            if u == a or u in vis:
                continue
            vis.add(u)
            if u in node_set and u not in prereqs:
                prereqs.add(u)
            for v in init_edges.get(u, []):
                if v not in vis:
                    stk.append(v)
        for b in prereqs:
            dependents[b].append(a)
            in_deg[a] += 1
    emitted: set[str] = set()
    ordered: list[str] = []
    for _ in range(len(nodes)):
        pick = next((n for n in nodes if n not in emitted and in_deg[n] == 0), None)
        if pick is None:
            pick = next((n for n in nodes if n not in emitted), "")
        if pick:
            emitted.add(pick)
            ordered.append(pick)
            for dep in dependents[pick]:
                if in_deg[dep] > 0:
                    in_deg[dep] -= 1
    return ordered


def evaluate_boundary_admission_claim(record: dict) -> tuple[bool, str]:
    """Require an actual executed production refusal before certifying boundary refusal."""
    if record.get("category") != "documented_soundness_boundary":
        return bool(record.get("trace_matches")), "supported"
    if not record.get("production_refusal_executed"):
        return False, "harness-only category label without executed production refusal"
    if record.get("pruned_diverged") and not record.get("production_fell_back_to_reference"):
        return False, "production planner emitted diverging pruned output"
    return bool(record.get("no_prune_reference_matches")), "verified-production-refusal"


def missing_native_env_controls(
    unset_in_subprocess_env: set[str],
    pinned_in_subprocess_env: set[str],
    hashed_in_env_boundary: set[str],
) -> set[str]:
    """Every compiler-influencing env var must be unset, pinned, or hashed in the cache key."""
    required_controls = {
        "LD_PRELOAD",
        "LD_AUDIT",
        "GCC_EXEC_PREFIX",
        "PATH",
        "CPATH",
        "C_INCLUDE_PATH",
        "COMPILER_PATH",
        "CCACHE_DISABLE",
        "LC_ALL",
    }
    covered = unset_in_subprocess_env | pinned_in_subprocess_env | hashed_in_env_boundary
    return required_controls - covered


def check_closure_member_subset_only(
    receipt_modules: list[str], archive_members: list[str]
) -> bool:
    """Pure model of candidate Setup.lean:1540-1541,1615-1620,1690-1694 (subset only)."""
    member_set = set(archive_members)
    return all((m + ".o") in member_set for m in receipt_modules)


def check_closure_member_exact_bijection(
    receipt_modules: list[str], archive_members: list[str]
) -> bool:
    """Required exact 1:1 bijection matching parent package-cli.sh."""
    if len(receipt_modules) != len(set(receipt_modules)):
        return False
    if len(archive_members) != len(set(archive_members)):
        return False
    return {m + ".o" for m in receipt_modules} == set(archive_members)


class CombinedCliCandidateReviewControlTests(unittest.TestCase):
    def test_candidate_toposort_preserves_dep_edge_but_reverses_independent_siblings(self) -> None:
        # Mirrors scenarios 08/09: explicit A -> Z dependency edge passes.
        dep_order = model_candidate_topo_sort_init_targets(
            ["initialize_Std_Z_Dep", "initialize_Std_A_User"],
            {"initialize_Std_A_User": ["initialize_Std_Z_Dep"]},
        )
        self.assertEqual(dep_order, ["initialize_Std_Z_Dep", "initialize_Std_A_User"])

        # Independent siblings (source/archive order Z before A, no edge between them):
        # candidate breaks ties lexicographically, reversing source order.
        sibling_order = model_candidate_topo_sort_init_targets(
            ["initialize_Std_Z_First", "initialize_Std_A_Second"],
            {},
        )
        self.assertEqual(
            sibling_order,
            ["initialize_Std_A_Second", "initialize_Std_Z_First"],
            "Model must reproduce candidate lexicographic tie-breaking reversal",
        )

    def test_independent_sibling_error_short_circuit_reordering_changes_observable_trace(self) -> None:
        def run_sequence(seq: list[str]) -> tuple[list[str], int]:
            trace: list[str] = []
            for fn in seq:
                if fn == "initialize_Std_Z_Fail":
                    trace.append("TRACE:init:Z_Fail")
                    return trace, 99
                if fn == "initialize_Std_A_SideEffect":
                    trace.append("TRACE:init:A_SideEffect")
            return trace, 0

        source_seq = ["initialize_Std_Z_Fail", "initialize_Std_A_SideEffect"]
        pruned_seq = model_candidate_topo_sort_init_targets(source_seq, {})
        self.assertEqual(run_sequence(source_seq), (["TRACE:init:Z_Fail"], 99))
        self.assertEqual(
            run_sequence(pruned_seq),
            (["TRACE:init:A_SideEffect", "TRACE:init:Z_Fail"], 99),
        )

    def test_harness_only_boundary_label_cannot_pass_without_executed_production_refusal(self) -> None:
        candidate_row = {
            "id": "02_initializer_only_dep_boundary",
            "category": "documented_soundness_boundary",
            "trace_matches": False,
            "pruned_diverged": True,
            "optimization_admitted": False,
            "no_prune_reference_matches": True,
            "production_refusal_executed": False,
            "production_fell_back_to_reference": False,
        }
        ok, reason = evaluate_boundary_admission_claim(candidate_row)
        self.assertFalse(ok)
        self.assertIn("without executed production refusal", reason)

        admitted_refusal_row = {
            **candidate_row,
            "production_refusal_executed": True,
            "production_fell_back_to_reference": True,
        }
        ok2, reason2 = evaluate_boundary_admission_claim(admitted_refusal_row)
        self.assertTrue(ok2)
        self.assertEqual(reason2, "verified-production-refusal")

    def test_candidate_native_env_boundary_leaves_preload_audit_exec_prefix_path_uncovered(self) -> None:
        # Exact envVars and collectNativeEnvBoundary from candidate NativeOpt.lean:211-228,251-257.
        candidate_unset: set[str] = set()
        candidate_pinned = {"TMPDIR", "TEMP", "TMP", "CCACHE_DISABLE", "LC_ALL"}
        candidate_hashed = {
            "ANDROID_NDK_HOME",
            "CCACHE_DIR",
            "COMPILER_PATH",
            "CPATH",
            "C_INCLUDE_PATH",
            "MACOSX_DEPLOYMENT_TARGET",
            "SDKROOT",
            "CCACHE_DISABLE",
            "LC_ALL",
        }
        missing = missing_native_env_controls(candidate_unset, candidate_pinned, candidate_hashed)
        self.assertEqual(missing, {"LD_PRELOAD", "LD_AUDIT", "GCC_EXEC_PREFIX", "PATH"})

        # Hardened env clearing LD_PRELOAD/LD_AUDIT/GCC_EXEC_PREFIX and pinning/hashing PATH passes.
        repaired_unset = {"LD_PRELOAD", "LD_AUDIT", "GCC_EXEC_PREFIX"}
        repaired_hashed = candidate_hashed | {"PATH"}
        self.assertEqual(
            missing_native_env_controls(repaired_unset, candidate_pinned, repaired_hashed),
            set(),
        )

    def test_setup_closure_subset_check_admits_extra_and_duplicate_members_rejected_by_bijection(
        self,
    ) -> None:
        # Extra undeclared Wasm .o member in libComponentEntry2Closure.a
        self.assertTrue(check_closure_member_subset_only(["ModA"], ["ModA.o", "RogueExtra.o"]))
        self.assertFalse(check_closure_member_exact_bijection(["ModA"], ["ModA.o", "RogueExtra.o"]))

        # Duplicate archive member name
        self.assertTrue(check_closure_member_subset_only(["ModA"], ["ModA.o", "ModA.o"]))
        self.assertFalse(check_closure_member_exact_bijection(["ModA"], ["ModA.o", "ModA.o"]))

        # Duplicate receipt module row
        self.assertTrue(check_closure_member_subset_only(["ModA", "ModA"], ["ModA.o"]))
        self.assertFalse(check_closure_member_exact_bijection(["ModA", "ModA"], ["ModA.o"]))

        # Exact bijection passes both
        self.assertTrue(check_closure_member_exact_bijection(["ModA", "ModB"], ["ModA.o", "ModB.o"]))


if __name__ == "__main__":
    unittest.main()
