#!/usr/bin/env python3
"""Executable pure-Python prototype for the Lakeport initializer semantic repair.

PROTOTYPE ONLY — NOT PRODUCTION CLI EXECUTION.
- Pure Python reference model, strict Lean 4.35 generated-C recognizer,
  linker-order symbol ownership resolver, Verified Descriptor-Driven
  Non-Flattening Inert Elimination (VD-NFIE) planner, and trace-equivalence
  oracle.
- Zero Lean/C/C++/emcc/CLI compilations, zero nm/archive scans, zero /dev/shm.
"""

from __future__ import annotations

from dataclasses import dataclass, field, replace
from enum import Enum
import hashlib
import re
from typing import Dict, List, Optional, Sequence, Set, Tuple


PROTOTYPE_BANNER = "PROTOTYPE_NOT_PRODUCTION_CLI"
PARSER_VERSION = "lean435-init-c-parser/3"
PLANNER_VERSION = "vd-nfie/2"
DESC_SCHEMA_V1 = "lakeport-init-desc/1"
SYMGRAPH_SCHEMA_V4 = "lakeport-symgraph/4"
STUB_SCHEMA_V3 = "lakeport-init-stub/3"

GROUP_RANK: Dict[str, int] = {
    "app": 0,
    "closure": 1,
    "fw": 2,
    "Std": 3,
    "Init": 4,
    "leanrt": 5,
}

C_IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
SHA256_HEX_RE = re.compile(r"^[0-9a-f]{64}$")
INIT_PREFIXES: Tuple[Tuple[str, str], ...] = (
    ("runtime_initialize_", "runtime"),
    ("meta_initialize_", "meta"),
    ("builtin_initialize_", "builtin"),
    ("initialize_", "all"),
)

# Exact pinned Lean 4.35 EmitC.lean (lines 281-294, 1136-1140) preprocessor directive whitelist.
ALLOWED_EMITC_DIRECTIVES = frozenset({
    "#include <lean/lean.h>",
    "#if defined(__clang__)",
    '#pragma clang diagnostic ignored "-Wunused-parameter"',
    '#pragma clang diagnostic ignored "-Wunused-label"',
    "#elif defined(__GNUC__) && !defined(__CLANG__)",
    '#pragma GCC diagnostic ignored "-Wunused-parameter"',
    '#pragma GCC diagnostic ignored "-Wunused-label"',
    '#pragma GCC diagnostic ignored "-Wunused-but-set-variable"',
    "#endif",
    "#ifdef __cplusplus",
})

# Strictly whitelisted pure Lean 4.35 C runtime constant-construction helpers
# allowed inside local `_init_*` bodies of `pureLocalConsts` initializers.
# Everything outside this explicit whitelist classifies the initializer as
# `effectful_or_unknown` (never inert).
PURE_RUNTIME_UNARY_INT_FNS = frozenset({
    "lean_box",
    "lean_unsigned_to_nat",
})
PURE_RUNTIME_UNARY_VAR_ARG_TYPE: Dict[str, str] = {
    "lean_box_uint32": "uint32_t",
    "lean_box_uint64": "uint64_t",
    "lean_box_usize": "size_t",
    "lean_box_float": "double",
    "lean_box_float32": "float",
    "lean_nat_to_int": "lean_object*",
}
PURE_RUNTIME_CTOR_SET_SCALAR_SPEC: Dict[str, Tuple[str, int]] = {
    "lean_ctor_set_uint8": ("uint8_t", 1),
    "lean_ctor_set_uint16": ("uint16_t", 2),
    "lean_ctor_set_uint32": ("uint32_t", 4),
    "lean_ctor_set_uint64": ("uint64_t", 8),
    "lean_ctor_set_usize": ("size_t", 8),
    "lean_ctor_set_float": ("double", 8),
    "lean_ctor_set_float32": ("float", 4),
}
PURE_RUNTIME_CTOR_SET_FNS = frozenset({"lean_ctor_set"} | set(PURE_RUNTIME_CTOR_SET_SCALAR_SPEC))
RESERVED_RUNTIME_PRIMITIVE_FNS = frozenset(
    set(PURE_RUNTIME_UNARY_INT_FNS)
    | set(PURE_RUNTIME_UNARY_VAR_ARG_TYPE)
    | set(PURE_RUNTIME_CTOR_SET_FNS)
    | {
        "lean_mk_empty_array_with_capacity",
        "lean_string_length",
        "lean_alloc_ctor",
        "lean_array_push",
        "lean_obj_once",
        "lean_uint8_once",
        "lean_uint16_once",
        "lean_uint32_once",
        "lean_uint64_once",
        "lean_usize_once",
        "lean_float_once",
        "lean_float32_once",
        "lean_mark_persistent",
        "lean_initialize_runtime_module",
        "lean_initialize",
        "lean_io_result_mk_ok",
        "lean_io_result_is_error",
        "lean_dec_ref",
    }
)
LEAN_MAX_CTOR_TAG = 243
LEAN_MAX_CTOR_FIELDS = 256
LEAN_MAX_CTOR_SCALARS_SIZE = 1024
SCALAR_OR_OBJ_TYPES = (
    "lean_object*",
    "uint8_t",
    "uint16_t",
    "uint32_t",
    "uint64_t",
    "size_t",
    "double",
    "float",
)


def is_valid_c_ident(name: str) -> bool:
    return bool(C_IDENT_RE.match(name))


def is_valid_sha256(digest: str) -> bool:
    return bool(SHA256_HEX_RE.match(digest))


def init_phase_of_symbol(sym: str) -> Optional[str]:
    for pref, phase in INIT_PREFIXES:
        if sym.startswith(pref) and len(sym) > len(pref):
            return phase
    return None


def is_mod_init_sym(sym: str) -> bool:
    return init_phase_of_symbol(sym) is not None


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


class BootstrapKind(str, Enum):
    NONE = "none"
    RUNTIME_MODULE = "runtime_module"  # lean_initialize_runtime_module()
    FULL_LEAN = "full_lean"            # lean_initialize()


class LocalEffectKind(str, Enum):
    PURE_NO_LOCAL = "pure_no_local"
    PURE_LOCAL_CONSTS = "pure_local_consts"
    EFFECTFUL_OR_UNKNOWN = "effectful_or_unknown"


class DecisionKind(str, Enum):
    ADMITTED_PRUNED = "admitted_pruned"
    FALLBACK_REFERENCE = "fallback_reference"
    REJECTED = "rejected"


class SymBinding(str, Enum):
    STRONG = "strong"  # T/D/B/R/S/G/A
    WEAK = "weak"      # W/V
    COMMON = "common"  # C (tentative; overrides/triggers archive extraction differently from W)


@dataclass(frozen=True)
class LocalEffect:
    kind: LocalEffectKind
    local_globals: Tuple[str, ...] = ()
    reason: str = ""


@dataclass(frozen=True)
class InitDesc:
    sym: str
    phase: str
    guard_var: Optional[str]
    bootstrap: BootstrapKind
    calls: Tuple[str, ...]        # Exact source call order (duplicates preserved)
    local_effect: LocalEffect
    self_tail_return: bool = False
    source_sha256: str = ""


@dataclass(frozen=True)
class ParsedCUnit:
    unit_name: str
    source_sha256: str
    has_forbidden_ctor_or_asm: bool
    forbidden_reason: str
    inits: Tuple[InitDesc, ...]
    defined_local_globals: Tuple[str, ...]
    parser_version: str = PARSER_VERSION


@dataclass(frozen=True)
class CompileReceiptBinding:
    """Prototype representation of the production C -> .o -> section-audit receipt.
    In production CLI execution, these digests are computed directly from on-disk
    C bytes, compiled .o bytes, compiler/depfile recipe, and executed section audit
    (readelf/llvm-readobj/otool/wasm-section check). Pure Python tests verify schema
    enforcement and tamper rejection, NOT compiler execution."""
    obj_sha256: str
    c_sha256: str
    parser_version: str
    compile_recipe_sha256: str
    lean_header_sha256: str
    section_audit_verified: bool = True
    has_init_array: bool = False
    c_mode_verified: bool = True


@dataclass(frozen=True)
class ObjLinkKey:
    tag: str
    archive_idx: int
    member_idx: int
    member_name: str
    # Explicit command-line archive/input link position when supplied by the target driver.
    # Avoids relying on hardcoded tag ranks when link orders vary across targets.
    link_pos: Optional[int] = None

    def sort_key(self) -> Tuple[int, int, int, int, str]:
        if self.link_pos is not None:
            return (0, self.link_pos, self.archive_idx, self.member_idx, self.member_name)
        return (1, GROUP_RANK.get(self.tag, 99), self.archive_idx, self.member_idx, self.member_name)

    def key_id(self) -> str:
        return f"{self.tag}@{self.archive_idx}#{self.member_idx}:{self.member_name}"


@dataclass(frozen=True)
class SymDef:
    name: str
    strong: bool = True  # Kept for compatibility; `effective_binding` distinguishes STRONG/WEAK/COMMON
    binding: Optional[SymBinding] = None

    @property
    def effective_binding(self) -> SymBinding:
        if self.binding is not None:
            return self.binding
        return SymBinding.STRONG if self.strong else SymBinding.WEAK


@dataclass(frozen=True)
class ObjRecord:
    link_key: ObjLinkKey
    defs: Tuple[SymDef, ...]
    undefs: Tuple[str, ...]
    has_init_array: bool = False
    obj_sha256: str = ""
    # Optional verified descriptor payload parsed from the exact C source bound to this object.
    # NEVER trusts any hand-authored "inert" boolean; pruning requires matching compile_receipt.
    parsed_unit: Optional[ParsedCUnit] = None
    compile_receipt: Optional[CompileReceiptBinding] = None
    # Weak undefined symbols (`w`/`v` in POSIX nm): do NOT trigger archive member extraction.
    weak_undefs: Tuple[str, ...] = ()
    # Explicit linker-mode flags that change archive extraction semantics.
    whole_archive: bool = False
    lto_bitcode: bool = False


@dataclass(frozen=True)
class StubEntry:
    sym: str
    guarded: bool
    calls: Tuple[str, ...]
    emit_runtime_bootstrap: bool
    bootstrap_before_call_idx: Optional[int]  # None => before all calls or noop
    is_noop: bool


