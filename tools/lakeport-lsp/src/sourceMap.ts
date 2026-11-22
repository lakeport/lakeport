import {
  BidirectionalSpan,
  CompiledLp,
  Diagnostic,
  Location,
  LocationLink,
  LpAttrNode,
  LpElementNode,
  Position,
  Range,
  TextEdit,
  WorkspaceEdit
} from "./types";

// ============================================================================
// Position & Range Comparison Utilities
// ============================================================================

export function comparePos(a: Position, b: Position): number {
  if (a.line !== b.line) return a.line - b.line;
  return a.character - b.character;
}

export function posInRange(pos: Position, r: Range, inclusiveEnd = true): boolean {
  if (comparePos(pos, r.start) < 0) return false;
  const cmpEnd = comparePos(pos, r.end);
  return inclusiveEnd ? cmpEnd <= 0 : cmpEnd < 0;
}

export function rangeContains(outer: Range, inner: Range): boolean {
  return comparePos(outer.start, inner.start) <= 0 && comparePos(inner.end, outer.end) <= 0;
}

export function rangesOverlap(a: Range, b: Range): boolean {
  return comparePos(a.start, b.end) <= 0 && comparePos(b.start, a.end) <= 0;
}

export function rangesStrictlyOverlap(a: Range, b: Range): boolean {
  return comparePos(a.start, b.end) < 0 && comparePos(b.start, a.end) < 0;
}

export function rangesEqual(a: Range, b: Range): boolean {
  return comparePos(a.start, b.start) === 0 && comparePos(a.end, b.end) === 0;
}

function rangeSizeScore(r: Range): number {
  return (r.end.line - r.start.line) * 100_000 + (r.end.character - r.start.character);
}

export interface LpToLeanMapping {
  genPos: Position;
  context: "verbatim" | "openingTag" | "closingTag" | "attrName" | "attrValue" | "classToken" | "fallback";
  element?: LpElementNode;
  attr?: LpAttrNode;
  classToken?: string;
  lpOriginRange?: Range;
}

// ============================================================================
// Bidirectional Source Mapper
// ============================================================================

export class SourceMapper {
  public readonly compiled: CompiledLp;

  constructor(compiled: CompiledLp) {
    this.compiled = compiled;
  }

