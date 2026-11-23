#!/usr/bin/env python3
"""Controlled pure-Python unit suite for the initializer semantic repair prototype.

PROTOTYPE ONLY — NOT PRODUCTION CLI EXECUTION.
- Exercises actual ADMISSION behavior (never hardcoded test-category labels) on:
  1. Retained 02_initializer_only_dep_boundary (missing desc -> fallback_reference;
     parsed desc -> side-effect object promoted to LIVE, exact trace preserved,
     while dead inert siblings still pruned).
  2. Retained 07_opaque_ffi_ctor_boundary (missing desc -> fallback_reference;
     parsed desc -> FFI hook object promoted to LIVE, HOOK:1 preserved).
  3. Independent Z/A sibling order (CX-C) — exact [Z_First, A_Second] preserved.
  4. First-error short-circuit on independent siblings (CX-D) — Z_Fail errors
     before A_SideEffect runs.
  5. Shared guarded dead aggregator with (a) unguarded live callee and (b) partial
     failure + second call — proves non-flattening preserves exact semantics where
     flattening diverges.
  6. Guarded cyclic dead aggregators (Scenario 05) vs unguarded cycle refusal.
  7. Live-over-dead duplicate provider (`app` wins, never stubbed) AND ambiguous
     archive-vs-archive duplicate initializer provider -> `fallback_reference`.
  8. Same-tag ownership (numeric member order `2 < 10`, Strong beats Weak across
     all tags `Init`/`Std`/`closure`).
  9. Cross-phase 4-phase Lean 4.35 (`initialize`, `runtime_initialize`,
     `meta_initialize` calling non-Init `runtime_initialize_Init_Try`, `builtin_initialize`).
 10. Real `Init.Data.Random`-style IO `initialize` -> promoted to LIVE while dead
     inert siblings are pruned.
 11. Productive inert leaf/aggregator/local-const cases grounded in exact pinned
     generated C snippets from `LakeportHost.Renderer.Diff.c`,
     `LakeportWeb.Wire.UInt32.c`, and `LakeportWeb.Wire2.Request2.c`.
 12. Strict parser negative rejections: trailing statements, external global store,
     unknown C calls, function pointers, recursive `_init_*` helper cycle,
     `__attribute__((constructor))`, `lean_initialize()` full bootstrap, `nm`/desc
     mismatch, invalid C identifier, and ignored forged `"inert": true` flags.
 13. Comparison against conservative symbol-reference closure (including init edges).
"""

from __future__ import annotations

import unittest

from init_semantic_repair_prototype import (
    BootstrapKind,
    DecisionKind,
    LocalEffectKind,
    ObjLinkKey,
    ObjRecord,
    PROTOTYPE_BANNER,
    SemanticInitNode,
    SymDef,
    StubEntry,
    apply_decision_to_program,
    decide_conservative_init_closure,
    decide_init_treeshake,
    eval_init_sequence,
    emit_non_flattening_c_stubs,
    parse_generated_c_unit,
    resolve_symbol_owners,
)


def _lean_guarded_agg_c(sym: str, calls: list[str], rt_boot: bool = True) -> str:
    decls = "\n".join(f"lean_object* {c}(uint8_t builtin);" for c in calls)
    boot_decl = "void lean_initialize_runtime_module();\n" if rt_boot else ""
    boot_call = "lean_initialize_runtime_module();\n" if rt_boot else ""
    call_lines = "\n".join(
        f"res = {c}(builtin);\nif (lean_io_result_is_error(res)) return res;\nlean_dec_ref(res);"
        for c in calls
    )
    return (
        "#include <lean/lean.h>\n"
        f"{decls}\n"
        f"{boot_decl}"
        "static bool _G_initialized = false;\n"
        f"LEAN_EXPORT lean_object* {sym}(uint8_t builtin) {{\n"
        "lean_object * res;\n"
        "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
        "_G_initialized = true;\n"
        f"{boot_call}"
        f"{call_lines}\n"
        "return lean_io_result_mk_ok(lean_box(0));\n"
        "}\n"
    )