@dataclass(frozen=True)
class InitTreeshakeDecision:
    kind: DecisionKind
    reason_code: str
    detail: str
    prototype_banner: str = PROTOTYPE_BANNER
    live_objs: Tuple[str, ...] = ()
    promoted_effectful_objs: Tuple[str, ...] = ()
    pruned_inert_objs: Tuple[str, ...] = ()
    transitively_inert_inits: Tuple[str, ...] = ()
    stubs: Tuple[StubEntry, ...] = ()
    c_source: str = ""
    desc_manifest_sha256: str = ""


# ---------------------------------------------------------------------------
# 1. Strict Deterministic Lean 4.35 Generated-C Recognizer (parser/3)
# ---------------------------------------------------------------------------

_FORBIDDEN_TU_PATTERNS: Tuple[Tuple[re.Pattern[str], str], ...] = (
    (re.compile(r"\b__attribute__\s*\(\("), "gnu_attribute_disallowed"),
    (re.compile(r"\[\["), "c23_attribute_disallowed"),
    (re.compile(r"\b_Pragma\s*\("), "pragma_operator_disallowed"),
    (re.compile(r"\b(?:__asm__?|asm)\b"), "inline_asm_disallowed"),
    (re.compile(r"\.init_array\b|\.ctors\b|\.preinit_array\b|__mod_init_func\b"), "init_section_disallowed"),
)

_INIT_FN_HDR_RE = re.compile(
    r"(?:^|\n)\s*(?:LEAN_EXPORT\s+)?lean_object\s*\*\s*"
    r"((?:runtime_|meta_|builtin_)?initialize_[A-Za-z0-9_]+)\s*"
    r"\(\s*uint8_t\s+([A-Za-z_][A-Za-z0-9_]*)\s*\)\s*\{"
)

_LOCAL_GLOBAL_DEF_RE = re.compile(
    r"^(?:LEAN_EXPORT|static)\s+(?:const\s+)?"
    r"(?:lean_object\s*\*|uint8_t|uint16_t|uint32_t|uint64_t|size_t|double|float)\s+"
    r"([A-Za-z_][A-Za-z0-9_]*)\s*(?:=|;)",
    re.M,
)

_STATIC_INIT_FN_HDR_RE = re.compile(
    r"(?:^|\n)\s*static\s+(?:const\s+)?"
    r"(?:lean_object\s*\*|uint8_t|uint16_t|uint32_t|uint64_t|size_t|double|float)\s+"
    r"(_init_[A-Za-z0-9_]+)\s*\(\s*void\s*\)\s*\{"
)

_TOP_LEVEL_FN_DEF_RE = re.compile(
    r"(?:^|\n)\s*(?:(?:static|inline|LEAN_EXPORT|LEAN_ALWAYS_INLINE|extern|const)\s+)*"
    r"[A-Za-z_][A-Za-z0-9_]*\s*(?:\*+\s*)?([A-Za-z_][A-Za-z0-9_]*)\s*\([^;{}]*\)\s*\{"
)


def _strip_c_comments_strict(text: str) -> Optional[str]:
    """Strip /* ... */ and // ... comments while preserving string/char literals.
    Returns None on unterminated block comment or unterminated string/char literal."""
    out: List[str] = []
    i = 0
    n = len(text)
    in_str = False
    in_chr = False
    while i < n:
        ch = text[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if ch == '"':
                in_str = False
            elif ch == "\n":
                return None
            i += 1
            continue
        if in_chr:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if ch == "'":
                in_chr = False
            elif ch == "\n":
                return None
            i += 1
            continue
        if ch == '"':
            in_str = True
            out.append(ch)
            i += 1
        elif ch == "'":
            in_chr = True
            out.append(ch)
            i += 1
        elif ch == "/" and i + 1 < n and text[i + 1] == "/":
            i += 2
            while i < n and text[i] != "\n":
                i += 1
        elif ch == "/" and i + 1 < n and text[i + 1] == "*":
            end = text.find("*/", i + 2)
            if end < 0:
                return None
            out.append(" ")
            i = end + 2
        else:
            out.append(ch)
            i += 1
    if in_str or in_chr:
        return None
    return "".join(out)


def _mask_c_literals(text: str) -> str:
    """Replace string/char literal contents with spaces (preserving length and newlines)
    so brace-depth tracking and regexes never match inside C literals."""
    out: List[str] = []
    i = 0
    n = len(text)
    in_str = False
    in_chr = False
    while i < n:
        ch = text[i]
        if in_str:
            if ch == "\\" and i + 1 < n:
                out.append(" ")
                out.append("\n" if text[i + 1] == "\n" else " ")
                i += 2
                continue
            if ch == '"':
                in_str = False
                out.append('"')
            else:
                out.append("\n" if ch == "\n" else " ")
            i += 1
            continue
        if in_chr:
            if ch == "\\" and i + 1 < n:
                out.append(" ")
                out.append("\n" if text[i + 1] == "\n" else " ")
                i += 2
                continue
            if ch == "'":
                in_chr = False
                out.append("'")
            else:
                out.append("\n" if ch == "\n" else " ")
            i += 1
            continue
        if ch == '"':
            in_str = True
            out.append('"')
        elif ch == "'":
            in_chr = True
            out.append("'")
        else:
            out.append(ch)
        i += 1
    return "".join(out)


def _strip_emitc_cplusplus_wrapper(text: str) -> Optional[str]:
    """Validate and strip exact Lean 4.35 EmitC.lean `#ifdef __cplusplus` `extern "C" {` / `}`
    guards so that top-level file scope is strictly brace depth 0. Returns None on malformed guards."""
    lines = text.splitlines(keepends=True)
    out: List[str] = []
    i = 0
    n = len(lines)
    open_seen = 0
    close_seen = 0
    while i < n:
        s = lines[i].strip()
        if s == "#ifdef __cplusplus":
            if i + 2 >= n or lines[i + 2].strip() != "#endif":
                return None
            mid = lines[i + 1].strip()
            if mid == 'extern "C" {':
                open_seen += 1
                out.extend(["\n", "\n", "\n"])
                i += 3
                continue
            if mid == "}":
                close_seen += 1
                out.extend(["\n", "\n", "\n"])
                i += 3
                continue
            return None
        out.append(lines[i])
        i += 1
    if open_seen != close_seen:
        return None
    return "".join(out)


def _compute_brace_depths(masked_text: str) -> Optional[List[int]]:
    """Return brace depth BEFORE each character index, or None if braces go negative or stay unclosed."""
    depths: List[int] = [0] * (len(masked_text) + 1)
    d = 0
    for idx, ch in enumerate(masked_text):
        depths[idx] = d
        if ch == "{":
            d += 1
        elif ch == "}":
            d -= 1
            if d < 0:
                return None
    depths[len(masked_text)] = d
    if d != 0:
        return None
    return depths


def _extract_balanced_braces(text: str, open_brace_idx: int) -> Optional[Tuple[str, int]]:
    """Given index of '{', return (inner_body, close_brace_idx) or None."""
    depth = 0
    i = open_brace_idx
    n = len(text)
    in_str = False
    in_chr = False
    while i < n:
        ch = text[i]
        if in_str:
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == '"':
                in_str = False
            i += 1
            continue
        if in_chr:
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == "'":
                in_chr = False
            i += 1
            continue
        if ch == '"':
            in_str = True
        elif ch == "'":
            in_chr = True
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return text[open_brace_idx + 1 : i], i
        i += 1
    return None


@dataclass(frozen=True)
class _TuGlobalInfo:
    local_globals: Set[str]
    static_const_globals: Set[str]
    static_const_strings: Set[str]
    static_once_cells: Set[str]


def _normalize_c_type(raw_type: str) -> str:
    return re.sub(r"\s*\*", "*", raw_type.strip())


def _parse_var_decl_line(ln: str, var_types: Dict[str, str]) -> bool:
    parts = [p.strip() for p in ln.split(";") if p.strip()]
    if not parts or not ln.endswith(";"):
        return False
    parsed: List[Tuple[str, str]] = []
    for p in parts:
        m = re.match(
            r"^(lean_object\s*\*|uint8_t|uint16_t|uint32_t|uint64_t|size_t|double|float)\s+"
            r"([A-Za-z_][A-Za-z0-9_]*)$",
            p,
        )
        if not m:
            return False
        parsed.append((m.group(2), _normalize_c_type(m.group(1))))
    for vname, vtype in parsed:
        if vname in var_types:
            return False
        var_types[vname] = vtype
    return True


def _verify_pure_init_helper(
    fn_name: str,
    helper_bodies: Dict[str, str],
    tu_globals: _TuGlobalInfo,
    previously_initialized_globals: Set[str],
    visiting: Set[str],
    verified: Dict[str, Tuple[bool, str, Tuple[str, ...]]],
) -> Tuple[bool, str, Tuple[str, ...]]:
    """Positively verify a static `_init_*(void)` body belongs to the strict
    terminating pure-constant C fragment emitted by Lean 4.35 EmitC.lean.
    Tracks local variable types, initialization before use, fresh allocation provenance
    for `lean_ctor_set*` / `lean_array_push`, `lean.h` ctor bounds, and all transitively
    mutated `lean_*_once` globals (both value and once-cell token).
    NOTE: Pure-Python static recognition; finite-allocation / no-OOM-panic and C runtime
    helper semantics remain explicit TCB / architectural proof obligations."""
    # Cache key only safe when no previously_initialized_globals dependency is needed;
    # keep per-call cache keyed by (fn_name, frozenset(previously_initialized_globals)).
    cache_key = f"{fn_name}|" + ",".join(sorted(previously_initialized_globals))
    if cache_key in verified:
        return verified[cache_key]
    if fn_name in visiting:
        return False, f"recursive_init_helper:{fn_name}", ()
    body = helper_bodies.get(fn_name)
    if body is None:
        return False, f"missing_local_init_helper:{fn_name}", ()

    visiting.add(fn_name)
    var_types: Dict[str, str] = {}
    initialized: Set[str] = set()
    fresh_ctors: Dict[str, Tuple[int, int]] = {}  # var -> (num_objs, scalar_sz)
    fresh_arrays: Set[str] = set()
    small_boxed_scalars: Set[str] = set()
    string_ptrs: Set[str] = set()
    mutated_globals: Set[str] = set()
    saw_return = False

    def fail(reason: str) -> Tuple[bool, str, Tuple[str, ...]]:
        visiting.remove(fn_name)
        res = (False, reason, ())
        verified[cache_key] = res
        return res

    raw_lines = [ln.strip() for ln in body.splitlines() if ln.strip()]
    idx = 0
    while idx < len(raw_lines):
        ln = raw_lines[idx]
        idx += 1
        if saw_return:
            if ln == "}":
                continue
            return fail(f"trailing_stmt_after_return:{fn_name}:{ln[:40]}")

        if ln in ("_start:", "{", "}"):
            continue

        # Local variable declarations (one or more per line, as Lean EmitC emits)
        if _parse_var_decl_line(ln, var_types):
            continue

        # Return initialized local variable
        m_ret = re.match(r"^return\s+([A-Za-z_][A-Za-z0-9_]*)\s*;$", ln)
        if m_ret:
            rvar = m_ret.group(1)
            if rvar not in var_types:
                return fail(f"return_undeclared_var:{fn_name}:{rvar}")
            if rvar not in initialized:
                return fail(f"return_uninitialized_var:{fn_name}:{rvar}")
            saw_return = True
            continue

        # Constructor field setter ONLY on a freshly allocated ctor within exact lean.h bounds
        m_cset = re.match(
            r"^(lean_ctor_set(?:_uint8|_uint16|_uint32|_uint64|_usize|_float|_float32)?)\s*"
            r"\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*,\s*([0-9]+)u?\s*,\s*([A-Za-z_][A-Za-z0-9_]*|[0-9]+u?)\s*\)\s*;$",
            ln,
        )
        if m_cset:
            cset_fn, obj_v, slot_str, val_v = m_cset.groups()
            if cset_fn not in PURE_RUNTIME_CTOR_SET_FNS:
                return fail(f"disallowed_ctor_set:{fn_name}:{cset_fn}")
            if obj_v not in fresh_ctors:
                return fail(f"ctor_set_non_fresh_or_aliased_obj:{fn_name}:{obj_v}")
            num_objs, scalar_sz = fresh_ctors[obj_v]
            slot = int(slot_str)
            if cset_fn == "lean_ctor_set":
                if not (0 <= slot < num_objs):
                    return fail(f"ctor_set_slot_oob:{fn_name}:{obj_v}:{slot}>={num_objs}")
                if val_v not in initialized or var_types.get(val_v) != "lean_object*":
                    return fail(f"ctor_set_invalid_obj_val:{fn_name}:{val_v}")
            else:
                req_ty, width = PURE_RUNTIME_CTOR_SET_SCALAR_SPEC[cset_fn]
                if not (0 <= slot and slot + width <= scalar_sz):
                    return fail(f"ctor_set_scalar_oob:{fn_name}:{obj_v}:{slot}+{width}>{scalar_sz}")
                if re.match(r"^[0-9]+u?$", val_v):
                    if req_ty in ("double", "float"):
                        return fail(f"ctor_set_int_for_float:{fn_name}:{val_v}")
                elif val_v not in initialized or var_types.get(val_v) != req_ty:
                    return fail(f"ctor_set_scalar_type_or_uninit:{fn_name}:{val_v}")
            continue

        # Assignment to a declared local variable ONLY (never to a global!)
        m_asg = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+);$", ln)
        if not m_asg:
            return fail(f"unrecognized_init_helper_stmt:{fn_name}:{ln[:50]}")

        lhs, rhs = m_asg.group(1), m_asg.group(2).strip()
        if lhs not in var_types:
            return fail(f"non_local_store_in_init_helper:{fn_name}:{lhs}")

        # Clear any stale provenance before reassigning lhs
        fresh_ctors.pop(lhs, None)
        fresh_arrays.discard(lhs)
        small_boxed_scalars.discard(lhs)
        string_ptrs.discard(lhs)

        ok_rhs, rhs_reason, rhs_meta, rhs_mut = _verify_pure_rhs(
            rhs,
            var_types[lhs],
            var_types,
            initialized,
            fresh_arrays,
            small_boxed_scalars,
            string_ptrs,
            tu_globals,
            previously_initialized_globals,
            helper_bodies,
            visiting,
            verified,
        )
        if not ok_rhs:
            return fail(f"impure_rhs_in_{fn_name}:{rhs_reason}")

        initialized.add(lhs)
        mutated_globals.update(rhs_mut)
        kind = rhs_meta.get("kind")
        if kind == "fresh_ctor":
            fresh_ctors[lhs] = (rhs_meta["num_objs"], rhs_meta["scalar_sz"])
        elif kind == "fresh_array":
            if "consumed_array" in rhs_meta:
                fresh_arrays.discard(rhs_meta["consumed_array"])
            fresh_arrays.add(lhs)
        elif kind == "small_boxed_scalar":
            small_boxed_scalars.add(lhs)
        elif kind == "string_ptr":
            string_ptrs.add(lhs)

    visiting.remove(fn_name)
    if not saw_return:
        res = (False, f"missing_return_in_init_helper:{fn_name}", ())
        verified[cache_key] = res
        return res
    res = (True, "ok", tuple(sorted(mutated_globals)))
    verified[cache_key] = res
    return res


