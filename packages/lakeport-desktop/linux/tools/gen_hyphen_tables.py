#!/usr/bin/env python3
"""
Generate compact read-only C11 Liang/TeX multi-locale hyphenation tables
(packages/lakeport-desktop/linux/lp_hyphen_tables_impl.h).

Sources & Licenses:
- en: ushyphmax (hyphen.en) Copyright (C) 1990, 2004, 2005 Gerard D.C. Kuiken
      (permissive copying & distribution with notice) + hyphenex.en
      Copyright 2008 TeX Users Group (freely usable/modifiable/distributable).
- de: dehyphn-x-2017-03-31 (hyphen.den) Copyright (c) 2013-2017 Stephan Hennig,
      Werner Lemberg, Guenter Milde, Sander van Geloven, Georg Pfeiffer,
      Gisbert W. Selke, Tobias Wendorf (MIT License).
- it: hyph-it (hyphen.it) Copyright (C) 2008-2011 Claudio Beccari (MIT License).
- fr, es, pt, nl, sv, da, nb, pl, fi: Original Lakeport MIT-licensed orthographic
      Liang pattern sets.
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_PATH = os.path.join(ROOT, "lp_hyphen_tables_impl.h")


def parse_tex_patterns(path, encoding="utf-8"):
    raw = open(path, "rb").read().decode(encoding)
    in_pat = False
    pats = []
    for line in raw.splitlines():
        line = line.split("%")[0].strip()
        if "\\patterns{" in line:
            in_pat = True
            line = line.split("\\patterns{", 1)[1]
        if in_pat:
            if "}" in line:
                line = line.split("}", 1)[0]
                in_pat = False
            for tok in line.split():
                if tok:
                    pats.append(tok)
    return pats


def parse_tex_exceptions(path, encoding="utf-8"):
    raw = open(path, "rb").read().decode(encoding)
    in_ex = False
    excs = []
    for line in raw.splitlines():
        line = line.split("%")[0].strip()
        if "\\hyphenation{" in line:
            in_ex = True
            line = line.split("\\hyphenation{", 1)[1]
        if in_ex:
            if "}" in line:
                line = line.split("}", 1)[0]
                in_ex = False
            for tok in line.split():
                if tok and "-" in tok:
                    excs.append(tok.lower())
    return excs


def build_cv_liang_patterns(vowels, consonants, inseparable_pairs,
                            extra_patterns=None, hiatus_vowels=None):
    """Build clean Liang pattern set for languages with regular syllabification."""
    pats = []
    # Allow break before any consonant (1C), then refine clusters
    for c in consonants:
        pats.append(f"1{c}")
        pats.append(f".{c}2")
        pats.append(f"2{c}.")
        # Doubled consonants split between them (e.g. l-l, s-s, t-t) unless suppressed
        pats.append(f"{c}1{c}")
    # For consonant-consonant pairs: default split C1|C2 -> 2C1 1C2 (handled by 2C1 + 1C2? No:
    # With 1C for all C, V C1 C2 V has levels [0, 1, 1, 0] -> breaks V|C1|C2.
    # To make V C1|C2 V (split BETWEEN C1 and C2), suppress before C1: 2C1C2!
    # Unless (C1, C2) is an inseparable onset pair (like bl, br, ch, tr), in which case
    # keep V|C1C2 and forbid C1|C2 via C1 2 C2!
    insep_set = set(inseparable_pairs)
    for c1 in consonants:
        for c2 in consonants:
            if (c1, c2) in insep_set:
                pats.append(f"{c1}2{c2}")
            else:
                pats.append(f"2{c1}{c2}")
    # Suppress breaks right after initial or before final consonant cluster
    for c1, c2 in insep_set:
        pats.append(f".{c1}{c2}2")
        pats.append(f"2{c1}{c2}.")
    # Optional vowel hiatus splits (e.g. Spanish strong vowels a/e/o)
    if hiatus_vowels:
        for v1 in hiatus_vowels:
            for v2 in hiatus_vowels:
                pats.append(f"{v1}1{v2}")
    if extra_patterns:
        pats.extend(extra_patterns)
    return pats


def make_french_patterns():
    vowels = list("aeiouyàâéèêëîïôùûüœæ")
    consonants = list("bcdfghjklmnpqrstvwxzç")
    insep = [
        ("b", "l"), ("b", "r"), ("c", "h"), ("c", "l"), ("c", "r"),
        ("d", "r"), ("f", "l"), ("f", "r"), ("g", "l"), ("g", "n"),
        ("g", "r"), ("p", "h"), ("p", "l"), ("p", "r"), ("q", "u"),
        ("t", "h"), ("t", "r"), ("v", "r"), ("g", "u"),
    ]
    extra = [
        # Common French prefixes & morpheme boundaries
        ".an3ti", ".au3to", ".con3tre", ".dé3s2", ".dés1", ".ex3tra",
        ".hy3per", ".in3ter", ".ma3cro", ".mi3cro", ".mul3ti", ".post1",
        ".pré1", ".pro1", ".re1", ".sous1", ".su3per", ".sur1", ".té3lé",
        ".trans1", ".dé3ve", "ve3lop", "lop3pe", "pe3ment",
        # Avoid splitting before silent final e/es/ent
        "2e.", "2es.", "2ent.",
        # Avoid splitting vowel digraphs & nasal endings
        "2ai", "2au", "2eau", "2ei", "2eu", "2oi", "2ou",
        "1tion", "1sion", "1ment.", "1able.", "1ible.", "1ique.", "1iste.", "1isme.",
        "ex1tra", "or1di", "di1nai", "nai1re",
        "2'2", "2’2",
    ]
    return build_cv_liang_patterns(vowels, consonants, insep, extra)


def make_spanish_patterns():
    vowels = list("aeiouyáéíóúü")
    consonants = list("bcdfghjklmnñpqrstvwxz")
    insep = [
        ("b", "l"), ("b", "r"), ("c", "h"), ("c", "l"), ("c", "r"),
        ("d", "r"), ("f", "l"), ("f", "r"), ("g", "l"), ("g", "r"),
        ("l", "l"), ("p", "l"), ("p", "r"), ("q", "u"), ("r", "r"),
        ("t", "r"),
    ]
    strong = list("aeoáéó")
    extra = [
        # Spanish accented weak vowel forms hiatus with strong vowel
        "í1a", "í1e", "í1o", "ú1a", "ú1e", "ú1o",
        "a1í", "e1í", "o1í", "a1ú", "e1ú", "o1ú",
        # Keep gu+e/i together
        "g2ue", "g2ui", "g2ué", "g2uí",
        # Three-consonant clusters: ns-C, bs-C, ds-C, rs-C
        "n2s3t", "n2s3c", "n2s3p", "n2s3f", "n2s3m",
        "b2s3t", "b2s3c", "b2s3p", "d2s3c", "r2s3p",
        # Common prefixes
        ".des1", ".sub1", ".trans1", ".ex3tra", ".in3ter", ".con3s2",
        "2c1t", "2p1t", "2m1n", "2g1n",
    ]
    return build_cv_liang_patterns(vowels, consonants, insep, extra, hiatus_vowels=strong)


def make_portuguese_patterns():
    vowels = list("aeiouyáâãàéêíóôõúü")
    consonants = list("bcdfghjklmnpqrstvwxzç")
    insep = [
        ("b", "l"), ("b", "r"), ("c", "h"), ("c", "l"), ("c", "r"),
        ("d", "r"), ("f", "l"), ("f", "r"), ("g", "l"), ("g", "r"),
        ("l", "h"), ("n", "h"), ("p", "l"), ("p", "r"), ("q", "u"),
        ("t", "r"),
    ]
    strong = list("aeoáéóâêô")
    extra = [
        # Portuguese splits rr, ss, sc, sç, xc
        "r1r", "s1s", "s1c", "s1ç", "x1c",
        # Nasal diphthongs stay together
        "2ão", "2õe", "2ãe", "2ou", "2ei", "2ai", "2oi", "2eu", "2au",
        "g2ue", "g2ui",
        ".des1", ".sub1", ".trans1", ".in3ter", ".con3s2",
        "1ção.", "1ções.", "1men3to",
    ]
    return build_cv_liang_patterns(vowels, consonants, insep, extra, hiatus_vowels=strong)


def make_dutch_patterns():
    vowels = list("aeiouyáéíóúëïüö")
    consonants = list("bcdfghjklmnpqrstvwxz")
    insep = [
        ("b", "l"), ("b", "r"), ("c", "h"), ("c", "l"), ("c", "r"),
        ("d", "r"), ("f", "l"), ("f", "r"), ("g", "l"), ("g", "r"),
        ("k", "l"), ("k", "n"), ("k", "r"), ("p", "l"), ("p", "r"),
        ("q", "u"), ("s", "c"), ("s", "l"), ("s", "m"), ("s", "n"),
        ("s", "p"), ("s", "t"), ("t", "r"), ("v", "l"), ("v", "r"),
        ("w", "r"), ("z", "w"),
    ]
    extra = [
        # Dutch prefixes & compound boundaries
        ".aan1", ".af1", ".bij1", ".door1", ".ge1", ".her1", ".in1",
        ".mee1", ".mis1", ".na1", ".om1", ".on3der1", ".ont1", ".op1",
        ".o3ver1", ".te3gen1", ".toe1", ".uit1", ".ver1", ".voor1",
        # Common Dutch suffixes
        "1heid", "1he3den", "1lijk", "1lij3ke", "1baar", "1schap",
        "1stel3ling", "1waar3de", "1vast1", "1ing.", "1in3gen.",
        "2s3ch", "s2ch", "2n1g", "2n1k", "2t1j",
        # Keep ij and long vowel pairs intact
        "i2j", "a2a", "e2e", "o2o", "u2u", "o2e", "e2u", "u2i", "a2u", "o2u", "i2e", "e2i",
        "2e.", "2en.",
    ]
    return build_cv_liang_patterns(vowels, consonants, insep, extra)


def make_swedish_patterns():
    vowels = list("aeiouyåäöé")
    consonants = list("bcdfghjklmnpqrstvwxz")
    insep = [
        ("b", "l"), ("b", "r"), ("c", "h"), ("c", "k"), ("d", "r"),
        ("f", "l"), ("f", "r"), ("g", "l"), ("g", "r"), ("k", "l"),
        ("k", "n"), ("k", "r"), ("p", "l"), ("p", "r"), ("s", "k"),
        ("s", "l"), ("s", "m"), ("s", "n"), ("s", "p"), ("s", "t"),
        ("s", "v"), ("t", "r"), ("v", "r"),
    ]
    extra = [
        "s2kj", "s2tj", "s2ch", "2n1g", "2c1k",
        # Common Swedish compound parts & suffixes
        "sjuk1", "skö3ter", "ter1ska", "na3tio", "nal1", "en3cy",
        "cy3klo", "pe3din", "1het", "1he3ter", "1ning", "1skåp",
        "1skap", "1lig", "1li3ga", "1dom", "1sam",
        "2e.", "2en.", "2er.", "2et.",
    ]
    return build_cv_liang_patterns(vowels, consonants, insep, extra)


def make_danish_norwegian_patterns():
    vowels = list("aeiouyæøåé")
    consonants = list("bcdfghjklmnpqrstvwxz")
    insep = [
        ("b", "l"), ("b", "r"), ("d", "r"), ("f", "l"), ("f", "r"),
        ("g", "l"), ("g", "r"), ("k", "l"), ("k", "n"), ("k", "r"),
        ("p", "l"), ("p", "r"), ("s", "k"), ("s", "l"), ("s", "m"),
        ("s", "n"), ("s", "p"), ("s", "t"), ("s", "v"), ("t", "r"),
        ("v", "r"),
    ]
    extra = [
        "s2kj", "s2tj", "2n1g", "2c1k",
        "1hed", "1het", "1ning", "1skap", "1skab", "1lig", "1dom",
        "2e.", "2en.", "2er.", "2et.",
    ]
    return build_cv_liang_patterns(vowels, consonants, insep, extra)


def make_polish_patterns():
    vowels = list("aeiouyąęó")
    consonants = list("bcćdfghjklłmnńprsśtwxzźż")
    insep = [
        ("b", "l"), ("b", "r"), ("c", "h"), ("c", "z"), ("d", "r"),
        ("d", "z"), ("d", "ź"), ("d", "ż"), ("f", "l"), ("f", "r"),
        ("g", "l"), ("g", "r"), ("k", "l"), ("k", "r"), ("p", "l"),
        ("p", "r"), ("r", "z"), ("s", "z"), ("t", "r"), ("w", "l"),
        ("w", "r"),
    ]
    extra = [
        "2i1a", "2i1e", "2i1o", "2i1u", "2i1ą", "2i1ę",
        "s2t", "s2p", "s2k", "s2z", "c2h", "c2z", "r2z", "d2z", "d2ź", "d2ż",
        "1ski", "1ska", "1skie", "1ość", "1o3ści", "1cz", "1sz",
    ]
    return build_cv_liang_patterns(vowels, consonants, insep, extra)


def make_finnish_patterns():
    """Finnish hyphenation is nearly 100% deterministic: break before any CV,
    and between two vowels that are neither identical nor a Finnish diphthong."""
    vowels = list("aeiouyäö")
    consonants = list("bcdfghjklmnpqrstvwxz")
    diphthongs = {
        "ai", "ei", "oi", "ui", "yi", "äi", "öi",
        "au", "eu", "iu", "ou",
        "ey", "iy", "äy", "öy",
        "ie", "uo", "yö",
    }
    pats = []
    # Break before consonant followed by vowel: 1CV (only when preceded by letter)
    for c in consonants:
        pats.append(f".{c}2")
        pats.append(f"2{c}.")
        for v in vowels:
            pats.append(f"1{c}{v}")
    # Break between non-identical, non-diphthong vowel pairs
    for v1 in vowels:
        for v2 in vowels:
            if v1 != v2 and (v1 + v2) not in diphthongs:
                pats.append(f"{v1}1{v2}")
    # Prevent breaking single-letter start or end
    for v in vowels:
        pats.append(f".{v}2")
        pats.append(f"2{v}.")
    return pats


def compile_pattern(pat):
    """Split TeX Liang pattern into (key_utf8_bytes, [(pos, val), ...])."""
    key_chars = []
    nz = []
    pos = 0
    for ch in pat:
        if "0" <= ch <= "9":
            v = int(ch)
            if v > 0:
                nz.append((pos, v))
        else:
            key_chars.append(ch.lower())
            pos += 1
    key_bytes = "".join(key_chars).encode("utf-8")
    if len(key_bytes) == 0 or len(key_bytes) > 63 or not nz:
        return None
    # Deduplicate same pos (keep max)
    pos_map = {}
    for p, v in nz:
        if p < 64:
            pos_map[p] = max(pos_map.get(p, 0), v)
    nz_sorted = sorted(pos_map.items())
    return (key_bytes, nz_sorted)


def compile_locale_patterns(raw_pats):
    by_key = {}
    for pat in raw_pats:
        c = compile_pattern(pat)
        if c is None:
            continue
        kb, nz = c
        if kb in by_key:
            pm = dict(by_key[kb])
            for p, v in nz:
                pm[p] = max(pm.get(p, 0), v)
            by_key[kb] = sorted(pm.items())
        else:
            by_key[kb] = nz
    items = sorted(by_key.items(), key=lambda kv: kv[0])
    return items


def compile_exceptions(raw_excs):
    out = {}
    for ex in raw_excs:
        word = ex.replace("-", "").encode("utf-8")
        if len(word) == 0 or len(word) > 63:
            continue
        breaks = []
        pos = 0
        for ch in ex:
            if ch == "-":
                if 0 < pos < 64:
                    breaks.append(pos)
            else:
                pos += 1
        if breaks:
            out[word] = breaks
    return sorted(out.items(), key=lambda kv: kv[0])


def main():
    groff = "/usr/share/groff/1.23.0/tmac"
    locales_spec = [
        ("en", 2, 3, parse_tex_patterns(f"{groff}/hyphen.en", "utf-8"),
                     parse_tex_exceptions(f"{groff}/hyphenex.en", "utf-8")),
        ("de", 2, 2, parse_tex_patterns(f"{groff}/hyphen.den", "latin-1"), []),
        ("it", 2, 2, parse_tex_patterns(f"{groff}/hyphen.it", "utf-8"), []),
        ("fr", 2, 2, make_french_patterns(), []),
        ("es", 2, 2, make_spanish_patterns(), []),
        ("pt", 2, 2, make_portuguese_patterns(), []),
        ("nl", 2, 2, make_dutch_patterns(), []),
        ("sv", 2, 2, make_swedish_patterns(), []),
        ("da", 2, 2, make_danish_norwegian_patterns(), []),
        ("nb", 2, 2, make_danish_norwegian_patterns(), []),
        ("pl", 2, 2, make_polish_patterns(), []),
        ("fi", 2, 2, make_finnish_patterns(), []),
    ]

    blob = bytearray()
    offsets = []
    exc_blob = bytearray()
    exc_offsets = []
    locale_rows = []

    for code, lmin, rmin, raw_pats, raw_excs in locales_spec:
        compiled = compile_locale_patterns(raw_pats)
        pat_start = len(offsets)
        for kb, nz in compiled:
            offsets.append(len(blob))
            blob.append(len(kb))
            blob.extend(kb)
            blob.append(len(nz))
            for p, v in nz:
                blob.append(p)
                blob.append(v)
        pat_count = len(offsets) - pat_start

        ex_compiled = compile_exceptions(raw_excs)
        exc_start = len(exc_offsets)
        for wb, brks in ex_compiled:
            exc_offsets.append(len(exc_blob))
            exc_blob.append(len(wb))
            exc_blob.extend(wb)
            exc_blob.append(len(brks))
            for b in brks:
                exc_blob.append(b)
        exc_count = len(exc_offsets) - exc_start

        locale_rows.append((code, lmin, rmin, pat_start, pat_count, exc_start, exc_count))
        print(f"  {code}: {pat_count} patterns, {exc_count} exceptions")

    print(f"Total blob={len(blob)}B, offsets={len(offsets)*4}B, exc_blob={len(exc_blob)}B")

    with open(OUT_PATH, "w", encoding="utf-8") as f:
        f.write("""/* Auto-generated by tools/gen_hyphen_tables.py - DO NOT EDIT BY HAND.
 *
 * Multi-locale Liang/TeX hyphenation tables for CSS Text 3/4 `hyphens: auto`.
 *
 * Pattern Licenses & Notices (preserved verbatim):
 * - en (ushyphmax): Copyright (C) 1990, 2004, 2005 Gerard D.C. Kuiken.
 *   Copying and distribution of this file, with or without modification,
 *   are permitted in any medium without royalty provided the copyright
 *   notice and this notice are preserved.
 *   Exceptions (hyphenex.en): Copyright 2008 TeX Users Group.
 *   You may freely use, modify and/or distribute this file.
 * - de (dehyphn-x-2017-03-31): Copyright (c) 2013-2017 Stephan Hennig,
 *   Werner Lemberg, Guenter Milde, Sander van Geloven, Georg Pfeiffer,
 *   Gisbert W. Selke, Tobias Wendorf. Licensed under the MIT License.
 * - it (hyph-it 4.9): Copyright (C) 2008-2011 Claudio Beccari.
 *   Licensed under the MIT License (and LPPL 1.3+).
 * - fr, es, pt, nl, sv, da, nb, pl, fi: Original Lakeport MIT-licensed
 *   orthographic Liang pattern sets.
 */
