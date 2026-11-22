import { ChildProcessWithoutNullStreams, spawn } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { RpcConnection } from "./jsonrpc";
import { compileLp } from "./lpCompiler";
import { SourceMapper } from "./sourceMap";
import { Diagnostic, Position, Range } from "./types";

export interface LeanToolchainInfo {
  leanBin: string;
  lakeBin?: string;
  leanLibDir?: string;
  oleanBaseSource?: string;
  repoRoot?: string;
}

export interface ProjectContext {
  projectRoot: string;
  srcDir: string;
  genDir: string;
  oleanDirs: string[];
  srcPaths: string[];
  hasLakeportSection: boolean;
  hasLakeManifest: boolean;
  toolchain: LeanToolchainInfo | null;
}

export interface ShadowDocEntry {
  lpUri: string;
  lpPath: string;
  shadowUri: string;
  shadowPath: string;
  version: number;
  mapper: SourceMapper;
  leanDiagnostics: Diagnostic[];
}

export function getCacheRoot(): string {
  const fromEnv = process.env.LAKEPORT_LSP_CACHE_DIR?.trim();
  const base = fromEnv && fromEnv.length > 0
    ? fromEnv
    : path.join(process.env.XDG_CACHE_HOME || path.join(os.homedir(), ".cache"), "lakeport", "tasks", "lsp-ide");
  if (base.startsWith("/dev/shm")) {
    throw new Error(`lakeport-lsp cache dir (${base}) must be disk-backed, never /dev/shm`);
  }
  fs.mkdirSync(base, { recursive: true });
  return base;
}

function findUp(startDir: string, predicate: (dir: string) => boolean): string | null {
  let cur = path.resolve(startDir);
  while (true) {
    if (predicate(cur)) return cur;
    const parent = path.dirname(cur);
    if (parent === cur) return null;
    cur = parent;
  }
}

function whichBinary(name: string): string | null {
  const pathEnv = process.env.PATH || "";
  for (const dir of pathEnv.split(path.delimiter)) {
    if (!dir) continue;
    const full = path.join(dir, name);
    try {
      fs.accessSync(full, fs.constants.X_OK);
      return full;
    } catch {
      // continue
    }
  }
  return null;
}

export function discoverToolchain(startDir: string): LeanToolchainInfo | null {
  const repoRoot = findUp(startDir, (d) =>
    fs.existsSync(path.join(d, ".lakeport", "toolchain.json")) ||
    fs.existsSync(path.join(d, "packages", "lakeport-style"))
  ) ?? undefined;

  let tcDir = process.env.LAKEPORT_LEAN_TC?.trim() || undefined;
  let oleanBaseSource = process.env.LAKEPORT_OLEAN_BASE_SOURCE?.trim() || undefined;

  if (repoRoot) {
    let tcJsonPath = process.env.LAKEPORT_TOOLCHAIN_CONFIG?.trim()
      || path.join(repoRoot, ".lakeport", "toolchain.json");
    if (!fs.existsSync(tcJsonPath)) {
      const dotGit = path.join(repoRoot, ".git");
      try {
        if (fs.existsSync(dotGit) && fs.statSync(dotGit).isFile()) {
          const content = fs.readFileSync(dotGit, "utf8");
          const m = /^gitdir:\s*(.+)$/m.exec(content);
          if (m) {
            const gitDir = path.resolve(repoRoot, m[1].trim());
            const commonDirFile = path.join(gitDir, "commondir");
            const commonGitDir = fs.existsSync(commonDirFile)
              ? path.resolve(gitDir, fs.readFileSync(commonDirFile, "utf8").trim())
              : path.resolve(gitDir, "..", "..");
            const commonRoot = path.resolve(commonGitDir, "..");
            const fallbackJson = path.join(commonRoot, ".lakeport", "toolchain.json");
            if (fs.existsSync(fallbackJson)) {
              tcJsonPath = fallbackJson;
            }
          }
        }
      } catch {
        // ignore worktree lookup failures
      }
    }
    if (fs.existsSync(tcJsonPath)) {
      try {
        const parsed = JSON.parse(fs.readFileSync(tcJsonPath, "utf8")) as Record<string, unknown>;
        if (!tcDir && typeof parsed.leanTcDir === "string") tcDir = parsed.leanTcDir;
        if (!oleanBaseSource && typeof parsed.oleanBaseSource === "string") oleanBaseSource = parsed.oleanBaseSource;
      } catch {
        // ignore malformed toolchain.json
      }
    }
  }

  if (tcDir) {
    const leanBin = path.join(tcDir, "bin", "lean");
    const lakeBin = path.join(tcDir, "bin", "lake");
    const leanLibDir = path.join(tcDir, "lib", "lean");
    if (fs.existsSync(leanBin)) {
      return {
        leanBin,
        lakeBin: fs.existsSync(lakeBin) ? lakeBin : undefined,
        leanLibDir: fs.existsSync(leanLibDir) ? leanLibDir : undefined,
        oleanBaseSource: oleanBaseSource && fs.existsSync(oleanBaseSource) ? oleanBaseSource : undefined,
        repoRoot
      };
    }
  }

  const leanOnPath = whichBinary("lean");
  const lakeOnPath = whichBinary("lake") ?? undefined;
  if (leanOnPath) {
    const guessLib = path.resolve(path.dirname(leanOnPath), "..", "lib", "lean");
    return {
      leanBin: leanOnPath,
      lakeBin: lakeOnPath,
      leanLibDir: fs.existsSync(guessLib) ? guessLib : undefined,
      oleanBaseSource: oleanBaseSource && fs.existsSync(oleanBaseSource) ? oleanBaseSource : undefined,
      repoRoot
    };
  }

  return null;
}

