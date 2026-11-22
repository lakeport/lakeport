#!/usr/bin/env python3
"""
Deterministic pure-Python SFNT (TrueType + GSUB + COLR v0 + CPAL v1) test font
generator for Lakeport CSS M9c (CSS Fonts Level 4 Alternates & Color Palettes).

Zero external dependencies (uses only Python stdlib `struct` + `sys`).
Family name: "M9cTestFont"

Codepoints:
  ' ' (U+0020): space (adv 350)
  'A' (U+0041): default centered square (supports hist, salt[1..3], ss01, cv01[1..2], swsh[1..2], ornm[1..2], nalt[1..2])
  'B' (U+0042): default hollow-center square (supports ss02, cv02)
  'C' (U+0043): 4-quadrant CPAL palette swatch (uses all 4 palette entries 0,1,2,3 cleanly!)
  'D' (U+0044): default double horizontal bars (supports cswh[1..2])

CPAL v1 Palettes (4 entries per palette):
  Palette 0 (normal, flags=0):       #1e3a8a, #38bdf8, #facc15, #f43f5e
  Palette 1 (light,  flags=0x0001):  #065f46, #34d399, #fb923c, #6366f1
  Palette 2 (dark,   flags=0x0002):  #f8fafc, #a855f7, #22d3ee, #fbbf24
"""
import struct
import sys


def pad4(b: bytes) -> bytes:
    rem = len(b) & 3
    return b if rem == 0 else b + b"\x00" * (4 - rem)


def table_checksum(b: bytes) -> int:
    p = pad4(b)
    s = 0
    for i in range(0, len(p), 4):
        s = (s + struct.unpack(">I", p[i : i + 4])[0]) & 0xFFFFFFFF
    return s


def make_rect_glyph(rects):
    """Build a simple TrueType glyf entry containing clockwise rectangles [(x0,y0,x1,y1), ...]."""
    if not rects:
        return b""
    xs = []
    ys = []
    for (x0, y0, x1, y1) in rects:
        xs.extend([x0, x1])
        ys.extend([y0, y1])
    xmin, xmax = min(xs), max(xs)
    ymin, ymax = min(ys), max(ys)

    n_contours = len(rects)
    end_pts = []
    pts = []
    idx = 0
    for (x0, y0, x1, y1) in rects:
        # Clockwise outer contour in TrueType Y-up coordinates
        pts.append((x0, y0))
        pts.append((x0, y1))
        pts.append((x1, y1))
        pts.append((x1, y0))
        idx += 4
        end_pts.append(idx - 1)

    header = struct.pack(">hhhhh", n_contours, xmin, ymin, xmax, ymax)
    end_pts_b = b"".join(struct.pack(">H", e) for e in end_pts)
    instr_len = struct.pack(">H", 0)

    # All points on-curve, 16-bit signed delta coordinates (flag = 0x01)
    flags = bytes([0x01] * len(pts))
    x_bytes = bytearray()
    y_bytes = bytearray()
    px, py = 0, 0
    for (x, y) in pts:
        x_bytes += struct.pack(">h", x - px)
        y_bytes += struct.pack(">h", y - py)
        px, py = x, y

    return pad4(header + end_pts_b + instr_len + flags + bytes(x_bytes) + bytes(y_bytes))