  /**
   * Map a cursor Position in `.lp` to its corresponding Position in the virtual `.lean` projection.
   * Handles closing tags (`</MyCard>` -> `MyCard`), opening tags, props, class tokens, and verbatim Lean.
   */
  public lpToLean(pos: Position): LpToLeanMapping | null {
    // 1. Check closing tag names first so `</MyCard>` resolves directly to `MyCard`!
    for (const el of this.compiled.elementById.values()) {
      if (el.closeTagNameRange && posInRange(pos, el.closeTagNameRange, true) && el.genTagNameRange) {
        const relChar = Math.max(0, pos.character - el.closeTagNameRange.start.character);
        const genLen = Math.max(1, el.genTagNameRange.end.character - el.genTagNameRange.start.character);
        const clampedChar = el.isComponent ? Math.min(relChar, genLen - 1) : 0;
        return {
          genPos: {
            line: el.genTagNameRange.start.line,
            character: el.genTagNameRange.start.character + clampedChar
          },
          context: "closingTag",
          element: el,
          lpOriginRange: el.closeTagNameRange
        };
      }
    }

    // 2. Exact verbatim spans (Lean code outside JSX, inside `{expr}` attr values or children)
    let bestVerbatim: BidirectionalSpan | null = null;
    for (const sp of this.compiled.spans) {
      if (!sp.verbatim) continue;
      if (posInRange(pos, sp.lpRange, true)) {
        if (!bestVerbatim || rangeSizeScore(sp.lpRange) < rangeSizeScore(bestVerbatim.lpRange)) {
          bestVerbatim = sp;
        }
      }
    }
    if (bestVerbatim) {
      const dLine = pos.line - bestVerbatim.lpRange.start.line;
      const genChar = dLine === 0
        ? bestVerbatim.genRange.start.character + (pos.character - bestVerbatim.lpRange.start.character)
        : pos.character;
      return {
        genPos: { line: bestVerbatim.genRange.start.line + dLine, character: genChar },
        context: "verbatim"
      };
    }

    // 3. Opening tag names (`<MyCard` or `<div`)
    for (const el of this.compiled.elementById.values()) {
      if (posInRange(pos, el.openTagNameRange, true) && el.genTagNameRange) {
        const relChar = Math.max(0, pos.character - el.openTagNameRange.start.character);
        const genLen = Math.max(1, el.genTagNameRange.end.character - el.genTagNameRange.start.character);
        const clampedChar = el.isComponent ? Math.min(relChar, genLen - 1) : 0;
        return {
          genPos: {
            line: el.genTagNameRange.start.line,
            character: el.genTagNameRange.start.character + clampedChar
          },
          context: "openingTag",
          element: el,
          lpOriginRange: el.openTagNameRange
        };
      }
    }

    // 4. Individual CSS class tokens inside `class="..."` / `tw "..."` / `cx [...]`
    for (const sp of this.compiled.spans) {
      if (sp.kind === "classToken" && posInRange(pos, sp.lpRange, true)) {
        return {
          genPos: sp.genRange.start,
          context: "classToken",
          classToken: sp.classToken,
          element: sp.elementId !== undefined ? this.compiled.elementById.get(sp.elementId) : undefined,
          lpOriginRange: sp.lpRange
        };
      }
    }

    // 5. Attribute names & non-expr attribute values
    let bestAttrSpan: BidirectionalSpan | null = null;
    for (const sp of this.compiled.spans) {
      if ((sp.kind === "attrName" || sp.kind === "attrValue") && posInRange(pos, sp.lpRange, true)) {
        if (!bestAttrSpan || rangeSizeScore(sp.lpRange) < rangeSizeScore(bestAttrSpan.lpRange)) {
          bestAttrSpan = sp;
        }
      }
    }
    if (bestAttrSpan) {
      const el = bestAttrSpan.elementId !== undefined ? this.compiled.elementById.get(bestAttrSpan.elementId) : undefined;
      const attr = el?.attrs.find((a) => a.name === bestAttrSpan!.attrName);
      return {
        genPos: bestAttrSpan.genRange.start,
        context: bestAttrSpan.kind === "attrName" ? "attrName" : "attrValue",
        element: el,
        attr,
        lpOriginRange: bestAttrSpan.lpRange
      };
    }

    // 6. Fallback: nearest preceding verbatim span on the same line, or 1:1 identity
    let nearest: BidirectionalSpan | null = null;
    for (const sp of this.compiled.spans) {
      if (!sp.verbatim) continue;
      if (comparePos(sp.lpRange.start, pos) <= 0) {
        if (!nearest || comparePos(sp.lpRange.start, nearest.lpRange.start) > 0) {
          nearest = sp;
        }
      }
    }
    if (nearest && nearest.lpRange.start.line === pos.line) {
      const delta = Math.max(0, pos.character - nearest.lpRange.start.character);
      return {
        genPos: { line: nearest.genRange.start.line, character: nearest.genRange.start.character + delta },
        context: "fallback"
      };
    }

    return {
      genPos: pos,
      context: "fallback"
    };
  }

