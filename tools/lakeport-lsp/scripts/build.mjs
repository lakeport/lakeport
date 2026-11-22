#!/usr/bin/env node
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(__dirname, "..");
const repoRoot = path.resolve(root, "..", "..");
const distDir = path.join(root, "dist");
fs.mkdirSync(distDir, { recursive: true });

// Keep tools/lakeport-lsp/src/lpTsxSchema.json in lockstep with canonical packages/lakeport-cli/lp-tsx-schema.json.
const canonicalSchemaPath = path.join(repoRoot, "packages", "lakeport-cli", "lp-tsx-schema.json");
const localSchemaPath = path.join(root, "src", "lpTsxSchema.json");
if (fs.existsSync(canonicalSchemaPath)) {
  const canonicalRaw = fs.readFileSync(canonicalSchemaPath, "utf8");
  const existingRaw = fs.existsSync(localSchemaPath) ? fs.readFileSync(localSchemaPath, "utf8") : "";
  if (canonicalRaw !== existingRaw) {
    fs.writeFileSync(localSchemaPath, canonicalRaw);
  }
} else if (!fs.existsSync(localSchemaPath)) {
  throw new Error(
    `Missing canonical TSX schema at ${canonicalSchemaPath}. Run 'packages/lakeport-cli/bin/lakeport --dump-tsx-schema > packages/lakeport-cli/lp-tsx-schema.json'.`
  );
}

// Bundle into a single standalone CJS file using bun if available, else tsc.
let bundled = false;
try {
  execFileSync(
    "bun",
    [
      "build",
      path.join(root, "src", "index.ts"),
      "--target=node",
      "--format=cjs",
      "--outfile",
      path.join(distDir, "lakeport-lsp.cjs")
    ],
    { stdio: "inherit", cwd: root }
  );
  bundled = true;
} catch {
  bundled = false;
}

if (!bundled) {
  execFileSync("npx", ["tsc", "-p", path.join(root, "tsconfig.json")], {
    stdio: "inherit",
    cwd: root
  });
  fs.copyFileSync(
    path.join(distDir, "index.js"),
    path.join(distDir, "lakeport-lsp.cjs")
  );
}

const binPath = path.join(root, "bin", "lakeport-lsp");
try {
  fs.chmodSync(binPath, 0o755);
} catch {
  // ignore on platforms without chmod
}

console.log(`Built ${path.join(distDir, "lakeport-lsp.cjs")}`);
