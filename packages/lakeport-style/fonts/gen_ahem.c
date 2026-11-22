/*
 * Deterministic pure-C OpenType/TrueType generator for W3C WPT Ahem.ttf.
 *
 * Emits a strict sfnt 0x00010000 TrueType font with:
 *   - unitsPerEm = 1000
 *   - hhea: ascent = 800, descent = -200, lineGap = 0
 *   - OS/2 v4: sTypoAscender = 800, sTypoDescender = -200, sTypoLineGap = 0,
 *     usWinAscent = 800, usWinDescent = 200, sxHeight = 800, sCapHeight = 800,
 *     usWeightClass = 400, usWidthClass = 5, fsSelection = 0x00C0, achVendID = "LKPT"
 *   - Advance width = 1000, lsb = 0 for all glyphs (.notdef + mapped codepoints)
 *   - cmap Format 4 (Platform 0/3 and Platform 3/1) mapping 0x20..0x7E, U+00A0,
 *     U+00C9, U+2002..U+200B, and U+2588
 *   - Clockwise TrueType contours:
 *       * U+0020, U+00A0, U+2002..U+200B: empty glyph
 *       * 'p' (U+0070): [0..1000, -200..0]
 *       * 'É' (U+00C9): [0..1000, 0..800]
 *       * .notdef and all other mapped glyphs: [0..1000, -200..800]
 */

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    uint8_t *data;
    size_t len;
    size_t cap;
} Buf;

static void buf_init(Buf *b) {
    b->data = NULL;
    b->len = 0;
    b->cap = 0;
}

static void buf_free(Buf *b) {
    free(b->data);
    b->data = NULL;
    b->len = 0;
    b->cap = 0;
}

static void buf_reserve(Buf *b, size_t extra) {
    if (b->len + extra <= b->cap) return;
    size_t ncap = b->cap ? b->cap * 2 : 256;
    while (ncap < b->len + extra) ncap *= 2;
    uint8_t *p = (uint8_t *)realloc(b->data, ncap);
    if (!p) {
        fprintf(stderr, "out of memory\n");
        exit(1);
    }
    b->data = p;
    b->cap = ncap;
}

static void put_u8(Buf *b, uint8_t v) {
    buf_reserve(b, 1);
    b->data[b->len++] = v;
}

static void put_bytes(Buf *b, const void *src, size_t n) {
    if (n == 0) return;
    buf_reserve(b, n);
    memcpy(b->data + b->len, src, n);
    b->len += n;
}

static void put_u16(Buf *b, uint16_t v) {
    put_u8(b, (uint8_t)(v >> 8));
    put_u8(b, (uint8_t)(v & 0xFFu));
}

static void put_i16(Buf *b, int16_t v) {
    put_u16(b, (uint16_t)v);
}

static void put_u32(Buf *b, uint32_t v) {
    put_u8(b, (uint8_t)(v >> 24));
    put_u8(b, (uint8_t)((v >> 16) & 0xFFu));
    put_u8(b, (uint8_t)((v >> 8) & 0xFFu));
    put_u8(b, (uint8_t)(v & 0xFFu));
}

static void put_u64(Buf *b, uint64_t v) {
    put_u32(b, (uint32_t)(v >> 32));
    put_u32(b, (uint32_t)(v & 0xFFFFFFFFu));
}

static void pad4(Buf *b) {
    while ((b->len & 3u) != 0u) {
        put_u8(b, 0);
    }
}

static uint32_t calc_checksum(const uint8_t *data, size_t len) {
    uint32_t sum = 0;
    size_t i = 0;
    while (i + 4 <= len) {
        uint32_t w = ((uint32_t)data[i] << 24) |
                     ((uint32_t)data[i + 1] << 16) |
                     ((uint32_t)data[i + 2] << 8) |
                     (uint32_t)data[i + 3];
        sum += w;
        i += 4;
    }
    if (i < len) {
        uint32_t w = 0;
        for (size_t k = 0; k < 4; k++) {
            w <<= 8;
            if (i + k < len) w |= data[i + k];
        }
        sum += w;
    }
    return sum;
}

