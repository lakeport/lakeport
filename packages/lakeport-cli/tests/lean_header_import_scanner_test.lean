import Lean
import LakeportCli.Build.LeanCompile

/-!
# Focused Differential Regression Suite for `LakeportCli.Build.parseLeanHeaderInfo` / `scanLeanHeaderImports`

Verifies exact parity between `LakeportCli.Build.parseLeanHeaderInfo` (backed by pinned
`Lean.Parser.parseHeader`) and direct `Lean.Parser.parseHeader` / `Lean.Elab.HeaderSyntax`
extraction across Lean 4.35 header syntax forms:
- `module`, `prelude`, `public import`, `meta import`, `public meta import`, `import all`
- line comments and arbitrarily nested block comments between modifiers/keywords/idents
- newline-split modifiers (`public\nimport`, `public\nmeta\nimport\nMod`, `import all\nMod`)
- consecutive imports on one line (`import A import B`, `public import A public import B`)
- single-line `module public import Mod` and `import A def x := 1` (exact header/body boundary)
- guillemet-escaped identifiers (`import «DepA»`, `import Sub.«Mod»`, `import Sub.«def»`, `import «Dep Space»`) and Unicode (`import Dep_α`)
- module doc and doc comment boundaries (including same-line doc comment before `def`)
- harmless body comments and string literals mentioning `import Fake`
- non-module files containing `module` in body expressions (no false `isModule = true`)
- malformed/incomplete headers (empty doc comment before import, trailing dot `import Foo.`, dangling `import`)
-/

open Lean
open LakeportCli.Build

private def check (label : String) (cond : Bool) : IO Unit := do
  if !cond then
    throw <| IO.userError s!"FAIL [{label}]"

private def officialHeaderModsAndFlag (src : String) (fname : String) : IO (Bool × Array String) := do
  let inputCtx := Parser.mkInputContext src fname
  let (header, _, _) ← Parser.parseHeader inputCtx
  let mut isMod := false
  let mut mods : Array String := #[]
  if let `(Parser.Module.header| $[module%$modTk?]? $[prelude]? $importsStx*) := header then
    isMod := modTk?.isSome
    for impStx in importsStx do
      if let `(Parser.Module.import| $[public]? $[meta]? import $[all]? $mod) := impStx then
        let id := mod.getId
        if !id.isAnonymous then
          mods := mods.push (id.toStringWithSep "." false)
  return (isMod, mods)

private def assertHeaderCase
    (label src : String)
    (wantIsMod : Bool)
    (wantMods : Array String) : IO Unit := do
  let info ← parseLeanHeaderInfo src (label ++ ".lean")
  let gotMods := info.imports.map (·.1)
  let scanMods := (← scanLeanHeaderImports src (label ++ ".lean")).map (·.1)
  let (offIsMod, offMods) ← officialHeaderModsAndFlag src (label ++ ".lean")
  check s!"{label}: isModule={info.isModule} expected={wantIsMod}" (info.isModule == wantIsMod)
  check s!"{label}: mods={repr gotMods} expected={repr wantMods}" (gotMods == wantMods)
  check s!"{label}: scanLeanHeaderImports matches parseLeanHeaderInfo" (scanMods == gotMods)
  check s!"{label}: parity with official parseHeader isModule" (info.isModule == offIsMod)
  check s!"{label}: parity with official parseHeader mods" (gotMods == offMods)
  for (_, line, col) in info.imports do
    check s!"{label}: 1-based line >= 1" (line >= 1)
    check s!"{label}: 1-based col >= 1" (col >= 1)