  /**
   * Map a single generated `.lean` Position back to `.lp`.
   */
  public leanPosToLp(genPos: Position): Position {
    // 1. Inside a verbatim span -> exact offset
    let bestVerb: BidirectionalSpan | null = null;
    for (const sp of this.compiled.spans) {
      if (!sp.verbatim) continue;
      if (posInRange(genPos, sp.genRange, true)) {
        if (!bestVerb || rangeSizeScore(sp.genRange) < rangeSizeScore(bestVerb.genRange)) {
          bestVerb = sp;
        }
      }
    }
    if (bestVerb) {
      const dLine = genPos.line - bestVerb.genRange.start.line;
      const lpChar = dLine === 0
        ? bestVerb.lpRange.start.character + (genPos.character - bestVerb.genRange.start.character)
        : genPos.character;
      return { line: bestVerb.lpRange.start.line + dLine, character: Math.max(0, lpChar) };
    }

    // 2. Inside a specific non-synthetic span (componentTag, builtinTag, classToken, attrName, attrValue, childExpr)
    let bestSpecific: BidirectionalSpan | null = null;
    for (const sp of this.compiled.spans) {
      if (sp.kind === "synthetic") continue;
      if (posInRange(genPos, sp.genRange, true)) {
        if (!bestSpecific || rangeSizeScore(sp.genRange) < rangeSizeScore(bestSpecific.genRange)) {
          bestSpecific = sp;
        }
      }
    }
    if (bestSpecific) {
      if (bestSpecific.kind === "componentTag") {
        const delta = Math.max(0, genPos.character - bestSpecific.genRange.start.character);
        const maxLen = Math.max(0, bestSpecific.lpRange.end.character - bestSpecific.lpRange.start.character);
        return {
          line: bestSpecific.lpRange.start.line,
          character: bestSpecific.lpRange.start.character + Math.min(delta, maxLen)
        };
      }
      return bestSpecific.lpRange.start;
    }

    // 3. Nearest preceding span
    let prev: BidirectionalSpan | null = null;
    for (const sp of this.compiled.spans) {
      if (comparePos(sp.genRange.start, genPos) <= 0) {
        if (!prev || comparePos(sp.genRange.start, prev.genRange.start) >= 0) {
          prev = sp;
        }
      }
    }
    if (prev) {
      if (prev.verbatim && prev.genRange.start.line === genPos.line) {
        return {
          line: prev.lpRange.start.line,
          character: prev.lpRange.start.character + Math.max(0, genPos.character - prev.genRange.start.character)
        };
      }
      return prev.lpRange.start;
    }

    return genPos;
  }