/*
 * Glyph ID assignment (total 109 glyphs: 0..108):
 *   0       : .notdef           -> full-em [0..1000, -200..800]
 *   1..95   : U+0020..U+007E
 *               1  (U+0020 ' ') -> empty
 *               81 (U+0070 'p') -> below-baseline [0..1000, -200..0]
 *               others          -> full-em [0..1000, -200..800]
 *   96      : U+00A0 (NBSP)     -> empty
 *   97      : U+00C9 ('É')      -> above-baseline [0..1000, 0..800]
 *   98..107 : U+2002..U+200B    -> empty
 *   108     : U+2588 ('█')      -> full-em [0..1000, -200..800]
 */
#define NUM_GLYPHS 109u

typedef enum {
    GLYPH_EMPTY = 0,
    GLYPH_FULL = 1,
    GLYPH_BELOW = 2,
    GLYPH_ABOVE = 3
} GlyphShape;

static GlyphShape glyph_shape(uint16_t gid) {
    if (gid == 1u || gid == 96u || (gid >= 98u && gid <= 107u)) {
        return GLYPH_EMPTY;
    }
    if (gid == 81u) { /* 'p' = 0x70 = 1 + (0x70 - 0x20) = 81 */
        return GLYPH_BELOW;
    }
    if (gid == 97u) { /* U+00C9 'É' */
        return GLYPH_ABOVE;
    }
    return GLYPH_FULL;
}

static void append_rect_glyph(Buf *glyf, int16_t x0, int16_t y0, int16_t x1, int16_t y1) {
    /* Clockwise TrueType contour: (x0,y0) -> (x0,y1) -> (x1,y1) -> (x1,y0) */
    put_i16(glyf, 1);    /* numberOfContours */
    put_i16(glyf, x0);   /* xMin */
    put_i16(glyf, y0);   /* yMin */
    put_i16(glyf, x1);   /* xMax */
    put_i16(glyf, y1);   /* yMax */
    put_u16(glyf, 3);    /* endPtsOfContours[0] = 3 (4 points) */
    put_u16(glyf, 0);    /* instructionLength = 0 */
    /* 4 flags: ON_CURVE_POINT (0x01), signed int16 deltas for both X and Y */
    put_u8(glyf, 0x01);
    put_u8(glyf, 0x01);
    put_u8(glyf, 0x01);
    put_u8(glyf, 0x01);
    /* X deltas: x0, 0, x1 - x0, 0 */
    put_i16(glyf, x0);
    put_i16(glyf, 0);
    put_i16(glyf, (int16_t)(x1 - x0));
    put_i16(glyf, 0);
    /* Y deltas: y0, y1 - y0, 0, y0 - y1 */
    put_i16(glyf, y0);
    put_i16(glyf, (int16_t)(y1 - y0));
    put_i16(glyf, 0);
    put_i16(glyf, (int16_t)(y0 - y1));
    pad4(glyf);
}

static void build_glyf_and_loca(Buf *glyf, Buf *loca) {
    for (uint16_t g = 0; g < NUM_GLYPHS; g++) {
        put_u32(loca, (uint32_t)glyf->len);
        switch (glyph_shape(g)) {
            case GLYPH_EMPTY:
                break;
            case GLYPH_BELOW:
                append_rect_glyph(glyf, 0, -200, 1000, 0);
                break;
            case GLYPH_ABOVE:
                append_rect_glyph(glyf, 0, 0, 1000, 800);
                break;
            case GLYPH_FULL:
                append_rect_glyph(glyf, 0, -200, 1000, 800);
                break;
        }
    }
    put_u32(loca, (uint32_t)glyf->len);
}

