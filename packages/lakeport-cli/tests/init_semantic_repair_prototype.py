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
PARSER_VERSION = "lean435-init-c-parser/2"
PLANNER_VERSION = "vd-nfie/1"
DESC_SCHEMA_V1 = "lakeport-init-desc/1"
SYMGRAPH_SCHEMA_V4 = "lakeport-symgraph/4"
STUB_SCHEMA_V3 = "lakeport-init-stub/3"

GROUP_RANK: Dict[str, int] = {
    "app": 0,
    "closure": 1,
    "fw": 1,
    "Std": 2,
    "Init": 3,
    "leanrt": 4,
}

C_IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
INIT_PREFIXES: Tuple[Tuple[str, str], ...] = (
    ("runtime_initialize_", "runtime"),
    ("meta_initialize_", "meta"),
    ("builtin_initialize_", "builtin"),
    ("initialize_", "all"),
)

# Strictly whitelisted pure Lean 4.35 C runtime constant-construction helpers
# allowed inside local `_init_*` bodies of `pureLocalConsts` initializers.
# Everything outside this explicit whitelist classifies the initializer as
# `effectful_or_unknown` (never inert).
PURE_RUNTIME_UNARY_INT_FNS = frozenset({
    "lean_box",
    "lean_unsigned_to_nat",
    "lean_mk_empty_array_with_capacity",
})
PURE_RUNTIME_UNARY_VAR_FNS = frozenset({
    "lean_box_uint32",
    "lean_box_uint64",
    "lean_box_usize",
    "lean_box_float",
    "lean_box_float32",
    "lean_nat_to_int",
    "lean_string_length",
})
PURE_RUNTIME_CTOR_SET_FNS = frozenset({
    "lean_ctor_set",
    "lean_ctor_set_uint8",
    "lean_ctor_set_uint16",
    "lean_ctor_set_uint32",
    "lean_ctor_set_uint64",
    "lean_ctor_set_usize",
    "lean_ctor_set_float",
    "lean_ctor_set_float32",
})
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


@dataclass(frozen=True)
class ObjLinkKey:
    tag: str
    archive_idx: int
    member_idx: int
    member_name: str

    def sort_key(self) -> Tuple[int, int, int, str]:
        return (GROUP_RANK.get(self.tag, 99), self.archive_idx, self.member_idx, self.member_name)

    def key_id(self) -> str:
        return f"{self.tag}@{self.archive_idx}#{self.member_idx}:{self.member_name}"


@dataclass(frozen=True)
class SymDef:
    name: str
    strong: bool = True  # True for T/D/B/R/S/G/A/C, False for W/V


@dataclass(frozen=True)
class ObjRecord:
    link_key: ObjLinkKey
    defs: Tuple[SymDef, ...]
    undefs: Tuple[str, ...]
    has_init_array: bool = False
    obj_sha256: str = ""
    # Optional verified descriptor payload parsed from the exact C source bound to this object.
    # NEVER trusts any hand-authored "inert" boolean.
    parsed_unit: Optional[ParsedCUnit] = None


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
# 1. Strict Deterministic Lean 4.35 Generated-C Recognizer
# ---------------------------------------------------------------------------

