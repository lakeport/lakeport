import { pathToFileURL } from "node:url";
import {
  A11Y_ATTRS,
  DIALOG_ATTRS,
  ELEMENT_EVENT_ATTRS,
  FORM_ATTRS,
  HTML_TAGS,
  IMG_ATTRS,
  INPUT_ATTRS,
  LABEL_ATTRS,
  LINK_ATTRS,
  NATIVE_VIEW_ATTRS,
  OPTGROUP_ATTRS,
  OPTION_ATTRS,
  SELECT_ATTRS,
  SVG_CHILD_TAGS,
  SVG_CONTAINER_TAGS,
  SVG_ROOT_ATTR_MAP,
  SVG_SHAPE_TAGS,
  TSX_ENUMS,
  TextIndex,
  svgShapeAttrMap,
  svgShapeRequired
} from "./lpCompiler";
import { posInRange } from "./sourceMap";
import { ProjectCssInfo, buildTailwindHover, completeTailwind } from "./tailwind";
import {
  CompiledLp,
  CompletionItem,
  DocumentSymbol,
  FoldingRange,
  Hover,
  LinkedEditingRanges,
  Location,
  Position,
  Range
} from "./types";

// ============================================================================
// Built-in Lakeport Element & Attribute Docs
// ============================================================================

const ELEMENT_DOCS: Record<string, string> = {
  div: "Generic Lakeport layout container (`ViewApi.ContainerTag.div`).",
  span: "Inline text/element container (`ViewApi.ContainerTag.span`).",
  header: "Semantic header container (`ViewApi.ContainerTag.header`).",
  section: "Semantic section container (`ViewApi.ContainerTag.«section»`).",
  main: "Primary document content container (`ViewApi.ContainerTag.main`).",
  aside: "Complementary sidebar container (`ViewApi.ContainerTag.aside`).",
  footer: "Semantic footer container (`ViewApi.ContainerTag.footer`).",
  nav: "Navigation landmark container (`ViewApi.ContainerTag.nav`).",
  h1: "Top-level heading container (`ViewApi.ContainerTag.h1`).",
  h2: "Second-level heading container (`ViewApi.ContainerTag.h2`).",
  h3: "Third-level heading container (`ViewApi.ContainerTag.h3`).",
  h4: "Fourth-level heading container (`ViewApi.ContainerTag.h4`).",
  h5: "Fifth-level heading container (`ViewApi.ContainerTag.h5`).",
  h6: "Sixth-level heading container (`ViewApi.ContainerTag.h6`).",
  p: "Paragraph text container (`ViewApi.ContainerTag.p`).",
  article: "Self-contained composition container (`ViewApi.ContainerTag.article`).",
  ul: "Unordered list container (`ViewApi.ContainerTag.ul`).",
  ol: "Ordered list container (`ViewApi.ContainerTag.ol`).",
  li: "List item container (`ViewApi.ContainerTag.li`).",
  table: "Data table container (`ViewApi.ContainerTag.table`).",
  thead: "Table header group (`ViewApi.ContainerTag.thead`).",
  tbody: "Table body group (`ViewApi.ContainerTag.tbody`).",
  tfoot: "Table footer group (`ViewApi.ContainerTag.tfoot`).",
  tr: "Table row container (`ViewApi.ContainerTag.tr`).",
  th: "Table header cell (`ViewApi.ContainerTag.th`).",
  td: "Table data cell (`ViewApi.ContainerTag.td`).",
  code: "Inline code span (`ViewApi.ContainerTag.code`).",
  pre: "Preformatted text block (`ViewApi.ContainerTag.pre`).",
  fieldset: "Form control group (`ViewApi.ContainerTag.fieldset`).",
  legend: "Caption for a `<fieldset>` (`ViewApi.ContainerTag.legend`).",
  button: "Interactive button element (`ViewApi.ElementContent.button`). Supports `onClick={...}` and `label`.",
  input: "Typed form input (`ViewApi.ElementContent.input`). Supports `type`, `value`, `field`, `checked`, `onChange`, and validation attributes.",
  textarea: "Multi-line text input (`ViewApi.ElementContent.input` with `.multiline`).",
  a: "Hyperlink element (`ViewApi.ElementContent.link`). Requires `href`.",
  select: "Dropdown select control (`ViewApi.ElementContent.select`).",
  option: "Select option item (`ViewApi.ElementContent.option`).",
  optgroup: "Labeled group of `<option>` elements (`ViewApi.ElementContent.optgroup`).",
  label: "Form control label (`ViewApi.ElementContent.label`). Supports `htmlFor` / `for`.",
  form: "Form container (`ViewApi.ElementContent.form`). Supports `onSubmit`, `noValidate`, `valid`.",
  dialog: "Modal or non-modal dialog (`ViewApi.ElementContent.dialog`). Supports `open`/`isOpen`, `modal`, `onClose`.",
  hr: "Thematic break / horizontal rule (`ViewApi.ElementContent.hr`).",
  img: "Typed image element (`ViewApi.ElementContent.image`). Requires `src={...}` or `src=\"...\"`.",
  "native-view": "Platform native plugin view (`ViewApi.ElementContent.nativeView`). Requires `view=\"...\"`.",
  svg: "Typed vector graphics root (`ViewApi.ElementContent.svg`). Default `viewBox=\"0 0 24 24\"`."
};

