#!/usr/bin/env python3
"""Source-located audit of LPCSS declarations, never a rendering-support claim.

Input is an existing real compiler receipt directory containing nested/optimized
.css and .json files. Standard library only. Registry and dispatch evidence is
static; unknown values and unexecuted hosts remain unknown. --strict fails on
all unresolved consumers/values, including declarations with dispatch evidence.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[3]
ANDROID = 'packages/lakeport-android/java/dev/lakeport/runtime/css/'
APPLE = 'packages/lakeport-ios/Sources/LakeportIOS/CSS/'
CSTYLE = 'packages/lakeport-desktop/linux/lpcss_native.c'
TARGETS = ('linux', 'windows', 'android', 'ios', 'macos')


def normalize(text):
    """Normalize whitespace outside strings/comments, preserving CSS escapes."""
    out, i, space = [], 0, False
    while i < len(text):
        ch = text[i]
        if text.startswith('/*', i):
            end = text.find('*/', i + 2)
            i, space = (len(text) if end < 0 else end + 2), True
        elif ch.isspace():
            i, space = i + 1, True
        else:
            if space and out:
                out.append(' ')
            space = False
            if ch in '\"\'':
                q, start = ch, i
                i += 1
                while i < len(text):
                    if text[i] == '\\':
                        i += 2
                    elif text[i] == q:
                        i += 1
                        break
                    else:
                        i += 1
                out.append(text[start:i])
            elif ch == '\\' and i + 1 < len(text):
                out.append(text[i:i + 2])
                i += 2
            else:
                out.append(ch)
                i += 1
    return ''.join(out).strip()


def css_declarations(text, path):
    """Locate declaration statements in nested CSS; not a CSS semantic validator.

    Quoted/escaped delimiters, comments, attributes and function bodies are opaque.
    Location candidates are matched to retained IR tokens, without inventing an
    origin mapping that the current compiler JSON does not carry.
    """
    result, stack, i, start, depth = [], [], 0, 0, 0

    def declaration(end):
        raw = text[start:end]
        m = re.match(r'\s*((?:/\*.*?\*/\s*)*)(--[\w-]+|[\w-]+)\s*:', raw, re.S)
        if not m:
            return
        offset = start + m.start(2)
        value = normalize(raw[m.end():])
        important = bool(re.search(r'!\s*important\s*$', value, re.I))
        if important:
            value = re.sub(r'!\s*important\s*$', '', value, flags=re.I).rstrip()
        result.append(dict(property=m.group(2), value=value, important=important,
                           source=dict(path=str(path), line=text.count('\n', 0, offset) + 1,
                                       column=offset - text.rfind('\n', 0, offset)),
                           contexts=list(stack)))

    while i < len(text):
        ch = text[i]
        if text.startswith('/*', i):
            end = text.find('*/', i + 2)
            if end < 0:
                raise ValueError(f'{path}: unterminated comment')
            i = end + 2
            continue
        if ch == '\\':
            i += 2
            continue
        if ch in '\"\'':
            q = ch
            i += 1
            while i < len(text):
                if text[i] == '\\':
                    i += 2
                elif text[i] == q:
                    i += 1
                    break
                else:
                    i += 1
            continue
        if ch in '([':
            depth += 1
        elif ch in ')]':
            depth -= 1
        elif depth == 0 and ch == '{':
            stack.append(normalize(text[start:i]))
            start = i + 1
        elif depth == 0 and ch == ';':
            declaration(i)
            start = i + 1
        elif depth == 0 and ch == '}':
            declaration(i)
            if not stack:
                raise ValueError(f'{path}: unmatched closing brace')
            stack.pop()
            start = i + 1
        i += 1
    if stack or depth:
        raise ValueError(f'{path}: unclosed structure')
    return result


class Sources:
    def __init__(self):
        self.texts = {}

    def read(self, path):
        if path not in self.texts:
            self.texts[path] = (ROOT / path).read_text()
        return self.texts[path]

    def evidence(self, path, anchor, kind):
        text = self.read(path)
        pos = text.find(anchor)
        if pos < 0:
            raise ValueError(f'evidence anchor missing: {path}: {anchor}')
        return dict(path=path, line=text.count('\n', 0, pos) + 1, anchor=anchor,
                    kind=kind, sha256=hashlib.sha256(text.encode()).hexdigest())


def quoted(text):
    return re.findall(r'"([-a-z][-a-z0-9]*)"', text)


def registry(sources, platform):
    java = platform == 'android'
    path = (ANDROID if java else APPLE) + ('CssProperties.java' if java else 'CssProperties.swift')
    text = sources.read(path)
    def section(begin, end):
        return text.split(begin, 1)[1].split(end, 1)[0]
    longhands = set(quoted(section('LONGHANDS', 'INHERITED')))
    ignored = set(quoted(section('IGNORED', 'static {' if java else 'static let SHORTHANDS')))
    aliases_block = section('String[][] a =', 'for (String[]' ) if java else section('static let ALIASES', 'static let IGNORED')
    aliases = dict(re.findall(r'\{"([^"]+)", "([^"]+)"\}', aliases_block) if java else re.findall(r'"([^"]+)": "([^"]+)"', aliases_block))
    shorthands = set(re.findall(r'SHORTHANDS\.put\("([^"]+)"', text) if java else re.findall(r'm\["([^"]+)"\]', text))
    # Loops construct these well-defined border-side entries dynamically.
    shorthands.update('border-' + side for side in ('top', 'right', 'bottom', 'left'))
    return path, longhands, ignored, aliases, shorthands


def property_status(sources, target, prop):
    if prop.startswith('--'):
        path = CSTYLE if target in ('linux', 'windows') else (ANDROID if target == 'android' else APPLE) + ('CustomProperties.java' if target == 'android' else 'CustomProperties.swift')
        return dict(status='custom_property_storage_not_rendering', valueStatus='requires_variable_dependency_and_cascade_execution',
                    evidence=[sources.evidence(path, 'resolve_custom_props' if target in ('linux', 'windows') else 'CustomProperties', 'storage_path')])
    if target not in ('linux', 'windows'):
        platform = 'android' if target == 'android' else 'apple'
        path, longhands, ignored, aliases, shorthands = registry(sources, platform)
        resolver = (ANDROID if target == 'android' else APPLE) + ('CssCascadeResolver.java' if target == 'android' else 'CssCascadeResolver.swift')
        if prop in ignored:
            return dict(status='explicitly_without_native_effect', valueStatus='no_native_effect_for_any_value',
                        evidence=[sources.evidence(path, '"' + prop + '"', 'ignored_registry_entry'),
                                  sources.evidence(path, 'Recognized syntax without native effect', 'registry_contract'),
                                  sources.evidence(resolver, 'unsupported native properties:', 'native_property_diagnostic')])
        canonical = aliases.get(prop, prop)
        if canonical in longhands or prop in shorthands:
            return dict(status='candidate_consumer_static_only', valueStatus='unverified_after_var_cascade_and_layout',
                        canonicalProperty=canonical, logicalDirection='horizontal-tb/ltr_only' if prop in aliases and any(x in prop for x in ('inline', 'block', 'start', 'end')) else None,
                        evidence=[sources.evidence(path, '"' + prop + '"', 'property_registry_entry')])
        return dict(status='absent_from_native_property_registry', valueStatus='no_registered_consumer',
                    evidence=[sources.evidence(path, 'LONGHANDS', 'closed_registry'),
                              sources.evidence(resolver, 'unsupported.add(p)' if target == 'android' else 'unsupported.insert(p)', 'native_property_diagnostic')])
    if target == 'windows' and prop.startswith('transition-'):
        path = 'packages/lakeport-desktop/windows/render_d2d.cpp'
        return dict(status='candidate_consumer_static_only', valueStatus='clock_driven_renderer_path_unverified',
                    evidence=[sources.evidence(path, '"' + prop + '"', 'renderer_motion_dispatch')])
    text = sources.read(CSTYLE)
    # A literal occurrence is only a candidate: it may be an alias, shorthand,
    # parser or animation dispatch. It is deliberately never labelled supported.
    token = '"' + prop + '"'
    if token in text:
        return dict(status='candidate_consumer_static_only', valueStatus='unverified_after_var_cascade_and_layout',
                    evidence=[sources.evidence(CSTYLE, token, 'property_literal_candidate')])
    return dict(status='no_consumer_found_in_shared_c_style_source', valueStatus='static_absence_requires_runtime_confirmation',
                evidence=[sources.evidence(CSTYLE, 'static void declare_expanded', 'declaration_expansion_boundary'),
                          sources.evidence(CSTYLE, '/* 5. Resolve font-size and color FIRST', 'computed_style_boundary')])


def caveats(sources, target, prop, value):
    notes = []
    desktop = target in ('linux', 'windows')
    if prop == 'max-width' and 'ch' in value:
        path = CSTYLE if desktop else (ANDROID if target == 'android' else APPLE) + ('CssParse.java' if target == 'android' else 'CssParse.swift')
        notes.append(dict(status='unsupported_unit_static' if desktop else 'font_metric_approximation_static',
                          reason='C length unit dispatch has no ch branch.' if desktop else 'ch is hard-coded to 0.5em rather than the actual font zero advance.',
                          evidence=sources.evidence(path, 'else if (strcmp(unit, "pt")' if desktop else ('case "ex": case "ch"' if target == 'android' else 'case "ex", "ch"'), 'length_unit_dispatch')))
    if prop == 'display' and value == '-webkit-box':
        notes.append(dict(status='unsupported_value_static' if desktop else 'approximation_static',
                          reason='C display dispatch has no -webkit-box branch.' if desktop else '-webkit-box maps to ordinary block; legacy line-clamp combination requires layout/render evidence.',
                          evidence=sources.evidence(CSTYLE if desktop else (ANDROID if target == 'android' else APPLE) + ('StyleComputer.java' if target == 'android' else 'StyleComputer.swift'), 'if (strcmp(p, "display")' if desktop else ('case "-webkit-box"' if target == 'android' else '"-webkit-box",'), 'display_dispatch')))
    if prop == 'transform' and ('--tw-rotate-x' in value or 'rotateX(' in value):
        path = CSTYLE if desktop else (ANDROID if target == 'android' else APPLE) + ('CssTransform.java' if target == 'android' else 'CssTransform.swift')
        notes.append(dict(status='unsupported_3d_static', reason='Transform evaluator implements a 2D operation set; rotateX needs 3D perspective and depth semantics.',
                          evidence=sources.evidence(path, 'strcmp(fn, "rotate")' if desktop else ('case "rotate": case "rotatez"' if target == 'android' else 'case "rotate", "rotatez"'), 'transform_operation_dispatch')))
    if prop in ('translate', 'rotate', 'scale'):
        notes.append(dict(status='motion_unverified', reason='Static individual transforms do not demonstrate transition/keyframe interpolation of those individual properties.'))
    if prop in ('animation', 'transition-property'):
        notes.append(dict(status='motion_unverified', reason='Requires a clock-driven host trace, matching animation/keyframe rules and a property-specific interpolation receipt.'))
    if prop in ('background-image', 'box-shadow', 'content'):
        notes.append(dict(status='value_and_rendering_unverified', reason='Variable expansion, registration defaults, token grammar and platform painting must all execute; a retained raw string proves none of them.'))
    return notes


def audit_mode(sources, directory, mode):
    css, ir = directory / (mode + '.css'), directory / (mode + '.json')
    text, model = css.read_text(), json.loads(ir.read_text())
    declarations = css_declarations(text, css)
    by_pair = defaultdict(list)
    for d in declarations:
        by_pair[d['property'], d['value'], d['important']].append(d)
    records, counts = [], {t: Counter() for t in TARGETS}
    missing_locations = 0
    for ri, rule in enumerate(model['rules']):
        for di, (prop, value, important) in enumerate(rule['decls']):
            candidates = by_pair[prop, normalize(value), bool(important)]
            missing_locations += not bool(candidates)
            targets = {}
            for target in TARGETS:
                targets[target] = property_status(sources, target, prop)
                targets[target]['limitations'] = caveats(sources, target, prop, value)
                counts[target][targets[target]['status']] += 1
            records.append(dict(ruleIndex=ri, declarationIndex=di, property=prop, rawValue=value,
                                important=bool(important), selectorChain=rule['chain'],
                                ruleOrigin=rule.get('origin'), ruleOriginAuthority='compiler' if rule.get('origin') else 'unavailable',
                                mediaFlags=rule.get('mediaFlags'), mediaRequirements=rule.get('mediaRequirements'),
                                supportsCondition=rule.get('supports', []),
                                conditionEvaluation='requires_target_capability_evaluation' if rule.get('supports') else 'no_supports_guard',
                                sourceCandidates=candidates, sourceMapping='unique_token_pair' if len(candidates) == 1 else 'ambiguous_token_pair' if candidates else 'unmapped',
                                targets=targets))
    return dict(inputs={str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in (css, ir)},
                retainedRuleCount=len(model['rules']), retainedDeclarationCount=len(records),
                sourceDeclarationCount=len(declarations), unmappedRetainedDeclarations=missing_locations,
                compilerWarnings=model.get('warnings', []),
                summary={t: dict(c) for t, c in counts.items()}, declarations=records)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--input-dir', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    parser.add_argument('--strict', action='store_true')
    parser.add_argument('--value-receipt', type=Path, help='Attach a numerical receipt as separate evidence; never transfer its execution to other targets/source hashes.')
    args = parser.parse_args()
    if str(args.output.resolve()).startswith('/dev/shm/'):
        parser.error('output must be disk backed')
    sources = Sources()
    report = dict(schema='lakeport.native-css-consumption-audit.v1',
                  evidenceKind='static_source_inventory_not_rendering_conformance',
                  compilerSourceBinding='unknown_unless_supplied_by_separate_build_receipt',
                  targets=list(TARGETS), caveats=[
                      'No declaration is marked supported by static registry/dispatch evidence.',
                      'Compiler rule origin is authoritative when provided; declaration token-pair candidates remain inferred and may be ambiguous.',
                      'Matching retained property/value tokens does not establish selector match, cascade victory, substitution success or rendering.',
                      'Windows shares C styling with Linux; iOS/macOS share Swift CSS code, but their renderers and receipts remain distinct.',
                      'Custom-property retention does not establish use by an effective rendering property.',
                      'Compiler warnings are copied verbatim; their gates remain failed until implemented and executed.'],
                  modes={mode: audit_mode(sources, args.input_dir, mode) for mode in ('nested', 'optimized')})
    if args.value_receipt:
        numeric = json.loads(args.value_receipt.read_text())
        report['numericalEvidence'] = dict(path=str(args.value_receipt),
            sha256=hashlib.sha256(args.value_receipt.read_bytes()).hexdigest(), receipt=numeric,
            scope='Separate pinned source/input subject; no automatic transfer to inventory inputs or other targets.')
    report['sourceHashes'] = {p: hashlib.sha256(t.encode()).hexdigest() for p, t in sorted(sources.texts.items())}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps({m: {k: v for k, v in d.items() if k in ('retainedRuleCount', 'retainedDeclarationCount', 'unmappedRetainedDeclarations', 'summary')} for m, d in report['modes'].items()}, indent=2))
    return 1 if args.strict else 0


if __name__ == '__main__':
    raise SystemExit(main())
