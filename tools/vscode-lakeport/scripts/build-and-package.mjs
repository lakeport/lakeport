#!/usr/bin/env node
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import zlib from "node:zlib";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const extRoot = path.resolve(__dirname, "..");
const repoRoot = path.resolve(extRoot, "..", "..");
const lspRoot = path.resolve(extRoot, "..", "lakeport-lsp");

const args = new Set(process.argv.slice(2));
const noVsix = args.has("--no-vsix");
const dryRun = args.has("--dry-run");

const pkg = JSON.parse(fs.readFileSync(path.join(extRoot, "package.json"), "utf8"));
const tmpBase =
  process.env.LAKEPORT_IDE_TMP || "/home/ubuntu/.cache/lakeport/tasks/lsp-ide/tmp";
fs.mkdirSync(tmpBase, { recursive: true });

// ---------------------------------------------------------------------------
// 1. Generate valid 128x128 PNG icon (teal Lakeport emblem)
// ---------------------------------------------------------------------------
function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) {
    c ^= buf[i];
    for (let k = 0; k < 8; k++) {
      c = (c >>> 1) ^ (0xedb88320 & -(c & 1));
    }
  }
  return (c ^ 0xffffffff) >>> 0;
}

function pngChunk(type, data) {
  const typeBuf = Buffer.from(type, "ascii");
  const lenBuf = Buffer.alloc(4);
  lenBuf.writeUInt32BE(data.length, 0);
  const crcBuf = Buffer.alloc(4);
  crcBuf.writeUInt32BE(crc32(Buffer.concat([typeBuf, data])), 0);
  return Buffer.concat([lenBuf, typeBuf, data, crcBuf]);
}

