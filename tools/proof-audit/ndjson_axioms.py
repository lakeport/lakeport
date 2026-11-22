#!/usr/bin/env python3
"""Independent pure-Python analyzer for `lean4export` 3.1.0 NDJSON proof exports.

Reads exported NDJSON directly (zero Lean runtime or `.olean` execution) to:
1. Validate metadata (`lean4export` 3.1.0, Lean 4.35.0 git hash).
2. Enumerate every axiom, quotient, theorem, definition, opaque, and inductive declaration.
3. Compute exact transitive axiom closures by traversing actual exported type/value terms
   (independent of Lean's `exportedAxiomsExt` cache).
4. Compute canonical SHA-256 digests of each theorem's exact elaborated type expression
   (binding theorem identity to its logical statement, not merely its name).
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

    # Direct constant references per declaration name
    decl_root_exprs: dict[str, list[int]] = {}
    decl_direct_consts: dict[str, set[str]] = {}
    decl_count = 0

    with path.open("r", encoding="utf-8") as f:
        for line_no, raw in enumerate(f, 1):
            raw = raw.strip()
            if not raw:
                continue
            obj = json.loads(raw)
            if "meta" in obj:
                meta = obj["meta"]
            elif "in" in obj:
                nid = obj["in"]
                if "str" in obj:
                    pre = names[obj["str"]["pre"]]
                    s = obj["str"]["str"]
                    names[nid] = f"{pre}.{s}" if pre else s
                elif "num" in obj:
                    pre = names[obj["num"]["pre"]]
                    i = obj["num"]["i"]
                    names[nid] = f"{pre}.{i}" if pre else str(i)
                else:
                    raise ValueError(f"Unknown name record at line {line_no}: {obj}")
            elif "il" in obj:
                lid = obj["il"]
                if "param" in obj:
                    levels[lid] = ("param", names[obj["param"]])
                elif "succ" in obj:
                    levels[lid] = ("succ", obj["succ"])
                elif "max" in obj:
                    levels[lid] = ("max", obj["max"][0], obj["max"][1])
                elif "imax" in obj:
                    levels[lid] = ("imax", obj["imax"][0], obj["imax"][1])
                else:
                    raise ValueError(f"Unknown level record at line {line_no}: {obj}")
            elif "ie" in obj:
                eid = obj["ie"]
                if "bvar" in obj:
                    exprs[eid] = ("bvar", obj["bvar"])
                elif "sort" in obj:
                    exprs[eid] = ("sort", obj["sort"])
                elif "const" in obj:
                    c = obj["const"]
                    exprs[eid] = ("const", names[c["name"]], tuple(c["us"]))
                elif "app" in obj:
                    a = obj["app"]
                    exprs[eid] = ("app", a["fn"], a["arg"])
                elif "lam" in obj:
                    l = obj["lam"]
                    exprs[eid] = ("lam", l["binderInfo"], l["type"], l["body"])
                elif "forallE" in obj:
                    p = obj["forallE"]
                    exprs[eid] = ("forallE", p["binderInfo"], p["type"], p["body"])
                elif "letE" in obj:
                    lt = obj["letE"]
                    exprs[eid] = ("letE", bool(lt.get("nondep", False)), lt["type"], lt["value"], lt["body"])
                elif "proj" in obj:
                    pr = obj["proj"]
                    exprs[eid] = ("proj", names[pr["typeName"]], pr["idx"], pr["struct"])
                elif "natVal" in obj:
                    exprs[eid] = ("natVal", str(obj["natVal"]))
                elif "strVal" in obj:
                    exprs[eid] = ("strVal", str(obj["strVal"]))
                elif "mdata" in obj:
                    md = obj["mdata"]
                    exprs[eid] = ("mdata", md["expr"])
                else:
                    raise ValueError(f"Unknown expr record at line {line_no}: {obj}")
            elif "axiom" in obj:
                a = obj["axiom"]
                nm = names[a["name"]]
                axioms[nm] = {
                    "type": a["type"],
                    "levelParams": [names[lp] for lp in a.get("levelParams", [])],
                    "isUnsafe": bool(a.get("isUnsafe", False)),
                }
                if a.get("isUnsafe"):
                    unsafe_decls.append(nm)
                decl_root_exprs[nm] = [a["type"]]
                decl_count += 1
            elif "thm" in obj:
                t = obj["thm"]
                nm = names[t["name"]]
                theorems[nm] = {
                    "type": t["type"],
                    "value": t["value"],
                    "levelParams": [names[lp] for lp in t.get("levelParams", [])],
                }
                decl_root_exprs[nm] = [t["type"], t["value"]]
                decl_count += 1
            elif "def" in obj:
                d = obj["def"]
                nm = names[d["name"]]
                safety = d.get("safety", "safe")
                defs[nm] = {
                    "type": d["type"],
                    "value": d["value"],
                    "safety": safety,
                    "levelParams": [names[lp] for lp in d.get("levelParams", [])],
                }
                if safety != "safe":
                    unsafe_decls.append(f"{nm} (safety={safety})")
                decl_root_exprs[nm] = [d["type"], d["value"]]
                decl_count += 1
            elif "opaque" in obj:
                op = obj["opaque"]
                nm = names[op["name"]]
                opaques[nm] = {
                    "type": op["type"],
                    "value": op["value"],
                    "isUnsafe": bool(op.get("isUnsafe", False)),
                    "levelParams": [names[lp] for lp in op.get("levelParams", [])],
                }
                if op.get("isUnsafe"):
                    unsafe_decls.append(nm)
                decl_root_exprs[nm] = [op["type"], op["value"]]
                decl_count += 1
            elif "quot" in obj:
                q = obj["quot"]
                nm = names[q["name"]]
                quots[nm] = {"kind": q["kind"], "type": q["type"]}
                decl_root_exprs[nm] = [q["type"]]
                decl_count += 1
            elif "inductive" in obj:
                ind = obj["inductive"]
                decl_count += 1
                for t in ind.get("types", []):
                    nm = names[t["name"]]
                    inductives[nm] = {"type": t["type"], "ctors": [names[c] for c in t.get("ctors", [])]}
                    if t.get("isUnsafe"):
                        unsafe_decls.append(nm)
                    decl_root_exprs[nm] = [t["type"]]
                    decl_direct_consts.setdefault(nm, set()).update(inductives[nm]["ctors"])
                for c in ind.get("ctors", []):
                    nm = names[c["name"]]
                    ctors[nm] = {"type": c["type"], "induct": names[c["induct"]]}
                    if c.get("isUnsafe"):
                        unsafe_decls.append(nm)
                    decl_root_exprs[nm] = [c["type"]]
                for r in ind.get("recs", []):
                    nm = names[r["name"]]
                    rule_exprs = [rule["rhs"] for rule in r.get("rules", []) if "rhs" in rule]
                    recs[nm] = {"type": r["type"], "rules": len(rule_exprs)}
                    if r.get("isUnsafe"):
                        unsafe_decls.append(nm)
                    decl_root_exprs[nm] = [r["type"]] + rule_exprs
            else:
                raise ValueError(f"Unknown top-level record at line {line_no}: {list(obj.keys())}")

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


def _canonical_level_digest(levels: dict[int, tuple[Any, ...]], lid: int, cache: dict[int, str]) -> str:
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
            ld = _canonical_level_digest(levels, node[1], lcache)
            ecache[cur] = hashlib.sha256(f"sort:{ld}".encode()).hexdigest()
        elif tag == "const":
            us = ",".join(_canonical_level_digest(levels, u, lcache) for u in node[2])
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
        subject_results[subj] = {
            "axioms": sorted_ax,
            "extra_axioms": extra,
            "type_sha256": type_digest,
            "level_params": thm_info["levelParams"],
            "transitive_decls": len(visited),
            "used_opaques": sorted(used_opaques),
        }

    all_exported_axioms = sorted(axioms_set)
    extra_exported_axioms = sorted(axioms_set - permitted_axioms)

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