export function discoverProjectContext(filePath: string): ProjectContext {
  const startDir = fs.existsSync(filePath) && fs.statSync(filePath).isDirectory()
    ? filePath
    : path.dirname(filePath);

  const projectRoot = findUp(startDir, (d) =>
    fs.existsSync(path.join(d, "lakefile.toml")) || fs.existsSync(path.join(d, "lakefile.lean"))
  ) ?? startDir;

  let srcDir = path.join(projectRoot, "src");
  let hasLakeportSection = false;
  const lakefileToml = path.join(projectRoot, "lakefile.toml");
  if (fs.existsSync(lakefileToml)) {
    try {
      const raw = fs.readFileSync(lakefileToml, "utf8");
      hasLakeportSection = /\[lakeport\b/.test(raw);
      const srcM = /^\s*srcDir\s*=\s*"([^"]+)"/m.exec(raw);
      if (srcM) srcDir = path.resolve(projectRoot, srcM[1]);
    } catch {
      // ignore
    }
  }
  if (!fs.existsSync(srcDir)) srcDir = projectRoot;

  const genDir = path.join(projectRoot, ".lakeport", "gen");
  const toolchain = discoverToolchain(projectRoot);

  const oleanDirs: string[] = [];
  for (const cand of [
    path.join(projectRoot, ".lakeport", "build", "web", "olean"),
    path.join(projectRoot, ".lakeport", "build", "linux", "olean"),
    path.join(projectRoot, ".lakeport", "build", "macos", "olean"),
    path.join(projectRoot, ".lake", "build", "lib", "lean")
  ]) {
    if (fs.existsSync(cand)) oleanDirs.push(cand);
  }
  if (toolchain?.oleanBaseSource) oleanDirs.push(toolchain.oleanBaseSource);
  if (toolchain?.leanLibDir) oleanDirs.push(toolchain.leanLibDir);

  const srcPaths: string[] = [];
  for (const cand of [genDir, srcDir]) {
    if (fs.existsSync(cand)) srcPaths.push(cand);
  }
  if (toolchain?.repoRoot) {
    for (const pkg of [
      "lakeport-style", "lakeport-router", "lakeport-effects",
      "lakeport-json", "lakeport-xml", "lakeport-signals", "lakeport-core"
    ]) {
      const p = path.join(toolchain.repoRoot, "packages", pkg);
      if (fs.existsSync(p)) srcPaths.push(p);
    }
  }

  return {
    projectRoot,
    srcDir,
    genDir,
    oleanDirs,
    srcPaths,
    hasLakeportSection,
    hasLakeManifest: fs.existsSync(path.join(projectRoot, "lake-manifest.json")),
    toolchain
  };
}

// ============================================================================
// Managed Lean 4 Language Server Proxy (per Lakeport project root)
// ============================================================================

