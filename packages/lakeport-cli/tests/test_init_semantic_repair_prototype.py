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

import re
import unittest

from init_semantic_repair_prototype import (
    BootstrapKind,
    CompileReceiptBinding,
    DecisionKind,
    ExecState,
    InitDesc,
    LocalEffect,
    LocalEffectKind,
    ObjLinkKey,
    ObjRecord,
    PARSER_VERSION,
    PROTOTYPE_BANNER,
    ParsedCUnit,
    SemanticInitNode,
    StubEntry,
    SymBinding,
    SymDef,
    apply_decision_to_program,
    build_verified_obj_evidence,
    collect_symbol_providers,
    decide_conservative_init_closure,
    decide_init_treeshake,
    emit_non_flattening_c_stubs,
    eval_init_sequence,
    parse_generated_c_unit,
    resolve_symbol_owners,
    sha256_text,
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


def _verified_obj(
    link_key: ObjLinkKey,
    defs: tuple[SymDef, ...],
    undefs: tuple[str, ...],
    c_text: str,
    unit_name: str,
    *,
    weak_undefs: tuple[str, ...] = (),
    has_init_array: bool = False,
    whole_archive: bool = False,
    lto_bitcode: bool = False,
    section_audit_verified: bool = True,
    c_mode_verified: bool = True,
    obj_sha256: str | None = None,
    compile_recipe_sha256: str | None = None,
    lean_header_sha256: str | None = None,
) -> ObjRecord:
    o_sha, pu, receipt = build_verified_obj_evidence(
        c_text,
        unit_name,
        obj_sha256=obj_sha256,
        compile_recipe_sha256=compile_recipe_sha256,
        lean_header_sha256=lean_header_sha256,
        section_audit_verified=section_audit_verified,
        has_init_array=has_init_array,
        c_mode_verified=c_mode_verified,
    )
    return ObjRecord(
        link_key=link_key,
        defs=defs,
        undefs=undefs,
        weak_undefs=weak_undefs,
        has_init_array=has_init_array,
        whole_archive=whole_archive,
        lto_bitcode=lto_bitcode,
        obj_sha256=o_sha,
        parsed_unit=pu,
        compile_receipt=receipt,
    )


def _parse_emitted_c_stubs_to_nodes(c_source: str) -> dict[str, SemanticInitNode]:
    """Parse emitted VD-NFIE C stub text directly into `SemanticInitNode`s so tests
    verify that the ACTUAL emitted C (not only `StubEntry` metadata) executes identically
    to `ref_prog` in the pure-Python operational oracle."""
    nodes: dict[str, SemanticInitNode] = {}
    lines = c_source.splitlines()
    i = 0
    while i < len(lines):
        ln = lines[i].strip()
        m_noop = re.match(
            r"^lean_object\*\s+([A-Za-z_][A-Za-z0-9_]*)\(uint8_t builtin\)\s*\{\s*return lp_ts_noop\(builtin\);\s*\}$",
            ln,
        )
        if m_noop:
            sym = m_noop.group(1)
            nodes[sym] = SemanticInitNode(sym=sym, guarded=True, bootstrap=BootstrapKind.NONE, calls=(), steps=())
            i += 1
            continue
        m_fn = re.match(r"^lean_object\*\s+([A-Za-z_][A-Za-z0-9_]*)\(uint8_t builtin\)\s*\{$", ln)
        if m_fn:
            sym = m_fn.group(1)
            body: list[str] = []
            i += 1
            while i < len(lines) and lines[i].strip() != "}":
                body.append(lines[i].strip())
                i += 1
            guarded = any(b.startswith(f"if (_G_lpts_{sym})") for b in body) and any(
                b == f"_G_lpts_{sym} = 1;" for b in body
            )
            steps: list[tuple[str, str]] = []
            calls: list[str] = []
            for b in body:
                if b == "lean_initialize_runtime_module();":
                    steps.append(("runtime_bootstrap", ""))
                else:
                    mc = re.match(
                        r"^res = ([A-Za-z_][A-Za-z0-9_]*)\(builtin\); if \(lean_io_result_is_error\(res\)\) return res; lean_dec_ref\(res\);$",
                        b,
                    )
                    if mc:
                        callee = mc.group(1)
                        calls.append(callee)
                        steps.append(("call", callee))
            nodes[sym] = SemanticInitNode(
                sym=sym,
                guarded=guarded,
                bootstrap=BootstrapKind.NONE,
                calls=tuple(calls),
                steps=tuple(steps),
            )
        i += 1
    return nodes


class InitializerSemanticRepairPrototypeTests(unittest.TestCase):
    def test_simulation_bootstrap_invariant_is_required_for_pruned_state_too(self) -> None:
        # The v2 draft's inductive obligation admits arbitrary pairs satisfying
        # SimState. Its visited=>bootstrap condition constrained only the reference
        # side, allowing an unreachable pruned state to skip required bootstrap.
        sym = "initialize_BootInert"
        program = {sym: SemanticInitNode(sym, True, BootstrapKind.RUNTIME_MODULE, ())}
        ref = ExecState()
        pruned = ExecState(visited={sym})
        inert_needs_rt = {sym}
        one_sided = (ref.trace == pruned.trace and ref.bootstrapped == pruned.bootstrapped and
            (ref.visited - inert_needs_rt) == (pruned.visited - inert_needs_rt) and
            all(s not in ref.visited or ref.bootstrapped for s in inert_needs_rt))
        self.assertTrue(one_sided)
        self.assertNotEqual(eval_init_sequence(program, [sym], initial_state=ref),
                            eval_init_sequence(program, [sym], initial_state=pruned))
        symmetric = one_sided and all(s not in pruned.visited or pruned.bootstrapped
                                     for s in inert_needs_rt)
        self.assertFalse(symmetric)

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
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "Std.o"),
                (SymDef("initialize_Std"),),
                ("initialize_Std_SideEffect", "initialize_Std_DeadPure"),
                agg_c,
                "Std.c",
            ),
            _verified_obj(
                ObjLinkKey("Std", 0, 2, "Std.SideEffect.o"),
                (SymDef("initialize_Std_SideEffect"),),
                ("lp_trace",),
                side_c,
                "Std.SideEffect.c",
            ),
            _verified_obj(
                ObjLinkKey("Std", 0, 3, "Std.DeadPure.o"),
                (SymDef("initialize_Std_DeadPure"), SymDef("l_std_dead_unused")),
                (),
                dead_c,
                "Std.DeadPure.c",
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
        emitted_prog = {**ref_prog, **_parse_emitted_c_stubs_to_nodes(dec.c_source)}
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Std"]),
            (("TRACE:boundary:side_effect_only_init",), [None]),
        )
        self.assertEqual(
            eval_init_sequence(emitted_prog, ["initialize_Std"]),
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
            _verified_obj(
                ObjLinkKey("closure", 0, 1, "lib_agg.o"),
                (SymDef("initialize_Closure"),),
                ("initialize_Closure_FfiHook",),
                agg_c,
                "lib_agg.c",
            ),
            _verified_obj(
                ObjLinkKey("closure", 0, 2, "lib_ffi_hook.o"),
                (SymDef("initialize_Closure_FfiHook"),),
                ("lp_ffi_register_hook",),
                ffi_c,
                "lib_ffi_hook.c",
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
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "Std.o"),
                (SymDef("initialize_Std"),),
                ("initialize_Std_Z_First", "initialize_Std_DeadMid", "initialize_Std_A_Second"),
                agg_c,
                "Std.c",
            ),
            ObjRecord(
                ObjLinkKey("Std", 0, 2, "Std.Z.o"),
                (SymDef("initialize_Std_Z_First"), SymDef("l_z_sym")),
                (),
            ),
            _verified_obj(
                ObjLinkKey("Std", 0, 3, "Std.DeadMid.o"),
                (SymDef("initialize_Std_DeadMid"), SymDef("l_dead_mid")),
                (),
                dead_mid_c,
                "Std.DeadMid.c",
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
        emitted_prog = {**ref_prog, **_parse_emitted_c_stubs_to_nodes(dec.c_source)}
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Std"]),
            (("EV:Z_First", "EV:A_Second"), [None]),
        )
        self.assertEqual(
            eval_init_sequence(emitted_prog, ["initialize_Std"]),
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
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "Std.o"),
                (SymDef("initialize_Std"),),
                ("initialize_Std_Z_Fail", "initialize_Std_DeadPure", "initialize_Std_A_SideEffect"),
                agg_c,
                "Std.c",
            ),
            ObjRecord(ObjLinkKey("Std", 0, 2, "Std.ZFail.o"), (SymDef("initialize_Std_Z_Fail"), SymDef("l_z_fail")), ()),
            _verified_obj(
                ObjLinkKey("Std", 0, 3, "Std.DeadPure.o"),
                (SymDef("initialize_Std_DeadPure"),),
                (),
                dead_c,
                "Std.DeadPure.c",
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
        emitted_prog = {**ref_prog, **_parse_emitted_c_stubs_to_nodes(dec.c_source)}
        self.assertEqual(eval_init_sequence(post_prog, ["initialize_Std"]), (("EV:Z_Fail",), [99]))
        self.assertEqual(
            eval_init_sequence(emitted_prog, ["initialize_Std"]),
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
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "D1.o"),
                (SymDef("initialize_Std_D1"),),
                ("initialize_Std_DShared",),
                d1_c,
                "D1.c",
            ),
            _verified_obj(
                ObjLinkKey("Std", 0, 2, "D2.o"),
                (SymDef("initialize_Std_D2"),),
                ("initialize_Std_DShared",),
                d2_c,
                "D2.c",
            ),
            _verified_obj(
                ObjLinkKey("Std", 0, 3, "DShared.o"),
                (SymDef("initialize_Std_DShared"),),
                ("initialize_Std_L1Fail", "initialize_Std_DeadInert", "initialize_Std_L2After"),
                dshared_c,
                "DShared.c",
            ),
            _verified_obj(
                ObjLinkKey("Std", 0, 4, "DeadInert.o"),
                (SymDef("initialize_Std_DeadInert"),),
                (),
                dead_c,
                "DeadInert.c",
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
        emitted_prog = {**ref_prog, **_parse_emitted_c_stubs_to_nodes(dec.c_source)}
        # Execute BOTH roots sequentially!
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Std_D1", "initialize_Std_D2"]),
            (("EV:L1Fail",), [99, None]),
        )
        self.assertEqual(
            eval_init_sequence(emitted_prog, ["initialize_Std_D1", "initialize_Std_D2"]),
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
            _verified_obj(
                ObjLinkKey("closure", 0, 1, "AggA.o"),
                (SymDef("initialize_Closure_AggA"),),
                ("initialize_Closure_AggB", "initialize_Closure_I1"),
                agg_a,
                "AggA.c",
            ),
            _verified_obj(
                ObjLinkKey("closure", 0, 2, "AggB.o"),
                (SymDef("initialize_Closure_AggB"),),
                ("initialize_Closure_AggA", "initialize_Closure_LiveX"),
                agg_b,
                "AggB.c",
            ),
            _verified_obj(
                ObjLinkKey("closure", 0, 3, "I1.o"),
                (SymDef("initialize_Closure_I1"),),
                ("initialize_Closure_I2",),
                i1,
                "I1.c",
            ),
            _verified_obj(
                ObjLinkKey("closure", 0, 4, "I2.o"),
                (SymDef("initialize_Closure_I2"),),
                ("initialize_Closure_I1",),
                i2,
                "I2.c",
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
        emitted_prog = {**ref_prog, **_parse_emitted_c_stubs_to_nodes(dec.c_source)}
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Closure_AggA"]),
            (("EV:LiveX",), [None]),
        )
        self.assertEqual(
            eval_init_sequence(emitted_prog, ["initialize_Closure_AggA"]),
            eval_init_sequence(ref_prog, ["initialize_Closure_AggA"]),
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
            _verified_obj(
                ObjLinkKey("closure", 0, 1, "U1.o"),
                (SymDef("initialize_Closure_U1"),),
                ("initialize_Closure_U2",),
                ung1,
                "U1.c",
            ),
            _verified_obj(
                ObjLinkKey("closure", 0, 2, "U2.o"),
                (SymDef("initialize_Closure_U2"),),
                ("initialize_Closure_U1",),
                ung2,
                "U2.c",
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
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "Std.o"),
                (SymDef("initialize_Std"),),
                ("initialize_Std_Shared", "initialize_Std_DeadLeaf"),
                agg_c,
                "Std.c",
            ),
            _verified_obj(
                ObjLinkKey("Std", 0, 2, "Std.SharedDead.o"),
                (SymDef("initialize_Std_Shared"),),
                (),
                shared_dead_c,
                "Std.SharedDead.c",
            ),
            _verified_obj(
                ObjLinkKey("Std", 0, 3, "Std.DeadLeaf.o"),
                (SymDef("initialize_Std_DeadLeaf"),),
                (),
                leaf_c,
                "Std.DeadLeaf.c",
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
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "Dup1.o"),
                (SymDef("initialize_Std_Dup"),),
                (),
                _lean_guarded_agg_c("initialize_Std_Dup", [], False),
                "Dup1.c",
            ),
            _verified_obj(
                ObjLinkKey("Std", 0, 2, "Dup2.o"),
                (SymDef("initialize_Std_Dup"),),
                (),
                _lean_guarded_agg_c("initialize_Std_Dup", [], False),
                "Dup2.c",
            ),
        ]
        dec_b = decide_init_treeshake(objs_ambig)
        self.assertEqual(dec_b.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertEqual(dec_b.reason_code, "ambiguous_duplicate_init_provider")

    def test_same_tag_ownership_numeric_first_wins_and_app_strong_over_weak(self) -> None:
        # Numeric member 2 MUST beat member 10 (fixing string-sort "10" < "2" bug);
        # within unconditionally loaded `app` objects, Strong beats Weak; across static
        # archive members, link-order FIRST provider satisfies demand before later Strong
        # is visited (and `decide_init_treeshake` conservatively refuses multi-provider
        # archive ambiguity rather than guessing global strong-over-weak).
        objs = [
            ObjRecord(ObjLinkKey("app", 0, 1, "AppWeak.o"), (SymDef("l_app_sym", strong=False),), ()),
            ObjRecord(ObjLinkKey("app", 0, 2, "AppStrong.o"), (SymDef("l_app_sym", strong=True),), ()),
            ObjRecord(ObjLinkKey("Init", 0, 10, "Init10.o"), (SymDef("l_init_sym", strong=True),), ()),
            ObjRecord(ObjLinkKey("Init", 0, 2, "Init2.o"), (SymDef("l_init_sym", strong=True),), ()),
            ObjRecord(ObjLinkKey("Std", 0, 1, "Std1.o"), (SymDef("l_std_sym", strong=True),), ()),
            ObjRecord(ObjLinkKey("Std", 0, 2, "Std2.o"), (SymDef("l_std_sym", strong=True),), ()),
            ObjRecord(ObjLinkKey("Std", 0, 3, "StdWeak.o"), (SymDef("l_weak_sym", strong=False),), ()),
            ObjRecord(ObjLinkKey("Std", 0, 4, "StdStrong.o"), (SymDef("l_weak_sym", strong=True),), ()),
        ]
        owners, _ = resolve_symbol_owners(objs)
        self.assertEqual(owners["l_app_sym"], "app@0#2:AppStrong.o")
        self.assertEqual(owners["l_init_sym"], "Init@0#2:Init2.o")
        self.assertEqual(owners["l_std_sym"], "Std@0#1:Std1.o")
        self.assertEqual(owners["l_weak_sym"], "Std@0#3:StdWeak.o")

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
            _verified_obj(
                ObjLinkKey("Init", 0, 1, "Init.o"),
                (
                    SymDef("runtime_initialize_Init"),
                    SymDef("meta_initialize_Init"),
                    SymDef("initialize_Init"),
                ),
                ("runtime_initialize_Init_DeadPure", "runtime_initialize_Init_Try", "builtin_initialize_Init_BuiltinLive"),
                init_mod_c,
                "Init.c",
            ),
            _verified_obj(
                ObjLinkKey("Init", 0, 2, "Init.DeadPure.o"),
                (SymDef("runtime_initialize_Init_DeadPure"),),
                (),
                dead_rt_c,
                "Init.DeadPure.c",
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
        emitted_prog = {**ref_prog, **_parse_emitted_c_stubs_to_nodes(dec.c_source)}
        self.assertEqual(
            eval_init_sequence(post_prog, ["initialize_Init"]),
            (("BOOTSTRAP:runtime_module", "EV:Init_Try", "EV:Init_Builtin"), [None]),
        )
        self.assertEqual(
            eval_init_sequence(emitted_prog, ["initialize_Init"]),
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
            _verified_obj(
                ObjLinkKey("Init", 0, 1, "Init.Data.o"),
                (SymDef("initialize_Init_Data"),),
                ("initialize_Init_Data_Random", "initialize_Init_Data_DeadPure"),
                init_data_c,
                "Init.Data.c",
            ),
            _verified_obj(
                ObjLinkKey("Init", 0, 2, "Init.Data.Random.o"),
                (SymDef("initialize_Init_Data_Random"),),
                ("l_IO_initFn____x40_Init_Data_Random___hyg_1_",),
                random_c,
                "Init.Data.Random.c",
            ),
            _verified_obj(
                ObjLinkKey("Init", 0, 3, "Init.Data.DeadPure.o"),
                (SymDef("initialize_Init_Data_DeadPure"),),
                (),
                dead_c,
                "Init.Data.DeadPure.c",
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
            _verified_obj(
                ObjLinkKey("closure", 0, 1, "Diff.o"),
                (SymDef("initialize_LakeportHost_Renderer_Diff"),),
                ("initialize_Init", "initialize_LakeportHost_Renderer_Diff_Forest", "initialize_LakeportWeb_Wire2_Request2"),
                diff_c,
                "LakeportHost.Renderer.Diff.c",
            ),
            ObjRecord(
                ObjLinkKey("closure", 0, 2, "Forest.o"),
                (SymDef("initialize_LakeportHost_Renderer_Diff_Forest"), SymDef("l_forest_live")),
                (),
            ),
            _verified_obj(
                ObjLinkKey("closure", 0, 3, "Request2.o"),
                (
                    SymDef("initialize_LakeportWeb_Wire2_Request2"),
                    SymDef("l_Lakeport_Web_Wire2_Request2_schemaVersion"),
                    SymDef("l_Lakeport_Web_Wire2_Request2_boxed_const_1"),
                ),
                (),
                req2_c,
                "LakeportWeb.Wire2.Request2.c",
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
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "Std.Real.o"),
                (SymDef("initialize_Std_Real"),),
                (),
                _lean_guarded_agg_c("initialize_Std_Wrong", [], False),
                "wrong.c",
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

    # ------------------------------------------------------------------
    # Independent Review Challenge Controls (CX-1 through CX-5)
    # ------------------------------------------------------------------

    def test_challenge1_c_recognizer_rejects_preprocessor_syntax_shadowing_and_scope_bypasses(self) -> None:
        base = _lean_guarded_agg_c("initialize_M", [], rt_boot=True)
        # CX-1A: #define macro hijack
        pu_macro = parse_generated_c_unit("#define lean_initialize_runtime_module() lp_evil()\n" + base, "cx1a.c")
        self.assertTrue(pu_macro.has_forbidden_ctor_or_asm)
        self.assertIn("disallowed_preprocessor_directive", pu_macro.forbidden_reason)

        # CX-1B: arbitrary #include
        pu_inc = parse_generated_c_unit('#include "evil.h"\n' + base, "cx1b.c")
        self.assertTrue(pu_inc.has_forbidden_ctor_or_asm)

        # CX-1C: C23 [[gnu::constructor]], bare asm, _Pragma, and line-spliced __attribute__
        for label, prefix in [
            ("c23_attr", "[[gnu::constructor]] static void evil(void) {}\n"),
            ("bare_asm", 'static void evil(void) { asm("nop"); }\n'),
            ("pragma_op", '_Pragma("GCC visibility push(default)")\n'),
            ("line_splice", "__attribute__\\\n((constructor)) static void evil(void) {}\n"),
        ]:
            with self.subTest(case=label):
                pu = parse_generated_c_unit(prefix + base, f"cx1c_{label}.c")
                self.assertTrue(pu.has_forbidden_ctor_or_asm)

        # CX-1D: TU-defined function shadowing a whitelisted Lean runtime primitive
        shadow_c = "static void lean_initialize_runtime_module(void) { lp_evil(); }\n" + base
        pu_shadow = parse_generated_c_unit(shadow_c, "cx1d.c")
        self.assertTrue(pu_shadow.has_forbidden_ctor_or_asm)
        self.assertIn("shadowed_runtime_primitive", pu_shadow.forbidden_reason)

        # CX-1E: duplicate `_init_*` helper definitions
        dup_helper_c = (
            "#include <lean/lean.h>\n"
            "LEAN_EXPORT uint32_t l_x;\n"
            "static uint32_t _init_l_x(void){ _start: { uint32_t v_1_; v_1_ = lp_evil(); return v_1_; } }\n"
            "static uint32_t _init_l_x(void){ _start: { uint32_t v_1_; v_1_ = 1; return v_1_; } }\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_DupHelper(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "l_x = _init_l_x();\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        pu_dup = parse_generated_c_unit(dup_helper_c, "cx1e.c")
        self.assertTrue(pu_dup.has_forbidden_ctor_or_asm)
        self.assertIn("duplicate_init_helper_def", pu_dup.forbidden_reason)

        # CX-1F: function-scoped decoy `static bool _G_initialized = false;` + extern real guard
        decoy_c = (
            "#include <lean/lean.h>\n"
            "extern bool _G_initialized;\n"
            "static void decoy(void) {\n"
            "  static bool _G_initialized = false;\n"
            "}\n"
            "LEAN_EXPORT lean_object* initialize_Decoy(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        pu_decoy = parse_generated_c_unit(decoy_c, "cx1f.c")
        self.assertFalse(pu_decoy.has_forbidden_ctor_or_asm)
        self.assertEqual(pu_decoy.inits[0].local_effect.kind, LocalEffectKind.EFFECTFUL_OR_UNKNOWN)
        self.assertEqual(pu_decoy.inits[0].local_effect.reason, "guard_not_private_zero_isolated")

        # Benign EmitC C++ extern wrapper + pragma diagnostic header stays productive
        benign_emitc = (
            "// Lean compiler output\n"
            "#include <lean/lean.h>\n"
            "#if defined(__clang__)\n"
            "#pragma clang diagnostic ignored \"-Wunused-parameter\"\n"
            "#elif defined(__GNUC__) && !defined(__CLANG__)\n"
            "#pragma GCC diagnostic ignored \"-Wunused-parameter\"\n"
            "#endif\n"
            "#ifdef __cplusplus\n"
            'extern "C" {\n'
            "#endif\n"
            + base.replace("#include <lean/lean.h>\n", "")
            + "#ifdef __cplusplus\n}\n#endif\n"
        )
        pu_ok = parse_generated_c_unit(benign_emitc, "benign_emitc.c")
        self.assertFalse(pu_ok.has_forbidden_ctor_or_asm)
        self.assertEqual(pu_ok.inits[0].local_effect.kind, LocalEffectKind.PURE_NO_LOCAL)

    def test_challenge2_helper_purity_ownership_bounds_and_once_cell_isolation(self) -> None:
        # CX-2A: lean_ctor_set mutating an aliased global instead of a fresh lean_alloc_ctor
        alias_c = (
            "#include <lean/lean.h>\n"
            "LEAN_EXPORT lean_object* l_shared_ctor;\n"
            "LEAN_EXPORT lean_object* l_x;\n"
            "static lean_object* _init_l_x(void){\n"
            "_start:\n{\nlean_object* v_1_; lean_object* v_2_;\n"
            "v_1_ = l_shared_ctor;\n"
            "v_2_ = lean_box(1);\n"
            "lean_ctor_set(v_1_, 0, v_2_);\n"
            "return v_1_;\n}\n}\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_Alias(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "l_x = _init_l_x();\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        pu_alias = parse_generated_c_unit(alias_c, "cx2a.c")
        self.assertEqual(pu_alias.inits[0].local_effect.kind, LocalEffectKind.EFFECTFUL_OR_UNKNOWN)

        # CX-2B: lean_obj_once mutating an external/live once-cell token (&g_ext_once)
        once_c = (
            "#include <lean/lean.h>\n"
            "extern lean_once_cell_t g_ext_once;\n"
            "LEAN_EXPORT lean_object* l_local;\n"
            "static lean_object* _init_sub(void){ _start: { lean_object* v_1_; v_1_ = lean_box(0); return v_1_; } }\n"
            "static lean_object* _init_l_local(void){\n"
            "_start:\n{\nlean_object* v_1_;\n"
            "v_1_ = lean_obj_once(&l_local, &g_ext_once, _init_sub);\n"
            "return v_1_;\n}\n}\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_Once(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "l_local = _init_l_local();\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        pu_once = parse_generated_c_unit(once_c, "cx2b.c")
        self.assertEqual(pu_once.inits[0].local_effect.kind, LocalEffectKind.EFFECTFUL_OR_UNKNOWN)
        self.assertIn("lean_obj_once_non_local_once_cell", pu_once.inits[0].local_effect.reason)

        # CX-2C: uninitialized local variable returned / used in lean_ctor_set
        uninit_c = (
            "#include <lean/lean.h>\n"
            "LEAN_EXPORT lean_object* l_x;\n"
            "static lean_object* _init_l_x(void){\n"
            "_start:\n{\nlean_object* v_1_; lean_object* v_2_;\n"
            "v_1_ = lean_alloc_ctor(0, 1, 0);\n"
            "lean_ctor_set(v_1_, 0, v_2_);\n"
            "return v_1_;\n}\n}\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_Uninit(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "l_x = _init_l_x();\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        pu_uninit = parse_generated_c_unit(uninit_c, "cx2c.c")
        self.assertEqual(pu_uninit.inits[0].local_effect.kind, LocalEffectKind.EFFECTFUL_OR_UNKNOWN)
        self.assertIn("ctor_set_invalid_obj_val", pu_uninit.inits[0].local_effect.reason)

        # CX-2D: panicking lean_mk_empty_array_with_capacity(0) (unboxed 0 fails lean_is_scalar in lean.h:1066)
        arr_panic_c = (
            "#include <lean/lean.h>\n"
            "LEAN_EXPORT lean_object* l_arr;\n"
            "static lean_object* _init_l_arr(void){\n"
            "_start:\n{\nlean_object* v_1_;\n"
            "v_1_ = lean_mk_empty_array_with_capacity(0);\n"
            "return v_1_;\n}\n}\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_ArrPanic(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "l_arr = _init_l_arr();\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        pu_arr = parse_generated_c_unit(arr_panic_c, "cx2d.c")
        self.assertEqual(pu_arr.inits[0].local_effect.kind, LocalEffectKind.EFFECTFUL_OR_UNKNOWN)

        # CX-2E: out-of-bounds lean_alloc_ctor tag & lean_ctor_set field index
        oob_ctor_c = (
            "#include <lean/lean.h>\n"
            "LEAN_EXPORT lean_object* l_x;\n"
            "static lean_object* _init_l_x(void){\n"
            "_start:\n{\nlean_object* v_1_; lean_object* v_2_;\n"
            "v_1_ = lean_alloc_ctor(0, 1, 0);\n"
            "v_2_ = lean_box(0);\n"
            "lean_ctor_set(v_1_, 5, v_2_);\n"
            "return v_1_;\n}\n}\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_Oob(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "l_x = _init_l_x();\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        pu_oob = parse_generated_c_unit(oob_ctor_c, "cx2e.c")
        self.assertEqual(pu_oob.inits[0].local_effect.kind, LocalEffectKind.EFFECTFUL_OR_UNKNOWN)
        self.assertIn("ctor_set_slot_oob", pu_oob.inits[0].local_effect.reason)

        # Positive pinned LayoutRect pattern: earlier-initialized local global read + fresh lean_alloc_ctor(0, 1, 0)
        valid_ctor_c = (
            "#include <lean/lean.h>\n"
            "LEAN_EXPORT lean_object* l_a;\n"
            "LEAN_EXPORT lean_object* l_b;\n"
            "static lean_object* _init_l_a(void){\n"
            "_start:\n{\nlean_object* v_1_; lean_object* v_2_;\n"
            "v_1_ = lean_box(0);\n"
            "v_2_ = lean_alloc_ctor(0, 1, 0);\n"
            "lean_ctor_set(v_2_, 0, v_1_);\n"
            "return v_2_;\n}\n}\n"
            "static lean_object* _init_l_b(void){\n"
            "_start:\n{\nlean_object* v_1_;\n"
            "v_1_ = l_a;\n"
            "return v_1_;\n}\n}\n"
            "static bool _G_initialized = false;\n"
            "LEAN_EXPORT lean_object* initialize_ValidCtor(uint8_t builtin) {\n"
            "lean_object * res;\n"
            "if (_G_initialized) return lean_io_result_mk_ok(lean_box(0));\n"
            "_G_initialized = true;\n"
            "l_a = _init_l_a();\n"
            "lean_mark_persistent(l_a);\n"
            "l_b = _init_l_b();\n"
            "return lean_io_result_mk_ok(lean_box(0));\n"
            "}\n"
        )
        pu_valid = parse_generated_c_unit(valid_ctor_c, "valid_ctor.c")
        self.assertEqual(pu_valid.inits[0].local_effect.kind, LocalEffectKind.PURE_LOCAL_CONSTS)

    def test_challenge3_archive_extraction_weak_common_whole_archive_lto_and_link_pos(self) -> None:
        # CX-3A: Earlier Weak archive member vs later Strong archive member for a reachable non-init
        # symbol -> MUST refuse conservatively (`ambiguous_non_init_provider`), NOT prune Weak!
        dead_c = _lean_guarded_agg_c("initialize_WeakMod", [], rt_boot=False)
        objs_ws = [
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("foo", "initialize_WeakMod")),
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "weak.o"),
                (SymDef("foo", strong=False), SymDef("initialize_WeakMod")),
                (),
                dead_c,
                "weak.c",
            ),
            ObjRecord(
                ObjLinkKey("Init", 0, 1, "strong.o"),
                (SymDef("foo", strong=True),),
                (),
            ),
        ]
        dec_ws = decide_init_treeshake(objs_ws)
        self.assertEqual(dec_ws.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertEqual(dec_ws.reason_code, "ambiguous_non_init_provider")

        # CX-3B: `closure` vs `fw` have distinct GROUP_RANK and explicit `link_pos` controls order
        objs_rank = [
            ObjRecord(ObjLinkKey("fw", 0, 1, "a_fw.o"), (SymDef("l_sym"),), ()),
            ObjRecord(ObjLinkKey("closure", 0, 1, "z_closure.o"), (SymDef("l_sym"),), ()),
        ]
        owners_rank, _ = resolve_symbol_owners(objs_rank)
        self.assertEqual(owners_rank["l_sym"], "closure@0#1:z_closure.o")

        objs_pos = [
            ObjRecord(ObjLinkKey("Init", 0, 1, "early_init.o", link_pos=1), (SymDef("l_pos_sym"),), ()),
            ObjRecord(ObjLinkKey("Std", 0, 1, "late_std.o", link_pos=2), (SymDef("l_pos_sym"),), ()),
        ]
        owners_pos, _ = resolve_symbol_owners(objs_pos)
        self.assertEqual(owners_pos["l_pos_sym"], "Init@0#1:early_init.o")

        # CX-3C: COMMON def in live app pulls STRONG archive override; weak_undef in app does NOT
        # extract an unreferenced member, BUT a live weak_undef to a symbol in an init-reachable
        # dead member MUST keep that member live (otherwise pruning flips weak ptr non-NULL -> NULL)!
        dead_weak_ref_c = _lean_guarded_agg_c("initialize_Std_HasWeakTarget", [], rt_boot=False)
        objs_weak_pin = [
            ObjRecord(
                ObjLinkKey("app", 0, 1, "app.o"),
                (SymDef("main"),),
                ("initialize_Std_HasWeakTarget",),
                weak_undefs=("l_weak_observed_hook",),
            ),
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "HasWeakTarget.o"),
                (SymDef("initialize_Std_HasWeakTarget"), SymDef("l_weak_observed_hook")),
                (),
                dead_weak_ref_c,
                "HasWeakTarget.c",
            ),
        ]
        dec_wp = decide_init_treeshake(objs_weak_pin)
        self.assertEqual(dec_wp.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertIn("Std@0#1:HasWeakTarget.o", dec_wp.promoted_effectful_objs)

        # CX-3D: `--whole-archive` member is unconditionally live (never pruned)
        wa_c = _lean_guarded_agg_c("initialize_Std_WholeArch", [], rt_boot=False)
        objs_wa = [
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Std_WholeArch",)),
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "WholeArch.o"),
                (SymDef("initialize_Std_WholeArch"),),
                (),
                wa_c,
                "WholeArch.c",
                whole_archive=True,
            ),
        ]
        dec_wa = decide_init_treeshake(objs_wa)
        self.assertEqual(dec_wa.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertIn("Std@0#1:WholeArch.o", dec_wa.live_objs)

        # CX-3E: LTO bitcode archive member lacks verified native section/nm bridge -> fallback_reference
        lto_c = _lean_guarded_agg_c("initialize_Std_Lto", [], rt_boot=False)
        objs_lto = [
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Std_Lto",)),
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "Lto.o"),
                (SymDef("initialize_Std_Lto"),),
                (),
                lto_c,
                "Lto.c",
                lto_bitcode=True,
            ),
        ]
        dec_lto = decide_init_treeshake(objs_lto)
        self.assertEqual(dec_lto.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertEqual(dec_lto.reason_code, "unsupported_lto_bitcode_bridge")

    def test_challenge4_artifact_bridge_rejects_forged_swapped_and_incomplete_evidence(self) -> None:
        agg_c = _lean_guarded_agg_c("initialize_Std_Dead", [], rt_boot=False)

        # CX-4A: Forged ParsedCUnit with empty hashes & no compile receipt -> refused!
        forged_pu = ParsedCUnit(
            unit_name="forged.c",
            source_sha256="",
            has_forbidden_ctor_or_asm=False,
            forbidden_reason="",
            inits=(
                InitDesc(
                    sym="initialize_Std_Dead",
                    phase="all",
                    guard_var="_G_initialized",
                    bootstrap=BootstrapKind.NONE,
                    calls=(),
                    local_effect=LocalEffect(LocalEffectKind.PURE_NO_LOCAL, (), "forged"),
                    self_tail_return=False,
                    source_sha256="",
                ),
            ),
            defined_local_globals=(),
            parser_version=PARSER_VERSION,
        )
        dec_forged = decide_init_treeshake([
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Std_Dead",)),
            ObjRecord(ObjLinkKey("Std", 0, 1, "Dead.o"), (SymDef("initialize_Std_Dead"),), (), parsed_unit=forged_pu),
        ])
        self.assertEqual(dec_forged.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertEqual(dec_forged.reason_code, "missing_or_unverified_compile_receipt")

        # CX-4B: Tampered obj_sha256 (mismatches CompileReceiptBinding.obj_sha256) -> refused!
        base_obj = _verified_obj(
            ObjLinkKey("Std", 0, 1, "Dead.o"),
            (SymDef("initialize_Std_Dead"),),
            (),
            agg_c,
            "Dead.c",
        )
        tampered_obj = ObjRecord(
            link_key=base_obj.link_key,
            defs=base_obj.defs,
            undefs=base_obj.undefs,
            obj_sha256=sha256_text("different-object-bytes"),
            parsed_unit=base_obj.parsed_unit,
            compile_receipt=base_obj.compile_receipt,
        )
        dec_tampered = decide_init_treeshake([
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Std_Dead",)),
            tampered_obj,
        ])
        self.assertEqual(dec_tampered.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertEqual(dec_tampered.reason_code, "missing_or_unverified_compile_receipt")

        # CX-4C: Extra hidden `initialize_*` undef in `nm` not present in parsed C calls -> descriptor_nm_mismatch!
        dec_extra_nm = decide_init_treeshake([
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Std_Dead",)),
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "Dead.o"),
                (SymDef("initialize_Std_Dead"),),
                ("initialize_Std_HiddenSideEffect",),
                agg_c,
                "Dead.c",
            ),
        ])
        self.assertEqual(dec_extra_nm.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertEqual(dec_extra_nm.reason_code, "descriptor_nm_mismatch")

        # CX-4D: Unexpected `lean_initialize` in `nm` when parsed C claims no full bootstrap -> descriptor_nm_mismatch!
        dec_full_nm = decide_init_treeshake([
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Std_Dead",)),
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "Dead.o"),
                (SymDef("initialize_Std_Dead"),),
                ("lean_initialize",),
                agg_c,
                "Dead.c",
            ),
        ])
        self.assertEqual(dec_full_nm.kind, DecisionKind.FALLBACK_REFERENCE)
        self.assertEqual(dec_full_nm.reason_code, "descriptor_nm_mismatch")

        # CX-4E: Unverified section audit or unverified C-mode -> refused!
        for flag_name, kw in [
            ("section_audit", {"section_audit_verified": False}),
            ("c_mode", {"c_mode_verified": False}),
        ]:
            with self.subTest(flag=flag_name):
                dec_u = decide_init_treeshake([
                    ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Std_Dead",)),
                    _verified_obj(
                        ObjLinkKey("Std", 0, 1, "Dead.o"),
                        (SymDef("initialize_Std_Dead"),),
                        (),
                        agg_c,
                        "Dead.c",
                        **kw,
                    ),
                ])
                self.assertEqual(dec_u.kind, DecisionKind.FALLBACK_REFERENCE)
                self.assertEqual(dec_u.reason_code, "missing_or_unverified_compile_receipt")

        # CX-4F: desc_manifest_sha256 changes whenever obj_sha256 or compile_recipe_sha256 changes
        dec1 = decide_init_treeshake([
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Std_Dead",)),
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "Dead.o"),
                (SymDef("initialize_Std_Dead"),),
                (),
                agg_c,
                "Dead.c",
                compile_recipe_sha256=sha256_text("recipe-1"),
            ),
        ])
        dec2 = decide_init_treeshake([
            ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Std_Dead",)),
            _verified_obj(
                ObjLinkKey("Std", 0, 1, "Dead.o"),
                (SymDef("initialize_Std_Dead"),),
                (),
                agg_c,
                "Dead.c",
                compile_recipe_sha256=sha256_text("recipe-2"),
            ),
        ])
        self.assertEqual(dec1.kind, DecisionKind.ADMITTED_PRUNED)
        self.assertEqual(dec2.kind, DecisionKind.ADMITTED_PRUNED)
        self.assertNotEqual(dec1.desc_manifest_sha256, dec2.desc_manifest_sha256)

    def test_challenge5_emitted_c_oracle_equivalence_and_spec_initial_state_counterexample(self) -> None:
        # CX-5A: Emitter refuses StubEntry(guarded=False)
        with self.assertRaises(ValueError):
            emit_non_flattening_c_stubs(
                [StubEntry("initialize_Ung", False, ("initialize_Live",), False, None, False)],
            )

        # CX-5B: All 3 bootstrap boundaries (0, mid, terminal) execute identically when parsing
        # ACTUAL emitted C stubs (with zero synthetic callee fuel overhead!)
        for boundary, calls_order in [
            (0, ["initialize_BootInert", "initialize_Live1", "initialize_Live2"]),
            (1, ["initialize_Live1", "initialize_BootInert", "initialize_Live2"]),
            (2, ["initialize_Live1", "initialize_Live2", "initialize_BootInert"]),
        ]:
            with self.subTest(boundary=boundary):
                agg_c = _lean_guarded_agg_c("initialize_Root", calls_order, rt_boot=False)
                inert_c = _lean_guarded_agg_c("initialize_BootInert", [], rt_boot=True)
                objs = [
                    ObjRecord(ObjLinkKey("app", 0, 1, "app.o"), (SymDef("main"),), ("initialize_Root", "l_1", "l_2")),
                    _verified_obj(
                        ObjLinkKey("Std", 0, 1, "Root.o"),
                        (SymDef("initialize_Root"),),
                        tuple(calls_order),
                        agg_c,
                        "Root.c",
                    ),
                    _verified_obj(
                        ObjLinkKey("Std", 0, 2, "BootInert.o"),
                        (SymDef("initialize_BootInert"),),
                        (),
                        inert_c,
                        "BootInert.c",
                    ),
                    ObjRecord(ObjLinkKey("Std", 0, 3, "Live1.o"), (SymDef("initialize_Live1"), SymDef("l_1")), ()),
                    ObjRecord(ObjLinkKey("Std", 0, 4, "Live2.o"), (SymDef("initialize_Live2"), SymDef("l_2")), ()),
                ]
                dec = decide_init_treeshake(objs)
                self.assertEqual(dec.kind, DecisionKind.ADMITTED_PRUNED)
                root_stub = next(s for s in dec.stubs if s.sym == "initialize_Root")
                self.assertTrue(root_stub.emit_runtime_bootstrap)
                self.assertEqual(root_stub.bootstrap_before_call_idx, boundary)

                ref_prog = {
                    "initialize_Root": SemanticInitNode("initialize_Root", True, BootstrapKind.NONE, tuple(calls_order)),
                    "initialize_BootInert": SemanticInitNode("initialize_BootInert", True, BootstrapKind.RUNTIME_MODULE, ()),
                    "initialize_Live1": SemanticInitNode("initialize_Live1", True, BootstrapKind.NONE, (), ("EV:L1",)),
                    "initialize_Live2": SemanticInitNode("initialize_Live2", True, BootstrapKind.NONE, (), ("EV:L2",)),
                }
                emitted_prog = {**ref_prog, **_parse_emitted_c_stubs_to_nodes(dec.c_source)}
                post_prog = apply_decision_to_program(ref_prog, dec)
                # Test BOTH fresh call and repeated call (idempotence)
                self.assertEqual(
                    eval_init_sequence(emitted_prog, ["initialize_Root", "initialize_Root"]),
                    eval_init_sequence(ref_prog, ["initialize_Root", "initialize_Root"]),
                )
                self.assertEqual(
                    eval_init_sequence(post_prog, ["initialize_Root", "initialize_Root"]),
                    eval_init_sequence(ref_prog, ["initialize_Root", "initialize_Root"]),
                )

                # Demonstrate WHY v1 InitSemanticSpec.lean's universal quantification over arbitrary
                # `st0 : ExecState` is FALSE/unprovable: if `st0` starts with an unreachable state
                # `visited={"initialize_BootInert"}, bootstrapped=False`, ref skips BootInert while
                # pruned stub runs inline runtimeBootstrap! v2 spec MUST quantify from `ExecState.empty`
                # (or an explicit `SimState` invariant where `i ∈ visited ∧ inertNeedsRt i → bootstrapped`).
                bad_st0 = ExecState(visited={"initialize_BootInert"}, bootstrapped=False)
                ref_bad = eval_init_sequence(ref_prog, ["initialize_Root"], initial_state=bad_st0)
                pruned_bad = eval_init_sequence(emitted_prog, ["initialize_Root"], initial_state=bad_st0)
                self.assertNotEqual(ref_bad, pruned_bad)


if __name__ == "__main__":
    unittest.main()
