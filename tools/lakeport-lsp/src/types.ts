export interface Position {
  line: number;      // 0-based
  character: number; // 0-based UTF-16 code unit offset
}

export interface Range {
  start: Position;
  end: Position;
}

export interface Location {
  uri: string;
  range: Range;
}

export interface LocationLink {
  originSelectionRange?: Range;
  targetUri: string;
  targetRange: Range;
  targetSelectionRange: Range;
}

export interface DiagnosticRelatedInformation {
  location: Location;
  message: string;
}

export interface Diagnostic {
  range: Range;
  severity?: 1 | 2 | 3 | 4; // 1=Error, 2=Warning, 3=Info, 4=Hint
  code?: string | number;
  source?: string;
  message: string;
  relatedInformation?: DiagnosticRelatedInformation[];
}

export interface MarkupContent {
  kind: "plaintext" | "markdown";
  value: string;
}

export interface Hover {
  contents: MarkupContent | string | Array<string | { language: string; value: string }>;
  range?: Range;
}

export interface TextEdit {
  range: Range;
  newText: string;
}

export interface WorkspaceEdit {
  changes?: Record<string, TextEdit[]>;
}

export interface CompletionItem {
  label: string;
  kind?: number;
  detail?: string;
  documentation?: MarkupContent | string;
  sortText?: string;
  filterText?: string;
  insertText?: string;
  insertTextFormat?: 1 | 2; // 1=PlainText, 2=Snippet
  textEdit?: TextEdit;
  additionalTextEdits?: TextEdit[];
  commitCharacters?: string[];
  data?: unknown;
}

export interface CompletionList {
  isIncomplete: boolean;
  items: CompletionItem[];
}

export interface ParameterInformation {
  label: string | [number, number];
  documentation?: MarkupContent | string;
}

export interface SignatureInformation {
  label: string;
  documentation?: MarkupContent | string;
  parameters?: ParameterInformation[];
  activeParameter?: number;
}

export interface SignatureHelp {
  signatures: SignatureInformation[];
  activeSignature?: number;
  activeParameter?: number;
}

export interface DocumentSymbol {
  name: string;
  detail?: string;
  kind: number;
  range: Range;
  selectionRange: Range;
  children?: DocumentSymbol[];
}

export interface LinkedEditingRanges {
  ranges: Range[];
  wordPattern?: string;
}

export interface FoldingRange {
  startLine: number;
  startCharacter?: number;
  endLine: number;
  endCharacter?: number;
  kind?: "comment" | "imports" | "region";
}

export interface TextDocumentIdentifier {
  uri: string;
}

export interface VersionedTextDocumentIdentifier extends TextDocumentIdentifier {
  version: number;
}

export interface TextDocumentPositionParams {
  textDocument: TextDocumentIdentifier;
  position: Position;
}

export interface TextDocumentContentChangeEvent {
  range?: Range;
  rangeLength?: number;
  text: string;
}

// ============================================================================
// Internal .lp AST & Bidirectional Source-Map Span Types
// ============================================================================

export type SpanKind =
  | "verbatim"
  | "componentTag"
  | "builtinTag"
  | "attrName"
  | "attrValue"
  | "classToken"
  | "cssImport"
  | "childExpr"
  | "childText"
  | "synthetic";

export interface BidirectionalSpan {
  kind: SpanKind;
  lpRange: Range;
  genRange: Range;
  /** True when characters map 1:1 offset-for-offset within this span. */
  verbatim: boolean;
  /** Optional metadata for sub-tag narrowing & tag linking. */
  elementId?: number;
  attrName?: string;
  tagName?: string;
  classToken?: string;
  /** For componentTag / builtinTag spans, links to the closing tag name range if non-self-closing. */
  closeTagNameRange?: Range;
}

export interface LpClassToken {
  token: string;
  lpRange: Range;
  genRange?: Range;
}

export interface LpAttrNode {
  name: string;
  nameRange: Range;
  attrRange: Range;
  valueKind: "bool" | "string" | "expr";
  valueRange?: Range;
  rawValue?: string;
  stringValue?: string;
  classTokens?: LpClassToken[];
  genNameRange?: Range;
  genValueRange?: Range;
  genWholeRange?: Range;
}

export type LpChildNode =
  | { kind: "empty"; lpRange: Range }
  | { kind: "text"; raw: string; text: string; lpRange: Range; genRange?: Range }
  | { kind: "expr"; lpRange: Range; innerRange: Range; genRange?: Range; genInnerRange?: Range }
  | { kind: "elem"; elem: LpElementNode; lpRange: Range };

export interface LpElementNode {
  id: number;
  tag: string;
  isComponent: boolean;
  selfClosing: boolean;
  lpRange: Range;
  openTagRange: Range;
  openTagNameRange: Range;
  closeTagRange?: Range;
  closeTagNameRange?: Range;
  closeTagName?: string;
  attrs: LpAttrNode[];
  children: LpChildNode[];
  parentId?: number;
  inSvgContext: boolean;
  genElemRange?: Range;
  genTagNameRange?: Range;
}

export interface CssExportSymbol {
  className: string;
  camelName: string;
  flatName: string;
  cssFile: string;
  range: Range;
}

export interface LpCssBinding {
  name: string;
  relPath: string;
  resolvedPath: string;
  lineRange: Range;
  nameRange: Range;
  pathRange: Range;
  exports: CssExportSymbol[];
}

export interface LocalParamInfo {
  name: string;
  type?: string;
  optional: boolean;
}

export interface LocalDeclInfo {
  name: string;
  fullName: string;
  kind: "def" | "abbrev" | "structure" | "inductive" | "theorem" | "namespace";
  params: LocalParamInfo[];
  returnType?: string;
  doc?: string;
  range: Range;
  selectionRange: Range;
}

export interface CompiledLp {
  lpPath: string;
  lpText: string;
  leanText: string;
  spans: BidirectionalSpan[];
  elements: LpElementNode[];
  elementById: Map<number, LpElementNode>;
  classTokens: LpClassToken[];
  cssBindings: LpCssBinding[];
  localDecls: LocalDeclInfo[];
  imports: Array<{ module: string; range: Range }>;
  precheckDiagnostics: Diagnostic[];
  headerLines: number;
}