export class LeanServerProxy {
  public readonly ctx: ProjectContext;
  private readonly shadowDir: string;
  private readonly tmpDir: string;
  private readonly serverMode: "auto" | "lean" | "lake";
  private proc: ChildProcessWithoutNullStreams | null = null;
  private conn: RpcConnection | null = null;
  private readyPromise: Promise<boolean> | null = null;
  private initialized = false;
  private readonly docsByLpUri = new Map<string, ShadowDocEntry>();
  private readonly lpUriByShadowUri = new Map<string, string>();
  private readonly genFileMapperCache = new Map<string, { lpUri: string; mapper: SourceMapper }>();
  private readonly onDiagnostics: (lpUri: string, diags: Diagnostic[]) => void;
  private readonly log: (msg: string) => void;

  constructor(
    ctx: ProjectContext,
    opts: {
      serverMode?: "auto" | "lean" | "lake";
      onDiagnostics: (lpUri: string, diags: Diagnostic[]) => void;
      log?: (msg: string) => void;
    }
  ) {
    this.ctx = ctx;
    this.serverMode = opts.serverMode ?? "auto";
    this.onDiagnostics = opts.onDiagnostics;
    this.log = opts.log ?? (() => {});

    const cacheRoot = getCacheRoot();
    const projHash = crypto.createHash("sha256").update(ctx.projectRoot).digest("hex").slice(0, 12);
    this.shadowDir = path.join(cacheRoot, "shadow", projHash);
    this.tmpDir = path.join(cacheRoot, "tmp");
    fs.mkdirSync(this.shadowDir, { recursive: true });
    fs.mkdirSync(this.tmpDir, { recursive: true });
  }

  public isAvailable(): boolean {
    return this.ctx.toolchain !== null;
  }

  public async ensureStarted(): Promise<boolean> {
    if (this.initialized && this.proc && !this.proc.killed) return true;
    if (this.readyPromise) return this.readyPromise;
    this.readyPromise = this.startInternal();
    const ok = await this.readyPromise;
    if (!ok) this.readyPromise = null;
    return ok;
  }

  private async startInternal(): Promise<boolean> {
    const tc = this.ctx.toolchain;
    if (!tc) {
      this.log(`Lean toolchain not found for ${this.ctx.projectRoot}; running in .lp-only mode.`);
      return false;
    }

    const useLakeServe =
      this.serverMode === "lake" ||
      (this.serverMode === "auto" && !this.ctx.hasLakeportSection && this.ctx.hasLakeManifest && Boolean(tc.lakeBin));

    const cmd = useLakeServe && tc.lakeBin ? tc.lakeBin : tc.leanBin;
    const args = useLakeServe && tc.lakeBin ? ["serve"] : ["--server"];
    // Run in disk-backed shadowDir for `lean --server` so Lean never writes stray `lake-manifest.json`
    // into the user's Lakeport project checkout.
    const cwd = useLakeServe ? this.ctx.projectRoot : this.shadowDir;

    const env: NodeJS.ProcessEnv = {
      ...process.env,
      TMPDIR: this.tmpDir,
      TEMP: this.tmpDir,
      TMP: this.tmpDir,
      LEAN_PATH: this.ctx.oleanDirs.join(path.delimiter),
      LEAN_SRC_PATH: this.ctx.srcPaths.join(path.delimiter)
    };
    delete env.LEAN_SYSROOT;

    this.log(`Starting Lean LSP: ${cmd} ${args.join(" ")} (cwd=${cwd})`);
    try {
      this.proc = spawn(cmd, args, { cwd, env, stdio: ["pipe", "pipe", "pipe"] });
    } catch (err) {
      this.log(`Failed to spawn Lean LSP: ${err}`);
      return false;
    }

    this.proc.stderr.on("data", (chunk: Buffer) => {
      const s = chunk.toString("utf8").trim();
      if (s) this.log(`[lean-lsp stderr] ${s}`);
    });

    this.proc.on("exit", (code, sig) => {
      this.log(`Lean LSP exited (code=${code}, sig=${sig})`);
      this.initialized = false;
      this.readyPromise = null;
      this.proc = null;
    });

    this.conn = new RpcConnection(this.proc.stdout, this.proc.stdin, {
      onError: (err) => this.log(`[lean-lsp rpc error] ${err.message}`)
    });

    // Respond gracefully to Lean server-to-client requests so Lean never blocks
    this.conn.onUnhandledRequest(async (method) => {
      if (method === "workspace/configuration") return [{}];
      return null;
    });

    this.conn.onNotification("textDocument/publishDiagnostics", (params) => {
      const p = params as { uri?: string; diagnostics?: Diagnostic[] };
      if (!p?.uri || !Array.isArray(p.diagnostics)) return;
      const lpUri = this.lpUriByShadowUri.get(p.uri);
      if (!lpUri) return;
      const entry = this.docsByLpUri.get(lpUri);
      if (!entry) return;

      const mapped = p.diagnostics
        .filter((d) => !isNoiseLakeInfo(d))
        .map((d) => entry.mapper.mapLeanDiagnostic(d));

      entry.leanDiagnostics = mapped;
      this.onDiagnostics(lpUri, mergeDiagnostics(entry.mapper.compiled.precheckDiagnostics, mapped));
    });

    this.conn.listen();

    try {
      await this.conn.sendRequest(
        "initialize",
        {
          processId: process.pid,
          rootUri: pathToFileURL(cwd).toString(),
          capabilities: {
            textDocument: {
              hover: { contentFormat: ["markdown", "plaintext"] },
              definition: { linkSupport: true },
              completion: { completionItem: { snippetSupport: true } },
              signatureHelp: { signatureInformation: { documentationFormat: ["markdown", "plaintext"] } },
              publishDiagnostics: { relatedInformation: true }
            }
          }
        },
        15_000
      );
      this.conn.sendNotification("initialized", {});
      this.initialized = true;
      return true;
    } catch (err) {
      this.log(`Lean LSP initialize failed: ${err}`);
      this.dispose();
      return false;
    }
  }