_FORBIDDEN_TU_PATTERNS: Tuple[Tuple[re.Pattern[str], str], ...] = (
    (re.compile(r"\b__attribute__\s*\(\("), "gnu_attribute_disallowed"),
    (re.compile(r"#\s*pragma\s+init"), "pragma_init_disallowed"),
    (re.compile(r"\b__asm__?\b"), "inline_asm_disallowed"),
    (re.compile(r"\.init_array\b|\.ctors\b|__mod_init_func\b"), "init_section_disallowed"),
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


def _strip_c_comments_strict(text: str) -> Optional[str]:
    """Strip /* ... */ and // ... comments while preserving string literals.
    Returns None on unterminated block comment."""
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
    return "".join(out)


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


def _verify_pure_init_helper(
    fn_name: str,
    helper_bodies: Dict[str, str],
    local_globals: Set[str],
    visiting: Set[str],
    verified: Dict[str, Tuple[bool, str]],
) -> Tuple[bool, str]:
    """Positively verify a static `_init_*(void)` body belongs to the strict
    terminating pure-constant C fragment emitted by Lean 4.35 EmitC.lean."""
    if fn_name in verified:
        return verified[fn_name]
    if fn_name in visiting:
        return False, f"recursive_init_helper:{fn_name}"
    body = helper_bodies.get(fn_name)
    if body is None:
        return False, f"missing_local_init_helper:{fn_name}"

    visiting.add(fn_name)
    local_vars: Set[str] = set()
    saw_return = False

    # Tokenize into lines / semicolon-terminated statements
    raw_lines = [ln.strip() for ln in body.splitlines() if ln.strip()]
    idx = 0
    while idx < len(raw_lines):
        ln = raw_lines[idx]
        idx += 1
        if saw_return:
            if ln == "}":
                continue
            visiting.remove(fn_name)
            res = (False, f"trailing_stmt_after_return:{fn_name}:{ln[:40]}")
            verified[fn_name] = res
            return res

        if ln in ("_start:", "{", "}"):
            continue

        # Local variable declarations (one or more per line, as Lean EmitC emits)
        if _parse_var_decl_line(ln, local_vars):
            continue

        # Return local variable
        m_ret = re.match(r"^return\s+([A-Za-z_][A-Za-z0-9_]*)\s*;$", ln)
        if m_ret and m_ret.group(1) in local_vars:
            saw_return = True
            continue

        # Constructor field setter on local variable: lean_ctor_set*(v, idx, val);
        m_cset = re.match(
            r"^(lean_ctor_set(?:_uint8|_uint16|_uint32|_uint64|_usize|_float|_float32)?)\s*"
            r"\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*,\s*([0-9]+u?)\s*,\s*([A-Za-z_][A-Za-z0-9_]*|[0-9]+u?)\s*\)\s*;$",
            ln,
        )
        if m_cset:
            cset_fn, obj_v, _slot, val_v = m_cset.groups()
            if cset_fn in PURE_RUNTIME_CTOR_SET_FNS and obj_v in local_vars:
                if val_v in local_vars or re.match(r"^[0-9]+u?$", val_v):
                    continue

        # Assignment to a declared local variable ONLY (never to a global!)
        m_asg = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+);$", ln)
        if not m_asg:
            visiting.remove(fn_name)
            res = (False, f"unrecognized_init_helper_stmt:{fn_name}:{ln[:50]}")
            verified[fn_name] = res
            return res

        lhs, rhs = m_asg.group(1), m_asg.group(2).strip()
        if lhs not in local_vars:
            visiting.remove(fn_name)
            res = (False, f"non_local_store_in_init_helper:{fn_name}:{lhs}")
            verified[fn_name] = res
            return res

        ok_rhs, rhs_reason = _verify_pure_rhs(
            rhs, local_vars, local_globals, helper_bodies, visiting, verified
        )
        if not ok_rhs:
            visiting.remove(fn_name)
            res = (False, f"impure_rhs_in_{fn_name}:{rhs_reason}")
            verified[fn_name] = res
            return res

    visiting.remove(fn_name)
    if not saw_return:
        res = (False, f"missing_return_in_init_helper:{fn_name}")
        verified[fn_name] = res
        return res
    res = (True, "ok")
    verified[fn_name] = res
    return res


def _parse_var_decl_line(ln: str, local_vars: Set[str]) -> bool:
    parts = [p.strip() for p in ln.split(";") if p.strip()]
    if not parts or not ln.endswith(";"):
        return False
    parsed: List[str] = []
    for p in parts:
        m = re.match(
            r"^(?:lean_object\s*\*|uint8_t|uint16_t|uint32_t|uint64_t|size_t|double|float)\s+"
            r"([A-Za-z_][A-Za-z0-9_]*)$",
            p,
        )
        if not m:
            return False
        parsed.append(m.group(1))
    local_vars.update(parsed)
    return True


