#!/usr/bin/env node
/**
 * Deterministic OpenType/TrueType generator for W3C-compatible Ahem.ttf.
 *
 * Metrics:
 *   - unitsPerEm = 1000
 *   - ascent = 800, descent = -200, lineGap = 0
 *   - OS/2 sTypoAscender = 800, sTypoDescender = -200, sTypoLineGap = 0
 *   - OS/2 usWinAscent = 800, usWinDescent = 200
 *   - advanceWidth = 1000 for all ASCII 0x20..0x7E and U+00C9 ('É')
 *   - Glyphs:
 *       0 (.notdef): (0,-200)..(1000,800) full 1em x 1em block
 *       1 (' ' 0x20): blank contourless space (advanceWidth = 1000)
 *       2 ('X' & printable ASCII): (0,-200)..(1000,800) full 1em x 1em solid block
 *       3 ('p' 0x70): (0,-200)..(1000,0) descender bar
 *       4 ('E' 0x45, 'É' 0xC9): (0,0)..(1000,800) ascender bar
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DEFAULT_OUT = path.resolve(__dirname, '../assets/fonts/Ahem.ttf');

function pad4(buf) {
  const rem = buf.length % 4;
  if (rem === 0) return buf;
  return Buffer.concat([buf, Buffer.alloc(4 - rem, 0)]);
}

function tableChecksum(buf) {
  const padded = pad4(buf);
  let sum = 0;
  for (let i = 0; i < padded.length; i += 4) {
    sum = (sum + padded.readUInt32BE(i)) >>> 0;
  }
  return sum;
}

function buildRectGlyph(xMin, yMin, xMax, yMax) {
  // Clockwise TrueType contour: (xMin,yMin) -> (xMin,yMax) -> (xMax,yMax) -> (xMax,yMin)
  // 34 bytes raw, padded to 36 bytes for 4-byte loca alignment.
  const b = Buffer.alloc(36, 0);
  let o = 0;
  b.writeInt16BE(1, o); o += 2;        // numberOfContours = 1
  b.writeInt16BE(xMin, o); o += 2;
  b.writeInt16BE(yMin, o); o += 2;
  b.writeInt16BE(xMax, o); o += 2;
  b.writeInt16BE(yMax, o); o += 2;
  b.writeUInt16BE(3, o); o += 2;       // endPtsOfContours[0] = 3 (4 points)
  b.writeUInt16BE(0, o); o += 2;       // instructionLength = 0
  // 4 flags: ON_CURVE_POINT (0x01), 16-bit signed x and y deltas
  b[o++] = 0x01;
  b[o++] = 0x01;
  b[o++] = 0x01;
  b[o++] = 0x01;
  // x deltas: xMin, 0, xMax - xMin, 0
  b.writeInt16BE(xMin, o); o += 2;
  b.writeInt16BE(0, o); o += 2;
  b.writeInt16BE(xMax - xMin, o); o += 2;
  b.writeInt16BE(0, o); o += 2;
  // y deltas: yMin, yMax - yMin, 0, yMin - yMax
  b.writeInt16BE(yMin, o); o += 2;
  b.writeInt16BE(yMax - yMin, o); o += 2;
  b.writeInt16BE(0, o); o += 2;
  b.writeInt16BE(yMin - yMax, o); o += 2;
  return b;
}

function buildGlyfAndLoca() {
  const g0 = buildRectGlyph(0, -200, 1000, 800); // .notdef
  const g1 = Buffer.alloc(0);                    // ' ' (blank)
  const g2 = buildRectGlyph(0, -200, 1000, 800); // 'X' & printable ASCII
  const g3 = buildRectGlyph(0, -200, 1000, 0);   // 'p' descender bar
  const g4 = buildRectGlyph(0, 0, 1000, 800);    // 'E' / 'É' ascender bar

  const glyphs = [g0, g1, g2, g3, g4];
  const loca = Buffer.alloc((glyphs.length + 1) * 4);
  let offset = 0;
  for (let i = 0; i < glyphs.length; i++) {
    loca.writeUInt32BE(offset, i * 4);
    offset += glyphs[i].length;
  }
  loca.writeUInt32BE(offset, glyphs.length * 4);
  return { glyf: Buffer.concat(glyphs), loca };
}

function buildHead() {
  const b = Buffer.alloc(54, 0);
  b.writeUInt16BE(1, 0);               // majorVersion
  b.writeUInt16BE(0, 2);               // minorVersion
  b.writeUInt32BE(0x00010000, 4);      // fontRevision 1.0
  b.writeUInt32BE(0, 8);               // checkSumAdjustment (filled later)
  b.writeUInt32BE(0x5F0F3CF5, 12);     // magicNumber
  b.writeUInt16BE(0x000B, 16);         // flags
  b.writeUInt16BE(1000, 18);           // unitsPerEm = 1000
  b.writeBigInt64BE(3660681600n, 20);  // created (deterministic 2020-01-01T00:00:00Z in Mac epoch)
  b.writeBigInt64BE(3660681600n, 28);  // modified
  b.writeInt16BE(0, 36);               // xMin
  b.writeInt16BE(-200, 38);            // yMin
  b.writeInt16BE(1000, 40);            // xMax
  b.writeInt16BE(800, 42);             // yMax
  b.writeUInt16BE(0, 44);              // macStyle
  b.writeUInt16BE(8, 46);              // lowestRecPPEM
  b.writeInt16BE(2, 48);               // fontDirectionHint
  b.writeInt16BE(1, 50);               // indexToLocFormat = 1 (long uint32 loca)
  b.writeInt16BE(0, 52);               // glyphDataFormat
  return b;
}

function buildHhea() {
  const b = Buffer.alloc(36, 0);
  b.writeUInt16BE(1, 0);               // majorVersion
  b.writeUInt16BE(0, 2);               // minorVersion
  b.writeInt16BE(800, 4);              // ascender = 800
  b.writeInt16BE(-200, 6);             // descender = -200
  b.writeInt16BE(0, 8);                // lineGap = 0
  b.writeUInt16BE(1000, 10);           // advanceWidthMax = 1000
  b.writeInt16BE(0, 12);               // minLeftSideBearing = 0
  b.writeInt16BE(0, 14);               // minRightSideBearing = 0
  b.writeInt16BE(1000, 16);            // xMaxExtent = 1000
  b.writeInt16BE(1, 18);               // caretSlopeRise = 1
  b.writeInt16BE(0, 20);               // caretSlopeRun = 0
  b.writeInt16BE(0, 22);               // caretOffset = 0
  // 24..31 reserved 0
  b.writeInt16BE(0, 32);               // metricDataFormat = 0
  b.writeUInt16BE(5, 34);              // numberOfHMetrics = 5
  return b;
}

function buildMaxp() {
  const b = Buffer.alloc(32, 0);
  b.writeUInt32BE(0x00010000, 0);      // version 1.0
  b.writeUInt16BE(5, 4);               // numGlyphs = 5
  b.writeUInt16BE(4, 6);               // maxPoints = 4
  b.writeUInt16BE(1, 8);               // maxContours = 1
  b.writeUInt16BE(0, 10);              // maxCompositePoints
  b.writeUInt16BE(0, 12);              // maxCompositeContours
  b.writeUInt16BE(1, 14);              // maxZones = 1
  b.writeUInt16BE(0, 16);              // maxTwilightPoints
  b.writeUInt16BE(0, 18);              // maxStorage
  b.writeUInt16BE(0, 20);              // maxFunctionDefs
  b.writeUInt16BE(0, 22);              // maxInstructionDefs
  b.writeUInt16BE(0, 24);              // maxStackElements
  b.writeUInt16BE(0, 26);              // maxSizeOfInstructions
  b.writeUInt16BE(0, 28);              // maxComponentElements
  b.writeUInt16BE(0, 30);              // maxComponentDepth
  return b;
}

function buildHmtx() {
  const b = Buffer.alloc(5 * 4, 0);
  for (let i = 0; i < 5; i++) {
    b.writeUInt16BE(1000, i * 4);      // advanceWidth = 1000
    b.writeInt16BE(0, i * 4 + 2);      // lsb = 0
  }
  return b;
}

function buildOS2() {
  const b = Buffer.alloc(96, 0);
  let o = 0;
  b.writeUInt16BE(4, o); o += 2;       // version = 4
  b.writeInt16BE(1000, o); o += 2;     // xAvgCharWidth = 1000
  b.writeUInt16BE(400, o); o += 2;     // usWeightClass = 400 (Regular)
  b.writeUInt16BE(5, o); o += 2;       // usWidthClass = 5 (Normal)
  b.writeUInt16BE(0, o); o += 2;       // fsType = 0 (Installable)
  b.writeInt16BE(650, o); o += 2;      // ySubscriptXSize
  b.writeInt16BE(600, o); o += 2;      // ySubscriptYSize
  b.writeInt16BE(0, o); o += 2;        // ySubscriptXOffset
  b.writeInt16BE(75, o); o += 2;       // ySubscriptYOffset
  b.writeInt16BE(650, o); o += 2;      // ySuperscriptXSize
  b.writeInt16BE(600, o); o += 2;      // ySuperscriptYSize
  b.writeInt16BE(0, o); o += 2;        // ySuperscriptXOffset
  b.writeInt16BE(350, o); o += 2;      // ySuperscriptYOffset
  b.writeInt16BE(50, o); o += 2;       // yStrikeoutSize
  b.writeInt16BE(300, o); o += 2;      // yStrikeoutPosition
  b.writeInt16BE(0, o); o += 2;        // sFamilyClass
  const panose = [2, 0, 5, 9, 0, 0, 0, 0, 0, 0];
  for (const p of panose) b[o++] = p;
  b.writeUInt32BE(3, o); o += 4;       // ulUnicodeRange1 (Basic Latin + Latin-1)
  b.writeUInt32BE(0, o); o += 4;       // ulUnicodeRange2
  b.writeUInt32BE(0, o); o += 4;       // ulUnicodeRange3
  b.writeUInt32BE(0, o); o += 4;       // ulUnicodeRange4
  b.write('LKPT', o, 4, 'ascii'); o += 4; // achVendID
  b.writeUInt16BE(0x00C0, o); o += 2;  // fsSelection: REGULAR (0x40) | USE_TYPO_METRICS (0x80)
  b.writeUInt16BE(0x0020, o); o += 2;  // usFirstCharIndex
  b.writeUInt16BE(0x00C9, o); o += 2;  // usLastCharIndex
  b.writeInt16BE(800, o); o += 2;      // sTypoAscender = 800
  b.writeInt16BE(-200, o); o += 2;     // sTypoDescender = -200
  b.writeInt16BE(0, o); o += 2;        // sTypoLineGap = 0
  b.writeUInt16BE(800, o); o += 2;     // usWinAscent = 800
  b.writeUInt16BE(200, o); o += 2;     // usWinDescent = 200
  b.writeUInt32BE(1, o); o += 4;       // ulCodePageRange1
  b.writeUInt32BE(0, o); o += 4;       // ulCodePageRange2
  b.writeInt16BE(800, o); o += 2;      // sxHeight = 800
  b.writeInt16BE(800, o); o += 2;      // sCapHeight = 800
  b.writeUInt16BE(0, o); o += 2;       // usDefaultChar
  b.writeUInt16BE(0x0020, o); o += 2;  // usBreakChar
  b.writeUInt16BE(0, o); o += 2;       // usMaxContext
  return b;
}

function buildCmap() {
  // Format 4 subtable with 3 segments:
  //   0: 0x0020..0x007E via glyphIdArray (95 entries)
  //   1: 0x00C9..0x00C9 ('É') -> glyph 4 via idDelta
  //   2: 0xFFFF..0xFFFF -> glyph 0
  const asciiCount = 0x7E - 0x20 + 1; // 95
  const segCount = 3;
  const subLen = 16 + segCount * 8 + asciiCount * 2;
  const sub = Buffer.alloc(subLen, 0);
  let o = 0;
  sub.writeUInt16BE(4, o); o += 2;             // format = 4
  sub.writeUInt16BE(subLen, o); o += 2;        // length
  sub.writeUInt16BE(0, o); o += 2;             // language = 0
  sub.writeUInt16BE(segCount * 2, o); o += 2;  // segCountX2 = 6
  sub.writeUInt16BE(4, o); o += 2;             // searchRange = 4
  sub.writeUInt16BE(1, o); o += 2;             // entrySelector = 1
  sub.writeUInt16BE(2, o); o += 2;             // rangeShift = 2

  // endCode[3]
  sub.writeUInt16BE(0x007E, o); o += 2;
  sub.writeUInt16BE(0x00C9, o); o += 2;
  sub.writeUInt16BE(0xFFFF, o); o += 2;
  // reservedPad
  sub.writeUInt16BE(0, o); o += 2;
  // startCode[3]
  sub.writeUInt16BE(0x0020, o); o += 2;
  sub.writeUInt16BE(0x00C9, o); o += 2;
  sub.writeUInt16BE(0xFFFF, o); o += 2;
  // idDelta[3]
  sub.writeUInt16BE(0, o); o += 2;
  sub.writeUInt16BE((4 - 0x00C9) & 0xFFFF, o); o += 2;
  sub.writeUInt16BE(1, o); o += 2;
  // idRangeOffset[3]: &idRangeOffset[0] is at o, glyphIdArray[0] is at o + 6 -> offset = 6
  sub.writeUInt16BE(6, o); o += 2;
  sub.writeUInt16BE(0, o); o += 2;
  sub.writeUInt16BE(0, o); o += 2;

  for (let cp = 0x20; cp <= 0x7E; cp++) {
    let gid = 2; // full 1em x 1em block ('X' and other printable ASCII)
    if (cp === 0x20) gid = 1;      // ' ' space
    else if (cp === 0x70) gid = 3; // 'p' descender bar (0..-200)
    else if (cp === 0x45) gid = 4; // 'E' ascender bar (0..800)
    sub.writeUInt16BE(gid, o);
    o += 2;
  }

  // cmap header with 2 encoding records sharing the same subtable:
  //   (0, 3) Unicode BMP and (3, 1) Windows Unicode BMP
  const header = Buffer.alloc(4 + 2 * 8, 0);
  header.writeUInt16BE(0, 0);   // version = 0
  header.writeUInt16BE(2, 2);   // numTables = 2
  // Record 0: platform 0, encoding 3
  header.writeUInt16BE(0, 4);
  header.writeUInt16BE(3, 6);
  header.writeUInt32BE(20, 8);
  // Record 1: platform 3, encoding 1
  header.writeUInt16BE(3, 12);
  header.writeUInt16BE(1, 14);
  header.writeUInt32BE(20, 16);

  return Buffer.concat([header, sub]);
}

function utf16be(str) {
  const buf = Buffer.alloc(str.length * 2);
  for (let i = 0; i < str.length; i++) {
    buf.writeUInt16BE(str.charCodeAt(i), i * 2);
  }
  return buf;
}

function buildName() {
  const entries = [
    [1, 'Ahem'],
    [2, 'Regular'],
    [3, 'Lakeport:Ahem:1.0'],
    [4, 'Ahem'],
    [5, 'Version 1.0'],
    [6, 'Ahem'],
  ];
  const count = entries.length;
  const headerSize = 6 + count * 12;
  const header = Buffer.alloc(headerSize, 0);
  header.writeUInt16BE(0, 0);          // format = 0
  header.writeUInt16BE(count, 2);      // count
  header.writeUInt16BE(headerSize, 4); // stringOffset

  const chunks = [];
  let strOff = 0;
  for (let i = 0; i < count; i++) {
    const [nameID, val] = entries[i];
    const encoded = utf16be(val);
    const recOff = 6 + i * 12;
    header.writeUInt16BE(3, recOff + 0);            // platformID = 3 (Windows)
    header.writeUInt16BE(1, recOff + 2);            // encodingID = 1 (Unicode BMP)
    header.writeUInt16BE(0x0409, recOff + 4);       // languageID = en-US
    header.writeUInt16BE(nameID, recOff + 6);       // nameID
    header.writeUInt16BE(encoded.length, recOff + 8);
    header.writeUInt16BE(strOff, recOff + 10);
    chunks.push(encoded);
    strOff += encoded.length;
  }
  return Buffer.concat([header, ...chunks]);
}

function buildPost() {
  const b = Buffer.alloc(32, 0);
  b.writeUInt32BE(0x00030000, 0);      // version 3.0 (no PostScript glyph names required)
  b.writeInt32BE(0, 4);                // italicAngle = 0
  b.writeInt16BE(-100, 8);             // underlinePosition = -100
  b.writeInt16BE(50, 10);              // underlineThickness = 50
  b.writeUInt32BE(1, 12);              // isFixedPitch = 1
  return b;
}

export function generateAhemTtf() {
  const { glyf, loca } = buildGlyfAndLoca();
  const tables = [
    { tag: 'OS/2', data: buildOS2() },
    { tag: 'cmap', data: buildCmap() },
    { tag: 'glyf', data: glyf },
    { tag: 'head', data: buildHead() },
    { tag: 'hhea', data: buildHhea() },
    { tag: 'hmtx', data: buildHmtx() },
    { tag: 'loca', data: loca },
    { tag: 'maxp', data: buildMaxp() },
    { tag: 'name', data: buildName() },
    { tag: 'post', data: buildPost() },
  ].sort((a, b) => (a.tag < b.tag ? -1 : a.tag > b.tag ? 1 : 0));

  const numTables = tables.length;
  const sfntHeaderLen = 12 + numTables * 16;
  const sfnt = Buffer.alloc(sfntHeaderLen, 0);
  sfnt.writeUInt32BE(0x00010000, 0);   // sfntVersion (TrueType)
  sfnt.writeUInt16BE(numTables, 4);    // numTables = 10
  sfnt.writeUInt16BE(128, 6);          // searchRange = 8 * 16
  sfnt.writeUInt16BE(3, 8);            // entrySelector = log2(8)
  sfnt.writeUInt16BE(numTables * 16 - 128, 10); // rangeShift = 32

  let currentOffset = sfntHeaderLen;
  let headOffset = -1;
  const bodyParts = [];

  for (let i = 0; i < numTables; i++) {
    const t = tables[i];
    const padded = pad4(t.data);
    const csum = tableChecksum(t.data);
    const dirOff = 12 + i * 16;
    sfnt.write(t.tag, dirOff, 4, 'ascii');
    sfnt.writeUInt32BE(csum, dirOff + 4);
    sfnt.writeUInt32BE(currentOffset, dirOff + 8);
    sfnt.writeUInt32BE(t.data.length, dirOff + 12);
    if (t.tag === 'head') headOffset = currentOffset;
    bodyParts.push(padded);
    currentOffset += padded.length;
  }

  const font = Buffer.concat([sfnt, ...bodyParts]);
  const totalSum = tableChecksum(font);
  const checkSumAdjustment = (0xB1B0AFBA - totalSum) >>> 0;
  font.writeUInt32BE(checkSumAdjustment, headOffset + 8);
  return font;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const outPath = process.argv[2] ? path.resolve(process.argv[2]) : DEFAULT_OUT;
  fs.mkdirSync(path.dirname(outPath), { recursive: true });
  const bytes = generateAhemTtf();
  fs.writeFileSync(outPath, bytes);
  console.log(`Wrote ${outPath} (${bytes.length} bytes)`);
}
