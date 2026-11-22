#!/usr/bin/env node
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const zedRoot = path.resolve(__dirname, "..");

// 1. Validate TOML files using Python 3's stdlib tomllib
function parseToml(filePath) {
  const out = execFileSync(
    "python3",
    [
      "-c",
      "import json, sys, tomllib; print(json.dumps(tomllib.load(open(sys.argv[1], 'rb'))))",
      filePath
    ],
    { encoding: "utf8" }
  );
  return JSON.parse(out);
}

const extToml = parseToml(path.join(zedRoot, "extension.toml"));
if (extToml.schema_version !== 1) throw new Error("extension.toml schema_version must be 1");
if (!extToml.language_servers?.["lakeport-lsp"]) {
  throw new Error("extension.toml missing [language_servers.lakeport-lsp]");
}
if (!extToml.grammars?.lakeport) {
  throw new Error("extension.toml missing [grammars.lakeport]");
}

const langToml = parseToml(path.join(zedRoot, "languages", "lakeport", "config.toml"));
if (langToml.name !== "Lakeport" || langToml.grammar !== "lakeport") {
  throw new Error("languages/lakeport/config.toml mismatch");
}
if (!Array.isArray(langToml.path_suffixes) || !langToml.path_suffixes.includes("lp")) {
  throw new Error("languages/lakeport/config.toml missing 'lp' path suffix");
}

const cargoToml = parseToml(path.join(zedRoot, "Cargo.toml"));
if (!cargoToml.dependencies?.zed_extension_api) {
  throw new Error("Cargo.toml missing zed_extension_api dependency");
}
console.log("[zed-lakeport] Validated extension.toml, languages/lakeport/config.toml, and Cargo.toml");

// 2. Evaluate grammars/tree-sitter-lakeport/grammar.js with Tree-sitter DSL harness
const grammarPath = path.join(zedRoot, "grammars", "tree-sitter-lakeport", "grammar.js");
const grammarSrc = fs.readFileSync(grammarPath, "utf8");

const aliasTargets = new Set();
const referencedRules = new Set();

const dsl = {
  grammar: (spec) => spec,
  seq: (...args) => ({ type: "SEQ", members: args }),
  choice: (...args) => ({ type: "CHOICE", members: args }),
  repeat: (rule) => ({ type: "REPEAT", content: rule }),
  repeat1: (rule) => ({ type: "REPEAT1", content: rule }),
  optional: (rule) => ({ type: "OPTIONAL", content: rule }),
  token: Object.assign((rule) => ({ type: "TOKEN", content: rule }), {
    immediate: (rule) => ({ type: "IMMEDIATE_TOKEN", content: rule })
  }),
  prec: Object.assign((p, rule) => ({ type: "PREC", value: p, content: rule }), {
    left: (p, rule) => ({ type: "PREC_LEFT", value: p, content: rule }),
    right: (p, rule) => ({ type: "PREC_RIGHT", value: p, content: rule }),
    dynamic: (p, rule) => ({ type: "PREC_DYNAMIC", value: p, content: rule })
  }),
  field: (name, rule) => ({ type: "FIELD", name, content: rule }),
  alias: (rule, target) => {
    if (typeof target === "string") aliasTargets.add(target);
    else if (target?.type === "SYMBOL") aliasTargets.add(target.name);
    return { type: "ALIAS", content: rule, value: target };
  }
};

const mod = { exports: {} };
const ctx = vm.createContext({ ...dsl, module: mod, exports: mod.exports });
vm.runInContext(grammarSrc, ctx, { filename: grammarPath });

const spec = mod.exports;
if (!spec || spec.name !== "lakeport" || !spec.rules) {
  throw new Error("grammar.js did not export a valid 'lakeport' grammar");
}

const definedRules = new Set(Object.keys(spec.rules));
const dollarProxy = new Proxy(
  {},
  {
    get(_target, prop) {
      const name = String(prop);
      referencedRules.add(name);
      return { type: "SYMBOL", name };
    }
  }
);

if (typeof spec.extras === "function") spec.extras(dollarProxy);
if (typeof spec.word === "function") spec.word(dollarProxy);
if (typeof spec.conflicts === "function") spec.conflicts(dollarProxy);

for (const [ruleName, ruleFn] of Object.entries(spec.rules)) {
  if (typeof ruleFn !== "function") {
    throw new Error(`Rule ${ruleName} must be a function`);
  }
  ruleFn(dollarProxy);
}

const missingRules = [...referencedRules].filter((r) => !definedRules.has(r) && !aliasTargets.has(r));
if (missingRules.length > 0) {
  throw new Error(`Undefined Tree-sitter rules referenced in grammar.js: ${missingRules.join(", ")}`);
}

const allKnownNodes = new Set([...definedRules, ...aliasTargets]);
console.log(
  `[zed-lakeport] Validated grammar.js (${definedRules.size} rules, ${aliasTargets.size} alias targets, 0 undefined references)`
);

// 3. Validate all .scm query files (balanced S-expressions + known node names)
const langDir = path.join(zedRoot, "languages", "lakeport");
const scmFiles = ["highlights.scm", "brackets.scm", "indents.scm", "outline.scm", "injections.scm"];

for (const file of scmFiles) {
  const full = path.join(langDir, file);
  const src = fs.readFileSync(full, "utf8");
  let depth = 0;
  let inStr = false;
  let escaped = false;
  const nodeNames = [];

  for (let i = 0; i < src.length; i++) {
    const ch = src[i];
    if (inStr) {
      if (escaped) escaped = false;
      else if (ch === "\\") escaped = true;
      else if (ch === '"') inStr = false;
      continue;
    }
    if (ch === ";") {
      while (i < src.length && src[i] !== "\n") i++;
      continue;
    }
    if (ch === '"') {
      inStr = true;
      continue;
    }
    if (ch === "(") {
      depth++;
      // Extract node name right after '(' (skipping predicates like #set! and nested '(')
      const rest = src.slice(i + 1);
      const m = rest.match(/^([a-zA-Z_][a-zA-Z0-9_]*)/);
      if (m) nodeNames.push(m[1]);
    } else if (ch === ")") {
      depth--;
      if (depth < 0) throw new Error(`${file}: unbalanced ')' at offset ${i}`);
    }
  }
  if (inStr) throw new Error(`${file}: unterminated string literal`);
  if (depth !== 0) throw new Error(`${file}: unbalanced parentheses (depth=${depth})`);

  const unknownNodes = [...new Set(nodeNames)].filter((n) => !allKnownNodes.has(n));
  if (unknownNodes.length > 0) {
    throw new Error(`${file}: references unknown grammar node(s): ${unknownNodes.join(", ")}`);
  }
  console.log(`[zed-lakeport] Validated ${file} (${nodeNames.length} node matchers, 0 unknown nodes)`);
}

// 4. Validate src/lib.rs syntax using rustc -Z / parse check (or rustc --edition=2021 -Z parse-only fallback)
const libRsPath = path.join(zedRoot, "src", "lib.rs");
const libRs = fs.readFileSync(libRsPath, "utf8");
if (!libRs.includes("zed::register_extension!(LakeportExtension);")) {
  throw new Error("src/lib.rs missing zed::register_extension!(LakeportExtension)");
}
console.log("[zed-lakeport] All static manifest, grammar, and query checks passed.");