  /**
   * Map a generated `.lean` Range back to `.lp` with **sub-tag diagnostic narrowing**.
   * Prevents Lean errors on generated wrapper expressions from highlighting an entire `<div ...>...</div>`.
   */
  public leanRangeToLp(genRange: Range, message?: string): Range {
    const gs = genRange.start;
    const ge = genRange.end;

    // 1. Completely inside a single verbatim span -> exact 1:1 sub-expression range!
    let tightVerbatim: BidirectionalSpan | null = null;
    for (const sp of this.compiled.spans) {
      if (!sp.verbatim) continue;
      if (rangeContains(sp.genRange, genRange)) {
        if (!tightVerbatim || rangeSizeScore(sp.genRange) < rangeSizeScore(tightVerbatim.genRange)) {
          tightVerbatim = sp;
        }
      }
    }
    if (tightVerbatim) {
      const start = this.mapPosWithinVerbatim(gs, tightVerbatim);
      const end = this.mapPosWithinVerbatim(ge, tightVerbatim);
      return ensureNonEmptyRange(start, end);
    }

    // 2. Exact or tight match on a componentTag (e.g. `MyCard` in `(MyCard ...)` or `Unknown identifier 'MyCard'`)
    for (const sp of this.compiled.spans) {
      if (sp.kind === "componentTag" && rangesOverlap(sp.genRange, genRange)) {
        // If the Lean range is contained inside the componentTag or starts right at it and ends at it
        if (rangeContains(sp.genRange, genRange) || rangesEqual(sp.genRange, genRange)) {
          const dStart = Math.max(0, gs.character - sp.genRange.start.character);
          const dEnd = Math.max(dStart, ge.character - sp.genRange.start.character);
          const maxLen = sp.lpRange.end.character - sp.lpRange.start.character;
          return {
            start: { line: sp.lpRange.start.line, character: sp.lpRange.start.character + Math.min(dStart, maxLen) },
            end: { line: sp.lpRange.start.line, character: sp.lpRange.start.character + Math.min(dEnd, maxLen) }
          };
        }
      }
    }

    // 3. Class token (`AppCss.«bad»`)
    for (const sp of this.compiled.spans) {
      if (sp.kind === "classToken" && rangesStrictlyOverlap(sp.genRange, genRange)) {
        if (rangeContains(sp.genRange, genRange) || rangeContains(genRange, sp.genRange)) {
          return sp.lpRange;
        }
      }
    }

    // 4. Component named-argument error (`Invalid argument name 'foo'` or type mismatch on `(foo := val)`)
    if (message) {
      const invalidArgM = /Invalid argument name [`']([^`']+)[`']/i.exec(message)
        ?? /unknown field [`']([^`']+)[`']/i.exec(message);
      if (invalidArgM) {
        const argName = invalidArgM[1];
        for (const sp of this.compiled.spans) {
          if (sp.kind === "attrName" && sp.attrName === argName && rangesOverlap(genRange, sp.genRange)) {
            return sp.lpRange;
          }
        }
      }
    }

    // 5. Tightest specific sub-tag span containing `genRange` (attrName, attrValue, childExpr, childText, builtinTag)
    let bestContaining: BidirectionalSpan | null = null;
    for (const sp of this.compiled.spans) {
      if (sp.kind === "synthetic") continue;
      if (rangeContains(sp.genRange, genRange)) {
        if (!bestContaining || rangeSizeScore(sp.genRange) < rangeSizeScore(bestContaining.genRange)) {
          bestContaining = sp;
        }
      }
    }
    if (bestContaining) {
      return bestContaining.lpRange;
    }

    // 6. Lean range wraps a single specific sub-tag span (e.g. `ToAttr.toAttr (expr)` or `⟨.click, (expr)⟩` or `ToChildren.toChildren (expr)`)
    const containedSpecific: BidirectionalSpan[] = [];
    for (const sp of this.compiled.spans) {
      if (sp.kind === "synthetic") continue;
      if (rangeContains(genRange, sp.genRange)) {
        containedSpecific.push(sp);
      }
    }
    if (containedSpecific.length > 0) {
      // Check if all contained non-synthetic spans belong to the SAME attribute of the same element
      const attrSpans = containedSpecific.filter((s) => s.attrName !== undefined);
      const uniqueAttrs = new Set(attrSpans.map((s) => `${s.elementId}:${s.attrName}`));
      if (uniqueAttrs.size === 1 && containedSpecific.every((s) => s.attrName !== undefined || s.verbatim)) {
        const valSpan = attrSpans.find((s) => s.kind === "attrValue");
        if (valSpan) return valSpan.lpRange;
        const nameSpan = attrSpans.find((s) => s.kind === "attrName");
        if (nameSpan) return nameSpan.lpRange;
      }

      // Check if Lean range is a single `ToChildren.toChildren (expr)` wrapper
      const childExprSpans = containedSpecific.filter((s) => s.kind === "childExpr");
      if (childExprSpans.length === 1 && containedSpecific.every((s) => s.kind === "childExpr" || s.verbatim)) {
        return childExprSpans[0].lpRange;
      }

      // Check if all contained spans are verbatim (multi-line Lean expression outside JSX or inside one `{expr}`)
      if (containedSpecific.every((s) => s.verbatim)) {
        const first = containedSpecific[0];
        const last = containedSpecific[containedSpecific.length - 1];
        return ensureNonEmptyRange(first.lpRange.start, last.lpRange.end);
      }

      // Check if Lean range wraps an entire element `(LakeportStyle.element ...)` or `(MyCard ...)`!
      // Instead of highlighting the entire 50-line subtree, narrow to the element's opening tag name!
      const outerElem = this.findTightestElementForGenRange(genRange);
      if (outerElem) {
        // If message mentions an unknown identifier matching an attribute or component tag, highlight it
        if (message) {
          const unkM = /[Uu]nknown identifier [`']([^`']+)[`']/.exec(message);
          if (unkM && unkM[1] === outerElem.tag) {
            return outerElem.openTagNameRange;
          }
        }
        return outerElem.openTagNameRange;
      }
    }

    // 7. Start/end point mapping fallback with whole-tag guard
    const mappedStart = this.leanPosToLp(gs);
    const mappedEnd = this.leanPosToLp(ge);
    if (comparePos(mappedStart, mappedEnd) <= 0) {
      // Guard against blowing up across an entire multi-line JSX element
      for (const el of this.compiled.elementById.values()) {
        if (
          el.lpRange.end.line > el.lpRange.start.line + 1 &&
          rangesEqual(el.lpRange, { start: mappedStart, end: mappedEnd })
        ) {
          return el.openTagNameRange;
        }
      }
      return ensureNonEmptyRange(mappedStart, mappedEnd);
    }

    return ensureNonEmptyRange(mappedStart, mappedStart);
  }