  public getShadowPathForLp(lpPath: string): string {
    const rel = path.relative(this.ctx.srcDir, lpPath);
    const safeRel = rel.startsWith("..") || path.isAbsolute(rel)
      ? path.basename(lpPath)
      : rel;
    const leanRel = safeRel.replace(/\.lp$/i, ".lean");
    const full = path.join(this.shadowDir, leanRel);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    return full;
  }

  public async syncOpen(lpUri: string, lpPath: string, version: number, mapper: SourceMapper): Promise<ShadowDocEntry> {
    const shadowPath = this.getShadowPathForLp(lpPath);
    const shadowUri = pathToFileURL(shadowPath).toString();
    const entry: ShadowDocEntry = {
      lpUri,
      lpPath,
      shadowUri,
      shadowPath,
      version,
      mapper,
      leanDiagnostics: []
    };
    this.docsByLpUri.set(lpUri, entry);
    this.lpUriByShadowUri.set(shadowUri, lpUri);

    // Emit precheck diagnostics immediately while Lean elaborates
    this.onDiagnostics(lpUri, mapper.compiled.precheckDiagnostics);

    const ok = await this.ensureStarted();
    if (ok && this.conn) {
      this.conn.sendNotification("textDocument/didOpen", {
        textDocument: {
          uri: shadowUri,
          languageId: "lean4",
          version,
          text: mapper.compiled.leanText
        }
      });
    }
    return entry;
  }

  public async syncChange(lpUri: string, version: number, mapper: SourceMapper): Promise<ShadowDocEntry | null> {
    const entry = this.docsByLpUri.get(lpUri);
    if (!entry) return null;
    entry.version = version;
    entry.mapper = mapper;

    this.onDiagnostics(lpUri, mergeDiagnostics(mapper.compiled.precheckDiagnostics, entry.leanDiagnostics));

    const ok = await this.ensureStarted();
    if (ok && this.conn) {
      this.conn.sendNotification("textDocument/didChange", {
        textDocument: { uri: entry.shadowUri, version },
        contentChanges: [{ text: mapper.compiled.leanText }]
      });
    }
    return entry;
  }

  public syncSave(lpUri: string): void {
    const entry = this.docsByLpUri.get(lpUri);
    if (!entry || !this.initialized || !this.conn) return;
    this.conn.sendNotification("textDocument/didSave", {
      textDocument: { uri: entry.shadowUri },
      text: entry.mapper.compiled.leanText
    });
  }

  public syncClose(lpUri: string): void {
    const entry = this.docsByLpUri.get(lpUri);
    if (!entry) return;
    this.docsByLpUri.delete(lpUri);
    this.lpUriByShadowUri.delete(entry.shadowUri);
    if (this.initialized && this.conn) {
      this.conn.sendNotification("textDocument/didClose", {
        textDocument: { uri: entry.shadowUri }
      });
    }
  }

