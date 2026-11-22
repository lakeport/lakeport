#!/usr/bin/env python3
"""Independent pure-Python policy, axiom-closure, and statement-digest analyzer for
`lean4export` 3.1.0 NDJSON proof exports.

NOTE: This module is a policy/closure/statement-binding analyzer, NOT an independent
type-checking proof kernel. Type/proof soundness checking is performed by the 6 external
Lean 4.35.0 kernel binaries (`leanchecker`, `leanchecker-paranoid`, `lean4lean`,
`nanoda_bin`, `con-leche`, `con-ron`).

Reads exported NDJSON directly (zero Lean runtime or `.olean` execution) to:
1. Validate export structure & metadata (`lean4export` 3.1.0, Lean 4.35.0, no corrupt JSON,
   no duplicate declarations, no dangling name/level/expr IDs or constant references).
2. Enumerate every axiom, quotient, theorem, definition, opaque, and inductive declaration.
3. Compute exact transitive axiom closures by traversing actual exported type/value terms
   (independent of Lean's `exportedAxiomsExt` cache).
4. Compute canonical alpha-invariant SHA-256 digests of each theorem's exact elaborated type
   expression (`type_sha256` de Bruijn term-alpha, plus `type_alpha_u_sha256` also normalizing
   universe parameter names positionally).
5. Enforce strict permitted-axiom policy (default: `propext`, `Quot.sound`, `Classical.choice`)
   and detect any `sorryAx`, custom axioms, `isUnsafe: true` declarations, or non-safe defs.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import sys
from typing import Any

STANDARD_PERMITTED_AXIOMS = frozenset({"propext", "Quot.sound", "Classical.choice"})
EXPECTED_EXPORTER_NAME = "lean4export"
EXPECTED_FORMAT_VERSION = "3.1.0"
EXPECTED_LEAN_VERSION = "4.35.0"
EXPECTED_LEAN_GITHASH = "eb6cafb7290e8bd5f2937522d8d804f58f02bafc"


class MalformedExportError(ValueError):
    def __init__(self, code: str, detail: str) -> None:
        super().__init__(f"{code}: {detail}")
        self.code = code
        self.detail = detail


def _req_key(obj: dict[str, Any], key: str, line_no: int) -> Any:
    if key not in obj:
        raise MalformedExportError("MALFORMED_EXPORT_RECORD", f"line {line_no}: missing key {key!r}")
    return obj[key]


def _req_lookup(table: dict[int, Any], idx: Any, kind: str, line_no: int) -> Any:
    if not isinstance(idx, int) or idx not in table:
        raise MalformedExportError("DANGLING_EXPORT_ID", f"line {line_no}: unknown {kind} id {idx!r}")
    return table[idx]


def _parse_ndjson(path: pathlib.Path) -> dict[str, Any]:
    names: dict[int, str] = {0: ""}
    levels: dict[int, tuple[Any, ...]] = {0: ("zero",)}
    exprs: dict[int, tuple[Any, ...]] = {}
    meta: dict[str, Any] | None = None

    axioms: dict[str, dict[str, Any]] = {}
    theorems: dict[str, dict[str, Any]] = {}
    defs: dict[str, dict[str, Any]] = {}
    opaques: dict[str, dict[str, Any]] = {}
    quots: dict[str, dict[str, Any]] = {}
    inductives: dict[str, dict[str, Any]] = {}
    ctors: dict[str, dict[str, Any]] = {}
    recs: dict[str, dict[str, Any]] = {}
    unsafe_decls: list[str] = []
    seen_decl_names: set[str] = set()

    def register_decl(nm: str, line_no: int) -> None:
        if nm in seen_decl_names:
            raise MalformedExportError(
                "DUPLICATE_EXPORT_DECL",
                f"line {line_no}: duplicate declaration {nm!r}",
            )
        seen_decl_names.add(nm)

    # Direct constant references per declaration name
    decl_root_exprs: dict[str, list[int]] = {}
    decl_direct_consts: dict[str, set[str]] = {}
    decl_count = 0
    non_empty_lines = 0

    with path.open("r", encoding="utf-8") as f:
        for line_no, raw in enumerate(f, 1):
            raw = raw.strip()
            if not raw:
                continue
            non_empty_lines += 1
            try:
                obj = json.loads(raw)
            except json.JSONDecodeError as e:
                raise MalformedExportError("CORRUPT_EXPORT_JSON", f"line {line_no}: {e}") from e
            if not isinstance(obj, dict):
                raise MalformedExportError("CORRUPT_EXPORT_JSON", f"line {line_no}: record is not a JSON object")

            if "meta" in obj:
                if meta is not None:
                    raise MalformedExportError("INVALID_EXPORT_META", f"line {line_no}: duplicate meta record")
                meta = obj["meta"]
            elif "in" in obj:
                nid = obj["in"]
                if "str" in obj:
                    st = obj["str"]
                    pre = _req_lookup(names, _req_key(st, "pre", line_no), "name", line_no)
                    s = _req_key(st, "str", line_no)
                    names[nid] = f"{pre}.{s}" if pre else s
                elif "num" in obj:
                    nm_obj = obj["num"]
                    pre = _req_lookup(names, _req_key(nm_obj, "pre", line_no), "name", line_no)
                    i = _req_key(nm_obj, "i", line_no)
                    names[nid] = f"{pre}.{i}" if pre else str(i)
                else:
                    raise MalformedExportError("MALFORMED_EXPORT_RECORD", f"line {line_no}: unknown name record")
            elif "il" in obj:
                lid = obj["il"]
                if "param" in obj:
                    levels[lid] = ("param", _req_lookup(names, obj["param"], "name", line_no))
                elif "succ" in obj:
                    _req_lookup(levels, obj["succ"], "level", line_no)
                    levels[lid] = ("succ", obj["succ"])
                elif "max" in obj:
                    pair = obj["max"]
                    if not isinstance(pair, list) or len(pair) != 2:
                        raise MalformedExportError("MALFORMED_EXPORT_RECORD", f"line {line_no}: invalid max level")
                    _req_lookup(levels, pair[0], "level", line_no)
                    _req_lookup(levels, pair[1], "level", line_no)
                    levels[lid] = ("max", pair[0], pair[1])
                elif "imax" in obj:
                    pair = obj["imax"]
                    if not isinstance(pair, list) or len(pair) != 2:
                        raise MalformedExportError("MALFORMED_EXPORT_RECORD", f"line {line_no}: invalid imax level")
                    _req_lookup(levels, pair[0], "level", line_no)
                    _req_lookup(levels, pair[1], "level", line_no)
                    levels[lid] = ("imax", pair[0], pair[1])
                else:
                    raise MalformedExportError("MALFORMED_EXPORT_RECORD", f"line {line_no}: unknown level record")
            elif "ie" in obj:
                eid = obj["ie"]
                if "bvar" in obj:
                    exprs[eid] = ("bvar", obj["bvar"])
                elif "sort" in obj:
                    _req_lookup(levels, obj["sort"], "level", line_no)
                    exprs[eid] = ("sort", obj["sort"])
                elif "const" in obj:
                    c = obj["const"]
                    cname = _req_lookup(names, _req_key(c, "name", line_no), "name", line_no)
                    us = _req_key(c, "us", line_no)
                    for u in us:
                        _req_lookup(levels, u, "level", line_no)
                    exprs[eid] = ("const", cname, tuple(us))
                elif "app" in obj:
                    a = obj["app"]
                    fn = _req_key(a, "fn", line_no)
                    arg = _req_key(a, "arg", line_no)
                    _req_lookup(exprs, fn, "expr", line_no)
                    _req_lookup(exprs, arg, "expr", line_no)
                    exprs[eid] = ("app", fn, arg)
                elif "lam" in obj:
                    l = obj["lam"]
                    tp = _req_key(l, "type", line_no)
                    bd = _req_key(l, "body", line_no)
                    _req_lookup(exprs, tp, "expr", line_no)
                    _req_lookup(exprs, bd, "expr", line_no)
                    exprs[eid] = ("lam", _req_key(l, "binderInfo", line_no), tp, bd)
                elif "forallE" in obj:
                    p = obj["forallE"]
                    tp = _req_key(p, "type", line_no)
                    bd = _req_key(p, "body", line_no)
                    _req_lookup(exprs, tp, "expr", line_no)
                    _req_lookup(exprs, bd, "expr", line_no)
                    exprs[eid] = ("forallE", _req_key(p, "binderInfo", line_no), tp, bd)
                elif "letE" in obj:
                    lt = obj["letE"]
                    tp = _req_key(lt, "type", line_no)
                    val = _req_key(lt, "value", line_no)
                    bd = _req_key(lt, "body", line_no)
                    _req_lookup(exprs, tp, "expr", line_no)
                    _req_lookup(exprs, val, "expr", line_no)
                    _req_lookup(exprs, bd, "expr", line_no)
                    exprs[eid] = ("letE", bool(lt.get("nondep", False)), tp, val, bd)
                elif "proj" in obj:
                    pr = obj["proj"]
                    tn = _req_lookup(names, _req_key(pr, "typeName", line_no), "name", line_no)
                    st = _req_key(pr, "struct", line_no)
                    _req_lookup(exprs, st, "expr", line_no)
                    exprs[eid] = ("proj", tn, _req_key(pr, "idx", line_no), st)
                elif "natVal" in obj:
                    exprs[eid] = ("natVal", str(obj["natVal"]))
                elif "strVal" in obj:
                    exprs[eid] = ("strVal", str(obj["strVal"]))
                elif "mdata" in obj:
                    md = obj["mdata"]
                    inner = _req_key(md, "expr", line_no)
                    _req_lookup(exprs, inner, "expr", line_no)
                    exprs[eid] = ("mdata", inner)
                else:
                    raise MalformedExportError("MALFORMED_EXPORT_RECORD", f"line {line_no}: unknown expr record")
            elif "axiom" in obj:
                a = obj["axiom"]
                nm = _req_lookup(names, _req_key(a, "name", line_no), "name", line_no)
                tp = _req_key(a, "type", line_no)
                _req_lookup(exprs, tp, "expr", line_no)
                register_decl(nm, line_no)
                axioms[nm] = {
                    "type": tp,
                    "levelParams": [_req_lookup(names, lp, "name", line_no) for lp in a.get("levelParams", [])],
                    "isUnsafe": bool(a.get("isUnsafe", False)),
                }
                if a.get("isUnsafe"):
                    unsafe_decls.append(nm)
                decl_root_exprs[nm] = [tp]
                decl_count += 1
            elif "thm" in obj:
                t = obj["thm"]
                nm = _req_lookup(names, _req_key(t, "name", line_no), "name", line_no)
                tp = _req_key(t, "type", line_no)
                val = _req_key(t, "value", line_no)
                _req_lookup(exprs, tp, "expr", line_no)
                _req_lookup(exprs, val, "expr", line_no)
                register_decl(nm, line_no)
                theorems[nm] = {
                    "type": tp,
                    "value": val,
                    "levelParams": [_req_lookup(names, lp, "name", line_no) for lp in t.get("levelParams", [])],
                }
                decl_root_exprs[nm] = [tp, val]
                decl_count += 1
            elif "def" in obj:
                d = obj["def"]
                nm = _req_lookup(names, _req_key(d, "name", line_no), "name", line_no)
                tp = _req_key(d, "type", line_no)
                val = _req_key(d, "value", line_no)
                _req_lookup(exprs, tp, "expr", line_no)
                _req_lookup(exprs, val, "expr", line_no)
                register_decl(nm, line_no)
                safety = d.get("safety", "safe")
                defs[nm] = {
                    "type": tp,
                    "value": val,
                    "safety": safety,
                    "levelParams": [_req_lookup(names, lp, "name", line_no) for lp in d.get("levelParams", [])],
                }
                if safety != "safe":
                    unsafe_decls.append(f"{nm} (safety={safety})")
                decl_root_exprs[nm] = [tp, val]
                decl_count += 1
            elif "opaque" in obj:
                op = obj["opaque"]
                nm = _req_lookup(names, _req_key(op, "name", line_no), "name", line_no)
                tp = _req_key(op, "type", line_no)
                val = _req_key(op, "value", line_no)
                _req_lookup(exprs, tp, "expr", line_no)
                _req_lookup(exprs, val, "expr", line_no)
                register_decl(nm, line_no)
                opaques[nm] = {
                    "type": tp,
                    "value": val,
                    "isUnsafe": bool(op.get("isUnsafe", False)),
                    "levelParams": [_req_lookup(names, lp, "name", line_no) for lp in op.get("levelParams", [])],
                }
                if op.get("isUnsafe"):
                    unsafe_decls.append(nm)
                decl_root_exprs[nm] = [tp, val]
                decl_count += 1
            elif "quot" in obj:
                q = obj["quot"]
                nm = _req_lookup(names, _req_key(q, "name", line_no), "name", line_no)
                tp = _req_key(q, "type", line_no)
                _req_lookup(exprs, tp, "expr", line_no)
                register_decl(nm, line_no)
                quots[nm] = {"kind": _req_key(q, "kind", line_no), "type": tp}
                decl_root_exprs[nm] = [tp]
                decl_count += 1
            elif "inductive" in obj:
                ind = obj["inductive"]
                decl_count += 1
                for t in ind.get("types", []):
                    nm = _req_lookup(names, _req_key(t, "name", line_no), "name", line_no)
                    tp = _req_key(t, "type", line_no)
                    _req_lookup(exprs, tp, "expr", line_no)
                    register_decl(nm, line_no)
                    ctor_names = [_req_lookup(names, c, "name", line_no) for c in t.get("ctors", [])]
                    inductives[nm] = {"type": tp, "ctors": ctor_names}
                    if t.get("isUnsafe"):
                        unsafe_decls.append(nm)
                    decl_root_exprs[nm] = [tp]
                    decl_direct_consts.setdefault(nm, set()).update(ctor_names)
                for c in ind.get("ctors", []):
                    nm = _req_lookup(names, _req_key(c, "name", line_no), "name", line_no)
                    tp = _req_key(c, "type", line_no)
                    _req_lookup(exprs, tp, "expr", line_no)
                    register_decl(nm, line_no)
                    ctors[nm] = {"type": tp, "induct": _req_lookup(names, _req_key(c, "induct", line_no), "name", line_no)}
                    if c.get("isUnsafe"):
                        unsafe_decls.append(nm)
                    decl_root_exprs[nm] = [tp]
                for r in ind.get("recs", []):
                    nm = _req_lookup(names, _req_key(r, "name", line_no), "name", line_no)
                    tp = _req_key(r, "type", line_no)
                    _req_lookup(exprs, tp, "expr", line_no)
                    register_decl(nm, line_no)
                    rule_exprs = [rule["rhs"] for rule in r.get("rules", []) if "rhs" in rule]
                    for reid in rule_exprs:
                        _req_lookup(exprs, reid, "expr", line_no)
                    recs[nm] = {"type": tp, "rules": len(rule_exprs)}
                    if r.get("isUnsafe"):
                        unsafe_decls.append(nm)
                    decl_root_exprs[nm] = [tp] + rule_exprs
            else:
                raise MalformedExportError(
                    "MALFORMED_EXPORT_RECORD",
                    f"line {line_no}: unknown top-level record keys {list(obj.keys())}",
                )

    if non_empty_lines == 0:
        raise MalformedExportError("EMPTY_EXPORT", f"{path} is empty")
    if not isinstance(meta, dict):
        raise MalformedExportError("INVALID_EXPORT_META", "export is missing top-level meta record")
    exp_meta = meta.get("exporter") or {}
    fmt_meta = meta.get("format") or {}
    lean_meta = meta.get("lean") or {}
    if (
        exp_meta.get("name") != EXPECTED_EXPORTER_NAME
        or fmt_meta.get("version") != EXPECTED_FORMAT_VERSION
        or lean_meta.get("version") != EXPECTED_LEAN_VERSION
        or lean_meta.get("githash") != EXPECTED_LEAN_GITHASH
    ):
        raise MalformedExportError(
            "INVALID_EXPORT_META",
            f"unexpected export meta: {meta!r}",
        )

    return {
        "meta": meta,
        "names": names,
        "levels": levels,
        "exprs": exprs,
        "axioms": axioms,
        "theorems": theorems,
        "defs": defs,
        "opaques": opaques,
        "quots": quots,
        "inductives": inductives,
        "ctors": ctors,
        "recs": recs,
        "all_decl_names": seen_decl_names,
        "unsafe_decls": unsafe_decls,
        "decl_root_exprs": decl_root_exprs,
        "decl_direct_consts": decl_direct_consts,
        "decl_count": decl_count,
    }


def _collect_expr_consts(exprs: dict[int, tuple[Any, ...]], root_ids: list[int]) -> set[str]:
    """Iterative traversal of expression DAG to collect all referenced constant names."""
    seen_e: set[int] = set()
    stack = list(root_ids)
    out: set[str] = set()
    while stack:
        eid = stack.pop()
        if eid in seen_e:
            continue
        seen_e.add(eid)
        node = exprs[eid]
        tag = node[0]
        if tag == "const":
            out.add(node[1])
        elif tag == "app":
            stack.append(node[1])
            stack.append(node[2])
        elif tag == "lam" or tag == "forallE":
            stack.append(node[2])
            stack.append(node[3])
        elif tag == "letE":
            stack.append(node[2])
            stack.append(node[3])
            stack.append(node[4])
        elif tag == "proj":
            out.add(node[1])
            stack.append(node[3])
        elif tag == "mdata":
            stack.append(node[1])
    return out


def _canonical_level_digest(
    levels: dict[int, tuple[Any, ...]],
    lid: int,
    cache: dict[int, str],
    param_map: dict[str, int] | None = None,
) -> str:
    if lid in cache:
        return cache[lid]
    # Iterative post-order
    stack: list[tuple[int, bool]] = [(lid, False)]
    while stack:
        cur, expanded = stack.pop()
        if cur in cache:
            continue
        node = levels[cur]
        tag = node[0]
        if tag == "zero":
            cache[cur] = "L0"
        elif tag == "param":
            if param_map is not None and node[1] in param_map:
                cache[cur] = f"LPI({param_map[node[1]]})"
            else:
                cache[cur] = f"LP({node[1]})"
        elif tag == "succ":
            if not expanded:
                stack.append((cur, True))
                stack.append((node[1], False))
            else:
                cache[cur] = hashlib.sha256(f"LS({cache[node[1]]})".encode()).hexdigest()[:24]
        elif tag in ("max", "imax"):
            if not expanded:
                stack.append((cur, True))
                stack.append((node[1], False))
                stack.append((node[2], False))
            else:
                cache[cur] = hashlib.sha256(
                    f"L{tag}({cache[node[1]]},{cache[node[2]]})".encode()
                ).hexdigest()[:24]
    return cache[lid]


def _canonical_expr_digest(
    exprs: dict[int, tuple[Any, ...]],
    levels: dict[int, tuple[Any, ...]],
    eid: int,
    ecache: dict[int, str],
    lcache: dict[int, str],
    param_map: dict[str, int] | None = None,
) -> str:
    """Alpha-invariant structural Merkle SHA-256 digest of a Lean kernel expression
    (de Bruijn indices; binder names omitted so renaming bound variables does not alter the logical statement)."""
    if eid in ecache:
        return ecache[eid]
    stack: list[tuple[int, bool]] = [(eid, False)]
    while stack:
        cur, expanded = stack.pop()
        if cur in ecache:
            continue
        node = exprs[cur]
        tag = node[0]
        if tag == "bvar":
            raw = f"bvar:{node[1]}"
            ecache[cur] = hashlib.sha256(raw.encode()).hexdigest()
        elif tag == "sort":
            ld = _canonical_level_digest(levels, node[1], lcache, param_map=param_map)
            ecache[cur] = hashlib.sha256(f"sort:{ld}".encode()).hexdigest()
        elif tag == "const":
            us = ",".join(_canonical_level_digest(levels, u, lcache, param_map=param_map) for u in node[2])
            ecache[cur] = hashlib.sha256(f"const:{node[1]}[{us}]".encode()).hexdigest()
        elif tag == "natVal":
            ecache[cur] = hashlib.sha256(f"nat:{node[1]}".encode()).hexdigest()
        elif tag == "strVal":
            ecache[cur] = hashlib.sha256(f"str:{node[1]}".encode()).hexdigest()
        elif tag == "app":
            if not expanded:
                stack.append((cur, True))
                stack.append((node[1], False))
                stack.append((node[2], False))
            else:
                ecache[cur] = hashlib.sha256(
                    f"app:{ecache[node[1]]}:{ecache[node[2]]}".encode()
                ).hexdigest()
        elif tag in ("lam", "forallE"):
            if not expanded:
                stack.append((cur, True))
                stack.append((node[2], False))
                stack.append((node[3], False))
            else:
                ecache[cur] = hashlib.sha256(
                    f"{tag}:{node[1]}:{ecache[node[2]]}:{ecache[node[3]]}".encode()
                ).hexdigest()
        elif tag == "letE":
            if not expanded:
                stack.append((cur, True))
                stack.append((node[2], False))
                stack.append((node[3], False))
                stack.append((node[4], False))
            else:
                ecache[cur] = hashlib.sha256(
                    f"letE:{int(node[1])}:{ecache[node[2]]}:{ecache[node[3]]}:{ecache[node[4]]}".encode()
                ).hexdigest()
        elif tag == "proj":
            if not expanded:
                stack.append((cur, True))
                stack.append((node[3], False))
            else:
                ecache[cur] = hashlib.sha256(
                    f"proj:{node[1]}:{node[2]}:{ecache[node[3]]}".encode()
                ).hexdigest()
        elif tag == "mdata":
            if not expanded:
                stack.append((cur, True))
                stack.append((node[1], False))
            else:
                ecache[cur] = ecache[node[1]]
    return ecache[eid]


def analyze_export(
    ndjson_path: pathlib.Path,
    target_subjects: list[str] | None = None,
    permitted_axioms: frozenset[str] = STANDARD_PERMITTED_AXIOMS,
) -> dict[str, Any]:
    parsed = _parse_ndjson(ndjson_path)
    exprs = parsed["exprs"]
    levels = parsed["levels"]
    axioms_set = set(parsed["axioms"].keys())
    all_decl_names: set[str] = parsed["all_decl_names"]
    decl_root_exprs = parsed["decl_root_exprs"]
    decl_direct_consts = parsed["decl_direct_consts"]

    # Lazily compute direct constant dependencies per declaration
    direct_cache: dict[str, set[str]] = {}

    def get_direct(name: str) -> set[str]:
        res = direct_cache.get(name)
        if res is not None:
            return res
        s = set(decl_direct_consts.get(name, ()))
        roots = decl_root_exprs.get(name)
        if roots:
            s.update(_collect_expr_consts(exprs, roots))
        direct_cache[name] = s
        return s

    # Compute transitive axiom closure for requested subjects (or all exported theorems)
    if target_subjects is not None:
        subjects = list(target_subjects)
    else:
        subjects = sorted(parsed["theorems"].keys())

    ecache: dict[int, str] = {}
    lcache: dict[int, str] = {}
    subject_results: dict[str, dict[str, Any]] = {}
    missing_subjects: list[str] = []
    forbidden_axiom_subjects: dict[str, list[str]] = {}
    dangling_const_refs: set[str] = set()
    union_axioms: set[str] = set()

    # Memoize per-constant reachable axioms via DFS with cycle handling
    # (Using per-subject BFS over declaration graph is exact and immune to SCC memo bugs)
    for subj in subjects:
        if subj not in parsed["theorems"]:
            missing_subjects.append(subj)
            continue
        visited: set[str] = {subj}
        queue: list[str] = [subj]
        used_axioms: set[str] = set()
        used_opaques: set[str] = set()
        while queue:
            cur = queue.pop()
            if cur not in all_decl_names:
                dangling_const_refs.add(cur)
            if cur in axioms_set:
                used_axioms.add(cur)
            if cur in parsed["opaques"]:
                used_opaques.add(cur)
            for dep in get_direct(cur):
                if dep not in visited:
                    visited.add(dep)
                    queue.append(dep)
        sorted_ax = sorted(used_axioms)
        union_axioms.update(used_axioms)
        extra = sorted(used_axioms - permitted_axioms)
        if extra:
            forbidden_axiom_subjects[subj] = extra
        thm_info = parsed["theorems"][subj]
        type_digest = _canonical_expr_digest(exprs, levels, thm_info["type"], ecache, lcache)
        lparams = thm_info["levelParams"]
        if lparams:
            pmap = {lp: idx for idx, lp in enumerate(lparams)}
            u_body = _canonical_expr_digest(exprs, levels, thm_info["type"], {}, {}, param_map=pmap)
            type_alpha_u = hashlib.sha256(f"u{len(lparams)}:{u_body}".encode()).hexdigest()
        else:
            type_alpha_u = hashlib.sha256(f"u0:{type_digest}".encode()).hexdigest()
        subject_results[subj] = {
            "axioms": sorted_ax,
            "extra_axioms": extra,
            "type_sha256": type_digest,
            "type_alpha_u_sha256": type_alpha_u,
            "level_params": lparams,
            "transitive_decls": len(visited),
            "used_opaques": sorted(used_opaques),
        }

    all_exported_axioms = sorted(axioms_set)
    extra_exported_axioms = sorted(axioms_set - permitted_axioms)
    dangling_sorted = sorted(dangling_const_refs)

    return {
        "export_path": str(ndjson_path),
        "meta": parsed["meta"],
        "counts": {
            "declarations_records": parsed["decl_count"],
            "axioms_in_export": len(parsed["axioms"]),
            "theorems_in_export": len(parsed["theorems"]),
            "defs_in_export": len(parsed["defs"]),
            "opaques_in_export": len(parsed["opaques"]),
            "quots_in_export": len(parsed["quots"]),
            "inductives_in_export": len(parsed["inductives"]),
            "expressions_in_export": len(exprs),
        },
        "permitted_axioms_policy": sorted(permitted_axioms),
        "all_axioms_in_export": all_exported_axioms,
        "extra_axioms_in_export": extra_exported_axioms,
        "unsafe_decls_in_export": sorted(parsed["unsafe_decls"]),
        "dangling_const_refs": dangling_sorted,
        "subjects_requested": len(subjects),
        "subjects_verified": len(subject_results),
        "missing_subjects": missing_subjects,
        "union_subject_axioms": sorted(union_axioms),
        "forbidden_axiom_subjects": forbidden_axiom_subjects,
        "policy_ok": (
            len(missing_subjects) == 0
            and len(forbidden_axiom_subjects) == 0
            and len(extra_exported_axioms) == 0
            and len(parsed["unsafe_decls"]) == 0
            and len(dangling_sorted) == 0
        ),
        "subjects": subject_results,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Analyze lean4export 3.1.0 NDJSON proof export.")
    ap.add_argument("ndjson", type=pathlib.Path)
    ap.add_argument("--subject", action="append", default=None, help="Target theorem name (repeatable)")
    ap.add_argument("--out", type=pathlib.Path, default=None)
    args = ap.parse_args()
    res = analyze_export(args.ndjson, target_subjects=args.subject)
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(res, indent=2) + "\n", encoding="utf-8")
    else:
        summary = {k: v for k, v in res.items() if k != "subjects"}
        summary["sample_subjects"] = dict(list(res["subjects"].items())[:5])
        print(json.dumps(summary, indent=2))
    return 0 if res["policy_ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
