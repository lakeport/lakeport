import LakeportCli.Types
import LakeportCli.Toolchain
import LakeportCli.CssParser

namespace LakeportCli.Utilities

/-! ## Screens, Pseudo-State Variants, & Design-System Scales -/

def screens : Array (String × Nat) := #[
  ("sm", 640), ("md", 768), ("lg", 1024), ("xl", 1280), ("2xl", 1536)
]

def states : Array (String × String) := #[
  ("hover", ":hover"),
  ("focus", ":focus"),
  ("focus-visible", ":focus-visible"),
  ("active", ":active"),
  ("disabled", ":disabled")
]

private def shades : Array String := #[
  "50", "100", "200", "300", "400", "500", "600", "700", "800", "900", "950"
]

private def paletteRows : Array (String × String) := #[
  ("slate",   "f8fafc f1f5f9 e2e8f0 cbd5e1 94a3b8 64748b 475569 334155 1e293b 0f172a 020617"),
  ("gray",    "f9fafb f3f4f6 e5e7eb d1d5db 9ca3af 6b7280 4b5563 374151 1f2937 111827 030712"),
  ("red",     "fef2f2 fee2e2 fecaca fca5a5 f87171 ef4444 dc2626 b91c1c 991b1b 7f1d1d 450a0a"),
  ("orange",  "fff7ed ffedd5 fed7aa fdba74 fb923c f97316 ea580c c2410c 9a3412 7c2d12 431407"),
  ("amber",   "fffbeb fef3c7 fde68a fcd34d fbbf24 f59e0b d97706 b45309 92400e 78350f 451a03"),
  ("yellow",  "fefce8 fef9c3 fef08a fde047 facc15 eab308 ca8a04 a16207 854d0e 713f12 422006"),
  ("green",   "f0fdf4 dcfce7 bbf7d0 86efac 4ade80 22c55e 16a34a 15803d 166534 14532d 052e16"),
  ("emerald", "ecfdf5 d1fae5 a7f3d0 6ee7b7 34d399 10b981 059669 047857 065f46 064e3b 022c22"),
  ("teal",    "f0fdfa ccfbf1 99f6e4 5eead4 2dd4bf 14b8a6 0d9488 0f766e 115e59 134e4a 042f2e"),
  ("sky",     "f0f9ff e0f2fe bae6fd 7dd3fc 38bdf8 0ea5e9 0284c7 0369a1 075985 0c4a6e 082f49"),
  ("blue",    "eff6ff dbeafe bfdbfe 93c5fd 60a5fa 3b82f6 2563eb 1d4ed8 1e40af 1e3a8a 172554"),
  ("indigo",  "eef2ff e0e7ff c7d2fe a5b4fc 818cf8 6366f1 4f46e5 4338ca 3730a3 312e81 1e1b4b"),
  ("violet",  "f5f3ff ede9fe ddd6fe c4b5fd a78bfa 8b5cf6 7c3aed 6d28d9 5b21b6 4c1d95 2e1065"),
  ("purple",  "faf5ff f3e8ff e9d5ff d8b4fe c084fc a855f7 9333ea 7e22ce 6b21a8 581c87 3b0764"),
  ("pink",    "fdf2f8 fce7f3 fbcfe8 f9a8d4 f472b6 ec4899 db2777 be185d 9d174d 831843 500724"),
  ("rose",    "fff1f2 ffe4e6 fecdd3 fda4af fb7185 f43f5e e11d48 be123c 9f1239 881337 4c0519")
]

def lookupBuiltinColor (name : String) : Option String := Id.run do
  match name with
  | "white" => return some "#ffffff"
  | "black" => return some "#000000"
  | "transparent" => return some "transparent"
  | "current" => return some "currentColor"
  | "inherit" => return some "inherit"
  | _ =>
    if let [fam, sh] := name.splitOn "-" then
      if let some (_, hexRow) := paletteRows.find? (fun (k, _) => k == fam) then
        if let some sIdx := shades.findIdx? (· == sh) then
          let hexes := (hexRow.splitOn " ").toArray
          if sIdx < hexes.size then
            return some ("#" ++ hexes[sIdx]!)
    return none

private def fontSizes : Array (String × String × String) := #[
  ("xs",   ("0.75rem", "1rem")),
  ("sm",   ("0.875rem", "1.25rem")),
  ("base", ("1rem", "1.5rem")),
  ("lg",   ("1.125rem", "1.75rem")),
  ("xl",   ("1.25rem", "1.75rem")),
  ("2xl",  ("1.5rem", "2rem")),
  ("3xl",  ("1.875rem", "2.25rem")),
  ("4xl",  ("2.25rem", "2.5rem")),
  ("5xl",  ("3rem", "1")),
  ("6xl",  ("3.75rem", "1"))
]

private def weights : Array (String × String) := #[
  ("thin", "100"), ("extralight", "200"), ("light", "300"),
  ("normal", "400"), ("medium", "500"), ("semibold", "600"),
  ("bold", "700"), ("extrabold", "800"), ("black", "900")
]

private def radii : Array (String × String) := #[
  ("none", "0px"), ("xs", "0.125rem"), ("sm", "0.25rem"), ("", "0.25rem"),
  ("md", "0.375rem"), ("lg", "0.5rem"), ("xl", "0.75rem"),
  ("2xl", "1rem"), ("3xl", "1.5rem"), ("full", "9999px")
]

private def shadows : Array (String × String) := #[
  ("2xs",  "0 1px rgba(0, 0, 0, 0.05)"),
  ("xs",   "0 1px 2px 0 rgba(0, 0, 0, 0.05)"),
  ("sm",   "0 1px 3px 0 rgba(0, 0, 0, 0.1), 0 1px 2px -1px rgba(0, 0, 0, 0.1)"),
  ("",     "0 1px 3px 0 rgba(0, 0, 0, 0.1), 0 1px 2px -1px rgba(0, 0, 0, 0.1)"),
  ("md",   "0 4px 6px -1px rgba(0, 0, 0, 0.1), 0 2px 4px -2px rgba(0, 0, 0, 0.1)"),
  ("lg",   "0 10px 15px -3px rgba(0, 0, 0, 0.1), 0 4px 6px -4px rgba(0, 0, 0, 0.1)"),
  ("xl",   "0 20px 25px -5px rgba(0, 0, 0, 0.1), 0 8px 10px -6px rgba(0, 0, 0, 0.1)"),
  ("2xl",  "0 25px 50px -12px rgba(0, 0, 0, 0.25)"),
  ("none", "0 0 rgba(0, 0, 0, 0)")
]

private def maxWidths : Array (String × String) := #[
  ("xs", "20rem"), ("sm", "24rem"), ("md", "28rem"), ("lg", "32rem"),
  ("xl", "36rem"), ("2xl", "42rem"), ("3xl", "48rem"), ("4xl", "56rem"),
  ("5xl", "64rem"), ("6xl", "72rem"), ("7xl", "80rem"), ("full", "100%"),
  ("none", "none"), ("min", "min-content"), ("max", "max-content"), ("fit", "fit-content"),
  ("prose", "65ch"), ("screen-sm", "640px"), ("screen-md", "768px"),
  ("screen-lg", "1024px"), ("screen-xl", "1280px")
]

private def leadings : Array (String × String) := #[
  ("none", "1"), ("tight", "1.25"), ("snug", "1.375"),
  ("normal", "1.5"), ("relaxed", "1.625"), ("loose", "2")
]

private def trackings : Array (String × String) := #[
  ("tighter", "-0.05em"), ("tight", "-0.025em"), ("normal", "0em"),
  ("wide", "0.025em"), ("wider", "0.05em"), ("widest", "0.1em")
]

/-! ## Exact Fixed-Point Formatting & Arbitrary `[...]` Value Parsing -/

@[inline] private def isAllDigits (s : String) : Bool :=
  !s.isEmpty && s.all (fun c => c >= '0' && c <= '9')