static void build_head(Buf *b) {
    put_u16(b, 1);                      /* majorVersion */
    put_u16(b, 0);                      /* minorVersion */
    put_u32(b, 0x00010000u);            /* fontRevision = 1.0 */
    put_u32(b, 0);                      /* checkSumAdjustment (filled later) */
    put_u32(b, 0x5F0F3CF5u);            /* magicNumber */
    put_u16(b, 0x000Bu);                /* flags: baseline y=0, lsb x=0, int ppem */
    put_u16(b, 1000u);                  /* unitsPerEm */
    put_u64(b, 0x00000000D696C380ULL);  /* created (fixed deterministic Mac epoch) */
    put_u64(b, 0x00000000D696C380ULL);  /* modified */
    put_i16(b, 0);                      /* xMin */
    put_i16(b, -200);                   /* yMin */
    put_i16(b, 1000);                   /* xMax */
    put_i16(b, 800);                    /* yMax */
    put_u16(b, 0);                      /* macStyle */
    put_u16(b, 8);                      /* lowestRecPPEM */
    put_i16(b, 2);                      /* fontDirectionHint */
    put_i16(b, 1);                      /* indexToLocFormat = 1 (long 32-bit loca) */
    put_i16(b, 0);                      /* glyphDataFormat */
}

static void build_hhea(Buf *b) {
    put_u16(b, 1);            /* majorVersion */
    put_u16(b, 0);            /* minorVersion */
    put_i16(b, 800);          /* ascender */
    put_i16(b, -200);         /* descender */
    put_i16(b, 0);            /* lineGap */
    put_u16(b, 1000);         /* advanceWidthMax */
    put_i16(b, 0);            /* minLeftSideBearing */
    put_i16(b, 0);            /* minRightSideBearing */
    put_i16(b, 1000);         /* xMaxExtent */
    put_i16(b, 1);            /* caretSlopeRise */
    put_i16(b, 0);            /* caretSlopeRun */
    put_i16(b, 0);            /* caretOffset */
    put_i16(b, 0);            /* reserved0 */
    put_i16(b, 0);            /* reserved1 */
    put_i16(b, 0);            /* reserved2 */
    put_i16(b, 0);            /* reserved3 */
    put_i16(b, 0);            /* metricDataFormat */
    put_u16(b, NUM_GLYPHS);   /* numberOfHMetrics */
}

static void build_hmtx(Buf *b) {
    for (uint16_t g = 0; g < NUM_GLYPHS; g++) {
        put_u16(b, 1000); /* advanceWidth = 1000 */
        put_i16(b, 0);    /* lsb = 0 */
    }
}

static void build_maxp(Buf *b) {
    put_u32(b, 0x00010000u);  /* version 1.0 */
    put_u16(b, NUM_GLYPHS);   /* numGlyphs */
    put_u16(b, 4);            /* maxPoints */
    put_u16(b, 1);            /* maxContours */
    put_u16(b, 0);            /* maxCompositePoints */
    put_u16(b, 0);            /* maxCompositeContours */
    put_u16(b, 1);            /* maxZones */
    put_u16(b, 0);            /* maxTwilightPoints */
    put_u16(b, 0);            /* maxStorage */
    put_u16(b, 0);            /* maxFunctionDefs */
    put_u16(b, 0);            /* maxInstructionDefs */
    put_u16(b, 0);            /* maxStackElements */
    put_u16(b, 0);            /* maxSizeOfInstructions */
    put_u16(b, 0);            /* maxComponentElements */
    put_u16(b, 0);            /* maxComponentDepth */
}