function generateLakeportPng(size = 128) {
  const raw = Buffer.alloc(size * (1 + size * 4));
  const rCorner = 24;
  for (let y = 0; y < size; y++) {
    const rowOff = y * (1 + size * 4);
    raw[rowOff] = 0; // filter: None
    for (let x = 0; x < size; x++) {
      const px = rowOff + 1 + x * 4;
      // Rounded square mask
      const dx = Math.max(rCorner - x, 0, x - (size - 1 - rCorner));
      const dy = Math.max(rCorner - y, 0, y - (size - 1 - rCorner));
      if (dx * dx + dy * dy > rCorner * rCorner) {
        raw[px] = 0;
        raw[px + 1] = 0;
        raw[px + 2] = 0;
        raw[px + 3] = 0;
        continue;
      }

      // Teal gradient background (#0F766E -> #0D9488)
      const t = (x + y) / (2 * size);
      let r = Math.round(15 + (13 - 15) * t);
      let g = Math.round(118 + (148 - 118) * t);
      let b = Math.round(110 + (136 - 110) * t);
      const a = 255;

      // Crisp geometric "LP" / `<λ>` glyph in white
      const nx = x / size;
      const ny = y / size;
      const inLStem = nx >= 0.24 && nx <= 0.34 && ny >= 0.24 && ny <= 0.76;
      const inLBase = nx >= 0.24 && nx <= 0.50 && ny >= 0.66 && ny <= 0.76;
      const inPStem = nx >= 0.56 && nx <= 0.66 && ny >= 0.24 && ny <= 0.76;
      const inPTop = nx >= 0.56 && nx <= 0.78 && ny >= 0.24 && ny <= 0.34;
      const inPMid = nx >= 0.56 && nx <= 0.78 && ny >= 0.48 && ny <= 0.57;
      const inPRight = nx >= 0.70 && nx <= 0.80 && ny >= 0.24 && ny <= 0.57;

      if (inLStem || inLBase || inPStem || inPTop || inPMid || inPRight) {
        r = 248;
        g = 250;
        b = 252;
      }

      raw[px] = r;
      raw[px + 1] = g;
      raw[px + 2] = b;
      raw[px + 3] = a;
    }
  }

  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(size, 0);
  ihdr.writeUInt32BE(size, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 6; // RGBA
  ihdr[10] = 0;
  ihdr[11] = 0;
  ihdr[12] = 0;

  const sig = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  return Buffer.concat([
    sig,
    pngChunk("IHDR", ihdr),
    pngChunk("IDAT", zlib.deflateSync(raw, { level: 9 })),
    pngChunk("IEND", Buffer.alloc(0))
  ]);
}

const iconPngPath = path.join(extRoot, "media", "lakeport-icon.png");
fs.mkdirSync(path.dirname(iconPngPath), { recursive: true });
fs.writeFileSync(iconPngPath, generateLakeportPng(128));
console.log(`[vscode-lakeport] Generated ${path.relative(repoRoot, iconPngPath)}`);

// ---------------------------------------------------------------------------
// 2. Validate TextMate grammar & language-configuration.json
// ---------------------------------------------------------------------------
function validateGrammar() {
  const grammarPath = path.join(extRoot, "syntaxes", "lakeport.tmLanguage.json");
  const grammar = JSON.parse(fs.readFileSync(grammarPath, "utf8"));
  if (grammar.scopeName !== "source.lakeport") {
    throw new Error(`Unexpected grammar scopeName: ${grammar.scopeName}`);
  }
  const repoKeys = new Set(Object.keys(grammar.repository || {}));
  let patternCount = 0;

  function visit(node, loc) {
    if (!node || typeof node !== "object") return;
    if (Array.isArray(node)) {
      node.forEach((item, i) => visit(item, `${loc}[${i}]`));
      return;
    }
    if (typeof node.include === "string" && node.include.startsWith("#")) {
      const ref = node.include.slice(1);
      if (!repoKeys.has(ref)) {
        throw new Error(`Broken grammar include #${ref} at ${loc}`);
      }
    }
    for (const key of ["match", "begin", "end"]) {
      if (typeof node[key] === "string") {
        patternCount++;
        try {
          // Validate regular expression syntax
          new RegExp(node[key]);
        } catch (err) {
          throw new Error(`Invalid regex in ${loc}.${key}: ${node[key]} (${err.message})`);
        }
      }
    }
    if (node.patterns) visit(node.patterns, `${loc}.patterns`);
  }

  visit(grammar.patterns, "patterns");
  for (const [k, v] of Object.entries(grammar.repository || {})) {
    visit(v, `repository.${k}`);
  }

  const langCfgPath = path.join(extRoot, "language-configuration.json");
  const langCfg = JSON.parse(fs.readFileSync(langCfgPath, "utf8"));
  if (!langCfg.comments || !langCfg.brackets) {
    throw new Error("language-configuration.json missing required comments/brackets fields");
  }
  console.log(
    `[vscode-lakeport] Validated TextMate grammar (${patternCount} regex patterns, ${repoKeys.size} repository rules) and language-configuration.json`
  );
}

validateGrammar();

// ---------------------------------------------------------------------------
// 3. Build & embed lakeport-lsp server bundle
// ---------------------------------------------------------------------------
const lspBundleSrc = path.join(lspRoot, "dist", "lakeport-lsp.cjs");
if (!fs.existsSync(lspBundleSrc)) {
  console.log("[vscode-lakeport] Building tools/lakeport-lsp bundle...");
  execFileSync("node", [path.join(lspRoot, "scripts", "build.mjs")], {
    cwd: lspRoot,
    stdio: "inherit"
  });
}
const lspBundleDest = path.join(extRoot, "server", "lakeport-lsp.cjs");
fs.mkdirSync(path.dirname(lspBundleDest), { recursive: true });
fs.copyFileSync(lspBundleSrc, lspBundleDest);
console.log(
  `[vscode-lakeport] Embedded lakeport-lsp (${(fs.statSync(lspBundleDest).size / 1024).toFixed(1)} KB)`
);

// ---------------------------------------------------------------------------
// 4. Bundle VS Code extension (src/extension.ts -> dist/extension.js)
// ---------------------------------------------------------------------------
const distOut = path.join(extRoot, "dist", "extension.js");
fs.mkdirSync(path.dirname(distOut), { recursive: true });
execFileSync(
  "bun",
  [
    "build",
    path.join(extRoot, "src", "extension.ts"),
    "--target=node",
    "--format=cjs",
    "--external=vscode",
    `--outfile=${distOut}`
  ],
  { cwd: extRoot, stdio: "inherit" }
);
console.log(
  `[vscode-lakeport] Built dist/extension.js (${(fs.statSync(distOut).size / 1024).toFixed(1)} KB)`
);

if (noVsix) {
  process.exit(0);
}

// ---------------------------------------------------------------------------
// 5. Package OPC-compliant .vsix archive & verify zip integrity
// ---------------------------------------------------------------------------
const vsixName = `${pkg.name}-${pkg.version}.vsix`;
const vsixOut = dryRun
  ? path.join(path.dirname(tmpBase), vsixName)
  : path.join(extRoot, vsixName);

const stageDir = fs.mkdtempSync(path.join(tmpBase, "vsix-stage-"));
const stageExt = path.join(stageDir, "extension");
fs.mkdirSync(stageExt, { recursive: true });

const filesToInclude = [
  "package.json",
  "README.md",
  "language-configuration.json",
  "syntaxes/lakeport.tmLanguage.json",
  "media/lakeport-icon.svg",
  "media/lakeport-icon.png",
  "dist/extension.js",
  "server/lakeport-lsp.cjs"
];

for (const rel of filesToInclude) {
  const src = path.join(extRoot, rel);
  if (!fs.existsSync(src)) {
    throw new Error(`Missing required VSIX asset: ${rel}`);
  }
  const dest = path.join(stageExt, rel);
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  fs.copyFileSync(src, dest);
}

const contentTypesXml = `<?xml version="1.0" encoding="utf-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension=".json" ContentType="application/json"/>
  <Default Extension=".js" ContentType="application/javascript"/>
  <Default Extension=".cjs" ContentType="application/javascript"/>
  <Default Extension=".md" ContentType="text/markdown"/>
  <Default Extension=".svg" ContentType="image/svg+xml"/>
  <Default Extension=".png" ContentType="image/png"/>
  <Default Extension=".vsixmanifest" ContentType="text/xml"/>
</Types>
`;

const xmlEscape = (s) =>
  String(s)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");

const manifestXml = `<?xml version="1.0" encoding="utf-8"?>
<PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011" xmlns:d="http://schemas.microsoft.com/developer/vsx-schema-design/2011">
  <Metadata>
    <Identity Language="en-US" Id="${xmlEscape(pkg.name)}" Version="${xmlEscape(pkg.version)}" Publisher="${xmlEscape(pkg.publisher)}"/>
    <DisplayName>${xmlEscape(pkg.displayName)}</DisplayName>
    <Description xml:space="preserve">${xmlEscape(pkg.description)}</Description>
    <Tags>${xmlEscape((pkg.keywords || []).join(","))}</Tags>
    <Categories>${xmlEscape((pkg.categories || []).join(","))}</Categories>
    <GalleryFlags>Public</GalleryFlags>
    <Properties>
      <Property Id="Microsoft.VisualStudio.Code.Engine" Value="${xmlEscape(pkg.engines.vscode)}"/>
      <Property Id="Microsoft.VisualStudio.Code.ExtensionDependencies" Value=""/>
      <Property Id="Microsoft.VisualStudio.Code.ExtensionPack" Value=""/>
      <Property Id="Microsoft.VisualStudio.Code.ExtensionKind" Value="workspace"/>
    </Properties>
    <Icon>extension/media/lakeport-icon.png</Icon>
  </Metadata>
  <Installation>
    <InstallationTarget Id="Microsoft.VisualStudio.Code"/>
  </Installation>
  <Dependencies/>
  <Assets>
    <Asset Type="Microsoft.VisualStudio.Code.Manifest" Path="extension/package.json" Addressable="true"/>
    <Asset Type="Microsoft.VisualStudio.Services.Content.Details" Path="extension/README.md" Addressable="true"/>
    <Asset Type="Microsoft.VisualStudio.Services.Icons.Default" Path="extension/media/lakeport-icon.png" Addressable="true"/>
  </Assets>
</PackageManifest>
`;

fs.writeFileSync(path.join(stageDir, "[Content_Types].xml"), contentTypesXml, "utf8");
fs.writeFileSync(path.join(stageDir, "extension.vsixmanifest"), manifestXml, "utf8");

if (fs.existsSync(vsixOut)) fs.unlinkSync(vsixOut);
execFileSync("zip", ["-rq", vsixOut, "[Content_Types].xml", "extension.vsixmanifest", "extension"], {
  cwd: stageDir,
  stdio: "inherit"
});
execFileSync("unzip", ["-tq", vsixOut], { stdio: "inherit" });
const listing = execFileSync("unzip", ["-l", vsixOut], { encoding: "utf8" });
fs.rmSync(stageDir, { recursive: true, force: true });

console.log(
  `[vscode-lakeport] Packaged & verified ${vsixOut} (${(fs.statSync(vsixOut).size / 1024).toFixed(1)} KB)`
);
console.log(listing.trim());