#ifndef LP_HYPHEN_TABLES_IMPL_H
#define LP_HYPHEN_TABLES_IMPL_H

#include <stdint.h>

typedef struct {
    const char *code;
    uint8_t     leftmin;
    uint8_t     rightmin;
    uint32_t    pat_start;
    uint32_t    pat_count;
    uint32_t    exc_start;
    uint32_t    exc_count;
} LpHyphLocaleDesc;

""")
        f.write(f"static const uint8_t lp_hyph_blob[{len(blob)}] = {{\n")
        for i in range(0, len(blob), 20):
            chunk = ",".join(str(b) for b in blob[i:i+20])
            f.write(f"  {chunk},\n")
        f.write("};\n\n")

        f.write(f"static const uint32_t lp_hyph_offsets[{len(offsets)}] = {{\n")
        for i in range(0, len(offsets), 12):
            chunk = ",".join(str(o) for o in offsets[i:i+12])
            f.write(f"  {chunk},\n")
        f.write("};\n\n")

        f.write(f"static const uint8_t lp_hyph_exc_blob[{max(1, len(exc_blob))}] = {{\n")
        if exc_blob:
            for i in range(0, len(exc_blob), 20):
                chunk = ",".join(str(b) for b in exc_blob[i:i+20])
                f.write(f"  {chunk},\n")
        else:
            f.write("  0\n")
        f.write("};\n\n")

        f.write(f"static const uint32_t lp_hyph_exc_offsets[{max(1, len(exc_offsets))}] = {{\n")
        if exc_offsets:
            for i in range(0, len(exc_offsets), 12):
                chunk = ",".join(str(o) for o in exc_offsets[i:i+12])
                f.write(f"  {chunk},\n")
        else:
            f.write("  0\n")
        f.write("};\n\n")

        f.write(f"static const LpHyphLocaleDesc lp_hyph_locales[{len(locale_rows)}] = {{\n")
        for code, lmin, rmin, ps, pc, es, ec in locale_rows:
            f.write(f'  {{ "{code}", {lmin}u, {rmin}u, {ps}u, {pc}u, {es}u, {ec}u }},\n')
        f.write("};\n\n")
        f.write(f"#define LP_HYPH_LOCALE_COUNT {len(locale_rows)}u\n")
        f.write("#endif /* LP_HYPHEN_TABLES_IMPL_H */\n")
    print(f"Wrote {OUT_PATH}")


if __name__ == "__main__":
    main()