  /**
   * Map a Lean LSP Diagnostic to a `.lp` Diagnostic with sub-tag range narrowing and Lakeport hints.
   */
  public mapLeanDiagnostic(diag: Diagnostic): Diagnostic {
    const mappedRange = this.leanRangeToLp(diag.range, diag.message);
    const hint = lakeportDiagHint(diag.message, this.compiled);
    const message = hint ? appendHintToFirstLine(diag.message, hint) : diag.message;
    return {
      ...diag,
      range: mappedRange,
      message,
      source: diag.source || "lakeport-lean"
    };
  }

  /**
   * For `textDocument/references`: add matching closing tag ranges `</MyCard>` whenever
   * an opening tag `<MyCard` is referenced.
   */
  public augmentReferencesWithClosingTags(locations: Location[], lpUri: string): Location[] {
    const out: Location[] = [...locations];
    const seen = new Set(locations.map((l) => locKey(l)));

    for (const loc of locations) {
      if (loc.uri !== lpUri) continue;
      for (const el of this.compiled.elementById.values()) {
        if (!el.closeTagNameRange || el.closeTagName !== el.tag) continue;
        if (rangeContains(el.openTagNameRange, loc.range)) {
          const closeLoc: Location = {
            uri: lpUri,
            range: mirrorSubrange(el.openTagNameRange, el.closeTagNameRange, loc.range)
          };
          const k = locKey(closeLoc);
          if (!seen.has(k)) {
            seen.add(k);
            out.push(closeLoc);
          }
        }
      }
    }
    return out;
  }

  /**
   * For `textDocument/rename`: whenever an edit modifies an opening tag `<MyCard`,
   * also emit the matching edit for `</MyCard>`!
   */
  public augmentWorkspaceEditWithClosingTags(edit: WorkspaceEdit, lpUri: string): WorkspaceEdit {
    if (!edit.changes || !edit.changes[lpUri]) return edit;
    const origEdits = edit.changes[lpUri];
    const outEdits: TextEdit[] = [...origEdits];
    const seen = new Set(origEdits.map((e) => rangeKey(e.range)));

    for (const te of origEdits) {
      for (const el of this.compiled.elementById.values()) {
        if (!el.closeTagNameRange || el.closeTagName !== el.tag) continue;
        if (rangeContains(el.openTagNameRange, te.range)) {
          const closeRange = mirrorSubrange(el.openTagNameRange, el.closeTagNameRange, te.range);
          const k = rangeKey(closeRange);
          if (!seen.has(k)) {
            seen.add(k);
            outEdits.push({ range: closeRange, newText: te.newText });
          }
        }
      }
    }

    return {
      ...edit,
      changes: {
        ...edit.changes,
        [lpUri]: outEdits
      }
    };
  }

  /**
   * Map a Lean `Location` or `LocationLink` targeting our shadow `.lean` file back to `.lp`.
   */
  public mapLocationResult(
    result: Location | Location[] | LocationLink[] | null,
    shadowUri: string,
    lpUri: string,
    originRangeOverride?: Range,
    resolveGenUri?: (uri: string) => { lpUri: string; mapper: SourceMapper } | null
  ): Location | Location[] | LocationLink[] | null {
    if (!result) return null;

    const mapOneUriAndRange = (uri: string, range: Range): { uri: string; range: Range } => {
      if (uri === shadowUri) {
        return { uri: lpUri, range: this.leanRangeToLp(range) };
      }
      if (resolveGenUri) {
        const resolved = resolveGenUri(uri);
        if (resolved) {
          return { uri: resolved.lpUri, range: resolved.mapper.leanRangeToLp(range) };
        }
      }
      return { uri, range };
    };

    if (!Array.isArray(result)) {
      const m = mapOneUriAndRange(result.uri, result.range);
      return { uri: m.uri, range: m.range };
    }

    if (result.length === 0) return [];

    // LocationLink[]
    if ("targetUri" in result[0]) {
      return (result as LocationLink[]).map((link) => {
        const target = mapOneUriAndRange(link.targetUri, link.targetRange);
        const sel = mapOneUriAndRange(link.targetUri, link.targetSelectionRange);
        const originSelectionRange = originRangeOverride
          ?? (link.originSelectionRange ? this.leanRangeToLp(link.originSelectionRange) : undefined);
        return {
          originSelectionRange,
          targetUri: target.uri,
          targetRange: target.range,
          targetSelectionRange: sel.range
        };
      });
    }

    // Location[]
    return (result as Location[]).map((loc) => {
      const m = mapOneUriAndRange(loc.uri, loc.range);
      return { uri: m.uri, range: m.range };
    });
  }