def _verify_pure_rhs(
    rhs: str,
    local_vars: Set[str],
    local_globals: Set[str],
    helper_bodies: Dict[str, str],
    visiting: Set[str],
    verified: Dict[str, Tuple[bool, str]],
) -> Tuple[bool, str]:
    # Scalar literal (integer or hex or float literal)
    if re.match(r"^(?:0x[0-9a-fA-F]+|[0-9]+(?:\.[0-9]+)?)[uUlLfF]*$", rhs):
        return True, "ok"
    # Local variable or TU-local static/const global read
    if rhs in local_vars or rhs in local_globals:
        return True, "ok"
    # Cast of TU-local closed term pointer: ((lean_object*)(l_...))
    m_cast = re.match(r"^\(\(lean_object\s*\*\)\(([A-Za-z_][A-Za-z0-9_]*)\)\)$", rhs)
    if m_cast and m_cast.group(1) in local_globals:
        return True, "ok"
    # Whitelisted unary integer runtime helper: lean_box(0), lean_unsigned_to_nat(2u)
    m_u_int = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\(\s*([0-9]+u?)\s*\)$", rhs)
    if m_u_int and m_u_int.group(1) in PURE_RUNTIME_UNARY_INT_FNS:
        return True, "ok"
    # Whitelisted unary var runtime helper: lean_box_uint32(v), lean_nat_to_int(v), lean_string_length(v)
    m_u_var = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)$", rhs)
    if m_u_var and m_u_var.group(1) in PURE_RUNTIME_UNARY_VAR_FNS and m_u_var.group(2) in local_vars:
        return True, "ok"
    # lean_alloc_ctor(tag, num_objs, scalar_sz)
    m_ctor = re.match(r"^lean_alloc_ctor\(\s*[0-9]+u?\s*,\s*[0-9]+u?\s*,\s*[0-9]+u?\s*\)$", rhs)
    if m_ctor:
        return True, "ok"
    # lean_array_push(v_arr, v_elem)
    m_apush = re.match(
        r"^lean_array_push\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*,\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)$",
        rhs,
    )
    if m_apush and m_apush.group(1) in local_vars and m_apush.group(2) in local_vars:
        return True, "ok"
    # lean_obj_once(&local_g, &local_g_once, _init_local)
    m_once = re.match(
        r"^lean_(?:obj|uint8|uint16|uint32|uint64|usize|float|float32)_once\(\s*"
        r"&([A-Za-z_][A-Za-z0-9_]*)\s*,\s*&([A-Za-z_][A-Za-z0-9_]*)\s*,\s*"
        r"(_init_[A-Za-z0-9_]+)\s*\)$",
        rhs,
    )
    if m_once:
        g_val, _g_once, callee_init = m_once.groups()
        if g_val not in local_globals:
            return False, f"lean_obj_once_non_local_global:{g_val}"
        return _verify_pure_init_helper(callee_init, helper_bodies, local_globals, visiting, verified)
    return False, f"unrecognized_rhs:{rhs[:50]}"