private def padLeftZeros (s : String) (width : Nat) : String :=
  if s.length >= width then s
  else String.ofList (List.replicate (width - s.length) '0') ++ s

private def stripTrailingFraction (intPart fracPart : String) : String :=
  let trimmed := strDropRightWhile fracPart (· == '0')
  if trimmed.isEmpty then intPart else s!"{intPart}.{trimmed}"

/-- Format `scaled / 10^decimals` with trailing zeroes and decimal point stripped. -/
private def formatScaledNat (scaled : Nat) (decimals : Nat) : String :=
  let base := 10 ^ decimals
  let intPart := toString (scaled / base)
  if decimals == 0 then intPart
  else
    let remPart := padLeftZeros (toString (scaled % base)) decimals
    stripTrailingFraction intPart remPart

/-- Parse Tailwind spacing step `[0-9]+(\.[05])?`, returning `2 * n` (`halfSteps : Nat`). -/
private def parseSpacingHalfSteps? (s : String) : Option Nat :=
  match s.splitOn "." with
  | [whole] =>
    if isAllDigits whole then whole.toNat?.map (· * 2) else none
  | [whole, "0"] =>
    if isAllDigits whole then whole.toNat?.map (· * 2) else none
  | [whole, "5"] =>
    if isAllDigits whole then whole.toNat?.map (· * 2 + 1) else none
  | _ => none

private def formatRemFromHalfSteps (halfSteps : Nat) : String :=
  if halfSteps == 0 then "0px"
  else formatScaledNat (halfSteps * 125) 3 ++ "rem"

@[inline] private def isAsciiAlpha (c : Char) : Bool :=
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')

@[inline] private def isAsciiDigit (c : Char) : Bool :=
  c >= '0' && c <= '9'

@[inline] private def isHexChar (c : Char) : Bool :=
  isAsciiDigit c || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')

private def sliceChars (cs : Array Char) (lo hi : Nat) : String := Id.run do
  let mut acc : Array Char := Array.mkEmpty (if hi > lo then hi - lo else 0)
  let mut i := lo
  let stop := Nat.min hi cs.size
  while i < stop do
    acc := acc.push cs[i]!
    i := i + 1
  return String.ofList acc.toList

private def startsWithCharsAt (cs : Array Char) (k : Nat) (pat : String) : Bool := Id.run do
  let pcs := pat.toList.toArray
  if k + pcs.size > cs.size then return false
  for j in [0:pcs.size] do
    if cs[k + j]!.toLower != pcs[j]!.toLower then return false
  return true

@[inline] private def arrBack? (xs : Array α) : Option α :=
  if h : xs.size > 0 then some xs[xs.size - 1] else none

/-- Normalize binary `+` / `-` inside `calc(...)`, `min(...)`, `max(...)`, `clamp(...)` so Web browsers
    (CSS Values 4) and native CSS engines both parse `calc(100%-2rem)` as `calc(100% - 2rem)`,
    without touching `--custom-props` inside `var(...)`. -/
private partial def normalizeCalcSpaces (s : String) : String := Id.run do
  let cs := s.toList.toArray
  let n := cs.size
  let mut out : Array Char := Array.mkEmpty (n + 8)
  -- Stack tracks whether each open `(` belongs to `var(` (`true`) or math (`calc`/`min`/`max`/`clamp`, `false`)
  let mut mathStack : Array Bool := #[] -- true = inside math fn, false = other/var
  let mut inVarDepth : Nat := 0
  let mut i := 0
  while i < n do
    let c := cs[i]!
    if inVarDepth > 0 then
      if c == '(' then inVarDepth := inVarDepth + 1
      else if c == ')' then inVarDepth := inVarDepth - 1
      out := out.push c
      i := i + 1
      continue
    -- Check function call start
    if isAsciiAlpha c || c == '-' then
      let st := i
      let mut j := i
      while j < n && (isAsciiAlpha cs[j]! || isAsciiDigit cs[j]! || cs[j]! == '-') do
        j := j + 1
      if j < n && cs[j]! == '(' then
        let fnName := (sliceChars cs st j).toLower
        for k in [st:j + 1] do
          out := out.push cs[k]!
        if fnName == "var" then
          inVarDepth := 1
        else if fnName == "calc" || fnName == "min" || fnName == "max" || fnName == "clamp" then
          mathStack := mathStack.push true
        else
          mathStack := mathStack.push false
        i := j + 1
        continue
    if c == '(' then
      let topMath := (arrBack? mathStack).getD false
      mathStack := mathStack.push topMath
      out := out.push '('
      i := i + 1
      continue
    if c == ')' then
      if !mathStack.isEmpty then
        mathStack := mathStack.pop
      out := out.push ')'
      i := i + 1
      continue
    let inMath := (arrBack? mathStack).getD false
    if inMath && (c == '+' || c == '-') then
      let prevNonSpace : Option Char := arrBack? out
      let prevPrev : Option Char := if out.size >= 2 then some out[out.size - 2]! else none
      let isSciExp :=
        match prevNonSpace, prevPrev with
        | some p, some pp => (p == 'e' || p == 'E') && isAsciiDigit pp
        | _, _ => false
      let lhsEndsTerm :=
        match prevNonSpace with
        | some p => p == ')' || p == '%' || isAsciiDigit p || isAsciiAlpha p
        | none => false
      let rhsStartsTerm :=
        if i + 1 >= n then false
        else
          let nx := cs[i + 1]!
          nx == '(' || nx == '.' || isAsciiDigit nx ||
          startsWithCharsAt cs (i + 1) "var(" ||
          startsWithCharsAt cs (i + 1) "calc(" ||
          startsWithCharsAt cs (i + 1) "min(" ||
          startsWithCharsAt cs (i + 1) "max(" ||
          startsWithCharsAt cs (i + 1) "clamp("
      if !isSciExp && lhsEndsTerm && rhsStartsTerm then
        if arrBack? out != some ' ' then
          out := out.push ' '
        out := out.push c
        if i + 1 < n && cs[i + 1]! != ' ' then
          out := out.push ' '
        i := i + 1
        continue
    out := out.push c
    i := i + 1
  return String.ofList out.toList

/-- Extract balanced `[...]` arbitrary value with zero raw whitespace; converts unescaped `_` -> `' '`
    and normalizes `calc(...)` binary `+`/`-` spacing. -/
private def extractBracketValue (v : String) : Option String := Id.run do
  if !v.startsWith "[" || !v.endsWith "]" || v.length < 3 then
    return none
  let cs := v.toList.toArray
  let n := cs.size
  let mut bDepth : Int := 0
  let mut pDepth : Int := 0
  let mut inner : Array Char := Array.mkEmpty (n - 2)
  let mut i := 1
  while i + 1 < n do
    let c := cs[i]!
    if c == ' ' || c == '\t' || c == '\n' || c == '\r' then
      return none
    if c == '\\' && i + 2 < n then
      let nxt := cs[i + 1]!
      if nxt == '_' then
        inner := inner.push '_'
      else
        inner := inner.push '\\'
        inner := inner.push nxt
      i := i + 2
      continue
    if c == '[' then bDepth := bDepth + 1
    else if c == ']' then
      bDepth := bDepth - 1
      if bDepth < 0 then return none
    else if c == '(' then pDepth := pDepth + 1
    else if c == ')' then
      pDepth := pDepth - 1
      if pDepth < 0 then return none
    if c == ';' || c == '{' || c == '}' then
      return none
    if c == '_' then
      inner := inner.push ' '
    else
      inner := inner.push c
    i := i + 1
  if bDepth != 0 || pDepth != 0 then
    return none
  let raw := strTrim (String.ofList inner.toList)
  if raw.isEmpty then return none
  return some (normalizeCalcSpaces raw)