static void build_os2(Buf *b) {
    static const uint8_t panose[10] = {2, 0, 5, 9, 0, 0, 0, 0, 0, 0};
    put_u16(b, 4);            /* version 4 (96 bytes) */
    put_i16(b, 1000);         /* xAvgCharWidth */
    put_u16(b, 400);          /* usWeightClass = Normal */
    put_u16(b, 5);            /* usWidthClass = Medium */
    put_u16(b, 0);            /* fsType = Installable */
    put_i16(b, 650);          /* ySubscriptXSize */
    put_i16(b, 600);          /* ySubscriptYSize */
    put_i16(b, 0);            /* ySubscriptXOffset */
    put_i16(b, 75);           /* ySubscriptYOffset */
    put_i16(b, 650);          /* ySuperscriptXSize */
    put_i16(b, 600);          /* ySuperscriptYSize */
    put_i16(b, 0);            /* ySuperscriptXOffset */
    put_i16(b, 350);          /* ySuperscriptYOffset */
    put_i16(b, 50);           /* yStrikeoutSize */
    put_i16(b, 300);          /* yStrikeoutPosition */
    put_i16(b, 0);            /* sFamilyClass */
    put_bytes(b, panose, 10); /* panose[10] */
    put_u32(b, 0x80000003u);  /* ulUnicodeRange1: Basic Latin, Latin-1, Gen Punct */
    put_u32(b, 0x00000020u);  /* ulUnicodeRange2: Block Elements */
    put_u32(b, 0);            /* ulUnicodeRange3 */
    put_u32(b, 0);            /* ulUnicodeRange4 */
    put_bytes(b, "LKPT", 4);  /* achVendID */
    put_u16(b, 0x00C0u);      /* fsSelection: REGULAR (0x40) | USE_TYPO_METRICS (0x80) */
    put_u16(b, 0x0020u);      /* usFirstCharIndex */
    put_u16(b, 0x2588u);      /* usLastCharIndex */
    put_i16(b, 800);          /* sTypoAscender */
    put_i16(b, -200);         /* sTypoDescender */
    put_i16(b, 0);            /* sTypoLineGap */
    put_u16(b, 800);          /* usWinAscent */
    put_u16(b, 200);          /* usWinDescent */
    put_u32(b, 0x00000001u);  /* ulCodePageRange1: Latin 1 */
    put_u32(b, 0);            /* ulCodePageRange2 */
    put_i16(b, 800);          /* sxHeight */
    put_i16(b, 800);          /* sCapHeight */
    put_u16(b, 0);            /* usDefaultChar */
    put_u16(b, 0x0020u);      /* usBreakChar */
    put_u16(b, 0);            /* usMaxContext */
}

static void build_cmap(Buf *b) {
    /*
     * 6 sorted Format 4 segments:
     *   0: 0x0020..0x007E -> gid 1..95
     *   1: 0x00A0..0x00A0 -> gid 96
     *   2: 0x00C9..0x00C9 -> gid 97
     *   3: 0x2002..0x200B -> gid 98..107
     *   4: 0x2588..0x2588 -> gid 108
     *   5: 0xFFFF..0xFFFF -> sentinel (delta = 1)
     */
    static const uint16_t start_code[6] = {0x0020u, 0x00A0u, 0x00C9u, 0x2002u, 0x2588u, 0xFFFFu};
    static const uint16_t end_code[6]   = {0x007Eu, 0x00A0u, 0x00C9u, 0x200Bu, 0x2588u, 0xFFFFu};
    static const uint16_t first_gid[6]  = {1u,      96u,     97u,     98u,     108u,    0u};

    put_u16(b, 0);   /* version */
    put_u16(b, 2);   /* numTables */
    /* Platform 0 (Unicode), Encoding 3 (Unicode 2.0+ BMP) */
    put_u16(b, 0);
    put_u16(b, 3);
    put_u32(b, 20);
    /* Platform 3 (Windows), Encoding 1 (Unicode BMP) */
    put_u16(b, 3);
    put_u16(b, 1);
    put_u32(b, 20);

    /* Format 4 subtable (16 + 8 * 6 = 64 bytes) */
    put_u16(b, 4);   /* format */
    put_u16(b, 64);  /* length */
    put_u16(b, 0);   /* language */
    put_u16(b, 12);  /* segCountX2 = 6 * 2 */
    put_u16(b, 8);   /* searchRange = 2 * 2^floor(log2(6)) = 8 */
    put_u16(b, 2);   /* entrySelector = floor(log2(6)) = 2 */
    put_u16(b, 4);   /* rangeShift = 12 - 8 = 4 */

    for (int i = 0; i < 6; i++) put_u16(b, end_code[i]);
    put_u16(b, 0); /* reservedPad */
    for (int i = 0; i < 6; i++) put_u16(b, start_code[i]);
    for (int i = 0; i < 6; i++) {
        uint16_t delta = (i == 5) ? 1u : (uint16_t)(first_gid[i] - start_code[i]);
        put_u16(b, delta);
    }
    for (int i = 0; i < 6; i++) put_u16(b, 0); /* idRangeOffset */
}