def _verify_pure_rhs(
    rhs: str,
    lhs_type: str,
    var_types: Dict[str, str],
    initialized: Set[str],
    fresh_arrays: Set[str],
    small_boxed_scalars: Set[str],
    string_ptrs: Set[str],
    tu_globals: _TuGlobalInfo,
    previously_initialized_globals: Set[str],
    helper_bodies: Dict[str, str],
    visiting: Set[str],
    verified: Dict[str, Tuple[bool, str, Tuple[str, ...]]],
) -> Tuple[bool, str, Dict[str, object], Tuple[str, ...]]:
    # Scalar literal (integer or hex or float literal) -> must assign to scalar type
    if re.match(r"^(?:0x[0-9a-fA-F]+|[0-9]+(?:\.[0-9]+)?)[uUlLfF]*$", rhs):
        if lhs_type == "lean_object*":
            return False, f"scalar_lit_assigned_to_obj_ptr:{rhs}", {}, ()
        return True, "ok", {}, ()

    # Initialized local variable copy (does NOT transfer fresh_ctor/fresh_array mutation rights)
    if rhs in var_types:
        if rhs not in initialized:
            return False, f"use_before_init:{rhs}", {}, ()
        if var_types[rhs] != lhs_type:
            return False, f"local_var_type_mismatch:{rhs}:{var_types[rhs]}!={lhs_type}", {}, ()
        meta: Dict[str, object] = {}
        if rhs in small_boxed_scalars:
            meta["kind"] = "small_boxed_scalar"
        elif rhs in string_ptrs:
            meta["kind"] = "string_ptr"
        return True, "ok", meta, ()

    # TU-local global read: ONLY static const globals OR globals already initialized earlier
    # in the same `initialize_*` function (never arbitrary uninitialized/external mutable globals)
    if rhs in tu_globals.static_const_globals or rhs in previously_initialized_globals:
        return True, "ok", {}, ()
    if rhs in tu_globals.local_globals:
        return False, f"uninitialized_or_mutable_local_global_read:{rhs}", {}, ()

    # Cast of TU-local static const closed-term pointer: ((lean_object*)(l_...))
    m_cast = re.match(r"^\(\(lean_object\s*\*\)\(([A-Za-z_][A-Za-z0-9_]*)\)\)$", rhs)
    if m_cast:
        gname = m_cast.group(1)
        if lhs_type != "lean_object*":
            return False, f"obj_cast_to_non_obj:{lhs_type}", {}, ()
        if gname not in tu_globals.static_const_globals:
            return False, f"cast_non_static_const_global:{gname}", {}, ()
        meta = {"kind": "string_ptr"} if gname in tu_globals.static_const_strings else {}
        return True, "ok", meta, ()

    # Whitelisted unary integer runtime helper: lean_box(n), lean_unsigned_to_nat(n)
    m_u_int = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\(\s*([0-9]+)u?\s*\)$", rhs)
    if m_u_int and m_u_int.group(1) in PURE_RUNTIME_UNARY_INT_FNS:
        if lhs_type != "lean_object*":
            return False, f"box_fn_to_non_obj:{lhs_type}", {}, ()
        val = int(m_u_int.group(2))
        meta = {"kind": "small_boxed_scalar"} if val < (1 << 30) else {}
        return True, "ok", meta, ()

    # lean_mk_empty_array_with_capacity(v_cap): lean.h:1066 requires a boxed scalar lean_object*!
    m_arr = re.match(r"^lean_mk_empty_array_with_capacity\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)$", rhs)
    if m_arr:
        cap_v = m_arr.group(1)
        if lhs_type != "lean_object*":
            return False, f"array_alloc_to_non_obj:{lhs_type}", {}, ()
        if cap_v not in initialized or cap_v not in small_boxed_scalars:
            return False, f"array_capacity_not_verified_small_scalar:{cap_v}", {}, ()
        return True, "ok", {"kind": "fresh_array"}, ()

    # lean_string_length(v_str): lean.h requires an actual lean_string_object*!
    m_slen = re.match(r"^lean_string_length\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)$", rhs)
    if m_slen:
        sv = m_slen.group(1)
        if lhs_type != "lean_object*":
            return False, f"string_length_to_non_obj:{lhs_type}", {}, ()
        if sv not in initialized or sv not in string_ptrs:
            return False, f"string_length_non_static_string:{sv}", {}, ()
        return True, "ok", {"kind": "small_boxed_scalar"}, ()

    # Whitelisted unary var runtime helper: lean_box_uint32(v), lean_nat_to_int(v), ...
    m_u_var = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)$", rhs)
    if m_u_var and m_u_var.group(1) in PURE_RUNTIME_UNARY_VAR_ARG_TYPE:
        fn_u, arg_v = m_u_var.groups()
        req_arg_ty = PURE_RUNTIME_UNARY_VAR_ARG_TYPE[fn_u]
        if lhs_type != "lean_object*":
            return False, f"unary_box_to_non_obj:{lhs_type}", {}, ()
        if arg_v not in initialized:
            return False, f"use_before_init:{arg_v}", {}, ()
        if var_types.get(arg_v) != req_arg_ty:
            return False, f"unary_arg_type_mismatch:{fn_u}({arg_v}:{var_types.get(arg_v)}!={req_arg_ty})", {}, ()
        meta = {"kind": "small_boxed_scalar"} if (fn_u == "lean_nat_to_int" and arg_v in small_boxed_scalars) else {}
        return True, "ok", meta, ()

    # lean_alloc_ctor(tag, num_objs, scalar_sz) checked against lean.h:836 assertions
    m_ctor = re.match(r"^lean_alloc_ctor\(\s*([0-9]+)u?\s*,\s*([0-9]+)u?\s*,\s*([0-9]+)u?\s*\)$", rhs)
    if m_ctor:
        if lhs_type != "lean_object*":
            return False, f"alloc_ctor_to_non_obj:{lhs_type}", {}, ()
        tag, num_objs, scalar_sz = int(m_ctor.group(1)), int(m_ctor.group(2)), int(m_ctor.group(3))
        if tag > LEAN_MAX_CTOR_TAG or num_objs >= LEAN_MAX_CTOR_FIELDS or scalar_sz >= LEAN_MAX_CTOR_SCALARS_SIZE:
            return False, f"alloc_ctor_bounds_violation:({tag},{num_objs},{scalar_sz})", {}, ()
        return True, "ok", {"kind": "fresh_ctor", "num_objs": num_objs, "scalar_sz": scalar_sz}, ()

    # lean_array_push(v_arr, v_elem): requires fresh owned array + initialized lean_object*
    m_apush = re.match(
        r"^lean_array_push\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*,\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)$",
        rhs,
    )
    if m_apush:
        arr_v, elem_v = m_apush.groups()
        if lhs_type != "lean_object*":
            return False, f"array_push_to_non_obj:{lhs_type}", {}, ()
        if arr_v not in fresh_arrays:
            return False, f"array_push_non_fresh_array:{arr_v}", {}, ()
        if elem_v not in initialized or var_types.get(elem_v) != "lean_object*":
            return False, f"array_push_invalid_elem:{elem_v}", {}, ()
        return True, "ok", {"kind": "fresh_array", "consumed_array": arr_v}, ()

    # lean_*_once(&local_g, &local_g_once, _init_local)
    m_once = re.match(
        r"^lean_(?:obj|uint8|uint16|uint32|uint64|usize|float|float32)_once\(\s*"
        r"&([A-Za-z_][A-Za-z0-9_]*)\s*,\s*&([A-Za-z_][A-Za-z0-9_]*)\s*,\s*"
        r"(_init_[A-Za-z0-9_]+)\s*\)$",
        rhs,
    )
    if m_once:
        g_val, g_once, callee_init = m_once.groups()
        if g_val not in tu_globals.local_globals:
            return False, f"lean_obj_once_non_local_global:{g_val}", {}, ()
        if g_once not in tu_globals.static_once_cells:
            return False, f"lean_obj_once_non_local_once_cell:{g_once}", {}, ()
        ok_c, reason_c, sub_mut = _verify_pure_init_helper(
            callee_init, helper_bodies, tu_globals, previously_initialized_globals, visiting, verified
        )
        if not ok_c:
            return False, reason_c, {}, ()
        return True, "ok", {}, tuple(sorted(set(sub_mut) | {g_val, g_once}))

    return False, f"unrecognized_rhs:{rhs[:50]}", {}, ()