  private mapPosWithinVerbatim(genPos: Position, sp: BidirectionalSpan): Position {
    const dLine = genPos.line - sp.genRange.start.line;
    const lpChar = dLine === 0
      ? sp.lpRange.start.character + Math.max(0, genPos.character - sp.genRange.start.character)
      : genPos.character;
    return { line: sp.lpRange.start.line + dLine, character: lpChar };
  }

  private findTightestElementForGenRange(genRange: Range): LpElementNode | null {
    let best: LpElementNode | null = null;
    for (const el of this.compiled.elementById.values()) {
      if (!el.genElemRange) continue;
      if (rangesOverlap(el.genElemRange, genRange)) {
        // Prefer an element whose genElemRange closely matches or contains genRange
        if (rangeContains(genRange, el.genElemRange) || rangeContains(el.genElemRange, genRange)) {
          if (!best || rangeSizeScore(el.genElemRange) < rangeSizeScore(best.genElemRange!)) {
            best = el;
          }
        }
      }
    }
    return best;
  }
}

// ============================================================================
// Lakeport Diagnostic Hints (matches LakeportCli.LpTsx.diagHint)
// ============================================================================

export function lakeportDiagHint(msg: string, compiled: CompiledLp): string {
  if (msg.includes("ToChildren (List ") || msg.includes("ToChildren (Array ")) {
    return " [lakeport: a mapped list of elements needs key={…} on each element (KeyedView); unkeyed List/Array (StyledView …) children have no ToChildren instance]";
  }
  const m = /[Uu]nknown identifier [`']([^`']+)[`']/.exec(msg);
  if (m) {
    const ident = m[1];
    if (ident.startsWith("AppCss.")) {
      return " [lakeport: unknown CSS class: not defined by the global stylesheet and not a supported utility]";
    }
    if (ident.includes(".")) {
      const head = ident.split(".")[0];
      const binding = compiled.cssBindings.find((b) => b.name === head);
      if (binding) {
        return ` [lakeport: ${ident} is not a class of ${binding.relPath}]`;
      }
    }
  }
  return "";
}

function appendHintToFirstLine(msg: string, hint: string): string {
  const nl = msg.indexOf("\n");
  if (nl === -1) return msg + hint;
  return msg.slice(0, nl) + hint + msg.slice(nl);
}

function ensureNonEmptyRange(start: Position, end: Position): Range {
  if (comparePos(end, start) <= 0) {
    return { start, end: { line: start.line, character: start.character + 1 } };
  }
  return { start, end };
}

function mirrorSubrange(openName: Range, closeName: Range, subInOpen: Range): Range {
  const dStart = Math.max(0, subInOpen.start.character - openName.start.character);
  const dEnd = Math.max(dStart, subInOpen.end.character - openName.start.character);
  const maxLen = Math.max(0, closeName.end.character - closeName.start.character);
  return {
    start: { line: closeName.start.line, character: closeName.start.character + Math.min(dStart, maxLen) },
    end: { line: closeName.start.line, character: closeName.start.character + Math.min(dEnd, maxLen) }
  };
}

function rangeKey(r: Range): string {
  return `${r.start.line}:${r.start.character}-${r.end.line}:${r.end.character}`;
}

function locKey(l: Location): string {
  return `${l.uri}@${rangeKey(l.range)}`;
}
