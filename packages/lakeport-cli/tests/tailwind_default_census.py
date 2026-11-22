#!/usr/bin/env python3
"""Bounded real-CLI census of Tailwind's finite default base-class suggestions.

Enumeration uses a pinned unstable API. Actual CSS comes from the official CLI.
Resume reuses only hash-matching complete receipts; compilation failure remains
failure, and never becomes a successful empty rule table. No native rendering
support follows from a class appearing in compiled rules.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
import os
import re
from pathlib import Path
import shutil
import subprocess
import sys
import time
sys.dont_write_bytecode = True
from native_css_consumption_audit import css_declarations

ROOT = Path(__file__).resolve().parents[3]
HERE = Path(__file__).resolve().parent


def digest(data):
    return hashlib.sha256(data).hexdigest()


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(',', ':')).encode()


def file_hash(path):
    return digest(path.read_bytes())


def class_tokens(selector):
    """Read escaped class identifiers while keeping attributes/strings opaque."""
    out, i, brackets = set(), 0, 0
    while i < len(selector):
        ch = selector[i]
        if ch in '\"\'':
            quote = ch
            i += 1
            while i < len(selector):
                if selector[i] == '\\':
                    i += 2
                elif selector[i] == quote:
                    i += 1
                    break
                else:
                    i += 1
            continue
        if ch == '\\':
            i += 2
            continue
        if ch == '[':
            brackets += 1
        elif ch == ']':
            brackets -= 1
        if ch != '.' or brackets:
            i += 1
            continue
        i += 1
        name = ''
        while i < len(selector):
            ch = selector[i]
            if ch == '\\' and i + 1 < len(selector):
                i += 1
                start = i
                while i < len(selector) and i - start < 6 and selector[i] in '0123456789abcdefABCDEF':
                    i += 1
                if i > start:
                    code = int(selector[start:i], 16)
                    name += chr(code) if code <= 0x10ffff and code else '\ufffd'
                    if i < len(selector) and selector[i].isspace():
                        i += 1
                else:
                    name += selector[i]
                    i += 1
            elif ch.isalnum() or ch in '_-' or ord(ch) >= 128:
                name += ch
                i += 1
            else:
                break
        if name:
            out.add(name)
    return out


def css_classes(text, path):
    contexts = {context for d in css_declarations(text, path) for context in d['contexts'] if not context.startswith('@')}
    return set().union(*(class_tokens(c) for c in contexts)) if contexts else set()


def native_class_rules(rules):
    result = defaultdict(list)
    def visit(value, classes):
        if isinstance(value, dict):
            for key, child in value.items():
                if key == 'classes' and isinstance(child, list):
                    classes.update(c for c in child if isinstance(c, str))
                else:
                    visit(child, classes)
        elif isinstance(value, list):
            for child in value:
                visit(child, classes)
    for index, rule in enumerate(rules):
        classes = set()
        visit(rule.get('chain', []), classes)
        for name in classes:
            result[name].append(index)
    return result


def make_shards(entries, size):
    families = defaultdict(list)
    for entry in entries:
        families[entry['family']].append(entry['candidate'])
    chunks = {f: [dict(id=f'{f}-{i // size:03}', family=f, candidates=names[i:i + size])
                  for i in range(0, len(names), size)] for f, names in sorted(families.items())}
    # Round-robin provides broad family coverage in the first bounded batch.
    return [chunks[f][round_] for round_ in range(max(map(len, chunks.values())))
            for f in chunks if round_ < len(chunks[f])]


def output_bytes(root):
    return sum(p.stat().st_size for p in root.rglob('*') if p.is_file() and not p.is_symlink())


def save(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + '.new')
    temporary.write_text(json.dumps(value, indent=2) + '\n')
    temporary.replace(path)


def invoke(command, cwd, env, timeout, prefix):
    started = time.monotonic()
    try:
        p = subprocess.run(command, cwd=cwd, env=env, capture_output=True, text=True, timeout=timeout)
        result = dict(command=command, exit=p.returncode, elapsedSeconds=time.monotonic() - started)
        stdout, stderr = p.stdout, p.stderr
    except subprocess.TimeoutExpired as e:
        result = dict(command=command, exit=None, timedOut=True, elapsedSeconds=time.monotonic() - started)
        stdout, stderr = e.stdout or b'', e.stderr or b''
        if isinstance(stdout, bytes): stdout = stdout.decode(errors='replace')
        if isinstance(stderr, bytes): stderr = stderr.decode(errors='replace')
    prefix.with_suffix('.stdout.log').write_text(stdout)
    prefix.with_suffix('.stderr.log').write_text(stderr)
    return result


def receipt_valid(path, identity):
    if not path.exists():
        return False
    receipt = json.loads(path.read_text())
    if receipt.get('identity') != identity or not receipt.get('complete'):
        return False
    for rel, wanted in receipt.get('outputHashes', {}).items():
        file = path.parent / rel
        if not file.is_file() or file_hash(file) != wanted:
            return False
    return True


def run_mode(args, shard, mode, fixture, out, env, identity):
    out.mkdir(parents=True, exist_ok=True)
    receipt_path = out / 'receipt.json'
    if receipt_valid(receipt_path, identity):
        return json.loads(receipt_path.read_text())
    text_file = out / 'output.css'
    tw_command = [str(args.tailwind), '-i', str(fixture / 'input.css'), '-o', str(text_file)]
    if mode == 'optimized': tw_command.append('--optimize')
    tw = invoke(tw_command, fixture, env, args.timeout, out / 'tailwind')
    receipt = dict(identity=identity, complete=True, shard=shard['id'], mode=mode, tailwind=tw,
                   candidates=shard['candidates'], candidateCount=len(shard['candidates']))
    if tw['exit'] != 0:
        receipt['gate'] = 'tailwind_compile_failed'
        receipt['candidateResults'] = {c: 'tailwind_compile_failed_coverage_unknown' for c in shard['candidates']}
    elif not text_file.exists() or text_file.stat().st_size > args.css_cap_bytes:
        receipt['gate'] = 'css_output_missing_or_cap_exceeded'
        receipt['candidateResults'] = {c: 'css_output_cap_exceeded_coverage_unknown' for c in shard['candidates']}
    else:
        emitted = css_classes(text_file.read_text(), text_file)
        ir_file, binary = out / 'native.json', out / 'native.lpcss'
        native = invoke([str(args.compiler_snapshot), 'compile-lpcss', str(text_file), str(binary), '--json', str(ir_file)],
                        fixture, env, args.timeout, out / 'native')
        receipt['native'] = native
        receipt['tailwindEmittedCandidates'] = sorted(set(shard['candidates']) & emitted)
        receipt['tailwindNotEmittedCandidates'] = sorted(set(shard['candidates']) - emitted)
        if native['exit'] != 0 or not ir_file.exists():
            receipt['gate'] = 'lakeport_compile_failed'
            receipt['candidateResults'] = {c: 'native_compile_failed_coverage_unknown' if c in emitted else 'tailwind_not_emitted'
                                           for c in shard['candidates']}
        else:
            ir = json.loads(ir_file.read_text())
            references = native_class_rules(ir['rules'])
            receipt.update(ruleCount=len(ir['rules']), warnings=ir.get('warnings', []),
                           retainedDeclarations=sum(len(r['decls']) for r in ir['rules']))
            receipt['candidateResults'] = {c: ('native_rule_class_reference' if references.get(c) else 'no_native_rule_class_reference')
                                           if c in emitted else 'tailwind_not_emitted' for c in shard['candidates']}
            receipt['candidateRuleIndices'] = {c: references.get(c, []) for c in shard['candidates']}
            incomplete = any(v != 'native_rule_class_reference' for v in receipt['candidateResults'].values())
            receipt['gate'] = 'incomplete_parser_coverage' if incomplete or receipt['warnings'] else 'parser_candidate_reference_only'
            receipt['nativeRenderingGate'] = 'unverified'
    receipt['fixtureHashes'] = {name: file_hash(fixture / name) for name in ('input.css', 'candidates.txt')}
    receipt['outputHashes'] = {p.name: file_hash(p) for p in out.iterdir() if p.is_file() and p.name != 'receipt.json'}
    save(receipt_path, receipt)
    return receipt


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--tailwind', required=True, type=Path)
    p.add_argument('--lakeport', type=Path, default=HERE.parent / 'bin/lakeport')
    p.add_argument('--output', type=Path, default=Path('/home/ubuntu/.cache/lakeport/tasks/css-tailwind-census'))
    p.add_argument('--shard-size', type=int, default=128)
    p.add_argument('--max-shards', type=int, default=4, help='Max newly executed shards this invocation; 0 prepares only')
    p.add_argument('--families', help='Comma-separated family restriction; does not change census scope or shard identity')
    p.add_argument('--timeout', type=int, default=45)
    p.add_argument('--css-cap-bytes', type=int, default=2 * 1024 * 1024)
    p.add_argument('--byte-budget-mib', type=int, default=1024)
    p.add_argument('--strict', action='store_true', help='Fail unless every shard/mode is complete with no diagnostics or candidate gaps; rendering still unverified')
    args = p.parse_args()
    args.output, args.tailwind, args.lakeport = args.output.resolve(), args.tailwind.absolute(), args.lakeport.resolve()
    if str(args.output).startswith('/dev/shm/') or not 1 <= args.shard_size <= 256 or args.max_shards < 0:
        p.error('disk-backed output, shard size1..256 and nonnegative max shards required')
    if not 1 <= args.timeout <= 60 or not 1024 <= args.css_cap_bytes <= 2 * 1024**2 or not 128 <= args.byte_budget_mib <= 4096:
        p.error('timeout1..60s, CSS cap1KiB..2MiB and total byte budget128..4096MiB required')
    if shutil.disk_usage(args.output.parent).free < max(256 * 1024**2, args.byte_budget_mib * 1024**2):
        p.error('insufficient disk for requested bounded census budget')
    args.output.mkdir(parents=True, exist_ok=True)
    tmp = args.output / 'tmp'
    tmp.mkdir(exist_ok=True)
    env = dict(os.environ, TMPDIR=str(tmp), LAKEPORT_TASK_DIR=str(args.output / 'compiler-task'), LAKEPORT_REPO=str(ROOT))
    modules = next((q for q in args.tailwind.absolute().parents if q.name == 'node_modules'), None)
    if modules is None:
        p.error('--tailwind must be inside the installed node_modules/.bin directory')
    inventory_file = args.output / 'inventory.json'
    extraction = invoke(['node', str(HERE / 'tailwind_default_inventory.mjs'), str(modules), str(inventory_file)],
                        HERE, env, args.timeout, args.output / 'enumerate')
    if extraction['exit'] != 0:
        save(args.output / 'enumeration-failed.json', extraction)
        return 1
    inventory = json.loads(inventory_file.read_text())
    if any(inventory['packages'][name]['version'] != '4.3.5' for name in ('tailwindcss', '@tailwindcss/cli', '@tailwindcss/node')):
        p.error('this receipt schema currently requires Tailwind4.3.5; review the unstable API before changing version')
    template = HERE / 'fixtures/tailwind-default-census/input.css'
    plan_subject = dict(inventorySha256=file_hash(inventory_file), shardSize=args.shard_size,
                        fixtureTemplateSha256=file_hash(template), extractorSha256=file_hash(HERE / 'tailwind_default_inventory.mjs'))
    plan_hash = digest(canonical(plan_subject))
    plan_dir = args.output / 'plans' / plan_hash
    shards = make_shards(inventory['entries'], args.shard_size)
    baseline = dict(id='baseline', family='control', candidates=[])
    for shard in [baseline] + shards:
        fixture = plan_dir / shard['id']
        fixture.mkdir(parents=True, exist_ok=True)
        (fixture / 'input.css').write_bytes(template.read_bytes())
        (fixture / 'candidates.txt').write_text('\n'.join(shard['candidates']) + '\n')
        link = fixture / 'node_modules'
        if not link.exists(): link.symlink_to(modules, target_is_directory=True)
    save(plan_dir / 'plan.json', dict(subject=plan_subject, candidateCount=len(inventory['entries']),
                                    variantDefinitionCount=len(inventory['variants']), shards=shards))
    compiler_hash = file_hash(args.lakeport)
    toolchain = args.output / 'toolchain'
    toolchain.mkdir(exist_ok=True)
    args.compiler_snapshot = toolchain / ('lakeport-' + compiler_hash)
    if not args.compiler_snapshot.exists():
        shutil.copyfile(args.lakeport, args.compiler_snapshot)
        args.compiler_snapshot.chmod(0o755)
    if file_hash(args.compiler_snapshot) != compiler_hash:
        p.error('compiler changed while snapshotting or snapshot is corrupt; rerun with stable compiler')
    run_subject = dict(planHash=plan_hash, lakeportSha256=compiler_hash, repositoryRoot=str(ROOT),
                       runnerSha256=file_hash(Path(__file__)), locatorSha256=file_hash(HERE / 'native_css_consumption_audit.py'),
                       officialCliSha256=file_hash(args.tailwind.resolve()), timeout=args.timeout, cssCapBytes=args.css_cap_bytes)
    run_hash = digest(canonical(run_subject))
    run_dir = args.output / 'runs' / run_hash
    selected = set(args.families.split(',')) if args.families else None
    baseline_receipts = {}
    for mode in ('nested', 'optimized'):
        identity = dict(runSubject=run_subject, shardSha256=digest(canonical(baseline)), mode=mode)
        baseline_receipts[mode] = run_mode(args, baseline, mode, plan_dir / 'baseline', run_dir / 'baseline' / mode, env, identity)
    new = 0
    for shard in shards:
        if selected and shard['family'] not in selected: continue
        identities = {mode: dict(runSubject=run_subject, shardSha256=digest(canonical(shard)), mode=mode)
                      for mode in ('nested', 'optimized')}
        if all(receipt_valid(run_dir / shard['id'] / mode / 'receipt.json', identity) for mode, identity in identities.items()): continue
        if new >= args.max_shards: break
        if output_bytes(args.output) > args.byte_budget_mib * 1024**2:
            print('Census byte budget reached; remaining shards stay unrun.', file=sys.stderr)
            break
        for mode, identity in identities.items():
            receipt = run_mode(args, shard, mode, plan_dir / shard['id'], run_dir / shard['id'] / mode, env, identity)
            print(json.dumps(dict(shard=shard['id'], mode=mode, gate=receipt['gate'], candidates=receipt['candidateCount'],
                                  nativeRules=receipt.get('ruleCount'), warningCount=len(receipt.get('warnings', [])),
                                  candidateStatuses=dict(Counter(receipt.get('candidateResults', {}).values())))), flush=True)
        new += 1
    results = []
    for shard in shards:
        for mode in ('nested', 'optimized'):
            path = run_dir / shard['id'] / mode / 'receipt.json'
            if path.exists():
                results.append(json.loads(path.read_text()))
    after_file = args.output / 'inventory-after.json'
    after = invoke(['node', str(HERE / 'tailwind_default_inventory.mjs'), str(modules), str(after_file)],
                   HERE, env, args.timeout, args.output / 'enumerate-after')
    dependencies_stable = after['exit'] == 0 and file_hash(after_file) == file_hash(inventory_file)
    compiler_stable = file_hash(args.lakeport) == compiler_hash
    baseline_kinds = {mode: {re.sub(r'^.*?:[0-9]+:[0-9]+: ', '', w) for w in r.get('warnings', [])} for mode, r in baseline_receipts.items()}
    additional = {}
    for r in results:
        kinds = {re.sub(r'^.*?:[0-9]+:[0-9]+: ', '', w) for w in r.get('warnings', [])}
        additional[r['shard'] + '/' + r['mode']] = sorted(kinds - baseline_kinds[r['mode']])
    report = dict(schema='lakeport.tailwind-default-census.v1', runSubject=run_subject,
                  candidateCount=len(inventory['entries']), shardCount=len(shards), modeCount=2,
                  completedShardModes=len(results), remainingShardModes=len(shards)*2-len(results),
                  attemptedUniqueCandidates=len({c for r in results for c in r['candidates']}),
                  tailwindNotEmitted=sorted({c for r in results for c in r.get('tailwindNotEmittedCandidates', [])}),
                  missingNativeRuleReferences=sorted({c for r in results for c, status in r.get('candidateResults', {}).items() if status == 'no_native_rule_class_reference'}),
                  candidateModeResults=dict(Counter(v for r in results for v in r.get('candidateResults', {}).values())),
                  compileGates=dict(Counter(r['gate'] for r in results)),
                  nativeRenderingGate='unverified', compilerStableAcrossInvocation=compiler_stable, dependenciesStableAcrossInvocation=dependencies_stable,
                  baseline={mode: dict(gate=r['gate'], warningCount=len(r.get('warnings', []))) for mode, r in baseline_receipts.items()},
                  additionalDiagnosticKinds=additional, finiteModifierMetadataCount=sum(len(e['modifiers']) for e in inventory['entries']),
                  exclusions=['finite modifier metadata combinations not expanded; exact count in finiteModifierMetadataCount',
                              'variant combinations not generated', 'arbitrary values and unrestricted numeric candidates are infinite',
                              'candidate reference does not prove property/value consumption or native rendering'],
                  receipts=[dict(shard=r['shard'], mode=r['mode'], gate=r['gate']) for r in results])
    save(run_dir / 'report.json', report)
    save(args.output / 'latest-run.json', dict(runHash=run_hash, report=str(run_dir / 'report.json')))
    print(json.dumps({k: v for k, v in report.items() if k != 'receipts'}, indent=2))
    if not dependencies_stable:
        print('Installed compiler dependency bytes changed across invocation; receipts require re-evaluation.', file=sys.stderr)
        return 1
    if args.strict and (report['remainingShardModes'] or any(r['gate'] != 'parser_candidate_reference_only' for r in results)):
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