const ATTR_DOCS: Record<string, { type: string; doc: string; isString?: boolean }> = {
  class: { type: "ClassName | ClassList", doc: "Space-separated Tailwind v4 / global CSS classes or `{ClassList}` expression.", isString: true },
  className: { type: "ClassName | ClassList", doc: "Alias for `class`. Space-separated Tailwind v4 / global CSS classes or `{ClassList}`.", isString: true },
  key: { type: "Nat | String", doc: "Stable reconciliation key (`LakeportStyle.keyed`). Required for mapped lists of elements." },
  label: { type: "String", doc: "Accessible name (`aria-label` / native accessibility label) or `<optgroup>` label.", isString: true },
  disabled: { type: "Bool", doc: "Disables interaction (`enabled := !disabled`)." },
  enabled: { type: "Bool", doc: "Explicit enabled state for interactive elements." },
  draggable: { type: "Option Nat", doc: "Drag source payload ID (e.g. `draggable={some task.id}`)." },
  dropZone: { type: "Option Nat", doc: "Drop target zone ID (e.g. `dropZone={some colId}`)." },
  router: { type: "RouterLink", doc: "Typed LakeportRouter navigation link binding." },
  flip: { type: "FlipSpec", doc: "Typed FLIP layout-motion specification." },
  flipId: { type: "String", doc: "Shorthand FLIP animation identity (`flip := some { identity := ... }`).", isString: true },
  value: { type: "String", doc: "Controlled input/select/option value expression." },
  field: { type: "Field", doc: "Typed edit field identifier dispatched to `StyledApp.edit`." },
  error: { type: "Option String", doc: "Optional validation error message." },
  placeholder: { type: "String", doc: "Input placeholder text.", isString: true },
  multiline: { type: "Bool", doc: "Switches `<input>` to multiline mode." },
  type: { type: TSX_ENUMS.inputTypes.map((t) => `"${t}"`).join(" | "), doc: "Typed HTML input control variant (`ViewApi.InputType`).", isString: true },
  checked: { type: "Bool", doc: "Checked state for checkbox/radio `<input>`." },
  indeterminate: { type: "Bool", doc: "Indeterminate state for checkbox `<input>`." },
  min: { type: "String", doc: "Minimum value constraint for numeric/date/range `<input>`.", isString: true },
  max: { type: "String", doc: "Maximum value constraint for numeric/date/range `<input>`.", isString: true },
  step: { type: "String", doc: "Step increment for numeric/range `<input>`.", isString: true },
  required: { type: "Bool", doc: "Marks an input or select control as required." },
  readOnly: { type: "Bool", doc: "Marks an input control as read-only." },
  autoComplete: { type: "String", doc: "Browser/OS autofill hint (e.g. `email`, `current-password`).", isString: true },
  name: { type: "String", doc: "Form control field name.", isString: true },
  form: { type: "String", doc: "Associated `<form>` element ID.", isString: true },
  href: { type: "String", doc: "Hyperlink destination URL or route path.", isString: true },
  target: { type: TSX_ENUMS.linkTargets.map((t) => `"${t}"`).join(" | "), doc: "Link browsing context (`_self`, `_blank`, `_parent`, `_top`).", isString: true },
  rel: { type: "String", doc: "Link relationship tokens (e.g. `noopener noreferrer`).", isString: true },
  multiple: { type: "Bool", doc: "Allows selecting multiple options in `<select>`." },
  selected: { type: "Bool", doc: "Marks an `<option>` as selected." },
  htmlFor: { type: "String", doc: "ID of the form control associated with `<label>`.", isString: true },
  for: { type: "String", doc: "Alias for `htmlFor` on `<label>`.", isString: true },
  noValidate: { type: "Bool", doc: "Disables native HTML form validation on `<form>`." },
  valid: { type: "Option Bool", doc: "Explicit Lean-verified validity state on `<form>`." },
  open: { type: "Bool", doc: "Whether `<dialog>` is open (alias `isOpen`)." },
  isOpen: { type: "Bool", doc: "Whether `<dialog>` is open (alias `open`)." },
  modal: { type: "Bool", doc: "Whether `<dialog>` opens modally with backdrop & focus trap." },
  id: { type: "String", doc: "Stable element identifier (`a11y.id`).", isString: true },
  role: { type: "AriaRole", doc: "Typed WAI-ARIA role (`a11y.role`).", isString: true },
  tabIndex: { type: "Int", doc: "Keyboard focus order (`a11y.tabIndex`)." },
  focusCommand: { type: "FocusCommand", doc: "Programmatic focus command (`a11y.focusCommand`)." },
  "aria-label": { type: "String", doc: "Accessible name (`a11y.ariaLabel`).", isString: true },
  ariaLabel: { type: "String", doc: "CamelCase alias for `aria-label` (`a11y.ariaLabel`).", isString: true },
  "aria-labelledby": { type: "String", doc: "ID reference(s) labeling this element (`a11y.ariaLabelledBy`).", isString: true },
  ariaLabelledBy: { type: "String", doc: "CamelCase alias for `aria-labelledby`.", isString: true },
  "aria-describedby": { type: "String", doc: "ID reference(s) describing this element (`a11y.ariaDescribedBy`).", isString: true },
  ariaDescribedBy: { type: "String", doc: "CamelCase alias for `aria-describedby`.", isString: true },
  "aria-expanded": { type: "Bool", doc: "Expanded/collapsed disclosure state (`a11y.ariaExpanded`)." },
  ariaExpanded: { type: "Bool", doc: "CamelCase alias for `aria-expanded`." },
  "aria-selected": { type: "Bool", doc: "Selected state for tabs/options (`a11y.ariaSelected`)." },
  ariaSelected: { type: "Bool", doc: "CamelCase alias for `aria-selected`." },
  "aria-checked": { type: '"true" | "false" | "mixed"', doc: "Tri-state checked status (`a11y.ariaChecked`).", isString: true },
  ariaChecked: { type: '"true" | "false" | "mixed"', doc: "CamelCase alias for `aria-checked`.", isString: true },
  "aria-pressed": { type: '"true" | "false" | "mixed"', doc: "Tri-state toggle button pressed status (`a11y.ariaPressed`).", isString: true },
  ariaPressed: { type: '"true" | "false" | "mixed"', doc: "CamelCase alias for `aria-pressed`.", isString: true },
  "aria-disabled": { type: "Bool", doc: "Accessibility disabled state (`a11y.ariaDisabled`)." },
  ariaDisabled: { type: "Bool", doc: "CamelCase alias for `aria-disabled`." },
  "aria-hidden": { type: "Bool", doc: "Hides element from accessibility tree (`a11y.ariaHidden`)." },
  ariaHidden: { type: "Bool", doc: "CamelCase alias for `aria-hidden`." },
  "aria-live": { type: '"off" | "polite" | "assertive"', doc: "Live region announcement politeness (`a11y.ariaLive`).", isString: true },
  ariaLive: { type: '"off" | "polite" | "assertive"', doc: "CamelCase alias for `aria-live`.", isString: true },
  "aria-modal": { type: "Bool", doc: "Indicates modal dialog containment (`a11y.ariaModal`)." },
  ariaModal: { type: "Bool", doc: "CamelCase alias for `aria-modal`." },
  "aria-controls": { type: "String", doc: "ID of controlled element (`a11y.ariaControls`).", isString: true },
  ariaControls: { type: "String", doc: "CamelCase alias for `aria-controls`.", isString: true },
  "aria-current": { type: TSX_ENUMS.ariaCurrent.map((v) => `"${v}"`).join(" | "), doc: "Current item indicator (`a11y.ariaCurrent`).", isString: true },
  ariaCurrent: { type: TSX_ENUMS.ariaCurrent.map((v) => `"${v}"`).join(" | "), doc: "CamelCase alias for `aria-current`.", isString: true },
  src: { type: "String", doc: "Image source URL or bundled asset path.", isString: true },
  alt: { type: "String", doc: "Alternative text description for accessibility.", isString: true },
  fit: { type: '"contain" | "cover" | "fill" | "none" | "scale-down"', doc: "Image object-fit mode.", isString: true },
  objectFit: { type: '"contain" | "cover" | "fill" | "none" | "scale-down"', doc: "Alias for `fit`.", isString: true },
  loading: { type: '"eager" | "lazy"', doc: "Image loading strategy.", isString: true },
  decoding: { type: '"auto" | "sync" | "async"', doc: "Image decoding hint.", isString: true },
  width: { type: "Nat | String", doc: "Intrinsic width.", isString: true },
  height: { type: "Nat | String", doc: "Intrinsic height.", isString: true },
  view: { type: "String", doc: "Registered native plugin view identifier.", isString: true },
  props: { type: "List (String × String)", doc: "Typed native view property pairs." }
};