def main : IO Unit := do
  let cases : Array (String × String × Bool × Array String) := #[
    ("empty", "", false, #[]),
    ("comments_only", "-- line\n/- nested /- block -/ -/\n", false, #[]),
    ("basic_import", "import DepA\ndef x := aVal\n", false, #["DepA"]),
    ("module_only", "module\npublic def x := 1\n", true, #[]),
    ("module_public_import", "module\npublic import ModA\npublic def x := maVal\n", true, #["ModA"]),
    ("module_meta_import", "module\nmeta import ModA\npublic def x : Nat := 1\n", true, #["ModA"]),
    ("module_public_meta_import", "module\npublic meta import ModA\npublic def x : Nat := 1\n", true, #["ModA"]),
    ("module_import_all", "module\nimport all ModPriv\ndef x := privVal\n", true, #["ModPriv"]),
    ("prelude_import", "prelude\nimport Init.Prelude\nimport DepA\ndef x := aVal\n", false, #["Init.Prelude", "DepA"]),
    ("public_block_comment_import",
      "module\npublic /- comment -/ import ModA\npublic def x := maVal\n",
      true, #["ModA"]),
    ("public_nested_block_comment_import",
      "module\npublic /- outer /- inner -/ outer -/ import ModA\npublic def x := maVal\n",
      true, #["ModA"]),
    ("public_meta_block_comment_import",
      "module\npublic /- c1 -/ meta /- c2 -/ import /- c3 -/ ModA\npublic def x : Nat := 1\n",
      true, #["ModA"]),
    ("public_line_comment_import",
      "module\npublic -- line comment\nimport ModA\npublic def x := maVal\n",
      true, #["ModA"]),
    ("public_newline_import",
      "module\npublic\nimport ModA\npublic def x := maVal\n",
      true, #["ModA"]),
    ("public_meta_newline_import",
      "module\npublic\nmeta\nimport\nModA\npublic def x : Nat := 1\n",
      true, #["ModA"]),
    ("meta_newline_import",
      "module\nmeta\nimport ModA\npublic def x : Nat := 1\n",
      true, #["ModA"]),
    ("import_newline_mod",
      "import\nDepA\ndef x := aVal\n",
      false, #["DepA"]),
    ("import_all_newline_mod",
      "module\nimport all\nModPriv\ndef x := privVal\n",
      true, #["ModPriv"]),
    ("consecutive_imports_one_line",
      "import DepA import DepB\ndef x := aVal + bVal\n",
      false, #["DepA", "DepB"]),
    ("consecutive_public_imports_one_line",
      "module\npublic import ModA public import ModB\npublic def x := maVal + mbVal\n",
      true, #["ModA", "ModB"]),
    ("import_and_body_same_line",
      "import DepA def x := aVal\n",
      false, #["DepA"]),
    ("module_and_import_same_line",
      "module public import ModA\npublic def x := maVal\n",
      true, #["ModA"]),
    ("guillemet_ident_plain",
      "import «DepA»\ndef x := aVal\n",
      false, #["DepA"]),
    ("guillemet_dotted_mod",
      "import Sub.«Mod»\ndef x := subVal\n",
      false, #["Sub.Mod"]),
    ("guillemet_keyword_segment",
      "import Sub.«def»\ndef x := 1\n",
      false, #["Sub.def"]),
    ("guillemet_space_mod",
      "import «Dep Space»\ndef x := spaceVal\n",
      false, #["Dep Space"]),
    ("unicode_ident",
      "import Dep_α\ndef x := alphaVal\n",
      false, #["Dep_α"]),
    ("module_doc_boundary",
      "import DepA\n/-! Module doc mentioning import FakeMod -/\ndef x := aVal\n",
      false, #["DepA"]),
    ("doc_comment_boundary",
      "import DepA\n/-- Doc comment mentioning import FakeMod -/\ndef x := aVal\n",
      false, #["DepA"]),
    ("doc_comment_same_line_after_import",
      "import DepA /-- doc -/ def x := aVal\n",
      false, #["DepA"]),
    ("doc_comment_empty_before_import",
      "/--/\nimport DepA\ndef x := aVal\n",
      false, #[]),
    ("plain_block_comment_before_import",
      "/- ok -/\nimport DepA\ndef x := aVal\n",
      false, #["DepA"]),
    ("body_strings_and_comments",
      "import DepA\n-- import FakeLine\n/- import FakeBlock -/\ndef s : String := \"import FakeStr\\npublic import FakeStr2\"\ndef x := aVal\n",
      false, #["DepA"]),
    ("public_section_boundary",
      "module\npublic import ModA\npublic section\ndef x := maVal\n",
      true, #["ModA"]),
    ("meta_def_boundary",
      "module\npublic import ModA\nmeta def m : Nat := 1\n",
      true, #["ModA"]),
    ("body_module_ident_not_split_module",
      "import DepA\ndef f (x : Nat) : Nat :=\n  let module := x\n  module\n",
      false, #["DepA"]),
    ("import_block_comment_mod",
      "import /- c -/ DepA\ndef x := aVal\n",
      false, #["DepA"]),
    ("trailing_dot_malformed",
      "import Foo.\ndef x := 1\n",
      false, #[]),
    ("dangling_import_eof",
      "import\n",
      false, #[])
  ]

  for (label, src, wantMod, wantMods) in cases do
    assertHeaderCase label src wantMod wantMods

  -- Verify exact 1-based line/column positions on multi-line comment/newline header
  let posInfo ← parseLeanHeaderInfo "module\npublic /- c -/ import ModA\npublic\nmeta\nimport\nModB\npublic def x := 1\n" "pos.lean"
  check "posInfo isModule" posInfo.isModule
  check s!"posInfo exact positions: {repr posInfo.imports}"
    (posInfo.imports == #[("ModA", 2, 23), ("ModB", 6, 1)])

  IO.println s!"PASS lean_header_import_scanner_test: {cases.size} differential header cases + position check matched official Lean.Parser.parseHeader"