static void build_name(Buf *b) {
    static const struct {
        uint16_t name_id;
        const char *str;
    } entries[6] = {
        {1, "Ahem"},
        {2, "Regular"},
        {3, "Ahem"},
        {4, "Ahem"},
        {5, "Version 1.0"},
        {6, "Ahem"},
    };

    Buf pool;
    buf_init(&pool);

    uint16_t mac_off[6], mac_len[6];
    uint16_t win_off[6], win_len[6];

    for (int i = 0; i < 6; i++) {
        size_t slen = strlen(entries[i].str);
        mac_off[i] = (uint16_t)pool.len;
        mac_len[i] = (uint16_t)slen;
        put_bytes(&pool, entries[i].str, slen);
    }
    for (int i = 0; i < 6; i++) {
        size_t slen = strlen(entries[i].str);
        win_off[i] = (uint16_t)pool.len;
        win_len[i] = (uint16_t)(slen * 2u);
        for (size_t k = 0; k < slen; k++) {
            put_u8(&pool, 0);
            put_u8(&pool, (uint8_t)entries[i].str[k]);
        }
    }

    const uint16_t rec_count = 12;
    const uint16_t str_offset = (uint16_t)(6u + rec_count * 12u);

    put_u16(b, 0);          /* format */
    put_u16(b, rec_count);  /* count */
    put_u16(b, str_offset); /* stringOffset */

    /* Sorted by (platformID, encodingID, languageID, nameID): Platform 1 first, then Platform 3 */
    for (int i = 0; i < 6; i++) {
        put_u16(b, 1); /* Mac */
        put_u16(b, 0); /* Roman */
        put_u16(b, 0); /* English */
        put_u16(b, entries[i].name_id);
        put_u16(b, mac_len[i]);
        put_u16(b, mac_off[i]);
    }
    for (int i = 0; i < 6; i++) {
        put_u16(b, 3);      /* Windows */
        put_u16(b, 1);      /* Unicode BMP */
        put_u16(b, 0x0409); /* en-US */
        put_u16(b, entries[i].name_id);
        put_u16(b, win_len[i]);
        put_u16(b, win_off[i]);
    }

    put_bytes(b, pool.data, pool.len);
    buf_free(&pool);
}

static void build_post(Buf *b) {
    put_u32(b, 0x00030000u); /* format 3.0 */
    put_u32(b, 0);           /* italicAngle */
    put_i16(b, -100);        /* underlinePosition */
    put_i16(b, 50);          /* underlineThickness */
    put_u32(b, 1);           /* isFixedPitch = 1 */
    put_u32(b, 0);           /* minMemType42 */
    put_u32(b, 0);           /* maxMemType42 */
    put_u32(b, 0);           /* minMemType1 */
    put_u32(b, 0);           /* maxMemType1 */
}

static uint32_t tag_u32(const char t[4]) {
    return ((uint32_t)(uint8_t)t[0] << 24) |
           ((uint32_t)(uint8_t)t[1] << 16) |
           ((uint32_t)(uint8_t)t[2] << 8) |
           (uint32_t)(uint8_t)t[3];
}

