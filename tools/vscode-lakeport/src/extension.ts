import * as fs from "node:fs";
import * as path from "node:path";
import * as vscode from "vscode";
import {
  LanguageClient,
  LanguageClientOptions,
  ServerOptions,
  State,
  TransportKind
} from "vscode-languageclient/node";

const VIRTUAL_SCHEME = "lakeport-virtual";

const VOID_HTML_TAGS = new Set([
  "area",
  "base",
  "br",
  "col",
  "embed",
  "hr",
  "img",
  "input",
  "link",
  "meta",
  "param",
  "source",
  "track",
  "wbr"
]);

interface InspectDocumentResult {
  lpPath: string;
  leanText: string;
  spanCount: number;
  elementCount: number;
  classTokenCount: number;
  leanAvailable: boolean;
}

let client: LanguageClient | undefined;
let statusBarItem: vscode.StatusBarItem | undefined;
let devTerminal: vscode.Terminal | undefined;
let outputChannel: vscode.OutputChannel | undefined;
const virtualDocs = new Map<string, string>();
const virtualDocEmitter = new vscode.EventEmitter<vscode.Uri>();

// ============================================================================
// Activation / Deactivation
// ============================================================================

export async function activate(context: vscode.ExtensionContext): Promise<void> {
  outputChannel = vscode.window.createOutputChannel("Lakeport");
  context.subscriptions.push(outputChannel);

  statusBarItem = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Right, 100);
  statusBarItem.command = "lakeport.showVirtualLean";
  setStatusBar("starting");
  statusBarItem.show();
  context.subscriptions.push(statusBarItem);

  // Virtual Lean projection document provider
  context.subscriptions.push(
    vscode.workspace.registerTextDocumentContentProvider(VIRTUAL_SCHEME, {
      onDidChange: virtualDocEmitter.event,
      provideTextDocumentContent(uri: vscode.Uri): string {
        return virtualDocs.get(uri.toString()) ?? "-- Open a .lp file and run 'Lakeport: Show Virtual Lean Projection'";
      }
    })
  );

  // Start lakeport-lsp language client
  await startLanguageClient(context);

  // Register MCP Server Definition Provider (VS Code 1.99+ / Cursor)
  registerMcpProvider(context);

  // Register Activity Bar workspace view
  const treeProvider = new LakeportWorkspaceProvider();
  context.subscriptions.push(
    vscode.window.registerTreeDataProvider("lakeport.projectView", treeProvider)
  );
  const lpWatcher = vscode.workspace.createFileSystemWatcher("**/*.lp");
  lpWatcher.onDidCreate(() => treeProvider.refresh());
  lpWatcher.onDidDelete(() => treeProvider.refresh());
  context.subscriptions.push(lpWatcher);

  // Register Lakeport TaskProvider
  context.subscriptions.push(
    vscode.tasks.registerTaskProvider("lakeport", new LakeportTaskProvider())
  );

  // Smart auto-closing tags on typing `>`
  context.subscriptions.push(
    vscode.workspace.onDidChangeTextDocument((event) => {
      void handleAutoCloseTag(event);
    })
  );

  // Refresh virtual Lean projection when saving a .lp file if open
  context.subscriptions.push(
    vscode.workspace.onDidSaveTextDocument((doc) => {
      if (doc.languageId === "lakeport") {
        void refreshVirtualLeanIfOpen(doc);
      }
    })
  );

  // Commands
  context.subscriptions.push(
    vscode.commands.registerCommand("lakeport.devServer", () => runDevServer()),
    vscode.commands.registerCommand("lakeport.build", () => runCliInTerminal(["build"])),
    vscode.commands.registerCommand("lakeport.check", () => runCliInTerminal(["check"])),
    vscode.commands.registerCommand("lakeport.restartServer", () => restartLanguageClient(context)),
    vscode.commands.registerCommand("lakeport.openPreview", () => openPreview()),
    vscode.commands.registerCommand("lakeport.configureMcp", () => configureMcpFile()),
    vscode.commands.registerCommand("lakeport.showVirtualLean", () => showVirtualLeanProjection())
  );
}

export async function deactivate(): Promise<void> {
  if (client) {
    const c = client;
    client = undefined;
    await c.stop();
  }
}