for (const [evName, evKind] of ELEMENT_EVENT_ATTRS) {
  ATTR_DOCS[evName] = {
    type: "Event",
    doc: `Typed event binding \`⟨.${evKind}, handler⟩\` dispatched to \`StyledApp.handleEvent\`.`
  };
}

// ============================================================================
// Cursor Context Classification for Completions
// ============================================================================

export type LpCompletionContext =
  | { kind: "classAttr"; prefix: string; replaceRange: Range }
  | { kind: "closingTag"; prefix: string; replaceRange: Range; expectedTag?: string }
  | { kind: "openTag"; prefix: string; replaceRange: Range; inSvg: boolean }
  | { kind: "attrName"; tag: string; prefix: string; replaceRange: Range; existingAttrs: Set<string> }
  | { kind: "attrEnumValue"; tag: string; attr: string; prefix: string; replaceRange: Range }
  | { kind: "cssBindingMember"; bindingName: string; prefix: string; replaceRange: Range }
  | { kind: "lean" };

export function detectCompletionContext(compiled: CompiledLp, pos: Position): LpCompletionContext {
  const src = new TextIndex(compiled.lpText);
  const offset = src.offsetAt(pos);
  const text = compiled.lpText;
  const lineStart = src.lineStarts[pos.line] ?? 0;
  const lineBefore = text.slice(lineStart, offset);

  // 1. Inside `class="..."` / `className="..."` / `tw "..."` / `cx ["..."]`
  const classAttrRe = /(?:class|className)\s*=\s*(["'])([^"']*)$/;
  const twRe = /\btw!?\s+"([^"]*)$/;
  const cxStrRe = /\bcx\s*\[[^\]]*"([^"]*)$/;
  const clsMatch = classAttrRe.exec(lineBefore) ?? twRe.exec(lineBefore) ?? cxStrRe.exec(lineBefore);
  if (clsMatch) {
    const inside = clsMatch[clsMatch.length - 1];
    const lastSpace = Math.max(inside.lastIndexOf(" "), inside.lastIndexOf("\t"));
    const prefix = inside.slice(lastSpace + 1);
    const startChar = pos.character - prefix.length;
    return {
      kind: "classAttr",
      prefix,
      replaceRange: { start: { line: pos.line, character: startChar }, end: pos }
    };
  }

  // 2. Closing tag `</...`
  const closeMatch = /<\/([A-Za-z0-9_.-]*)$/.exec(lineBefore);
  if (closeMatch) {
    const prefix = closeMatch[1];
    const startChar = pos.character - prefix.length;
    const expectedTag = findNearestUnclosedTag(text.slice(0, offset - closeMatch[0].length));
    return {
      kind: "closingTag",
      prefix,
      replaceRange: { start: { line: pos.line, character: startChar }, end: pos },
      expectedTag
    };
  }

  // 3. Opening tag name `<div` / `<My`
  const openTagMatch = /<([A-Za-z][A-Za-z0-9_.-]*)?$/.exec(lineBefore);
  if (openTagMatch) {
    // Make sure `<` is not a Lean comparison operator `a < b` (no space right after `<` here, and preceded by whitespace/open/start)
    const ltPos = offset - openTagMatch[0].length;
    const beforeLt = ltPos > 0 ? text[ltPos - 1] : "\n";
    if (/[\s({[=,>]/.test(beforeLt) || ltPos === 0) {
      const prefix = openTagMatch[1] ?? "";
      const startChar = pos.character - prefix.length;
      const enclosingTag = findNearestUnclosedTag(text.slice(0, ltPos));
      const inSvg = enclosingTag === "svg" || (enclosingTag !== undefined && (SVG_CONTAINER_TAGS as readonly string[]).includes(enclosingTag));
      return {
        kind: "openTag",
        prefix,
        replaceRange: { start: { line: pos.line, character: startChar }, end: pos },
        inSvg
      };
    }
  }

  // 4. Inside an opening tag `<TagName ... |` (not inside `{...}` expression!)
  const tagHeader = findEnclosingOpenTagHeader(text, offset);
  if (tagHeader) {
    // Check if inside an enum string attr like `fit="co|"`
    const enumStrM = /([A-Za-z_-][A-Za-z0-9_:-]*)\s*=\s*"([^"]*)$/.exec(tagHeader.beforeCursor);
    if (enumStrM) {
      const attr = enumStrM[1];
      const prefix = enumStrM[2];
      return {
        kind: "attrEnumValue",
        tag: tagHeader.tag,
        attr,
        prefix,
        replaceRange: { start: { line: pos.line, character: pos.character - prefix.length }, end: pos }
      };
    }
    // Check if inside `{...}` -> Lean completion!
    if (tagHeader.inBraceExpr) {
      return { kind: "lean" };
    }
    // Otherwise attribute name position!
    const attrPrefM = /(?:^|\s)([A-Za-z_-][A-Za-z0-9_:-]*)?$/.exec(tagHeader.beforeCursor);
    if (attrPrefM) {
      const prefix = attrPrefM[1] ?? "";
      return {
        kind: "attrName",
        tag: tagHeader.tag,
        prefix,
        replaceRange: { start: { line: pos.line, character: pos.character - prefix.length }, end: pos },
        existingAttrs: tagHeader.existingAttrs
      };
    }
  }

  // 5. `import_css` member access `Styles.card|`
  const cssMemberM = /\b([A-Za-z_][A-Za-z0-9_]*)\.([A-Za-z0-9_-]*)$/.exec(lineBefore);
  if (cssMemberM) {
    const bindingName = cssMemberM[1];
    if (compiled.cssBindings.some((b) => b.name === bindingName)) {
      const prefix = cssMemberM[2];
      return {
        kind: "cssBindingMember",
        bindingName,
        prefix,
        replaceRange: { start: { line: pos.line, character: pos.character - prefix.length }, end: pos }
      };
    }
  }

  return { kind: "lean" };
}

