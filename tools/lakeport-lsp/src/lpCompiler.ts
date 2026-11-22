import fs from "node:fs";
import path from "node:path";
import rawTsxSchema from "./lpTsxSchema.json";
import {
  BidirectionalSpan,
  CompiledLp,
  CssExportSymbol,
  Diagnostic,
  LocalDeclInfo,
  LocalParamInfo,
  LpAttrNode,
  LpChildNode,
  LpClassToken,
  LpCssBinding,
  LpElementNode,
  Position,
  Range,
  SpanKind
} from "./types";

// ============================================================================
// Tag & Attribute Tables (loaded directly from canonical lp-tsx-schema.json
// exported by `LakeportCli.LpTsx.dumpTsxSchemaJson`)
// ============================================================================

export interface LpTsxSchema {
  schemaVersion: number;
  source: string;
  containerTags: readonly string[];
  tags: readonly string[];
  specialTags: readonly string[];
  leafTags: readonly string[];
  elementEventAttrs: ReadonlyArray<readonly [string, string]>;
  a11yAttrs: readonly string[];
  commonAttrs: readonly string[];
  keywordExprPrev: readonly string[];
  tagAttrs: {
    button: readonly string[];
    input: readonly string[];
    textarea: readonly string[];
    a: readonly string[];
    select: readonly string[];
    option: readonly string[];
    optgroup: readonly string[];
    label: readonly string[];
    form: readonly string[];
    dialog: readonly string[];
    img: readonly string[];
    "native-view": readonly string[];
  };
  svg: {
    defaultViewBox: string;
    shapeTags: readonly string[];
    containerTags: readonly string[];
    childTags: readonly string[];
    rootAttrMap: ReadonlyArray<readonly [string, string]>;
    shapeAttrMap: Record<string, ReadonlyArray<readonly [string, string]>>;
    shapeRequired: Record<string, readonly string[]>;
  };
  enums: {
    inputTypes: readonly string[];
    linkTargets: readonly string[];
    ariaRoles: readonly string[];
    ariaTriState: readonly string[];
    ariaLive: readonly string[];
    ariaCurrent: readonly string[];
    imgFit: readonly string[];
    imgLoading: readonly string[];
    imgDecoding: readonly string[];
  };
}

export const LP_TSX_SCHEMA = rawTsxSchema as unknown as LpTsxSchema;

export const HTML_TAGS: readonly string[] = LP_TSX_SCHEMA.tags;
export const CONTAINER_TAGS = new Set<string>(LP_TSX_SCHEMA.containerTags);
export const LEAF_TAGS = new Set<string>(LP_TSX_SCHEMA.leafTags);
export const ELEMENT_EVENT_ATTRS: ReadonlyArray<readonly [string, string]> = LP_TSX_SCHEMA.elementEventAttrs;
export const A11Y_ATTRS: readonly string[] = LP_TSX_SCHEMA.a11yAttrs;
export const COMMON_ATTRS = new Set<string>(LP_TSX_SCHEMA.commonAttrs);

export const BUTTON_ATTRS: readonly string[] = LP_TSX_SCHEMA.tagAttrs.button;
export const INPUT_ATTRS: readonly string[] = LP_TSX_SCHEMA.tagAttrs.input;
export const LINK_ATTRS: readonly string[] = LP_TSX_SCHEMA.tagAttrs.a;
export const SELECT_ATTRS: readonly string[] = LP_TSX_SCHEMA.tagAttrs.select;
export const OPTION_ATTRS: readonly string[] = LP_TSX_SCHEMA.tagAttrs.option;
export const OPTGROUP_ATTRS: readonly string[] = LP_TSX_SCHEMA.tagAttrs.optgroup;
export const LABEL_ATTRS: readonly string[] = LP_TSX_SCHEMA.tagAttrs.label;
export const FORM_ATTRS: readonly string[] = LP_TSX_SCHEMA.tagAttrs.form;
export const DIALOG_ATTRS: readonly string[] = LP_TSX_SCHEMA.tagAttrs.dialog;
export const IMG_ATTRS: readonly string[] = LP_TSX_SCHEMA.tagAttrs.img;
export const NATIVE_VIEW_ATTRS: readonly string[] = LP_TSX_SCHEMA.tagAttrs["native-view"];

export const SVG_SHAPE_TAGS: readonly string[] = LP_TSX_SCHEMA.svg.shapeTags;
export const SVG_CONTAINER_TAGS: readonly string[] = LP_TSX_SCHEMA.svg.containerTags;
export const SVG_CHILD_TAGS = new Set<string>(LP_TSX_SCHEMA.svg.childTags);
export const SVG_SHAPE_TAG_SET = new Set<string>(SVG_SHAPE_TAGS);
export const SVG_CONTAINER_TAG_SET = new Set<string>(SVG_CONTAINER_TAGS);
export const HTML_TAG_SET = new Set<string>(HTML_TAGS);
export const SVG_DEFAULT_VIEWBOX: string = LP_TSX_SCHEMA.svg.defaultViewBox;
export const SVG_ROOT_ATTR_MAP: ReadonlyArray<readonly [string, string]> = LP_TSX_SCHEMA.svg.rootAttrMap;

export const TSX_ENUMS = LP_TSX_SCHEMA.enums;
const VALID_INPUT_TYPES = new Set<string>(TSX_ENUMS.inputTypes);
const VALID_ARIA_ROLES = new Set<string>(TSX_ENUMS.ariaRoles);
const VALID_ARIA_TRISTATE = new Set<string>(TSX_ENUMS.ariaTriState);
const VALID_ARIA_LIVE = new Set<string>(TSX_ENUMS.ariaLive);
const VALID_ARIA_CURRENT = new Set<string>(TSX_ENUMS.ariaCurrent);

export function svgShapeAttrMap(tag: string): ReadonlyArray<readonly [string, string]> {
  return LP_TSX_SCHEMA.svg.shapeAttrMap[tag] ?? [];
}

export function svgShapeRequired(tag: string): readonly string[] {
  return LP_TSX_SCHEMA.svg.shapeRequired[tag] ?? [];
}

const KEYWORD_EXPR_PREV = new Set<string>(LP_TSX_SCHEMA.keywordExprPrev);

// ============================================================================
// Source Line/Offset Index (UTF-16 offsets matching LSP Position)
// ============================================================================

export class TextIndex {
  public readonly text: string;
  public readonly lineStarts: number[];

  constructor(text: string) {
    this.text = text;
    this.lineStarts = [0];
    for (let i = 0; i < text.length; i++) {
      if (text.charCodeAt(i) === 10) {
        this.lineStarts.push(i + 1);
      }
    }
  }

  public positionAt(offset: number): Position {
    const clamped = Math.max(0, Math.min(offset, this.text.length));
    let lo = 0;
    let hi = this.lineStarts.length;
    while (lo + 1 < hi) {
      const mid = (lo + hi) >> 1;
      if (this.lineStarts[mid] <= clamped) lo = mid;
      else hi = mid;
    }
    return { line: lo, character: clamped - this.lineStarts[lo] };
  }

  public offsetAt(pos: Position): number {
    if (pos.line < 0) return 0;
    if (pos.line >= this.lineStarts.length) return this.text.length;
    const lineStart = this.lineStarts[pos.line];
    const lineEnd = pos.line + 1 < this.lineStarts.length
      ? this.lineStarts[pos.line + 1] - 1
      : this.text.length;
    return Math.max(lineStart, Math.min(lineStart + pos.character, lineEnd));
  }

  public range(startOff: number, endOff: number): Range {
    return {
      start: this.positionAt(startOff),
      end: this.positionAt(Math.max(startOff, endOff))
    };
  }

  public nlCount(a: number, b: number): number {
    const stop = Math.min(b, this.text.length);
    let cnt = 0;
    for (let i = Math.max(0, a); i < stop; i++) {
      if (this.text.charCodeAt(i) === 10) cnt++;
    }
    return cnt;
  }
}

// ============================================================================
// Output Buffer with Span Tracking
// ============================================================================

class OutBuf {
  public parts: string[] = [];
  public line = 0; // 0-based
  public col = 0;  // 0-based
  public spans: BidirectionalSpan[] = [];

  public curPos(): Position {
    return { line: this.line, character: this.col };
  }

  private advance(text: string): void {
    for (let i = 0; i < text.length; i++) {
      if (text.charCodeAt(i) === 10) {
        this.line++;
        this.col = 0;
      } else {
        this.col++;
      }
    }
  }

  public raw(text: string): Range {
    const start = this.curPos();
    if (text.length > 0) {
      this.parts.push(text);
      this.advance(text);
    }
    return { start, end: this.curPos() };
  }

  public emit(
    text: string,
    kind: SpanKind,
    lpRange: Range,
    meta?: Partial<Omit<BidirectionalSpan, "kind" | "lpRange" | "genRange" | "verbatim">>
  ): Range {
    const start = this.curPos();
    if (text.length > 0) {
      this.parts.push(text);
      this.advance(text);
    }
    const genRange: Range = { start, end: this.curPos() };
    if (text.length > 0) {
      this.spans.push({
        kind,
        lpRange,
        genRange,
        verbatim: false,
        ...meta
      });
    }
    return genRange;
  }

  public verbatim(src: TextIndex, startOff: number, endOff: number, elementId?: number): Range {
    const overallStart = this.curPos();
    const stop = Math.min(endOff, src.text.length);
    let k = Math.max(0, startOff);
    let runStart = k;
    while (k < stop) {
      if (src.text.charCodeAt(k) === 10) {
        if (k > runStart) {
          const piece = src.text.slice(runStart, k);
          const gs = this.curPos();
          this.parts.push(piece);
          this.advance(piece);
          this.spans.push({
            kind: "verbatim",
            lpRange: src.range(runStart, k),
            genRange: { start: gs, end: this.curPos() },
            verbatim: true,
            elementId
          });
        }
        this.raw("\n");
        k++;
        runStart = k;
      } else {
        k++;
      }
    }
    if (stop > runStart) {
      const piece = src.text.slice(runStart, stop);
      const gs = this.curPos();
      this.parts.push(piece);
      this.advance(piece);
      this.spans.push({
        kind: "verbatim",
        lpRange: src.range(runStart, stop),
        genRange: { start: gs, end: this.curPos() },
        verbatim: true,
        elementId
      });
    }
    return { start: overallStart, end: this.curPos() };
  }

  public appendSub(sub: OutBuf): { range: Range; shiftPos: (p: Position) => Position } {
    const baseLine = this.line;
    const baseCol = this.col;
    const shiftPos = (p: Position): Position => ({
      line: baseLine + p.line,
      character: p.line === 0 ? baseCol + p.character : p.character
    });
    const shiftRange = (r: Range): Range => ({
      start: shiftPos(r.start),
      end: shiftPos(r.end)
    });
    for (const s of sub.spans) {
      this.spans.push({
        ...s,
        genRange: shiftRange(s.genRange)
      });
    }
    const start = this.curPos();
    const rendered = sub.render();
    if (rendered.length > 0) {
      this.parts.push(rendered);
      this.advance(rendered);
    }
    return { range: { start, end: this.curPos() }, shiftPos };
  }

  public render(): string {
    return this.parts.join("");
  }
}

// ============================================================================
// Helper Functions (faithful port of LpTsx.lean)
// ============================================================================

export function camelCase(name: string): string {
  const parts = name.split(/[-_]/);
  if (parts.length === 0) return "";
  let out = parts[0];
  for (let i = 1; i < parts.length; i++) {
    const p = parts[i];
    if (p.length > 0) out += p[0].toUpperCase() + p.slice(1);
  }
  return out;
}

export function leanString(s: string): string {
  let out = '"';
  for (let i = 0; i < s.length; i++) {
    const ch = s[i];
    const code = s.charCodeAt(i);
    if (ch === "\\") out += "\\\\";
    else if (ch === '"') out += '\\"';
    else if (ch === "\n") out += "\\n";
    else if (ch === "\t") out += "\\t";
    else if (code < 0x20) out += "\\x" + code.toString(16).padStart(2, "0");
    else out += ch;
  }
  return out + '"';
}

export function guillemet(name: string): string | null {
  if (name.includes("»") || name.includes("\n")) return null;
  return `«${name}»`;
}

function tagLean(t: string): string {
  return t === "section" ? "ViewApi.ContainerTag.«section»" : `ViewApi.ContainerTag.${t}`;
}

const HTML_ENTITIES: Record<string, string> = {
  amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: "\u00a0",
  middot: "·", mdash: "—", ndash: "–", hellip: "…",
  larr: "←", rarr: "→", uarr: "↑", darr: "↓",
  times: "×", copy: "©", bull: "•", check: "✓"
};

export function htmlUnescape(s: string): string {
  return s.replace(/&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);/g, (full, body: string) => {
    if (body.startsWith("#x") || body.startsWith("#X")) {
      const code = parseInt(body.slice(2), 16);
      return Number.isFinite(code) && code <= 0x10ffff ? String.fromCodePoint(code) : full;
    }
    if (body.startsWith("#")) {
      const code = parseInt(body.slice(1), 10);
      return Number.isFinite(code) && code <= 0x10ffff ? String.fromCodePoint(code) : full;
    }
    return HTML_ENTITIES[body] ?? full;
  });
}

export function jsxText(raw: string): string {
  const lines = raw.split(/\r\n|\r|\n/);
  let lastNonEmpty = 0;
  for (let i = 0; i < lines.length; i++) {
    if (/[^ \t]/.test(lines[i])) lastNonEmpty = i;
  }
  let out = "";
  for (let i = 0; i < lines.length; i++) {
    let t = lines[i].replace(/\t/g, " ");
    if (i !== 0) t = t.replace(/^ +/, "");
    if (i + 1 !== lines.length) t = t.replace(/ +$/, "");
    if (t.length > 0) {
      if (i !== lastNonEmpty) t += " ";
      out += t;
    }
  }
  return out.length === 0 ? "" : htmlUnescape(out);
}

function isAsciiAlpha(ch: string): boolean {
  const c = ch.charCodeAt(0);
  return (c >= 65 && c <= 90) || (c >= 97 && c <= 122);
}

function isAsciiDigit(ch: string): boolean {
  const c = ch.charCodeAt(0);
  return c >= 48 && c <= 57;
}

function isAsciiAlnum(ch: string): boolean {
  return isAsciiAlpha(ch) || isAsciiDigit(ch);
}

function isIdentStart(ch: string): boolean {
  const u = ch.charCodeAt(0);
  return isAsciiAlpha(ch) || ch === "_" ||
    (u >= 0x00c0 && u <= 0x024f) ||
    (u >= 0x0370 && u <= 0x03ff) ||
    (u >= 0x1f00 && u <= 0x1fff) ||
    (u >= 0x2100 && u <= 0x214f);
}