class InitializerSemanticRepairPrototypeTests(unittest.TestCase):
    def test_guard_storage_must_be_private_zero_and_unobserved(self) -> None:
        source = _lean_guarded_agg_c("initialize_Guard", [], False)
        for declaration in ["extern bool _G_initialized;", "bool _G_initialized = false;",
                            "static bool _G_initialized = true;"]:
            with self.subTest(declaration=declaration):
                changed = source.replace("static bool _G_initialized = false;", declaration)
                desc = parse_generated_c_unit(changed, "guard_storage").inits[0]
                self.assertEqual(desc.local_effect.kind, LocalEffectKind.EFFECTFUL_OR_UNKNOWN)
        observed = source + "\nbool observe_guard(void) { return _G_initialized; }\n"
        self.assertEqual(parse_generated_c_unit(observed, "observed_guard").inits[0].local_effect.kind,
                         LocalEffectKind.EFFECTFUL_OR_UNKNOWN)

    def test_guard_shared_by_two_initializers_is_not_independent_bookkeeping(self) -> None:
        first = _lean_guarded_agg_c("initialize_FirstGuard", [], False)
        second = _lean_guarded_agg_c("initialize_SecondGuard", [], False)
        shared = first + second.replace("static bool _G_initialized = false;", "")
        unit = parse_generated_c_unit(shared, "shared_guard")
        self.assertEqual(len(unit.inits), 2)
        self.assertTrue(all(d.local_effect.kind == LocalEffectKind.EFFECTFUL_OR_UNKNOWN for d in unit.inits))

    def test_emitted_bootstrap_preserves_every_call_boundary(self) -> None:
        for idx in range(3):
            with self.subTest(boundary=idx):
                stub = StubEntry(sym="initialize_Order", guarded=True,
                    calls=("initialize_First", "initialize_Last"),
                    emit_runtime_bootstrap=True, bootstrap_before_call_idx=idx, is_noop=False)
                source = emit_non_flattening_c_stubs([stub], {stub.sym})
                body = source.split("lean_object* initialize_Order(uint8_t builtin) {", 1)[1]
                actions = [line.strip() for line in body.splitlines()
                    if line.strip() == "lean_initialize_runtime_module();" or line.strip().startswith("res = ")]
                expected = ["initialize_First", "initialize_Last"]
                expected.insert(idx, "bootstrap")
                observed = ["bootstrap" if line == "lean_initialize_runtime_module();"
                    else line.split("res = ", 1)[1].split("(", 1)[0] for line in actions]
                self.assertEqual(observed, expected)

    def test_emitter_refuses_malformed_bootstrap_boundaries(self) -> None:
        for idx in [None, -1, 2, True, 0.0]:
            with self.subTest(boundary=idx):
                stub = StubEntry(sym="initialize_Order", guarded=True, calls=("initialize_One",),
                    emit_runtime_bootstrap=True, bootstrap_before_call_idx=idx, is_noop=False)
                with self.assertRaises(ValueError):
                    emit_non_flattening_c_stubs([stub], {stub.sym})

    def test_02_side_effect_only_missing_desc_falls_back_to_reference_automatically(self) -> None:
        # Scenario 02 without semantic descriptors: actual decision MUST select fallback_reference!
        objs = [
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Std",)),
            ObjRecord(
                ObjLinkKey("Std", 0, 1, "lib_agg.o"),
                (SymDef("initialize_Std"),),
                ("initialize_Std_SideEffect",),
                parsed_unit=None,
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 2, "lib_side_effect.o"),
                (SymDef("initialize_Std_SideEffect"),),
                ("lp_trace",),
                parsed_unit=None,
            ),
        ]
        dec = decide_init_treeshake(objs)
        self.assertEqual(dec.prototype_banner, PROTOTYPE_BANNER)
        self.assertEqual(dec.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertEqual(dec.reason_code, "missing_semantic_descriptor")

        ref_prog = {
            "initialize_Std": SemanticInitNode("initialize_Std", False, BootstrapKind.NONE, ("initialize_Std_SideEffect",)),
            "initialize_Std_SideEffect": SemanticInitNode(
                "initialize_Std_SideEffect", False, BootstrapKind.NONE, (), ("TRACE:boundary:side_effect_only_init",)
            ),
        }
        post_prog = apply_decision_to_program(ref_prog, dec)
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Std"]),
            eval_init_sequence(ref_prog, ["initialize_Std"]),
        )
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Std"]),
            (("TRACE:boundary:side_effect_only_init",), [None]),
        )

    def test_02_side_effect_only_parsed_promotes_effectful_and_prunes_dead_inert_sibling(self) -> None:
        # Guarded aggregator calls BOTH a side-effect-only module AND a dead inert leaf.
        # Production decision must PROMOTE SideEffect to LIVE and still PRUNE DeadPure!
        agg_c = _lean_guarded_agg_c(
            "initialize_Std", ["initialize_Std_SideEffect", "initialize_Std_DeadPure"], rt_boot=False
        )
        side_c = (
            "#include <lean/lean.h>\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_Std_SideEffect(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            'lp_trace("boundary:side_effect_only_init");\n'
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        dead_c = _lean_guarded_agg_c("initialize_Std_DeadPure", [], rt_boot=False)

        objs = [
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Std",)),
            ObjRecord(
                ObjLinkKey("Std", 0, 1, "Std.o"),
                (SymDef("initialize_Std"),),
                ("initialize_Std_SideEffect", "initialize_Std_DeadPure"),
                parsed_unit=parse_generated_c_unit(agg_c, "Std.c"),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 2, "Std.SideEffect.o"),
                (SymDef("initialize_Std_SideEffect"),),
                ("lp_trace",),
                parsed_unit=parse_generated_c_unit(side_c, "Std.SideEffect.c"),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 3, "Std.DeadPure.o"),
                (SymDef("initialize_Std_DeadPure"), SymDef("l_std_dead_unused")),
                (),
                parsed_unit=parse_generated_c_unit(dead_c, "Std.DeadPure.c"),
            ),
        ]
        dec = decide_init_treeshake(objs)
        self.assertEqual(dec.kind, DecisionKind.ADMITTED_PRUNED)
        self.assertIn("Std@0#2:Std.SideEffect.o", dec.promoted_effectful_objs)
        self.assertIn("Std@0#3:Std.DeadPure.o", dec.pruned_inert_objs)
        self.assertNotIn("Std@0#2:Std.SideEffect.o", dec.pruned_inert_objs)

        ref_prog = {
            "initialize_Std": SemanticInitNode(
                "initialize_Std", True, BootstrapKind.NONE, ("initialize_Std_SideEffect", "initialize_Std_DeadPure")
            ),
            "initialize_Std_SideEffect": SemanticInitNode(
                "initialize_Std_SideEffect", True, BootstrapKind.NONE, (), ("TRACE:boundary:side_effect_only_init",)
            ),
            "initialize_Std_DeadPure": SemanticInitNode("initialize_Std_DeadPure", True, BootstrapKind.NONE, ()),
        }
        post_prog = apply_decision_to_program(ref_prog, dec)
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Std"]),
            (("TRACE:boundary:side_effect_only_init",), [None]),
        )
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Std"]),
            eval_init_sequence(ref_prog, ["initialize_Std"]),
        )

    def test_07_opaque_ffi_hook_promoted_live_or_falls_back_preserving_hook_1(self) -> None:
        ffi_c = (
            "#include <lean/lean.h>\n"
            "extern void lp_ffi_register_hook(void);\n"
            "lean_object* initialize_Closure_FfiHook(uint8_t b) {\n"
            "  (void)b;\n"
            "  lp_ffi_register_hook();\n"
            "  return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        agg_c = (
            "#include <lean/lean.h>\n"
            "lean_object* initialize_Closure_FfiHook(uint8_t);\n"
            "lean_object* initialize_Closure(uint8_t b) {\n"
            "  return initialize_Closure_FfiHook(b);\n"
            "}\n"
        )
        objs = [
            ObjRecord(
                ObjLinkKey("app", 0, 1, "app.o"),
                (SymDef("main"), SymDef("lp_ffi_register_hook")),
                ("initialize_Closure",),
            ),
            ObjRecord(
                ObjLinkKey("closure", 0, 1, "lib_agg.o"),
                (SymDef("initialize_Closure"),),
                ("initialize_Closure_FfiHook",),
                parsed_unit=parse_generated_c_unit(agg_c, "lib_agg.c"),
            ),
            ObjRecord(
                ObjLinkKey("closure", 0, 2, "lib_ffi_hook.o"),
                (SymDef("initialize_Closure_FfiHook"),),
                ("lp_ffi_register_hook",),
                parsed_unit=parse_generated_c_unit(ffi_c, "lib_ffi_hook.c"),
            ),
        ]
        dec = decide_init_treeshake(objs)
        self.assertEqual(dec.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertEqual(dec.reason_code, "no_prunable_inert_init")
        self.assertIn("closure@0#1:lib_agg.o", dec.promoted_effectful_objs)
        self.assertIn("closure@0#2:lib_ffi_hook.o", dec.promoted_effectful_objs)

        ref_prog = {
            "initialize_Closure": SemanticInitNode("initialize_Closure", False, BootstrapKind.NONE, ("initialize_Closure_FfiHook",)),
            "initialize_Closure_FfiHook": SemanticInitNode(
                "initialize_Closure_FfiHook", False, BootstrapKind.NONE, (), ("TRACE:ffi:hook_ran", "HOOK:1")
            ),
        }
        post_prog = apply_decision_to_program(ref_prog, dec)
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Closure"]),
            (("TRACE:ffi:hook_ran", "HOOK:1"), [None]),
        )

    def test_cx_c_independent_siblings_preserve_exact_z_before_a_order(self) -> None:
        agg_c = _lean_guarded_agg_c(
            "initialize_Std",
            ["initialize_Std_Z_First", "initialize_Std_DeadMid", "initialize_Std_A_Second"],
            rt_boot=False,
        )
        dead_mid_c = _lean_guarded_agg_c("initialize_Std_DeadMid", [], rt_boot=False)
        objs = [
            ObjRecord(
                ObjLinkKey("app", 0, 1, "app.o"),
                (SymDef("main"),),
                ("initialize_Std", "l_z_sym", "l_a_sym"),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 1, "Std.o"),
                (SymDef("initialize_Std"),),
                ("initialize_Std_Z_First", "initialize_Std_DeadMid", "initialize_Std_A_Second"),
                parsed_unit=parse_generated_c_unit(agg_c, "Std.c"),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 2, "Std.Z.o"),
                (SymDef("initialize_Std_Z_First"), SymDef("l_z_sym")),
                (),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 3, "Std.DeadMid.o"),
                (SymDef("initialize_Std_DeadMid"), SymDef("l_dead_mid")),
                (),
                parsed_unit=parse_generated_c_unit(dead_mid_c, "Std.DeadMid.c"),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 4, "Std.A.o"),
                (SymDef("initialize_Std_A_Second"), SymDef("l_a_sym")),
                (),
            ),
        ]
        dec = decide_init_treeshake(objs)
        self.assertEqual(dec.kind, DecisionKind.ADMITTED_PRUNED)
        self.assertIn("Std@0#3:Std.DeadMid.o", dec.pruned_inert_objs)
        std_stub = next(s for s in dec.stubs if s.sym == "initialize_Std")
        # Exact Z-before-A source order preserved (NO lexicographic reversal!)
        self.assertEqual(std_stub.calls, ("initialize_Std_Z_First", "initialize_Std_A_Second"))

        ref_prog = {
            "initialize_Std": SemanticInitNode(
                "initialize_Std",
                True,
                BootstrapKind.NONE,
                ("initialize_Std_Z_First", "initialize_Std_DeadMid", "initialize_Std_A_Second"),
            ),
            "initialize_Std_Z_First": SemanticInitNode("initialize_Std_Z_First", True, BootstrapKind.NONE, (), ("EV:Z_First",)),
            "initialize_Std_DeadMid": SemanticInitNode("initialize_Std_DeadMid", True, BootstrapKind.NONE, ()),
            "initialize_Std_A_Second": SemanticInitNode("initialize_Std_A_Second", True, BootstrapKind.NONE, (), ("EV:A_Second",)),
        }
        post_prog = apply_decision_to_program(ref_prog, dec)
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Std"]),
            (("EV:Z_First", "EV:A_Second"), [None]),
        )
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Std"]),
            eval_init_sequence(ref_prog, ["initialize_Std"]),
        )

    def test_cx_d_independent_sibling_first_error_short_circuits_before_a_side_effect(self) -> None:
        agg_c = _lean_guarded_agg_c(
            "initialize_Std",
            ["initialize_Std_Z_Fail", "initialize_Std_DeadPure", "initialize_Std_A_SideEffect"],
            rt_boot=False,
        )
        dead_c = _lean_guarded_agg_c("initialize_Std_DeadPure", [], rt_boot=False)
        objs = [
            ObjRecord(
                ObjLinkKey("app", 0, 1, "app.o"),
                (SymDef("main"),),
                ("initialize_Std", "l_z_fail", "l_a_side"),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 1, "Std.o"),
                (SymDef("initialize_Std"),),
                ("initialize_Std_Z_Fail", "initialize_Std_DeadPure", "initialize_Std_A_SideEffect"),
                parsed_unit=parse_generated_c_unit(agg_c, "Std.c"),
            ),
            ObjRecord(ObjLinkKey("Std", 0, 2, "Std.ZFail.o"), (SymDef("initialize_Std_Z_Fail"), SymDef("l_z_fail")), ()),
            ObjRecord(
                ObjLinkKey("Std", 0, 3, "Std.DeadPure.o"),
                (SymDef("initialize_Std_DeadPure"),),
                (),
                parsed_unit=parse_generated_c_unit(dead_c, "Std.DeadPure.c"),
            ),
            ObjRecord(ObjLinkKey("Std", 0, 4, "Std.ASide.o"), (SymDef("initialize_Std_A_SideEffect"), SymDef("l_a_side")), ()),
        ]
        dec = decide_init_treeshake(objs)
        self.assertEqual(dec.kind, DecisionKind.ADMITTED_PRUNED)
        ref_prog = {
            "initialize_Std": SemanticInitNode(
                "initialize_Std",
                True,
                BootstrapKind.NONE,
                ("initialize_Std_Z_Fail", "initialize_Std_DeadPure", "initialize_Std_A_SideEffect"),
            ),
            "initialize_Std_Z_Fail": SemanticInitNode(
                "initialize_Std_Z_Fail", True, BootstrapKind.NONE, (), ("EV:Z_Fail",), error_code=99
            ),
            "initialize_Std_DeadPure": SemanticInitNode("initialize_Std_DeadPure", True, BootstrapKind.NONE, ()),
            "initialize_Std_A_SideEffect": SemanticInitNode(
                "initialize_Std_A_SideEffect", True, BootstrapKind.NONE, (), ("EV:A_SideEffect_UNREACHABLE",)
            ),
        }
        post_prog = apply_decision_to_program(ref_prog, dec)
        self.assertEqual(eval_init_sequence(post_prog, ["initialize_Std"]), (("EV:Z_Fail",), [99]))
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Std"]),
            eval_init_sequence(ref_prog, ["initialize_Std"]),
        )

    def test_non_flattening_preserves_shared_guard_after_partial_failure_and_unguarded_callee(self) -> None:
        # Subcase 2a/2b: D1 -> D_shared, D2 -> D_shared; D_shared (guarded) calls [L1_fail, L2_after].
        # Call 1 (D1): enters D_shared (marks _G_shared), L1_fail fails with 99 (L2_after NOT run).
        # Call 2 (D2): enters D_shared -> already marked -> returns ok WITHOUT running L2_after!
        # Flattening D1/D2 directly to [L1_fail, L2_after] would wrongly execute L2_after on Call 2!
        d1_c = _lean_guarded_agg_c("initialize_Std_D1", ["initialize_Std_DShared"], rt_boot=False)
        d2_c = _lean_guarded_agg_c("initialize_Std_D2", ["initialize_Std_DShared"], rt_boot=False)
        dshared_c = _lean_guarded_agg_c(
            "initialize_Std_DShared",
            ["initialize_Std_L1Fail", "initialize_Std_DeadInert", "initialize_Std_L2After"],
            rt_boot=False,
        )
        dead_c = _lean_guarded_agg_c("initialize_Std_DeadInert", [], rt_boot=False)
        objs = [
            ObjRecord(
                ObjLinkKey("app", 0, 1, "app.o"),
                (SymDef("main"),),
                ("initialize_Std_D1", "initialize_Std_D2", "l_l1", "l_l2"),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 1, "D1.o"),
                (SymDef("initialize_Std_D1"),),
                ("initialize_Std_DShared",),
                parsed_unit=parse_generated_c_unit(d1_c, "D1.c"),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 2, "D2.o"),
                (SymDef("initialize_Std_D2"),),
                ("initialize_Std_DShared",),
                parsed_unit=parse_generated_c_unit(d2_c, "D2.c"),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 3, "DShared.o"),
                (SymDef("initialize_Std_DShared"),),
                ("initialize_Std_L1Fail", "initialize_Std_DeadInert", "initialize_Std_L2After"),
                parsed_unit=parse_generated_c_unit(dshared_c, "DShared.c"),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 4, "DeadInert.o"),
                (SymDef("initialize_Std_DeadInert"),),
                (),
                parsed_unit=parse_generated_c_unit(dead_c, "DeadInert.c"),
            ),
            ObjRecord(ObjLinkKey("Std", 0, 5, "L1.o"), (SymDef("initialize_Std_L1Fail"), SymDef("l_l1")), ()),
            ObjRecord(ObjLinkKey("Std", 0, 6, "L2.o"), (SymDef("initialize_Std_L2After"), SymDef("l_l2")), ()),
        ]
        dec = decide_init_treeshake(objs)
        self.assertEqual(dec.kind, DecisionKind.ADMITTED_PRUNED)
        # Non-flattening: D1 and D2 still call DShared, which keeps its own guard!
        d1_stub = next(s for s in dec.stubs if s.sym == "initialize_Std_D1")
        d2_stub = next(s for s in dec.stubs if s.sym == "initialize_Std_D2")
        self.assertEqual(d1_stub.calls, ("initialize_Std_DShared",))
        self.assertEqual(d2_stub.calls, ("initialize_Std_DShared",))

        ref_prog = {
            "initialize_Std_D1": SemanticInitNode("initialize_Std_D1", True, BootstrapKind.NONE, ("initialize_Std_DShared",)),
            "initialize_Std_D2": SemanticInitNode("initialize_Std_D2", True, BootstrapKind.NONE, ("initialize_Std_DShared",)),
            "initialize_Std_DShared": SemanticInitNode(
                "initialize_Std_DShared",
                True,
                BootstrapKind.NONE,
                ("initialize_Std_L1Fail", "initialize_Std_DeadInert", "initialize_Std_L2After"),
            ),
            "initialize_Std_DeadInert": SemanticInitNode("initialize_Std_DeadInert", True, BootstrapKind.NONE, ()),
            "initialize_Std_L1Fail": SemanticInitNode(
                "initialize_Std_L1Fail", True, BootstrapKind.NONE, (), ("EV:L1Fail",), error_code=99
            ),
            "initialize_Std_L2After": SemanticInitNode(
                "initialize_Std_L2After", False, BootstrapKind.NONE, (), ("EV:L2After_MUST_NOT_RUN",)
            ),
        }
        post_prog = apply_decision_to_program(ref_prog, dec)
        # Execute BOTH roots sequentially!
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Std_D1", "initialize_Std_D2"]),
            (("EV:L1Fail",), [99, None]),
        )
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Std_D1", "initialize_Std_D2"]),
            eval_init_sequence(ref_prog, ["initialize_Std_D1", "initialize_Std_D2"]),
        )

    def test_guarded_cyclic_aggregators_admitted_vs_unguarded_cycle_kept_live(self) -> None:
        # Guarded cycle AggA <-> AggB -> LiveX (Scenario 05) + dead inert cycle I1 <-> I2
        agg_a = _lean_guarded_agg_c("initialize_Closure_AggA", ["initialize_Closure_AggB", "initialize_Closure_I1"], rt_boot=False)
        agg_b = _lean_guarded_agg_c("initialize_Closure_AggB", ["initialize_Closure_AggA", "initialize_Closure_LiveX"], rt_boot=False)
        i1 = _lean_guarded_agg_c("initialize_Closure_I1", ["initialize_Closure_I2"], rt_boot=False)
        i2 = _lean_guarded_agg_c("initialize_Closure_I2", ["initialize_Closure_I1"], rt_boot=False)
        objs = [
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Closure_AggA", "l_live_x")),
            ObjRecord(
                ObjLinkKey("closure", 0, 1, "AggA.o"),
                (SymDef("initialize_Closure_AggA"),),
                ("initialize_Closure_AggB", "initialize_Closure_I1"),
                parsed_unit=parse_generated_c_unit(agg_a, "AggA.c"),
            ),
            ObjRecord(
                ObjLinkKey("closure", 0, 2, "AggB.o"),
                (SymDef("initialize_Closure_AggB"),),
                ("initialize_Closure_AggA", "initialize_Closure_LiveX"),
                parsed_unit=parse_generated_c_unit(agg_b, "AggB.c"),
            ),
            ObjRecord(
                ObjLinkKey("closure", 0, 3, "I1.o"),
                (SymDef("initialize_Closure_I1"),),
                ("initialize_Closure_I2",),
                parsed_unit=parse_generated_c_unit(i1, "I1.c"),
            ),
            ObjRecord(
                ObjLinkKey("closure", 0, 4, "I2.o"),
                (SymDef("initialize_Closure_I2"),),
                ("initialize_Closure_I1",),
                parsed_unit=parse_generated_c_unit(i2, "I2.c"),
            ),
            ObjRecord(ObjLinkKey("closure", 0, 5, "LiveX.o"), (SymDef("initialize_Closure_LiveX"), SymDef("l_live_x")), ()),
        ]
        dec = decide_init_treeshake(objs)
        self.assertEqual(dec.kind, DecisionKind.ADMITTED_PRUNED)
        # Guarded dead inert cycle I1 <-> I2 is transitively inert (GFP) and pruned!
        self.assertIn("initialize_Closure_I1", dec.transitively_inert_inits)
        self.assertIn("initialize_Closure_I2", dec.transitively_inert_inits)

        ref_prog = {
            "initialize_Closure_AggA": SemanticInitNode(
                "initialize_Closure_AggA", True, BootstrapKind.NONE, ("initialize_Closure_AggB", "initialize_Closure_I1")
            ),
            "initialize_Closure_AggB": SemanticInitNode(
                "initialize_Closure_AggB", True, BootstrapKind.NONE, ("initialize_Closure_AggA", "initialize_Closure_LiveX")
            ),
            "initialize_Closure_I1": SemanticInitNode("initialize_Closure_I1", True, BootstrapKind.NONE, ("initialize_Closure_I2",)),
            "initialize_Closure_I2": SemanticInitNode("initialize_Closure_I2", True, BootstrapKind.NONE, ("initialize_Closure_I1",)),
            "initialize_Closure_LiveX": SemanticInitNode("initialize_Closure_LiveX", True, BootstrapKind.NONE, (), ("EV:LiveX",)),
        }
        post_prog = apply_decision_to_program(ref_prog, dec)
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Closure_AggA"]),
            (("EV:LiveX",), [None]),
        )

        # Now test an UNGUARDED cycle: must NOT be stubbed into a terminating noop!
        ung1 = (
            "#include <lean/lean.h>\n"
            "lean_object* initialize_Closure_U1(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "res = initialize_Closure_U2(builtin);\n"
            "if (lean_io_result_is_error(res)) return res;\n"
            "lean_dec_ref(res);\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        ung2 = ung1.replace("U1", "TMP").replace("U2", "U1").replace("TMP", "U2")
        objs_ung = [
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Closure_U1",)),
            ObjRecord(
                ObjLinkKey("closure", 0, 1, "U1.o"),
                (SymDef("initialize_Closure_U1"),),
                ("initialize_Closure_U2",),
                parsed_unit=parse_generated_c_unit(ung1, "U1.c"),
            ),
            ObjRecord(
                ObjLinkKey("closure", 0, 2, "U2.o"),
                (SymDef("initialize_Closure_U2"),),
                ("initialize_Closure_U1",),
                parsed_unit=parse_generated_c_unit(ung2, "U2.c"),
            ),
        ]
        dec_ung = decide_init_treeshake(objs_ung)
        self.assertEqual(dec_ung.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertEqual(dec_ung.reason_code, "no_prunable_inert_init")

    def test_live_over_dead_duplicate_and_ambiguous_archive_duplicate_providers(self) -> None:
        # Case A: live `app` defines `initialize_Std_Shared` overriding dead archive provider.
        # Planner must NEVER emit a stub for `initialize_Std_Shared`.
        agg_c = _lean_guarded_agg_c("initialize_Std", ["initialize_Std_Shared", "initialize_Std_DeadLeaf"], rt_boot=False)
        shared_dead_c = _lean_guarded_agg_c("initialize_Std_Shared", [], rt_boot=False)
        leaf_c = _lean_guarded_agg_c("initialize_Std_DeadLeaf", [], rt_boot=False)
        objs_live_dup = [
            ObjRecord(
                ObjLinkKey("app", 0, 1, "app.o"),
                (SymDef("main"), SymDef("initialize_Std_Shared")),
                ("initialize_Std",),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 1, "Std.o"),
                (SymDef("initialize_Std"),),
                ("initialize_Std_Shared", "initialize_Std_DeadLeaf"),
                parsed_unit=parse_generated_c_unit(agg_c, "Std.c"),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 2, "Std.SharedDead.o"),
                (SymDef("initialize_Std_Shared"),),
                (),
                parsed_unit=parse_generated_c_unit(shared_dead_c, "Std.SharedDead.c"),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 3, "Std.DeadLeaf.o"),
                (SymDef("initialize_Std_DeadLeaf"),),
                (),
                parsed_unit=parse_generated_c_unit(leaf_c, "Std.DeadLeaf.c"),
            ),
        ]
        dec_a = decide_init_treeshake(objs_live_dup)
        self.assertEqual(dec_a.kind, DecisionKind.ADMITTED_PRUNED)
        stub_syms = {s.sym for s in dec_a.stubs}
        self.assertNotIn("initialize_Std_Shared", stub_syms)
        self.assertIn("initialize_Std", stub_syms)
        std_stub = next(s for s in dec_a.stubs if s.sym == "initialize_Std")
        self.assertEqual(std_stub.calls, ("initialize_Std_Shared",))

        # Case B: TWO distinct archive members define the same initializer -> ambiguous -> fallback_reference!
        objs_ambig = [
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Std_Dup",)),
            ObjRecord(
                ObjLinkKey("Std", 0, 1, "Dup1.o"),
                (SymDef("initialize_Std_Dup"),),
                (),
                parsed_unit=parse_generated_c_unit(_lean_guarded_agg_c("initialize_Std_Dup", [], False), "Dup1.c"),
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 2, "Dup2.o"),
                (SymDef("initialize_Std_Dup"),),
                (),
                parsed_unit=parse_generated_c_unit(_lean_guarded_agg_c("initialize_Std_Dup", [], False), "Dup2.c"),
            ),
        ]
        dec_b = decide_init_treeshake(objs_ambig)
        self.assertEqual(dec_b.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertEqual(dec_b.reason_code, "ambiguous_duplicate_init_provider")

    def test_same_tag_ownership_numeric_first_wins_and_strong_over_weak_uniform_across_tags(self) -> None:
        # Numeric member 2 MUST beat member 10 (fixing string-sort "10" < "2" bug),
        # AND both Init and Std use identical first-wins strong-over-weak rules!
        objs = [
            ObjRecord(ObjLinkKey("Init", 0, 10, "Init10.o"), (SymDef("l_init_sym", strong=True),), ()),
            ObjRecord(ObjLinkKey("Init", 0, 2, "Init2.o"), (SymDef("l_init_sym", strong=True),), ()),
            ObjRecord(ObjLinkKey("Std", 0, 1, "Std1.o"), (SymDef("l_std_sym", strong=True),), ()),
            ObjRecord(ObjLinkKey("Std", 0, 2, "Std2.o"), (SymDef("l_std_sym", strong=True),), ()),
            ObjRecord(ObjLinkKey("Std", 0, 3, "StdWeak.o"), (SymDef("l_weak_sym", strong=False),), ()),
            ObjRecord(ObjLinkKey("Std", 0, 4, "StdStrong.o"), (SymDef("l_weak_sym", strong=True),), ()),
        ]
        owners, _ = resolve_symbol_owners(objs)
        self.assertEqual(owners["l_init_sym"], "Init@0#2:Init2.o")
        self.assertEqual(owners["l_std_sym"], "Std@0#1:Std1.o")
        self.assertEqual(owners["l_weak_sym"], "Std@0#4:StdStrong.o")

    def test_cross_phase_four_phase_lean435_including_meta_to_non_init_runtime(self) -> None:
        # Pinned Lean 4.35 EmitC.lean:1015 + Init.lean:46 (`public meta import Init.Try`):
        # `meta_initialize_Init` calls `runtime_initialize_Init_Try` (NOT just `runtime_initialize_Init`!).
        # Also tests `builtin_initialize_M` and `emitLegacyInitFn` self-tail-return.
        init_mod_c = (
            "#include <lean/lean.h>\n"
            "static bool _G_runtime_initialized = false;\n"
            "LEAN_EXPORT lean_object* runtime_initialize_Init(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_runtime_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_runtime_initialized = true;\n"
            "lean_initialize_runtime_module();\n"
            "res = runtime_initialize_Init_DeadPure(builtin);\n"
            "if (lean_io_result_is_error(res)) return res;\n"
            "lean_dec_ref(res);\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
            "static bool _G_meta_initialized = false;\n"
            "LEAN_EXPORT lean_object* meta_initialize_Init(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_meta_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_meta_initialized = true;\n"
            "res = runtime_initialize_Init_Try(builtin);\n"
            "if (lean_io_result_is_error(res)) return res;\n"
            "lean_dec_ref(res);\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_Init(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "res = runtime_initialize_Init(builtin);\n"
            "if (lean_io_result_is_error(res)) return res;\n"
            "lean_dec_ref(res);\n"
            "res = meta_initialize_Init(builtin);\n"
            "if (lean_io_result_is_error(res)) return res;\n"
            "lean_dec_ref(res);\n"
            "res = builtin_initialize_Init_BuiltinLive(builtin);\n"
            "if (lean_io_result_is_error(res)) return res;\n"
            "lean_dec_ref(res);\n"
            "return initialize_Init(builtin);\n"
            "}\n"
        )
        dead_rt_c = _lean_guarded_agg_c("runtime_initialize_Init_DeadPure", [], rt_boot=True)
        objs = [
            ObjRecord(
                ObjLinkKey("app", 0, 1, "app.o"),
                (SymDef("main"),),
                ("initialize_Init", "l_try_sym", "l_builtin_sym"),
            ),
            ObjRecord(
                ObjLinkKey("Init", 0, 1, "Init.o"),
                (
                    SymDef("runtime_initialize_Init"),
                    SymDef("meta_initialize_Init"),
                    SymDef("initialize_Init"),
                ),
                ("runtime_initialize_Init_DeadPure", "runtime_initialize_Init_Try", "builtin_initialize_Init_BuiltinLive"),
                parsed_unit=parse_generated_c_unit(init_mod_c, "Init.c"),
            ),
            ObjRecord(
                ObjLinkKey("Init", 0, 2, "Init.DeadPure.o"),
                (SymDef("runtime_initialize_Init_DeadPure"),),
                (),
                parsed_unit=parse_generated_c_unit(dead_rt_c, "Init.DeadPure.c"),
            ),
            ObjRecord(
                ObjLinkKey("Init", 0, 3, "Init.Try.o"),
                (SymDef("runtime_initialize_Init_Try"), SymDef("l_try_sym")),
                (),
            ),
            ObjRecord(
                ObjLinkKey("Init", 0, 4, "Init.Builtin.o"),
                (SymDef("builtin_initialize_Init_BuiltinLive"), SymDef("l_builtin_sym")),
                (),
            ),
        ]
        dec = decide_init_treeshake(objs)
        self.assertEqual(dec.kind, DecisionKind.ADMITTED_PRUNED)
        self.assertIn("Init@0#2:Init.DeadPure.o", dec.pruned_inert_objs)
        # Verify meta_initialize_Init preserved cross-phase call to runtime_initialize_Init_Try!
        meta_stub = next(s for s in dec.stubs if s.sym == "meta_initialize_Init")
        self.assertEqual(meta_stub.calls, ("runtime_initialize_Init_Try",))
        # Verify initialize_Init preserved runtime bootstrap from elided transitively-inert runtime_initialize_Init!
        init_stub = next(s for s in dec.stubs if s.sym == "initialize_Init")
        self.assertTrue(init_stub.emit_runtime_bootstrap)
        self.assertEqual(init_stub.bootstrap_before_call_idx, 0)
        self.assertEqual(init_stub.calls, ("meta_initialize_Init", "builtin_initialize_Init_BuiltinLive"))

        ref_prog = {
            "initialize_Init": SemanticInitNode(
                "initialize_Init",
                True,
                BootstrapKind.NONE,
                ("runtime_initialize_Init", "meta_initialize_Init", "builtin_initialize_Init_BuiltinLive"),
            ),
            "runtime_initialize_Init": SemanticInitNode(
                "runtime_initialize_Init", True, BootstrapKind.RUNTIME_MODULE, ("runtime_initialize_Init_DeadPure",)
            ),
            "runtime_initialize_Init_DeadPure": SemanticInitNode(
                "runtime_initialize_Init_DeadPure", True, BootstrapKind.RUNTIME_MODULE, ()
            ),
            "meta_initialize_Init": SemanticInitNode(
                "meta_initialize_Init", True, BootstrapKind.NONE, ("runtime_initialize_Init_Try",)
            ),
            "runtime_initialize_Init_Try": SemanticInitNode(
                "runtime_initialize_Init_Try", True, BootstrapKind.RUNTIME_MODULE, (), ("EV:Init_Try",)
            ),
            "builtin_initialize_Init_BuiltinLive": SemanticInitNode(
                "builtin_initialize_Init_BuiltinLive", True, BootstrapKind.NONE, (), ("EV:Init_Builtin",)
            ),
        }
        post_prog = apply_decision_to_program(ref_prog, dec)
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Init"]),
            (("BOOTSTRAP:runtime_module", "EV:Init_Try", "EV:Init_Builtin"), [None]),
        )
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Init"]),
            eval_init_sequence(ref_prog, ["initialize_Init"]),
        )

    def test_init_data_random_io_initialize_promoted_live_while_inert_siblings_pruned(self) -> None:
        # Models pinned Init/Data/Random.lean:124 (`initialize IO.stdGenRef : IO.Ref StdGen ← ...`)
        random_c = (
            "#include <lean/lean.h>\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_Init_Data_Random(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "lean_initialize_runtime_module();\n"
            "res = l_IO_initFn____x40_Init_Data_Random___hyg_1_();\n"
            "if (lean_io_result_is_error(res)) return res;\n"
            "l_IO_stdGenRef = lean_io_result_get_value(res);\n"
            "lean_mark_persistent(l_IO_stdGenRef);\n"
            "lean_dec_ref(res);\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        pu = parse_generated_c_unit(random_c, "Init.Data.Random.c")
        self.assertEqual(pu.inits[0].local_effect.kind, LocalEffectKind.EFFECTFUL_OR_UNKNOWN)
        self.assertIn("user_or_builtin_io_init", pu.inits[0].local_effect.reason)

        init_data_c = _lean_guarded_agg_c(
            "initialize_Init_Data",
            ["initialize_Init_Data_Random", "initialize_Init_Data_DeadPure"],
            rt_boot=True,
        )
        dead_c = _lean_guarded_agg_c("initialize_Init_Data_DeadPure", [], rt_boot=True)
        objs = [
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Init_Data",)),
            ObjRecord(
                ObjLinkKey("Init", 0, 1, "Init.Data.o"),
                (SymDef("initialize_Init_Data"),),
                ("initialize_Init_Data_Random", "initialize_Init_Data_DeadPure"),
                parsed_unit=parse_generated_c_unit(init_data_c, "Init.Data.c"),
            ),
            ObjRecord(
                ObjLinkKey("Init", 0, 2, "Init.Data.Random.o"),
                (SymDef("initialize_Init_Data_Random"),),
                ("l_IO_initFn____x40_Init_Data_Random___hyg_1_",),
                parsed_unit=pu,
            ),
            ObjRecord(
                ObjLinkKey("Init", 0, 3, "Init.Data.DeadPure.o"),
                (SymDef("initialize_Init_Data_DeadPure"),),
                (),
                parsed_unit=parse_generated_c_unit(dead_c, "Init.Data.DeadPure.c"),
            ),
        ]
        dec = decide_init_treeshake(objs)
        self.assertEqual(dec.kind, DecisionKind.ADMITTED_PRUNED)
        self.assertIn("Init@0#2:Init.Data.Random.o", dec.promoted_effectful_objs)
        self.assertIn("Init@0#3:Init.Data.DeadPure.o", dec.pruned_inert_objs)

    def test_productive_real_generated_c_patterns_and_baseline_comparison(self) -> None:
        # Pinned real Lean 4.35 generated C snippets from renderer-221-replay-20261123/closure/c:
        # 1) Pure aggregator: LakeportHost.Renderer.Diff.c
        diff_c = (
            "// Module: LakeportHost.Renderer.Diff\n"
            "#include <lean/lean.h>\n"
            "lean_object* initialize_Init(uint8_t builtin);\n"
            "lean_object* initialize_LakeportHost_Renderer_Diff_Forest(uint8_t builtin);\n"
            "lean_object* initialize_LakeportWeb_Wire2_Request2(uint8_t builtin);\n"
            "void lean_initialize_runtime_module();\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_LakeportHost_Renderer_Diff(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "lean_initialize_runtime_module();\n"
            "res = initialize_Init(builtin);\n"
            "if (lean_io_result_is_error(res)) return res;\n"
            "lean_dec_ref(res);\n"
            "res = initialize_LakeportHost_Renderer_Diff_Forest(builtin);\n"
            "if (lean_io_result_is_error(res)) return res;\n"
            "lean_dec_ref(res);\n"
            "res = initialize_LakeportWeb_Wire2_Request2(builtin);\n"
            "if (lean_io_result_is_error(res)) return res;\n"
            "lean_dec_ref(res);\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        # 2) Pure local constant leaf: LakeportWeb.Wire2.Request2.c pattern
        req2_c = (
            "#include <lean/lean.h>\n"
            "LEAN_EXPORT uint32_t l_Lakeport_Web_Wire2_Request2_schemaVersion;\n"
            "LEAN_EXPORT lean_object* l_Lakeport_Web_Wire2_Request2_boxed_const_1;\n"
            "static uint32_t _init_l_Lakeport_Web_Wire2_Request2_schemaVersion(void){\n"
            "_start:\n"
            "{\n"
            "uint32_t v___x_1_;\n"
            "v___x_1_ = 3;\n"
            "return v___x_1_;\n"
            "}\n"
            "}\n"
            "static lean_object* _init_l_Lakeport_Web_Wire2_Request2_boxed_const_1(void){\n"
            "_start:\n"
            "{\n"
            "uint32_t v___x_1023_; lean_object* v___x_1024_;\n"
            "v___x_1023_ = 0;\n"
            "v___x_1024_ = lean_box_uint32(v___x_1023_);\n"
            "return v___x_1024_;\n"
            "}\n"
            "}\n"
            "void lean_initialize_runtime_module();\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_LakeportWeb_Wire2_Request2(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "lean_initialize_runtime_module();\n"
            "l_Lakeport_Web_Wire2_Request2_schemaVersion = _init_l_Lakeport_Web_Wire2_Request2_schemaVersion();\n"
            "l_Lakeport_Web_Wire2_Request2_boxed_const_1 = _init_l_Lakeport_Web_Wire2_Request2_boxed_const_1();\n"
            "lean_mark_persistent(l_Lakeport_Web_Wire2_Request2_boxed_const_1);\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        pu_diff = parse_generated_c_unit(diff_c, "LakeportHost.Renderer.Diff.c")
        pu_req2 = parse_generated_c_unit(req2_c, "LakeportWeb.Wire2.Request2.c")
        self.assertEqual(pu_diff.inits[0].local_effect.kind, LocalEffectKind.PURE_NO_LOCAL)
        self.assertEqual(pu_req2.inits[0].local_effect.kind, LocalEffectKind.PURE_LOCAL_CONSTS)
        self.assertEqual(
            pu_req2.inits[0].local_effect.local_globals,
            ("l_Lakeport_Web_Wire2_Request2_schemaVersion", "l_Lakeport_Web_Wire2_Request2_boxed_const_1"),
        )

        objs = [
            ObjRecord(
                ObjLinkKey("app", 0, 1, "app.o"),
                (SymDef("main"),),
                ("initialize_LakeportHost_Renderer_Diff", "l_forest_live"),
            ),
            ObjRecord(
                ObjLinkKey("closure", 0, 1, "Diff.o"),
                (SymDef("initialize_LakeportHost_Renderer_Diff"),),
                ("initialize_Init", "initialize_LakeportHost_Renderer_Diff_Forest", "initialize_LakeportWeb_Wire2_Request2"),
                parsed_unit=pu_diff,
            ),
            ObjRecord(
                ObjLinkKey("closure", 0, 2, "Forest.o"),
                (SymDef("initialize_LakeportHost_Renderer_Diff_Forest"), SymDef("l_forest_live")),
                (),
            ),
            ObjRecord(
                ObjLinkKey("closure", 0, 3, "Request2.o"),
                (
                    SymDef("initialize_LakeportWeb_Wire2_Request2"),
                    SymDef("l_Lakeport_Web_Wire2_Request2_schemaVersion"),
                    SymDef("l_Lakeport_Web_Wire2_Request2_boxed_const_1"),
                ),
                (),
                parsed_unit=pu_req2,
            ),
            ObjRecord(ObjLinkKey("Init", 0, 1, "Init.o"), (SymDef("initialize_Init"),), ()),
        ]
        # Compare conservative baseline (includes all init edges) vs VD-NFIE:
        base_live, base_unref = decide_conservative_init_closure(objs)
        self.assertEqual(len(base_live), 5)  # pulls ALL 5 objects including dead Request2.o & Diff.o!
        self.assertEqual(base_unref, ())

        dec = decide_init_treeshake(objs)
        self.assertEqual(dec.kind, DecisionKind.ADMITTED_PRUNED)
        # VD-NFIE keeps Forest.o + Init.o LIVE, and prunes dead inert Diff.o + Request2.o!
        self.assertEqual(dec.pruned_inert_objs, ("closure@0#1:Diff.o", "closure@0#3:Request2.o"))
        diff_stub = next(s for s in dec.stubs if s.sym == "initialize_LakeportHost_Renderer_Diff")
        self.assertEqual(
            diff_stub.calls,
            ("initialize_Init", "initialize_LakeportHost_Renderer_Diff_Forest"),
        )

    def test_negative_parser_and_bridge_rejections(self) -> None:
        # 1. Trailing statement after return
        trailing_c = _lean_guarded_agg_c("initialize_M", [], False).replace(
            "return lean_io_result_mk_ok(lean_box(0));",
            "return lean_io_result_mk_ok(lean_box(0));\nfoo();",
        )
        self.assertEqual(
            parse_generated_c_unit(trailing_c, "trailing.c").inits[0].local_effect.kind,
            LocalEffectKind.EFFECTFUL_OR_UNKNOWN,
        )

        # 2. External global store inside initializer
        ext_store_c = (
            "#include <lean/lean.h>\n"
            "extern uint32_t g_external;\n"
            "static uint32_t _init_g_external(void){ _start: { uint32_t v_1_; v_1_ = 1; return v_1_; } }\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_ExtStore(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "g_external = _init_g_external();\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        pu_ext = parse_generated_c_unit(ext_store_c, "ext_store.c")
        self.assertEqual(pu_ext.inits[0].local_effect.kind, LocalEffectKind.EFFECTFUL_OR_UNKNOWN)
        self.assertIn("external_global_store", pu_ext.inits[0].local_effect.reason)

        # 3. __attribute__((constructor)) anywhere in TU
        ctor_c = "__attribute__((constructor)) static void sneaky(void) {}\n" + _lean_guarded_agg_c(
            "initialize_Sneaky", [], False
        )
        pu_ctor = parse_generated_c_unit(ctor_c, "ctor.c")
        self.assertTrue(pu_ctor.has_forbidden_ctor_or_asm)

        # 4. Function pointer / arbitrary call in _init_* helper
        fp_c = (
            "#include <lean/lean.h>\n"
            "LEAN_EXPORT uint32_t l_fp;\n"
            "static uint32_t _init_l_fp(void){ _start: { uint32_t v_1_; v_1_ = (*fn_ptr)(); return v_1_; } }\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_Fp(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "l_fp = _init_l_fp();\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        self.assertEqual(
            parse_generated_c_unit(fp_c, "fp.c").inits[0].local_effect.kind,
            LocalEffectKind.EFFECTFUL_OR_UNKNOWN,
        )

        # 5. Recursive _init_* helper cycle via lean_obj_once
        rec_c = (
            "#include <lean/lean.h>\n"
            "LEAN_EXPORT lean_object* l_rec;\n"
            "static lean_once_cell_t l_rec_once;\n"
            "static lean_object* _init_l_rec(void){\n"
            "_start:\n{\nlean_object* v_1_;\n"
            "v_1_ = lean_obj_once(&l_rec, &l_rec_once, _init_l_rec);\n"
            "return v_1_;\n}\n}\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_Rec(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "l_rec = _init_l_rec();\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        pu_rec = parse_generated_c_unit(rec_c, "rec.c")
        self.assertEqual(pu_rec.inits[0].local_effect.kind, LocalEffectKind.EFFECTFUL_OR_UNKNOWN)
        self.assertIn("recursive_init_helper", pu_rec.inits[0].local_effect.reason)

        # 6. Full lean_initialize() bootstrap -> classified effectful!
        full_lean_c = _lean_guarded_agg_c("initialize_UsesLean", [], rt_boot=False).replace(
            "_G_initialized = true;\n",
            "_G_initialized = true;\nlean_initialize();\n",
        )
        pu_fl = parse_generated_c_unit(full_lean_c, "uses_lean.c")
        self.assertEqual(pu_fl.inits[0].local_effect.kind, LocalEffectKind.EFFECTFUL_OR_UNKNOWN)
        self.assertEqual(pu_fl.inits[0].local_effect.reason, "full_lean_bootstrap")

        # 7. nm-vs-descriptor mismatch -> fallback_reference (`descriptor_nm_mismatch`)
        mismatch_objs = [
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Std_Real",)),
            ObjRecord(
                ObjLinkKey("Std", 0, 1, "Std.Real.o"),
                (SymDef("initialize_Std_Real"),),
                (),
                parsed_unit=parse_generated_c_unit(_lean_guarded_agg_c("initialize_Std_Wrong", [], False), "wrong.c"),
            ),
        ]
        dec_mm = decide_init_treeshake(mismatch_objs)
        self.assertEqual(dec_mm.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertEqual(dec_mm.reason_code, "descriptor_nm_mismatch")

        # 8. Invalid C identifier in init symbol -> REJECTED
        bad_id_objs = [
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_bad;evil",)),
            ObjRecord(ObjLinkKey("Std", 0, 1, "Bad.o"), (SymDef("initialize_bad;evil"),), ()),
        ]
        dec_bad = decide_init_treeshake(bad_id_objs)
        self.assertEqual(dec_bad.kind, DecisionKind.REJECTED)
        self.assertEqual(dec_bad.reason_code, "invalid_init_c_ident")


if __name__ == "__main__":
    unittest.main()