// ============================================================================
// Language Server Lifecycle
// ============================================================================

function resolveServerEntry(context: vscode.ExtensionContext): { command?: string; module?: string; args: string[] } {
  const cfg = vscode.workspace.getConfiguration("lakeport");
  const customPath = (cfg.get<string>("lsp.path") || "").trim();

  if (customPath) {
    if (customPath.endsWith(".js") || customPath.endsWith(".cjs") || customPath.endsWith(".mjs")) {
      return { module: customPath, args: [] };
    }
    return { command: customPath, args: [] };
  }

  // 1. Bundled server inside extension (`server/lakeport-lsp.cjs`)
  const bundled = path.join(context.extensionPath, "server", "lakeport-lsp.cjs");
  if (fs.existsSync(bundled)) {
    return { module: bundled, args: [] };
  }

  // 2. Monorepo sibling fallback (`tools/lakeport-lsp/dist/lakeport-lsp.cjs`)
  const sibling = path.resolve(context.extensionPath, "..", "lakeport-lsp", "dist", "lakeport-lsp.cjs");
  if (fs.existsSync(sibling)) {
    return { module: sibling, args: [] };
  }

  // 3. Fallback to `lakeport-lsp` on PATH
  return { command: "lakeport-lsp", args: [] };
}

async function startLanguageClient(context: vscode.ExtensionContext): Promise<void> {
  const cfg = vscode.workspace.getConfiguration("lakeport");
  const leanServerMode = cfg.get<string>("lsp.leanServerMode", "auto");
  const enableTailwind = cfg.get<boolean>("tailwind.enable", true);

  const entry = resolveServerEntry(context);
  const env: NodeJS.ProcessEnv = {
    ...process.env,
    LAKEPORT_LEAN_SERVER_MODE: leanServerMode
  };

  let serverOptions: ServerOptions;
  if (entry.module) {
    serverOptions = {
      run: {
        module: entry.module,
        transport: TransportKind.stdio,
        options: { env }
      },
      debug: {
        module: entry.module,
        transport: TransportKind.stdio,
        options: { env: { ...env, LAKEPORT_LSP_DEBUG: "1" } }
      }
    };
  } else {
    serverOptions = {
      run: {
        command: entry.command!,
        args: entry.args,
        options: { env }
      },
      debug: {
        command: entry.command!,
        args: entry.args,
        options: { env: { ...env, LAKEPORT_LSP_DEBUG: "1" } }
      }
    };
  }

  const clientOptions: LanguageClientOptions = {
    documentSelector: [{ scheme: "file", language: "lakeport" }],
    outputChannel,
    synchronize: {
      configurationSection: "lakeport",
      fileEvents: [
        vscode.workspace.createFileSystemWatcher("**/*.lp"),
        vscode.workspace.createFileSystemWatcher("**/*.css"),
        vscode.workspace.createFileSystemWatcher("**/lakefile.toml")
      ]
    },
    initializationOptions: {
      leanServerMode,
      enableTailwind
    }
  };

  client = new LanguageClient("lakeport", "Lakeport Language Server", serverOptions, clientOptions);
  client.onDidChangeState((e) => {
    if (e.newState === State.Starting) setStatusBar("starting");
    else if (e.newState === State.Running) setStatusBar("running");
    else setStatusBar("stopped");
  });

  try {
    await client.start();
    setStatusBar("running");
  } catch (err) {
    setStatusBar("error");
    outputChannel?.appendLine(`[error] Failed to start lakeport-lsp: ${String(err)}`);
    void vscode.window.showErrorMessage(`Lakeport LSP failed to start: ${String(err)}`);
  }
}

async function restartLanguageClient(context: vscode.ExtensionContext): Promise<void> {
  setStatusBar("starting");
  if (client) {
    try {
      await client.stop();
    } catch {
      // ignore stop error
    }
    client = undefined;
  }
  await startLanguageClient(context);
  void vscode.window.showInformationMessage("Lakeport Language Server restarted.");
}