private def cssLengthUnits : Array String := #[
  "px", "rem", "em", "%", "vw", "vh", "vmin", "vmax",
  "svw", "svh", "lvw", "lvh", "dvw", "dvh",
  "ch", "ex", "lh", "rlh", "pt", "pc", "in", "cm", "mm", "q", "fr"
]

private def isSimpleLength (s : String) (allowFr : Bool := false) : Bool := Id.run do
  let t := (strTrim s).toLower
  if t == "0" then return true
  for u in cssLengthUnits do
    if u == "fr" && !allowFr then
      continue
    if t.endsWith u then
      let numPart := strTake t (t.length - u.length)
      if (CssParser.parseCssFloat? numPart).isSome then
        return true
  return false

private def isBalancedFnCall (s : String) (allowedNames : Array String) : Bool := Id.run do
  let t := strTrim s
  let cs := t.toList.toArray
  let n := cs.size
  if n < 4 || cs[n - 1]! != ')' then return false
  let some pIdx := cs.findIdx? (· == '(')
    | return false
  let fnName := (sliceChars cs 0 pIdx).toLower
  if !allowedNames.contains fnName then return false
  let mut depth : Int := 0
  for i in [pIdx:n] do
    let c := cs[i]!
    if c == '(' then depth := depth + 1
    else if c == ')' then
      depth := depth - 1
      if depth == 0 && i + 1 < n then return false
  return depth == 0 && pIdx + 1 < n - 1

private def isVarExpr (s : String) : Bool :=
  let t := strTrim s
  isBalancedFnCall t #["var"] && (strDrop t 4 |> strTrim).startsWith "--"

private def isArbitraryLength (s : String) (allowSizingFn : Bool := false) : Bool :=
  isSimpleLength s false ||
  isVarExpr s ||
  isBalancedFnCall s (if allowSizingFn then #["calc", "min", "max", "clamp", "fit-content"] else #["calc", "min", "max", "clamp"])

private def isArbitraryColor (s : String) : Bool :=
  let t := strTrim s
  let tl := t.toLower
  if tl == "transparent" || tl == "currentcolor" || tl == "inherit" then
    true
  else if t.startsWith "#" then
    let hex := strDrop t 1
    (hex.length == 3 || hex.length == 4 || hex.length == 6 || hex.length == 8) && hex.all isHexChar
  else
    isVarExpr t ||
    isBalancedFnCall t #["rgb", "rgba", "hsl", "hsla", "oklch", "oklab", "lab", "lch", "color", "color-mix"]

private def isArbitraryBgImage (s : String) : Bool :=
  isBalancedFnCall (strTrim s) #[
    "linear-gradient", "radial-gradient", "conic-gradient",
    "repeating-linear-gradient", "repeating-radial-gradient", "url"
  ]

private def isArbitraryGridTracks (s : String) : Bool := Id.run do
  let t := strTrim s
  if t.isEmpty then return false
  -- Every whitespace-separated top-level track token must be a length/fr, keyword, `var(...)`, `minmax(...)`, `repeat(...)`, `fit-content(...)`, or `calc(...)`
  for tok in CssParser.splitTop t ' ' do
    if tok.isEmpty then continue
    let tl := tok.toLower
    let ok :=
      tl == "none" || tl == "auto" || tl == "min-content" || tl == "max-content" || tl == "subgrid" ||
      isSimpleLength tl true ||
      isVarExpr tok ||
      isBalancedFnCall tok #["minmax", "repeat", "fit-content", "calc", "min", "max", "clamp"]
    if !ok then return false
  return true

private def parseArbitraryAspect (s : String) : Option String := Id.run do
  let t := strTrim s
  if t.toLower == "auto" then return some "auto"
  if isVarExpr t then return some t
  if let [aRaw, bRaw] := t.splitOn "/" then
    let a := strTrim aRaw
    let b := strTrim bRaw
    if let some va := CssParser.parseCssFloat? a then
      if let some vb := CssParser.parseCssFloat? b then
        if va > 0.0 && vb > 0.0 then
          return some s!"{a} / {b}"
    return none
  if let some v := CssParser.parseCssFloat? t then
    if v > 0.0 then return some t
  return none

/-! ## Spacing & Sizing Resolvers -/

private def spacing (v : String) (allowAuto : Bool := false) (negative : Bool := false) : Option String := Id.run do
  let mut out : String := ""
  if v == "px" then
    out := "1px"
  else if v == "0" then
    out := "0px"
  else if let some hs := parseSpacingHalfSteps? v then
    out := formatRemFromHalfSteps hs
  else if allowAuto && v == "auto" then
    out := "auto"
  else if let some inner := extractBracketValue v then
    if isArbitraryLength inner false then
      out := inner
    else
      return none
  else
    return none
  if negative then
    if out == "auto" || out == "0px" then
      return none
    if out.startsWith "-" then
      out := strDrop out 1
    else if isSimpleLength out false then
      out := "-" ++ out
    else
      out := s!"calc(-1 * {out})"
  return some out

private def sizeVal (v : String) (axis : String) : Option String := Id.run do
  if v == "full" then return some "100%"
  if v == "screen" then return some (if axis == "w" then "100vw" else "100vh")
  if v == "auto" then return some "auto"
  if v == "fit" then return some "fit-content"
  if v == "min" then return some "min-content"
  if v == "max" then return some "max-content"
  if let [numS, denS] := v.splitOn "/" then
    if isAllDigits numS && isAllDigits denS then
      if let some a := numS.toNat? then
        if let some b := denS.toNat? then
          if b > 0 && a <= b then
            let scaled := (a * 100 * 1000000 + b / 2) / b
            return some (formatScaledNat scaled 6 ++ "%")
  if let some inner := extractBracketValue v then
    if isArbitraryLength inner true then
      return some inner
    else
      return none
  return spacing v

/-! ## Simple Utility Table & Dynamic Family Resolver -/