int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "usage: %s <output.ttf>\n", argv[0]);
        return 2;
    }

    Buf t_os2, t_cmap, t_glyf, t_head, t_hhea, t_hmtx, t_loca, t_maxp, t_name, t_post;
    buf_init(&t_os2);
    buf_init(&t_cmap);
    buf_init(&t_glyf);
    buf_init(&t_head);
    buf_init(&t_hhea);
    buf_init(&t_hmtx);
    buf_init(&t_loca);
    buf_init(&t_maxp);
    buf_init(&t_name);
    buf_init(&t_post);

    build_os2(&t_os2);
    build_cmap(&t_cmap);
    build_glyf_and_loca(&t_glyf, &t_loca);
    build_head(&t_head);
    build_hhea(&t_hhea);
    build_hmtx(&t_hmtx);
    build_maxp(&t_maxp);
    build_name(&t_name);
    build_post(&t_post);

    /* Strictly sorted by 4-byte ASCII tag: OS/2, cmap, glyf, head, hhea, hmtx, loca, maxp, name, post */
    struct {
        const char *tag;
        Buf *buf;
        uint32_t offset;
        uint32_t length;
        uint32_t checksum;
    } tables[10] = {
        {"OS/2", &t_os2,  0, 0, 0},
        {"cmap", &t_cmap, 0, 0, 0},
        {"glyf", &t_glyf, 0, 0, 0},
        {"head", &t_head, 0, 0, 0},
        {"hhea", &t_hhea, 0, 0, 0},
        {"hmtx", &t_hmtx, 0, 0, 0},
        {"loca", &t_loca, 0, 0, 0},
        {"maxp", &t_maxp, 0, 0, 0},
        {"name", &t_name, 0, 0, 0},
        {"post", &t_post, 0, 0, 0},
    };

    const uint16_t num_tables = 10;
    uint32_t cur_offset = 12u + (uint32_t)num_tables * 16u; /* 172 */
    size_t head_offset = 0;

    for (int i = 0; i < 10; i++) {
        tables[i].length = (uint32_t)tables[i].buf->len;
        tables[i].checksum = calc_checksum(tables[i].buf->data, tables[i].buf->len);
        tables[i].offset = cur_offset;
        if (strcmp(tables[i].tag, "head") == 0) {
            head_offset = cur_offset;
        }
        pad4(tables[i].buf);
        cur_offset += (uint32_t)tables[i].buf->len;
    }

    Buf out;
    buf_init(&out);

    /* Offset table: numTables = 10 -> searchRange = 128, entrySelector = 3, rangeShift = 32 */
    put_u32(&out, 0x00010000u);
    put_u16(&out, num_tables);
    put_u16(&out, 128u);
    put_u16(&out, 3u);
    put_u16(&out, 32u);

    for (int i = 0; i < 10; i++) {
        put_u32(&out, tag_u32(tables[i].tag));
        put_u32(&out, tables[i].checksum);
        put_u32(&out, tables[i].offset);
        put_u32(&out, tables[i].length);
    }

    for (int i = 0; i < 10; i++) {
        put_bytes(&out, tables[i].buf->data, tables[i].buf->len);
    }

    /* Patch head.checkSumAdjustment = 0xB1B0AFBA - totalChecksum */
    uint32_t total_sum = calc_checksum(out.data, out.len);
    uint32_t adj = 0xB1B0AFBAu - total_sum;
    out.data[head_offset + 8]  = (uint8_t)(adj >> 24);
    out.data[head_offset + 9]  = (uint8_t)((adj >> 16) & 0xFFu);
    out.data[head_offset + 10] = (uint8_t)((adj >> 8) & 0xFFu);
    out.data[head_offset + 11] = (uint8_t)(adj & 0xFFu);

    FILE *fp = fopen(argv[1], "wb");
    if (!fp) {
        perror("fopen");
        return 1;
    }
    if (fwrite(out.data, 1, out.len, fp) != out.len) {
        perror("fwrite");
        fclose(fp);
        return 1;
    }
    if (fclose(fp) != 0) {
        perror("fclose");
        return 1;
    }

    for (int i = 0; i < 10; i++) buf_free(tables[i].buf);
    buf_free(&out);
    return 0;
}