def _parse_single_init_fn(
    sym: str,
    arg_name: str,
    body: str,
    local_globals: Set[str],
    helper_bodies: Dict[str, str],
    source_sha256: str,
    verified_helpers: Dict[str, Tuple[bool, str]],
) -> InitDesc:
    phase = init_phase_of_symbol(sym) or "all"
    # Normalize statement list strictly line-by-line (Lean EmitC emits 1 stmt per line;
    # also handle compact single-line C statements by splitting on ';' ONLY outside parens
    # when checking, rejecting unexpected syntax!).
    lines = [ln.strip() for ln in body.splitlines() if ln.strip()]

    idx = 0
    guard_var: Optional[str] = None
    bootstrap = BootstrapKind.NONE
    calls: List[str] = []
    local_const_writes: List[str] = []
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
        #   res = <callee>(<arg>);
        #   if (lean_io_result_is_error(res)) return res;
        #   lean_dec_ref(res);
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
        #   res = <fn>();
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
            if gvar not in local_globals:
                return effectful(f"external_global_store:{gvar}")
            ok_h, h_reason = _verify_pure_init_helper(
                init_fn, helper_bodies, local_globals, set(), verified_helpers
            )
            if not ok_h:
                return effectful(f"impure_local_const_init:{h_reason}")
            local_const_writes.append(gvar)
            idx += 1
            if idx < len(lines) and lines[idx] == f"lean_mark_persistent({gvar});":
                idx += 1
            continue

        # Anything else (unknown calls like lp_trace/lp_ffi_register_hook, raw tail call to another
        # init without guard, global writes, loops, function pointers, arbitrary C) is conservatively
        # classified as EFFECTFUL_OR_UNKNOWN!
        return effectful(f"unrecognized_init_statement:{ln[:50]}")

    if not saw_return:
        return effectful("missing_return")
    if guard_var is None:
        return effectful("unguarded_initializer")
    if bootstrap == BootstrapKind.FULL_LEAN:
        return effectful("full_lean_bootstrap")

    if local_const_writes:
        eff = LocalEffect(LocalEffectKind.PURE_LOCAL_CONSTS, tuple(local_const_writes), "verified_pure_local_consts")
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
    """Parse a single generated C translation unit into verified `InitDesc`s.
    Any unrecognized syntax, forbidden constructor attribute, or impure body
    classifies the initializer as `EFFECTFUL_OR_UNKNOWN` (fail-closed)."""
    src_sha = sha256_text(c_text)
    stripped = _strip_c_comments_strict(c_text)
    if stripped is None:
        return ParsedCUnit(unit_name, src_sha, True, "unterminated_block_comment", (), ())

    for pat, reason in _FORBIDDEN_TU_PATTERNS:
        if pat.search(stripped):
            return ParsedCUnit(unit_name, src_sha, True, reason, (), ())

    # A guard is removable bookkeeping only if its storage is private, initially
    # zero, and its sole references are its declaration, test and set. An extern,
    # exported, shared, or otherwise observed guard is observable program state.
    private_zero_guards = {
        m.group(1) for m in re.finditer(
            r"^\s*static\s+(?:bool|uint8_t)\s+([A-Za-z_][A-Za-z0-9_]*)"
            r"\s*=\s*(?:false|0)\s*;\s*$", stripped, re.M)
        if len(re.findall(rf"\b{re.escape(m.group(1))}\b", stripped)) == 3
    }

    # Collect TU-local global definitions (excluding `extern`)
    local_globals: Set[str] = set()
    for m in _LOCAL_GLOBAL_DEF_RE.finditer(stripped):
        local_globals.add(m.group(1))
    # Also collect `static const lean_ctor_object ...` / `static const lean_string_object ...` / `static lean_once_cell_t ...`
    for m in re.finditer(
        r"^(?:LEAN_EXPORT|static)\s+(?:const\s+)?[A-Za-z_][A-Za-z0-9_]*\s*(?:\*\s*)?([A-Za-z_][A-Za-z0-9_]*)\s*(?:=|;)",
        stripped,
        re.M,
    ):
        local_globals.add(m.group(1))

    # Collect TU-local `static ... _init_*(void){...}` bodies
    helper_bodies: Dict[str, str] = {}
    for m in _STATIC_INIT_FN_HDR_RE.finditer(stripped):
        fn_name = m.group(1)
        brace_idx = m.end() - 1
        extracted = _extract_balanced_braces(stripped, brace_idx)
        if extracted is not None:
            helper_bodies[fn_name] = extracted[0]

    verified_helpers: Dict[str, Tuple[bool, str]] = {}
    inits: List[InitDesc] = []
    seen_syms: Set[str] = set()
    for m in _INIT_FN_HDR_RE.finditer(stripped):
        sym, arg_name = m.group(1), m.group(2)
        if sym in seen_syms:
            return ParsedCUnit(unit_name, src_sha, True, f"duplicate_init_def_in_tu:{sym}", (), tuple(sorted(local_globals)))
        seen_syms.add(sym)
        brace_idx = m.end() - 1
        extracted = _extract_balanced_braces(stripped, brace_idx)
        if extracted is None:
            return ParsedCUnit(unit_name, src_sha, True, f"unbalanced_braces:{sym}", (), tuple(sorted(local_globals)))
        desc = _parse_single_init_fn(
            sym, arg_name, extracted[0], local_globals, helper_bodies, src_sha, verified_helpers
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
    )


# ---------------------------------------------------------------------------
# 2. Exact Linker-Order Symbol Ownership & VD-NFIE Planner
# ---------------------------------------------------------------------------

