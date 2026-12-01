import Std.Data.HashMap
import Lean.Data.Json
import LakeportCli.Ffi
import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.WasmCache

namespace LakeportCli.SizeReport

/-! ## Bundle & Native Binary Size Analyzer (`lakeport size`)

Parses WebAssembly binaries directly in Lean (section sizes, function code body sizes,
export/table/elem counts, subsystem attribution via `.wasm.symbols` or `name` section),
measures raw / gzip-9 / brotli-11 wire sizes, and analyzes Linux ELF, Android APK,
macOS Mach-O, and iOS Mach-O artifacts. -/

structure WasmSectionInfo where
  id : Nat
  name : String
  bytes : Nat
  deriving Repr, Inhabited

structure WasmFuncInfo where
  funcIdx : Nat
  name : String
  subsystem : String
  bytes : Nat
  deriving Repr, Inhabited

structure WasmBreakdown where
  rawBytes : Nat
  gzipBytes : Nat
  brotliBytes : Nat
  sections : Array WasmSectionInfo
  numImports : Nat
  numDefinedFuncs : Nat
  numExports : Nat
  tableMaxOrInit : Nat
  elemCount : Nat
  subsystems : Array (String × Nat × Nat) -- (subsystem, funcCount, codeBytes)
  topFunctions : Array WasmFuncInfo
  deriving Repr, Inhabited

private def readUleb128 (bs : ByteArray) (pos0 : Nat) : Nat × Nat := Id.run do
  let mut result : Nat := 0
  let mut shift : Nat := 0
  let mut pos := pos0
  while pos < bs.size do
    let b := (bs.get! pos).toNat
    pos := pos + 1
    result := result ||| ((b &&& 0x7f) <<< shift)
    if (b &&& 0x80) == 0 then
      break
    shift := shift + 7
    if shift >= 63 then break
  return (result, pos)

private def readString (bs : ByteArray) (pos0 : Nat) : String × Nat :=
  let (len, p1) := readUleb128 bs pos0
  let p2 := min bs.size (p1 + len)
  let slice := bs.extract p1 p2
  (String.fromUTF8! slice, p2)

private def sectionNameById (id : Nat) : String :=
  match id with
  | 0 => "custom"
  | 1 => "type"
  | 2 => "import"
  | 3 => "function"
  | 4 => "table"
  | 5 => "memory"
  | 6 => "global"
  | 7 => "export"
  | 8 => "start"
  | 9 => "element"
  | 10 => "code"
  | 11 => "data"
  | 12 => "datacount"
  | 13 => "tag"
  | _ => s!"section_{id}"

/-- Classify a Lean / C / Emscripten symbol into a high-level subsystem bucket. -/
def classifySymbol (sym : String) : String :=
  let s := if sym.startsWith "_" then strDrop sym 1 else sym
  if s.startsWith "l_Init_" || s.startsWith "lp_Init_" || s.startsWith "initialize_Init" ||
     s.startsWith "runtime_initialize_Init" || s.startsWith "builtin_initialize_Init" then
    "Lean Init"
  else if s.startsWith "l_Std_" || s.startsWith "lp_Std_" || s.startsWith "initialize_Std" ||
          s.startsWith "runtime_initialize_Std" || s.startsWith "builtin_initialize_Std" then
    "Lean Std"
  else if s.startsWith "l_Lakeport" || s.startsWith "lp_Lakeport" || s.startsWith "initialize_Lakeport" ||
          s.startsWith "initialize_lakeport" || s.startsWith "l_lakeport" then
    "Lakeport SDK"
  else if s.startsWith "lean_" || s.startsWith "liblean" || s.startsWith "__lean_" then
    "leanrt (C runtime)"
  else if s.startsWith "lp_" || s.startsWith "lpcss_" || s.startsWith "lplayout_" ||
          s.startsWith "lp_render_" || s.startsWith "lakeport_" then
    "lakeport-core C host"
  else if s.startsWith "_ZNSt3__2" || s.startsWith "_ZNKSt3__2" || s.startsWith "_ZT" ||
          s.startsWith "_ZSt" || s.startsWith "__cxa_" || s.startsWith "__gxx_" then
    "libc++ / ABI"
  else if s.startsWith "dlmalloc" || s.startsWith "dlfree" || s.startsWith "dlrealloc" ||
          s.startsWith "malloc" || s.startsWith "free" || s.startsWith "printf" ||
          s.startsWith "vsnprintf" || s.startsWith "strtod" || s.startsWith "emscripten_" ||
          s.startsWith "__wasi_" || s.startsWith "musl_" || s.startsWith "memcpy" ||
          s.startsWith "memmove" || s.startsWith "memset" then
    "libc / Emscripten"
  else if s.startsWith "l_" || s.startsWith "lp_" || s.startsWith "initialize_" then
    "User App (Lean)"
  else
    "Other / Runtime"