function findNearestUnclosedTag(textBefore: string): string | undefined {
  const stack: string[] = [];
  const re = /<(\/?)([A-Za-z][A-Za-z0-9_.-]*)(?:\s+(?:[^>"'{]|\{[^}]*\}|"[^"]*"|'[^']*')*)?(\/?)>/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(textBefore)) !== null) {
    const isClose = m[1] === "/";
    const tag = m[2];
    const isSelfClose = m[3] === "/";
    if (isClose) {
      for (let i = stack.length - 1; i >= 0; i--) {
        if (stack[i] === tag) {
          stack.splice(i);
          break;
        }
      }
    } else if (!isSelfClose) {
      stack.push(tag);
    }
  }
  return stack.length > 0 ? stack[stack.length - 1] : undefined;
}

function findEnclosingOpenTagHeader(
  text: string,
  offset: number
): { tag: string; beforeCursor: string; existingAttrs: Set<string>; inBraceExpr: boolean } | null {
  // Scan backward up to 2000 chars for an unclosed `<TagName`
  const scanStart = Math.max(0, offset - 2000);
  const windowStr = text.slice(scanStart, offset);
  let lastLt = -1;
  let inStr: string | null = null;
  let braceDepth = 0;

  for (let i = 0; i < windowStr.length; i++) {
    const ch = windowStr[i];
    if (inStr) {
      if (ch === "\\" && i + 1 < windowStr.length) { i++; continue; }
      if (ch === inStr) inStr = null;
      continue;
    }
    if (ch === '"' || ch === "'") {
      if (lastLt !== -1) inStr = ch;
      continue;
    }
    if (ch === "{") {
      if (lastLt !== -1) braceDepth++;
      continue;
    }
    if (ch === "}") {
      if (braceDepth > 0) braceDepth--;
      continue;
    }
    if (braceDepth === 0) {
      if (ch === "<" && i + 1 < windowStr.length && /[A-Za-z]/.test(windowStr[i + 1])) {
        lastLt = i;
      } else if (ch === ">" && lastLt !== -1) {
        lastLt = -1;
      }
    }
  }

  if (lastLt === -1) return null;
  const headerSlice = windowStr.slice(lastLt + 1);
  const tagM = /^([A-Za-z][A-Za-z0-9_.-]*)\s+([\s\S]*)$/.exec(headerSlice);
  if (!tagM) return null;

  const tag = tagM[1];
  const rest = tagM[2];
  const existingAttrs = new Set<string>();
  const attrRe = /(?:^|\s)([A-Za-z_-][A-Za-z0-9_:-]*)(?=\s*=|\s|$)/g;
  let am: RegExpExecArray | null;
  while ((am = attrRe.exec(rest)) !== null) {
    existingAttrs.add(am[1]);
  }

  return { tag, beforeCursor: rest, existingAttrs, inBraceExpr: braceDepth > 0 };
}

// ============================================================================
// .lp Completion Provider
// ============================================================================

export function provideLpCompletions(
  compiled: CompiledLp,
  pos: Position,
  projectCss?: ProjectCssInfo,
  extraComponentNames?: string[]
): { ctx: LpCompletionContext; items: CompletionItem[] } {
  const ctx = detectCompletionContext(compiled, pos);

  if (ctx.kind === "classAttr") {
    return { ctx, items: completeTailwind(ctx.prefix, ctx.replaceRange, projectCss) };
  }

  if (ctx.kind === "closingTag") {
    const items: CompletionItem[] = [];
    if (ctx.expectedTag) {
      items.push({
        label: ctx.expectedTag,
        kind: 10, // Property/Tag
        detail: `Close <${ctx.expectedTag}>`,
        sortText: "0_" + ctx.expectedTag,
        textEdit: { range: ctx.replaceRange, newText: ctx.expectedTag }
      });
    }
    return { ctx, items };
  }

  if (ctx.kind === "openTag") {
    const items: CompletionItem[] = [];
    const prefLower = ctx.prefix.toLowerCase();

    if (ctx.inSvg) {
      for (const tag of [...SVG_SHAPE_TAGS, ...SVG_CONTAINER_TAGS]) {
        if (tag.toLowerCase().startsWith(prefLower)) {
          const req = svgShapeRequired(tag);
          items.push({
            label: tag,
            kind: 25, // TypeParameter/Tag
            detail: req.length > 0 ? `SVG element (requires ${req.join(", ")})` : "SVG container element",
            sortText: `0_${tag}`,
            textEdit: { range: ctx.replaceRange, newText: tag }
          });
        }
      }
    } else {
      const builtinTags = [...HTML_TAGS, "img", "native-view", "svg"];
      for (const tag of builtinTags) {
        if (tag.toLowerCase().startsWith(prefLower)) {
          items.push({
            label: tag,
            kind: 10,
            detail: "Lakeport element",
            documentation: ELEMENT_DOCS[tag] ? { kind: "markdown", value: ELEMENT_DOCS[tag] } : undefined,
            sortText: `1_${tag}`,
            textEdit: { range: ctx.replaceRange, newText: tag }
          });
        }
      }
    }

    // Custom Lean components declared in this file
    const seenComps = new Set<string>();
    for (const d of compiled.localDecls) {
      if (d.kind !== "def" && d.kind !== "abbrev") continue;
      // Component names in .lp start with Uppercase or contain `.`
      const isCap = /^[A-Z]/.test(d.name);
      const isQualified = d.fullName.includes(".");
      const returnsView = d.returnType ? /StyledView|\bV\b|View/.test(d.returnType) : false;
      if (!isCap && !returnsView) continue;
      const candidates = isCap ? [d.name] : (isQualified ? [d.fullName] : []);
      for (const cand of candidates) {
        if (seenComps.has(cand)) continue;
        if (prefLower.length > 0 && !cand.toLowerCase().startsWith(prefLower)) continue;
        seenComps.add(cand);
        const paramSig = d.params.map((p) => `(${p.name} : ${p.type ?? "_"})`).join(" ");
        items.push({
          label: cand,
          kind: 7, // Class / Component
          detail: `component ${cand} ${paramSig}${d.returnType ? ` : ${d.returnType}` : ""}`,
          documentation: d.doc ? { kind: "markdown", value: d.doc } : undefined,
          sortText: `0_${cand}`,
          textEdit: { range: ctx.replaceRange, newText: cand }
        });
      }
    }

    if (extraComponentNames) {
      for (const cname of extraComponentNames) {
        if (seenComps.has(cname)) continue;
        if (prefLower.length > 0 && !cname.toLowerCase().startsWith(prefLower)) continue;
        seenComps.add(cname);
        items.push({
          label: cname,
          kind: 7,
          detail: "Lean component in scope",
          sortText: `0_${cname}`,
          textEdit: { range: ctx.replaceRange, newText: cname }
        });
      }
    }

    return { ctx, items };
  }

  if (ctx.kind === "attrName") {
    const items: CompletionItem[] = [];
    const prefLower = ctx.prefix.toLowerCase();
    const tag = ctx.tag;
    const isComp = /^[A-Z]/.test(tag) || tag.includes(".");

    if (isComp) {
      // Custom Lean component -> suggest its declared parameters + `key`
      const decl = compiled.localDecls.find((d) => d.name === tag || d.fullName === tag);
      if (decl) {
        for (const p of decl.params) {
          if (p.name === "children") continue;
          if (ctx.existingAttrs.has(p.name) && p.name !== ctx.prefix) continue;
          if (!p.name.toLowerCase().startsWith(prefLower)) continue;
          const isStr = p.type === "String";
          items.push({
            label: p.name,
            kind: 5, // Field
            detail: `${p.name} : ${p.type ?? "auto"}${p.optional ? " (optional)" : " (required)"}`,
            sortText: p.optional ? `1_${p.name}` : `0_${p.name}`,
            insertTextFormat: 2,
            textEdit: {
              range: ctx.replaceRange,
              newText: isStr ? `${p.name}="$1"` : `${p.name}={$1}`
            }
          });
        }
      }
      if (!ctx.existingAttrs.has("key") && "key".startsWith(prefLower)) {
        items.push({
          label: "key",
          kind: 5,
          detail: "Nat | String — reconciliation key",
          sortText: "2_key",
          insertTextFormat: 2,
          textEdit: { range: ctx.replaceRange, newText: "key={$1}" }
        });
      }
      return { ctx, items };
    }

    // Built-in element attributes (driven by canonical lpTsxSchema.json)
    const tagSpecific: string[] = [];
    if (tag === "input" || tag === "textarea") tagSpecific.push(...INPUT_ATTRS);
    else if (tag === "a") tagSpecific.push(...LINK_ATTRS);
    else if (tag === "select") tagSpecific.push(...SELECT_ATTRS);
    else if (tag === "option") tagSpecific.push(...OPTION_ATTRS);
    else if (tag === "optgroup") tagSpecific.push(...OPTGROUP_ATTRS);
    else if (tag === "label") tagSpecific.push(...LABEL_ATTRS);
    else if (tag === "form") tagSpecific.push(...FORM_ATTRS);
    else if (tag === "dialog") tagSpecific.push(...DIALOG_ATTRS);
    else if (tag === "img") tagSpecific.push(...IMG_ATTRS);
    else if (tag === "native-view") tagSpecific.push(...NATIVE_VIEW_ATTRS);
    else if (tag === "svg") tagSpecific.push(...SVG_ROOT_ATTR_MAP.map(([k]) => k));
    else if (SVG_CHILD_TAGS.has(tag)) tagSpecific.push(...svgShapeAttrMap(tag).map(([k]) => k));

    const common = [
      "class", "className", "key", "label",
      "disabled", "enabled", "draggable", "dropZone", "router", "flip", "flipId",
      ...A11Y_ATTRS
    ];
    const events = ELEMENT_EVENT_ATTRS.map(([k]) => k);

    const pushAttr = (name: string, priority: string, kind: number) => {
      if (ctx.existingAttrs.has(name) && name !== ctx.prefix) return;
      if (prefLower.length > 0 && !name.toLowerCase().startsWith(prefLower)) return;
      const info = ATTR_DOCS[name];
      const isStr = info?.isString ?? (tag === "svg" || SVG_CHILD_TAGS.has(tag));
      items.push({
        label: name,
        kind,
        detail: info ? info.type : "attribute",
        documentation: info ? { kind: "markdown", value: info.doc } : undefined,
        sortText: `${priority}_${name}`,
        insertTextFormat: 2,
        textEdit: {
          range: ctx.replaceRange,
          newText: isStr ? `${name}="$1"` : `${name}={$1}`
        }
      });
    };

    const added = new Set<string>();
    for (const a of tagSpecific) {
      if (!added.has(a)) { added.add(a); pushAttr(a, "0", 5); }
    }
    for (const a of common) {
      if (!added.has(a)) { added.add(a); pushAttr(a, "1", 5); }
    }
    for (const a of events) {
      if (!added.has(a)) { added.add(a); pushAttr(a, "2", 23 /* Event */); }
    }

    if ("data-".startsWith(prefLower) || prefLower.startsWith("data-")) {
      items.push({
        label: "data-*",
        kind: 5,
        detail: "Custom data attribute (`dataAttrs`)",
        sortText: "3_data",
        insertTextFormat: 2,
        textEdit: { range: ctx.replaceRange, newText: 'data-$1="$2"' }
      });
    }
    if ("--".startsWith(prefLower) || prefLower.startsWith("--")) {
      items.push({
        label: "--*",
        kind: 5,
        detail: "CSS custom property (`styleVars`)",
        sortText: "3_var",
        insertTextFormat: 2,
        textEdit: { range: ctx.replaceRange, newText: '--$1="$2"' }
      });
    }

    return { ctx, items };
  }

  if (ctx.kind === "attrEnumValue") {
    const enums: Record<string, readonly string[]> = {
      type: TSX_ENUMS.inputTypes,
      target: TSX_ENUMS.linkTargets,
      role: TSX_ENUMS.ariaRoles,
      "aria-checked": TSX_ENUMS.ariaTriState,
      ariaChecked: TSX_ENUMS.ariaTriState,
      "aria-pressed": TSX_ENUMS.ariaTriState,
      ariaPressed: TSX_ENUMS.ariaTriState,
      "aria-live": TSX_ENUMS.ariaLive,
      ariaLive: TSX_ENUMS.ariaLive,
      "aria-current": TSX_ENUMS.ariaCurrent,
      ariaCurrent: TSX_ENUMS.ariaCurrent,
      fit: TSX_ENUMS.imgFit,
      objectFit: TSX_ENUMS.imgFit,
      loading: TSX_ENUMS.imgLoading,
      decoding: TSX_ENUMS.imgDecoding
    };
    const vals = enums[ctx.attr] ?? [];
    const items: CompletionItem[] = vals
      .filter((v) => v.startsWith(ctx.prefix))
      .map((v) => ({
        label: v,
        kind: 20, // EnumMember
        detail: `${ctx.attr}="${v}"`,
        textEdit: { range: ctx.replaceRange, newText: v }
      }));
    return { ctx, items };
  }

  if (ctx.kind === "cssBindingMember") {
    const binding = compiled.cssBindings.find((b) => b.name === ctx.bindingName);
    if (!binding) return { ctx, items: [] };
    const prefLower = ctx.prefix.toLowerCase();
    const items: CompletionItem[] = [];
    for (const ex of binding.exports) {
      const names = ex.camelName !== ex.className ? [ex.camelName, ex.className] : [ex.className];
      for (const nm of names) {
        if (!nm.toLowerCase().startsWith(prefLower)) continue;
        const needsGuillemet = nm.includes("-");
        items.push({
          label: nm,
          kind: 16, // Color / CSS Class
          detail: `.${ex.className} from ${binding.relPath}`,
          textEdit: { range: ctx.replaceRange, newText: needsGuillemet ? `«${nm}»` : nm }
        });
      }
    }
    return { ctx, items };
  }

  return { ctx, items: [] };
}

// ============================================================================
// .lp Hover, CSS Go-To-Definition, Document Symbols, Linked Editing, Folding
// ============================================================================

export function provideLpNativeHover(
  compiled: CompiledLp,
  pos: Position,
  projectCss?: ProjectCssInfo
): Hover | null {
  // 1. Class token hover -> Tailwind CSS v4 expansion preview!
  for (const sp of compiled.spans) {
    if (sp.kind === "classToken" && sp.classToken && posInRange(pos, sp.lpRange, true)) {
      const tw = buildTailwindHover(sp.classToken, sp.lpRange, projectCss);
      if (tw) return tw;
    }
  }

  // 2. Built-in element opening/closing tag hover
  for (const el of compiled.elementById.values()) {
    if (!el.isComponent) {
      const inOpen = posInRange(pos, el.openTagNameRange, true);
      const inClose = el.closeTagNameRange ? posInRange(pos, el.closeTagNameRange, true) : false;
      if (inOpen || inClose) {
        const doc = ELEMENT_DOCS[el.tag] ?? (SVG_CHILD_TAGS.has(el.tag) ? `Lakeport typed SVG element \`<${el.tag}>\`.` : undefined);
        if (doc) {
          return {
            range: inClose ? el.closeTagNameRange : el.openTagNameRange,
            contents: { kind: "markdown", value: `\`\`\`tsx\n<${el.tag}>\n\`\`\`\n\n${doc}` }
          };
        }
      }
    }

    // 3. Attribute name hover
    for (const a of el.attrs) {
      if (posInRange(pos, a.nameRange, true)) {
        const info = ATTR_DOCS[a.name];
        if (info) {
          return {
            range: a.nameRange,
            contents: { kind: "markdown", value: `**\`${a.name}\`** : \`${info.type}\`\n\n${info.doc}` }
          };
        }
        if (a.name.startsWith("data-")) {
          return {
            range: a.nameRange,
            contents: {
              kind: "markdown",
              value: `**\`${a.name}\`** : \`ToAttr α\`\n\nCustom data attribute lowered to \`dataAttrs\` key \`"${a.name.slice(5)}"\`.`
            }
          };
        }
        if (a.name.startsWith("--")) {
          return {
            range: a.nameRange,
            contents: {
              kind: "markdown",
              value: `**\`${a.name}\`** : \`ToAttr α\`\n\nCSS custom property lowered to \`styleVars\`.`
            }
          };
        }
      }
    }
  }

  // 4. `import_css` hover
  for (const b of compiled.cssBindings) {
    if (posInRange(pos, b.pathRange, true) || posInRange(pos, b.nameRange, true)) {
      const sample = b.exports.slice(0, 12).map((e) => `\`.${e.className}\``).join(", ");
      return {
        range: posInRange(pos, b.pathRange, true) ? b.pathRange : b.nameRange,
        contents: {
          kind: "markdown",
          value: `**Lakeport CSS Module** \`${b.name}\` from \`${b.relPath}\`\n\nExports (${b.exports.length}): ${sample || "_(none)_"}`
        }
      };
    }
  }

  return null;
}

export function provideCssDefinition(compiled: CompiledLp, pos: Position): Location | null {
  // 1. Clicking path in `import_css Name from "./File.css"`
  for (const b of compiled.cssBindings) {
    if (posInRange(pos, b.pathRange, true)) {
      return {
        uri: pathToFileURL(b.resolvedPath).toString(),
        range: { start: { line: 0, character: 0 }, end: { line: 0, character: 0 } }
      };
    }
  }

  // 2. Clicking `Styles.cardTitle` in Lean code
  const src = new TextIndex(compiled.lpText);
  const off = src.offsetAt(pos);
  const lineStart = src.lineStarts[pos.line] ?? 0;
  const lineEnd = pos.line + 1 < src.lineStarts.length ? src.lineStarts[pos.line + 1] - 1 : compiled.lpText.length;
  const line = compiled.lpText.slice(lineStart, lineEnd);
  const col = off - lineStart;

  const re = /\b([A-Za-z_][A-Za-z0-9_]*)\.(«[^»]+»|[A-Za-z_][A-Za-z0-9_-]*)/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(line)) !== null) {
    if (col >= m.index && col <= m.index + m[0].length) {
      const binding = compiled.cssBindings.find((b) => b.name === m![1]);
      if (!binding) continue;
      const rawMem = m[2];
      const member = rawMem.startsWith("«") && rawMem.endsWith("»") ? rawMem.slice(1, -1) : rawMem;
      const sym = binding.exports.find((e) => e.className === member || e.camelName === member);
      if (sym) {
        return {
          uri: pathToFileURL(sym.cssFile).toString(),
          range: sym.range
        };
      }
    }
  }

  return null;
}