def _parse_single_init_fn(
    sym: str,
    arg_name: str,
    body: str,
    tu_globals: _TuGlobalInfo,
    helper_bodies: Dict[str, str],
    source_sha256: str,
    verified_helpers: Dict[str, Tuple[bool, str, Tuple[str, ...]]],
) -> InitDesc:
    phase = init_phase_of_symbol(sym) or "all"
    lines = [ln.strip() for ln in body.splitlines() if ln.strip()]

    idx = 0
    guard_var: Optional[str] = None
    bootstrap = BootstrapKind.NONE
    calls: List[str] = []
    local_const_writes: List[str] = []
    mutated_all: Set[str] = set()
    self_tail_return = False

    def effectful(reason: str) -> InitDesc:
        return InitDesc(
            sym=sym,
            phase=phase,
            guard_var=guard_var,
            bootstrap=bootstrap,
            calls=tuple(calls),
            local_effect=LocalEffect(LocalEffectKind.EFFECTFUL_OR_UNKNOWN, (), reason),
            self_tail_return=self_tail_return,
            source_sha256=source_sha256,
        )

    # Optional `lean_object * res;`
    if idx < len(lines) and re.match(r"^lean_object\s*\*\s*res\s*;$", lines[idx]):
        idx += 1

    # Optional `(void)<arg>;`
    if idx < len(lines) and lines[idx] == f"(void){arg_name};":
        idx += 1

    # Guard pattern:
    #   if (_G_...) return lean_io_result_mk_ok(lean_box(0));
    #   _G_... = true;  (or `= 1;`)
    if idx + 1 < len(lines):
        m_g1 = re.match(
            r"^if\s*\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)\s*return\s+lean_io_result_mk_ok\(\s*lean_box\(\s*0\s*\)\s*\)\s*;$",
            lines[idx],
        )
        if m_g1:
            gname = m_g1.group(1)
            m_g2 = re.match(rf"^{re.escape(gname)}\s*=\s*(?:true|1)\s*;$", lines[idx + 1])
            if not m_g2:
                return effectful(f"malformed_guard_set:{lines[idx + 1][:40]}")
            guard_var = gname
            idx += 2

    # Optional runtime bootstrap call
    if idx < len(lines):
        if lines[idx] == "lean_initialize_runtime_module();":
            bootstrap = BootstrapKind.RUNTIME_MODULE
            idx += 1
        elif lines[idx] == "lean_initialize();":
            bootstrap = BootstrapKind.FULL_LEAN
            idx += 1

    # Parse ordered child initializer calls + optional local const inits + final return
    saw_return = False
    in_local_phase = False
    while idx < len(lines):
        ln = lines[idx]
        if saw_return:
            return effectful(f"trailing_statement_after_return:{ln[:40]}")

        # Final ok return
        if ln == "return lean_io_result_mk_ok(lean_box(0));":
            saw_return = True
            idx += 1
            continue

        # Legacy emitLegacyInitFn self tail-return: `return <sym>(<arg>);`
        if ln == f"return {sym}({arg_name});":
            if guard_var is None:
                return effectful("unguarded_self_tail_return")
            self_tail_return = True
            saw_return = True
            idx += 1
            continue

        # Standard Lean 4.35 child initializer call triple:
        m_call = re.match(
            rf"^res\s*=\s*([A-Za-z_][A-Za-z0-9_]*)\(\s*{re.escape(arg_name)}\s*\)\s*;$",
            ln,
        )
        if m_call:
            callee = m_call.group(1)
            if in_local_phase:
                return effectful(f"init_call_after_local_init:{callee}")
            if not is_mod_init_sym(callee):
                return effectful(f"non_mod_init_call:{callee}")
            if idx + 2 >= len(lines):
                return effectful(f"incomplete_call_triple:{callee}")
            if lines[idx + 1] != "if (lean_io_result_is_error(res)) return res;":
                return effectful(f"non_standard_err_check:{lines[idx + 1][:40]}")
            if lines[idx + 2] != "lean_dec_ref(res);":
                return effectful(f"missing_lean_dec_ref:{lines[idx + 2][:40]}")
            calls.append(callee)
            idx += 3
            continue

        # Local IO initializer call (user `initialize` / `builtin_initialize`):
        m_io = re.match(r"^res\s*=\s*([A-Za-z_][A-Za-z0-9_]*)\(\s*\)\s*;$", ln)
        if m_io:
            return effectful(f"user_or_builtin_io_init:{m_io.group(1)}")

        # Local 0-arg constant initialization:
        #   <gvar> = _init_<gvar>();
        #   [lean_mark_persistent(<gvar>);]
        m_lc = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(_init_[A-Za-z0-9_]+)\(\s*\)\s*;$", ln)
        if m_lc:
            in_local_phase = True
            gvar, init_fn = m_lc.groups()
            if gvar not in tu_globals.local_globals:
                return effectful(f"external_global_store:{gvar}")
            ok_h, h_reason, sub_mut = _verify_pure_init_helper(
                init_fn, helper_bodies, tu_globals, set(local_const_writes), set(), verified_helpers
            )
            if not ok_h:
                return effectful(f"impure_local_const_init:{h_reason}")
            local_const_writes.append(gvar)
            mutated_all.add(gvar)
            mutated_all.update(sub_mut)
            idx += 1
            if idx < len(lines) and lines[idx] == f"lean_mark_persistent({gvar});":
                idx += 1
            continue

        return effectful(f"unrecognized_init_statement:{ln[:50]}")

    if not saw_return:
        return effectful("missing_return")
    if guard_var is None:
        return effectful("unguarded_initializer")
    if bootstrap == BootstrapKind.FULL_LEAN:
        return effectful("full_lean_bootstrap")

    if local_const_writes:
        ordered_mut: List[str] = list(local_const_writes)
        for mg in sorted(mutated_all):
            if mg not in ordered_mut:
                ordered_mut.append(mg)
        eff = LocalEffect(LocalEffectKind.PURE_LOCAL_CONSTS, tuple(ordered_mut), "verified_pure_local_consts")
    else:
        eff = LocalEffect(LocalEffectKind.PURE_NO_LOCAL, (), "verified_pure_no_local")

    return InitDesc(
        sym=sym,
        phase=phase,
        guard_var=guard_var,
        bootstrap=bootstrap,
        calls=tuple(calls),
        local_effect=eff,
        self_tail_return=self_tail_return,
        source_sha256=source_sha256,
    )