function setStatusBar(state: "starting" | "running" | "stopped" | "error"): void {
  if (!statusBarItem) return;
  switch (state) {
    case "starting":
      statusBarItem.text = "$(sync~spin) Lakeport";
      statusBarItem.tooltip = "Lakeport LSP is starting…";
      break;
    case "running":
      statusBarItem.text = "$(check) Lakeport";
      statusBarItem.tooltip = "Lakeport LSP running (click to inspect virtual Lean projection)";
      break;
    case "stopped":
      statusBarItem.text = "$(circle-slash) Lakeport";
      statusBarItem.tooltip = "Lakeport LSP stopped";
      break;
    case "error":
      statusBarItem.text = "$(error) Lakeport";
      statusBarItem.tooltip = "Lakeport LSP failed to start — check the Lakeport output channel";
      break;
  }
}

// ============================================================================
// Virtual Lean Projection Viewer
// ============================================================================

async function showVirtualLeanProjection(): Promise<void> {
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.document.languageId !== "lakeport") {
    void vscode.window.showInformationMessage("Open a .lp file to inspect its virtual Lean projection.");
    return;
  }
  if (!client) {
    void vscode.window.showWarningMessage("Lakeport Language Server is not running.");
    return;
  }

  const uri = editor.document.uri;
  const virtualUri = buildVirtualUri(uri);
  const ok = await updateVirtualLeanContent(uri, virtualUri);
  if (!ok) return;

  const doc = await vscode.workspace.openTextDocument(virtualUri);
  await vscode.languages.setTextDocumentLanguage(doc, "lean4").then(
    () => undefined,
    () => undefined
  );
  await vscode.window.showTextDocument(doc, {
    viewColumn: vscode.ViewColumn.Beside,
    preview: true,
    preserveFocus: true
  });
}

async function refreshVirtualLeanIfOpen(lpDoc: vscode.TextDocument): Promise<void> {
  const virtualUri = buildVirtualUri(lpDoc.uri);
  if (!virtualDocs.has(virtualUri.toString())) return;
  await updateVirtualLeanContent(lpDoc.uri, virtualUri);
}

async function updateVirtualLeanContent(lpUri: vscode.Uri, virtualUri: vscode.Uri): Promise<boolean> {
  if (!client) return false;
  try {
    const info = await client.sendRequest<InspectDocumentResult | null>("lakeport/inspectDocument", {
      textDocument: { uri: lpUri.toString() }
    });
    if (!info) {
      void vscode.window.showWarningMessage("Lakeport LSP has no compiled state for this document yet.");
      return false;
    }
    const header = [
      `-- Virtual Lean 4 projection for ${path.basename(info.lpPath)}`,
      `-- Spans: ${info.spanCount} | Elements: ${info.elementCount} | Class tokens: ${info.classTokenCount} | Lean 4 LSP: ${info.leanAvailable ? "connected" : "offline"}`,
      ""
    ].join("\n");
    virtualDocs.set(virtualUri.toString(), header + info.leanText);
    virtualDocEmitter.fire(virtualUri);
    return true;
  } catch (err) {
    outputChannel?.appendLine(`[inspectDocument] ${String(err)}`);
    return false;
  }
}

function buildVirtualUri(lpUri: vscode.Uri): vscode.Uri {
  const base = path.basename(lpUri.fsPath, ".lp");
  return vscode.Uri.parse(`${VIRTUAL_SCHEME}:/${base}.virtual.lean?source=${encodeURIComponent(lpUri.toString())}`);
}

// ============================================================================
// MCP Server Auto-Registration (`lakeport mcp`) + `.mcp.json` Helper
// ============================================================================

function resolveLakeportCli(cwd?: string): string {
  const cfg = vscode.workspace.getConfiguration("lakeport");
  const custom = (cfg.get<string>("cli.path") || "").trim();
  if (custom) return custom;

  const root = cwd || getActiveWorkspaceRoot();
  if (root) {
    const candidates = [
      path.join(root, "packages", "lakeport-cli", "bin", "lakeport"),
      path.join(root, ".lakeport", "bin", "lakeport")
    ];
    for (const c of candidates) {
      if (fs.existsSync(c)) return c;
    }
  }
  return "lakeport";
}