function isIdentCont(ch: string): boolean {
  const u = ch.charCodeAt(0);
  return isIdentStart(ch) || isAsciiDigit(ch) || ch === "'" || ch === "!" || ch === "?" ||
    (u >= 0x2080 && u <= 0x20cf);
}

function isValidLeanIdentAscii(s: string): boolean {
  return /^[A-Za-z_][A-Za-z0-9_]*$/.test(s);
}

function isComponentTag(tag: string): boolean {
  if (tag.length === 0) return false;
  const c = tag.charCodeAt(0);
  return (c >= 65 && c <= 90) || tag.includes(".");
}

function skipWs(text: string, i: number): number {
  while (i < text.length) {
    const c = text[i];
    if (c === " " || c === "\t" || c === "\r" || c === "\n") i++;
    else break;
  }
  return i;
}

function identEnd(text: string, i: number): number {
  const n = text.length;
  let j = i;
  while (true) {
    if (j < n && text[j] === "«") {
      const k = text.indexOf("»", j + 1);
      if (k === -1) return j;
      j = k + 1;
    } else if (j < n && isIdentStart(text[j])) {
      j++;
      while (j < n && isIdentCont(text[j])) j++;
    } else {
      return j;
    }
    if (j + 1 < n && text[j] === "." && (isIdentStart(text[j + 1]) || text[j + 1] === "«")) {
      j++;
    } else {
      return j;
    }
  }
}

function skipString(text: string, i: number): number {
  let j = i + 1;
  while (j < text.length) {
    if (text[j] === "\\") j += 2;
    else if (text[j] === '"') return j + 1;
    else j++;
  }
  return text.length;
}

function skipInterp(text: string, i: number): number {
  let j = i + 1;
  while (j < text.length) {
    const c = text[j];
    if (c === "\\") j += 2;
    else if (c === '"') return j + 1;
    else if (c === "{") {
      let depth = 1;
      j++;
      while (j < text.length && depth > 0) {
        if (text[j] === '"') j = skipString(text, j);
        else if (text[j] === "{") { depth++; j++; }
        else if (text[j] === "}") { depth--; j++; }
        else j++;
      }
    } else {
      j++;
    }
  }
  return text.length;
}

function skipBlockComment(text: string, i: number): number {
  let depth = 0;
  let j = i;
  while (j < text.length) {
    if (text.startsWith("/-", j)) { depth++; j += 2; }
    else if (text.startsWith("-/", j)) {
      depth--;
      j += 2;
      if (depth === 0) return j;
    } else {
      j++;
    }
  }
  return text.length;
}

function charLiteralEnd(text: string, i: number): number | null {
  const n = text.length;
  if (i + 2 >= n || text[i] !== "'") return null;
  const c1 = text[i + 1];
  if (c1 === "'" || c1 === "\n") return null;
  if (c1 !== "\\") return text[i + 2] === "'" ? i + 3 : null;
  if (i + 3 >= n) return null;
  const esc = text[i + 2];
  const isHex = (ch: string) => /[0-9a-fA-F]/.test(ch);
  if (esc === "x") {
    return i + 5 < n && isHex(text[i + 3]) && isHex(text[i + 4]) && text[i + 5] === "'" ? i + 6 : null;
  }
  if (esc === "u") {
    return i + 7 < n && isHex(text[i + 3]) && isHex(text[i + 4]) && isHex(text[i + 5]) && isHex(text[i + 6]) && text[i + 7] === "'" ? i + 8 : null;
  }
  return text[i + 3] === "'" ? i + 4 : null;
}

function scanNumberEnd(text: string, i: number): number {
  const n = text.length;
  if (i + 2 <= n && text[i] === "0") {
    const c1 = text[i + 1];
    if (c1 === "x" || c1 === "X") {
      let j = i + 2;
      while (j < n && /[0-9a-fA-F_]/.test(text[j])) j++;
      if (j > i + 2) return j;
    } else if (c1 === "b" || c1 === "B") {
      let j = i + 2;
      while (j < n && (text[j] === "0" || text[j] === "1" || text[j] === "_")) j++;
      if (j > i + 2) return j;
    } else if (c1 === "o" || c1 === "O") {
      let j = i + 2;
      while (j < n && /[0-7_]/.test(text[j])) j++;
      if (j > i + 2) return j;
    }
  }
  let j = i + 1;
  while (j < n && /[0-9_]/.test(text[j])) j++;
  if (j + 1 < n && text[j] === "." && isAsciiDigit(text[j + 1])) {
    j++;
    while (j < n && isAsciiDigit(text[j])) j++;
  }
  if (j < n && (text[j] === "e" || text[j] === "E")) {
    let k = j + 1;
    if (k < n && (text[k] === "+" || text[k] === "-")) k++;
    if (k < n && isAsciiDigit(text[k])) {
      while (k < n && isAsciiDigit(text[k])) k++;
      j = k;
    }
  }
  return j;
}

function isTsxStart(text: string, i: number, prev: string): boolean {
  if (i + 1 >= text.length || text[i] !== "<") return false;
  const nxt = text[i + 1];
  if (!(isAsciiAlpha(nxt) || nxt === ">")) return false;
  if (nxt === ">") return !(prev === "ident" || prev === "num" || prev === "close" || prev === "str");
  if (prev === "ident" || prev === "num" || prev === "close" || prev === "str") {
    return i > 0 && (text[i - 1] === " " || text[i - 1] === "\t" || text[i - 1] === "\n");
  }
  return true;
}

function parseTagName(text: string, i: number): { name: string; end: number } | null {
  const n = text.length;
  if (i >= n || !isAsciiAlpha(text[i])) return null;
  let j = i + 1;
  while (j < n && (isAsciiAlnum(text[j]) || text[j] === "_")) j++;
  while (j + 1 < n && (text[j] === "." || text[j] === "-") && isAsciiAlpha(text[j + 1])) {
    j += 2;
    while (j < n && (isAsciiAlnum(text[j]) || text[j] === "_")) j++;
  }
  return { name: text.slice(i, j), end: j };
}

function parseAttrName(text: string, i: number): { name: string; end: number } | null {
  const n = text.length;
  if (i + 2 < n && text[i] === "-" && text[i + 1] === "-") {
    const c2 = text[i + 2];
    if (isAsciiAlnum(c2) || c2 === "_" || c2 === "-") {
      let j = i + 3;
      while (j < n && (isAsciiAlnum(text[j]) || text[j] === "_" || text[j] === "-")) j++;
      return { name: text.slice(i, j), end: j };
    }
  }
  if (i < n && (isAsciiAlpha(text[i]) || text[i] === "_")) {
    let j = i + 1;
    while (j < n && (isAsciiAlnum(text[j]) || text[j] === "_" || text[j] === ":" || text[j] === "." || text[j] === "-")) {
      j++;
    }
    return { name: text.slice(i, j), end: j };
  }
  return null;
}

function isOnlyCommentsAndWs(inner: string): boolean {
  let i = 0;
  while (i < inner.length) {
    const c = inner[i];
    if (c === " " || c === "\t" || c === "\r" || c === "\n") {
      i++;
    } else if (inner.startsWith("--", i)) {
      while (i < inner.length && inner[i] !== "\n") i++;
    } else if (inner.startsWith("/-", i)) {
      i = skipBlockComment(inner, i);
    } else {
      return false;
    }
  }
  return true;
}

function extractClassTokens(raw: string, baseOffset: number, src: TextIndex): LpClassToken[] {
  const out: LpClassToken[] = [];
  let i = 0;
  while (i < raw.length) {
    while (i < raw.length && /\s/.test(raw[i])) i++;
    if (i >= raw.length) break;
    const start = i;
    while (i < raw.length && !/\s/.test(raw[i])) i++;
    const token = raw.slice(start, i);
    out.push({
      token,
      lpRange: src.range(baseOffset + start, baseOffset + i)
    });
  }
  return out;
}

// ============================================================================
// CSS Module Scanner (`import_css Name from "./File.css"`)
// ============================================================================

