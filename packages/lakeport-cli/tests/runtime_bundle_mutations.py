"""Coherent negative bundle fixtures; never mutate an accepted bundle in place."""
from __future__ import annotations
import copy
import hashlib
import json

ARCHIVE = 'closure/archives/libComponentEntry2Closure.a'
HISTORICAL = 'closure/historical-receipt.json'
RELOCATION = 'closure/relocation-manifest.json'
MANIFEST = 'manifest.json'
KINDS = ('extra-object', 'duplicate-object', 'duplicate-module-row')


def appended_object_member(name: str, payload: bytes) -> bytes:
    """Encode one BSD extended-name member without replacing GNU name tables.

    Appending a standalone GNU archive minus its magic can introduce a second
    // table. Readers disagree on which table resolves /offset references, so
    such a fixture can test container corruption instead of member bijection.
    An inline BSD name keeps all original bytes and name offsets unchanged.
    """
    if not name or any(c in name for c in '/\\\n\r\0'):
        raise ValueError('appended member must have an unambiguous basename')
    encoded = name.encode('utf-8')
    body = encoded + payload
    field = '#1/' + str(len(encoded))
    if len(field) > 16 or len(str(len(body))) > 10:
        raise ValueError('appended archive header field overflow')
    header = f"{field:<16}{'0':<12}{'0':<6}{'0':<6}{'100644':<8}{len(body):<10}`\n".encode('ascii')
    return header + body + (b'\n' if len(body) & 1 else b'')


def encode(value):
    return (json.dumps(value, indent=2) + '\n').encode()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def mutate_closure_bijection(files: dict[str, bytes], kind: str) -> dict[str, bytes]:
    if kind not in KINDS:
        raise ValueError('unsupported closure mutation')
    result = dict(files)
    hist = json.loads(files[HISTORICAL])
    reloc = json.loads(files[RELOCATION])
    manifest = json.loads(files[MANIFEST])
    modules = hist['modules']
    names = [row['module'] for row in modules]
    if not names or len(names) != len(set(names)):
        raise ValueError('base fixture must contain distinct module rows')
    if kind == 'duplicate-module-row':
        modules.append(copy.deepcopy(modules[0]))
    else:
        name = names[0] + '.o'
        if kind == 'extra-object':
            name = 'LakeportFixtureUnattested.o'
            if name in {n + '.o' for n in names}:
                raise ValueError('extra-object fixture name collides with a module')
        # A valid Wasm-v1 header is sufficient to pass the installer's format gate.
        # This is deliberately a format fixture, not a linkable generated object.
        result[ARCHIVE] += appended_object_member(name, b'\0asm\1\0\0\0')
    archives = hist['archives']
    keys = [k for k in archives if k.endswith('/archives/libComponentEntry2Closure.a')]
    if len(keys) != 1:
        raise ValueError('base fixture must bind exactly one closure archive')
    archives[keys[0]] = sha(result[ARCHIVE])
    if 'module_count' in hist:
        hist['module_count'] = len(modules)
    result[HISTORICAL] = encode(hist)
    reloc['historical_receipt_sha256'] = sha(result[HISTORICAL])
    reloc['closure_archive_sha256'] = sha(result[ARCHIVE])
    reloc['module_count'] = len(modules)
    if kind != 'duplicate-module-row':
        reloc['wasm_v1_archive_member_counts'][ARCHIVE] += 1
    result[RELOCATION] = encode(reloc)
    for path in (ARCHIVE, HISTORICAL, RELOCATION):
        if path not in manifest['files']:
            raise ValueError('base fixture must attest every mutated file')
        manifest['files'][path] = sha(result[path])
    result[MANIFEST] = encode(manifest)
    return result