function registerMcpProvider(context: vscode.ExtensionContext): void {
  const cfg = vscode.workspace.getConfiguration("lakeport");
  if (!cfg.get<boolean>("mcp.autoRegister", true)) return;

  // Use runtime feature detection so the extension works cleanly on VS Code 1.85+
  // as well as VS Code 1.99+ / Cursor builds exposing `vscode.lm.registerMcpServerDefinitionProvider`.
  const vscodeAny = vscode as unknown as {
    lm?: {
      registerMcpServerDefinitionProvider?: (
        id: string,
        provider: {
          provideMcpServerDefinitions: () => unknown[];
          resolveMcpServerDefinition?: (server: unknown) => unknown;
        }
      ) => vscode.Disposable;
    };
    McpStdioServerDefinition?: new (
      label: string,
      command: string,
      args?: string[],
      env?: Record<string, string | number | null>,
      version?: string
    ) => unknown;
  };

  if (typeof vscodeAny.lm?.registerMcpServerDefinitionProvider !== "function") {
    outputChannel?.appendLine("[mcp] Host does not expose vscode.lm.registerMcpServerDefinitionProvider; use 'Lakeport: Configure MCP Server (.mcp.json)'.");
    return;
  }

  const disposable = vscodeAny.lm.registerMcpServerDefinitionProvider("lakeport.mcpProvider", {
    provideMcpServerDefinitions() {
      const root = getActiveWorkspaceRoot();
      const cli = resolveLakeportCli(root);
      const args = ["mcp"];
      if (typeof vscodeAny.McpStdioServerDefinition === "function") {
        return [new vscodeAny.McpStdioServerDefinition("Lakeport DevTools", cli, args, undefined, "0.1.0")];
      }
      return [
        {
          label: "Lakeport DevTools",
          command: cli,
          args
        }
      ];
    },
    resolveMcpServerDefinition(server: unknown) {
      return server;
    }
  });
  context.subscriptions.push(disposable);
  outputChannel?.appendLine("[mcp] Registered Lakeport DevTools MCP server definition provider.");
}

async function configureMcpFile(): Promise<void> {
  const root = getActiveWorkspaceRoot();
  if (!root) {
    void vscode.window.showErrorMessage("Open a workspace folder before configuring MCP.");
    return;
  }

  const pick = await vscode.window.showQuickPick(
    [
      { label: ".mcp.json", description: "Standard workspace MCP configuration (VS Code / Claude Code)" },
      { label: ".cursor/mcp.json", description: "Cursor workspace MCP configuration" }
    ],
    { placeHolder: "Select MCP configuration file to create or update" }
  );
  if (!pick) return;

  const targetPath = path.join(root, pick.label);
  const cli = resolveLakeportCli(root);

  let existing: Record<string, unknown> = {};
  if (fs.existsSync(targetPath)) {
    try {
      existing = JSON.parse(fs.readFileSync(targetPath, "utf8")) as Record<string, unknown>;
    } catch {
      existing = {};
    }
  }

  const mcpServers = (
    existing.mcpServers && typeof existing.mcpServers === "object"
      ? { ...(existing.mcpServers as Record<string, unknown>) }
      : {}
  );
  mcpServers.lakeport = {
    command: cli,
    args: ["mcp"]
  };
  const updated = { ...existing, mcpServers };

  fs.mkdirSync(path.dirname(targetPath), { recursive: true });
  fs.writeFileSync(targetPath, JSON.stringify(updated, null, 2) + "\n", "utf8");

  const doc = await vscode.workspace.openTextDocument(targetPath);
  await vscode.window.showTextDocument(doc);
  void vscode.window.showInformationMessage(`Configured Lakeport MCP server in ${pick.label}.`);
}

// ============================================================================
// CLI Commands, Preview & Tasks
// ============================================================================

function getActiveWorkspaceRoot(): string | undefined {
  const activeUri = vscode.window.activeTextEditor?.document.uri;
  if (activeUri) {
    const folder = vscode.workspace.getWorkspaceFolder(activeUri);
    if (folder) return folder.uri.fsPath;
  }
  return vscode.workspace.workspaceFolders?.[0]?.uri.fsPath;
}

function findNearestProjectDir(): string | undefined {
  const activeUri = vscode.window.activeTextEditor?.document.uri;
  if (activeUri && activeUri.scheme === "file") {
    let cur = path.dirname(activeUri.fsPath);
    for (let i = 0; i < 8; i++) {
      if (fs.existsSync(path.join(cur, "lakefile.toml"))) return cur;
      const parent = path.dirname(cur);
      if (parent === cur) break;
      cur = parent;
    }
  }
  return getActiveWorkspaceRoot();
}

