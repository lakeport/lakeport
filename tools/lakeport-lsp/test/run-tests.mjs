#!/usr/bin/env node
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const lspRoot = path.resolve(__dirname, "..");
const repoRoot = path.resolve(lspRoot, "..", "..");
const lspBin = path.join(lspRoot, "bin", "lakeport-lsp");
const cliBin = path.join(
  repoRoot,
  "packages",
  "lakeport-cli",
  "bin",
  process.platform === "win32" ? "lakeport.exe" : "lakeport"
);
const lspTestTmpDir = path.join(
  process.env.XDG_CACHE_HOME || path.join(os.homedir(), ".cache"),
  "lakeport",
  "tasks",
  "lsp-ide",
  "tmp"
);
fs.mkdirSync(lspTestTmpDir, { recursive: true });

class LspTestClient {
  constructor() {
    this.proc = spawn(process.execPath, [lspBin], {
      cwd: repoRoot,
      env: {
        ...process.env,
        TMPDIR: lspTestTmpDir
      },
      stdio: ["pipe", "pipe", "pipe"]
    });
    this.buf = Buffer.alloc(0);
    this.nextId = 1;
    this.pending = new Map();
    this.diagnostics = new Map();
    this.diagWaiters = [];

    this.proc.stdout.on("data", (chunk) => {
      this.buf = Buffer.concat([this.buf, chunk]);
      this.drain();
    });
    this.proc.stderr.on("data", (chunk) => {
      process.stderr.write(`[lsp stderr] ${chunk}`);
    });
  }

  send(msg) {
    const body = JSON.stringify(msg);
    this.proc.stdin.write(`Content-Length: ${Buffer.byteLength(body, "utf8")}\r\n\r\n${body}`);
  }

  request(method, params, timeoutMs = 15_000) {
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new Error(`Timeout waiting for ${method} (id=${id})`));
      }, timeoutMs);
      this.pending.set(id, { resolve, reject, timer });
      this.send({ jsonrpc: "2.0", id, method, params });
    });
  }

  notify(method, params) {
    this.send({ jsonrpc: "2.0", method, params });
  }

  waitForDiagnostics(uri, predicate, timeoutMs = 12_000) {
    const existing = this.diagnostics.get(uri);
    if (existing && predicate(existing)) return Promise.resolve(existing);
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        reject(new Error(`Timeout waiting for diagnostics on ${uri}. Last: ${JSON.stringify(this.diagnostics.get(uri))}`));
      }, timeoutMs);
      this.diagWaiters.push({ uri, predicate, resolve, timer });
    });
  }

  drain() {
    while (true) {
      const idx = this.buf.indexOf("\r\n\r\n");
      if (idx === -1) return;
      const hdr = this.buf.subarray(0, idx).toString("ascii");
      const m = /Content-Length:\s*(\d+)/i.exec(hdr);
      if (!m) {
        this.buf = this.buf.subarray(idx + 4);
        continue;
      }
      const len = parseInt(m[1], 10);
      if (this.buf.length < idx + 4 + len) return;
      const msg = JSON.parse(this.buf.subarray(idx + 4, idx + 4 + len).toString("utf8"));
      this.buf = this.buf.subarray(idx + 4 + len);

      if (!msg.method && msg.id !== undefined) {
        const entry = this.pending.get(msg.id);
        if (entry) {
          this.pending.delete(msg.id);
          clearTimeout(entry.timer);
          if (msg.error) entry.reject(new Error(`${msg.error.code}: ${msg.error.message}`));
          else entry.resolve(msg.result);
        }
      } else if (msg.method === "textDocument/publishDiagnostics") {
        const { uri, diagnostics } = msg.params;
        this.diagnostics.set(uri, diagnostics);
        for (let i = this.diagWaiters.length - 1; i >= 0; i--) {
          const w = this.diagWaiters[i];
          if (w.uri === uri && w.predicate(diagnostics)) {
            clearTimeout(w.timer);
            this.diagWaiters.splice(i, 1);
            w.resolve(diagnostics);
          }
        }
      }
    }
  }

  async close() {
    try {
      await this.request("shutdown", null, 3_000);
      this.notify("exit", null);
    } catch {
      // ignore
    }
    this.proc.kill("SIGTERM");
  }
}

function posOf(text, needle, occurrence = 0) {
  let idx = -1;
  let from = 0;
  for (let k = 0; k <= occurrence; k++) {
    idx = text.indexOf(needle, from);
    if (idx === -1) throw new Error(`Could not find '${needle}' (occurrence ${occurrence})`);
    from = idx + needle.length;
  }
  const before = text.slice(0, idx);
  const lines = before.split("\n");
  return { line: lines.length - 1, character: lines[lines.length - 1].length };
}