export function scanCssClasses(cssFile: string): CssExportSymbol[] {
  if (!fs.existsSync(cssFile)) return [];
  let text: string;
  try {
    text = fs.readFileSync(cssFile, "utf8");
  } catch {
    return [];
  }
  const idx = new TextIndex(text);
  // Strip /* ... */ comments preserving offsets with spaces
  const clean = text.replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, " "));
  const seen = new Set<string>();
  const out: CssExportSymbol[] = [];
  const re = /\.([A-Za-z_][A-Za-z0-9_-]*)(?=[\s,{:.#\[>+~)])/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(clean)) !== null) {
    const cls = m[1];
    // Avoid matching decimals like `0.5rem`
    if (m.index > 0 && /[0-9]/.test(clean[m.index - 1])) continue;
    if (seen.has(cls)) continue;
    seen.add(cls);
    const startOff = m.index + 1;
    out.push({
      className: cls,
      camelName: camelCase(cls),
      flatName: cls,
      cssFile,
      range: idx.range(startOff, startOff + cls.length)
    });
  }
  return out;
}

// ============================================================================
// Local Lean Declaration Scanner (for fast component prop completions & outline)
// ============================================================================

function scanLocalDecls(src: TextIndex): LocalDeclInfo[] {
  const text = src.text;
  const lines = text.split("\n");
  const decls: LocalDeclInfo[] = [];
  const nsStack: string[] = [];
  let pendingDoc: string | undefined;

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const trimmed = line.trim();

    if (trimmed.startsWith("/--")) {
      const docLines: string[] = [];
      let j = i;
      while (j < lines.length) {
        docLines.push(lines[j]);
        if (lines[j].includes("-/")) break;
        j++;
      }
      pendingDoc = docLines.join("\n").replace(/^\/--\s*/, "").replace(/\s*-\/$/, "").trim();
      i = j;
      continue;
    }

    const nsMatch = /^namespace\s+([A-Za-z_][A-Za-z0-9_.]*)/.exec(trimmed);
    if (nsMatch) {
      nsStack.push(nsMatch[1]);
      const col = line.indexOf(nsMatch[1]);
      decls.push({
        name: nsMatch[1],
        fullName: nsStack.join("."),
        kind: "namespace",
        params: [],
        range: { start: { line: i, character: 0 }, end: { line: i, character: line.length } },
        selectionRange: { start: { line: i, character: col }, end: { line: i, character: col + nsMatch[1].length } }
      });
      pendingDoc = undefined;
      continue;
    }

    const endMatch = /^end\s+([A-Za-z_][A-Za-z0-9_.]*)/.exec(trimmed);
    if (endMatch && nsStack.length > 0) {
      nsStack.pop();
      pendingDoc = undefined;
      continue;
    }

    const declMatch = /^(?:(?:private|protected|noncomputable|partial|unsafe)\s+)*(def|abbrev|structure|inductive|theorem|lemma)\s+([A-Za-z_][A-Za-z0-9_.']*)\b(.*)$/.exec(trimmed);
    if (declMatch) {
      const rawKind = declMatch[1];
      const kind: LocalDeclInfo["kind"] =
        rawKind === "lemma" ? "theorem" : (rawKind as LocalDeclInfo["kind"]);
      const name = declMatch[2];
      const sigRest = declMatch[3] ?? "";
      const col = line.indexOf(name);
      const params = parseLeanSignatureParams(sigRest);
      const retMatch = /\)\s*:\s*([^:=]+?)(?:\s*:=|\s*where|\s*$)/.exec(sigRest)
        ?? /^\s*:\s*([^:=]+?)(?:\s*:=|\s*where|\s*$)/.exec(sigRest);
      const returnType = retMatch ? retMatch[1].trim() : undefined;

      // Estimate end line of declaration
      let endLine = i;
      for (let j = i + 1; j < lines.length; j++) {
        const t = lines[j].trim();
        if (t.length === 0) continue;
        if (lines[j][0] !== " " && lines[j][0] !== "\t") break;
        endLine = j;
      }

      decls.push({
        name,
        fullName: nsStack.length > 0 ? `${nsStack.join(".")}.${name}` : name,
        kind,
        params,
        returnType,
        doc: pendingDoc,
        range: {
          start: { line: i, character: 0 },
          end: { line: endLine, character: lines[endLine].length }
        },
        selectionRange: {
          start: { line: i, character: Math.max(0, col) },
          end: { line: i, character: Math.max(0, col) + name.length }
        }
      });
      pendingDoc = undefined;
    } else if (trimmed.length > 0 && !trimmed.startsWith("--") && !trimmed.startsWith("@[")) {
      pendingDoc = undefined;
    }
  }
  return decls;
}

function parseLeanSignatureParams(sig: string): LocalParamInfo[] {
  const params: LocalParamInfo[] = [];
  // Stop at `:=` or `where`
  const cut = sig.search(/:=|\bwhere\b/);
  const head = cut === -1 ? sig : sig.slice(0, cut);

  let i = 0;
  while (i < head.length) {
    const ch = head[i];
    if (ch === "(" || ch === "{") {
      const close = ch === "(" ? ")" : "}";
      let depth = 1;
      let j = i + 1;
      while (j < head.length && depth > 0) {
        if (head[j] === ch) depth++;
        else if (head[j] === close) depth--;
        j++;
      }
      const group = head.slice(i + 1, j - 1).trim();
      const colonIdx = group.indexOf(":");
      if (colonIdx !== -1) {
        const namesPart = group.slice(0, colonIdx).trim();
        const typeAndDef = group.slice(colonIdx + 1).trim();
        const hasDefault = typeAndDef.includes(":=");
        const typePart = hasDefault ? typeAndDef.slice(0, typeAndDef.indexOf(":=")).trim() : typeAndDef;
        for (const nm of namesPart.split(/\s+/)) {
          if (/^[A-Za-z_][A-Za-z0-9_']*$/.test(nm)) {
            params.push({ name: nm, type: typePart, optional: ch === "{" || hasDefault });
          }
        }
      }
      i = j;
    } else {
      i++;
    }
  }
  return params;
}

// ============================================================================
// Main .lp Compiler (Parser + Lowerer + Bidirectional Span Emitter)
// ============================================================================

interface ParsedAttrInternal {
  name: string;
  nameStart: number;
  nameEnd: number;
  attrEnd: number;
  kind:
    | { tag: "bool" }
    | { tag: "str"; val: string; raw: string; valStart: number; valEnd: number; rawStart: number; rawEnd: number }
    | { tag: "expr"; sub: OutBuf; innerStart: number; innerEnd: number; braceStart: number; braceEnd: number };
}

type ParsedChildInternal =
  | { tag: "empty"; start: number; end: number }
  | { tag: "text"; raw: string; start: number; end: number }
  | { tag: "expr"; sub: OutBuf; start: number; end: number; innerStart: number; innerEnd: number }
  | { tag: "elem"; elem: ParsedElemInternal; start: number; end: number };

interface ParsedElemInternal {
  id: number;
  tag: string;
  tagNameStart: number;
  tagNameEnd: number;
  openTagEnd: number;
  attrs: ParsedAttrInternal[];
  children: ParsedChildInternal[];
  start: number;
  end: number;
  selfClosing: boolean;
  closeTagStart?: number;
  closeTagNameStart?: number;
  closeTagNameEnd?: number;
  closeTagName?: string;
  inSvgContext: boolean;
  parentId?: number;
}

export function compileLp(lpText: string, lpPath: string): CompiledLp {
  const src = new TextIndex(lpText);
  const diags: Diagnostic[] = [];
  const cssBindings: LpCssBinding[] = [];
  const imports: Array<{ module: string; range: Range }> = [];
  const globalTokens = new Set<string>();
  const allClassTokens: LpClassToken[] = [];
  const elementById = new Map<number, LpElementNode>();
  const topElements: LpElementNode[] = [];
  let nextElemId = 1;

  const pushDiag = (
    range: Range,
    message: string,
    code = "lp",
    severity: 1 | 2 | 3 | 4 = 1,
    relatedInformation?: Diagnostic["relatedInformation"]
  ) => {
    diags.push({ range, message, code, severity, source: "lakeport-lp", relatedInformation });
  };

  // --------------------------------------------------------------------------
  // 1. Parse header (`import` + `import_css`)
  // --------------------------------------------------------------------------
  const lines = lpText.split("\n");
  let lastHeaderIdx: number | null = null;
  let inBlock = 0;
  let offs = 0;

  const countSub = (hay: string, needle: string): number => {
    let c = 0;
    let p = 0;
    while ((p = hay.indexOf(needle, p)) !== -1) { c++; p += needle.length; }
    return c;
  };

  for (let idx = 0; idx < lines.length; idx++) {
    const line = lines[idx];
    const s = line.trim();
    if (inBlock > 0) {
      inBlock = Math.max(0, inBlock + countSub(s, "/-") - countSub(s, "-/"));
      offs += line.length + 1;
      continue;
    }
    if (s.length === 0 || s.startsWith("--")) {
      offs += line.length + 1;
      continue;
    }
    if (s.startsWith("/-")) {
      inBlock = Math.max(0, countSub(s, "/-") - countSub(s, "-/"));
      offs += line.length + 1;
      continue;
    }

    const importCssRe = /^([ \t]*)import_css[ \t]+([A-Za-z_][A-Za-z0-9_]*)[ \t]+from[ \t]+"([^"]+)"[ \t]*(?:--.*)?$/;
    const cssM = importCssRe.exec(line);
    if (cssM) {
      const leadWs = cssM[1];
      const bindName = cssM[2];
      const relPath = cssM[3];
      const nameCol = line.indexOf(bindName, leadWs.length + 10);
      const quoteCol = line.indexOf('"');
      const nameRange: Range = {
        start: { line: idx, character: nameCol },
        end: { line: idx, character: nameCol + bindName.length }
      };
      const pathRange: Range = {
        start: { line: idx, character: quoteCol },
        end: { line: idx, character: quoteCol + relPath.length + 2 }
      };
      if (cssBindings.some((b) => b.name === bindName)) {
        pushDiag(nameRange, `duplicate import_css binding ${bindName}`, "css-import");
      }
      const resolvedPath = path.resolve(path.dirname(lpPath), relPath);
      let exports: CssExportSymbol[] = [];
      if (!relPath.endsWith(".css")) {
        pushDiag(pathRange, "import_css expects a .css file", "css-import");
      } else if (!fs.existsSync(resolvedPath)) {
        pushDiag(pathRange, `CSS module not found: ${relPath}`, "css-import", 2);
      } else {
        exports = scanCssClasses(resolvedPath);
      }
      cssBindings.push({
        name: bindName,
        relPath,
        resolvedPath,
        lineRange: { start: { line: idx, character: leadWs.length }, end: { line: idx, character: line.length } },
        nameRange,
        pathRange,
        exports
      });
      lastHeaderIdx = idx;
      offs += line.length + 1;
      continue;
    }

    if (/^[ \t]*import_css(\s|$)/.test(line)) {
      const wsLen = line.length - line.trimStart().length;
      pushDiag(
        { start: { line: idx, character: wsLen }, end: { line: idx, character: line.length } },
        'malformed import_css (expected: import_css Name from "./File.css")',
        "css-import"
      );
      lastHeaderIdx = idx;
      offs += line.length + 1;
      continue;
    }

    const impM = /^([ \t]*import[ \t]+)(.+)$/.exec(line);
    if (impM) {
      const bodyStart = impM[1].length;
      const bodyNoComment = impM[2].split("--")[0];
      const tokRe = /\S+/g;
      let tm: RegExpExecArray | null;
      while ((tm = tokRe.exec(bodyNoComment)) !== null) {
        const mod = tm[0];
        if (mod !== "all" && mod !== "public" && mod !== "meta") {
          imports.push({
            module: mod,
            range: {
              start: { line: idx, character: bodyStart + tm.index },
              end: { line: idx, character: bodyStart + tm.index + mod.length }
            }
          });
        }
      }
      lastHeaderIdx = idx;
      offs += line.length + 1;
      continue;
    }

    break;
  }

  const headerLinesCount = lastHeaderIdx !== null ? lastHeaderIdx + 1 : 0;
  let headerEnd = 0;
  for (let k = 0; k < headerLinesCount; k++) {
    headerEnd += lines[k].length + 1;
  }

  // --------------------------------------------------------------------------
  // 2. Recursive TSX Parser & Lowerer
  // --------------------------------------------------------------------------

  const emitClassList = (out: OutBuf, toks: LpClassToken[], containerRange: Range, elemId?: number): void => {
    out.emit("LakeportStyle.cx [", "synthetic", containerRange, { elementId: elemId });
    for (let k = 0; k < toks.length; k++) {
      const ct = toks[k];
      if (k > 0) out.raw(", ");
      globalTokens.add(ct.token);
      const g = guillemet(ct.token);
      if (g === null) {
        pushDiag(ct.lpRange, `class name '${ct.token}' cannot be a Lean identifier`, "css-global");
        out.emit("AppCss.«»", "classToken", ct.lpRange, { elementId: elemId, classToken: ct.token });
      } else {
        const gr = out.emit(`AppCss.${g}`, "classToken", ct.lpRange, {
          elementId: elemId,
          classToken: ct.token
        });
        ct.genRange = gr;
      }
      allClassTokens.push(ct);
    }
    out.raw("]");
  };

  const emitGlobalClasses = (out: OutBuf, quoteStart: number, quoteEnd: number): void => {
    const raw = lpText.slice(quoteStart + 1, quoteEnd - 1);
    const fullRange = src.range(quoteStart, quoteEnd);
    if (raw.includes("\\") || raw.includes("{")) {
      pushDiag(fullRange, "class strings must be plain literals", "lp");
    }
    const toks = extractClassTokens(raw, quoteStart + 1, src);
    out.emit("(", "synthetic", src.range(quoteStart, quoteStart + 1));
    emitClassList(out, toks, fullRange);
    out.emit(")", "synthetic", src.range(quoteEnd - 1, quoteEnd));
  };

  const emitAttrValue = (out: OutBuf, a: ParsedAttrInternal, elemId: number): { genValRange: Range; attrNodeValRange?: Range } => {
    if (a.kind.tag === "str") {
      const lpR = src.range(a.kind.valStart, a.kind.valEnd);
      const gr = out.emit(leanString(a.kind.val), "attrValue", lpR, {
        elementId: elemId,
        attrName: a.name
      });
      return { genValRange: gr, attrNodeValRange: lpR };
    } else if (a.kind.tag === "expr") {
      const braceRange = src.range(a.kind.braceStart, a.kind.braceEnd);
      const openPos = out.curPos();
      out.emit("(", "synthetic", src.range(a.kind.braceStart, a.kind.braceStart + 1), {
        elementId: elemId,
        attrName: a.name
      });
      const { range: subRange } = out.appendSub(a.kind.sub);
      out.emit(")", "synthetic", src.range(a.kind.braceEnd - 1, a.kind.braceEnd), {
        elementId: elemId,
        attrName: a.name
      });
      // Also record an attrValue envelope around the expression
      out.spans.push({
        kind: "attrValue",
        lpRange: src.range(a.kind.innerStart, a.kind.innerEnd),
        genRange: subRange,
        verbatim: false,
        elementId: elemId,
        attrName: a.name
      });
      return { genValRange: { start: openPos, end: out.curPos() }, attrNodeValRange: braceRange };
    } else {
      const lpR = src.range(a.nameStart, a.nameEnd);
      const gr = out.emit("true", "attrValue", lpR, { elementId: elemId, attrName: a.name });
      return { genValRange: gr, attrNodeValRange: lpR };
    }
  };

  const emitValueOr = (out: OutBuf, el: ParsedElemInternal, name: string, fallback: string, attrMap: Map<string, LpAttrNode>): void => {
    const a = el.attrs.find((x) => x.name === name);
    if (a) {
      const { genValRange } = emitAttrValue(out, a, el.id);
      const node = attrMap.get(a.name);
      if (node) node.genValueRange = genValRange;
    } else {
      out.raw(fallback);
    }
  };

  const emitAttrsStruct = (out: OutBuf, el: ParsedElemInternal, allowed: Set<string>, attrNodes: Map<string, LpAttrNode>): void => {
    const tag = el.tag;
    const cls = el.attrs.filter((a) => a.name === "class" || a.name === "className");
    const data = el.attrs.filter((a) => a.name.startsWith("data-"));
    const vars = el.attrs.filter((a) => a.name.startsWith("--"));

    for (const a of el.attrs) {
      const nm = a.name;
      const nameRange = src.range(a.nameStart, a.nameEnd);
      if (
        nm === "data-submit" || nm === "data-hotkey" || nm === "data-flip-id" ||
        nm === "data-lp-url" || nm === "data-lp-can-back" ||
        nm.startsWith("data-lp-svg") || nm.startsWith("data-lp-img") || nm.startsWith("data-lp-native")
      ) {
        pushDiag(nameRange, `${nm} is a retired semantic tunnel; use typed element properties`, "tsx-attr");
        continue;
      }
      if (COMMON_ATTRS.has(nm) || nm.startsWith("data-") || nm.startsWith("--") || allowed.has(nm)) {
        continue;
      }
      const code = (HTML_TAG_SET.has(tag) || tag === "img" || tag === "native-view") ? "tsx-attr" : "tsx-svg";
      pushDiag(nameRange, `unsupported attribute ${nm} on <${tag}>`, code);
    }

    const openTagRange = src.range(el.start, el.openTagEnd);
    out.emit("({ ", "synthetic", openTagRange, { elementId: el.id });
    let first = true;

    if (cls.length > 1) {
      pushDiag(src.range(cls[1].nameStart, cls[1].nameEnd), "class given twice", "tsx-attr");
    }
    if (cls.length > 0) {
      const a = cls[0];
      const nameRange = src.range(a.nameStart, a.nameEnd);
      const attrNode = attrNodes.get(a.name);
      first = false;
      const gn = out.emit("className := ", "attrName", nameRange, { elementId: el.id, attrName: a.name });
      if (attrNode) attrNode.genNameRange = gn;
      if (a.kind.tag === "str") {
        const toks = extractClassTokens(a.kind.raw, a.kind.rawStart, src);
        const gs = out.curPos();
        emitClassList(out, toks, src.range(a.kind.valStart, a.kind.valEnd), el.id);
        if (attrNode) {
          attrNode.classTokens = toks;
          attrNode.genValueRange = { start: gs, end: out.curPos() };
        }
      } else if (a.kind.tag === "expr") {
        const gs = out.curPos();
        out.emit("LakeportStyle.ToClassList.toClassList (", "synthetic", src.range(a.kind.braceStart, a.kind.braceStart + 1), {
          elementId: el.id,
          attrName: a.name
        });
        const { range: subR } = out.appendSub(a.kind.sub);
        out.emit(")", "synthetic", src.range(a.kind.braceEnd - 1, a.kind.braceEnd), {
          elementId: el.id,
          attrName: a.name
        });
        out.spans.push({
          kind: "attrValue",
          lpRange: src.range(a.kind.innerStart, a.kind.innerEnd),
          genRange: subR,
          verbatim: false,
          elementId: el.id,
          attrName: a.name
        });
        if (attrNode) attrNode.genValueRange = { start: gs, end: out.curPos() };
      } else {
        pushDiag(nameRange, "class needs a value", "tsx-attr");
        out.raw("LakeportStyle.ClassList.empty");
      }
    }

    if (data.length > 0) {
      if (!first) out.raw(", ");
      first = false;
      out.emit("dataAttrs := LakeportStyle.attrList [", "synthetic", src.range(data[0].nameStart, data[0].nameEnd), { elementId: el.id });
      for (let k = 0; k < data.length; k++) {
        const a = data[k];
        if (k > 0) out.raw(", ");
        const keyName = a.name.slice(5);
        const nameRange = src.range(a.nameStart, a.nameEnd);
        const gn = out.emit(`(${leanString(keyName)}, LakeportStyle.ToAttr.toAttr `, "attrName", nameRange, {
          elementId: el.id,
          attrName: a.name
        });
        const { genValRange } = emitAttrValue(out, a, el.id);
        out.raw(")");
        const attrNode = attrNodes.get(a.name);
        if (attrNode) {
          attrNode.genNameRange = gn;
          attrNode.genValueRange = genValRange;
        }
      }
      out.raw("]");
    }

    if (vars.length > 0) {
      if (!first) out.raw(", ");
      first = false;
      out.emit("styleVars := LakeportStyle.attrList [", "synthetic", src.range(vars[0].nameStart, vars[0].nameEnd), { elementId: el.id });
      for (let k = 0; k < vars.length; k++) {
        const a = vars[k];
        if (k > 0) out.raw(", ");
        const nameRange = src.range(a.nameStart, a.nameEnd);
        const gn = out.emit(`(${leanString(a.name)}, LakeportStyle.ToAttr.toAttr `, "attrName", nameRange, {
          elementId: el.id,
          attrName: a.name
        });
        const { genValRange } = emitAttrValue(out, a, el.id);
        out.raw(")");
        const attrNode = attrNodes.get(a.name);
        if (attrNode) {
          attrNode.genNameRange = gn;
          attrNode.genValueRange = genValRange;
        }
      }
      out.raw("]");
    }

    for (const nm of ["draggable", "dropZone"]) {
      const a = el.attrs.find((x) => x.name === nm);
      if (a) {
        if (!first) out.raw(", ");
        first = false;
        const nameRange = src.range(a.nameStart, a.nameEnd);
        const gn = out.emit(`${nm} := `, "attrName", nameRange, { elementId: el.id, attrName: nm });
        if (a.kind.tag !== "expr") {
          pushDiag(nameRange, `${nm} takes an Option Nat expression, e.g. ${nm}={some task.id}`, "tsx-attr");
        }
        const { genValRange } = emitAttrValue(out, a, el.id);
        const attrNode = attrNodes.get(nm);
        if (attrNode) {
          attrNode.genNameRange = gn;
          attrNode.genValueRange = genValRange;
        }
      }
    }

    out.emit(" } : LakeportStyle.Attrs)", "synthetic", openTagRange, { elementId: el.id });
  };

  const findAttrPair = (el: ParsedElemInternal, kebab: string, camel: string): ParsedAttrInternal | undefined => {
    const a1 = el.attrs.find((a) => a.name === kebab);
    const a2 = el.attrs.find((a) => a.name === camel);
    if (a1 && a2) {
      pushDiag(src.range(a2.nameStart, a2.nameEnd), `<${el.tag}> sets both ${kebab} and ${camel}`, "tsx-attr");
      return a1;
    }
    return a1 ?? a2;
  };

  const emitOptStringVal = (out: OutBuf, a: ParsedAttrInternal, elemId: number): Range => {
    if (a.kind.tag === "str") {
      const lpR = src.range(a.kind.valStart, a.kind.valEnd);
      return out.emit(`some ${leanString(a.kind.val)}`, "attrValue", lpR, { elementId: elemId, attrName: a.name });
    } else if (a.kind.tag === "expr") {
      const gs = out.curPos();
      out.emit("LakeportStyle.ToOptString.toOptString (", "synthetic", src.range(a.kind.braceStart, a.kind.braceStart + 1), {
        elementId: elemId,
        attrName: a.name
      });
      const { range: subRange } = out.appendSub(a.kind.sub);
      out.emit(")", "synthetic", src.range(a.kind.braceEnd - 1, a.kind.braceEnd), {
        elementId: elemId,
        attrName: a.name
      });
      out.spans.push({
        kind: "attrValue",
        lpRange: src.range(a.kind.innerStart, a.kind.innerEnd),
        genRange: subRange,
        verbatim: false,
        elementId: elemId,
        attrName: a.name
      });
      return { start: gs, end: out.curPos() };
    } else {
      pushDiag(src.range(a.nameStart, a.nameEnd), `${a.name} requires a value`, "tsx-attr");
      return out.raw("none");
    }
  };

  const emitOptBoolVal = (out: OutBuf, a: ParsedAttrInternal, elemId: number): Range => {
    if (a.kind.tag === "bool") {
      return out.emit("some true", "attrValue", src.range(a.nameStart, a.nameEnd), { elementId: elemId, attrName: a.name });
    } else if (a.kind.tag === "str") {
      const lpR = src.range(a.kind.valStart, a.kind.valEnd);
      if (a.kind.val === "true" || a.kind.val === "false") {
        return out.emit(`some ${a.kind.val}`, "attrValue", lpR, { elementId: elemId, attrName: a.name });
      }
      pushDiag(lpR, `unsupported boolean value ${a.kind.val} for ${a.name} (expected "true", "false", or {expr})`, "tsx-attr");
      return out.raw("none");
    } else {
      const gs = out.curPos();
      out.emit("LakeportStyle.ToOptBool.toOptBool (", "synthetic", src.range(a.kind.braceStart, a.kind.braceStart + 1), {
        elementId: elemId,
        attrName: a.name
      });
      const { range: subRange } = out.appendSub(a.kind.sub);
      out.emit(")", "synthetic", src.range(a.kind.braceEnd - 1, a.kind.braceEnd), {
        elementId: elemId,
        attrName: a.name
      });
      out.spans.push({
        kind: "attrValue",
        lpRange: src.range(a.kind.innerStart, a.kind.innerEnd),
        genRange: subRange,
        verbatim: false,
        elementId: elemId,
        attrName: a.name
      });
      return { start: gs, end: out.curPos() };
    }
  };

  const emitElementProps = (out: OutBuf, el: ParsedElemInternal, attrNodes: Map<string, LpAttrNode>): Range => {
    const tag = el.tag;
    const isSvgEl = tag === "svg" || SVG_CHILD_TAGS.has(tag);
    const tagNameRange = src.range(el.tagNameStart, el.tagNameEnd);
    const closeTagNameRange = el.closeTagNameStart !== undefined && el.closeTagNameEnd !== undefined
      ? src.range(el.closeTagNameStart, el.closeTagNameEnd)
      : undefined;
    out.emit("({ content := ", "synthetic", tagNameRange, { elementId: el.id });
    let genTagRange: Range;

    if (tag === "button") {
      genTagRange = out.emit(".button", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
    } else if (tag === "input" || tag === "textarea") {
      out.raw("(");
      genTagRange = out.emit(".input", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
      out.raw(" { ");
      const typeAttr = el.attrs.find((a) => a.name === "type");
      const inputTypeStr = typeAttr && typeAttr.kind.tag === "str" ? typeAttr.kind.val : undefined;
      const isCheckOrFile =
        inputTypeStr === "checkbox" || inputTypeStr === "radio" || inputTypeStr === "file" ||
        el.attrs.some((a) => a.name === "checked");
      if (!el.attrs.some((a) => a.name === "value") && !isCheckOrFile) {
        pushDiag(tagNameRange, `<${tag}> needs value={…}`, "tsx-attr");
      }
      const valAttr = el.attrs.find((x) => x.name === "value");
      if (valAttr) {
        const gn = out.emit("value := ", "attrName", src.range(valAttr.nameStart, valAttr.nameEnd), { elementId: el.id, attrName: "value" });
        const node = attrNodes.get("value");
        if (node) node.genNameRange = gn;
      } else {
        out.raw("value := ");
      }
      emitValueOr(out, el, "value", '""', attrNodes);
      out.raw(", ");
      if (!el.attrs.some((a) => a.name === "field") && !el.attrs.some((a) => a.name === "onChange")) {
        pushDiag(tagNameRange, `<${tag}> needs field={…}`, "tsx-attr");
      }
      const fieldAttr = el.attrs.find((x) => x.name === "field");
      if (fieldAttr) {
        const gn = out.emit("field := ", "attrName", src.range(fieldAttr.nameStart, fieldAttr.nameEnd), { elementId: el.id, attrName: "field" });
        const node = attrNodes.get("field");
        if (node) node.genNameRange = gn;
      } else {
        out.raw("field := ");
      }
      emitValueOr(out, el, "field", "default", attrNodes);
      out.raw(", error := ");
      emitValueOr(out, el, "error", "none", attrNodes);
      out.raw(", placeholder := ");
      emitValueOr(out, el, "placeholder", '""', attrNodes);
      out.raw(", mode := (if ");
      emitValueOr(out, el, "multiline", tag === "textarea" ? "true" : "false", attrNodes);
      out.raw(" then .multiline else .singleLine)");
      if (typeAttr) {
        const gn = out.emit(", inputType := ", "attrName", src.range(typeAttr.nameStart, typeAttr.nameEnd), { elementId: el.id, attrName: "type" });
        const node = attrNodes.get("type");
        if (node) node.genNameRange = gn;
        if (typeAttr.kind.tag === "str") {
          const valRange = src.range(typeAttr.kind.valStart, typeAttr.kind.valEnd);
          if (!VALID_INPUT_TYPES.has(typeAttr.kind.val)) {
            pushDiag(valRange, `unsupported input type "${typeAttr.kind.val}"`, "tsx-attr");
            out.raw(".text");
          } else {
            const gv = out.emit(`.${typeAttr.kind.val}`, "attrValue", valRange, { elementId: el.id, attrName: "type" });
            if (node) node.genValueRange = gv;
          }
        } else if (typeAttr.kind.tag === "expr") {
          out.emit("LakeportStyle.ToInputType.toInputType (", "synthetic", src.range(typeAttr.kind.braceStart, typeAttr.kind.braceStart + 1), {
            elementId: el.id,
            attrName: "type"
          });
          out.appendSub(typeAttr.kind.sub);
          out.emit(")", "synthetic", src.range(typeAttr.kind.braceEnd - 1, typeAttr.kind.braceEnd), {
            elementId: el.id,
            attrName: "type"
          });
        } else {
          pushDiag(src.range(typeAttr.nameStart, typeAttr.nameEnd), "type requires a value", "tsx-attr");
          out.raw(".text");
        }
      }
      for (const bname of ["checked", "indeterminate", "required", "readOnly"]) {
        const a = el.attrs.find((x) => x.name === bname);
        if (a) {
          const gn = out.emit(`, ${bname} := `, "attrName", src.range(a.nameStart, a.nameEnd), { elementId: el.id, attrName: bname });
          const { genValRange } = emitAttrValue(out, a, el.id);
          const node = attrNodes.get(bname);
          if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
        }
      }
      for (const sname of ["min", "max", "step", "autoComplete", "name", "form"]) {
        const a = el.attrs.find((x) => x.name === sname);
        if (a) {
          const gn = out.emit(`, ${sname} := `, "attrName", src.range(a.nameStart, a.nameEnd), { elementId: el.id, attrName: sname });
          const gv = emitOptStringVal(out, a, el.id);
          const node = attrNodes.get(sname);
          if (node) { node.genNameRange = gn; node.genValueRange = gv; }
        }
      }
      out.raw(" })");
    } else if (tag === "a") {
      if (!el.attrs.some((a) => a.name === "href")) {
        pushDiag(tagNameRange, '<a> needs href="…" or href={…}', "tsx-attr");
      }
      out.raw("(");
      genTagRange = out.emit(".link", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
      out.raw(" { href := ");
      emitValueOr(out, el, "href", '""', attrNodes);
      const targetAttr = el.attrs.find((a) => a.name === "target");
      if (targetAttr) {
        const gn = out.emit(", target := ", "attrName", src.range(targetAttr.nameStart, targetAttr.nameEnd), { elementId: el.id, attrName: "target" });
        const node = attrNodes.get("target");
        if (node) node.genNameRange = gn;
        if (targetAttr.kind.tag === "str") {
          const valRange = src.range(targetAttr.kind.valStart, targetAttr.kind.valEnd);
          const map: Record<string, string> = { _self: ".self", _blank: ".blank", _parent: ".parent", _top: ".top" };
          const ctor = map[targetAttr.kind.val];
          if (ctor) {
            const gv = out.emit(ctor, "attrValue", valRange, { elementId: el.id, attrName: "target" });
            if (node) node.genValueRange = gv;
          } else {
            pushDiag(valRange, `unsupported <a> target "${targetAttr.kind.val}" (expected _self, _blank, _parent, _top)`, "tsx-attr");
            out.raw(".self");
          }
        } else if (targetAttr.kind.tag === "expr") {
          out.emit("LakeportStyle.ToLinkTarget.toLinkTarget (", "synthetic", src.range(targetAttr.kind.braceStart, targetAttr.kind.braceStart + 1), {
            elementId: el.id,
            attrName: "target"
          });
          out.appendSub(targetAttr.kind.sub);
          out.emit(")", "synthetic", src.range(targetAttr.kind.braceEnd - 1, targetAttr.kind.braceEnd), {
            elementId: el.id,
            attrName: "target"
          });
        } else {
          pushDiag(src.range(targetAttr.nameStart, targetAttr.nameEnd), "target requires a value", "tsx-attr");
          out.raw(".self");
        }
      }
      const relAttr = el.attrs.find((a) => a.name === "rel");
      if (relAttr) {
        const gn = out.emit(", rel := ", "attrName", src.range(relAttr.nameStart, relAttr.nameEnd), { elementId: el.id, attrName: "rel" });
        const gv = emitOptStringVal(out, relAttr, el.id);
        const node = attrNodes.get("rel");
        if (node) { node.genNameRange = gn; node.genValueRange = gv; }
      }
      out.raw(" })");
    } else if (tag === "select") {
      out.raw("(");
      genTagRange = out.emit(".select", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
      out.raw(" { value := ");
      emitValueOr(out, el, "value", '""', attrNodes);
      for (const sname of ["name", "form", "error"]) {
        const a = el.attrs.find((x) => x.name === sname);
        if (a) {
          const gn = out.emit(`, ${sname} := `, "attrName", src.range(a.nameStart, a.nameEnd), { elementId: el.id, attrName: sname });
          const gv = emitOptStringVal(out, a, el.id);
          const node = attrNodes.get(sname);
          if (node) { node.genNameRange = gn; node.genValueRange = gv; }
        }
      }
      for (const bname of ["multiple", "required"]) {
        const a = el.attrs.find((x) => x.name === bname);
        if (a) {
          const gn = out.emit(`, ${bname} := `, "attrName", src.range(a.nameStart, a.nameEnd), { elementId: el.id, attrName: bname });
          const { genValRange } = emitAttrValue(out, a, el.id);
          const node = attrNodes.get(bname);
          if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
        }
      }
      out.raw(" })");
    } else if (tag === "option") {
      out.raw("(");
      genTagRange = out.emit(".option", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
      out.raw(" { value := ");
      emitValueOr(out, el, "value", '""', attrNodes);
      for (const bname of ["selected", "disabled"]) {
        const a = el.attrs.find((x) => x.name === bname);
        if (a) {
          const gn = out.emit(`, ${bname} := `, "attrName", src.range(a.nameStart, a.nameEnd), { elementId: el.id, attrName: bname });
          const { genValRange } = emitAttrValue(out, a, el.id);
          const node = attrNodes.get(bname);
          if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
        }
      }
      out.raw(" })");
    } else if (tag === "optgroup") {
      out.raw("(");
      genTagRange = out.emit(".optgroup", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
      out.raw(" { label := ");
      emitValueOr(out, el, "label", '""', attrNodes);
      const disAttr = el.attrs.find((x) => x.name === "disabled");
      if (disAttr) {
        const gn = out.emit(", disabled := ", "attrName", src.range(disAttr.nameStart, disAttr.nameEnd), { elementId: el.id, attrName: "disabled" });
        const { genValRange } = emitAttrValue(out, disAttr, el.id);
        const node = attrNodes.get("disabled");
        if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
      }
      out.raw(" })");
    } else if (tag === "label") {
      out.raw("(");
      genTagRange = out.emit(".label", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
      out.raw(" { ");
      const forAttr = findAttrPair(el, "for", "htmlFor");
      if (forAttr) {
        const gn = out.emit("htmlFor := ", "attrName", src.range(forAttr.nameStart, forAttr.nameEnd), { elementId: el.id, attrName: forAttr.name });
        const gv = emitOptStringVal(out, forAttr, el.id);
        const node = attrNodes.get(forAttr.name);
        if (node) { node.genNameRange = gn; node.genValueRange = gv; }
      }
      out.raw(" })");
    } else if (tag === "form") {
      out.raw("(");
      genTagRange = out.emit(".form", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
      out.raw(" { ");
      let nf = 0;
      const nvAttr = el.attrs.find((a) => a.name === "noValidate");
      if (nvAttr) {
        nf++;
        const gn = out.emit("noValidate := ", "attrName", src.range(nvAttr.nameStart, nvAttr.nameEnd), { elementId: el.id, attrName: "noValidate" });
        const { genValRange } = emitAttrValue(out, nvAttr, el.id);
        const node = attrNodes.get("noValidate");
        if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
      }
      const validAttr = el.attrs.find((a) => a.name === "valid");
      if (validAttr) {
        if (nf > 0) out.raw(", ");
        const gn = out.emit("valid := ", "attrName", src.range(validAttr.nameStart, validAttr.nameEnd), { elementId: el.id, attrName: "valid" });
        const gv = emitOptBoolVal(out, validAttr, el.id);
        const node = attrNodes.get("valid");
        if (node) { node.genNameRange = gn; node.genValueRange = gv; }
      }
      out.raw(" })");
    } else if (tag === "dialog") {
      out.raw("(");
      genTagRange = out.emit(".dialog", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
      out.raw(" { ");
      const openAttr = findAttrPair(el, "open", "isOpen");
      let nd = 0;
      if (openAttr) {
        nd++;
        const gn = out.emit("isOpen := ", "attrName", src.range(openAttr.nameStart, openAttr.nameEnd), { elementId: el.id, attrName: openAttr.name });
        const { genValRange } = emitAttrValue(out, openAttr, el.id);
        const node = attrNodes.get(openAttr.name);
        if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
      }
      const modalAttr = el.attrs.find((a) => a.name === "modal");
      if (modalAttr) {
        if (nd > 0) out.raw(", ");
        const gn = out.emit("modal := ", "attrName", src.range(modalAttr.nameStart, modalAttr.nameEnd), { elementId: el.id, attrName: "modal" });
        const { genValRange } = emitAttrValue(out, modalAttr, el.id);
        const node = attrNodes.get("modal");
        if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
      }
      out.raw(" })");
    } else if (tag === "hr") {
      genTagRange = out.emit(".hr", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
    } else if (tag === "img") {
      if (!el.attrs.some((a) => a.name === "src")) {
        pushDiag(tagNameRange, '<img> needs src={url} or src="…"', "tsx-attr");
      }
      out.raw("(");
      genTagRange = out.emit(".image", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
      out.raw(" { src := ");
      emitValueOr(out, el, "src", '""', attrNodes);
      out.raw(", alt := ");
      emitValueOr(out, el, "alt", '""', attrNodes);
      const imgEnums: Array<[string, string, readonly string[], string]> = [
        ["fit", "fit", TSX_ENUMS.imgFit, "contain"],
        ["loading", "loading", TSX_ENUMS.imgLoading, "eager"],
        ["decoding", "decoding", TSX_ENUMS.imgDecoding, "auto"]
      ];
      for (const [name, field, values, fallback] of imgEnums) {
        const a = el.attrs.find((x) => x.name === name) ?? (name === "fit" ? el.attrs.find((x) => x.name === "objectFit") : undefined);
        out.raw(`, ${field} := `);
        if (!a) {
          out.raw(`.${fallback}`);
        } else if (a.kind.tag === "str") {
          const valRange = src.range(a.kind.valStart, a.kind.valEnd);
          if (!values.includes(a.kind.raw)) {
            pushDiag(valRange, `unsupported ${name} value ${a.kind.raw}`, "tsx-attr");
          }
          const enumLit = "." + (a.kind.raw === "scale-down" ? "scaleDown" : a.kind.raw);
          out.emit(enumLit, "attrValue", valRange, { elementId: el.id, attrName: a.name });
        } else {
          emitAttrValue(out, a, el.id);
        }
      }
      for (const name of ["width", "height"]) {
        const a = el.attrs.find((x) => x.name === name);
        if (a) {
          out.raw(`, ${name} := some (`);
          emitAttrValue(out, a, el.id);
          out.raw(")");
        }
      }
      out.raw(" })");
    } else if (tag === "native-view") {
      if (!el.attrs.some((a) => a.name === "view")) {
        pushDiag(tagNameRange, '<native-view> needs view="…" or view={…}', "tsx-attr");
      }
      out.raw("(");
      genTagRange = out.emit(".nativeView", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
      out.raw(" { viewType := ");
      emitValueOr(out, el, "view", '""', attrNodes);
      out.raw(", properties := ");
      emitValueOr(out, el, "props", "[]", attrNodes);
      out.raw(" })");
    } else if (isSvgEl) {
      const kind = tag === "g" ? "group" : tag;
      out.raw("(.svg { kind := ");
      genTagRange = out.emit(`.${kind}`, "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
      out.raw(", attributes := [");
      const amap = tag === "svg" ? SVG_ROOT_ATTR_MAP : svgShapeAttrMap(tag);
      const canonicalSeen = new Set<string>();
      for (const a of el.attrs) {
        const pair = amap.find(([k]) => k === a.name);
        if (pair) {
          if (canonicalSeen.has(pair[1])) {
            pushDiag(src.range(a.nameStart, a.nameEnd), `<${tag}> sets ${pair[1]} twice`, "tsx-svg");
          }
          canonicalSeen.add(pair[1]);
        }
      }
      let n = 0;
      for (const a of el.attrs) {
        if (amap.some(([k]) => k === a.name)) {
          const field =
            a.name === "stroke-width" ? "strokeWidth"
              : a.name === "stroke-linecap" ? "strokeLinecap"
              : a.name === "stroke-linejoin" ? "strokeLinejoin"
              : a.name === "fill-opacity" ? "fillOpacity"
              : a.name === "stroke-opacity" ? "strokeOpacity"
              : a.name === "fill-rule" ? "fillRule"
              : a.name === "clip-rule" ? "clipRule"
              : a.name === "clip-path" ? "clipPath"
              : a.name === "stop-color" ? "stopColor"
              : a.name === "stop-opacity" ? "stopOpacity"
              : a.name;
          if (n > 0) out.raw(", ");
          n++;
          const gn = out.emit(`(.${field}, `, "attrName", src.range(a.nameStart, a.nameEnd), {
            elementId: el.id,
            attrName: a.name
          });
          const { genValRange } = emitAttrValue(out, a, el.id);
          out.raw(")");
          const node = attrNodes.get(a.name);
          if (node) {
            node.genNameRange = gn;
            node.genValueRange = genValRange;
          }
        }
      }
      if (tag === "svg" && !el.attrs.some((a) => a.name === "viewBox")) {
        if (n > 0) out.raw(", ");
        out.raw(`(.viewBox, ${leanString(SVG_DEFAULT_VIEWBOX)})`);
      }
      out.raw("] })");
    } else {
      out.raw("(.container ");
      genTagRange = out.emit(tagLean(tag), "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
      out.raw(")");
    }

    const ariaLabelAttr = findAttrPair(el, "aria-label", "ariaLabel");
    const ariaLabelledByAttr = findAttrPair(el, "aria-labelledby", "ariaLabelledBy");
    const labelAttr = tag === "optgroup" ? undefined : el.attrs.find((a) => a.name === "label");
    const hasLabelProp = labelAttr ?? (
      ariaLabelAttr && (ariaLabelAttr.kind.tag === "str" || ariaLabelAttr.name === "aria-label")
        ? ariaLabelAttr
        : undefined
    );
    if (hasLabelProp) {
      const gn = out.emit(", label := ", "attrName", src.range(hasLabelProp.nameStart, hasLabelProp.nameEnd), {
        elementId: el.id,
        attrName: hasLabelProp.name
      });
      const { genValRange } = emitAttrValue(out, hasLabelProp, el.id);
      const node = attrNodes.get(hasLabelProp.name);
      if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
    } else if ((tag === "input" || tag === "textarea") && !ariaLabelAttr && !ariaLabelledByAttr && !el.attrs.some((a) => a.name === "id")) {
      pushDiag(tagNameRange, `<${tag}> needs label="…" (its accessible name)`, "tsx-attr");
    }

    const disabledAttr = el.attrs.find((a) => a.name === "disabled");
    const enabledAttr = el.attrs.find((a) => a.name === "enabled");
    if (disabledAttr) {
      const gn = out.emit(", enabled := !(", "attrName", src.range(disabledAttr.nameStart, disabledAttr.nameEnd), {
        elementId: el.id,
        attrName: "disabled"
      });
      const { genValRange } = emitAttrValue(out, disabledAttr, el.id);
      out.raw(")");
      const node = attrNodes.get("disabled");
      if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
    } else if (enabledAttr) {
      const gn = out.emit(", enabled := ", "attrName", src.range(enabledAttr.nameStart, enabledAttr.nameEnd), {
        elementId: el.id,
        attrName: "enabled"
      });
      const { genValRange } = emitAttrValue(out, enabledAttr, el.id);
      const node = attrNodes.get("enabled");
      if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
    }

    out.raw(", bindings := .ofList [");
    let evCount = 0;
    for (const [evName, evKind] of ELEMENT_EVENT_ATTRS) {
      const a = el.attrs.find((x) => x.name === evName);
      if (a) {
        if (a.kind.tag !== "expr") {
          pushDiag(src.range(a.nameStart, a.nameEnd), `${evName} takes an event handler expression`, "tsx-attr");
        }
        if (evCount > 0) out.raw(", ");
        evCount++;
        const gn = out.emit(`⟨.${evKind}, `, "attrName", src.range(a.nameStart, a.nameEnd), {
          elementId: el.id,
          attrName: evName
        });
        const { genValRange } = emitAttrValue(out, a, el.id);
        out.raw("⟩");
        const node = attrNodes.get(evName);
        if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
      }
    }
    out.raw("]");

    const routerAttr = el.attrs.find((a) => a.name === "router");
    if (routerAttr) {
      const gn = out.emit(", router := some (", "attrName", src.range(routerAttr.nameStart, routerAttr.nameEnd), {
        elementId: el.id,
        attrName: "router"
      });
      const { genValRange } = emitAttrValue(out, routerAttr, el.id);
      out.raw(")");
      const node = attrNodes.get("router");
      if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
    }

    const flipAttr = el.attrs.find((a) => a.name === "flip");
    const flipIdAttr = el.attrs.find((a) => a.name === "flipId");
    if (flipAttr) {
      const gn = out.emit(", flip := some (", "attrName", src.range(flipAttr.nameStart, flipAttr.nameEnd), {
        elementId: el.id,
        attrName: "flip"
      });
      const { genValRange } = emitAttrValue(out, flipAttr, el.id);
      out.raw(")");
      const node = attrNodes.get("flip");
      if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
    } else if (flipIdAttr) {
      const gn = out.emit(", flip := some { identity := ", "attrName", src.range(flipIdAttr.nameStart, flipIdAttr.nameEnd), {
        elementId: el.id,
        attrName: "flipId"
      });
      const { genValRange } = emitAttrValue(out, flipIdAttr, el.id);
      out.raw(" }");
      const node = attrNodes.get("flipId");
      if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
    }

    // Emit typed `a11y : ViewApi.A11yProps` when any accessibility attribute is authored.
    const idAttr = isSvgEl ? undefined : el.attrs.find((a) => a.name === "id");
    const roleAttr = el.attrs.find((a) => a.name === "role");
    const tabIndexAttr = el.attrs.find((a) => a.name === "tabIndex");
    const focusCmdAttr = el.attrs.find((a) => a.name === "focusCommand");
    const ariaDescribedByAttr = findAttrPair(el, "aria-describedby", "ariaDescribedBy");
    const ariaExpandedAttr = findAttrPair(el, "aria-expanded", "ariaExpanded");
    const ariaSelectedAttr = findAttrPair(el, "aria-selected", "ariaSelected");
    const ariaCheckedAttr = findAttrPair(el, "aria-checked", "ariaChecked");
    const ariaPressedAttr = findAttrPair(el, "aria-pressed", "ariaPressed");
    const ariaDisabledAttr = findAttrPair(el, "aria-disabled", "ariaDisabled");
    const ariaHiddenAttr = findAttrPair(el, "aria-hidden", "ariaHidden");
    const ariaLiveAttr = findAttrPair(el, "aria-live", "ariaLive");
    const ariaModalAttr = findAttrPair(el, "aria-modal", "ariaModal");
    const ariaControlsAttr = findAttrPair(el, "aria-controls", "ariaControls");
    const ariaCurrentAttr = findAttrPair(el, "aria-current", "ariaCurrent");

    const hasAnyA11y = Boolean(
      idAttr || roleAttr || tabIndexAttr || focusCmdAttr ||
      ariaLabelAttr || ariaLabelledByAttr || ariaDescribedByAttr ||
      ariaExpandedAttr || ariaSelectedAttr || ariaCheckedAttr ||
      ariaPressedAttr || ariaDisabledAttr || ariaHiddenAttr ||
      ariaLiveAttr || ariaModalAttr || ariaControlsAttr || ariaCurrentAttr
    );
    if (hasAnyA11y) {
      out.raw(", a11y := { ");
      let na = 0;
      const pushSep = () => { if (na > 0) out.raw(", "); na++; };

      for (const [fname, attr] of [
        ["id", idAttr],
        ["ariaLabel", ariaLabelAttr],
        ["ariaLabelledBy", ariaLabelledByAttr],
        ["ariaDescribedBy", ariaDescribedByAttr],
        ["ariaControls", ariaControlsAttr]
      ] as const) {
        if (attr) {
          pushSep();
          const gn = out.emit(`${fname} := `, "attrName", src.range(attr.nameStart, attr.nameEnd), { elementId: el.id, attrName: attr.name });
          const gv = emitOptStringVal(out, attr, el.id);
          const node = attrNodes.get(attr.name);
          if (node) { node.genNameRange = gn; node.genValueRange = gv; }
        }
      }

      if (roleAttr) {
        pushSep();
        const gn = out.emit("role := ", "attrName", src.range(roleAttr.nameStart, roleAttr.nameEnd), { elementId: el.id, attrName: "role" });
        const node = attrNodes.get("role");
        if (node) node.genNameRange = gn;
        if (roleAttr.kind.tag === "str") {
          const valRange = src.range(roleAttr.kind.valStart, roleAttr.kind.valEnd);
          if (VALID_ARIA_ROLES.has(roleAttr.kind.val)) {
            const ctor = roleAttr.kind.val === "switch" ? ".«switch»" : `.${roleAttr.kind.val}`;
            const gv = out.emit(`some ${ctor}`, "attrValue", valRange, { elementId: el.id, attrName: "role" });
            if (node) node.genValueRange = gv;
          } else {
            pushDiag(valRange, `unsupported ARIA role "${roleAttr.kind.val}"`, "tsx-attr");
            out.raw("none");
          }
        } else if (roleAttr.kind.tag === "expr") {
          out.emit("LakeportStyle.ToAriaRole.toAriaRole (", "synthetic", src.range(roleAttr.kind.braceStart, roleAttr.kind.braceStart + 1), {
            elementId: el.id,
            attrName: "role"
          });
          out.appendSub(roleAttr.kind.sub);
          out.emit(")", "synthetic", src.range(roleAttr.kind.braceEnd - 1, roleAttr.kind.braceEnd), {
            elementId: el.id,
            attrName: "role"
          });
        } else {
          pushDiag(src.range(roleAttr.nameStart, roleAttr.nameEnd), "role requires a value", "tsx-attr");
          out.raw("none");
        }
      }

      if (tabIndexAttr) {
        pushSep();
        const gn = out.emit("tabIndex := ", "attrName", src.range(tabIndexAttr.nameStart, tabIndexAttr.nameEnd), { elementId: el.id, attrName: "tabIndex" });
        const node = attrNodes.get("tabIndex");
        if (node) node.genNameRange = gn;
        if (tabIndexAttr.kind.tag === "str") {
          const valRange = src.range(tabIndexAttr.kind.valStart, tabIndexAttr.kind.valEnd);
          if (/^-?\d+$/.test(tabIndexAttr.kind.val)) {
            const gv = out.emit(`some (${tabIndexAttr.kind.val} : Int)`, "attrValue", valRange, { elementId: el.id, attrName: "tabIndex" });
            if (node) node.genValueRange = gv;
          } else {
            pushDiag(valRange, `tabIndex must be an integer (got "${tabIndexAttr.kind.val}")`, "tsx-attr");
            out.raw("none");
          }
        } else if (tabIndexAttr.kind.tag === "expr") {
          out.emit("LakeportStyle.ToTabIndex.toTabIndex (", "synthetic", src.range(tabIndexAttr.kind.braceStart, tabIndexAttr.kind.braceStart + 1), {
            elementId: el.id,
            attrName: "tabIndex"
          });
          out.appendSub(tabIndexAttr.kind.sub);
          out.emit(")", "synthetic", src.range(tabIndexAttr.kind.braceEnd - 1, tabIndexAttr.kind.braceEnd), {
            elementId: el.id,
            attrName: "tabIndex"
          });
        } else {
          pushDiag(src.range(tabIndexAttr.nameStart, tabIndexAttr.nameEnd), "tabIndex requires an integer value", "tsx-attr");
          out.raw("none");
        }
      }

      for (const [fname, attr] of [
        ["ariaExpanded", ariaExpandedAttr],
        ["ariaSelected", ariaSelectedAttr],
        ["ariaDisabled", ariaDisabledAttr],
        ["ariaHidden", ariaHiddenAttr],
        ["ariaModal", ariaModalAttr]
      ] as const) {
        if (attr) {
          pushSep();
          const gn = out.emit(`${fname} := `, "attrName", src.range(attr.nameStart, attr.nameEnd), { elementId: el.id, attrName: attr.name });
          const gv = emitOptBoolVal(out, attr, el.id);
          const node = attrNodes.get(attr.name);
          if (node) { node.genNameRange = gn; node.genValueRange = gv; }
        }
      }

      for (const [fname, attr] of [
        ["ariaChecked", ariaCheckedAttr],
        ["ariaPressed", ariaPressedAttr]
      ] as const) {
        if (attr) {
          pushSep();
          const gn = out.emit(`${fname} := `, "attrName", src.range(attr.nameStart, attr.nameEnd), { elementId: el.id, attrName: attr.name });
          const node = attrNodes.get(attr.name);
          if (node) node.genNameRange = gn;
          if (attr.kind.tag === "bool") {
            const gv = out.emit("some .true", "attrValue", src.range(attr.nameStart, attr.nameEnd), { elementId: el.id, attrName: attr.name });
            if (node) node.genValueRange = gv;
          } else if (attr.kind.tag === "str") {
            const valRange = src.range(attr.kind.valStart, attr.kind.valEnd);
            if (VALID_ARIA_TRISTATE.has(attr.kind.val)) {
              const gv = out.emit(`some .${attr.kind.val}`, "attrValue", valRange, { elementId: el.id, attrName: attr.name });
              if (node) node.genValueRange = gv;
            } else {
              pushDiag(valRange, `unsupported ${attr.name} value "${attr.kind.val}" (expected true, false, or mixed)`, "tsx-attr");
              out.raw("none");
            }
          } else {
            out.emit("LakeportStyle.ToAriaTriState.toAriaTriState (", "synthetic", src.range(attr.kind.braceStart, attr.kind.braceStart + 1), {
              elementId: el.id,
              attrName: attr.name
            });
            out.appendSub(attr.kind.sub);
            out.emit(")", "synthetic", src.range(attr.kind.braceEnd - 1, attr.kind.braceEnd), {
              elementId: el.id,
              attrName: attr.name
            });
          }
        }
      }

      if (ariaLiveAttr) {
        pushSep();
        const gn = out.emit("ariaLive := ", "attrName", src.range(ariaLiveAttr.nameStart, ariaLiveAttr.nameEnd), { elementId: el.id, attrName: ariaLiveAttr.name });
        const node = attrNodes.get(ariaLiveAttr.name);
        if (node) node.genNameRange = gn;
        if (ariaLiveAttr.kind.tag === "str") {
          const valRange = src.range(ariaLiveAttr.kind.valStart, ariaLiveAttr.kind.valEnd);
          if (VALID_ARIA_LIVE.has(ariaLiveAttr.kind.val)) {
            const gv = out.emit(`some .${ariaLiveAttr.kind.val}`, "attrValue", valRange, { elementId: el.id, attrName: ariaLiveAttr.name });
            if (node) node.genValueRange = gv;
          } else {
            pushDiag(valRange, `unsupported aria-live value "${ariaLiveAttr.kind.val}" (expected off, polite, or assertive)`, "tsx-attr");
            out.raw("none");
          }
        } else if (ariaLiveAttr.kind.tag === "expr") {
          out.emit("LakeportStyle.ToAriaLive.toAriaLive (", "synthetic", src.range(ariaLiveAttr.kind.braceStart, ariaLiveAttr.kind.braceStart + 1), {
            elementId: el.id,
            attrName: ariaLiveAttr.name
          });
          out.appendSub(ariaLiveAttr.kind.sub);
          out.emit(")", "synthetic", src.range(ariaLiveAttr.kind.braceEnd - 1, ariaLiveAttr.kind.braceEnd), {
            elementId: el.id,
            attrName: ariaLiveAttr.name
          });
        } else {
          pushDiag(src.range(ariaLiveAttr.nameStart, ariaLiveAttr.nameEnd), "aria-live requires a value", "tsx-attr");
          out.raw("none");
        }
      }

      if (ariaCurrentAttr) {
        pushSep();
        const gn = out.emit("ariaCurrent := ", "attrName", src.range(ariaCurrentAttr.nameStart, ariaCurrentAttr.nameEnd), { elementId: el.id, attrName: ariaCurrentAttr.name });
        const node = attrNodes.get(ariaCurrentAttr.name);
        if (node) node.genNameRange = gn;
        if (ariaCurrentAttr.kind.tag === "bool") {
          const gv = out.emit("some .true", "attrValue", src.range(ariaCurrentAttr.nameStart, ariaCurrentAttr.nameEnd), { elementId: el.id, attrName: ariaCurrentAttr.name });
          if (node) node.genValueRange = gv;
        } else if (ariaCurrentAttr.kind.tag === "str") {
          const valRange = src.range(ariaCurrentAttr.kind.valStart, ariaCurrentAttr.kind.valEnd);
          if (VALID_ARIA_CURRENT.has(ariaCurrentAttr.kind.val)) {
            const gv = out.emit(`some .${ariaCurrentAttr.kind.val}`, "attrValue", valRange, { elementId: el.id, attrName: ariaCurrentAttr.name });
            if (node) node.genValueRange = gv;
          } else {
            pushDiag(valRange, `unsupported aria-current value "${ariaCurrentAttr.kind.val}"`, "tsx-attr");
            out.raw("none");
          }
        } else {
          out.emit("LakeportStyle.ToAriaCurrent.toAriaCurrent (", "synthetic", src.range(ariaCurrentAttr.kind.braceStart, ariaCurrentAttr.kind.braceStart + 1), {
            elementId: el.id,
            attrName: ariaCurrentAttr.name
          });
          out.appendSub(ariaCurrentAttr.kind.sub);
          out.emit(")", "synthetic", src.range(ariaCurrentAttr.kind.braceEnd - 1, ariaCurrentAttr.kind.braceEnd), {
            elementId: el.id,
            attrName: ariaCurrentAttr.name
          });
        }
      }

      if (focusCmdAttr) {
        pushSep();
        const gn = out.emit("focusCommand := ", "attrName", src.range(focusCmdAttr.nameStart, focusCmdAttr.nameEnd), { elementId: el.id, attrName: "focusCommand" });
        const { genValRange } = emitAttrValue(out, focusCmdAttr, el.id);
        const node = attrNodes.get("focusCommand");
        if (node) { node.genNameRange = gn; node.genValueRange = genValRange; }
      }

      out.raw(" }");
    }

    out.raw(" } : ViewApi.ElementProps _ _)");
    return genTagRange;
  };

  const childNewlines = (ch: ParsedChildInternal): number => {
    if (ch.tag === "elem") return src.nlCount(ch.elem.start, ch.elem.end);
    if (ch.tag === "expr") return src.nlCount(ch.innerStart, ch.innerEnd);
    return 0;
  };

  const unaccountedNewlines = (el: ParsedElemInternal): number => {
    const total = src.nlCount(el.start, el.end);
    let produced = 0;
    for (const a of el.attrs) {
      if (a.kind.tag === "expr") produced += src.nlCount(a.kind.innerStart, a.kind.innerEnd);
    }
    for (const ch of el.children) {
      produced += childNewlines(ch);
    }
    return Math.max(0, total - produced);
  };

  const emitSlots = (out: OutBuf, el: ParsedElemInternal, svgMode: boolean): LpChildNode[] => {
    const parentIsComp = isComponentTag(el.tag);
    out.emit("[", "synthetic", src.range(el.openTagEnd - 1, el.openTagEnd), { elementId: el.id });
    const childNodes: LpChildNode[] = [];
    let k = 0;

    for (const ch of el.children) {
      if (ch.tag === "empty") {
        childNodes.push({ kind: "empty", lpRange: src.range(ch.start, ch.end) });
      } else if (ch.tag === "text") {
        const txt = jsxText(ch.raw);
        const lpR = src.range(ch.start, ch.end);
        if (txt.length > 0) {
          if (svgMode) {
            pushDiag(
              lpR,
              `<${el.tag}> content must be ${[...SVG_CHILD_TAGS].map((t) => `<${t}>`).join(", ")} elements, not text`,
              "tsx-svg"
            );
          } else {
            if (k > 0) out.raw(", ");
            const gr = out.emit(`LakeportStyle.textChild ${leanString(txt)}`, "childText", lpR, { elementId: el.id });
            childNodes.push({ kind: "text", raw: ch.raw, text: txt, lpRange: lpR, genRange: gr });
            k++;
          }
        }
      } else if (ch.tag === "expr") {
        if (k > 0) out.raw(", ");
        k++;
        const lpR = src.range(ch.start, ch.end);
        const innerR = src.range(ch.innerStart, ch.innerEnd);
        const gs = out.curPos();
        out.emit("LakeportStyle.ToChildren.toChildren (", "synthetic", src.range(ch.start, ch.start + 1), {
          elementId: el.id
        });
        const { range: subR } = out.appendSub(ch.sub);
        out.emit(")", "synthetic", src.range(ch.end - 1, ch.end), { elementId: el.id });
        const fullGenR: Range = { start: gs, end: out.curPos() };
        out.spans.push({
          kind: "childExpr",
          lpRange: innerR,
          genRange: fullGenR,
          verbatim: false,
          elementId: el.id
        });
        childNodes.push({
          kind: "expr",
          lpRange: lpR,
          innerRange: innerR,
          genRange: fullGenR,
          genInnerRange: subR
        });
      } else if (ch.tag === "elem") {
        const subEl = ch.elem;
        if (subEl.tag === "" && !svgMode) {
          if (k > 0) out.raw(", ");
          k++;
          out.emit("LakeportStyle.ToChildren.toChildren (", "synthetic", src.range(subEl.start, subEl.openTagEnd), {
            elementId: subEl.id
          });
          const subNode = emitElement(out, subEl, false);
          out.raw(")");
          childNodes.push({ kind: "elem", elem: subNode, lpRange: src.range(ch.start, ch.end) });
          continue;
        }
        const subIsComp = isComponentTag(subEl.tag);
        if (svgMode) {
          if (!subIsComp && !SVG_CHILD_TAGS.has(subEl.tag)) {
            pushDiag(
              src.range(subEl.tagNameStart, subEl.tagNameEnd),
              `unknown svg child <${subEl.tag}> (supported inside <svg>: ${[...SVG_CHILD_TAGS].join(", ")})`,
              "tsx-svg"
            );
            continue;
          }
        } else if (!parentIsComp && SVG_CHILD_TAGS.has(subEl.tag)) {
          pushDiag(
            src.range(subEl.tagNameStart, subEl.tagNameEnd),
            `<${subEl.tag}> must be inside <svg>, not <${el.tag}>`,
            "tsx-svg"
          );
          continue;
        }
        if (k > 0) out.raw(", ");
        k++;
        const keyed = subEl.attrs.some((a) => a.name === "key");
        out.emit(
          keyed ? "LakeportStyle.keyedChild " : "LakeportStyle.child ",
          "synthetic",
          src.range(subEl.start, subEl.openTagEnd),
          { elementId: subEl.id }
        );
        const subNode = emitElement(out, subEl, svgMode && !subIsComp);
        childNodes.push({ kind: "elem", elem: subNode, lpRange: src.range(ch.start, ch.end) });
      }
    }

    const closeRef = el.closeTagStart !== undefined
      ? src.range(el.closeTagStart, el.end)
      : src.range(Math.max(el.start, el.end - 1), el.end);
    out.emit("]", "synthetic", closeRef, { elementId: el.id });
    return childNodes;
  };

  const emitElement = (out: OutBuf, el: ParsedElemInternal, inSvgOverride?: boolean): LpElementNode => {
    const tag = el.tag;
    const inSvg = inSvgOverride ?? el.inSvgContext;
    const isComp = isComponentTag(tag);
    const tagNameRange = src.range(el.tagNameStart, el.tagNameEnd);
    const openTagRange = src.range(el.start, el.openTagEnd);
    const closeTagRange = el.closeTagStart !== undefined ? src.range(el.closeTagStart, el.end) : undefined;
    const closeTagNameRange = el.closeTagNameStart !== undefined && el.closeTagNameEnd !== undefined
      ? src.range(el.closeTagNameStart, el.closeTagNameEnd)
      : undefined;

    if (tag === "") {
      const elemGenStart = out.curPos();
      out.emit("(LakeportStyle.fragment ", "synthetic", openTagRange, { elementId: el.id });
      const emittedChildren = emitSlots(out, el, false);
      out.emit(")", "synthetic", closeTagRange ?? openTagRange, { elementId: el.id });
      const elemGenEnd = out.curPos();
      const extraNl = unaccountedNewlines(el);
      if (extraNl > 0) out.raw("\n".repeat(extraNl));
      const node: LpElementNode = {
        id: el.id,
        tag: "",
        isComponent: false,
        selfClosing: false,
        lpRange: src.range(el.start, el.end),
        openTagRange,
        openTagNameRange: tagNameRange,
        closeTagRange,
        closeTagNameRange,
        closeTagName: el.closeTagName,
        attrs: [],
        children: emittedChildren,
        parentId: el.parentId,
        inSvgContext: false,
        genElemRange: { start: elemGenStart, end: elemGenEnd }
      };
      elementById.set(el.id, node);
      return node;
    }

    // Duplicate attribute diagnostics (highlight the duplicate attribute name!)
    const seenAttrNames = new Map<string, ParsedAttrInternal>();
    for (const a of el.attrs) {
      if (seenAttrNames.has(a.name)) {
        pushDiag(src.range(a.nameStart, a.nameEnd), `duplicate attribute ${a.name} on <${tag}>`, "tsx-attr");
      } else {
        seenAttrNames.set(a.name, a);
      }
    }

    // Build LpAttrNode entries
    const attrNodeList: LpAttrNode[] = [];
    const attrNodeMap = new Map<string, LpAttrNode>();
    for (const a of el.attrs) {
      const node: LpAttrNode = {
        name: a.name,
        nameRange: src.range(a.nameStart, a.nameEnd),
        attrRange: src.range(a.nameStart, a.attrEnd),
        valueKind: a.kind.tag === "str" ? "string" : a.kind.tag === "expr" ? "expr" : "bool",
        valueRange:
          a.kind.tag === "str" ? src.range(a.kind.valStart, a.kind.valEnd)
            : a.kind.tag === "expr" ? src.range(a.kind.braceStart, a.kind.braceEnd)
            : undefined,
        rawValue: a.kind.tag === "str" ? a.kind.raw : undefined,
        stringValue: a.kind.tag === "str" ? a.kind.val : undefined
      };
      attrNodeList.push(node);
      if (!attrNodeMap.has(a.name)) attrNodeMap.set(a.name, node);
    }

    const elemGenStart = out.curPos();
    const keyAttr = el.attrs.find((a) => a.name === "key");
    if (keyAttr) {
      const gn = out.emit("(LakeportStyle.keyed ", "attrName", src.range(keyAttr.nameStart, keyAttr.nameEnd), {
        elementId: el.id,
        attrName: "key"
      });
      const { genValRange } = emitAttrValue(out, keyAttr, el.id);
      out.raw(" ");
      const kn = attrNodeMap.get("key");
      if (kn) { kn.genNameRange = gn; kn.genValueRange = genValRange; }
    }

    let genTagRange: Range | undefined;
    let emittedChildren: LpChildNode[] = [];

    if (isComp) {
      out.emit("(", "synthetic", src.range(el.start, el.start + 1), { elementId: el.id });
      genTagRange = out.emit(tag, "componentTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
      for (const a of el.attrs) {
        if (a.name === "key") continue;
        if (!isValidLeanIdentAscii(a.name)) {
          pushDiag(src.range(a.nameStart, a.nameEnd), `component props must be Lean identifiers (got ${a.name})`, "tsx-attr");
          continue;
        }
        const wholeStart = out.curPos();
        out.raw(" (");
        const gn = out.emit(a.name, "attrName", src.range(a.nameStart, a.nameEnd), {
          elementId: el.id,
          attrName: a.name
        });
        out.raw(" := ");
        const { genValRange } = emitAttrValue(out, a, el.id);
        out.raw(")");
        const node = attrNodeMap.get(a.name);
        if (node) {
          node.genNameRange = gn;
          node.genValueRange = genValRange;
          node.genWholeRange = { start: wholeStart, end: out.curPos() };
        }
      }
      if (el.children.length > 0) {
        out.emit(" (children := LakeportStyle.Slots.mk ", "synthetic", openTagRange, { elementId: el.id });
        emittedChildren = emitSlots(out, el, false);
        out.raw(")");
      }
      out.emit(")", "synthetic", closeTagRange ?? openTagRange, { elementId: el.id });
    } else if (inSvg && !SVG_CHILD_TAGS.has(tag)) {
      pushDiag(
        tagNameRange,
        `unknown svg child <${tag}> (supported inside <svg>: ${[...SVG_CHILD_TAGS].join(", ")})`,
        "tsx-svg"
      );
      genTagRange = out.emit("LakeportStyle.unknownElement", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
    } else if (!(HTML_TAG_SET.has(tag) || tag === "img" || tag === "native-view" || tag === "svg" || SVG_CHILD_TAGS.has(tag))) {
      pushDiag(tagNameRange, `unknown element <${tag}>`, "tsx-tag");
      genTagRange = out.emit("LakeportStyle.unknownElement", "builtinTag", tagNameRange, {
        elementId: el.id,
        tagName: tag,
        closeTagNameRange
      });
    } else {
      const allowed = new Set<string>(
        tag === "svg" ? SVG_ROOT_ATTR_MAP.map(([k]) => k)
          : SVG_CHILD_TAGS.has(tag) ? svgShapeAttrMap(tag).map(([k]) => k)
          : tag === "img" ? IMG_ATTRS
          : tag === "native-view" ? NATIVE_VIEW_ATTRS
          : (tag === "input" || tag === "textarea") ? INPUT_ATTRS
          : tag === "a" ? LINK_ATTRS
          : tag === "select" ? SELECT_ATTRS
          : tag === "option" ? OPTION_ATTRS
          : tag === "optgroup" ? OPTGROUP_ATTRS
          : tag === "label" ? LABEL_ATTRS
          : tag === "form" ? FORM_ATTRS
          : tag === "dialog" ? DIALOG_ATTRS
          : []
      );
      const leaf = LEAF_TAGS.has(tag);
      if (leaf) {
        for (const ch of el.children) {
          if (ch.tag === "empty") continue;
          if (ch.tag === "text" && jsxText(ch.raw).length === 0) continue;
          pushDiag(src.range(ch.start, ch.end), `<${tag}> takes no children`, "tsx-attr");
        }
      }
      if (SVG_CHILD_TAGS.has(tag)) {
        for (const req of svgShapeRequired(tag)) {
          if (!el.attrs.some((a) => a.name === req)) {
            pushDiag(tagNameRange, `<${tag}> needs ${req}`, "tsx-svg");
          }
        }
      }
      out.emit("(LakeportStyle.element ", "synthetic", openTagRange, { elementId: el.id });
      const styleSub = new OutBuf();
      emitAttrsStruct(styleSub, el, allowed, attrNodeMap);
      out.raw("(");
      const { shiftPos } = out.appendSub(styleSub);
      // Shift attrNode gen ranges that were recorded inside styleSub
      for (const aNode of attrNodeList) {
        if (aNode.name === "class" || aNode.name === "className" || aNode.name.startsWith("data-") || aNode.name.startsWith("--") || aNode.name === "draggable" || aNode.name === "dropZone") {
          if (aNode.genNameRange) {
            aNode.genNameRange = { start: shiftPos(aNode.genNameRange.start), end: shiftPos(aNode.genNameRange.end) };
          }
          if (aNode.genValueRange) {
            aNode.genValueRange = { start: shiftPos(aNode.genValueRange.start), end: shiftPos(aNode.genValueRange.end) };
          }
          if (aNode.classTokens) {
            for (const ct of aNode.classTokens) {
              if (ct.genRange) {
                ct.genRange = { start: shiftPos(ct.genRange.start), end: shiftPos(ct.genRange.end) };
              }
            }
          }
        }
      }
      out.raw(") ");
      genTagRange = emitElementProps(out, el, attrNodeMap);
      out.raw(" ");

      if (leaf) {
        out.raw("[]");
      } else if (tag === "svg" || SVG_CONTAINER_TAG_SET.has(tag)) {
        emittedChildren = emitSlots(out, el, true);
      } else if (tag === "button" && el.children.length === 0) {
        const lbl = el.attrs.find((a) => a.name === "label");
        if (lbl) {
          out.raw("[LakeportStyle.textChild (");
          emitAttrValue(out, lbl, el.id);
          out.raw(")]");
        } else {
          out.raw("[]");
        }
      } else {
        emittedChildren = emitSlots(out, el, false);
      }
      out.emit(")", "synthetic", closeTagRange ?? openTagRange, { elementId: el.id });
    }

    if (keyAttr) {
      out.emit(")", "synthetic", closeTagRange ?? openTagRange, { elementId: el.id });
    }

    const elemGenEnd = out.curPos();
    const extraNl = unaccountedNewlines(el);
    if (extraNl > 0) {
      out.raw("\n".repeat(extraNl));
    }

    const node: LpElementNode = {
      id: el.id,
      tag,
      isComponent: isComp,
      selfClosing: el.selfClosing,
      lpRange: src.range(el.start, el.end),
      openTagRange,
      openTagNameRange: tagNameRange,
      closeTagRange,
      closeTagNameRange,
      closeTagName: el.closeTagName,
      attrs: attrNodeList,
      children: emittedChildren,
      parentId: el.parentId,
      inSvgContext: inSvg,
      genElemRange: { start: elemGenStart, end: elemGenEnd },
      genTagNameRange: genTagRange
    };
    elementById.set(el.id, node);
    return node;
  };

  const parseElement = (start: number, inSvgContext: boolean, parentId?: number): { elem: ParsedElemInternal; next: number } | { error: string; errorPos: number } => {
    const n = lpText.length;
    if (start >= n || lpText[start] !== "<") {
      return { error: "expected a tag name", errorPos: start };
    }
    const elemId = nextElemId++;
    let tag = "";
    let tagNameStart = start;
    let tagNameEnd = start + 2;
    const attrs: ParsedAttrInternal[] = [];
    let i = start;
    let selfCloseEnd: number | null = null;
    let openTagEnd = start + 2;

    if (lpText.startsWith("<>", start)) {
      tag = "";
      i = start + 2;
      openTagEnd = start + 2;
    } else {
      const tn = parseTagName(lpText, start + 1);
      if (!tn) {
        return { error: "expected a tag name", errorPos: start + 1 };
      }
      tag = tn.name;
      tagNameStart = start + 1;
      tagNameEnd = tn.end;
      i = tn.end;
      openTagEnd = tn.end;

      while (true) {
        const k = skipWs(lpText, i);
        if (lpText.startsWith("/>", k)) {
          selfCloseEnd = k + 2;
          openTagEnd = k + 2;
          break;
        }
        if (k < n && lpText[k] === ">") {
          openTagEnd = k + 1;
          i = k + 1;
          break;
        }
        if (k >= n) {
          return { error: `unclosed opening tag <${tag}`, errorPos: start };
        }
        if (k === i && attrs.length > 0) {
          return { error: "expected whitespace before attribute", errorPos: k };
        }
        const an = parseAttrName(lpText, k);
        if (!an) {
          return { error: `expected an attribute name, "/>" or ">" in <${tag}>`, errorPos: k };
        }
        let attrKind: ParsedAttrInternal["kind"] = { tag: "bool" };
        let j = an.end;
        const j2 = skipWs(lpText, an.end);
        if (j2 < n && lpText[j2] === "=") {
          const j3 = skipWs(lpText, j2 + 1);
          if (j3 < n && (lpText[j3] === '"' || lpText[j3] === "'")) {
            const q = lpText[j3];
            const closeQ = lpText.indexOf(q, j3 + 1);
            if (closeQ === -1) {
              return { error: "unterminated attribute string", errorPos: j3 };
            }
            const raw = lpText.slice(j3 + 1, closeQ);
            attrKind = {
              tag: "str",
              val: htmlUnescape(raw),
              raw,
              valStart: j3,
              valEnd: closeQ + 1,
              rawStart: j3 + 1,
              rawEnd: closeQ
            };
            j = closeQ + 1;
          } else if (j3 < n && lpText[j3] === "{") {
            const subOut = new OutBuf();
            const res = lowerCode(subOut, j3 + 1, true, false);
            if ("error" in res) return res;
            attrKind = {
              tag: "expr",
              sub: subOut,
              innerStart: j3 + 1,
              innerEnd: res.next,
              braceStart: j3,
              braceEnd: res.next + 1
            };
            j = res.next + 1;
          } else {
            return { error: `expected "…" or {…} after ${an.name}=`, errorPos: j3 };
          }
        }
        attrs.push({
          name: an.name,
          nameStart: k,
          nameEnd: an.end,
          attrEnd: j,
          kind: attrKind
        });
        i = j;
      }
    }

    if (selfCloseEnd !== null) {
      return {
        elem: {
          id: elemId,
          tag,
          tagNameStart,
          tagNameEnd,
          openTagEnd,
          attrs,
          children: [],
          start,
          end: selfCloseEnd,
          selfClosing: true,
          inSvgContext,
          parentId
        },
        next: selfCloseEnd
      };
    }

    const children: ParsedChildInternal[] = [];
    while (true) {
      if (i >= n) {
        pushDiag(src.range(tagNameStart, tagNameEnd), tag === "" ? "unclosed fragment <>" : `unclosed <${tag}>`, "tsx-syntax");
        return {
          elem: {
            id: elemId,
            tag,
            tagNameStart,
            tagNameEnd,
            openTagEnd,
            attrs,
            children,
            start,
            end: n,
            selfClosing: false,
            inSvgContext,
            parentId
          },
          next: n
        };
      }
      if (lpText.startsWith("</", i)) {
        const k1 = skipWs(lpText, i + 2);
        if (k1 < n && lpText[k1] === ">") {
          const endPos = k1 + 1;
          if (tag !== "") {
            pushDiag(src.range(i, endPos), `closing tag </> does not match <${tag}>`, "tsx-tag-mismatch");
          }
          return {
            elem: {
              id: elemId,
              tag,
              tagNameStart,
              tagNameEnd,
              openTagEnd,
              attrs,
              children,
              start,
              end: endPos,
              selfClosing: false,
              closeTagStart: i,
              closeTagNameStart: i,
              closeTagNameEnd: endPos,
              closeTagName: "",
              inSvgContext,
              parentId
            },
            next: endPos
          };
        }
        const cn = parseTagName(lpText, k1);
        if (!cn) {
          return { error: "malformed closing tag", errorPos: i };
        }
        const k2 = skipWs(lpText, cn.end);
        if (k2 >= n || lpText[k2] !== ">") {
          return { error: "malformed closing tag", errorPos: i };
        }
        const endPos = k2 + 1;
        if (cn.name !== tag) {
          const openDisp = tag === "" ? "<>" : `<${tag}>`;
          pushDiag(
            src.range(k1, cn.end),
            `closing tag </${cn.name}> does not match ${openDisp}`,
            "tsx-tag-mismatch",
            1,
            [{
              location: { uri: `file://${lpPath}`, range: src.range(tagNameStart, tagNameEnd) },
              message: `opening tag ${openDisp} is here`
            }]
          );
        }
        return {
          elem: {
            id: elemId,
            tag,
            tagNameStart,
            tagNameEnd,
            openTagEnd,
            attrs,
            children,
            start,
            end: endPos,
            selfClosing: false,
            closeTagStart: i,
            closeTagNameStart: k1,
            closeTagNameEnd: cn.end,
            closeTagName: cn.name,
            inSvgContext,
            parentId
          },
          next: endPos
        };
      }
      const c = lpText[i];
      if (c === "<") {
        if (i + 1 < n && (isAsciiAlpha(lpText[i + 1]) || lpText[i + 1] === ">")) {
          const subRes = parseElement(i, tag === "svg" || SVG_CONTAINER_TAG_SET.has(tag), elemId);
          if ("error" in subRes) return subRes;
          children.push({ tag: "elem", elem: subRes.elem, start: i, end: subRes.next });
          i = subRes.next;
        } else {
          return { error: `unexpected "<" in children of <${tag}> (use &lt;)`, errorPos: i };
        }
      } else if (c === "{") {
        const subOut = new OutBuf();
        const res = lowerCode(subOut, i + 1, true, tag === "svg" || SVG_CONTAINER_TAG_SET.has(tag));
        if ("error" in res) return res;
        const inner = lpText.slice(i + 1, res.next);
        if (isOnlyCommentsAndWs(inner)) {
          children.push({ tag: "empty", start: i, end: res.next + 1 });
        } else {
          children.push({ tag: "expr", sub: subOut, start: i, end: res.next + 1, innerStart: i + 1, innerEnd: res.next });
        }
        i = res.next + 1;
      } else if (c === "}") {
        return { error: `unexpected "}" in children of <${tag}>`, errorPos: i };
      } else {
        const textStart = i;
        while (i < n && lpText[i] !== "<" && lpText[i] !== "{" && lpText[i] !== "}") i++;
        children.push({ tag: "text", raw: lpText.slice(textStart, i), start: textStart, end: i });
      }
    }
  };

  const lowerCode = (
    out: OutBuf,
    startIdx: number,
    stopBrace: boolean,
    inSvg: boolean
  ): { next: number } | { error: string; errorPos: number } => {
    const n = lpText.length;
    let i = startIdx;
    const depth: string[] = [];
    let prev = "start";
    let cxDepth: number | null = null;
    let pendingCx = false;
    let seg = startIdx;

    while (i < n) {
      const c = lpText[i];
      if (c === " " || c === "\t" || c === "\r" || c === "\n") { i++; continue; }
      if (lpText.startsWith("--", i)) {
        while (i < n && lpText[i] !== "\n") i++;
        continue;
      }
      if (lpText.startsWith("/-", i)) {
        i = skipBlockComment(lpText, i);
        continue;
      }
      if (c === '"') {
        const j = skipString(lpText, i);
        if (cxDepth !== null && depth.length >= cxDepth) {
          if (i > seg) out.verbatim(src, seg, i);
          emitGlobalClasses(out, i, j);
          seg = j;
        }
        i = j;
        prev = "str";
        continue;
      }
      if ((c === "s" || c === "m" || c === "f" || c === "r") && lpText.startsWith('!"', i + 1) &&
          (i === 0 || !isIdentCont(lpText[i - 1]))) {
        i = skipInterp(lpText, i + 2);
        prev = "str";
        continue;
      }
      if (c === "r" && (lpText.startsWith('r"', i) || lpText.startsWith("r#", i)) &&
          (i === 0 || !isIdentCont(lpText[i - 1]))) {
        let hEnd = i + 1;
        while (hEnd < n && lpText[hEnd] === "#") hEnd++;
        if (hEnd < n && lpText[hEnd] === '"') {
          const closing = '"' + lpText.slice(i + 1, hEnd);
          const k = lpText.indexOf(closing, hEnd + 1);
          if (k === -1) return { error: "unterminated raw string", errorPos: i };
          i = k + closing.length;
          prev = "str";
          continue;
        }
      }
      if (c === "'" && (i === 0 || !isIdentCont(lpText[i - 1]))) {
        const k = charLiteralEnd(lpText, i);
        if (k !== null) {
          i = k;
          prev = "str";
          continue;
        }
      }
      if (isIdentStart(c) || c === "«") {
        const j = identEnd(lpText, i);
        const word = lpText.slice(i, j);
        pendingCx = word === "cx" || word === "LakeportStyle.cx";
        if (word === "tw" || word === "tw!") {
          let k = j;
          while (k < n && (lpText[k] === " " || lpText[k] === "\t")) k++;
          if (k < n && lpText[k] === '"') {
            if (i > seg) out.verbatim(src, seg, i);
            const e = skipString(lpText, k);
            emitGlobalClasses(out, k, e);
            seg = e;
            i = e;
            prev = "close";
            continue;
          }
        } else if (!pendingCx && word.includes(".")) {
          const parts = word.split(".");
          const head = parts[0];
          const binding = cssBindings.find((b) => b.name === head);
          if (binding && binding.exports.length > 0) {
            const rawMember = parts[1];
            const member = rawMember.startsWith("«") && rawMember.endsWith("»")
              ? rawMember.slice(1, -1)
              : rawMember;
            const ok = binding.exports.some((e) => e.className === member || e.camelName === member);
            if (!ok) {
              const memberStart = i + head.length + 1;
              pushDiag(
                src.range(memberStart, memberStart + rawMember.length),
                `unknown local CSS class ${head}.${member}: ${binding.relPath} defines ${binding.exports.map((e) => e.className).join(", ")}`,
                "css-local"
              );
            }
          }
        }
        prev = KEYWORD_EXPR_PREV.has(word) ? "kw" : "ident";
        i = j;
        continue;
      }
      if (isAsciiDigit(c)) {
        i = scanNumberEnd(lpText, i);
        prev = "num";
        continue;
      }
      if (isTsxStart(lpText, i, prev)) {
        const parsed = parseElement(i, inSvg);
        if (!("error" in parsed)) {
          if (i > seg) out.verbatim(src, seg, i);
          const node = emitElement(out, parsed.elem, inSvg);
          topElements.push(node);
          seg = parsed.next;
          i = parsed.next;
          prev = "close";
          continue;
        } else {
          if (prev === "ident" || prev === "num" || prev === "close" || prev === "str") {
            i++;
            prev = "op";
            continue;
          }
          return parsed;
        }
      }
      if (c === "(" || c === "[" || c === "{") {
        depth.push(c);
        if (c === "[" && pendingCx) cxDepth = depth.length;
        pendingCx = false;
        i++;
        prev = "open";
        continue;
      }
      if (c === ")" || c === "]" || c === "}") {
        if (depth.length === 0) {
          if (c === "}" && stopBrace) {
            if (i > seg) out.verbatim(src, seg, i);
            return { next: i };
          }
          pushDiag(src.range(i, i + 1), `unbalanced '${c}'`, "tsx-syntax");
          i++;
          continue;
        }
        if (cxDepth === depth.length && c === "]") cxDepth = null;
        depth.pop();
        i++;
        prev = "close";
        continue;
      }
      pendingCx = false;
      i++;
      prev = "op";
    }

    if (stopBrace) {
      return { error: "unterminated {…} splice", errorPos: startIdx };
    }
    if (i > seg) out.verbatim(src, seg, i);
    return { next: i };
  };

  const bodyOut = new OutBuf();
  if (headerEnd < lpText.length) {
    const bodyRes = lowerCode(bodyOut, headerEnd, false, false);
    if ("error" in bodyRes) {
      const ep = bodyRes.errorPos;
      pushDiag(src.range(ep, Math.min(ep + 1, lpText.length)), bodyRes.error, "tsx-syntax");
      // Still emit remaining source verbatim so Lean can analyze what precedes/follows
      bodyOut.verbatim(src, headerEnd, lpText.length);
    }
  }

  // --------------------------------------------------------------------------
  // 3. Assemble Header (exact line count preservation)
  // --------------------------------------------------------------------------
  const headOut = new OutBuf();
  const hasLakeportStyle = imports.some((im) => im.module === "LakeportStyle");
  const extraImports = hasLakeportStyle ? [] : ["LakeportStyle"];

  const pre: string[] = [];
  for (const b of cssBindings) {
    const aliases = new Map<string, string>();
    for (const ex of b.exports) aliases.set(ex.className, ex.flatName);
    for (const ex of b.exports) {
      if (ex.camelName !== ex.className && !aliases.has(ex.camelName)) {
        aliases.set(ex.camelName, ex.flatName);
      }
    }
    for (const [member, flat] of [...aliases.entries()].sort((a, b2) => (a[0] < b2[0] ? -1 : a[0] > b2[0] ? 1 : 0))) {
      const g = guillemet(member);
      if (g) {
        pre.push(`private def ${b.name}.${g} : LakeportStyle.ClassName := LakeportStyle.ClassName.ofCss ${leanString(flat)}`);
      }
    }
  }
  for (const tok of [...globalTokens].sort()) {
    const g = guillemet(tok);
    if (g) {
      pre.push(`private def AppCss.${g} : LakeportStyle.ClassName := LakeportStyle.ClassName.ofCss ${leanString(tok)}`);
    }
  }

  if (lastHeaderIdx !== null) {
    let hOffs = 0;
    for (let idx = 0; idx <= lastHeaderIdx; idx++) {
      const line = lines[idx];
      const isCss = /^[ \t]*import_css(\s|$)/.test(line);
      const isLast = idx === lastHeaderIdx;
      if (!isCss) {
        let stopLen = line.length;
        if (isLast && line.trimStart().startsWith("import")) {
          const cpos = line.indexOf("--");
          if (cpos !== -1) stopLen = line.slice(0, cpos).trimEnd().length;
        }
        headOut.verbatim(src, hOffs, hOffs + stopLen);
      }
      if (isLast) {
        const adds: string[] = [];
        if (extraImports.length > 0) adds.push(extraImports.map((m) => `import ${m}`).join(" "));
        adds.push(...pre);
        if (adds.length > 0) {
          const pfx = isCss ? "" : " ";
          headOut.emit(pfx + adds.join(" "), "synthetic", src.range(hOffs, hOffs));
        }
      }
      if (hOffs + line.length < lpText.length) headOut.raw("\n");
      hOffs += line.length + 1;
    }
  } else {
    const impStr = (extraImports.length > 0 ? extraImports : ["LakeportStyle"]).map((m) => `import ${m}`).join(" ");
    const preStr = pre.length > 0 ? " " + pre.join(" ") : "";
    headOut.emit(impStr + preStr + " ", "synthetic", src.range(0, 0));
  }

  headOut.appendSub(bodyOut);

  // Sync element, attribute, and classToken generated ranges directly from the
  // authoritative, fully-shifted `headOut.spans` (handles arbitrarily nested `{expr}` splices).
  for (const el of elementById.values()) {
    el.genTagNameRange = undefined;
    el.genElemRange = undefined;
    for (const a of el.attrs) {
      a.genNameRange = undefined;
      a.genValueRange = undefined;
      a.genWholeRange = undefined;
      if (a.classTokens) {
        for (const ct of a.classTokens) ct.genRange = undefined;
      }
    }
  }
  const posLt = (a: Position, b: Position) => a.line < b.line || (a.line === b.line && a.character < b.character);
  for (const sp of headOut.spans) {
    if (sp.elementId === undefined) continue;
    const el = elementById.get(sp.elementId);
    if (!el) continue;
    if (!el.genElemRange) {
      el.genElemRange = { start: { ...sp.genRange.start }, end: { ...sp.genRange.end } };
    } else {
      if (posLt(sp.genRange.start, el.genElemRange.start)) el.genElemRange.start = { ...sp.genRange.start };
      if (posLt(el.genElemRange.end, sp.genRange.end)) el.genElemRange.end = { ...sp.genRange.end };
    }
    if (sp.kind === "componentTag" || sp.kind === "builtinTag") {
      el.genTagNameRange = sp.genRange;
    } else if (sp.kind === "attrName" && sp.attrName) {
      const a = el.attrs.find((x) => x.name === sp.attrName);
      if (a && !a.genNameRange) a.genNameRange = sp.genRange;
    } else if (sp.kind === "attrValue" && sp.attrName) {
      const a = el.attrs.find((x) => x.name === sp.attrName);
      if (a && !a.genValueRange) a.genValueRange = sp.genRange;
    } else if (sp.kind === "classToken" && sp.classToken) {
      for (const a of el.attrs) {
        if (!a.classTokens) continue;
        const ct = a.classTokens.find(
          (c) =>
            c.token === sp.classToken &&
            c.lpRange.start.line === sp.lpRange.start.line &&
            c.lpRange.start.character === sp.lpRange.start.character
        );
        if (ct) ct.genRange = sp.genRange;
      }
    }
  }

  const leanText = headOut.render() + `\n/- Virtual Lean projection by lakeport-lsp from ${lpPath}. -/\n`;
  const localDecls = scanLocalDecls(src);

  return {
    lpPath,
    lpText,
    leanText,
    spans: headOut.spans,
    elements: topElements,
    elementById,
    classTokens: allClassTokens,
    cssBindings,
    localDecls,
    imports,
    precheckDiagnostics: diags,
    headerLines: headerLinesCount
  };
}