function getOrCreateTerminal(cwd: string): vscode.Terminal {
  if (devTerminal && devTerminal.exitStatus === undefined) {
    return devTerminal;
  }
  devTerminal = vscode.window.createTerminal({
    name: "Lakeport",
    cwd
  });
  return devTerminal;
}

function runDevServer(): void {
  const cfg = vscode.workspace.getConfiguration("lakeport");
  const port = cfg.get<number>("dev.port", 8787);
  const platform = cfg.get<string>("dev.platform", "web");
  runCliInTerminal(["dev", "--platform", platform, "--port", String(port)]);
}

function runCliInTerminal(args: string[]): void {
  const cwd = findNearestProjectDir();
  if (!cwd) {
    void vscode.window.showErrorMessage("Open a Lakeport workspace folder first.");
    return;
  }
  const cli = resolveLakeportCli(getActiveWorkspaceRoot() || cwd);
  const terminal = getOrCreateTerminal(cwd);
  terminal.show(true);
  const quoted = [cli, ...args].map((a) => (/\s/.test(a) ? `"${a}"` : a)).join(" ");
  terminal.sendText(quoted, true);
}

async function openPreview(): Promise<void> {
  const cfg = vscode.workspace.getConfiguration("lakeport");
  const port = cfg.get<number>("dev.port", 8787);
  const url = `http://127.0.0.1:${port}`;
  try {
    await vscode.commands.executeCommand("simpleBrowser.show", url);
  } catch {
    await vscode.env.openExternal(vscode.Uri.parse(url));
  }
}

class LakeportTaskProvider implements vscode.TaskProvider {
  provideTasks(): vscode.Task[] {
    const cwd = findNearestProjectDir();
    if (!cwd) return [];
    const cli = resolveLakeportCli(getActiveWorkspaceRoot() || cwd);
    const defs: Array<{ command: string; target?: string; label: string; group?: vscode.TaskGroup }> = [
      { command: "dev", target: "web", label: "dev (web)" },
      { command: "build", target: "web", label: "build (web)", group: vscode.TaskGroup.Build },
      { command: "check", label: "check", group: vscode.TaskGroup.Test },
      { command: "test", label: "test", group: vscode.TaskGroup.Test }
    ];
    return defs.map((d) => {
      const args = d.target ? [d.command, "--platform", d.target] : [d.command];
      const exec = new vscode.ShellExecution(cli, args, { cwd });
      const task = new vscode.Task(
        { type: "lakeport", command: d.command, target: d.target },
        vscode.TaskScope.Workspace,
        d.label,
        "lakeport",
        exec
      );
      if (d.group) task.group = d.group;
      return task;
    });
  }

  resolveTask(task: vscode.Task): vscode.Task | undefined {
    const def = task.definition as { command?: string; target?: string; projectDir?: string };
    if (!def.command) return undefined;
    const cwd = def.projectDir || findNearestProjectDir();
    const cli = resolveLakeportCli(getActiveWorkspaceRoot() || cwd);
    const args = def.target ? [def.command, "--platform", def.target] : [def.command];
    return new vscode.Task(
      def as vscode.TaskDefinition,
      task.scope ?? vscode.TaskScope.Workspace,
      task.name,
      "lakeport",
      new vscode.ShellExecution(cli, args, cwd ? { cwd } : undefined)
    );
  }
}

// ============================================================================
// Activity Bar View
// ============================================================================

class LakeportTreeItem extends vscode.TreeItem {
  constructor(
    label: string,
    collapsibleState: vscode.TreeItemCollapsibleState,
    command?: vscode.Command,
    icon?: string,
    description?: string
  ) {
    super(label, collapsibleState);
    if (command) this.command = command;
    if (icon) this.iconPath = new vscode.ThemeIcon(icon);
    if (description) this.description = description;
  }
}

class LakeportWorkspaceProvider implements vscode.TreeDataProvider<LakeportTreeItem> {
  private readonly emitter = new vscode.EventEmitter<LakeportTreeItem | undefined | void>();
  readonly onDidChangeTreeData = this.emitter.event;

  refresh(): void {
    this.emitter.fire();
  }

  getTreeItem(element: LakeportTreeItem): vscode.TreeItem {
    return element;
  }