def parse_generated_c_unit(c_text: str, unit_name: str) -> ParsedCUnit:
    """Parse a single generated C translation unit into verified `InitDesc`s (parser/3).
    Enforces exact pinned Lean 4.35 EmitC.lean preprocessor whitelist, forbids line splices,
    C23/GNU attributes, asm, shadowed runtime primitives, duplicate helpers, and non-file-scope
    guard declarations. Any unrecognized or impure construct fails closed."""
    src_sha = sha256_text(c_text)
    if "\\\n" in c_text or "\\\r\n" in c_text:
        return ParsedCUnit(unit_name, src_sha, True, "line_splice_disallowed", (), (), PARSER_VERSION)

    stripped = _strip_c_comments_strict(c_text)
    if stripped is None:
        return ParsedCUnit(unit_name, src_sha, True, "unterminated_comment_or_literal", (), (), PARSER_VERSION)

    # Whitelist ONLY exact pinned EmitC.lean preprocessor directives (blocks #define, arbitrary #include, #if, etc.)
    for raw_ln in stripped.splitlines():
        s = raw_ln.strip()
        if s.startswith("#") and s not in ALLOWED_EMITC_DIRECTIVES:
            return ParsedCUnit(
                unit_name, src_sha, True, f"disallowed_preprocessor_directive:{s[:50]}", (), (), PARSER_VERSION
            )

    unwrapped = _strip_emitc_cplusplus_wrapper(stripped)
    if unwrapped is None:
        return ParsedCUnit(unit_name, src_sha, True, "malformed_cplusplus_extern_guard", (), (), PARSER_VERSION)

    masked = _mask_c_literals(unwrapped)
    depths = _compute_brace_depths(masked)
    if depths is None:
        return ParsedCUnit(unit_name, src_sha, True, "unbalanced_braces_in_tu", (), (), PARSER_VERSION)

    for pat, reason in _FORBIDDEN_TU_PATTERNS:
        if pat.search(masked):
            return ParsedCUnit(unit_name, src_sha, True, reason, (), (), PARSER_VERSION)

    # Reject any file-scope function definition shadowing a whitelisted Lean runtime primitive.
    for m in _TOP_LEVEL_FN_DEF_RE.finditer(masked):
        if depths[m.end() - 1] != 0:
            continue
        fname = m.group(1)
        if fname in RESERVED_RUNTIME_PRIMITIVE_FNS:
            return ParsedCUnit(
                unit_name, src_sha, True, f"shadowed_runtime_primitive:{fname}", (), (), PARSER_VERSION
            )

    # File-scope private zero guards ONLY (brace depth 0 on literal-masked text, exactly 3 refs).
    private_zero_guards: Set[str] = set()
    for m in re.finditer(
        r"^\s*static\s+(?:bool|uint8_t)\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(?:false|0)\s*;\s*$",
        masked,
        re.M,
    ):
        if depths[m.start()] != 0:
            continue
        gname = m.group(1)
        if len(re.findall(rf"\b{re.escape(gname)}\b", masked)) == 3:
            private_zero_guards.add(gname)

    # Collect TU-local file-scope global definitions (excluding `extern`)
    local_globals: Set[str] = set()
    static_const_globals: Set[str] = set()
    static_const_strings: Set[str] = set()
    static_once_cells: Set[str] = set()
    for m in _LOCAL_GLOBAL_DEF_RE.finditer(masked):
        if depths[m.start()] == 0:
            local_globals.add(m.group(1))
    for m in re.finditer(
        r"^(LEAN_EXPORT|static)\s+(const\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*(?:\*\s*)?([A-Za-z_][A-Za-z0-9_]*)\s*(?:=|;)",
        masked,
        re.M,
    ):
        if depths[m.start()] != 0:
            continue
        storage, const_kw, ty_name, gname = m.groups()
        local_globals.add(gname)
        if storage == "static" and const_kw is not None:
            static_const_globals.add(gname)
            if ty_name == "lean_string_object":
                static_const_strings.add(gname)
        if storage == "static" and ty_name == "lean_once_cell_t":
            static_once_cells.add(gname)

    tu_globals = _TuGlobalInfo(
        local_globals=local_globals,
        static_const_globals=static_const_globals,
        static_const_strings=static_const_strings,
        static_once_cells=static_once_cells,
    )

    # Collect file-scope `static ... _init_*(void){...}` bodies; reject duplicates!
    helper_bodies: Dict[str, str] = {}
    for m in _STATIC_INIT_FN_HDR_RE.finditer(masked):
        if depths[m.end() - 1] != 0:
            continue
        fn_name = m.group(1)
        if fn_name in helper_bodies:
            return ParsedCUnit(
                unit_name, src_sha, True, f"duplicate_init_helper_def:{fn_name}", (), tuple(sorted(local_globals)), PARSER_VERSION
            )
        brace_idx = m.end() - 1
        extracted = _extract_balanced_braces(unwrapped, brace_idx)
        if extracted is None:
            return ParsedCUnit(
                unit_name, src_sha, True, f"unbalanced_helper_braces:{fn_name}", (), tuple(sorted(local_globals)), PARSER_VERSION
            )
        helper_bodies[fn_name] = extracted[0]

    verified_helpers: Dict[str, Tuple[bool, str, Tuple[str, ...]]] = {}
    inits: List[InitDesc] = []
    seen_syms: Set[str] = set()
    for m in _INIT_FN_HDR_RE.finditer(masked):
        if depths[m.end() - 1] != 0:
            continue
        sym, arg_name = m.group(1), m.group(2)
        if sym in seen_syms:
            return ParsedCUnit(
                unit_name, src_sha, True, f"duplicate_init_def_in_tu:{sym}", (), tuple(sorted(local_globals)), PARSER_VERSION
            )
        seen_syms.add(sym)
        brace_idx = m.end() - 1
        extracted = _extract_balanced_braces(unwrapped, brace_idx)
        if extracted is None:
            return ParsedCUnit(
                unit_name, src_sha, True, f"unbalanced_braces:{sym}", (), tuple(sorted(local_globals)), PARSER_VERSION
            )
        desc = _parse_single_init_fn(
            sym, arg_name, extracted[0], tu_globals, helper_bodies, src_sha, verified_helpers
        )
        if desc.local_effect.kind != LocalEffectKind.EFFECTFUL_OR_UNKNOWN and desc.guard_var not in private_zero_guards:
            desc = replace(desc, local_effect=LocalEffect(
                LocalEffectKind.EFFECTFUL_OR_UNKNOWN, (), "guard_not_private_zero_isolated"))
        inits.append(desc)

    return ParsedCUnit(
        unit_name=unit_name,
        source_sha256=src_sha,
        has_forbidden_ctor_or_asm=False,
        forbidden_reason="",
        inits=tuple(inits),
        defined_local_globals=tuple(sorted(local_globals)),
        parser_version=PARSER_VERSION,
    )


# ---------------------------------------------------------------------------
# 2. Conservative Linker-Extraction Model, Verified Bridge & VD-NFIE Planner
# ---------------------------------------------------------------------------

def build_verified_obj_evidence(
    c_text: str,
    unit_name: str,
    obj_sha256: Optional[str] = None,
    compile_recipe_sha256: Optional[str] = None,
    lean_header_sha256: Optional[str] = None,
    section_audit_verified: bool = True,
    has_init_array: bool = False,
    c_mode_verified: bool = True,
) -> Tuple[str, ParsedCUnit, CompileReceiptBinding]:
    """Prototype test-harness helper that parses `c_text` and builds a matching
    `(obj_sha256, ParsedCUnit, CompileReceiptBinding)` tuple.
    PROTOTYPE ONLY: in production CLI execution, `obj_sha256`, `compile_recipe_sha256`,
    `lean_header_sha256`, and `section_audit_verified` MUST be computed from actual
    on-disk `.o`/`.a`/depfile/section-audit outputs, never synthesized in Python."""
    pu = parse_generated_c_unit(c_text, unit_name)
    o_sha = obj_sha256 if obj_sha256 is not None else sha256_text(f"proto-obj:{unit_name}:{pu.source_sha256}")
    r_sha = compile_recipe_sha256 if compile_recipe_sha256 is not None else sha256_text("proto-c11-clean-env-recipe")
    h_sha = lean_header_sha256 if lean_header_sha256 is not None else sha256_text("proto-pinned-lean-4.35-lean.h")
    receipt = CompileReceiptBinding(
        obj_sha256=o_sha,
        c_sha256=pu.source_sha256,
        parser_version=pu.parser_version,
        compile_recipe_sha256=r_sha,
        lean_header_sha256=h_sha,
        section_audit_verified=section_audit_verified,
        has_init_array=has_init_array,
        c_mode_verified=c_mode_verified,
    )
    return o_sha, pu, receipt


def collect_symbol_providers(
    objs: Sequence[ObjRecord],
) -> Tuple[Dict[str, List[Tuple[str, str, SymBinding]]], Dict[str, List[str]]]:
    """Collect all providers of every defined symbol in exact numeric link order.
    Returns:
      - `sym_providers`: `sym -> [(obj_id, tag, SymBinding), ...]` in link order
      - `archive_init_providers`: `init_sym -> [archive_obj_id, ...]` in link order
    Unlike a naive strong-over-weak pre-BFS map, preserving the full ordered provider
    list allows `decide_init_treeshake` to detect demand-dependent Weak-before-Strong,
    Common-vs-Strong, and duplicate archive-provider ambiguities and fall back
    conservatively rather than fabricating universal linker behavior."""
    ordered = sorted(objs, key=lambda o: o.link_key.sort_key())
    sym_providers: Dict[str, List[Tuple[str, str, SymBinding]]] = {}
    archive_init_providers: Dict[str, List[str]] = {}
    for o in ordered:
        oid = o.link_key.key_id()
        for sd in o.defs:
            binding = sd.effective_binding
            sym_providers.setdefault(sd.name, []).append((oid, o.link_key.tag, binding))
            if o.link_key.tag != "app" and is_mod_init_sym(sd.name):
                archive_init_providers.setdefault(sd.name, []).append(oid)
    return sym_providers, archive_init_providers


def resolve_symbol_owners(
    objs: Sequence[ObjRecord],
) -> Tuple[Dict[str, str], Dict[str, List[str]]]:
    """Conservative link-order provider model (NOT universal linker proof):
    - Orders inputs by explicit `link_pos` (when supplied) or distinct numeric
      `(group_rank, archive_idx, member_idx, member_name)`.
    - Among unconditionally loaded `app` objects: Strong beats Weak.
    - Across static archive members: returns the FIRST member in link order (reflecting
      left-to-right demand satisfaction where an earlier Weak member is extracted before
      a later Strong member is ever visited); `decide_init_treeshake` separately detects
      multi-provider archive ambiguity and falls back conservatively to the reference."""
    sym_providers, archive_init_providers = collect_symbol_providers(objs)
    sym_owner: Dict[str, str] = {}
    for sym, provs in sym_providers.items():
        app_provs = [(oid, b) for oid, tag, b in provs if tag == "app"]
        if app_provs:
            strong_app = [oid for oid, b in app_provs if b == SymBinding.STRONG]
            sym_owner[sym] = strong_app[0] if strong_app else app_provs[0][0]
        else:
            # First archive member in link order satisfies demand first in ld/lld/wasm-ld/ld64.
            sym_owner[sym] = provs[0][0]
    return sym_owner, archive_init_providers