  public getEntry(lpUri: string): ShadowDocEntry | undefined {
    return this.docsByLpUri.get(lpUri);
  }

  /**
   * Resolve a Lean URI (either another shadow `.lean` or a `.lakeport/gen/.../*.lean` file)
   * back to its real `.lp` URI + SourceMapper!
   */
  public resolveGeneratedUri(uri: string): { lpUri: string; mapper: SourceMapper } | null {
    const openLpUri = this.lpUriByShadowUri.get(uri);
    if (openLpUri) {
      const e = this.docsByLpUri.get(openLpUri);
      if (e) return { lpUri: openLpUri, mapper: e.mapper };
    }
    if (!uri.startsWith("file://")) return null;
    const fsPath = fileURLToPath(uri);

    // Check if `fsPath` is inside `<projectRoot>/.lakeport/gen/`
    const genDirNorm = path.resolve(this.ctx.genDir) + path.sep;
    if (path.resolve(fsPath).startsWith(genDirNorm) && fsPath.endsWith(".lean")) {
      const rel = path.relative(this.ctx.genDir, fsPath).replace(/\.lean$/, ".lp");
      const candidateLp = path.join(this.ctx.srcDir, rel);
      if (fs.existsSync(candidateLp)) {
        const candUri = pathToFileURL(candidateLp).toString();
        const open = this.docsByLpUri.get(candUri);
        if (open) return { lpUri: candUri, mapper: open.mapper };
        const cached = this.genFileMapperCache.get(candUri);
        if (cached) return cached;
        try {
          const text = fs.readFileSync(candidateLp, "utf8");
          const compiled = compileLp(text, candidateLp);
          const resolved = { lpUri: candUri, mapper: new SourceMapper(compiled) };
          this.genFileMapperCache.set(candUri, resolved);
          return resolved;
        } catch {
          return null;
        }
      }
    }
    return null;
  }

  public async sendLeanRequest<T = unknown>(method: string, params: unknown, timeoutMs = 10_000): Promise<T | null> {
    const ok = await this.ensureStarted();
    if (!ok || !this.conn) return null;
    try {
      return await this.conn.sendRequest<T>(method, params, timeoutMs);
    } catch (err) {
      this.log(`Lean request '${method}' failed: ${err}`);
      return null;
    }
  }

  public async waitForFileElaboration(lpUri: string, maxWaitMs = 4_000): Promise<void> {
    const entry = this.docsByLpUri.get(lpUri);
    if (!entry || !this.initialized || !this.conn) return;
    try {
      await this.conn.sendRequest("$/lean/waitForDiagnostics", {
        uri: entry.shadowUri,
        version: entry.version
      }, maxWaitMs);
    } catch {
      // Older/custom Lean versions may not support waitForDiagnostics; ignore gracefully
    }
  }

  public dispose(): void {
    this.initialized = false;
    this.readyPromise = null;
    if (this.conn) {
      try {
        this.conn.sendNotification("exit");
      } catch {
        // ignore
      }
      this.conn.dispose();
      this.conn = null;
    }
    if (this.proc && !this.proc.killed) {
      try {
        this.proc.kill("SIGTERM");
      } catch {
        // ignore
      }
      this.proc = null;
    }
  }
}

function isNoiseLakeInfo(d: Diagnostic): boolean {
  if (d.severity !== 3) return false;
  return d.message.includes("no previous manifest, creating one from scratch")
    || d.message.includes("toolchain not updated; no toolchain information found");
}

function mergeDiagnostics(precheck: Diagnostic[], lean: Diagnostic[]): Diagnostic[] {
  const out: Diagnostic[] = [...precheck];
  for (const ld of lean) {
    const dup = precheck.some(
      (pd) =>
        pd.range.start.line === ld.range.start.line &&
        pd.range.start.character === ld.range.start.character &&
        pd.message === ld.message
    );
    if (!dup) out.push(ld);
  }
  return out;
}

export function rangeContainsPosSimple(r: Range, p: Position): boolean {
  if (p.line < r.start.line || p.line > r.end.line) return false;
  if (p.line === r.start.line && p.character < r.start.character) return false;
  if (p.line === r.end.line && p.character > r.end.character) return false;
  return true;
}