  async getChildren(element?: LakeportTreeItem): Promise<LakeportTreeItem[]> {
    if (!element) {
      return [
        new LakeportTreeItem("Actions", vscode.TreeItemCollapsibleState.Expanded, undefined, "rocket"),
        new LakeportTreeItem(".lp Files", vscode.TreeItemCollapsibleState.Expanded, undefined, "file-code")
      ];
    }

    if (element.label === "Actions") {
      return [
        new LakeportTreeItem(
          "Start Dev Server",
          vscode.TreeItemCollapsibleState.None,
          { command: "lakeport.devServer", title: "Dev Server" },
          "play"
        ),
        new LakeportTreeItem(
          "Open Preview",
          vscode.TreeItemCollapsibleState.None,
          { command: "lakeport.openPreview", title: "Open Preview" },
          "globe"
        ),
        new LakeportTreeItem(
          "Build Project",
          vscode.TreeItemCollapsibleState.None,
          { command: "lakeport.build", title: "Build" },
          "package"
        ),
        new LakeportTreeItem(
          "Check Project",
          vscode.TreeItemCollapsibleState.None,
          { command: "lakeport.check", title: "Check" },
          "check"
        ),
        new LakeportTreeItem(
          "Show Virtual Lean",
          vscode.TreeItemCollapsibleState.None,
          { command: "lakeport.showVirtualLean", title: "Show Virtual Lean" },
          "code"
        ),
        new LakeportTreeItem(
          "Configure MCP (.mcp.json)",
          vscode.TreeItemCollapsibleState.None,
          { command: "lakeport.configureMcp", title: "Configure MCP" },
          "plug"
        ),
        new LakeportTreeItem(
          "Restart Language Server",
          vscode.TreeItemCollapsibleState.None,
          { command: "lakeport.restartServer", title: "Restart Language Server" },
          "refresh"
        )
      ];
    }

    if (element.label === ".lp Files") {
      const files = await vscode.workspace.findFiles("**/*.lp", "**/node_modules/**", 100);
      files.sort((a, b) => a.fsPath.localeCompare(b.fsPath));
      return files.map((uri) => {
        const rel = vscode.workspace.asRelativePath(uri, false);
        return new LakeportTreeItem(
          path.basename(uri.fsPath),
          vscode.TreeItemCollapsibleState.None,
          { command: "vscode.open", title: "Open", arguments: [uri] },
          "file-code",
          path.dirname(rel) === "." ? "" : path.dirname(rel)
        );
      });
    }

    return [];
  }
}

// ============================================================================
// Auto-Close Tag Helper
// ============================================================================

let isAutoClosing = false;

async function handleAutoCloseTag(event: vscode.TextDocumentChangeEvent): Promise<void> {
  if (isAutoClosing) return;
  if (event.document.languageId !== "lakeport") return;
  if (!vscode.workspace.getConfiguration("lakeport").get<boolean>("autoCloseTags", true)) return;
  if (event.contentChanges.length !== 1) return;

  const change = event.contentChanges[0];
  if (change.text !== ">") return;

  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.document !== event.document) return;

  const pos = change.range.start;
  const line = event.document.lineAt(pos.line).text;
  const before = line.slice(0, pos.character + 1);

  // Skip self-closing `/>`, arrows `->` / `=>` / `|>`, comparisons `>=`, closing tags `</tag>`
  if (/(?:\/|-|=|\||<)\s*>$/.test(before) || /<\/[A-Za-z0-9_.-]*>$/.test(before)) return;

  const m = before.match(/<([A-Za-z][A-Za-z0-9_.-]*)(?:\s+[^<>]*)?>$/);
  if (!m) return;
  const tag = m[1];
  if (VOID_HTML_TAGS.has(tag)) return;

  const after = line.slice(pos.character + 1);
  if (after.startsWith(`</${tag}>`)) return;

  const insertPos = new vscode.Position(pos.line, pos.character + 1);
  isAutoClosing = true;
  try {
    await editor.edit(
      (eb) => {
        eb.insert(insertPos, `</${tag}>`);
      },
      { undoStopBefore: false, undoStopAfter: true }
    );
    editor.selection = new vscode.Selection(insertPos, insertPos);
  } finally {
    isAutoClosing = false;
  }
}