def resolve_symbol_owners(
    objs: Sequence[ObjRecord],
) -> Tuple[Dict[str, str], Dict[str, List[str]]]:
    """Deterministic linker-order ownership across all targets (Wasm/Linux/Android/Apple):
    - Lowest numeric `(group_rank, archive_idx, member_idx)` wins.
    - Strong (`T`/`D`/`B`/`R`) always beats Weak (`W`/`V`), regardless of order.
    - Also returns `archive_init_providers` so ambiguous duplicate archive initializers
      can be detected and refused.
    """
    ordered = sorted(objs, key=lambda o: o.link_key.sort_key())
    sym_owner: Dict[str, str] = {}
    sym_is_strong: Dict[str, bool] = {}
    archive_init_providers: Dict[str, List[str]] = {}

    for o in ordered:
        oid = o.link_key.key_id()
        for sd in o.defs:
            if o.link_key.tag != "app" and is_mod_init_sym(sd.name):
                archive_init_providers.setdefault(sd.name, []).append(oid)
            if sd.name not in sym_owner:
                sym_owner[sd.name] = oid
                sym_is_strong[sd.name] = sd.strong
            elif sd.strong and not sym_is_strong[sd.name]:
                # Strong beats earlier Weak
                sym_owner[sd.name] = oid
                sym_is_strong[sd.name] = True
            # Otherwise earlier Strong (or earlier Weak vs later Weak) wins!
    return sym_owner, archive_init_providers


def _cross_check_object_descriptors(
    obj: ObjRecord,
    live_undefs: Set[str],
) -> Tuple[bool, Dict[str, InitDesc], str]:
    """Bridge verification: NEVER trust a hand-authored inert flag!
    Cross-check `obj.parsed_unit` against `obj`'s actual `nm` defs/undefs and `has_init_array`."""
    if obj.has_init_array:
        return False, {}, "object_has_init_array_or_ctor_section"
    pu = obj.parsed_unit
    if pu is None:
        return False, {}, "missing_semantic_descriptor"
    if pu.has_forbidden_ctor_or_asm:
        return False, {}, f"forbidden_tu_construct:{pu.forbidden_reason}"

    nm_init_defs = {sd.name for sd in obj.defs if is_mod_init_sym(sd.name)}
    desc_map = {d.sym: d for d in pu.inits}
    if set(desc_map.keys()) != nm_init_defs:
        return (
            False,
            {},
            f"nm_desc_init_bijection_mismatch:nm={sorted(nm_init_defs)}:desc={sorted(desc_map.keys())}",
        )

    nm_all_defs = {sd.name for sd in obj.defs}
    nm_undefs = set(obj.undefs)
    for d in pu.inits:
        if not is_valid_c_ident(d.sym):
            return False, {}, f"invalid_c_ident:{d.sym}"
        for c in d.calls:
            if not is_valid_c_ident(c):
                return False, {}, f"invalid_callee_c_ident:{c}"
            # Every parsed callee must be either defined in the same object or in its nm undefs
            if c not in nm_undefs and c not in nm_all_defs:
                return False, {}, f"parsed_call_absent_from_nm:{d.sym}->{c}"
        if d.local_effect.kind == LocalEffectKind.PURE_LOCAL_CONSTS:
            for g in d.local_effect.local_globals:
                if g in live_undefs:
                    return False, {}, f"local_const_referenced_by_live:{g}"
    return True, desc_map, "ok"


