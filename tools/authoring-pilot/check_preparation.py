#!/usr/bin/env python3
"""Check public pilot preparation structure; never certify an authoring run."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

TASKS = {'P05': 'B05', 'P06': 'B06', 'P18': 'B18', 'P20': 'B20'}
MUTANTS = {'domain_exclusion', 'weakened_result', 'all_error', 'wrong_effect_order', 'task_specific'}
ARTIFACTS = {
    'frozen brief and dependency/toolchain hashes', 'compiled delivered artifact identity',
    'actual UI and service effect observations', 'proof/axiom status separate from runtime acceptance',
    'all agent/reviewer token and time costs including failed attempts', 'public feedback log',
    'sealed final hidden-evaluation record', 'prohibited-edit and integrity audit',
}


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f'duplicate JSON key: {key}')
        result[key] = value
    return result


def text(value):
    return isinstance(value, str) and bool(value.strip())


def strings(value):
    return isinstance(value, list) and all(text(item) for item in value)


def validate(data):
    errors = []
    if not isinstance(data, dict):
        return ['preparation must be an object']
    if data.get('schema') != 'lakeport.authoring-pilot-preparation/1':
        errors.append('unknown preparation schema')
    if data.get('status') != 'public_preparation_only' or data.get('confirmatory_eligible') is not False:
        errors.append('pilot preparation cannot be reported as completed or confirmatory')
    if data.get('protected_run_ready') is not False or data.get('hidden_oracles') != 'not_created' or data.get('isolation') != 'not_established':
        errors.append('this preparation has no accepted hidden oracle or evaluator isolation')
    if 'common_run_budget' not in data or data['common_run_budget'] is not None:
        errors.append('common calibrated run budget has not been preregistered')
    if not text(data.get('comparison')):
        errors.append('missing comparison configuration to freeze')
    tasks = data.get('tasks')
    if not isinstance(tasks, list):
        return errors + ['tasks must be a list']
    ids = [task.get('id') if isinstance(task, dict) else None for task in tasks]
    if len(ids) != len(TASKS) or any(not isinstance(i, str) for i in ids) or set(ids) != set(TASKS):
        return errors + ['require exactly the four distinct pilot task IDs']
    for task in tasks:
        tid = task['id']
        if task.get('inspired_by') != TASKS[tid] or not text(task.get('title')):
            errors.append(f'{tid}: invalid task identity/title')
        intent = task.get('intent')
        if not isinstance(intent, dict) or len(intent) < 5 or any(not k.startswith(tid+'-') or not text(v) for k, v in intent.items()):
            errors.append(f'{tid}: missing named intent clauses')
            intent = {}
        variants = task.get('bad_variant_outlines')
        if not isinstance(variants, dict) or set(variants) != MUTANTS or any(not text(v) for v in variants.values()):
            errors.append(f'{tid}: require all five meaningful bad-variant outlines')
        examples = task.get('public_examples')
        if not isinstance(examples, list) or len(examples) < 2:
            errors.append(f'{tid}: require public examples')
            continue
        productive = False
        for example in examples:
            if not isinstance(example, dict):
                errors.append(f'{tid}: invalid public example')
                continue
            clauses = example.get('clauses')
            if not strings(clauses) or not clauses or not set(clauses) <= set(intent):
                errors.append(f'{tid}: example must name existing intent clauses')
            if any(not text(example.get(k)) for k in ('given', 'when', 'observe')) or type(example.get('productive')) is not bool:
                errors.append(f'{tid}: incomplete public observation/witness description')
            productive |= example.get('productive') is True
        if not productive:
            errors.append(f'{tid}: require a described reachable useful-success witness')
    artifacts = data.get('required_run_artifacts')
    if not strings(artifacts) or len(artifacts) != len(ARTIFACTS) or set(artifacts) != ARTIFACTS:
        errors.append('required run artifact inventory is incomplete')
    if not strings(data.get('unrun_gates')) or len(data['unrun_gates']) < 7:
        errors.append('unrun evaluator/oracle/freeze/run gates must remain explicit')
    return errors


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('manifest', type=Path, nargs='?', default=Path(__file__).with_name('public-preparation.json'))
    parser.add_argument('--require-protected-run', action='store_true', help='Always refuses: this checker does not admit protected runs.')
    args = parser.parse_args(argv)
    try:
        raw = args.manifest.read_bytes()
        data = json.loads(raw, object_pairs_hook=unique_object)
        errors = validate(data)
    except (OSError, ValueError) as exc:
        raw = b''
        errors = [str(exc)]
    report = {'schema': 'lakeport.authoring-pilot-preparation-check/1', 'preparation_valid': not errors,
              'protected_run_accepted': False, 'scope': 'public manifest structure only; no oracle, mutant, application or agent execution',
              'manifest_sha256': hashlib.sha256(raw).hexdigest(), 'errors': errors}
    if args.require_protected_run:
        report['errors'].append('protected acceptance unavailable: hidden evaluator isolation, independent oracles and actual runs are unverified')
    print(json.dumps(report, indent=2))
    return 2 if args.require_protected_run else (1 if errors else 0)


if __name__ == '__main__':
    raise SystemExit(main())