def _cross_check_object_descriptors(
    obj: ObjRecord,
    live_undefs: Set[str],
) -> Tuple[bool, Dict[str, InitDesc], str]:
    """Executed bridge verification: NEVER trust a hand-authored inert flag or
    unverified `ParsedCUnit`! Verifies:
      1. Section audit (`!has_init_array` and `receipt.section_audit_verified`).
      2. Cryptographic receipt binding (`obj_sha256`, `c_sha256`, `parser_version`,
         `compile_recipe_sha256`, `lean_header_sha256`, `c_mode_verified`).
      3. Exact 1:1 `nm` init-def bijection AND exact 1:1 `nm` init-undef bijection.
      4. Absence of unexpected `lean_initialize` in `nm_undefs`.
      5. Dead-isolation of all `PURE_LOCAL_CONSTS` written/once-mutated globals."""
    if obj.has_init_array:
        return False, {}, "object_has_init_array_or_ctor_section"
    if obj.lto_bitcode:
        return False, {}, "unsupported_lto_bitcode_bridge"
    pu = obj.parsed_unit
    if pu is None:
        return False, {}, "missing_semantic_descriptor"
    if pu.has_forbidden_ctor_or_asm:
        return False, {}, f"forbidden_tu_construct:{pu.forbidden_reason}"
    if pu.parser_version != PARSER_VERSION:
        return False, {}, f"parser_version_mismatch:{pu.parser_version}!={PARSER_VERSION}"
    if not is_valid_sha256(pu.source_sha256):
        return False, {}, "invalid_parsed_unit_source_sha256"

    receipt = obj.compile_receipt
    if receipt is None:
        return False, {}, "missing_compile_receipt_binding"
    if not is_valid_sha256(obj.obj_sha256):
        return False, {}, "missing_or_invalid_obj_sha256"
    if receipt.obj_sha256 != obj.obj_sha256:
        return False, {}, f"compile_receipt_obj_sha_mismatch:{receipt.obj_sha256}!={obj.obj_sha256}"
    if receipt.c_sha256 != pu.source_sha256:
        return False, {}, f"compile_receipt_c_sha_mismatch:{receipt.c_sha256}!={pu.source_sha256}"
    if receipt.parser_version != PARSER_VERSION:
        return False, {}, f"compile_receipt_parser_version_mismatch:{receipt.parser_version}"
    if not is_valid_sha256(receipt.compile_recipe_sha256):
        return False, {}, "invalid_compile_recipe_sha256"
    if not is_valid_sha256(receipt.lean_header_sha256):
        return False, {}, "invalid_lean_header_sha256"
    if not receipt.section_audit_verified or receipt.has_init_array:
        return False, {}, "section_audit_unverified_or_has_init_array"
    if not receipt.c_mode_verified:
        return False, {}, "compiler_c_mode_unverified"

    nm_init_defs = {sd.name for sd in obj.defs if is_mod_init_sym(sd.name)}
    desc_map: Dict[str, InitDesc] = {}
    for d in pu.inits:
        if d.sym in desc_map:
            return False, {}, f"duplicate_init_desc_in_parsed_unit:{d.sym}"
        if d.source_sha256 != pu.source_sha256:
            return False, {}, f"init_desc_source_sha_mismatch:{d.sym}"
        desc_map[d.sym] = d
    if set(desc_map.keys()) != nm_init_defs:
        return (
            False,
            {},
            f"nm_desc_init_bijection_mismatch:nm={sorted(nm_init_defs)}:desc={sorted(desc_map.keys())}",
        )

    nm_all_defs = {sd.name for sd in obj.defs}
    nm_non_init_defs = {n for n in nm_all_defs if not is_mod_init_sym(n)}
    # If any live object holds a strong OR weak undefined reference to any non-init symbol
    # defined by this object, pruning it would change link-time symbol resolution (e.g.,
    # flipping a weak undef from non-NULL in the reference link to NULL when pruned).
    live_ref_defs = nm_non_init_defs & live_undefs
    if live_ref_defs:
        return False, {}, f"defined_symbol_referenced_by_live_or_weak:{sorted(live_ref_defs)[0]}"

    nm_undefs = set(obj.undefs) | set(obj.weak_undefs)
    parsed_ext_init_calls: Set[str] = set()
    any_full_lean = False
    for d in pu.inits:
        if not is_valid_c_ident(d.sym):
            return False, {}, f"invalid_c_ident:{d.sym}"
        if d.bootstrap == BootstrapKind.FULL_LEAN:
            any_full_lean = True
        for c in d.calls:
            if not is_valid_c_ident(c):
                return False, {}, f"invalid_callee_c_ident:{c}"
            # Every parsed callee must be either defined in the same object or in its nm undefs
            if c not in nm_undefs and c not in nm_all_defs:
                return False, {}, f"parsed_call_absent_from_nm:{d.sym}->{c}"
            if c not in nm_all_defs:
                parsed_ext_init_calls.add(c)
        if d.local_effect.kind == LocalEffectKind.PURE_LOCAL_CONSTS:
            for g in d.local_effect.local_globals:
                if g in live_undefs:
                    return False, {}, f"local_const_referenced_by_live:{g}"
                if g in nm_undefs:
                    return False, {}, f"local_const_is_nm_undef:{g}"

    # Reverse bijection: every `nm` initializer undef must be accounted for in parsed `InitDesc.calls`
    # whenever the parsed unit claims purity. If an initializer already failed closed as
    # `EFFECTFUL_OR_UNKNOWN`, parsing may have aborted early; promote the object live as effectful
    # rather than misreporting a legitimate opaque C unit as a `descriptor_nm_mismatch`.
    effectful_descs = [d for d in pu.inits if d.local_effect.kind == LocalEffectKind.EFFECTFUL_OR_UNKNOWN]
    nm_init_undefs = {u for u in nm_undefs if is_mod_init_sym(u)}
    extra_nm_inits = nm_init_undefs - parsed_ext_init_calls
    if extra_nm_inits:
        if effectful_descs:
            return False, {}, f"effectful_or_unknown:{effectful_descs[0].local_effect.reason}"
        return False, {}, f"nm_extra_init_undefs_unparsed:{sorted(extra_nm_inits)}"

    if "lean_initialize" in nm_undefs and not any_full_lean:
        if effectful_descs:
            return False, {}, f"effectful_or_unknown:{effectful_descs[0].local_effect.reason}"
        return False, {}, "nm_unexpected_full_lean_bootstrap"

    return True, desc_map, "ok"


