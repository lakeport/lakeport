import { fileURLToPath } from "node:url";
import { RpcConnection } from "./jsonrpc";
import {
  LeanServerProxy,
  ProjectContext,
  discoverProjectContext
} from "./leanProxy";
import { TextIndex, compileLp } from "./lpCompiler";
import {
  provideCssDefinition,
  provideDocumentSymbols,
  provideFoldingRanges,
  provideLinkedEditingRanges,
  provideLpCompletions,
  provideLpNativeHover
} from "./lpFeatures";
import { SourceMapper, posInRange } from "./sourceMap";
import { ProjectCssInfo, loadProjectCss } from "./tailwind";
import {
  CompletionItem,
  CompletionList,
  Diagnostic,
  Hover,
  Location,
  LocationLink,
  Position,
  Range,
  SignatureHelp,
  TextDocumentContentChangeEvent,
  TextDocumentPositionParams,
  TextEdit,
  WorkspaceEdit
} from "./types";

interface OpenLpDoc {
  uri: string;
  fsPath: string;
  version: number;
  text: string;
  mapper: SourceMapper;
  proxy: LeanServerProxy;
  projectCss: ProjectCssInfo;
}

export interface LakeportLspSettings {
  leanServerMode: "auto" | "lean" | "lake";
  enableTailwind: boolean;
}

export class LakeportLspServer {
  private readonly conn: RpcConnection;
  private readonly docs = new Map<string, OpenLpDoc>();
  private readonly proxiesByRoot = new Map<string, LeanServerProxy>();
  private readonly cssByRoot = new Map<string, ProjectCssInfo>();
  private settings: LakeportLspSettings = {
    leanServerMode: (process.env.LAKEPORT_LEAN_SERVER_MODE as "auto" | "lean" | "lake") || "auto",
    enableTailwind: true
  };
  private shutdownRequested = false;

  constructor(conn: RpcConnection) {
    this.conn = conn;
    this.registerHandlers();
  }

  private log(msg: string): void {
    if (process.env.LAKEPORT_LSP_DEBUG === "1") {
      process.stderr.write(`[lakeport-lsp] ${msg}\n`);
    }
  }

  private getOrCreateProxy(ctx: ProjectContext): LeanServerProxy {
    let proxy = this.proxiesByRoot.get(ctx.projectRoot);
    if (!proxy) {
      proxy = new LeanServerProxy(ctx, {
        serverMode: this.settings.leanServerMode,
        onDiagnostics: (lpUri, diags) => this.publishDiagnostics(lpUri, diags),
        log: (m) => this.log(m)
      });
      this.proxiesByRoot.set(ctx.projectRoot, proxy);
    }
    return proxy;
  }

  private getProjectCss(projectRoot: string): ProjectCssInfo {
    let info = this.cssByRoot.get(projectRoot);
    if (!info) {
      info = loadProjectCss(projectRoot);
      this.cssByRoot.set(projectRoot, info);
    }
    return info;
  }

  private publishDiagnostics(uri: string, diagnostics: Diagnostic[]): void {
    this.conn.sendNotification("textDocument/publishDiagnostics", {
      uri,
      diagnostics
    });
  }