private def loadSymbolMap (wasmPath : System.FilePath) (extraSymPath : Option System.FilePath := none) : IO (Std.HashMap Nat String) := do
  let candidates : Array System.FilePath :=
    #[System.FilePath.mk (wasmPath.toString ++ ".symbols")] ++
    (match extraSymPath with | some p => #[p] | none => #[])
  let mut m : Std.HashMap Nat String := {}
  for symPath in candidates do
    if ← symPath.pathExists then
      let text ← IO.FS.readFile symPath
      for line in text.splitOn "\n" do
        let t := strTrim line
        if t.isEmpty then continue
        match t.splitOn ":" with
        | idxStr :: rest =>
          if let some idx := idxStr.toNat? then
            if !m.contains idx then
              m := m.insert idx (":".intercalate rest)
        | _ => pure ()
      if !m.isEmpty then break
  pure m

/-- Measure gzip-9 and brotli-11 sizes for a file (reuses existing `.gz`/`.br` if newer or same mtime). -/
def measureCompressedSizes (p : System.FilePath) : IO (Nat × Nat × Nat) := do
  let raw := (← p.metadata).byteSize.toNat
  let gzPath := System.FilePath.mk (p.toString ++ ".gz")
  let brPath := System.FilePath.mk (p.toString ++ ".br")
  let srcMtime ← Ffi.fileMtimeNs p.toString
  let gz ← do
    if (← gzPath.pathExists) && (← Ffi.fileMtimeNs gzPath.toString) >= srcMtime then
      pure (← gzPath.metadata).byteSize.toNat
    else
      let taskDir ← Toolchain.getTaskDir
      let tmpGz := taskDir / s!"tmp/size-gz-{← IO.Process.getPID}-{← Ffi.nowMs}.gz"
      if let some par := tmpGz.parent then IO.FS.createDirAll par
      try
        Ffi.gzipFile p.toString tmpGz.toString
        let sz := (← tmpGz.metadata).byteSize.toNat
        try IO.FS.removeFile tmpGz catch _ => pure ()
        pure sz
      catch _ =>
        try IO.FS.removeFile tmpGz catch _ => pure ()
        pure 0
  let br ← do
    if (← brPath.pathExists) && (← Ffi.fileMtimeNs brPath.toString) >= srcMtime then
      pure (← brPath.metadata).byteSize.toNat
    else
      let nodeCmd := ((← IO.getEnv "LAKEPORT_NODE").filter (fun s => !(strTrim s).isEmpty)).getD "node"
      let script := "const fs=require('fs'),z=require('zlib');const o=z.brotliCompressSync(fs.readFileSync(process.argv[1]),{params:{[z.constants.BROTLI_PARAM_QUALITY]:11}});console.log(o.length);"
      let r ← try IO.Process.output { cmd := nodeCmd, args := #["-e", script, p.toString] } catch _ => pure { exitCode := 1, stdout := "", stderr := "" }
      if r.exitCode == 0 then pure ((strTrim r.stdout).toNat?.getD 0) else pure 0
  pure (raw, gz, br)

private def parseNameSectionFuncs (bs : ByteArray) (secStart secEnd : Nat) (m0 : Std.HashMap Nat String) : Std.HashMap Nat String := Id.run do
  let mut m := m0
  let mut pos := secStart
  while pos < secEnd do
    let subId := (bs.get! pos).toNat
    pos := pos + 1
    let (subLen, p1) := readUleb128 bs pos
    let subEnd := min secEnd (p1 + subLen)
    if subId == 1 then -- function names subsection
      let (cnt, p2) := readUleb128 bs p1
      let mut fp := p2
      for _ in [0:cnt] do
        if fp >= subEnd then break
        let (idx, p3) := readUleb128 bs fp
        let (nm, p4) := readString bs p3
        if !m.contains idx then
          m := m.insert idx nm
        fp := p4
    pos := subEnd
  return m

/-- Inspect a `.wasm` binary directly in Lean and attribute code bytes to subsystems & top functions. -/
def analyzeWasm (wasmPath : System.FilePath) (topN : Nat := 15) (extraSymPath : Option System.FilePath := none) : IO (Except String WasmBreakdown) := do
  if !(← wasmPath.pathExists) then
    return .error s!"Wasm file not found: {wasmPath}"
  let bs ← IO.FS.readBinFile wasmPath
  if bs.size < 8 || bs.get! 0 != 0x00 || bs.get! 1 != 0x61 || bs.get! 2 != 0x73 || bs.get! 3 != 0x6d then
    return .error s!"Not a valid Wasm binary: {wasmPath}"
  let (rawBytes, gzipBytes, brotliBytes) ← measureCompressedSizes wasmPath
  let mut symMap ← loadSymbolMap wasmPath extraSymPath
  let mut sections : Array WasmSectionInfo := #[]
  let mut numImports : Nat := 0
  let mut numDefinedFuncs : Nat := 0
  let mut numExports : Nat := 0
  let mut tableMaxOrInit : Nat := 0
  let mut elemCount : Nat := 0
  let mut funcSizes : Array (Nat × Nat) := #[] -- (localIdx, bodyBytes)

  let mut pos : Nat := 8
  while pos < bs.size do
    let secId := (bs.get! pos).toNat
    pos := pos + 1
    let (secLen, payloadStart) := readUleb128 bs pos
    let payloadEnd := min bs.size (payloadStart + secLen)
    let mut sName := sectionNameById secId
    if secId == 0 then
      let (cname, pAfterName) := readString bs payloadStart
      sName := s!"custom:{cname}"
      if cname == "name" then
        symMap := parseNameSectionFuncs bs pAfterName payloadEnd symMap
    else if secId == 2 then
      -- Count imported functions specifically (kind == 0)
      let (cnt, p1) := readUleb128 bs payloadStart
      let mut ip := p1
      for _ in [0:cnt] do
        if ip >= payloadEnd then break
        let (_, p2) := readString bs ip
        let (_, p3) := readString bs p2
        if p3 >= payloadEnd then break
        let kind := (bs.get! p3).toNat
        ip := p3 + 1
        if kind == 0 then -- func import
          numImports := numImports + 1
          let (_, p4) := readUleb128 bs ip
          ip := p4
        else if kind == 1 then -- table import: reftype(1) + limits
          ip := ip + 1
          if ip < payloadEnd then
            let flags := (bs.get! ip).toNat; ip := ip + 1
            let (_, p4) := readUleb128 bs ip; ip := p4
            if (flags &&& 1) != 0 then
              let (_, p5) := readUleb128 bs ip; ip := p5
        else if kind == 2 then -- mem import: limits
          if ip < payloadEnd then
            let flags := (bs.get! ip).toNat; ip := ip + 1
            let (_, p4) := readUleb128 bs ip; ip := p4
            if (flags &&& 1) != 0 then
              let (_, p5) := readUleb128 bs ip; ip := p5
        else if kind == 3 then -- global: valtype(1) + mut(1)
          ip := ip + 2
        else if kind == 4 then -- tag: attr(1) + typeidx
          ip := ip + 1
          let (_, p4) := readUleb128 bs ip; ip := p4
        else
          break
    else if secId == 3 then
      let (cnt, _) := readUleb128 bs payloadStart
      numDefinedFuncs := cnt
    else if secId == 4 then
      let (cnt, p1) := readUleb128 bs payloadStart
      if cnt > 0 && p1 + 2 <= payloadEnd then
        let flags := (bs.get! (p1 + 1)).toNat
        let (initSz, p2) := readUleb128 bs (p1 + 2)
        if (flags &&& 1) != 0 then
          let (maxSz, _) := readUleb128 bs p2
          tableMaxOrInit := maxSz
        else
          tableMaxOrInit := initSz
    else if secId == 7 then
      let (cnt, _) := readUleb128 bs payloadStart
      numExports := cnt
    else if secId == 9 then
      let (cnt, _) := readUleb128 bs payloadStart
      elemCount := cnt
    else if secId == 10 then
      let (cnt, p1) := readUleb128 bs payloadStart
      let mut cp := p1
      for i in [0:cnt] do
        if cp >= payloadEnd then break
        let (bodyLen, bodyStart) := readUleb128 bs cp
        funcSizes := funcSizes.push (i, bodyLen)
        cp := min payloadEnd (bodyStart + bodyLen)

    sections := sections.push { id := secId, name := sName, bytes := secLen }
    pos := payloadEnd

  let mut bucketCounts : Std.HashMap String (Nat × Nat) := {}
  let mut funcs : Array WasmFuncInfo := #[]
  for (localIdx, bodyBytes) in funcSizes do
    let fIdx := numImports + localIdx
    let nm := symMap.getD fIdx s!"func[{fIdx}]"
    let sub := classifySymbol nm
    let (c0, b0) := bucketCounts.getD sub (0, 0)
    bucketCounts := bucketCounts.insert sub (c0 + 1, b0 + bodyBytes)
    funcs := funcs.push { funcIdx := fIdx, name := nm, subsystem := sub, bytes := bodyBytes }

  let sortedBuckets := bucketCounts.toArray.qsort (fun a b => a.2.2 > b.2.2)
  let subsystems := sortedBuckets.map fun (k, c, b) => (k, c, b)
  let sortedFuncs := funcs.qsort (fun a b => a.bytes > b.bytes)
  let topFunctions := sortedFuncs.extract 0 (min topN sortedFuncs.size)

  return .ok {
    rawBytes, gzipBytes, brotliBytes, sections,
    numImports, numDefinedFuncs, numExports, tableMaxOrInit, elemCount,
    subsystems, topFunctions
  }

private def fmtKiB (bytes : Nat) : String :=
  let tenths := (bytes * 10 + 512) / 1024
  s!"{tenths / 10}.{tenths % 10} KiB"

private def fmtMiB (bytes : Nat) : String :=
  let hundredths := (bytes * 100 + 524288) / 1048576
  let frac := hundredths % 100
  let pad := if frac < 10 then "0" else ""
  s!"{hundredths / 100}.{pad}{frac} MiB"

private def fmtSize (bytes : Nat) : String :=
  if bytes >= 1048576 then s!"{fmtMiB bytes} ({bytes} B)"
  else if bytes >= 1024 then s!"{fmtKiB bytes} ({bytes} B)"
  else s!"{bytes} B"

private def pctStr (part total : Nat) : String :=
  if total == 0 then "0.0%"
  else
    let tenths := (part * 1000 + total / 2) / total
    s!"{tenths / 10}.{tenths % 10}%"

/-- Analyze an ELF binary via `readelf -S` and `nm --size-sort`. -/
private def analyzeElfBinary (binPath : System.FilePath) (topN : Nat) : IO Lean.Json := do
  let rawBytes := (← binPath.metadata).byteSize.toNat
  let mut topSyms : Array Lean.Json := #[]
  let mut subTotals : Std.HashMap String (Nat × Nat) := {}
  let nmBin := ((← Toolchain.resolvePinnedLlvmTool "llvm-nm").map (·.toString)).getD "/usr/bin/nm"
  let rNm ← IO.Process.output { cmd := nmBin, args := #["--defined-only", "--size-sort", "-r", "-t", "d", binPath.toString] }
  if rNm.exitCode == 0 then
    let mut shown : Nat := 0
    for line in rNm.stdout.splitOn "\n" do
      let parts := (strTrim line).splitOn " " |>.filter (fun s => !s.isEmpty)
      match parts with
      | [szStr, _kind, sym] =>
        if let some sz := szStr.toNat? then
          let sub := classifySymbol sym
          let (c0, b0) := subTotals.getD sub (0, 0)
          subTotals := subTotals.insert sub (c0 + 1, b0 + sz)
          if shown < topN then
            topSyms := topSyms.push (Lean.Json.mkObj [("symbol", .str sym), ("subsystem", .str sub), ("bytes", .num sz)])
            shown := shown + 1
      | _ => pure ()
  let readelfBin := ((← Toolchain.resolvePinnedLlvmTool "llvm-readelf").map (·.toString)).getD "/usr/bin/readelf"
  let rSec ← IO.Process.output { cmd := readelfBin, args := #["-W", "-S", binPath.toString] }
  let mut sections : Array Lean.Json := #[]
  if rSec.exitCode == 0 then
    for line in rSec.stdout.splitOn "\n" do
      let t := strTrim line
      if t.startsWith "[" && !t.startsWith "[Nr]" then
        let afterBr := (t.splitOn "]").drop 1 |> "]".intercalate |> strTrim
        let cols := afterBr.splitOn " " |>.filter (fun s => !s.isEmpty)
        if cols.length >= 5 then
          let sname := cols[0]!
          let hexSz := cols[4]!
          let sz := hexSz.foldl (fun acc c =>
            let d :=
              if '0' <= c && c <= '9' then c.toNat - '0'.toNat
              else if 'a' <= c && c <= 'f' then c.toNat - 'a'.toNat + 10
              else if 'A' <= c && c <= 'F' then c.toNat - 'A'.toNat + 10
              else 0
            acc * 16 + d) 0
          if sz > 0 then
            sections := sections.push (Lean.Json.mkObj [("name", .str sname), ("bytes", .num sz)])
  let subsSorted := subTotals.toArray.qsort (fun a b => a.2.2 > b.2.2)
  pure <| Lean.Json.mkObj [
    ("path", .str binPath.toString),
    ("format", .str "elf"),
    ("raw_bytes", .num rawBytes),
    ("stripped", .bool (rNm.exitCode != 0 || topSyms.isEmpty)),
    ("sections", .arr sections),
    ("subsystems", .arr (subsSorted.map fun (k, c, b) => Lean.Json.mkObj [("name", .str k), ("symbols", .num c), ("bytes", .num b)])),
    ("top_symbols", .arr topSyms)
  ]

/-- Analyze an Android APK via `Ffi.zipReadEntries`. -/
private def analyzeAndroidApk (apkPath : System.FilePath) (topN : Nat) : IO Lean.Json := do
  let rawBytes := (← apkPath.metadata).byteSize.toNat
  let entries ← Ffi.zipReadEntries apkPath
  let sorted := entries.qsort (fun a b => a.compSize > b.compSize)
  let topEntries := sorted.extract 0 (min topN sorted.size)
  let mut nativeRaw : Nat := 0
  let mut nativeComp : Nat := 0
  let mut dexComp : Nat := 0
  for e in entries do
    if e.name.endsWith ".so" then
      nativeRaw := nativeRaw + e.uncompSize
      nativeComp := nativeComp + e.compSize
    else if e.name.endsWith ".dex" then
      dexComp := dexComp + e.compSize
  pure <| Lean.Json.mkObj [
    ("path", .str apkPath.toString),
    ("format", .str "apk"),
    ("raw_bytes", .num rawBytes),
    ("entry_count", .num entries.size),
    ("native_so_uncompressed_bytes", .num nativeRaw),
    ("native_so_compressed_bytes", .num nativeComp),
    ("dex_compressed_bytes", .num dexComp),
    ("top_entries", .arr (topEntries.map fun e => Lean.Json.mkObj [
      ("name", .str e.name), ("compressed_bytes", .num e.compSize), ("uncompressed_bytes", .num e.uncompSize)
    ]))
  ]

/-- Analyze a Mach-O executable (macOS / iOS) via `llvm-size -m` if available. -/
private def analyzeMachOBinary (binPath : System.FilePath) : IO Lean.Json := do
  let rawBytes := (← binPath.metadata).byteSize.toNat
  let mut sizeSummary := ""
  if let some llvmSize ← Toolchain.resolvePinnedLlvmTool "llvm-size" then
    let r ← IO.Process.output { cmd := llvmSize.toString, args := #["-m", binPath.toString] }
    if r.exitCode == 0 then
      sizeSummary := strTake r.stdout 2000
  pure <| Lean.Json.mkObj [
    ("path", .str binPath.toString),
    ("format", .str "mach-o"),
    ("raw_bytes", .num rawBytes),
    ("segments_summary", .str sizeSummary)
  ]

private def collectWebArtifacts (webDir : System.FilePath) : IO (Array (String × Nat × Nat × Nat)) := do
  let mut out : Array (String × Nat × Nat × Nat) := #[]
  let files := #["wasm/app_lp2.wasm", "wasm/app_lp2.js", "app_lp2.wasm", "app_lp2.js", "bundle.css", "index.html", "hydration-manifest.json"]
  for f in files do
    let p := webDir / f
    if ← p.pathExists then
      let (raw, gz, br) ← measureCompressedSizes p
      out := out.push (f, raw, gz, br)
  let rtDir := webDir / "runtime"
  if ← rtDir.pathExists then
    let ents ← rtDir.readDir
    let names := Toolchain.sortByteOrder (ents.map (·.fileName))
    for nm in names do
      if nm.endsWith ".mjs" || nm.endsWith ".js" then
        let (raw, gz, br) ← measureCompressedSizes (rtDir / nm)
        out := out.push (s!"runtime/{nm}", raw, gz, br)
  pure out

private def findFirstFileMatching (dir : System.FilePath) (pred : String → Bool) : IO (Option System.FilePath) := do
  if !(← dir.pathExists) then return none
  let ents ← dir.readDir
  for e in ents do
    if pred e.fileName then
      return some e.path
  return none

/-- Entry point for `lakeport size <project-dir> [--target web|linux|android|macos|ios|all] [--json] [--top N] [--budget-kb N]`. -/
def runSizeCmd (args : List String) : IO UInt32 := do
  let mut projDir : Option System.FilePath := none
  let mut target : String := "web"
  let mut jsonOut : Bool := false
  let mut topN : Nat := 15
  let mut budgetKb : Option Nat := none

  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--json" :: tail =>
      jsonOut := true
      rest := tail
    | "--target" :: t :: tail =>
      target := t
      rest := tail
    | "--top" :: n :: tail =>
      topN := n.toNat?.getD 15
      rest := tail
    | "--budget-kb" :: n :: tail =>
      budgetKb := n.toNat?
      rest := tail
    | a :: tail =>
      if a.startsWith "--" then
        throw <| IO.userError s!"unknown flag for `lakeport size`: {a}"
      else if projDir.isNone then
        projDir := some (System.FilePath.mk a)
      rest := tail
    | [] => break

  let root := projDir.getD (System.FilePath.mk ".")
  let distDir := root / "dist"
  if !(← distDir.pathExists) then
    IO.eprintln s!"error: no dist/ directory in {root}. Run `lakeport build` first."
    return 1

  let mut reportFields : Array (String × Lean.Json) := #[
    ("schema", .str "lakeport-size-report/1"),
    ("project", .str root.toString),
    ("target", .str target)
  ]
  let mut budgetExceeded := false
  let mut totalWebGzip : Nat := 0
  let mut totalWebBrotli : Nat := 0
  let mut totalWebRaw : Nat := 0

  -- Web target
  if target == "web" || target == "all" then
    let webDir := distDir / "web"
    let wasmPath ← do
      if ← (webDir / "wasm/app_lp2.wasm").pathExists then pure (webDir / "wasm/app_lp2.wasm")
      else pure (webDir / "app_lp2.wasm")
    let auxSym ← do
      let p1 := root / ".lakeport/build/web/link-aux/app_lp2.js.symbols"
      if ← p1.pathExists then pure p1
      else pure (root / ".lakeport/build/link-aux/app_lp2.js.symbols")
    if ← wasmPath.pathExists then
      let arts ← collectWebArtifacts webDir
      for (_, r, g, b) in arts do
        totalWebRaw := totalWebRaw + r
        totalWebGzip := totalWebGzip + g
        totalWebBrotli := totalWebBrotli + b
      match ← analyzeWasm wasmPath topN (some auxSym) with
      | .error e =>
        IO.eprintln s!"error: {e}"
        return 1
      | .ok wb =>
        let webJson := Lean.Json.mkObj [
          ("wasm_raw_bytes", .num wb.rawBytes),
          ("wasm_gzip_bytes", .num wb.gzipBytes),
          ("wasm_brotli_bytes", .num wb.brotliBytes),
          ("total_raw_bytes", .num totalWebRaw),
          ("total_gzip_bytes", .num totalWebGzip),
          ("total_brotli_bytes", .num totalWebBrotli),
          ("imports", .num wb.numImports),
          ("defined_functions", .num wb.numDefinedFuncs),
          ("exports", .num wb.numExports),
          ("indirect_table_size", .num wb.tableMaxOrInit),
          ("elem_segments", .num wb.elemCount),
          ("artifacts", .arr (arts.map fun (n, r, g, b) => Lean.Json.mkObj [
            ("file", .str n), ("raw_bytes", .num r), ("gzip_bytes", .num g), ("brotli_bytes", .num b)
          ])),
          ("sections", .arr (wb.sections.map fun s => Lean.Json.mkObj [
            ("id", .num s.id), ("name", .str s.name), ("bytes", .num s.bytes)
          ])),
          ("subsystems", .arr (wb.subsystems.map fun (name, cnt, bytes) => Lean.Json.mkObj [
            ("name", .str name), ("functions", .num cnt), ("code_bytes", .num bytes)
          ])),
          ("top_functions", .arr (wb.topFunctions.map fun f => Lean.Json.mkObj [
            ("index", .num f.funcIdx), ("name", .str f.name), ("subsystem", .str f.subsystem), ("code_bytes", .num f.bytes)
          ]))
        ]
        reportFields := reportFields.push ("web", webJson)
        if let some bkb := budgetKb then
          if wb.gzipBytes > bkb * 1024 then
            budgetExceeded := true
        if !jsonOut then
          IO.println s!"=== Lakeport Web Bundle Size Report ({webDir}) ==="
          IO.println ""
          IO.println "Artifacts:"
          for (n, r, g, b) in arts do
            IO.println s!"  {n}: raw {fmtSize r} | gzip {fmtSize g} | brotli {fmtSize b}"
          IO.println s!"  TOTAL: raw {fmtSize totalWebRaw} | gzip {fmtSize totalWebGzip} | brotli {fmtSize totalWebBrotli}"
          IO.println ""
          IO.println s!"Wasm Structure: {wb.numDefinedFuncs} defined funcs, {wb.numImports} imports, {wb.numExports} exports, table={wb.tableMaxOrInit}"
          IO.println "Sections:"
          for s in wb.sections do
            IO.println s!"  {s.name}: {fmtSize s.bytes} ({pctStr s.bytes wb.rawBytes})"
          let totalCode := wb.subsystems.foldl (fun acc (_, _, b) => acc + b) 0
          IO.println ""
          IO.println "Code Breakdown by Subsystem:"
          for (name, cnt, bytes) in wb.subsystems do
            IO.println s!"  {name}: {fmtSize bytes} ({pctStr bytes totalCode}, {cnt} funcs)"
          if !wb.topFunctions.isEmpty then
            IO.println ""
            IO.println s!"Top {wb.topFunctions.size} Largest Wasm Functions:"
            for f in wb.topFunctions do
              IO.println s!"  {fmtSize f.bytes}  [{f.subsystem}]  {f.name}"
    else if target == "web" then
      IO.eprintln s!"error: no web bundle at {wasmPath}"
      return 1

  -- Linux target
  if target == "linux" || target == "all" then
    let linuxDir := distDir / "linux"
    if let some bin ← findFirstFileMatching linuxDir (fun n => !n.endsWith ".json" && !n.endsWith ".sha256" && !n.endsWith ".gz") then
      if !(← bin.isDir) then
        let lj ← analyzeElfBinary bin topN
        reportFields := reportFields.push ("linux", lj)
        if !jsonOut then
          let raw := (lj.getObjValAs? Nat "raw_bytes").toOption.getD 0
          IO.println ""
          IO.println s!"=== Lakeport Linux Binary ({bin}) ==="
          IO.println s!"  Size: {fmtSize raw}"

  -- Android target
  if target == "android" || target == "all" then
    let androidDir := distDir / "android"
    if let some apk ← findFirstFileMatching androidDir (fun n => n.endsWith ".apk") then
      let aj ← analyzeAndroidApk apk topN
      reportFields := reportFields.push ("android", aj)
      if !jsonOut then
        let raw := (aj.getObjValAs? Nat "raw_bytes").toOption.getD 0
        let soRaw := (aj.getObjValAs? Nat "native_so_uncompressed_bytes").toOption.getD 0
        let soComp := (aj.getObjValAs? Nat "native_so_compressed_bytes").toOption.getD 0
        IO.println ""
        IO.println s!"=== Lakeport Android APK ({apk}) ==="
        IO.println s!"  APK Size: {fmtSize raw} | Native .so: {fmtSize soRaw} raw / {fmtSize soComp} compressed"

  -- macOS target
  if target == "macos" || target == "all" then
    let macDir := distDir / "macos"
    if let some appBundle ← findFirstFileMatching macDir (fun n => n.endsWith ".app") then
      let macosBinDir := appBundle / "Contents/MacOS"
      if let some bin ← findFirstFileMatching macosBinDir (fun _ => true) then
        let mj ← analyzeMachOBinary bin
        reportFields := reportFields.push ("macos", mj)
        if !jsonOut then
          let raw := (mj.getObjValAs? Nat "raw_bytes").toOption.getD 0
          IO.println ""
          IO.println s!"=== Lakeport macOS Binary ({bin}) ==="
          IO.println s!"  Size: {fmtSize raw}"

  -- iOS target
  if target == "ios" || target == "all" then
    let iosDir := distDir / "ios"
    if let some appBundle ← findFirstFileMatching iosDir (fun n => n.endsWith ".app") then
      let baseName := strTake (appBundle.fileName.getD "") ((appBundle.fileName.getD "").length - 4)
      let cand := appBundle / baseName
      let binOpt ← if ← cand.pathExists then pure (some cand) else do
        let mut best : Option (System.FilePath × Nat) := none
        for e in (← appBundle.readDir) do
          let n := e.fileName
          if !(← e.path.isDir) &&
              !n.endsWith ".plist" && !n.endsWith ".json" && !n.endsWith ".lpcss" &&
              !n.endsWith ".nib" && !n.startsWith "_" && !n.endsWith ".png" &&
              !n.endsWith ".car" && !n.endsWith ".mobileprovision" && !n.endsWith ".ttf" then
            let sz := (← IO.FS.readBinFile e.path).size
            match best with
            | none => best := some (e.path, sz)
            | some (_, bsz) => if sz > bsz then best := some (e.path, sz)
        pure (best.map (·.1))
      if let some bin := binOpt then
        if !(← bin.isDir) then
          let ij ← analyzeMachOBinary bin
          reportFields := reportFields.push ("ios", ij)
          if !jsonOut then
            let raw := (ij.getObjValAs? Nat "raw_bytes").toOption.getD 0
            IO.println ""
            IO.println s!"=== Lakeport iOS Binary ({bin}) ==="
            IO.println s!"  Size: {fmtSize raw}"

  if let some bkb := budgetKb then
    reportFields := reportFields.push ("budget_kb", .num bkb)
    reportFields := reportFields.push ("budget_exceeded", .bool budgetExceeded)

  if jsonOut then
    IO.println (Lean.Json.pretty (Lean.Json.mkObj reportFields.toList))
  if budgetExceeded then
    IO.eprintln s!"error: Web Wasm gzip size exceeded budget ({budgetKb.getD 0} KiB)"
    return 1
  return 0

end LakeportCli.SizeReport