def decide_init_treeshake(
    objs: Sequence[ObjRecord],
    manual_disable: bool = False,
) -> InitTreeshakeDecision:
    """Executable prototype admission/planning decision (VD-NFIE/2), not production CLI code.
    Returns:
      - `REJECTED` on malformed graph/identifiers.
      - `FALLBACK_REFERENCE` whenever pruning is manually disabled, required semantic
        or compile-receipt evidence is missing/invalid, ambiguous duplicate archive
        init OR reachable non-init providers exist (e.g., Weak-before-Strong / Common),
        LTO bitcode lacks a verified bridge, or zero verifiable dead inert objects can
        be pruned.
      - `ADMITTED_PRUNED` ONLY with verified non-flattening order-preserving stubs.
    """
    if manual_disable:
        return InitTreeshakeDecision(
            kind=DecisionKind.FALLBACK_REFERENCE,
            reason_code="manual_disable_env",
            detail="LAKEPORT_NO_INIT_TREESHAKE=1 selected compiled Lean reference",
        )

    # 1. Structural & identifier validation
    obj_by_id: Dict[str, ObjRecord] = {}
    for o in objs:
        oid = o.link_key.key_id()
        if oid in obj_by_id:
            return InitTreeshakeDecision(
                kind=DecisionKind.REJECTED,
                reason_code="duplicate_object_key",
                detail=f"duplicate object key '{oid}'",
            )
        if o.link_key.tag not in GROUP_RANK:
            return InitTreeshakeDecision(
                kind=DecisionKind.REJECTED,
                reason_code="invalid_object_tag",
                detail=f"unknown tag '{o.link_key.tag}'",
            )
        for sd in o.defs:
            if is_mod_init_sym(sd.name) and not is_valid_c_ident(sd.name):
                return InitTreeshakeDecision(
                    kind=DecisionKind.REJECTED,
                    reason_code="invalid_init_c_ident",
                    detail=f"invalid initializer C identifier '{sd.name}'",
                )
        obj_by_id[oid] = o

    # 2. Collect ordered symbol providers (never fabricates universal strong-over-weak!)
    sym_providers, archive_init_providers = collect_symbol_providers(objs)
    sym_owner, _ = resolve_symbol_owners(objs)

    # Check ambiguous duplicate archive initializer providers
    for isym, providers in sorted(archive_init_providers.items()):
        if len(providers) > 1:
            return InitTreeshakeDecision(
                kind=DecisionKind.FALLBACK_REFERENCE,
                reason_code="ambiguous_duplicate_init_provider",
                detail=f"initializer '{isym}' defined by multiple archive members: {providers}",
            )

    # 3. Initial non-initializer liveness BFS from `app` and any `--whole-archive` members.
    #    Only STRONG undefs (`obj.undefs`) trigger archive extraction (weak undefs `w` do not);
    #    COMMON defs (`C`) in live objects also check for STRONG archive overrides.
    live_objs: Set[str] = set()
    queue: List[str] = []
    for o in sorted(objs, key=lambda x: x.link_key.sort_key()):
        if o.link_key.tag == "app" or o.whole_archive:
            oid = o.link_key.key_id()
            if oid not in live_objs:
                live_objs.add(oid)
                queue.append(oid)

    ambiguous_non_init_detail: Optional[str] = None

    def drain_non_init_bfs() -> Optional[str]:
        head = 0
        while head < len(queue):
            cur = queue[head]
            head += 1
            cur_obj = obj_by_id[cur]
            # Demand sources: strong undefs (`U`) plus COMMON defs (`C`, which in ELF ld/lld
            # can trigger archive extraction of a strong initialized definition).
            demanded: List[Tuple[str, bool]] = [(u, False) for u in cur_obj.undefs if not is_mod_init_sym(u)]
            for sd in cur_obj.defs:
                if sd.effective_binding == SymBinding.COMMON and not is_mod_init_sym(sd.name):
                    demanded.append((sd.name, True))
            for sym, from_common in demanded:
                provs = sym_providers.get(sym, ())
                if not provs:
                    continue
                # If a live app object already provides a STRONG definition, no archive extraction occurs.
                if not from_common and any(
                    tag == "app" and b == SymBinding.STRONG for _oid, tag, b in provs
                ):
                    continue
                arch_provs = [(oid, b) for oid, tag, b in provs if tag != "app"]
                if from_common:
                    # Only STRONG archive definitions can override a COMMON symbol during extraction.
                    arch_provs = [(oid, b) for oid, b in arch_provs if b == SymBinding.STRONG]
                if not arch_provs:
                    continue
                if len(arch_provs) > 1:
                    # Multiple archive providers for a reachable non-init symbol (e.g., earlier Weak
                    # vs later Strong, or duplicate Strong across archives): exact extraction depends
                    # on target linker pass order / --start-group / demand graph -> refuse conservatively!
                    prov_desc = [f"{oid}({b.value})" for oid, b in arch_provs]
                    return f"symbol '{sym}' has multiple archive providers: {prov_desc}"
                owner_oid = arch_provs[0][0]
                if owner_oid not in live_objs:
                    live_objs.add(owner_oid)
                    queue.append(owner_oid)
        return None

    ambiguous_non_init_detail = drain_non_init_bfs()
    if ambiguous_non_init_detail is not None:
        return InitTreeshakeDecision(
            kind=DecisionKind.FALLBACK_REFERENCE,
            reason_code="ambiguous_non_init_provider",
            detail=ambiguous_non_init_detail,
            live_objs=tuple(sorted(live_objs)),
        )

    # 4. Fixed-point verification + promotion of effectful / unverified / missing-descriptor
    #    objects reachable via initializer chains from live objects!
    promoted_effectful: Set[str] = set()
    verified_descs: Dict[str, InitDesc] = {}
    verified_obj_ids: Set[str] = set()
    obj_failure_reasons: Dict[str, str] = {}

    changed = True
    while changed:
        changed = False
        verified_descs = {}
        verified_obj_ids = set()
        live_undefs: Set[str] = set()
        for oid in live_objs:
            live_undefs.update(obj_by_id[oid].undefs)
            live_undefs.update(obj_by_id[oid].weak_undefs)

        init_worklist: List[str] = []
        seen_inits: Set[str] = set()
        for oid in sorted(live_objs):
            for u in obj_by_id[oid].undefs:
                if is_mod_init_sym(u) and u not in seen_inits:
                    seen_inits.add(u)
                    init_worklist.append(u)

        idx = 0
        while idx < len(init_worklist):
            isym = init_worklist[idx]
            idx += 1
            owner = sym_owner.get(isym)
            if owner is None:
                continue
            if owner in live_objs:
                for u in obj_by_id[owner].undefs:
                    if is_mod_init_sym(u) and u not in seen_inits:
                        seen_inits.add(u)
                        init_worklist.append(u)
                continue

            o = obj_by_id[owner]
            ok_chk, desc_map, chk_reason = _cross_check_object_descriptors(o, live_undefs)
            if not ok_chk:
                obj_failure_reasons[owner] = chk_reason
                live_objs.add(owner)
                promoted_effectful.add(owner)
                queue.append(owner)
                amb = drain_non_init_bfs()
                if amb is not None:
                    return InitTreeshakeDecision(
                        kind=DecisionKind.FALLBACK_REFERENCE,
                        reason_code="ambiguous_non_init_provider",
                        detail=amb,
                        live_objs=tuple(sorted(live_objs)),
                        promoted_effectful_objs=tuple(sorted(promoted_effectful)),
                    )
                changed = True
                break

            d = desc_map[isym]
            if d.local_effect.kind == LocalEffectKind.EFFECTFUL_OR_UNKNOWN or d.guard_var is None:
                obj_failure_reasons[owner] = d.local_effect.reason or "unguarded"
                live_objs.add(owner)
                promoted_effectful.add(owner)
                queue.append(owner)
                amb = drain_non_init_bfs()
                if amb is not None:
                    return InitTreeshakeDecision(
                        kind=DecisionKind.FALLBACK_REFERENCE,
                        reason_code="ambiguous_non_init_provider",
                        detail=amb,
                        live_objs=tuple(sorted(live_objs)),
                        promoted_effectful_objs=tuple(sorted(promoted_effectful)),
                    )
                changed = True
                break

            verified_descs[isym] = d
            verified_obj_ids.add(owner)
            for c in d.calls:
                if c not in seen_inits:
                    seen_inits.add(c)
                    init_worklist.append(c)

    dead_archive_objs = sorted(
        oid for oid, o in obj_by_id.items() if o.link_key.tag != "app" and oid not in live_objs
    )
    if not dead_archive_objs:
        reasons = sorted(set(obj_failure_reasons.values()))
        if reasons and all(r == "missing_semantic_descriptor" for r in reasons):
            return InitTreeshakeDecision(
                kind=DecisionKind.FALLBACK_REFERENCE,
                reason_code="missing_semantic_descriptor",
                detail="no verified C/IR initializer descriptors available; selected compiled Lean reference",
                live_objs=tuple(sorted(live_objs)),
                promoted_effectful_objs=tuple(sorted(promoted_effectful)),
            )
        if any(
            k in r
            for r in reasons
            for k in (
                "nm_desc_init_bijection_mismatch",
                "parsed_call_absent_from_nm",
                "nm_extra_init_undefs_unparsed",
                "nm_unexpected_full_lean_bootstrap",
            )
        ):
            return InitTreeshakeDecision(
                kind=DecisionKind.FALLBACK_REFERENCE,
                reason_code="descriptor_nm_mismatch",
                detail="; ".join(reasons),
                live_objs=tuple(sorted(live_objs)),
                promoted_effectful_objs=tuple(sorted(promoted_effectful)),
            )
        if any(
            k in r
            for r in reasons
            for k in (
                "missing_compile_receipt_binding",
                "missing_or_invalid_obj_sha256",
                "compile_receipt_",
                "section_audit_unverified",
                "compiler_c_mode_unverified",
                "invalid_parsed_unit_source_sha256",
                "invalid_compile_recipe_sha256",
                "invalid_lean_header_sha256",
                "parser_version_mismatch",
                "init_desc_source_sha_mismatch",
                "duplicate_init_desc_in_parsed_unit",
            )
        ):
            return InitTreeshakeDecision(
                kind=DecisionKind.FALLBACK_REFERENCE,
                reason_code="missing_or_unverified_compile_receipt",
                detail="; ".join(reasons),
                live_objs=tuple(sorted(live_objs)),
                promoted_effectful_objs=tuple(sorted(promoted_effectful)),
            )
        if any("unsupported_lto_bitcode_bridge" in r for r in reasons):
            return InitTreeshakeDecision(
                kind=DecisionKind.FALLBACK_REFERENCE,
                reason_code="unsupported_lto_bitcode_bridge",
                detail="; ".join(reasons),
                live_objs=tuple(sorted(live_objs)),
                promoted_effectful_objs=tuple(sorted(promoted_effectful)),
            )
        return InitTreeshakeDecision(
            kind=DecisionKind.FALLBACK_REFERENCE,
            reason_code="no_prunable_inert_init",
            detail="all reachable initializers are live or effectful/unverified: " + ("; ".join(reasons) or "none dead"),
            live_objs=tuple(sorted(live_objs)),
            promoted_effectful_objs=tuple(sorted(promoted_effectful)),
        )

    # 5. Live-defined initializer symbols MUST NEVER be stubbed (protects live-over-dead duplicates!)
    live_defined_inits: Set[str] = set()
    for oid in live_objs:
        for sd in obj_by_id[oid].defs:
            if is_mod_init_sym(sd.name):
                live_defined_inits.add(sd.name)

    # 6. Greatest fixed point for `is_transitively_inert` in O(|V| + |E|) via reverse BFS
    candidate_dead_inits: Set[str] = {
        sym for sym in verified_descs if sym not in live_defined_inits
    }
    rev_edges: Dict[str, List[str]] = {}
    non_inert: Set[str] = set()
    for sym in candidate_dead_inits:
        d = verified_descs[sym]
        for c in d.calls:
            rev_edges.setdefault(c, []).append(sym)
            if c not in candidate_dead_inits:
                non_inert.add(c)

    rev_q = list(non_inert)
    r_head = 0
    while r_head < len(rev_q):
        cur = rev_q[r_head]
        r_head += 1
        for caller in rev_edges.get(cur, ()):
            if caller not in non_inert:
                non_inert.add(caller)
                rev_q.append(caller)

    transitively_inert = sorted(candidate_dead_inits - non_inert)
    transitively_inert_set = set(transitively_inert)

    inert_needs_rt: Set[str] = {
        sym
        for sym in transitively_inert_set
        if verified_descs[sym].bootstrap == BootstrapKind.RUNTIME_MODULE
    }
    rt_q = list(inert_needs_rt)
    rt_head = 0
    while rt_head < len(rt_q):
        cur = rt_q[rt_head]
        rt_head += 1
        for caller in rev_edges.get(cur, ()):
            if caller in transitively_inert_set and caller not in inert_needs_rt:
                inert_needs_rt.add(caller)
                rt_q.append(caller)

    # 7. Emit non-flattening stubs for every reachable dead inert initializer
    needed_stubs: Set[str] = set()
    stub_work: List[str] = []
    for oid in sorted(live_objs):
        for u in obj_by_id[oid].undefs:
            if u in candidate_dead_inits and u not in needed_stubs:
                needed_stubs.add(u)
                stub_work.append(u)

    stubs_by_sym: Dict[str, StubEntry] = {}
    sw_head = 0
    while sw_head < len(stub_work):
        sym = stub_work[sw_head]
        sw_head += 1
        d = verified_descs[sym]
        if sym in transitively_inert_set:
            stubs_by_sym[sym] = StubEntry(
                sym=sym,
                guarded=True,
                calls=(),
                emit_runtime_bootstrap=(sym in inert_needs_rt),
                bootstrap_before_call_idx=0 if (sym in inert_needs_rt) else None,
                is_noop=True,
            )
            continue

        filtered_calls: List[str] = []
        emit_rt = d.bootstrap == BootstrapKind.RUNTIME_MODULE
        rt_idx: Optional[int] = 0 if emit_rt else None
        for c in d.calls:
            if c in transitively_inert_set:
                if c in inert_needs_rt and not emit_rt:
                    emit_rt = True
                    rt_idx = len(filtered_calls)
                continue
            filtered_calls.append(c)
            if c in candidate_dead_inits and c not in needed_stubs:
                needed_stubs.add(c)
                stub_work.append(c)

        stubs_by_sym[sym] = StubEntry(
            sym=sym,
            guarded=True,
            calls=tuple(filtered_calls),
            emit_runtime_bootstrap=emit_rt,
            bootstrap_before_call_idx=rt_idx,
            is_noop=(len(filtered_calls) == 0),
        )

    ordered_stubs = tuple(stubs_by_sym[k] for k in sorted(stubs_by_sym))
    if not ordered_stubs:
        return InitTreeshakeDecision(
            kind=DecisionKind.FALLBACK_REFERENCE,
            reason_code="no_reachable_dead_init_stubs",
            detail="no dead archive initializers referenced from live closure",
            live_objs=tuple(sorted(live_objs)),
            promoted_effectful_objs=tuple(sorted(promoted_effectful)),
        )

    c_source = emit_non_flattening_c_stubs(ordered_stubs, {s.sym for s in ordered_stubs})
    manifest_rows: List[str] = []
    for oid in sorted(verified_obj_ids):
        o = obj_by_id[oid]
        assert o.parsed_unit is not None and o.compile_receipt is not None
        r = o.compile_receipt
        manifest_rows.append(
            f"{oid}|obj={o.obj_sha256}|c={o.parsed_unit.source_sha256}|"
            f"recipe={r.compile_recipe_sha256}|hdr={r.lean_header_sha256}|pv={r.parser_version}"
        )
    return InitTreeshakeDecision(
        kind=DecisionKind.ADMITTED_PRUNED,
        reason_code="admitted_verified_inert_pruning",
        detail=f"pruned {len(dead_archive_objs)} dead inert objects, emitted {len(ordered_stubs)} verified stubs",
        live_objs=tuple(sorted(live_objs)),
        promoted_effectful_objs=tuple(sorted(promoted_effectful)),
        pruned_inert_objs=tuple(dead_archive_objs),
        transitively_inert_inits=tuple(transitively_inert),
        stubs=ordered_stubs,
        c_source=c_source,
        desc_manifest_sha256=sha256_text("\n".join(manifest_rows)),
    )