  private registerHandlers(): void {
    this.conn.onRequest("initialize", async (params) => {
      const p = params as { initializationOptions?: Partial<LakeportLspSettings> } | undefined;
      if (p?.initializationOptions) {
        if (p.initializationOptions.leanServerMode) {
          this.settings.leanServerMode = p.initializationOptions.leanServerMode;
        }
        if (typeof p.initializationOptions.enableTailwind === "boolean") {
          this.settings.enableTailwind = p.initializationOptions.enableTailwind;
        }
      }
      return {
        capabilities: {
          positionEncoding: "utf-16",
          textDocumentSync: {
            openClose: true,
            change: 2, // Incremental (also accepts full)
            save: { includeText: true }
          },
          hoverProvider: true,
          definitionProvider: true,
          declarationProvider: true,
          typeDefinitionProvider: true,
          referencesProvider: true,
          renameProvider: { prepareProvider: true },
          signatureHelpProvider: {
            triggerCharacters: ["(", " ", "{"]
          },
          completionProvider: {
            triggerCharacters: ["<", "/", " ", ".", '"', "'", ":", "-"],
            resolveProvider: false
          },
          documentSymbolProvider: true,
          linkedEditingRangeProvider: true,
          foldingRangeProvider: true
        },
        serverInfo: {
          name: "lakeport-lsp",
          version: "0.1.0"
        }
      };
    });

    this.conn.onNotification("initialized", () => {
      this.log("Client initialized");
    });

    this.conn.onRequest("shutdown", async () => {
      this.shutdownRequested = true;
      for (const proxy of this.proxiesByRoot.values()) {
        proxy.dispose();
      }
      this.proxiesByRoot.clear();
      return null;
    });

    this.conn.onNotification("exit", () => {
      for (const proxy of this.proxiesByRoot.values()) {
        proxy.dispose();
      }
      process.exit(this.shutdownRequested ? 0 : 1);
    });

    this.conn.onNotification("workspace/didChangeConfiguration", (params) => {
      const p = params as { settings?: { lakeport?: { lsp?: { leanServerMode?: "auto" | "lean" | "lake" }; tailwind?: { enable?: boolean } } } };
      const lpCfg = p?.settings?.lakeport;
      if (lpCfg?.lsp?.leanServerMode) this.settings.leanServerMode = lpCfg.lsp.leanServerMode;
      if (typeof lpCfg?.tailwind?.enable === "boolean") this.settings.enableTailwind = lpCfg.tailwind.enable;
    });

    // ------------------------------------------------------------------------
    // Document Lifecycle
    // ------------------------------------------------------------------------

    this.conn.onNotification("textDocument/didOpen", async (params) => {
      const p = params as {
        textDocument: { uri: string; languageId: string; version: number; text: string };
      };
      if (!p?.textDocument) return;
      const { uri, version, text } = p.textDocument;
      const fsPath = uriToPath(uri);
      const ctx = discoverProjectContext(fsPath);
      const proxy = this.getOrCreateProxy(ctx);
      const projectCss = this.getProjectCss(ctx.projectRoot);
      const compiled = compileLp(text, fsPath);
      const mapper = new SourceMapper(compiled);

      const doc: OpenLpDoc = { uri, fsPath, version, text, mapper, proxy, projectCss };
      this.docs.set(uri, doc);
      await proxy.syncOpen(uri, fsPath, version, mapper);
    });

    this.conn.onNotification("textDocument/didChange", async (params) => {
      const p = params as {
        textDocument: { uri: string; version: number };
        contentChanges: TextDocumentContentChangeEvent[];
      };
      const doc = this.docs.get(p?.textDocument?.uri);
      if (!doc || !Array.isArray(p.contentChanges)) return;

      doc.text = applyContentChanges(doc.text, p.contentChanges);
      doc.version = p.textDocument.version;
      const compiled = compileLp(doc.text, doc.fsPath);
      doc.mapper = new SourceMapper(compiled);
      await doc.proxy.syncChange(doc.uri, doc.version, doc.mapper);
    });

    this.conn.onNotification("textDocument/didSave", (params) => {
      const p = params as { textDocument: { uri: string }; text?: string };
      const doc = this.docs.get(p?.textDocument?.uri);
      if (!doc) return;
      if (typeof p.text === "string" && p.text !== doc.text) {
        doc.text = p.text;
        doc.mapper = new SourceMapper(compileLp(doc.text, doc.fsPath));
        void doc.proxy.syncChange(doc.uri, doc.version + 1, doc.mapper);
      }
      // Refresh project CSS cache on save
      this.cssByRoot.delete(doc.proxy.ctx.projectRoot);
      doc.projectCss = this.getProjectCss(doc.proxy.ctx.projectRoot);
      doc.proxy.syncSave(doc.uri);
    });

    this.conn.onNotification("textDocument/didClose", (params) => {
      const p = params as { textDocument: { uri: string } };
      const doc = this.docs.get(p?.textDocument?.uri);
      if (!doc) return;
      doc.proxy.syncClose(doc.uri);
      this.docs.delete(doc.uri);
      this.publishDiagnostics(doc.uri, []);
    });

    // ------------------------------------------------------------------------
    // Hover
    // ------------------------------------------------------------------------

    this.conn.onRequest("textDocument/hover", async (params) => {
      const p = params as TextDocumentPositionParams;
      const doc = this.docs.get(p?.textDocument?.uri);
      if (!doc) return null;

      // 1. Tailwind v4 / Built-in Lakeport tags & attrs / `import_css` hover
      const nativeHover = provideLpNativeHover(
        doc.mapper.compiled,
        p.position,
        this.settings.enableTailwind ? doc.projectCss : undefined
      );
      if (nativeHover) return nativeHover;

      // 2. Proxy to Lean 4 LSP (supports opening tag, closing tag `</MyCard>`, props, `{expr}`, Lean code)
      const mapped = doc.mapper.lpToLean(p.position);
      const entry = doc.proxy.getEntry(doc.uri);
      if (mapped && entry) {
        const leanHover = await doc.proxy.sendLeanRequest<Hover>("textDocument/hover", {
          textDocument: { uri: entry.shadowUri },
          position: mapped.genPos
        });
        if (leanHover && leanHover.contents) {
          const lpRange = mapped.context === "closingTag" && mapped.lpOriginRange
            ? mapped.lpOriginRange
            : leanHover.range
              ? doc.mapper.leanRangeToLp(leanHover.range)
              : mapped.lpOriginRange;
          return {
            contents: leanHover.contents,
            range: lpRange
          };
        }
      }

      // 3. Fallback local declaration hover (e.g. while Lean is warming up)
      if (mapped?.element?.isComponent) {
        const decl = doc.mapper.compiled.localDecls.find(
          (d) => d.name === mapped.element!.tag || d.fullName === mapped.element!.tag
        );
        if (decl) {
          const sig = `${decl.kind} ${decl.name} ${decl.params.map((pr) => `(${pr.name} : ${pr.type ?? "_"})`).join(" ")}${decl.returnType ? ` : ${decl.returnType}` : ""}`.trim();
          return {
            range: mapped.lpOriginRange,
            contents: {
              kind: "markdown",
              value: `\`\`\`lean\n${sig}\n\`\`\`${decl.doc ? `\n\n${decl.doc}` : ""}`
            }
          };
        }
      }

      return null;
    });

    // ------------------------------------------------------------------------
    // Definition / Declaration / TypeDefinition (including closing tags `</MyCard>`!)
    // ------------------------------------------------------------------------

    for (const defMethod of ["textDocument/definition", "textDocument/declaration", "textDocument/typeDefinition"] as const) {
      this.conn.onRequest(defMethod, async (params) => {
        const p = params as TextDocumentPositionParams;
        const doc = this.docs.get(p?.textDocument?.uri);
        if (!doc) return null;

        if (defMethod === "textDocument/definition") {
          const cssLoc = provideCssDefinition(doc.mapper.compiled, p.position);
          if (cssLoc) return [cssLoc];
        }

        const mapped = doc.mapper.lpToLean(p.position);
        const entry = doc.proxy.getEntry(doc.uri);
        if (mapped && entry) {
          const leanRes = await doc.proxy.sendLeanRequest<Location | Location[] | LocationLink[] | null>(
            defMethod,
            {
              textDocument: { uri: entry.shadowUri },
              position: mapped.genPos
            }
          );
          const mappedRes = doc.mapper.mapLocationResult(
            leanRes,
            entry.shadowUri,
            doc.uri,
            mapped.context === "closingTag" ? mapped.lpOriginRange : undefined,
            (u) => doc.proxy.resolveGeneratedUri(u)
          );
          if (mappedRes && (!Array.isArray(mappedRes) || mappedRes.length > 0)) {
            return mappedRes;
          }
        }

        // Local fallback for component tags if Lean hasn't finished elaborating yet
        if (mapped?.element?.isComponent) {
          const decl = doc.mapper.compiled.localDecls.find(
            (d) => d.name === mapped.element!.tag || d.fullName === mapped.element!.tag
          );
          if (decl) {
            return [{
              originSelectionRange: mapped.lpOriginRange,
              targetUri: doc.uri,
              targetRange: decl.range,
              targetSelectionRange: decl.selectionRange
            } satisfies LocationLink];
          }
        }

        return null;
      });
    }

    // ------------------------------------------------------------------------
    // References (includes opening & closing tags!)
    // ------------------------------------------------------------------------

    this.conn.onRequest("textDocument/references", async (params) => {
      const p = params as TextDocumentPositionParams & { context?: { includeDeclaration?: boolean } };
      const doc = this.docs.get(p?.textDocument?.uri);
      if (!doc) return [];

      const mapped = doc.mapper.lpToLean(p.position);
      const entry = doc.proxy.getEntry(doc.uri);
      let locations: Location[] = [];

      if (mapped && entry) {
        const leanRes = await doc.proxy.sendLeanRequest<Location[] | null>("textDocument/references", {
          textDocument: { uri: entry.shadowUri },
          position: mapped.genPos,
          context: p.context ?? { includeDeclaration: true }
        });
        if (Array.isArray(leanRes)) {
          locations = leanRes.map((loc) => {
            if (loc.uri === entry.shadowUri) {
              return { uri: doc.uri, range: doc.mapper.leanRangeToLp(loc.range) };
            }
            const resolved = doc.proxy.resolveGeneratedUri(loc.uri);
            if (resolved) {
              return { uri: resolved.lpUri, range: resolved.mapper.leanRangeToLp(loc.range) };
            }
            return loc;
          });
        }
      }

      // Augment opening tag references with their matching closing tags `</MyCard>`
      locations = doc.mapper.augmentReferencesWithClosingTags(locations, doc.uri);

      // If Lean didn't find component tag references (or isn't running), add exact AST tag references
      const targetName = getIdentifierAtPos(doc, p.position);
      if (targetName) {
        const seen = new Set(locations.map((l) => `${l.uri}:${l.range.start.line}:${l.range.start.character}`));
        const pushUnique = (range: Range) => {
          const k = `${doc.uri}:${range.start.line}:${range.start.character}`;
          if (!seen.has(k)) {
            seen.add(k);
            locations.push({ uri: doc.uri, range });
          }
        };
        for (const el of doc.mapper.compiled.elementById.values()) {
          if (el.isComponent && (el.tag === targetName || el.tag.endsWith(`.${targetName}`))) {
            const delta = el.tag.length - targetName.length;
            pushUnique({
              start: { line: el.openTagNameRange.start.line, character: el.openTagNameRange.start.character + delta },
              end: el.openTagNameRange.end
            });
            if (el.closeTagNameRange && el.closeTagName === el.tag) {
              pushUnique({
                start: { line: el.closeTagNameRange.start.line, character: el.closeTagNameRange.start.character + delta },
                end: el.closeTagNameRange.end
              });
            }
          }
        }
      }

      return locations;
    });

    // ------------------------------------------------------------------------
    // Rename & PrepareRename (atomically renames def + <MyCard> + </MyCard>!)
    // ------------------------------------------------------------------------

    this.conn.onRequest("textDocument/prepareRename", async (params) => {
      const p = params as TextDocumentPositionParams;
      const doc = this.docs.get(p?.textDocument?.uri);
      if (!doc) return null;

      // Component opening or closing tag
      for (const el of doc.mapper.compiled.elementById.values()) {
        if (el.isComponent) {
          if (posInRange(p.position, el.openTagNameRange, true)) {
            return { range: el.openTagNameRange, placeholder: el.tag };
          }
          if (el.closeTagNameRange && posInRange(p.position, el.closeTagNameRange, true)) {
            return { range: el.closeTagNameRange, placeholder: el.closeTagName ?? el.tag };
          }
        }
      }

      // Lean identifier at cursor
      const wordRange = getWordRangeAt(doc.text, p.position);
      if (wordRange) {
        const src = new TextIndex(doc.text);
        const placeholder = doc.text.slice(src.offsetAt(wordRange.start), src.offsetAt(wordRange.end));
        return { range: wordRange, placeholder };
      }
      return null;
    });

    this.conn.onRequest("textDocument/rename", async (params) => {
      const p = params as TextDocumentPositionParams & { newName: string };
      const doc = this.docs.get(p?.textDocument?.uri);
      if (!doc || !p.newName) return null;

      const mapped = doc.mapper.lpToLean(p.position);
      const entry = doc.proxy.getEntry(doc.uri);

      if (mapped && entry) {
        const leanEdit = await doc.proxy.sendLeanRequest<WorkspaceEdit | null>("textDocument/rename", {
          textDocument: { uri: entry.shadowUri },
          position: mapped.genPos,
          newName: p.newName
        });
        if (leanEdit?.changes) {
          const mappedChanges: Record<string, TextEdit[]> = {};
          for (const [uri, edits] of Object.entries(leanEdit.changes)) {
            if (uri === entry.shadowUri) {
              mappedChanges[doc.uri] = edits.map((e) => ({
                range: doc.mapper.leanRangeToLp(e.range),
                newText: e.newText
              }));
            } else {
              const resolved = doc.proxy.resolveGeneratedUri(uri);
              if (resolved) {
                mappedChanges[resolved.lpUri] = edits.map((e) => ({
                  range: resolved.mapper.leanRangeToLp(e.range),
                  newText: e.newText
                }));
              } else {
                mappedChanges[uri] = edits;
              }
            }
          }
          return doc.mapper.augmentWorkspaceEditWithClosingTags({ changes: mappedChanges }, doc.uri);
        }
      }

      // Same-file component & local-decl rename fallback
      const targetName = getIdentifierAtPos(doc, p.position);
      if (!targetName) return null;
      const edits: TextEdit[] = [];
      const seen = new Set<string>();
      const pushEdit = (range: Range) => {
        const k = `${range.start.line}:${range.start.character}-${range.end.line}:${range.end.character}`;
        if (!seen.has(k)) {
          seen.add(k);
          edits.push({ range, newText: p.newName });
        }
      };

      for (const d of doc.mapper.compiled.localDecls) {
        if (d.name === targetName) pushEdit(d.selectionRange);
      }
      for (const el of doc.mapper.compiled.elementById.values()) {
        if (el.isComponent && el.tag === targetName) {
          pushEdit(el.openTagNameRange);
          if (el.closeTagNameRange && el.closeTagName === el.tag) pushEdit(el.closeTagNameRange);
        }
      }
      // Also replace verbatim identifier occurrences in the same file
      const src = new TextIndex(doc.text);
      const re = new RegExp(`\\b${escapeRegExp(targetName)}\\b`, "g");
      for (const sp of doc.mapper.compiled.spans) {
        if (!sp.verbatim) continue;
        const segStart = src.offsetAt(sp.lpRange.start);
        const segEnd = src.offsetAt(sp.lpRange.end);
        const slice = doc.text.slice(segStart, segEnd);
        let m: RegExpExecArray | null;
        while ((m = re.exec(slice)) !== null) {
          pushEdit(src.range(segStart + m.index, segStart + m.index + targetName.length));
        }
      }

      return edits.length > 0 ? { changes: { [doc.uri]: edits } } : null;
    });

    // ------------------------------------------------------------------------
    // Signature Help
    // ------------------------------------------------------------------------

    this.conn.onRequest("textDocument/signatureHelp", async (params) => {
      const p = params as TextDocumentPositionParams;
      const doc = this.docs.get(p?.textDocument?.uri);
      if (!doc) return null;

      // Check if cursor is inside a custom component's opening tag -> synthesize prop signature help!
      for (const el of doc.mapper.compiled.elementById.values()) {
        if (el.isComponent && posInRange(p.position, el.openTagRange, true)) {
          const decl = doc.mapper.compiled.localDecls.find(
            (d) => d.name === el.tag || d.fullName === el.tag
          );
          if (decl && decl.params.length > 0) {
            const propsStr = decl.params
              .map((pr) => `${pr.name}${pr.optional ? "?" : ""}: ${pr.type ?? "_"}`)
              .join(", ");
            const label = `<${el.tag} ${propsStr} />`;
            return {
              signatures: [{
                label,
                documentation: decl.doc ? { kind: "markdown", value: decl.doc } : undefined,
                parameters: decl.params.map((pr) => ({
                  label: `${pr.name}${pr.optional ? "?" : ""}: ${pr.type ?? "_"}`
                }))
              }],
              activeSignature: 0,
              activeParameter: 0
            } satisfies SignatureHelp;
          }
        }
      }

      const mapped = doc.mapper.lpToLean(p.position);
      const entry = doc.proxy.getEntry(doc.uri);
      if (mapped && entry) {
        return await doc.proxy.sendLeanRequest<SignatureHelp>("textDocument/signatureHelp", {
          textDocument: { uri: entry.shadowUri },
          position: mapped.genPos
        });
      }
      return null;
    });

    // ------------------------------------------------------------------------
    // Completion (.lp tags/props/events + Tailwind v4 + CSS modules + Lean LSP)
    // ------------------------------------------------------------------------

    this.conn.onRequest("textDocument/completion", async (params) => {
      const p = params as TextDocumentPositionParams;
      const doc = this.docs.get(p?.textDocument?.uri);
      if (!doc) return { isIncomplete: false, items: [] } satisfies CompletionList;

      const { ctx, items } = provideLpCompletions(
        doc.mapper.compiled,
        p.position,
        this.settings.enableTailwind ? doc.projectCss : undefined
      );

      if (ctx.kind !== "lean") {
        // For custom component `attrName` with no local decl, try Lean hover on the tag to discover props!
        if (ctx.kind === "attrName" && items.length <= 1 && (/^[A-Z]/.test(ctx.tag) || ctx.tag.includes("."))) {
          const entry = doc.proxy.getEntry(doc.uri);
          const matchingEl = [...doc.mapper.compiled.elementById.values()].find(
            (e) => e.tag === ctx.tag && e.genTagNameRange
          );
          if (entry && matchingEl?.genTagNameRange) {
            const leanHover = await doc.proxy.sendLeanRequest<Hover>("textDocument/hover", {
              textDocument: { uri: entry.shadowUri },
              position: matchingEl.genTagNameRange.start
            }, 3_000);
            const hoverText = extractHoverText(leanHover);
            if (hoverText) {
              const extraParams = extractParamsFromLeanTypeText(hoverText);
              for (const pr of extraParams) {
                if (pr.name === "children" || ctx.existingAttrs.has(pr.name)) continue;
                if (ctx.prefix && !pr.name.toLowerCase().startsWith(ctx.prefix.toLowerCase())) continue;
                items.push({
                  label: pr.name,
                  kind: 5,
                  detail: `${pr.name} : ${pr.type}`,
                  sortText: `0_${pr.name}`,
                  insertTextFormat: 2,
                  textEdit: {
                    range: ctx.replaceRange,
                    newText: pr.type === "String" ? `${pr.name}="$1"` : `${pr.name}={$1}`
                  }
                });
              }
            }
          }
        }
        return { isIncomplete: false, items } satisfies CompletionList;
      }

      // Lean code / `{expr}` completion via Lean LSP
      const mapped = doc.mapper.lpToLean(p.position);
      const entry = doc.proxy.getEntry(doc.uri);
      if (mapped && entry) {
        const leanRes = await doc.proxy.sendLeanRequest<CompletionList | CompletionItem[] | null>(
          "textDocument/completion",
          {
            textDocument: { uri: entry.shadowUri },
            position: mapped.genPos
          }
        );
        if (leanRes) {
          const rawItems = Array.isArray(leanRes) ? leanRes : leanRes.items;
          const mappedItems: CompletionItem[] = rawItems.map((it) => {
            if (!it.textEdit) return it;
            return {
              ...it,
              textEdit: {
                ...it.textEdit,
                range: doc.mapper.leanRangeToLp(it.textEdit.range)
              }
            };
          });
          return {
            isIncomplete: Array.isArray(leanRes) ? false : Boolean(leanRes.isIncomplete),
            items: mappedItems
          } satisfies CompletionList;
        }
      }

      return { isIncomplete: false, items: [] } satisfies CompletionList;
    });

    // ------------------------------------------------------------------------
    // Document Symbols, Linked Editing Ranges, Folding Ranges
    // ------------------------------------------------------------------------

    this.conn.onRequest("textDocument/documentSymbol", (params) => {
      const p = params as { textDocument: { uri: string } };
      const doc = this.docs.get(p?.textDocument?.uri);
      if (!doc) return [];
      return provideDocumentSymbols(doc.mapper.compiled);
    });

    this.conn.onRequest("textDocument/linkedEditingRange", (params) => {
      const p = params as TextDocumentPositionParams;
      const doc = this.docs.get(p?.textDocument?.uri);
      if (!doc) return null;
      return provideLinkedEditingRanges(doc.mapper.compiled, p.position);
    });

    this.conn.onRequest("textDocument/foldingRange", (params) => {
      const p = params as { textDocument: { uri: string } };
      const doc = this.docs.get(p?.textDocument?.uri);
      if (!doc) return [];
      return provideFoldingRanges(doc.mapper.compiled);
    });

    // ------------------------------------------------------------------------
    // Lakeport Extension Inspection Endpoint (virtual Lean + span stats)
    // ------------------------------------------------------------------------

    this.conn.onRequest("lakeport/inspectDocument", (params) => {
      const p = params as { textDocument: { uri: string } };
      const doc = this.docs.get(p?.textDocument?.uri);
      if (!doc) return null;
      return {
        lpPath: doc.fsPath,
        leanText: doc.mapper.compiled.leanText,
        spanCount: doc.mapper.compiled.spans.length,
        elementCount: doc.mapper.compiled.elementById.size,
        classTokenCount: doc.mapper.compiled.classTokens.length,
        leanAvailable: doc.proxy.isAvailable()
      };
    });
  }
}