async function main() {
  const client = new LspTestClient();
  let passed = 0;
  const step = async (name, fn) => {
    const t0 = Date.now();
    await fn();
    passed++;
    console.log(`  [PASS] ${name} (${Date.now() - t0}ms)`);
  };

  try {
    console.log("Running lakeport-lsp end-to-end stdio protocol test suite...");

    // 1. Initialize handshake
    await step("initialize & capabilities handshake", async () => {
      const initRes = await client.request("initialize", {
        processId: process.pid,
        rootUri: pathToFileURL(repoRoot).toString(),
        capabilities: {}
      });
      assert.equal(initRes.serverInfo.name, "lakeport-lsp");
      assert.equal(initRes.capabilities.hoverProvider, true);
      assert.equal(initRes.capabilities.definitionProvider, true);
      assert.equal(initRes.capabilities.referencesProvider, true);
      assert.equal(initRes.capabilities.linkedEditingRangeProvider, true);
      assert.ok(initRes.capabilities.completionProvider);
      client.notify("initialized", {});
    });

    // 2. Open real examples/tailwind-parity/src/App.lp
    const twAppPath = path.join(repoRoot, "examples/tailwind-parity/src/App.lp");
    const twAppUri = pathToFileURL(twAppPath).toString();
    const twAppText = fs.readFileSync(twAppPath, "utf8");

    await step("didOpen real tailwind-parity/src/App.lp with zero Lean errors", async () => {
      client.notify("textDocument/didOpen", {
        textDocument: { uri: twAppUri, languageId: "lakeport", version: 1, text: twAppText }
      });
      const inspect = await client.request("lakeport/inspectDocument", {
        textDocument: { uri: twAppUri }
      });
      assert.equal(inspect.leanAvailable, true, "Lean 4.35 toolchain must be discovered");
      assert.ok(inspect.elementCount >= 8, `Expected >= 8 JSX elements, got ${inspect.elementCount}`);
      assert.ok(inspect.classTokenCount >= 25, `Expected >= 25 class tokens, got ${inspect.classTokenCount}`);

      // Wait briefly for Lean elaboration to settle and confirm zero errors
      await new Promise((r) => setTimeout(r, 3000));
      const diags = client.diagnostics.get(twAppUri) ?? [];
      const errs = diags.filter((d) => (d.severity ?? 1) === 1);
      assert.equal(errs.length, 0, `Expected 0 errors on valid App.lp, got: ${JSON.stringify(errs)}`);
    });

    // 3. Hover on Lean expression `dark` inside JSX attribute `{if dark then "dark" else "light"}`
    await step("hover on Lean expression `dark` inside JSX attribute", async () => {
      const darkPos = posOf(twAppText, "if dark");
      const hover = await client.request("textDocument/hover", {
        textDocument: { uri: twAppUri },
        position: { line: darkPos.line, character: darkPos.character + 3 }
      });
      assert.ok(hover && hover.contents, "Expected non-null hover on `dark`");
      const val = typeof hover.contents === "string" ? hover.contents : hover.contents.value;
      assert.ok(val.includes("dark : Bool"), `Expected 'dark : Bool' in hover, got: ${val}`);
      assert.equal(hover.range.start.line, darkPos.line, "Hover range must map back to exact .lp line");
    });

    // 4. Tailwind CSS v4 hover previews inside `class="..."`
    await step("Tailwind v4 hover previews on bg-linear-to-r, ring-teal-600/20, dark:bg-stone-900", async () => {
      for (const [tok, expectedCss] of [
        ["bg-linear-to-r", "linear-gradient(to right"],
        ["ring-teal-600/20", "#0d9488"],
        ["dark:bg-stone-900", "#1c1917"]
      ]) {
        const p = posOf(twAppText, tok);
        const h = await client.request("textDocument/hover", {
          textDocument: { uri: twAppUri },
          position: { line: p.line, character: p.character + 2 }
        });
        assert.ok(h && h.contents, `Expected Tailwind hover on ${tok}`);
        const val = typeof h.contents === "string" ? h.contents : h.contents.value;
        assert.ok(val.includes(expectedCss), `Expected '${expectedCss}' in Tailwind hover for ${tok}, got: ${val}`);
      }
    });

    // 5. Go-to-definition on Lean symbol `view` & cross-module `StyledView`
    await step("go-to-definition on local `view` and cross-module `StyledView`", async () => {
      const viewUse = posOf(twAppText, "view := view");
      const defLocal = await client.request("textDocument/definition", {
        textDocument: { uri: twAppUri },
        position: { line: viewUse.line, character: viewUse.character + 9 }
      });
      assert.ok(Array.isArray(defLocal) && defLocal.length > 0, `Expected definition for view, got ${JSON.stringify(defLocal)}`);
      const targetUri = defLocal[0].targetUri ?? defLocal[0].uri;
      const targetRange = defLocal[0].targetSelectionRange ?? defLocal[0].range;
      assert.equal(targetUri, twAppUri, "Definition of `view` must map back to App.lp, not shadow .lean");
      assert.equal(targetRange.start.line, posOf(twAppText, "def view").line);

      const svPos = posOf(twAppText, "StyledView");
      const defCross = await client.request("textDocument/definition", {
        textDocument: { uri: twAppUri },
        position: { line: svPos.line, character: svPos.character + 2 }
      });
      assert.ok(Array.isArray(defCross) && defCross.length > 0, "Expected cross-module definition for StyledView");
      const svUri = defCross[0].targetUri ?? defCross[0].uri;
      assert.ok(svUri.endsWith("StyledView/Attrs.lean") || svUri.endsWith("StyledView.lean"), `Expected StyledView/Attrs.lean or StyledView.lean target, got ${svUri}`);
    });

    // 6. Custom component opening AND closing tag go-to-definition, hover, linked editing, references, and rename!
    const withComponentText = twAppText.replace(
      "def view (dark : Bool) : StyledView Unit Unit :=",
      `/-- Reusable card wrapper component. -/
def MyCard (title : String) (children : Slots Unit Unit) : StyledView Unit Unit :=
  <div class="rounded-xl p-4">
    <h2 class="text-lg font-semibold">{title}</h2>
    {children}
  </div>

def view (dark : Bool) : StyledView Unit Unit :=`
    ).replace(
      '<p class="text-stone-900 data-[active=true]:text-teal-700" data-active="true">Active attribute</p>',
      `<MyCard title="Parity Card">
        <p class="text-stone-900 data-[active=true]:text-teal-700" data-active="true">Active attribute</p>
      </MyCard>`
    );

    await step("opening AND closing tag </MyCard> go-to-definition, hover, linkedEditingRange, references & rename", async () => {
      client.notify("textDocument/didChange", {
        textDocument: { uri: twAppUri, version: 2 },
        contentChanges: [{ text: withComponentText }]
      });
      // Give Lean a moment to elaborate version 2
      await new Promise((r) => setTimeout(r, 2000));

      const defMyCardLine = posOf(withComponentText, "def MyCard").line;
      const openPos = posOf(withComponentText, "<MyCard");
      const closePos = posOf(withComponentText, "</MyCard>");

      // Opening tag <MyCard -> jumps to def MyCard
      const defOpen = await client.request("textDocument/definition", {
        textDocument: { uri: twAppUri },
        position: { line: openPos.line, character: openPos.character + 3 }
      });
      assert.ok(Array.isArray(defOpen) && defOpen.length > 0, "Expected definition from opening <MyCard");
      assert.equal(defOpen[0].targetUri ?? defOpen[0].uri, twAppUri);
      assert.equal((defOpen[0].targetSelectionRange ?? defOpen[0].range).start.line, defMyCardLine);

      // Closing tag </MyCard> -> ALSO jumps to def MyCard!
      const defClose = await client.request("textDocument/definition", {
        textDocument: { uri: twAppUri },
        position: { line: closePos.line, character: closePos.character + 4 }
      });
      assert.ok(Array.isArray(defClose) && defClose.length > 0, "Expected definition from closing </MyCard>");
      assert.equal(defClose[0].targetUri ?? defClose[0].uri, twAppUri);
      assert.equal((defClose[0].targetSelectionRange ?? defClose[0].range).start.line, defMyCardLine);

      // Hover on closing tag </MyCard> -> shows Lean signature of MyCard!
      const hoverClose = await client.request("textDocument/hover", {
        textDocument: { uri: twAppUri },
        position: { line: closePos.line, character: closePos.character + 4 }
      });
      assert.ok(hoverClose && hoverClose.contents, "Expected hover on closing </MyCard>");
      const hVal = typeof hoverClose.contents === "string" ? hoverClose.contents : hoverClose.contents.value;
      assert.ok(hVal.includes("MyCard") && hVal.includes("String"), `Expected MyCard type signature in hover, got: ${hVal}`);

      // Linked editing range on <MyCard returns both open and close tag ranges
      const linked = await client.request("textDocument/linkedEditingRange", {
        textDocument: { uri: twAppUri },
        position: { line: openPos.line, character: openPos.character + 3 }
      });
      assert.ok(linked && linked.ranges.length === 2, `Expected 2 linked ranges, got ${JSON.stringify(linked)}`);
      assert.equal(linked.ranges[0].start.line, openPos.line);
      assert.equal(linked.ranges[1].start.line, closePos.line);

      // References on MyCard includes BOTH <MyCard and </MyCard>
      const refs = await client.request("textDocument/references", {
        textDocument: { uri: twAppUri },
        position: { line: closePos.line, character: closePos.character + 4 },
        context: { includeDeclaration: true }
      });
      assert.ok(refs.some((r) => r.range.start.line === openPos.line), "References must include opening <MyCard");
      assert.ok(refs.some((r) => r.range.start.line === closePos.line), "References must include closing </MyCard>");

      // Rename from closing tag </MyCard> updates def MyCard, <MyCard, AND </MyCard>
      const renameEdit = await client.request("textDocument/rename", {
        textDocument: { uri: twAppUri },
        position: { line: closePos.line, character: closePos.character + 4 },
        newName: "ParityCard"
      });
      assert.ok(renameEdit?.changes?.[twAppUri], "Expected WorkspaceEdit changes for rename");
      const editedLines = new Set(renameEdit.changes[twAppUri].map((e) => e.range.start.line));
      assert.ok(editedLines.has(openPos.line), "Rename must edit opening <MyCard");
      assert.ok(editedLines.has(closePos.line), "Rename must edit closing </MyCard>");
    });

    // 7. Sub-tag Lean error diagnostic narrowing (MUST NOT highlight whole multi-line <main>...</main>!)
    await step("sub-tag Lean error narrowing highlights ONLY offending attr expr, not whole JSX block", async () => {
      const brokenText = withComponentText.replace(
        "onClick={()}",
        "onClick={unknownEventSymbol}"
      );
      const errPos = posOf(brokenText, "unknownEventSymbol");

      client.notify("textDocument/didChange", {
        textDocument: { uri: twAppUri, version: 3 },
        contentChanges: [{ text: brokenText }]
      });

      const diags = await client.waitForDiagnostics(
        twAppUri,
        (ds) => ds.some((d) => d.message.includes("unknownEventSymbol")),
        10_000
      );
      const target = diags.find((d) => d.message.includes("unknownEventSymbol"));
      assert.ok(target, "Expected Lean diagnostic mentioning unknownEventSymbol");
      assert.equal(target.range.start.line, errPos.line, `Expected error on line ${errPos.line}, got ${JSON.stringify(target.range)}`);
      assert.equal(target.range.end.line, errPos.line, "Error must NOT span multiple lines / whole JSX tag");
      assert.equal(target.range.start.character, errPos.character, "Error start char must match exact offending token");
      assert.equal(
        target.range.end.character,
        errPos.character + "unknownEventSymbol".length,
        "Error end char must match exact offending token"
      );
    });

    // 8. Completions: built-in tags, custom component, closing tag, typed props/events, Tailwind v4 classes
    await step(".lp completions: tags, custom components, closing tags, props/events, and Tailwind v4 classes", async () => {
      // 8a. Tailwind v4 completion inside class="bg-teal-"
      const twCompText = withComponentText.replace('class="min-h-screen', 'class="bg-teal- min-h-screen');
      client.notify("textDocument/didChange", {
        textDocument: { uri: twAppUri, version: 4 },
        contentChanges: [{ text: twCompText }]
      });
      const twPos = posOf(twCompText, "bg-teal-");
      const twRes = await client.request("textDocument/completion", {
        textDocument: { uri: twAppUri },
        position: { line: twPos.line, character: twPos.character + "bg-teal-".length }
      });
      const twLabels = twRes.items.map((i) => i.label);
      assert.ok(twLabels.includes("bg-teal-500"), `Expected bg-teal-500 in Tailwind completions, got: ${twLabels.slice(0, 10)}`);

      // 8b. Tag & custom component completion after `<My` and `<`
      const tagCompText = withComponentText.replace(
        '<MyCard title="Parity Card">',
        '<My\n        <MyCard title="Parity Card">'
      );
      client.notify("textDocument/didChange", {
        textDocument: { uri: twAppUri, version: 5 },
        contentChanges: [{ text: tagCompText }]
      });
      const tagPos = posOf(tagCompText, "<My\n");
      const tagRes = await client.request("textDocument/completion", {
        textDocument: { uri: twAppUri },
        position: { line: tagPos.line, character: tagPos.character + 3 }
      });
      assert.ok(tagRes.items.some((i) => i.label === "MyCard"), "Expected custom component MyCard in tag completions");

      // 8c. Typed prop completion inside `<MyCard ` and event completion inside `<button `
      const propCompText = withComponentText
        .replace('<MyCard title="Parity Card">', '<MyCard  title="Parity Card">')
        .replace('<button class="', '<button  class="');
      client.notify("textDocument/didChange", {
        textDocument: { uri: twAppUri, version: 6 },
        contentChanges: [{ text: propCompText }]
      });
      const btnPos = posOf(propCompText, "<button  ");
      const btnRes = await client.request("textDocument/completion", {
        textDocument: { uri: twAppUri },
        position: { line: btnPos.line, character: btnPos.character + "<button ".length }
      });
      const btnLabels = btnRes.items.map((i) => i.label);
      assert.ok(btnLabels.includes("onPointerDown") && btnLabels.includes("aria-label") && btnLabels.includes("className"),
        `Expected typed event/common attrs on <button>, got: ${btnLabels.slice(0, 15)}`);

      // 8d. Closing tag completion after `</`
      const closeCompText = withComponentText.replace("</MyCard>", "</");
      client.notify("textDocument/didChange", {
        textDocument: { uri: twAppUri, version: 7 },
        contentChanges: [{ text: closeCompText }]
      });
      const clPos = posOf(closeCompText, "</", 8); // last `</`
      const clRes = await client.request("textDocument/completion", {
        textDocument: { uri: twAppUri },
        position: { line: clPos.line, character: clPos.character + 2 }
      });
      assert.ok(clRes.items.some((i) => i.label === "MyCard"), `Expected MyCard closing tag completion, got: ${JSON.stringify(clRes.items)}`);
    });

    // 9. Mismatched tag precheck diagnostic has exact sub-tag range on closing tag
    await step("mismatched closing tag diagnostic highlights only the wrong closing tag", async () => {
      const mismatchText = withComponentText.replace("</MyCard>", "</WrongCard>");
      const badClose = posOf(mismatchText, "WrongCard");
      client.notify("textDocument/didChange", {
        textDocument: { uri: twAppUri, version: 8 },
        contentChanges: [{ text: mismatchText }]
      });
      const diags = await client.waitForDiagnostics(
        twAppUri,
        (ds) => ds.some((d) => d.code === "tsx-tag-mismatch"),
        5_000
      );
      const mismatch = diags.find((d) => d.code === "tsx-tag-mismatch");
      assert.ok(mismatch);
      assert.equal(mismatch.range.start.line, badClose.line);
      assert.equal(mismatch.range.start.character, badClose.character);
      assert.equal(mismatch.range.end.character, badClose.character + "WrongCard".length);
    });

    // 10. Stress test large real .lp files in this repo (lakeport-chat & css-conformance-gallery)
    await step("parse & outline large real repo .lp files (lakeport-chat + css-conformance-gallery)", async () => {
      for (const rel of ["examples/lakeport-chat/src/App.lp", "examples/css-conformance-gallery/src/Main.lp"]) {
        const full = path.join(repoRoot, rel);
        const uri = pathToFileURL(full).toString();
        const text = fs.readFileSync(full, "utf8");
        client.notify("textDocument/didOpen", {
          textDocument: { uri, languageId: "lakeport", version: 1, text }
        });
        const syms = await client.request("textDocument/documentSymbol", { textDocument: { uri } });
        assert.ok(Array.isArray(syms) && syms.length > 5, `Expected symbols in ${rel}, got ${syms?.length}`);
        const folds = await client.request("textDocument/foldingRange", { textDocument: { uri } });
        assert.ok(Array.isArray(folds) && folds.length > 0, `Expected folding ranges in ${rel}`);
        const diags = client.diagnostics.get(uri) ?? [];
        const precheckErrs = diags.filter((d) => d.source === "lakeport-lp" && (d.severity ?? 1) === 1);
        assert.equal(precheckErrs.length, 0, `Unexpected precheck errors in ${rel}: ${JSON.stringify(precheckErrs)}`);
        client.notify("textDocument/didClose", { textDocument: { uri } });
      }
    });

    // 11. Prop type mismatch sub-tag narrowing (`<MyCard title={42}>` highlights ONLY `42`, not `<MyCard>...</MyCard>`)
    await step("prop type mismatch diagnostic narrows to offending `{42}` expression, not whole component block", async () => {
      const badPropText = withComponentText.replace(
        '<MyCard title="Parity Card">',
        "<MyCard title={42}>"
      );
      const numPos = posOf(badPropText, "42");
      client.notify("textDocument/didChange", {
        textDocument: { uri: twAppUri, version: 9 },
        contentChanges: [{ text: badPropText }]
      });

      const diags = await client.waitForDiagnostics(
        twAppUri,
        (ds) => ds.some((d) => d.message.includes("String") || d.message.includes("OfNat") || d.message.includes("type mismatch")),
        10_000
      );
      const err = diags.find(
        (d) =>
          (d.severity ?? 1) === 1 &&
          (d.message.includes("String") || d.message.includes("OfNat") || d.message.includes("type mismatch"))
      );
      assert.ok(err, `Expected Lean prop type mismatch diagnostic, got: ${JSON.stringify(diags)}`);
      assert.equal(err.range.start.line, numPos.line, `Expected error on line ${numPos.line}, got ${JSON.stringify(err.range)}`);
      assert.equal(err.range.end.line, numPos.line, "Prop type mismatch MUST NOT span multiple lines");
      assert.ok(
        err.range.start.character <= numPos.character && err.range.end.character >= numPos.character + 2,
        `Expected error range to cover '42' (${numPos.character}..${numPos.character + 2}), got ${JSON.stringify(err.range)}`
      );
      assert.ok(
        err.range.end.character - err.range.start.character <= 12,
        `Expected narrow sub-tag range on prop value, got width ${err.range.end.character - err.range.start.character}`
      );
    });

    // 12. Built-in tag/event hover + signature help on `<MyCard ...>` + inspectDocument
    await step("built-in element/event hover, component signatureHelp, and lakeport/inspectDocument", async () => {
      client.notify("textDocument/didChange", {
        textDocument: { uri: twAppUri, version: 10 },
        contentChanges: [{ text: withComponentText }]
      });
      await new Promise((r) => setTimeout(r, 1200));

      // Built-in `<button>` hover
      const btnPos = posOf(withComponentText, "<button");
      const btnHover = await client.request("textDocument/hover", {
        textDocument: { uri: twAppUri },
        position: { line: btnPos.line, character: btnPos.character + 3 }
      });
      const btnText = typeof btnHover?.contents === "string" ? btnHover.contents : btnHover?.contents?.value ?? "";
      assert.ok(btnText.includes("<button>"), `Expected built-in <button> hover, got: ${btnText}`);

      // Event attribute `onClick` hover
      const ocPos = posOf(withComponentText, "onClick=");
      const ocHover = await client.request("textDocument/hover", {
        textDocument: { uri: twAppUri },
        position: { line: ocPos.line, character: ocPos.character + 2 }
      });
      const ocText = typeof ocHover?.contents === "string" ? ocHover.contents : ocHover?.contents?.value ?? "";
      assert.ok(ocText.includes("onClick"), `Expected onClick event hover, got: ${ocText}`);

      // Signature help inside `<MyCard title="Parity Card">`
      const cardPos = posOf(withComponentText, 'title="Parity Card"');
      const sigHelp = await client.request("textDocument/signatureHelp", {
        textDocument: { uri: twAppUri },
        position: { line: cardPos.line, character: cardPos.character + 2 }
      });
      assert.ok(
        sigHelp && Array.isArray(sigHelp.signatures) && sigHelp.signatures.length > 0,
        `Expected signatureHelp inside <MyCard ...>, got: ${JSON.stringify(sigHelp)}`
      );
      assert.ok(
        sigHelp.signatures[0].label.includes("MyCard"),
        `Expected MyCard signature label, got: ${sigHelp.signatures[0].label}`
      );

      // Virtual Lean inspection endpoint
      const inspected = await client.request("lakeport/inspectDocument", {
        textDocument: { uri: twAppUri }
      });
      assert.ok(inspected && inspected.leanText.includes("button") && inspected.leanText.includes("MyCard"));
      assert.ok(inspected.spanCount > 50 && inspected.elementCount > 5 && inspected.leanAvailable === true);
    });

    // 13. Hard automated parity check: CLI `--dump-tsx-schema` == `lp-tsx-schema.json` == `lpTsxSchema.json` == `LpTsx.lean`
    await step("hard schema parity: lakeport --dump-tsx-schema == lp-tsx-schema.json == lpTsxSchema.json == LpTsx.lean", async () => {
      const canonicalPath = path.join(repoRoot, "packages/lakeport-cli/lp-tsx-schema.json");
      const lspSchemaPath = path.join(lspRoot, "src/lpTsxSchema.json");
      const lpTsxLeanPath = path.join(repoRoot, "packages/lakeport-cli/src/LakeportCli/LpTsx.lean");

      assert.ok(fs.existsSync(canonicalPath), `Missing canonical schema at ${canonicalPath}`);
      assert.ok(fs.existsSync(lspSchemaPath), `Missing LSP synced schema at ${lspSchemaPath}`);
      assert.ok(fs.existsSync(lpTsxLeanPath), `Missing LpTsx.lean at ${lpTsxLeanPath}`);

      const canonicalSchema = JSON.parse(fs.readFileSync(canonicalPath, "utf8"));
      const lspSchema = JSON.parse(fs.readFileSync(lspSchemaPath, "utf8"));
      assert.deepEqual(
        lspSchema,
        canonicalSchema,
        "tools/lakeport-lsp/src/lpTsxSchema.json drifted from packages/lakeport-cli/lp-tsx-schema.json"
      );

      if (fs.existsSync(cliBin)) {
        const dumpedRaw = execFileSync(cliBin, ["--dump-tsx-schema"], {
          cwd: repoRoot,
          encoding: "utf8"
        });
        const dumpedSchema = JSON.parse(dumpedRaw);
        assert.deepEqual(
          dumpedSchema,
          canonicalSchema,
          "`lakeport --dump-tsx-schema` output drifted from packages/lakeport-cli/lp-tsx-schema.json"
        );
      } else {
        throw new Error(`Built lakeport CLI binary not found at ${cliBin}; cannot verify live --dump-tsx-schema parity`);
      }

      // Also parse LpTsx.lean directly so source-level drift is impossible to slip past
      const leanSrc = fs.readFileSync(lpTsxLeanPath, "utf8");
      const parseStringArray = (defName) => {
        const re = new RegExp(`def\\s+${defName}\\s*:[\\s\\S]*?:=[\\s\\S]*?#\\[([\\s\\S]*?)\\]`);
        const m = re.exec(leanSrc);
        assert.ok(m, `Could not parse 'def ${defName}' from LpTsx.lean`);
        return [...m[1].matchAll(/"([^"]+)"/g)].map((x) => x[1]);
      };
      const parsePairArray = (defName) => {
        const re = new RegExp(`def\\s+${defName}\\s*:[\\s\\S]*?:=[\\s\\S]*?#\\[([\\s\\S]*?)\\]`);
        const m = re.exec(leanSrc);
        assert.ok(m, `Could not parse 'def ${defName}' from LpTsx.lean`);
        return [...m[1].matchAll(/\("([^"]+)",\s*"([^"]+)"\)/g)].map((x) => [x[1], x[2]]);
      };

      assert.deepEqual(canonicalSchema.containerTags, parseStringArray("containerTags"));
      assert.deepEqual(canonicalSchema.elementEventAttrs, parsePairArray("elementEventAttrs"));
      assert.deepEqual(canonicalSchema.a11yAttrs, parseStringArray("a11yAttrs"));
      assert.deepEqual(canonicalSchema.tagAttrs.input, parseStringArray("inputAttrs"));
      assert.deepEqual(canonicalSchema.tagAttrs.a, parseStringArray("linkAttrs"));
      assert.deepEqual(canonicalSchema.tagAttrs.select, parseStringArray("selectAttrs"));
      assert.deepEqual(canonicalSchema.tagAttrs.option, parseStringArray("optionAttrs"));
      assert.deepEqual(canonicalSchema.tagAttrs.optgroup, parseStringArray("optgroupAttrs"));
      assert.deepEqual(canonicalSchema.tagAttrs.label, parseStringArray("labelAttrs"));
      assert.deepEqual(canonicalSchema.tagAttrs.form, parseStringArray("formAttrs"));
      assert.deepEqual(canonicalSchema.tagAttrs.dialog, parseStringArray("dialogAttrs"));
      assert.deepEqual(canonicalSchema.tagAttrs.img, parseStringArray("imgAttrs"));
      assert.deepEqual(canonicalSchema.tagAttrs["native-view"], parseStringArray("nativeViewAttrs"));
      assert.deepEqual(canonicalSchema.svg.shapeTags, parseStringArray("svgShapeTags"));
      assert.deepEqual(canonicalSchema.svg.containerTags, parseStringArray("svgContainerTags"));
    });

    // 14. Extended HTML5 / A11Y / Fragment / SVG lowering & schema-driven completions parity
    await step("extended HTML5/A11Y/fragment/SVG lowering and schema-driven completions have zero precheck errors", async () => {
      const parityUri = pathToFileURL(path.join(repoRoot, "examples/tailwind-parity/src/__parity_virtual__.lp")).toString();
      const parityText = [
        "import LakeportStyle",
        "def parityView (ok : Bool) (email roleVal : String) (fld : Unit) (go onSub onChg onCls : Unit) :=",
        "  <>",
        '    <article role="region" tabIndex={0} aria-label="Account">',
        "      <h4>Heading 4</h4>",
        "      <h5>Heading 5</h5>",
        "      <h6>Heading 6</h6>",
        "      <code>let x := 1</code>",
        "      <pre>preformatted</pre>",
        "      <hr/>",
        '      <a href="/settings" target="_blank" rel="noopener" aria-current="page" onClick={go}>Settings</a>',
        '      <form noValidate valid={ok} onSubmit={onSub}>',
        "        <fieldset>",
        "          <legend>Credentials</legend>",
        '          <label htmlFor="email-in">Email</label>',
        '          <input id="email-in" type="email" value={email} field={fld} required readOnly autoComplete="email" name="email" form="f1" aria-describedby="hint" onChange={onChg}/>',
        '          <input type="checkbox" aria-label="Agree" checked={ok} indeterminate={false} onChange={onChg}/>',
        '          <select value={roleVal} name="role" required onChange={onChg}>',
        '            <optgroup label="Team">',
        '              <option value="viewer">Viewer</option>',
        '              <option value="editor" selected>Editor</option>',
        "            </optgroup>",
        "          </select>",
        "        </fieldset>",
        "      </form>",
        "      <ul><li>One</li></ul>",
        "      <ol><li>First</li></ol>",
        "      <table><thead><tr><th>K</th></tr></thead><tbody><tr><td>V</td></tr></tbody><tfoot><tr><td>End</td></tr></tfoot></table>",
        '      <dialog open modal aria-modal="true" aria-live="polite" aria-expanded={ok} aria-checked="mixed" aria-pressed="true" aria-controls="panel-1" onClose={onCls}>Hi</dialog>',
        '      <img src="/logo.png" alt="Logo" fit="cover" loading="lazy" decoding="async"/>',
        '      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor"><path d="M2 2L22 22"/><circle cx="12" cy="12" r="4"/></svg>',
        "    </article>",
        "  </>",
        ""
      ].join("\n");

      client.notify("textDocument/didOpen", {
        textDocument: { uri: parityUri, languageId: "lakeport", version: 1, text: parityText }
      });

      const inspected = await client.request("lakeport/inspectDocument", {
        textDocument: { uri: parityUri }
      });
      const diags = client.diagnostics.get(parityUri) ?? [];
      const precheckErrs = diags.filter((d) => d.source === "lakeport-lp" && (d.severity ?? 1) === 1);
      assert.equal(precheckErrs.length, 0, `Unexpected lakeport-lp precheck errors: ${JSON.stringify(precheckErrs)}`);

      for (const expected of [
        "LakeportStyle.fragment",
        "ViewApi.ContainerTag.article",
        "ViewApi.ContainerTag.h4",
        "ViewApi.ContainerTag.table",
        "content := .hr",
        "content := (.link",
        "content := (.form",
        "content := (.label",
        "content := (.select",
        "content := (.optgroup",
        "content := (.option",
        "content := (.dialog",
        "a11y := {",
        "role := some .region",
        "ariaCurrent := some .page",
        "ariaLive := some .polite",
        "ariaChecked := some .mixed",
        "ariaPressed := some .true",
        "⟨.change,",
        "⟨.submit,",
        "⟨.close,"
      ]) {
        assert.ok(
          inspected.leanText.includes(expected),
          `Expected lowered virtual Lean to contain '${expected}', got:\n${inspected.leanText}`
        );
      }

      // Check schema-driven attribute completions on <a>, <form>, <dialog>, and ARIA attrs on <div>
      const compText = [
        "import LakeportStyle",
        "def c :=",
        "  <div>",
        "    <a  href=\"/x\">x</a>",
        "    <form >x</form>",
        "    <dialog >x</dialog>",
        '    <div aria->x</div>',
        '    <input type="" value="a" field={}/>',
        '    <a href="/x" target="">x</a>',
        '    <div role="">x</div>',
        "  </div>",
        ""
      ].join("\n");
      client.notify("textDocument/didChange", {
        textDocument: { uri: parityUri, version: 2 },
        contentChanges: [{ text: compText }]
      });

      const checkCompletions = async (needle, offset, expectedLabels) => {
        const p = posOf(compText, needle);
        const res = await client.request("textDocument/completion", {
          textDocument: { uri: parityUri },
          position: { line: p.line, character: p.character + offset }
        });
        const labels = (res?.items ?? []).map((i) => i.label);
        for (const want of expectedLabels) {
          assert.ok(
            labels.includes(want),
            `Expected '${want}' in completions at '${needle}' (+${offset}), got: ${labels.slice(0, 20)}`
          );
        }
      };

      await checkCompletions('<a  href=', 3, ["href", "target", "rel"]);
      await checkCompletions("<form >", 6, ["noValidate", "valid", "onSubmit"]);
      await checkCompletions("<dialog >", 8, ["open", "modal", "onClose"]);
      await checkCompletions("<div aria->", 10, ["aria-expanded", "aria-live", "aria-current"]);
      await checkCompletions('type=""', 6, ["email", "checkbox", "range"]);
      await checkCompletions('target=""', 8, ["_blank", "_self"]);
      await checkCompletions('role=""', 6, ["dialog", "region", "navigation"]);

      client.notify("textDocument/didClose", { textDocument: { uri: parityUri } });
    });

    console.log(`\nALL ${passed} LSP PROTOCOL TESTS PASSED!`);
  } finally {
    await client.close();
  }
}

main().catch((err) => {
  console.error("\nTEST SUITE FAILED:", err);
  process.exit(1);
});