def decide_conservative_init_closure(objs: Sequence[ObjRecord]) -> Tuple[Tuple[str, ...], Tuple[str, ...]]:
    """Baseline comparison: conservative symbol-reference closure INCLUDING all initializer edges.
    Returns `(live_objs, unreferenced_objs)`. Never stubs any reachable initializer."""
    obj_by_id = {o.link_key.key_id(): o for o in objs}
    sym_owner, _ = resolve_symbol_owners(objs)
    live: Set[str] = {o.link_key.key_id() for o in objs if o.link_key.tag == "app" or o.whole_archive}
    q = sorted(live)
    head = 0
    while head < len(q):
        cur = q[head]
        head += 1
        for u in obj_by_id[cur].undefs:
            owner = sym_owner.get(u)
            if owner is not None and owner not in live:
                live.add(owner)
                q.append(owner)
    unreferenced = sorted(set(obj_by_id.keys()) - live)
    return tuple(sorted(live)), tuple(unreferenced)


def emit_non_flattening_c_stubs(
    stubs: Sequence[StubEntry],
    stubbed_syms: Optional[Set[str]] = None,
) -> str:
    """Emit C source for verified non-flattening order-preserving stubs."""
    defined_stubs = {st.sym for st in stubs}
    ext_decls: Set[str] = set()
    needs_rt_decl = False
    for st in stubs:
        if not st.guarded:
            raise ValueError(f"VD-NFIE emitter requires guarded stubs, got unguarded '{st.sym}'")
        idx = st.bootstrap_before_call_idx
        if st.emit_runtime_bootstrap:
            if type(idx) is not int or not 0 <= idx <= len(st.calls):
                raise ValueError("runtime bootstrap index must name a call boundary")
        elif idx is not None:
            raise ValueError("bootstrap index without runtime bootstrap")
        if st.emit_runtime_bootstrap:
            needs_rt_decl = True
        for c in st.calls:
            if c not in defined_stubs:
                ext_decls.add(c)

    lines: List[str] = [
        f"/* Generated by VD-NFIE prototype ({PLANNER_VERSION}); {PROTOTYPE_BANNER}. */",
        "#include <lean/lean.h>",
        "static inline lean_object* lp_ts_noop(uint8_t builtin) { (void)builtin; return lean_io_result_mk_ok(lean_box(0)); }",
    ]
    if needs_rt_decl:
        lines.append("void lean_initialize_runtime_module();")
    for ext in sorted(ext_decls):
        lines.append(f"lean_object* {ext}(uint8_t builtin);")
    # Forward-declare stubbed functions so cyclic guarded stubs compile cleanly
    for st in stubs:
        lines.append(f"lean_object* {st.sym}(uint8_t builtin);")

    for st in stubs:
        if st.is_noop and not st.emit_runtime_bootstrap:
            lines.append(f"lean_object* {st.sym}(uint8_t builtin) {{ return lp_ts_noop(builtin); }}")
        else:
            lines.append(f"static uint8_t _G_lpts_{st.sym} = 0;")
            lines.append(f"lean_object* {st.sym}(uint8_t builtin) {{")
            if st.calls:
                lines.append("  lean_object* res;")
            else:
                lines.append("  (void)builtin;")
            lines.append(f"  if (_G_lpts_{st.sym}) return lean_io_result_mk_ok(lean_box(0));")
            lines.append(f"  _G_lpts_{st.sym} = 1;")
            if st.emit_runtime_bootstrap and st.bootstrap_before_call_idx == 0:
                lines.append("  lean_initialize_runtime_module();")
            for c_idx, c in enumerate(st.calls):
                if st.emit_runtime_bootstrap and st.bootstrap_before_call_idx == c_idx and c_idx > 0:
                    lines.append("  lean_initialize_runtime_module();")
                lines.append(f"  res = {c}(builtin); if (lean_io_result_is_error(res)) return res; lean_dec_ref(res);")
            if st.emit_runtime_bootstrap and st.bootstrap_before_call_idx == len(st.calls) and st.calls:
                lines.append("  lean_initialize_runtime_module();")
            lines.append("  return lean_io_result_mk_ok(lean_box(0));")
            lines.append("}")
    return "\n".join(lines) + "\n"


# ---------------------------------------------------------------------------
# 3. Executable Pure-Python Operational Semantics (Trace-Equivalence Oracle)
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class SemanticInitNode:
    sym: str
    guarded: bool
    bootstrap: BootstrapKind
    calls: Tuple[str, ...]
    local_events: Tuple[str, ...] = ()
    error_code: Optional[int] = None  # If set, emits local_events then returns error(code)
    # Optional explicit ordered inline steps matching InitSemanticSpec.lean `InitStep`:
    # entries are ("runtime_bootstrap", ""), ("full_lean_bootstrap", ""), or ("call", sym).
    # When non-empty, supersedes `bootstrap` + `calls` with zero synthetic callee fuel overhead.
    steps: Tuple[Tuple[str, str], ...] = ()

    def effective_steps(self) -> Tuple[Tuple[str, str], ...]:
        if self.steps:
            return self.steps
        out: List[Tuple[str, str]] = []
        if self.bootstrap == BootstrapKind.RUNTIME_MODULE:
            out.append(("runtime_bootstrap", ""))
        elif self.bootstrap == BootstrapKind.FULL_LEAN:
            out.append(("full_lean_bootstrap", ""))
        for c in self.calls:
            out.append(("call", c))
        return tuple(out)


@dataclass
class ExecState:
    visited: Set[str] = field(default_factory=set)
    bootstrapped: bool = False
    trace: List[str] = field(default_factory=list)


def eval_init_sequence(
    program: Dict[str, SemanticInitNode],
    roots: Sequence[str],
    fuel: int = 1000,
    initial_state: Optional[ExecState] = None,
) -> Tuple[Tuple[str, ...], List[Optional[int]]]:
    """Execute a sequence of root initializer calls (preserving state across calls
    to test idempotence, partial failure + second call, and reentrancy).
    Returns `(trace, per_root_error_codes)` where `None` means `ok` and `-1` means out-of-fuel.
    NOTE: Pure Python operational model only; NOT C compiler or runtime proof."""
    st = ExecState(
        visited=set(initial_state.visited),
        bootstrapped=initial_state.bootstrapped,
        trace=list(initial_state.trace),
    ) if initial_state is not None else ExecState()
    results: List[Optional[int]] = []

    def eval_one(sym: str, rem_fuel: int) -> Optional[int]:
        if rem_fuel <= 0:
            st.trace.append(f"DIVERGE:{sym}")
            return -1
        node = program[sym]
        if node.guarded:
            if sym in st.visited:
                return None
            st.visited.add(sym)
        for step_kind, arg in node.effective_steps():
            if step_kind == "runtime_bootstrap":
                if not st.bootstrapped:
                    st.bootstrapped = True
                    st.trace.append("BOOTSTRAP:runtime_module")
            elif step_kind == "full_lean_bootstrap":
                st.trace.append("BOOTSTRAP:full_lean")
            elif step_kind == "call":
                err = eval_one(arg, rem_fuel - 1)
                if err is not None:
                    return err
            else:
                raise ValueError(f"unknown step kind '{step_kind}'")
        for ev in node.local_events:
            st.trace.append(ev)
        return node.error_code

    for r in roots:
        results.append(eval_one(r, fuel))
    return tuple(st.trace), results


def apply_decision_to_program(
    ref_program: Dict[str, SemanticInitNode],
    decision: InitTreeshakeDecision,
) -> Dict[str, SemanticInitNode]:
    """Build the post-link operational program implied by `decision`:
    - On `FALLBACK_REFERENCE` or `REJECTED`: returns `ref_program` unchanged (unpruned reference).
    - On `ADMITTED_PRUNED`: replaces ONLY the stubbed symbols with their exact inline-step
      stub nodes (matching InitSemanticSpec.lean with zero synthetic callee fuel overhead);
      every live / promoted-effectful symbol keeps its exact unmodified reference node.
    """
    if decision.kind != DecisionKind.ADMITTED_PRUNED:
        return dict(ref_program)
    out = dict(ref_program)
    for st in decision.stubs:
        steps: List[Tuple[str, str]] = []
        if st.emit_runtime_bootstrap and st.bootstrap_before_call_idx == 0:
            steps.append(("runtime_bootstrap", ""))
        for c_idx, c in enumerate(st.calls):
            if st.emit_runtime_bootstrap and st.bootstrap_before_call_idx == c_idx and c_idx > 0:
                steps.append(("runtime_bootstrap", ""))
            steps.append(("call", c))
        if st.emit_runtime_bootstrap and st.bootstrap_before_call_idx == len(st.calls) and st.calls:
            steps.append(("runtime_bootstrap", ""))
        out[st.sym] = SemanticInitNode(
            sym=st.sym,
            guarded=st.guarded,
            bootstrap=BootstrapKind.NONE,
            calls=st.calls,
            steps=tuple(steps),
        )
    return out