// ============================================================================
// Helpers
// ============================================================================

function uriToPath(uri: string): string {
  if (uri.startsWith("file://")) {
    try {
      return fileURLToPath(uri);
    } catch {
      return uri.slice("file://".length);
    }
  }
  return uri;
}

function applyContentChanges(text: string, changes: TextDocumentContentChangeEvent[]): string {
  let cur = text;
  for (const ch of changes) {
    if (!ch.range) {
      cur = ch.text;
    } else {
      const idx = new TextIndex(cur);
      const start = idx.offsetAt(ch.range.start);
      const end = idx.offsetAt(ch.range.end);
      cur = cur.slice(0, start) + ch.text + cur.slice(end);
    }
  }
  return cur;
}

function getWordRangeAt(text: string, pos: Position): Range | null {
  const idx = new TextIndex(text);
  const off = idx.offsetAt(pos);
  let s = off;
  let e = off;
  while (s > 0 && /[A-Za-z0-9_']/.test(text[s - 1])) s--;
  while (e < text.length && /[A-Za-z0-9_']/.test(text[e])) e++;
  if (s === e) return null;
  return idx.range(s, e);
}

function getIdentifierAtPos(doc: OpenLpDoc, pos: Position): string | null {
  for (const el of doc.mapper.compiled.elementById.values()) {
    if (el.isComponent && (posInRange(pos, el.openTagNameRange, true) || (el.closeTagNameRange && posInRange(pos, el.closeTagNameRange, true)))) {
      return el.tag;
    }
  }
  const r = getWordRangeAt(doc.text, pos);
  if (!r) return null;
  const idx = new TextIndex(doc.text);
  return doc.text.slice(idx.offsetAt(r.start), idx.offsetAt(r.end));
}

function extractHoverText(hover: Hover | null): string | null {
  if (!hover?.contents) return null;
  if (typeof hover.contents === "string") return hover.contents;
  if (Array.isArray(hover.contents)) {
    return hover.contents.map((c) => (typeof c === "string" ? c : c.value)).join("\n");
  }
  return hover.contents.value;
}

function extractParamsFromLeanTypeText(text: string): Array<{ name: string; type: string }> {
  const out: Array<{ name: string; type: string }> = [];
  const re = /\(([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([^)]+)\)/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(text)) !== null) {
    out.push({ name: m[1], type: m[2].trim() });
  }
  return out;
}

function escapeRegExp(s: string): string {
  return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}