export function provideLinkedEditingRanges(compiled: CompiledLp, pos: Position): LinkedEditingRanges | null {
  for (const el of compiled.elementById.values()) {
    if (!el.closeTagNameRange || el.closeTagName !== el.tag) continue;
    if (posInRange(pos, el.openTagNameRange, true) || posInRange(pos, el.closeTagNameRange, true)) {
      return {
        ranges: [el.openTagNameRange, el.closeTagNameRange],
        wordPattern: "[A-Za-z_][A-Za-z0-9_.-]*"
      };
    }
  }
  return null;
}

export function provideDocumentSymbols(compiled: CompiledLp): DocumentSymbol[] {
  const kindMap: Record<string, number> = {
    namespace: 3,  // Namespace
    structure: 23, // Struct
    inductive: 10, // Enum
    def: 12,       // Function
    abbrev: 26,    // TypeParameter
    theorem: 12    // Function
  };
  return compiled.localDecls.map((d) => ({
    name: d.name,
    detail: d.returnType,
    kind: kindMap[d.kind] ?? 12,
    range: d.range,
    selectionRange: d.selectionRange
  }));
}

export function provideFoldingRanges(compiled: CompiledLp): FoldingRange[] {
  const out: FoldingRange[] = [];
  for (const el of compiled.elementById.values()) {
    if (el.lpRange.end.line > el.lpRange.start.line) {
      out.push({
        startLine: el.lpRange.start.line,
        endLine: el.lpRange.end.line,
        kind: "region"
      });
    }
  }
  if (compiled.headerLines > 1) {
    out.push({ startLine: 0, endLine: compiled.headerLines - 1, kind: "imports" });
  }
  return out;
}