def build_font():
    UPEM = 1000
    ASCENT = 800
    DESCENT = -200

    # Each glyph entry: (name, advance_width, [(x0,y0,x1,y1), ...])
    glyphs = []
    gmap = {}

    def add_glyph(name, adv, rects):
        gid = len(glyphs)
        glyphs.append((name, adv, rects))
        gmap[name] = gid
        return gid

    # Core glyphs
    add_glyph(".notdef", 500, [(50, 0, 450, 700)])
    add_glyph("space", 350, [])

    # Layer primitives (used by COLR v0)
    # 4 quadrants for 'C' swatch (crisp 4-entry palette verification)
    g_q0 = add_glyph("q0", 1000, [(50, 420, 480, 780)])     # top-left  -> entry 0
    g_q1 = add_glyph("q1", 1000, [(520, 420, 950, 780)])    # top-right -> entry 1
    g_q2 = add_glyph("q2", 1000, [(50, 20, 480, 380)])      # bot-left  -> entry 2
    g_q3 = add_glyph("q3", 1000, [(520, 20, 950, 380)])     # bot-right -> entry 3

    # Distinct colored layer shapes for base & alternate glyphs
    g_outer_sq   = add_glyph("l_outer_sq",   1000, [(60, 40, 940, 760)])
    g_inner_sq   = add_glyph("l_inner_sq",   1000, [(220, 180, 780, 620)])
    g_center_dot = add_glyph("l_center_dot", 1000, [(400, 320, 600, 480)])

    g_bar_left   = add_glyph("l_bar_left",   1000, [(60, 40, 420, 760)])
    g_bar_right  = add_glyph("l_bar_right",  1000, [(580, 40, 940, 760)])
    g_bar_mid_v  = add_glyph("l_bar_mid_v",  1000, [(300, 40, 700, 760)])
    g_bar_mid_h  = add_glyph("l_bar_mid_h",  1000, [(60, 240, 940, 560)])
    g_bar_top    = add_glyph("l_bar_top",    1000, [(60, 520, 940, 760)])
    g_bar_bot    = add_glyph("l_bar_bot",    1000, [(60, 40, 940, 280)])
    g_stem_v     = add_glyph("l_stem_v",     1000, [(380, 40, 620, 760)])
    g_stem_l     = add_glyph("l_stem_l",     1000, [(60, 40, 300, 760)])
    g_twin_bl    = add_glyph("l_twin_bl",    1000, [(60, 40, 460, 380)])
    g_twin_tr    = add_glyph("l_twin_tr",    1000, [(540, 420, 940, 760)])
    g_twin_tl    = add_glyph("l_twin_tl",    1000, [(60, 420, 460, 760)])
    g_twin_br    = add_glyph("l_twin_br",    1000, [(540, 40, 940, 380)])
    g_step_1     = add_glyph("l_step_1",     1000, [(60, 40, 340, 280)])
    g_step_2     = add_glyph("l_step_2",     1000, [(360, 280, 640, 520)])
    g_step_3     = add_glyph("l_step_3",     1000, [(660, 520, 940, 760)])
    g_trio_1     = add_glyph("l_trio_1",     1000, [(60, 40, 280, 760)])
    g_trio_2     = add_glyph("l_trio_2",     1000, [(390, 40, 610, 760)])
    g_trio_3     = add_glyph("l_trio_3",     1000, [(720, 40, 940, 760)])
    g_cross_v    = add_glyph("l_cross_v",    1000, [(380, 40, 620, 760)])
    g_cross_h    = add_glyph("l_cross_h",    1000, [(60, 290, 940, 510)])

    # Base mapped glyphs (also given monochrome fallback contours matching their silhouette)
    g_A = add_glyph("A", 1000, [(60, 40, 940, 760)])
    g_B = add_glyph("B", 1000, [(60, 40, 300, 760), (700, 40, 940, 760)])
    g_C = add_glyph("C", 1000, [(50, 20, 950, 780)])
    g_D = add_glyph("D", 1000, [(60, 40, 940, 280), (60, 520, 940, 760)])

    # GSUB alternate glyphs (distinct monochrome fallback + distinct COLR layers!)
    g_A_hist  = add_glyph("A.hist",  1000, [(60, 40, 420, 760), (580, 40, 940, 760)])
    g_A_salt1 = add_glyph("A.salt1", 1000, [(300, 40, 700, 760)])
    g_A_salt2 = add_glyph("A.salt2", 1000, [(60, 240, 940, 560)])
    g_A_salt3 = add_glyph("A.salt3", 1000, [(60, 40, 460, 380), (540, 420, 940, 760)])
    g_A_ss01  = add_glyph("A.ss01",  1000, [(60, 520, 940, 760), (380, 40, 620, 760)])
    g_B_ss02  = add_glyph("B.ss02",  1000, [(60, 40, 300, 760), (60, 40, 940, 280)])
    g_A_cv01_1 = add_glyph("A.cv01_1", 1000, [(60, 420, 460, 760), (540, 40, 940, 380)])
    g_A_cv01_2 = add_glyph("A.cv01_2", 1000, [(60, 40, 340, 280), (360, 280, 640, 520), (660, 520, 940, 760)])
    g_B_cv02   = add_glyph("B.cv02",   1000, [(380, 40, 620, 760), (60, 290, 940, 510)])
    g_A_swsh1  = add_glyph("A.swsh1",  1000, [(60, 520, 940, 760), (60, 40, 940, 280)])
    g_A_swsh2  = add_glyph("A.swsh2",  1000, [(60, 40, 280, 760), (390, 40, 610, 760), (720, 40, 940, 760)])
    g_D_cswh1  = add_glyph("D.cswh1",  1000, [(60, 40, 340, 280), (360, 280, 640, 520), (660, 520, 940, 760)])
    g_D_cswh2  = add_glyph("D.cswh2",  1000, [(380, 40, 620, 760), (60, 290, 940, 510)])
    g_A_ornm1  = add_glyph("A.ornm1",  1000, [(380, 40, 620, 760), (60, 290, 940, 510)])
    g_A_ornm2  = add_glyph("A.ornm2",  1000, [(60, 40, 420, 760), (580, 40, 940, 760)])
    g_A_nalt1  = add_glyph("A.nalt1",  1000, [(60, 40, 280, 760), (390, 40, 610, 760), (720, 40, 940, 760)])
    g_A_nalt2  = add_glyph("A.nalt2",  1000, [(60, 420, 460, 760), (540, 40, 940, 380)])

    num_glyphs = len(glyphs)

    # COLR v0 mapping: base_gid -> [(layer_gid, palette_entry_idx), ...]
    colr_map = {
        g_A:        [(g_outer_sq, 0), (g_inner_sq, 1), (g_center_dot, 2)],
        g_B:        [(g_bar_left, 0), (g_bar_right, 1), (g_center_dot, 3)],
        g_C:        [(g_q0, 0), (g_q1, 1), (g_q2, 2), (g_q3, 3)],
        g_D:        [(g_bar_top, 0), (g_bar_bot, 1)],
        g_A_hist:   [(g_bar_left, 0), (g_bar_right, 3)],
        g_A_salt1:  [(g_bar_mid_v, 1), (g_center_dot, 2)],
        g_A_salt2:  [(g_bar_mid_h, 3), (g_center_dot, 0)],
        g_A_salt3:  [(g_twin_bl, 0), (g_twin_tr, 2)],
        g_A_ss01:   [(g_bar_top, 0), (g_stem_v, 3)],
        g_B_ss02:   [(g_stem_l, 2), (g_bar_bot, 1)],
        g_A_cv01_1: [(g_twin_tl, 3), (g_twin_br, 1)],
        g_A_cv01_2: [(g_step_1, 0), (g_step_2, 1), (g_step_3, 2)],
        g_B_cv02:   [(g_cross_v, 0), (g_cross_h, 2)],
        g_A_swsh1:  [(g_bar_top, 2), (g_bar_bot, 3)],
        g_A_swsh2:  [(g_trio_1, 0), (g_trio_2, 1), (g_trio_3, 2)],
        g_D_cswh1:  [(g_step_1, 3), (g_step_2, 2), (g_step_3, 1)],
        g_D_cswh2:  [(g_cross_v, 1), (g_cross_h, 3)],
        g_A_ornm1:  [(g_cross_v, 2), (g_cross_h, 0)],
        g_A_ornm2:  [(g_bar_left, 1), (g_bar_right, 2)],
        g_A_nalt1:  [(g_trio_1, 3), (g_trio_2, 2), (g_trio_3, 0)],
        g_A_nalt2:  [(g_twin_tl, 0), (g_twin_br, 3)],
    }

    # 1. glyf + loca (format 1: 32-bit offsets)
    glyf_buf = bytearray()
    loca_offs = []
    for (_, _, rects) in glyphs:
        loca_offs.append(len(glyf_buf))
        glyf_buf += make_rect_glyph(rects)
    loca_offs.append(len(glyf_buf))
    glyf_table = bytes(glyf_buf)
    loca_table = b"".join(struct.pack(">I", o) for o in loca_offs)

    # 2. hmtx (lsb MUST match glyf xMin so FreeType/DirectWrite/CoreText place layers at exact x0..x1!)
    hmtx_parts = []
    for (_, adv, rects) in glyphs:
        lsb = min(r[0] for r in rects) if rects else 0
        hmtx_parts.append(struct.pack(">Hh", adv, lsb))
    hmtx_table = b"".join(hmtx_parts)

    # 3. head (54 bytes)
    head_table = struct.pack(
        ">IIIIHHqqhhhhHHhhh",
        0x00010000,  # version
        0x00010000,  # fontRevision
        0,           # checkSumAdjustment (filled later)
        0x5F0F3CF5,  # magicNumber
        0x000B,      # flags
        UPEM,        # unitsPerEm
        0,           # created
        0,           # modified
        0, DESCENT, 1000, ASCENT,  # bbox
        0,           # macStyle
        8,           # lowestRecPPEM
        2,           # fontDirectionHint
        1,           # indexToLocFormat (long 32-bit)
        0,           # glyphDataFormat
    )
    assert len(head_table) == 54

    # 4. hhea (36 bytes)
    hhea_table = struct.pack(
        ">IhhhHhhhhhhhhhhhH",
        0x00010000,
        ASCENT, DESCENT, 0,
        1000, 0, 0, 950,
        1, 0, 0,
        0, 0, 0, 0,
        0, num_glyphs,
    )
    assert len(hhea_table) == 36

    # 5. maxp (version 1.0, 32 bytes)
    maxp_table = struct.pack(
        ">IHHHHHHHHHHHHHH",
        0x00010000,
        num_glyphs,
        32, 8,  # maxPoints, maxContours
        0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0,
    )
    assert len(maxp_table) == 32

    # 6. OS/2 (version 4, 96 bytes)
    os2_table = struct.pack(
        ">HhHHh" "hhhhhhhhhhh" "10B" "IIII" "4s" "HHH" "hhhHH" "II" "hhHHH",
        4,           # version
        900,         # xAvgCharWidth
        400,         # usWeightClass
        5,           # usWidthClass
        0,           # fsType
        650, 600, 0, 75,   # subscript
        650, 600, 0, 350,  # superscript
        50, 300,     # strikeout
        0,           # sFamilyClass
        2, 0, 5, 0, 0, 0, 0, 0, 0, 0,  # panose
        1, 0, 0, 0,  # ulUnicodeRange
        b"LKPT",     # achVendID
        0x0040,      # fsSelection (REGULAR)
        0x0020, 0x0044,  # usFirstCharIndex, usLastCharIndex
        ASCENT, DESCENT, 0,  # sTypoAscender, sTypoDescender, sTypoLineGap
        ASCENT, -DESCENT,    # usWinAscent, usWinDescent
        1, 0,        # ulCodePageRange
        500, 700, 0, 0x0020, 2,  # sxHeight, sCapHeight, usDefaultChar, usBreakChar, usMaxContext
    )
    assert len(os2_table) == 96

    # 7. post (version 3.0, 32 bytes)
    post_table = struct.pack(">IihhIIIII", 0x00030000, 0, -100, 50, 0, 0, 0, 0, 0)
    assert len(post_table) == 32

    # 8. name (Platform 1 Mac Roman + Platform 3 Windows Unicode BMP)
    family = "M9cTestFont"
    subfamily = "Regular"
    full_name = "M9cTestFont Regular"
    ps_name = "M9cTestFont-Regular"
    unique_id = "Lakeport-M9cTestFont-1.0"
    version_str = "Version 1.000"
    name_entries = [
        (1, family),
        (2, subfamily),
        (3, unique_id),
        (4, full_name),
        (5, version_str),
        (6, ps_name),
    ]
    records = []
    str_blob = bytearray()
    for (nid, text) in name_entries:
        b = text.encode("ascii")
        records.append((1, 0, 0, nid, len(b), len(str_blob)))
        str_blob += b
    for (nid, text) in name_entries:
        b = text.encode("utf-16-be")
        records.append((3, 1, 0x0409, nid, len(b), len(str_blob)))
        str_blob += b
    records.sort(key=lambda r: (r[0], r[1], r[2], r[3]))
    str_offset = 6 + 12 * len(records)
    name_table = struct.pack(">HHH", 0, len(records), str_offset)
    for r in records:
        name_table += struct.pack(">HHHHHH", *r)
    name_table += bytes(str_blob)

    # 9. cmap (format 4 subtable shared by Platform 0/3 and Platform 3/1)
    # Map 0x20..0x40 and 0x45..0x7E to space (gid 1) and 0x41..0x44 to A..D so
    # Pango/DirectWrite/CoreText sample-string metrics never fall back to system Sans!
    # Using idDelta with a single-codepoint range or idRangeOffset=0:
    # For range [s..e] mapping all codepoints to gid 1, only single-codepoint or sequential works with idRangeOffset=0,
    # so use glyphIdArray via idRangeOffset for the filler ranges, or just map 0x20..0x40 and 0x45..0x7E via glyphIdArray.
    g_space = gmap["space"]
    segs = [
        (0x0020, 0x0040, 0, [g_space] * (0x0040 - 0x0020 + 1)),
        (0x0041, 0x0044, (g_A - 0x0041) & 0xFFFF, None),
        (0x0045, 0x007E, 0, [g_space] * (0x007E - 0x0045 + 1)),
        (0xFFFF, 0xFFFF, 1, None),
    ]
    seg_cnt = len(segs)
    seg_cnt_x2 = seg_cnt * 2
    search_range = 8  # 2 * 2^floor(log2(4))
    entry_sel = 2
    range_shift = seg_cnt_x2 - search_range
    glyph_id_array = bytearray()
    id_range_offs = []
    for i, (sc, ec, delta, arr) in enumerate(segs):
        if arr is None:
            id_range_offs.append(0)
        else:
            # Offset in bytes from this idRangeOffset entry to its start in glyphIdArray
            rem_slots = seg_cnt - i
            id_range_offs.append(rem_slots * 2 + len(glyph_id_array))
            for g in arr:
                glyph_id_array += struct.pack(">H", g)
    fmt4 = struct.pack(">HHHHHHH", 4, 0, 0, seg_cnt_x2, search_range, entry_sel, range_shift)
    fmt4 += b"".join(struct.pack(">H", s[1]) for s in segs)
    fmt4 += struct.pack(">H", 0)
    fmt4 += b"".join(struct.pack(">H", s[0]) for s in segs)
    fmt4 += b"".join(struct.pack(">H", s[2]) for s in segs)
    fmt4 += b"".join(struct.pack(">H", o) for o in id_range_offs)
    fmt4 += bytes(glyph_id_array)
    fmt4 = struct.pack(">HH", 4, len(fmt4)) + fmt4[4:]

    cmap_hdr = struct.pack(">HH", 0, 2)
    sub_off = 4 + 2 * 8
    cmap_table = (
        cmap_hdr
        + struct.pack(">HHI", 0, 3, sub_off)
        + struct.pack(">HHI", 3, 1, sub_off)
        + fmt4
    )

    # 10. COLR v0
    base_records = bytearray()
    layer_records = bytearray()
    layer_idx = 0
    for base_gid in sorted(colr_map.keys()):
        layers = colr_map[base_gid]
        base_records += struct.pack(">HHH", base_gid, layer_idx, len(layers))
        for (lgid, pal_entry) in layers:
            layer_records += struct.pack(">HH", lgid, pal_entry)
            layer_idx += 1
    base_off = 14
    layer_off = base_off + len(base_records)
    colr_table = (
        struct.pack(">HHIIH", 0, len(colr_map), base_off, layer_off, layer_idx)
        + bytes(base_records)
        + bytes(layer_records)
    )

    # 11. CPAL v1 (3 palettes x 4 entries, BGRA order)
    def hex_bgra(h):
        r = int(h[1:3], 16)
        g = int(h[3:5], 16)
        b = int(h[5:7], 16)
        return bytes([b, g, r, 0xFF])

    palettes = [
        ["#1e3a8a", "#38bdf8", "#facc15", "#f43f5e"],  # 0: normal
        ["#065f46", "#34d399", "#fb923c", "#6366f1"],  # 1: light (0x0001)
        ["#93c5fd", "#a855f7", "#22d3ee", "#fbbf24"],  # 2: dark  (0x0002)
    ]
    pal_types = [0x0000, 0x0001, 0x0002]
    num_entries = 4
    num_palettes = len(palettes)
    num_records = num_entries * num_palettes
    # CPAL v1 header: 12 bytes + 2*num_palettes colorRecordIndices + 3*4 bytes v1 offsets = 12 + 6 + 12 = 30
    color_records_off = 12 + 2 * num_palettes + 12
    pal_types_off = color_records_off + 4 * num_records
    cpal_table = struct.pack(">HHHHI", 1, num_entries, num_palettes, num_records, color_records_off)
    for i in range(num_palettes):
        cpal_table += struct.pack(">H", i * num_entries)
    cpal_table += struct.pack(">III", pal_types_off, 0, 0)
    for pal in palettes:
        for h in pal:
            cpal_table += hex_bgra(h)
    for pt in pal_types:
        cpal_table += struct.pack(">I", pt)

    # 12. GSUB (v1.0)
    def build_coverage(gids):
        # Format 1 Coverage (sorted gids)
        return struct.pack(">HH", 1, len(gids)) + b"".join(struct.pack(">H", g) for g in gids)

    def build_single_subst(pairs):
        # Format 2 SingleSubst
        pairs = sorted(pairs, key=lambda p: p[0])
        cov = build_coverage([p[0] for p in pairs])
        cov_off = 6 + 2 * len(pairs)
        sub = struct.pack(">HHH", 2, cov_off, len(pairs))
        sub += b"".join(struct.pack(">H", p[1]) for p in pairs)
        sub += cov
        return build_lookup(1, [sub])

    def build_alt_subst(entries):
        # Format 1 AlternateSubst: entries = [(src_gid, [alt1, alt2, ...]), ...]
        entries = sorted(entries, key=lambda e: e[0])
        cov = build_coverage([e[0] for e in entries])
        alt_sets = []
        for (_, alts) in entries:
            alt_sets.append(struct.pack(">H", len(alts)) + b"".join(struct.pack(">H", a) for a in alts))
        cov_off = 6 + 2 * len(entries)
        cur = cov_off + len(cov)
        alt_offs = []
        for aset in alt_sets:
            alt_offs.append(cur)
            cur += len(aset)
        sub = struct.pack(">HHH", 1, cov_off, len(entries))
        sub += b"".join(struct.pack(">H", o) for o in alt_offs)
        sub += cov + b"".join(alt_sets)
        return build_lookup(3, [sub])

    def build_lookup(ltype, subtables):
        hdr_len = 6 + 2 * len(subtables)
        offs = []
        cur = hdr_len
        for st in subtables:
            offs.append(cur)
            cur += len(st)
        return struct.pack(">HHH", ltype, 0, len(subtables)) + b"".join(struct.pack(">H", o) for o in offs) + b"".join(subtables)

    # Features MUST be sorted alphabetically by 4-byte tag!
    features_spec = [
        (b"cswh", build_alt_subst([(g_D, [g_D_cswh1, g_D_cswh2])])),
        (b"cv01", build_alt_subst([(g_A, [g_A_cv01_1, g_A_cv01_2])])),
        (b"cv02", build_single_subst([(g_B, g_B_cv02)])),
        (b"hist", build_single_subst([(g_A, g_A_hist)])),
        (b"nalt", build_alt_subst([(g_A, [g_A_nalt1, g_A_nalt2])])),
        (b"ornm", build_alt_subst([(g_A, [g_A_ornm1, g_A_ornm2])])),
        (b"salt", build_alt_subst([(g_A, [g_A_salt1, g_A_salt2, g_A_salt3])])),
        (b"ss01", build_single_subst([(g_A, g_A_ss01)])),
        (b"ss02", build_single_subst([(g_B, g_B_ss02)])),
        (b"swsh", build_alt_subst([(g_A, [g_A_swsh1, g_A_swsh2])])),
    ]
    n_feat = len(features_spec)

    # ScriptList: DFLT + latn, both pointing to a default LangSys enabling all features
    lang_sys = struct.pack(">HHH", 0, 0xFFFF, n_feat) + b"".join(struct.pack(">H", i) for i in range(n_feat))
    script_tbl = struct.pack(">HH", 4, 0) + lang_sys
    # ScriptList header: count(2) + 2 records * 6 bytes = 14 bytes
    dflt_off = 2 + 2 * 6
    latn_off = dflt_off + len(script_tbl)
    script_list = (
        struct.pack(">H", 2)
        + b"DFLT" + struct.pack(">H", dflt_off)
        + b"latn" + struct.pack(">H", latn_off)
        + script_tbl
        + script_tbl
    )

    # FeatureList
    feat_hdr_len = 2 + 6 * n_feat
    feat_tables = []
    feat_recs = bytearray()
    cur = feat_hdr_len
    for i, (tag, _) in enumerate(features_spec):
        ftbl = struct.pack(">HHH", 0, 1, i)  # featureParams=0, lookupCount=1, lookupIdx=i
        feat_recs += tag + struct.pack(">H", cur)
        feat_tables.append(ftbl)
        cur += len(ftbl)
    feature_list = struct.pack(">H", n_feat) + bytes(feat_recs) + b"".join(feat_tables)

    # LookupList
    lk_hdr_len = 2 + 2 * n_feat
    lk_offs = []
    cur = lk_hdr_len
    for (_, ltbl) in features_spec:
        lk_offs.append(cur)
        cur += len(ltbl)
    lookup_list = struct.pack(">H", n_feat) + b"".join(struct.pack(">H", o) for o in lk_offs) + b"".join(l for (_, l) in features_spec)

    sl_off = 10
    fl_off = sl_off + len(script_list)
    ll_off = fl_off + len(feature_list)
    gsub_table = struct.pack(">IHHH", 0x00010000, sl_off, fl_off, ll_off) + script_list + feature_list + lookup_list

    # Assemble SFNT
    tables = {
        b"COLR": colr_table,
        b"CPAL": cpal_table,
        b"GSUB": gsub_table,
        b"OS/2": os2_table,
        b"cmap": cmap_table,
        b"glyf": glyf_table,
        b"head": head_table,
        b"hhea": hhea_table,
        b"hmtx": hmtx_table,
        b"loca": loca_table,
        b"maxp": maxp_table,
        b"name": name_table,
        b"post": post_table,
    }
    tags = sorted(tables.keys())
    nt = len(tags)
    es = 0
    sr = 1
    while sr * 2 <= nt:
        sr *= 2
        es += 1
    sr *= 16
    rs = nt * 16 - sr

    sfnt_hdr = struct.pack(">IHHHH", 0x00010000, nt, sr, es, rs)
    dir_len = 12 + 16 * nt
    cur = dir_len
    dir_entries = bytearray()
    body = bytearray()
    head_offset_in_file = 0

    for tag in tags:
        raw = tables[tag]
        padded = pad4(raw)
        csum = table_checksum(raw)
        if tag == b"head":
            head_offset_in_file = cur
        dir_entries += tag + struct.pack(">III", csum, cur, len(raw))
        body += padded
        cur += len(padded)

    sfnt = bytearray(sfnt_hdr + bytes(dir_entries) + bytes(body))
    full_csum = table_checksum(bytes(sfnt))
    adj = (0xB1B0AFBA - full_csum) & 0xFFFFFFFF
    sfnt[head_offset_in_file + 8 : head_offset_in_file + 12] = struct.pack(">I", adj)
    return bytes(sfnt)


def main():
    if len(sys.argv) != 2:
        print("usage: gen_m9c_test_font.py <out.ttf>", file=sys.stderr)
        sys.exit(2)
    data = build_font()
    with open(sys.argv[1], "wb") as f:
        f.write(data)
    print(f"wrote {sys.argv[1]} ({len(data)} bytes)")


if __name__ == "__main__":
    main()