private def simpleUtilities : Array (String × Array (String × String)) := #[
  ("block", #[("display", "block")]),
  ("inline-block", #[("display", "inline-block")]),
  ("inline", #[("display", "inline")]),
  ("flex", #[("display", "flex")]),
  ("inline-flex", #[("display", "inline-flex")]),
  ("grid", #[("display", "grid")]),
  ("inline-grid", #[("display", "inline-grid")]),
  ("hidden", #[("display", "none")]),
  ("contents", #[("display", "contents")]),
  ("static", #[("position", "static")]),
  ("relative", #[("position", "relative")]),
  ("absolute", #[("position", "absolute")]),
  ("fixed", #[("position", "fixed")]),
  ("sticky", #[("position", "sticky")]),
  ("flex-row", #[("flex-direction", "row")]),
  ("flex-row-reverse", #[("flex-direction", "row-reverse")]),
  ("flex-col", #[("flex-direction", "column")]),
  ("flex-col-reverse", #[("flex-direction", "column-reverse")]),
  ("flex-wrap", #[("flex-wrap", "wrap")]),
  ("flex-wrap-reverse", #[("flex-wrap", "wrap-reverse")]),
  ("flex-nowrap", #[("flex-wrap", "nowrap")]),
  ("flex-1", #[("flex", "1 1 0%")]),
  ("flex-auto", #[("flex", "1 1 auto")]),
  ("flex-initial", #[("flex", "0 1 auto")]),
  ("flex-none", #[("flex", "none")]),
  ("grow", #[("flex-grow", "1")]),
  ("grow-0", #[("flex-grow", "0")]),
  ("shrink", #[("flex-shrink", "1")]),
  ("shrink-0", #[("flex-shrink", "0")]),
  ("items-start", #[("align-items", "flex-start")]),
  ("items-end", #[("align-items", "flex-end")]),
  ("items-center", #[("align-items", "center")]),
  ("items-baseline", #[("align-items", "baseline")]),
  ("items-stretch", #[("align-items", "stretch")]),
  ("justify-start", #[("justify-content", "flex-start")]),
  ("justify-end", #[("justify-content", "flex-end")]),
  ("justify-center", #[("justify-content", "center")]),
  ("justify-between", #[("justify-content", "space-between")]),
  ("justify-around", #[("justify-content", "space-around")]),
  ("justify-evenly", #[("justify-content", "space-evenly")]),
  ("justify-stretch", #[("justify-content", "stretch")]),
  ("content-start", #[("align-content", "flex-start")]),
  ("content-end", #[("align-content", "flex-end")]),
  ("content-center", #[("align-content", "center")]),
  ("content-between", #[("align-content", "space-between")]),
  ("content-around", #[("align-content", "space-around")]),
  ("content-evenly", #[("align-content", "space-evenly")]),
  ("content-stretch", #[("align-content", "stretch")]),
  ("content-normal", #[("align-content", "normal")]),
  ("content-baseline", #[("align-content", "baseline")]),
  -- Flex/grid item order (Tailwind v3 `order-first` / `order-last` sentinels)
  ("order-first", #[("order", "-9999")]),
  ("order-last", #[("order", "9999")]),
  ("order-none", #[("order", "0")]),
  -- Visibility & box sizing
  ("visible", #[("visibility", "visible")]),
  ("invisible", #[("visibility", "hidden")]),
  ("collapse", #[("visibility", "collapse")]),
  ("box-border", #[("box-sizing", "border-box")]),
  ("box-content", #[("box-sizing", "content-box")]),
  ("self-auto", #[("align-self", "auto")]),
  ("self-start", #[("align-self", "flex-start")]),
  ("self-end", #[("align-self", "flex-end")]),
  ("self-center", #[("align-self", "center")]),
  ("self-baseline", #[("align-self", "baseline")]),
  ("self-stretch", #[("align-self", "stretch")]),
  -- Expanded alignment: place-content, place-items, place-self, justify-items, justify-self
  ("place-content-center", #[("place-content", "center")]),
  ("place-content-start", #[("place-content", "start")]),
  ("place-content-end", #[("place-content", "end")]),
  ("place-content-between", #[("place-content", "space-between")]),
  ("place-content-around", #[("place-content", "space-around")]),
  ("place-content-evenly", #[("place-content", "space-evenly")]),
  ("place-content-baseline", #[("place-content", "baseline")]),
  ("place-content-stretch", #[("place-content", "stretch")]),
  ("place-items-start", #[("place-items", "start")]),
  ("place-items-end", #[("place-items", "end")]),
  ("place-items-center", #[("place-items", "center")]),
  ("place-items-baseline", #[("place-items", "baseline")]),
  ("place-items-stretch", #[("place-items", "stretch")]),
  ("place-self-auto", #[("place-self", "auto")]),
  ("place-self-start", #[("place-self", "start")]),
  ("place-self-end", #[("place-self", "end")]),
  ("place-self-center", #[("place-self", "center")]),
  ("place-self-stretch", #[("place-self", "stretch")]),
  ("justify-items-start", #[("justify-items", "start")]),
  ("justify-items-end", #[("justify-items", "end")]),
  ("justify-items-center", #[("justify-items", "center")]),
  ("justify-items-stretch", #[("justify-items", "stretch")]),
  ("justify-self-auto", #[("justify-self", "auto")]),
  ("justify-self-start", #[("justify-self", "start")]),
  ("justify-self-end", #[("justify-self", "end")]),
  ("justify-self-center", #[("justify-self", "center")]),
  ("justify-self-stretch", #[("justify-self", "stretch")]),
  -- Grid templates, flow, & spans
  ("grid-cols-none", #[("grid-template-columns", "none")]),
  ("grid-rows-none", #[("grid-template-rows", "none")]),
  ("grid-flow-row", #[("grid-auto-flow", "row")]),
  ("grid-flow-col", #[("grid-auto-flow", "column")]),
  ("grid-flow-dense", #[("grid-auto-flow", "dense")]),
  ("grid-flow-row-dense", #[("grid-auto-flow", "row dense")]),
  ("grid-flow-col-dense", #[("grid-auto-flow", "column dense")]),
  ("col-span-full", #[("grid-column", "1 / -1")]),
  ("col-span-auto", #[("grid-column", "auto")]),
  ("row-span-full", #[("grid-row", "1 / -1")]),
  ("row-span-auto", #[("grid-row", "auto")]),
  -- Common sizing & overflow
  ("w-full", #[("width", "100%")]),
  ("h-full", #[("height", "100%")]),
  ("min-w-0", #[("min-width", "0px")]),
  ("min-h-0", #[("min-height", "0px")]),
  ("min-h-screen", #[("min-height", "100vh")]),
  ("min-h-full", #[("min-height", "100%")]),
  ("min-w-full", #[("min-width", "100%")]),
  ("max-h-full", #[("max-height", "100%")]),
  ("max-h-screen", #[("max-height", "100vh")]),
  ("overflow-auto", #[("overflow", "auto")]),
  ("overflow-hidden", #[("overflow", "hidden")]),
  ("overflow-visible", #[("overflow", "visible")]),
  ("overflow-scroll", #[("overflow", "scroll")]),
  ("overflow-x-auto", #[("overflow-x", "auto")]),
  ("overflow-y-auto", #[("overflow-y", "auto")]),
  ("overflow-x-hidden", #[("overflow-x", "hidden")]),
  ("overflow-y-hidden", #[("overflow-y", "hidden")]),
  -- Typography
  ("text-left", #[("text-align", "left")]),
  ("text-center", #[("text-align", "center")]),
  ("text-right", #[("text-align", "right")]),
  ("text-justify", #[("text-align", "justify")]),
  ("uppercase", #[("text-transform", "uppercase")]),
  ("lowercase", #[("text-transform", "lowercase")]),
  ("capitalize", #[("text-transform", "capitalize")]),
  ("normal-case", #[("text-transform", "none")]),
  ("italic", #[("font-style", "italic")]),
  ("not-italic", #[("font-style", "normal")]),
  ("underline", #[("text-decoration", "underline")]),
  ("line-through", #[("text-decoration", "line-through")]),
  ("no-underline", #[("text-decoration", "none")]),
  ("truncate", #[("overflow", "hidden"), ("text-overflow", "ellipsis"), ("white-space", "nowrap")]),
  ("text-ellipsis", #[("text-overflow", "ellipsis")]),
  ("text-clip", #[("text-overflow", "clip")]),
  ("whitespace-normal", #[("white-space", "normal")]),
  ("whitespace-nowrap", #[("white-space", "nowrap")]),
  ("whitespace-pre-wrap", #[("white-space", "pre-wrap")]),
  ("whitespace-pre-line", #[("white-space", "pre-line")]),
  ("break-words", #[("overflow-wrap", "break-word")]),
  ("tabular-nums", #[("font-variant-numeric", "tabular-nums")]),
  -- Borders & Outlines
  ("border", #[("border-width", "1px"), ("border-style", "solid")]),
  ("border-0", #[("border-width", "0px")]),
  ("border-2", #[("border-width", "2px"), ("border-style", "solid")]),
  ("border-4", #[("border-width", "4px"), ("border-style", "solid")]),
  ("border-8", #[("border-width", "8px"), ("border-style", "solid")]),
  ("border-t", #[("border-top-width", "1px"), ("border-top-style", "solid")]),
  ("border-b", #[("border-bottom-width", "1px"), ("border-bottom-style", "solid")]),
  ("border-l", #[("border-left-width", "1px"), ("border-left-style", "solid")]),
  ("border-r", #[("border-right-width", "1px"), ("border-right-style", "solid")]),
  ("border-solid", #[("border-style", "solid")]),
  ("border-dashed", #[("border-style", "dashed")]),
  ("border-dotted", #[("border-style", "dotted")]),
  ("border-none", #[("border-style", "none")]),
  ("outline-none", #[("outline-style", "none"), ("outline-width", "0px")]),
  ("outline", #[("outline-width", "1px"), ("outline-style", "solid")]),
  ("outline-solid", #[("outline-style", "solid")]),
  ("outline-dashed", #[("outline-style", "dashed")]),
  ("outline-dotted", #[("outline-style", "dotted")]),
  ("outline-double", #[("outline-style", "double")]),
  ("outline-0", #[("outline-width", "0px")]),
  ("outline-1", #[("outline-width", "1px")]),
  ("outline-2", #[("outline-width", "2px")]),
  ("outline-4", #[("outline-width", "4px")]),
  ("outline-8", #[("outline-width", "8px")]),
  ("outline-offset-0", #[("outline-offset", "0px")]),
  ("outline-offset-1", #[("outline-offset", "1px")]),
  ("outline-offset-2", #[("outline-offset", "2px")]),
  ("outline-offset-4", #[("outline-offset", "4px")]),
  ("outline-offset-8", #[("outline-offset", "8px")]),
  -- Appearance, Interactivity, & Transitions
  ("appearance-none", #[("appearance", "none")]),
  ("appearance-auto", #[("appearance", "auto")]),
  ("cursor-pointer", #[("cursor", "pointer")]),
  ("cursor-default", #[("cursor", "default")]),
  ("cursor-grab", #[("cursor", "grab")]),
  ("cursor-not-allowed", #[("cursor", "not-allowed")]),
  ("select-none", #[("user-select", "none")]),
  ("pointer-events-none", #[("pointer-events", "none")]),
  ("pointer-events-auto", #[("pointer-events", "auto")]),
  ("transition", #[
    ("transition-property", "color, background-color, border-color, box-shadow, opacity, transform"),
    ("transition-duration", "150ms"),
    ("transition-timing-function", "cubic-bezier(0.4, 0, 0.2, 1)")
  ]),
  ("transition-all", #[
    ("transition-property", "all"),
    ("transition-duration", "150ms"),
    ("transition-timing-function", "cubic-bezier(0.4, 0, 0.2, 1)")
  ]),
  ("transition-none", #[("transition-property", "none")]),
  -- Background images (gradient stops come from `from-*` / `via-*` / `to-*`)
  ("bg-none", #[("background-image", "none")]),
  ("bg-radial", #[("background-image", "radial-gradient(var(--tw-gradient-stops))")]),
  ("sr-only", #[
    ("position", "absolute"), ("width", "1px"), ("height", "1px"), ("padding", "0px"),
    ("margin", "-1px"), ("overflow", "hidden"), ("white-space", "nowrap"), ("border-width", "0px")
  ]),
  ("inset-0", #[("top", "0px"), ("right", "0px"), ("bottom", "0px"), ("left", "0px")]),
  ("inset-x-0", #[("left", "0px"), ("right", "0px")]),
  ("inset-y-0", #[("top", "0px"), ("bottom", "0px")]),
  ("mx-auto", #[("margin-left", "auto"), ("margin-right", "auto")]),
  ("z-auto", #[("z-index", "auto")]),
  -- Aspect Ratio
  ("aspect-square", #[("aspect-ratio", "1 / 1")]),
  ("aspect-video", #[("aspect-ratio", "16 / 9")]),
  ("aspect-auto", #[("aspect-ratio", "auto")])
]

private def resolveColorValue (name : String) (theme : Array String) : Option String :=
  if theme.contains name then
    some s!"var(--color-{name})"
  else
    lookupBuiltinColor name

private def spacingPrefixes : Array (String × String × Array String × Nat) := #[
  ("px-", "padding", #["padding-left", "padding-right"], 11),
  ("py-", "padding", #["padding-top", "padding-bottom"], 11),
  ("pt-", "padding", #["padding-top"], 12),
  ("pr-", "padding", #["padding-right"], 12),
  ("pb-", "padding", #["padding-bottom"], 12),
  ("pl-", "padding", #["padding-left"], 12),
  ("p-",  "padding", #["padding"], 10),
  ("mx-", "margin",  #["margin-left", "margin-right"], 11),
  ("my-", "margin",  #["margin-top", "margin-bottom"], 11),
  ("mt-", "margin",  #["margin-top"], 12),
  ("mr-", "margin",  #["margin-right"], 12),
  ("mb-", "margin",  #["margin-bottom"], 12),
  ("ml-", "margin",  #["margin-left"], 12),
  ("m-",  "margin",  #["margin"], 10)
]

/-! ## Animations, Gradient Stops, & Order Helpers -/

/-- Tailwind v3 default `animate-*` utilities: `(name, animation shorthand, @keyframes block)`.
    The keyframes text is Tailwind-standard (implicit `from`/`0%` and `to`/`100%` stops are left
    implicit exactly as Tailwind emits them; renderers synthesize them from the element's base style). -/
private def animations : Array (String × String × String) := #[
  ("spin", "spin 1s linear infinite",
    "@keyframes spin {\n  to { transform: rotate(360deg); }\n}"),
  ("ping", "ping 1s cubic-bezier(0, 0, 0.2, 1) infinite",
    "@keyframes ping {\n  75%, 100% { transform: scale(2); opacity: 0; }\n}"),
  ("pulse", "pulse 2s cubic-bezier(0.4, 0, 0.6, 1) infinite",
    "@keyframes pulse {\n  50% { opacity: 0.5; }\n}"),
  ("bounce", "bounce 1s infinite",
    "@keyframes bounce {\n" ++
    "  0%, 100% { transform: translateY(-25%); animation-timing-function: cubic-bezier(0.8, 0, 1, 1); }\n" ++
    "  50% { transform: none; animation-timing-function: cubic-bezier(0, 0, 0.2, 1); }\n}")
]

/-- `@keyframes` block required by a base utility token (`animate-spin` -> `@keyframes spin {...}`). -/
private def keyframesForBase (b : String) : Option String :=
  if b.startsWith "animate-" then
    let rest := strDrop b 8
    (animations.find? (fun (k, _, _) => k == rest)).map (fun (_, _, kf) => kf)
  else
    none

private def gradientDirections : Array (String × String) := #[
  ("t", "to top"), ("tr", "to top right"), ("r", "to right"), ("br", "to bottom right"),
  ("b", "to bottom"), ("bl", "to bottom left"), ("l", "to left"), ("tl", "to top left")
]

@[inline] private def hexNibble (c : Char) : Nat :=
  if c >= '0' && c <= '9' then c.toNat - '0'.toNat
  else if c >= 'a' && c <= 'f' then c.toNat - 'a'.toNat + 10
  else if c >= 'A' && c <= 'F' then c.toNat - 'A'.toNat + 10
  else 0

/-- Fully transparent variant of a gradient stop color: Tailwind v3 `rgb(r g b / 0)` for hex colors,
    `transparent` otherwise (identical in browsers' premultiplied gradient interpolation). -/
private def transparentStop (c : String) : String := Id.run do
  let t := strTrim c
  if t.startsWith "#" then
    let hex := (strDrop t 1).toList.toArray
    if hex.all isHexChar then
      if hex.size == 3 || hex.size == 4 then
        let ch := fun (i : Nat) => hexNibble hex[i]! * 17
        return s!"rgb({ch 0} {ch 1} {ch 2} / 0)"
      if hex.size == 6 || hex.size == 8 then
        let byteAt := fun (i : Nat) => hexNibble hex[2 * i]! * 16 + hexNibble hex[2 * i + 1]!
        return s!"rgb({byteAt 0} {byteAt 1} {byteAt 2} / 0)"
  return "transparent"

/-- Resolve a `from-*` / `via-*` / `to-*` suffix to a stop color (`.inl`) or stop position (`.inr`). -/
private def gradientStopValue (v : String) (theme : Array String) : Option (Sum String String) := Id.run do
  if let some col := resolveColorValue v theme then
    return some (.inl col)
  if v.endsWith "%" then
    let num := strTake v (v.length - 1)
    if isAllDigits num then
      if let some n := num.toNat? then
        if n <= 100 && n % 5 == 0 then
          return some (.inr s!"{n}%")
    return none
  if let some inner := extractBracketValue v then
    if isArbitraryColor inner then
      return some (.inl inner)
    if isArbitraryLength inner false then
      return some (.inr inner)
  return none

/-- Tailwind v3.3 gradient color-stop variables. Unset `--tw-gradient-*-position` variables use an
    empty `var(..., )` fallback instead of Tailwind's `*`-reset preflight, so a stop without a position
    keeps CSS's automatic stop fix-up on web and native alike. -/
private def gradientStopDecls (kind : String) (stop : Sum String String) : Array (String × String) :=
  match stop with
  | .inr pos => #[(s!"--tw-gradient-{kind}-position", pos)]
  | .inl c =>
    if kind == "from" then #[
      ("--tw-gradient-from", s!"{c} var(--tw-gradient-from-position,)"),
      ("--tw-gradient-to", s!"{transparentStop c} var(--tw-gradient-to-position,)"),
      ("--tw-gradient-stops", "var(--tw-gradient-from), var(--tw-gradient-to)")
    ]
    else if kind == "via" then #[
      ("--tw-gradient-to", s!"{transparentStop c} var(--tw-gradient-to-position,)"),
      ("--tw-gradient-stops",
        s!"var(--tw-gradient-from), {c} var(--tw-gradient-via-position,), var(--tw-gradient-to)")
    ]
    else #[("--tw-gradient-to", s!"{c} var(--tw-gradient-to-position,)")]

private def isIntLiteral (s : String) : Bool :=
  let t := strTrim s
  if t.startsWith "-" then isAllDigits (strDrop t 1) else isAllDigits t

private def roundedCorners (side : Option String) : Option (Array String) :=
  match side with
  | none => some #["border-radius"]
  | some "t" => some #["border-top-left-radius", "border-top-right-radius"]
  | some "b" => some #["border-bottom-left-radius", "border-bottom-right-radius"]
  | some "l" => some #["border-top-left-radius", "border-bottom-left-radius"]
  | some "r" => some #["border-top-right-radius", "border-bottom-right-radius"]
  | some "tl" => some #["border-top-left-radius"]
  | some "tr" => some #["border-top-right-radius"]
  | some "bl" => some #["border-bottom-left-radius"]
  | some "br" => some #["border-bottom-right-radius"]
  | _ => none

private def parseRoundedToken (b : String) : Option (Option String × String) := Id.run do
  if b == "rounded" then
    return some (none, "")
  else if b.startsWith "rounded-" then
    let rest := strDrop b 8
    for side in #["tl", "tr", "bl", "br", "t", "b", "l", "r"] do
      if rest == side then
        return some (some side, "")
      if rest.startsWith (side ++ "-") then
        return some (some side, strDrop rest (side.length + 1))
    return some (none, rest)
  else
    return none

private def resolveBase (b : String) (theme : Array String) : Option (Array (String × String) × Nat) := Id.run do
  -- 1. Simple static lookup
  if let some (_, decls) := simpleUtilities.find? (fun (k, _) => k == b) then
    return some (decls, 0)

  -- 2. Aspect ratio arbitrary `aspect-[...]`
  if b.startsWith "aspect-" then
    let rest := strDrop b 7
    if let some inner := extractBracketValue rest then
      if let some ar := parseArbitraryAspect inner then
        return some (#[("aspect-ratio", ar)], 0)
    return none

  -- 3. Padding & Margin (`-?p*`, `-?m*`)
  let (neg, bodyAfterSign) :=
    if b.startsWith "-" then (true, strDrop b 1) else (false, b)
  for (pref, kind, props, rank) in spacingPrefixes do
    if bodyAfterSign.startsWith pref then
      if kind == "padding" && neg then return none
      let v := strDrop bodyAfterSign pref.length
      if let some val := spacing v (allowAuto := (kind == "margin")) (negative := neg) then
        return some (props.map (fun p => (p, val)), rank)
      else
        return none

  -- 4. Inset (`-?inset-*`, `-?inset-x-*`, `-?inset-y-*`)
  if bodyAfterSign.startsWith "inset-x-" then
    let v := strDrop bodyAfterSign 8
    if let some val := spacing v (allowAuto := true) (negative := neg) then
      return some (#[("left", val), ("right", val)], 45)
    return none
  if bodyAfterSign.startsWith "inset-y-" then
    let v := strDrop bodyAfterSign 8
    if let some val := spacing v (allowAuto := true) (negative := neg) then
      return some (#[("top", val), ("bottom", val)], 45)
    return none
  if bodyAfterSign.startsWith "inset-" then
    let v := strDrop bodyAfterSign 6
    if let some val := spacing v (allowAuto := true) (negative := neg) then
      return some (#[("top", val), ("right", val), ("bottom", val), ("left", val)], 45)
    return none

  -- 5. Top / Right / Bottom / Left (`-?(top|right|bottom|left)-*`)
  for side in #["top", "right", "bottom", "left"] do
    let pref := side ++ "-"
    if bodyAfterSign.startsWith pref then
      let v := strDrop bodyAfterSign pref.length
      if let some val := spacing v (allowAuto := true) (negative := neg) then
        return some (#[(side, val)], 45)
      return none

  if neg then
    -- Negative z-index `-z-10`
    if bodyAfterSign.startsWith "z-" then
      let rest := strDrop bodyAfterSign 2
      if isAllDigits rest && rest != "0" then
        return some (#[("z-index", "-" ++ rest)], 46)
    -- Negative flex/grid order `-order-3`
    if bodyAfterSign.startsWith "order-" then
      let rest := strDrop bodyAfterSign 6
      if let some n := (if isAllDigits rest then rest.toNat? else none) then
        if 1 <= n && n <= 12 then
          return some (#[("order", "-" ++ rest)], 32)
    return none

  -- 6. Gap (`gap-*`, `gap-x-*`, `gap-y-*`)
  if b.startsWith "gap-x-" then
    if let some val := spacing (strDrop b 6) then
      return some (#[("column-gap", val)], 21)
    return none
  if b.startsWith "gap-y-" then
    if let some val := spacing (strDrop b 6) then
      return some (#[("row-gap", val)], 21)
    return none
  if b.startsWith "gap-" then
    if let some val := spacing (strDrop b 4) then
      return some (#[("gap", val)], 20)
    return none

  -- 7. Grid Columns, Rows, & Spans
  if b.startsWith "grid-cols-" then
    let rest := strDrop b 10
    if isAllDigits rest then
      if let some n := rest.toNat? then
        if 1 <= n && n <= 12 then
          return some (#[("grid-template-columns", s!"repeat({rest}, minmax(0, 1fr))")], 30)
      return none
    if let some inner := extractBracketValue rest then
      if isArbitraryGridTracks inner then
        return some (#[("grid-template-columns", inner)], 30)
    return none

  if b.startsWith "grid-rows-" then
    let rest := strDrop b 10
    if isAllDigits rest then
      if let some n := rest.toNat? then
        if 1 <= n && n <= 12 then
          return some (#[("grid-template-rows", s!"repeat({rest}, minmax(0, 1fr))")], 30)
      return none
    if let some inner := extractBracketValue rest then
      if isArbitraryGridTracks inner then
        return some (#[("grid-template-rows", inner)], 30)
    return none

  if b.startsWith "col-span-" then
    let rest := strDrop b 9
    if isAllDigits rest then
      if let some n := rest.toNat? then
        if 1 <= n && n <= 12 then
          return some (#[("grid-column", s!"span {rest} / span {rest}")], 31)
    return none

  if b.startsWith "row-span-" then
    let rest := strDrop b 9
    if isAllDigits rest then
      if let some n := rest.toNat? then
        if 1 <= n && n <= 12 then
          return some (#[("grid-row", s!"span {rest} / span {rest}")], 31)
    return none

  -- 7b. Flex/Grid Item Order (`order-1`..`order-12`, `order-[...]`; `order-first|last|none` are static)
  if b.startsWith "order-" then
    let rest := strDrop b 6
    if isAllDigits rest then
      if let some n := rest.toNat? then
        if 1 <= n && n <= 12 then
          return some (#[("order", rest)], 32)
      return none
    if let some inner := extractBracketValue rest then
      if isIntLiteral inner || isVarExpr inner then
        return some (#[("order", strTrim inner)], 32)
    return none

  -- 8. Width, Height, Min/Max Sizing (`w-*`, `h-*`, `min-w-*`, `min-h-*`, `max-h-*`, `size-*`, `max-w-*`)
  for (pref, axis, props) in #[
    ("min-w-", "w", #["min-width"]),
    ("min-h-", "h", #["min-height"]),
    ("max-h-", "h", #["max-height"]),
    ("size-",  "w", #["width", "height"]),
    ("w-",     "w", #["width"]),
    ("h-",     "h", #["height"])
  ] do
    if b.startsWith pref then
      let v := strDrop b pref.length
      if let some val := sizeVal v axis then
        return some (props.map (fun p => (p, val)), 40)
      return none

  if b.startsWith "max-w-" then
    let v := strDrop b 6
    if let some (_, mw) := maxWidths.find? (fun (k, _) => k == v) then
      return some (#[("max-width", mw)], 41)
    if let some inner := extractBracketValue v then
      if isArbitraryLength inner true then
        return some (#[("max-width", inner)], 41)
      return none
    if let some val := spacing v then
      return some (#[("max-width", val)], 41)
    return none

  -- 9. Z-Index
  if b.startsWith "z-" then
    let rest := strDrop b 2
    if isAllDigits rest then
      return some (#[("z-index", rest)], 46)
    return none

  -- 10. Typography (`text-<size>`, `font-<weight>`, `leading-*`, `tracking-*`)
  if b.startsWith "text-" then
    let rest := strDrop b 5
    if let some (_, (fs, lh)) := fontSizes.find? (fun (k, _) => k == rest) then
      return some (#[("font-size", fs), ("line-height", lh)], 50)
    -- Fall through to color / arbitrary `text-[...]` below!

  if b.startsWith "font-" then
    let rest := strDrop b 5
    if let some (_, w) := weights.find? (fun (k, _) => k == rest) then
      return some (#[("font-weight", w)], 51)
    return none

  if b.startsWith "leading-" then
    let v := strDrop b 8
    if let some (_, ld) := leadings.find? (fun (k, _) => k == v) then
      return some (#[("line-height", ld)], 52)
    if let some hs := parseSpacingHalfSteps? v then
      return some (#[("line-height", formatRemFromHalfSteps hs)], 52)
    if let some inner := extractBracketValue v then
      if isArbitraryLength inner false || (CssParser.parseCssFloat? inner).isSome then
        return some (#[("line-height", inner)], 52)
    return none

  if b.startsWith "tracking-" then
    let v := strDrop b 9
    if let some (_, tr) := trackings.find? (fun (k, _) => k == v) then
      return some (#[("letter-spacing", tr)], 53)
    if let some inner := extractBracketValue v then
      if isArbitraryLength inner false then
        return some (#[("letter-spacing", inner)], 53)
    return none

  -- 11. Border Radius (`rounded`, `rounded-lg`, `rounded-t-lg`, `rounded-[14px]`, etc.)
  if let some (sideOpt, rKey) := parseRoundedToken b then
    if let some corners := roundedCorners sideOpt then
      if let some (_, rVal) := radii.find? (fun (k, _) => k == rKey) then
        return some (corners.map (fun c => (c, rVal)), 60)
      if let some inner := extractBracketValue rKey then
        if isArbitraryLength inner false then
          return some (corners.map (fun c => (c, inner)), 60)
    return none

  -- 12. Box Shadow & Opacity
  if b == "shadow" then
    let (_, sv) := shadows.find? (fun (k, _) => k == "") |>.getD ("", "")
    return some (#[("box-shadow", sv)], 70)
  if b.startsWith "shadow-" then
    let key := strDrop b 7
    if let some (_, sv) := shadows.find? (fun (k, _) => k == key) then
      return some (#[("box-shadow", sv)], 70)
    if let some inner := extractBracketValue key then
      return some (#[("box-shadow", inner)], 70)
    return none

  if b.startsWith "opacity-" then
    let rest := strDrop b 8
    if isAllDigits rest then
      if let some n := rest.toNat? then
        if n <= 100 then
          let formatted := if n == 0 then "0" else formatScaledNat n 2
          return some (#[("opacity", formatted)], 71)
    return none

  -- 13. Outline Offset arbitrary & Outline Color / Width (`outline-*`)
  if b.startsWith "outline-offset-" then
    let rest := strDrop b 15
    if let some inner := extractBracketValue rest then
      if isArbitraryLength inner false then
        return some (#[("outline-offset", inner)], 83)
    return none

  if b.startsWith "outline-" then
    let name := strDrop b 8
    if let some col := resolveColorValue name theme then
      return some (#[("outline-color", col)], 83)
    if let some inner := extractBracketValue name then
      if isArbitraryLength inner false then
        return some (#[("outline-width", inner)], 83)
      if isArbitraryColor inner then
        return some (#[("outline-color", inner)], 83)
    return none

  -- 13b. Gradients (`bg-gradient-to-*` v3, `bg-linear-to-*` / `bg-linear-<deg>` / `bg-linear-[...]`
  --      v4 names, `bg-radial-[...]`) and color stops (`from-*`, `via-*`, `to-*`, incl. `%` positions)
  if b.startsWith "bg-gradient-to-" || b.startsWith "bg-linear-to-" then
    let dirKey := if b.startsWith "bg-gradient-to-" then strDrop b 15 else strDrop b 13
    if let some (_, dir) := gradientDirections.find? (fun (k, _) => k == dirKey) then
      return some (#[("background-image", s!"linear-gradient({dir}, var(--tw-gradient-stops))")], 80)
    return none
  if b.startsWith "bg-linear-" then
    let rest := strDrop b 10
    if isAllDigits rest then
      return some (#[("background-image", s!"linear-gradient({rest}deg, var(--tw-gradient-stops))")], 80)
    if let some inner := extractBracketValue rest then
      return some (#[("background-image", s!"linear-gradient({inner})")], 80)
    return none
  if b.startsWith "bg-radial-" then
    let rest := strDrop b 10
    if let some inner := extractBracketValue rest then
      return some (#[("background-image", s!"radial-gradient({inner})")], 80)
    return none
  for (kind, colorRank) in #[("from", 84), ("via", 85), ("to", 86)] do
    let pref := kind ++ "-"
    if b.startsWith pref then
      match gradientStopValue (strDrop b pref.length) theme with
      | some stop@(.inl _) => return some (gradientStopDecls kind stop, colorRank)
      | some stop@(.inr _) => return some (gradientStopDecls kind stop, 87)
      | none => return none

  -- 14. Background, Text Color/Size, & Border Color/Width (`bg-*`, `text-*`, `border-*`)
  if b.startsWith "bg-" then
    let name := strDrop b 3
    if let some col := resolveColorValue name theme then
      return some (#[("background-color", col)], 80)
    if let some inner := extractBracketValue name then
      if isArbitraryBgImage inner then
        return some (#[("background-image", inner)], 80)
      if isArbitraryColor inner then
        return some (#[("background-color", inner)], 80)
    return none

  if b.startsWith "text-" then
    let name := strDrop b 5
    if let some col := resolveColorValue name theme then
      return some (#[("color", col)], 81)
    if let some inner := extractBracketValue name then
      if isArbitraryLength inner false then
        return some (#[("font-size", inner)], 50)
      if isArbitraryColor inner then
        return some (#[("color", inner)], 81)
    return none

  if b.startsWith "border-" then
    let name := strDrop b 7
    if let some col := resolveColorValue name theme then
      return some (#[("border-color", col)], 82)
    if let some inner := extractBracketValue name then
      if isArbitraryLength inner false then
        return some (#[("border-width", inner), ("border-style", "solid")], 0)
      if isArbitraryColor inner then
        return some (#[("border-color", inner)], 82)
    return none

  -- 15. Transition Duration (`duration-*`)
  if b.startsWith "duration-" then
    let rest := strDrop b 9
    if isAllDigits rest then
      return some (#[("transition-duration", s!"{rest}ms")], 90)
    return none

  -- 16. Animations (`animate-none|spin|ping|pulse|bounce`, arbitrary `animate-[...]`)
  if b.startsWith "animate-" then
    let rest := strDrop b 8
    if rest == "none" then
      return some (#[("animation", "none")], 91)
    if let some (_, anim, _) := animations.find? (fun (k, _, _) => k == rest) then
      return some (#[("animation", anim)], 91)
    if let some inner := extractBracketValue rest then
      return some (#[("animation", inner)], 91)
    return none

  return none

/-! ## `Utility` Model, `resolve`, `css`, & `sheet` -/

structure Utility where
  token : String
  screen : Option String := none
  maxScreen : Option String := none
  dark : Bool := false
  states : Array String := #[]
  decls : Array (String × String) := #[]
  rank : Nat := 0
  /-- Top-level `@keyframes` block this utility depends on (`animate-spin` -> `@keyframes spin`). -/
  keyframes : Option String := none
  deriving Repr, Inhabited, BEq

private def utilitySortKey (u : Utility) : Nat × Nat × Nat × Nat × Nat × String :=
  let scr := match u.screen with
    | none => 0
    | some s => 1 + (screens.findIdx? (fun (k, _) => k == s) |>.getD 0)
  let mx := match u.maxScreen with
    | none => 0
    | some s => 10 - (screens.findIdx? (fun (k, _) => k == s) |>.getD 0)
  let dk := if u.dark then 1 else 0
  let st := u.states.foldl (init := 0) fun acc s =>
    acc + 1 + (states.findIdx? (fun (k, _) => k == s) |>.getD 0)
  (scr, mx, dk, st, u.rank, u.token)

private def utilityLt (a b : Utility) : Bool :=
  let (s1, m1, d1, st1, r1, t1) := utilitySortKey a
  let (s2, m2, d2, st2, r2, t2) := utilitySortKey b
  if s1 != s2 then s1 < s2
  else if m1 != m2 then m1 < m2
  else if d1 != d2 then d1 < d2
  else if st1 != st2 then st1 < st2
  else if r1 != r2 then r1 < r2
  else Toolchain.byteLt t1 t2

/-- Split a utility token on `':'` at bracket depth 0 (`hover:w-[10px]` -> `#["hover", "w-[10px]"]`). -/
private def splitVariants (token : String) : Array String := Id.run do
  let cs := token.toList.toArray
  let n := cs.size
  let mut parts : Array String := #[]
  let mut cur : Array Char := #[]
  let mut bDepth : Int := 0
  for i in [0:n] do
    let c := cs[i]!
    if c == '[' then
      bDepth := bDepth + 1
      cur := cur.push c
    else if c == ']' then
      bDepth := bDepth - 1
      cur := cur.push c
    else if c == ':' && bDepth == 0 then
      parts := parts.push (String.ofList cur.toList)
      cur := #[]
    else
      cur := cur.push c
  parts := parts.push (String.ofList cur.toList)
  return parts

/-- Resolve a single utility class token (with responsive/dark/state variants) against `theme`. -/
def resolve (token : String) (theme : Array String := #[]) : Option Utility := Id.run do
  if token.isEmpty then return none
  let parts := splitVariants token
  if parts.isEmpty then return none
  let baseTok := parts[parts.size - 1]!
  if baseTok.isEmpty then return none
  let mut scr : Option String := none
  let mut maxScr : Option String := none
  let mut dk := false
  let mut sts : Array String := #[]
  for i in [0 : parts.size - 1] do
    let v := parts[i]!
    if (screens.any fun (k, _) => k == v) && scr.isNone then
      scr := some v
    else if v.startsWith "max-" && (screens.any fun (k, _) => k == strDrop v 4) && maxScr.isNone then
      maxScr := some (strDrop v 4)
    else if v == "dark" && !dk then
      dk := true
    else if (states.any fun (k, _) => k == v) && !sts.contains v then
      sts := sts.push v
    else
      return none
  let some (decls, rank) := resolveBase baseTok theme
    | return none
  return some {
    token
    screen := scr
    maxScreen := maxScr
    dark := dk
    states := sts
    decls
    rank
    keyframes := keyframesForBase baseTok
  }

/-- Generate canonical `@layer utilities { ... }` CSS text and sorted used utility tokens. -/
def css (tokens : Array String) (theme : Array String := #[]) : String × Array String := Id.run do
  -- Deduplicate tokens deterministically in C-locale byte order
  let sortedToks := Toolchain.sortByteOrder tokens
  let mut uniqToks : Array String := Array.mkEmpty sortedToks.size
  for t in sortedToks do
    if arrBack? uniqToks != some t then
      uniqToks := uniqToks.push t
  let mut utils : Array Utility := #[]
  for t in uniqToks do
    if let some u := resolve t theme then
      utils := utils.push u
  let ordered := utils.qsort utilityLt
  let mut lines : Array String := #["@layer utilities {"]
  for u in ordered do
    let stateSuffix := u.states.foldl (init := "") fun acc s =>
      let ps := (states.find? fun (k, _) => k == s).map Prod.snd |>.getD ""
      acc ++ ps
    let sel := "." ++ CssParser.cssEscapeIdent u.token ++ stateSuffix
    let bodyParts := u.decls.map fun (p, v) => s!"{p}: {v};"
    let body := " ".intercalate bodyParts.toList
    let mut conds : Array String := #[]
    if let some s := u.screen then
      if let some (_, px) := screens.find? (fun (k, _) => k == s) then
        conds := conds.push s!"(min-width: {px}px)"
    if let some ms := u.maxScreen then
      if let some (_, px) := screens.find? (fun (k, _) => k == ms) then
        conds := conds.push s!"(max-width: {px - 1}.98px)"
    if u.dark then
      conds := conds.push "(prefers-color-scheme: dark)"
    if conds.isEmpty then
      lines := lines.push s!"  {sel} \{ {body} }"
    else
      let mq := " and ".intercalate conds.toList
      lines := lines.push s!"  @media {mq} \{\n    {sel} \{ {body} }\n  }"
  lines := lines.push "}"
  -- Tailwind-standard `@keyframes` for used `animate-*` utilities (top level, after the layer, in
  -- fixed table order, each emitted once regardless of variants)
  for (_, _, kf) in animations do
    if ordered.any (fun u => u.keyframes == some kf) then
      lines := lines.push kf
  let text := "\n".intercalate lines.toList ++ "\n"
  return (text, ordered.map (·.token))

/-- Generate `@layer utilities` and parse it into a `Sheet` (`kind := "utilities"`).
    Returns `(none, #[])` when no utility tokens resolve, or `(some sheet, usedTokens)`. -/
def sheet (tokens : Array String) (theme : Array String := #[])
    (orderKey : Nat × String := (0, "")) : Except CliError (Option Sheet × Array String) := do
  let (utilCss, used) := css tokens theme
  if used.isEmpty then
    return (none, #[])
  let sh ← CssParser.parseGlobal utilCss "<lakeport utilities>" "" orderKey "utilities"
  return (some sh, used)

end LakeportCli.Utilities