def decide_init_treeshake(
    objs: Sequence[ObjRecord],
    manual_disable: bool = False,
) -> InitTreeshakeDecision:
    """Executable prototype admission/planning decision (VD-NFIE), not production CLI code.
    Returns:
      - `REJECTED` on malformed graph/identifiers.
      - `FALLBACK_REFERENCE` whenever pruning is manually disabled, required semantic
        evidence is missing/invalid, ambiguous duplicate archive init providers exist,
        or zero verifiable dead inert objects can be pruned.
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

    # 2. Exact linker-order symbol ownership
    sym_owner, archive_init_providers = resolve_symbol_owners(objs)

    # Check ambiguous duplicate archive initializer providers
    for isym, providers in sorted(archive_init_providers.items()):
        if len(providers) > 1:
            return InitTreeshakeDecision(
                kind=DecisionKind.FALLBACK_REFERENCE,
                reason_code="ambiguous_duplicate_init_provider",
                detail=f"initializer '{isym}' defined by multiple archive members: {providers}",
            )

    # 3. Initial non-initializer liveness BFS from `app`
    live_objs: Set[str] = set()
    queue: List[str] = []
    for o in sorted(objs, key=lambda x: x.link_key.sort_key()):
        if o.link_key.tag == "app":
            oid = o.link_key.key_id()
            live_objs.add(oid)
            queue.append(oid)

    def drain_non_init_bfs() -> None:
        head = 0
        while head < len(queue):
            cur = queue[head]
            head += 1
            for u in obj_by_id[cur].undefs:
                if is_mod_init_sym(u):
                    continue
                owner = sym_owner.get(u)
                if owner is not None and owner not in live_objs:
                    live_objs.add(owner)
                    queue.append(owner)

    drain_non_init_bfs()

    # 4. Fixed-point verification + promotion of effectful / unverified / missing-descriptor
    #    objects reachable via initializer chains from live objects!
    promoted_effectful: Set[str] = set()
    verified_descs: Dict[str, InitDesc] = {}
    obj_failure_reasons: Dict[str, str] = {}

    changed = True
    while changed:
        changed = False
        verified_descs = {}
        live_undefs: Set[str] = set()
        for oid in live_objs:
            live_undefs.update(obj_by_id[oid].undefs)

        # Find all archive initializer symbols reachable from current live objects
        # (through either verified parsed calls OR raw nm undefs for unparsed objects)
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
                # Follow live object's initializer undefs too (e.g., promoted effectful obj calling another init)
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
                drain_non_init_bfs()
                changed = True
                break

            # Every init in this candidate dead object must be locally inert (pureNoLocal or
            # dead-isolated pureLocalConsts) and guarded; otherwise promote the entire object to LIVE!
            d = desc_map[isym]
            if d.local_effect.kind == LocalEffectKind.EFFECTFUL_OR_UNKNOWN or d.guard_var is None:
                obj_failure_reasons[owner] = d.local_effect.reason or "unguarded"
                live_objs.add(owner)
                promoted_effectful.add(owner)
                queue.append(owner)
                drain_non_init_bfs()
                changed = True
                break

            # Also check if ANY other init in the same object (if reachable) or non-inert
            verified_descs[isym] = d
            for c in d.calls:
                if c not in seen_inits:
                    seen_inits.add(c)
                    init_worklist.append(c)

    # Check if EVERY archive object lacked descriptors (global missing evidence)
    dead_archive_objs = sorted(
        oid for oid, o in obj_by_id.items() if o.link_key.tag != "app" and oid not in live_objs
    )
    if not dead_archive_objs:
        # Distinguish why nothing could be pruned
        reasons = sorted(set(obj_failure_reasons.values()))
        if reasons and all(r == "missing_semantic_descriptor" for r in reasons):
            return InitTreeshakeDecision(
                kind=DecisionKind.FALLBACK_REFERENCE,
                reason_code="missing_semantic_descriptor",
                detail="no verified C/IR initializer descriptors available; selected compiled Lean reference",
                live_objs=tuple(sorted(live_objs)),
                promoted_effectful_objs=tuple(sorted(promoted_effectful)),
            )
        if any("nm_desc_init_bijection_mismatch" in r or "parsed_call_absent_from_nm" in r for r in reasons):
            return InitTreeshakeDecision(
                kind=DecisionKind.FALLBACK_REFERENCE,
                reason_code="descriptor_nm_mismatch",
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
    #    from all non-inert nodes (live inits or unknown external inits).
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

    # Compute `needs_runtime_bootstrap` on transitively inert nodes (exact reverse reachability
    # from any inert node with bootstrap == RUNTIME_MODULE).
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
    #    (directly referenced by live objs OR referenced by another emitted forwarding stub).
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

        # Keep exact ordered direct non-inert calls!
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

    c_source = emit_non_flattening_c_stubs(ordered_stubs, candidate_dead_inits)
    desc_digest_input = "\n".join(
        f"{k}:{verified_descs[k].source_sha256}" for k in sorted(verified_descs)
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
        desc_manifest_sha256=sha256_text(desc_digest_input),
    )


def decide_conservative_init_closure(objs: Sequence[ObjRecord]) -> Tuple[Tuple[str, ...], Tuple[str, ...]]:
    """Baseline comparison: conservative symbol-reference closure INCLUDING all initializer edges.
    Returns `(live_objs, unreferenced_objs)`. Never stubs any reachable initializer."""
    obj_by_id = {o.link_key.key_id(): o for o in objs}
    sym_owner, _ = resolve_symbol_owners(objs)
    live: Set[str] = {o.link_key.key_id() for o in objs if o.link_key.tag == "app"}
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
    stubbed_syms: Set[str],
) -> str:
    """Emit C source for verified non-flattening order-preserving stubs."""
    ext_decls: Set[str] = set()
    needs_rt_decl = False
    for st in stubs:
        idx = st.bootstrap_before_call_idx
        if st.emit_runtime_bootstrap:
            if type(idx) is not int or not 0 <= idx <= len(st.calls):
                raise ValueError("runtime bootstrap index must name a call boundary")
        elif idx is not None:
            raise ValueError("bootstrap index without runtime bootstrap")
        if st.emit_runtime_bootstrap:
            needs_rt_decl = True
        for c in st.calls:
            if c not in stubbed_syms:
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


@dataclass
class ExecState:
    visited: Set[str] = field(default_factory=set)
    bootstrapped: bool = False
    trace: List[str] = field(default_factory=list)


def eval_init_sequence(
    program: Dict[str, SemanticInitNode],
    roots: Sequence[str],
    fuel: int = 1000,
) -> Tuple[Tuple[str, ...], List[Optional[int]]]:
    """Execute a sequence of root initializer calls (preserving state across calls
    to test idempotence, partial failure + second call, and reentrancy).
    Returns `(trace, per_root_error_codes)` where `None` means `ok` and `-1` means out-of-fuel."""
    st = ExecState()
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
        if node.bootstrap == BootstrapKind.RUNTIME_MODULE:
            if not st.bootstrapped:
                st.bootstrapped = True
                st.trace.append("BOOTSTRAP:runtime_module")
        elif node.bootstrap == BootstrapKind.FULL_LEAN:
            st.trace.append("BOOTSTRAP:full_lean")
        for c in node.calls:
            err = eval_one(c, rem_fuel - 1)
            if err is not None:
                return err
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
    - On `ADMITTED_PRUNED`: replaces ONLY the stubbed symbols with their emitted stub nodes;
      every live / promoted-effectful symbol keeps its exact unmodified reference node.
    """
    if decision.kind != DecisionKind.ADMITTED_PRUNED:
        return dict(ref_program)
    out = dict(ref_program)
    for st in decision.stubs:
        # Stub nodes may have runtime bootstrap inserted before call idx > 0; model via
        # exact synthetic node (or inline bootstrap before calls if idx == 0).
        if st.emit_runtime_bootstrap and st.bootstrap_before_call_idx not in (None, 0):
            # Represent mid-sequence bootstrap cleanly with a helper sentinel node
            boot_sym = f"__rt_boot_{st.sym}"
            out[boot_sym] = SemanticInitNode(
                sym=boot_sym,
                guarded=False,
                bootstrap=BootstrapKind.RUNTIME_MODULE,
                calls=(),
            )
            idx = st.bootstrap_before_call_idx
            calls_with_boot = st.calls[:idx] + (boot_sym,) + st.calls[idx:]
            out[st.sym] = SemanticInitNode(
                sym=st.sym,
                guarded=st.guarded,
                bootstrap=BootstrapKind.NONE,
                calls=calls_with_boot,
            )
        else:
            out[st.sym] = SemanticInitNode(
                sym=st.sym,
                guarded=st.guarded,
                bootstrap=BootstrapKind.RUNTIME_MODULE if st.emit_runtime_bootstrap else BootstrapKind.NONE,
                calls=st.calls,
            )
    return out
