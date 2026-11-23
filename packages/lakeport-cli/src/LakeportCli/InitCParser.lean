import LakeportCli.InitSemanticSpec

/-!
# LakeportCli.InitCParser

Pure total Lean 4.35 implementation of `lean435-init-c-parser/3`.
Parses exact generated C translation units emitted by Lean 4.35's `EmitC.lean` into
candidate `InitDesc` descriptors with zero `partial`, zero `unsafe`, and zero `sorry`.
The two theorems below establish rejection and metadata properties of the executed
parser. They do not prove ISO C semantic purity or C-to-object correspondence.

Any unrecognized preprocessor directive, line splice, GNU/C23 attribute, inline asm,
shadowed runtime primitive, duplicate helper/init definition, unisolated guard variable,
or unverified helper statement fails closed (`hasForbiddenCtorOrAsm = true` or
`LocalEffect.effectfulOrUnknown`).
-/

namespace LakeportCli.InitCParser

open LakeportCli.InitSemanticSpec

/-! ## Whitelists & Constants (Pinned Lean 4.35 EmitC.lean) -/

def allowedEmitCDirectives : List String := [
  "#include <lean/lean.h>",
  "#if defined(__clang__)",
  "#pragma clang diagnostic ignored \"-Wunused-parameter\"",
  "#pragma clang diagnostic ignored \"-Wunused-label\"",
  "#elif defined(__GNUC__) && !defined(__CLANG__)",
  "#pragma GCC diagnostic ignored \"-Wunused-parameter\"",
  "#pragma GCC diagnostic ignored \"-Wunused-label\"",
  "#pragma GCC diagnostic ignored \"-Wunused-but-set-variable\"",
  "#endif",
  "#ifdef __cplusplus"
]

def pureRuntimeUnaryIntFns : List String := [
  "lean_box",
  "lean_unsigned_to_nat"
]

def pureRuntimeUnaryVarArgType? : String → Option String
  | "lean_box_uint32" => some "uint32_t"
  | "lean_box_uint64" => some "uint64_t"
  | "lean_box_usize" => some "size_t"
  | "lean_box_float" => some "double"
  | "lean_box_float32" => some "float"
  | "lean_nat_to_int" => some "lean_object*"
  | _ => none

def pureRuntimeCtorSetScalarSpec? : String → Option (String × Nat)
  | "lean_ctor_set_uint8" => some ("uint8_t", 1)
  | "lean_ctor_set_uint16" => some ("uint16_t", 2)
  | "lean_ctor_set_uint32" => some ("uint32_t", 4)
  | "lean_ctor_set_uint64" => some ("uint64_t", 8)
  | "lean_ctor_set_usize" => some ("size_t", 8)
  | "lean_ctor_set_float" => some ("double", 8)
  | "lean_ctor_set_float32" => some ("float", 4)
  | _ => none

def reservedRuntimePrimitiveFns : List String := [
  "lean_box", "lean_unsigned_to_nat",
  "lean_box_uint32", "lean_box_uint64", "lean_box_usize",
  "lean_box_float", "lean_box_float32", "lean_nat_to_int",
  "lean_ctor_set",
  "lean_ctor_set_uint8", "lean_ctor_set_uint16", "lean_ctor_set_uint32",
  "lean_ctor_set_uint64", "lean_ctor_set_usize", "lean_ctor_set_float",
  "lean_ctor_set_float32",
  "lean_mk_empty_array_with_capacity",
  "lean_string_length",
  "lean_alloc_ctor",
  "lean_array_push",
  "lean_obj_once", "lean_uint8_once", "lean_uint16_once", "lean_uint32_once",
  "lean_uint64_once", "lean_usize_once", "lean_float_once", "lean_float32_once",
  "lean_mark_persistent",
  "lean_initialize_runtime_module",
  "lean_initialize",
  "lean_io_result_mk_ok",
  "lean_io_result_is_error",
  "lean_dec_ref"
]

def leanOnceFnNames : List String := [
  "lean_obj_once", "lean_uint8_once", "lean_uint16_once", "lean_uint32_once",
  "lean_uint64_once", "lean_usize_once", "lean_float_once", "lean_float32_once"
]

def scalarOrObjTypes : List String := [
  "lean_object*", "uint8_t", "uint16_t", "uint32_t", "uint64_t", "size_t", "double", "float"
]

def leanMaxCtorTag : Nat := 243
def leanMaxCtorFields : Nat := 256
def leanMaxCtorScalarsSize : Nat := 1024
def smallBoxedScalarBound : Nat := 1073741824 -- 2^30

/-! ## Pure Total String & Character Scanning Primitives -/

private def trimStr (s : String) : String :=
  s.trimAscii.toString

private def takeStr (s : String) (n : Nat) : String :=
  (s.take n).toString

private def dropStr (s : String) (n : Nat) : String :=
  (s.drop n).toString

private def dropEndStr (s : String) (n : Nat) : String :=
  (s.dropEnd n).toString

private def isSpaceChar (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\r' || c == '\n'

private def isHspaceChar (c : Char) : Bool :=
  c == ' ' || c == '\t'

private def isDigitChar (c : Char) : Bool :=
  '0' ≤ c && c ≤ '9'

private def isHexChar (c : Char) : Bool :=
  isDigitChar c || ('a' ≤ c && c ≤ 'f') || ('A' ≤ c && c ≤ 'F')

private def splitLines (s : String) : List String :=
  s.splitOn "\n"

private def stripCr (s : String) : String :=
  if s.endsWith "\r" then dropEndStr s 1 else s

def hasSubstring (hay needle : String) : Bool :=
  if needle.isEmpty then true
  else (hay.splitOn needle).length > 1

private def dedupSortStrings (xs : List String) : List String :=
  let arr := xs.toArray.qsort (· < ·)
  arr.foldl (init := []) fun acc s =>
    match acc with
    | last :: _ => if last == s then acc else s :: acc
    | [] => [s]
  |>.reverse

private def normalizeCType (raw : String) : String :=
  let t := trimStr raw
  if t.endsWith "*" then
    let base := trimStr (dropEndStr t 1)
    base ++ "*"
  else
    t

/-! ## Comment Stripping, Literal Masking & C++ Extern Wrapper Unwrapping -/

private inductive LexMode where
  | normal
  | lineComment
  | blockComment
  | stringLit (escaped : Bool)
  | charLit (escaped : Bool)

private def stripCommentsLoop : LexMode → List Char → List Char → Option (List Char)
  | .normal, [], acc => some acc.reverse
  | .lineComment, [], acc => some acc.reverse
  | .blockComment, [], _ => none
  | .stringLit _, [], _ => none
  | .charLit _, [], _ => none
  | .normal, '/' :: '/' :: rest, acc =>
    stripCommentsLoop .lineComment rest (' ' :: acc)
  | .normal, '/' :: '*' :: rest, acc =>
    stripCommentsLoop .blockComment rest (' ' :: acc)
  | .normal, '"' :: rest, acc =>
    stripCommentsLoop (.stringLit false) rest ('"' :: acc)
  | .normal, '\'' :: rest, acc =>
    stripCommentsLoop (.charLit false) rest ('\'' :: acc)
  | .normal, c :: rest, acc =>
    stripCommentsLoop .normal rest (c :: acc)
  | .lineComment, '\n' :: rest, acc =>
    stripCommentsLoop .normal rest ('\n' :: acc)
  | .lineComment, _ :: rest, acc =>
    stripCommentsLoop .lineComment rest acc
  | .blockComment, '*' :: '/' :: rest, acc =>
    stripCommentsLoop .normal rest acc
  | .blockComment, '\n' :: rest, acc =>
    stripCommentsLoop .blockComment rest ('\n' :: acc)
  | .blockComment, _ :: rest, acc =>
    stripCommentsLoop .blockComment rest acc
  | .stringLit true, c :: rest, acc =>
    stripCommentsLoop (.stringLit false) rest (c :: acc)
  | .stringLit false, '\\' :: rest, acc =>
    stripCommentsLoop (.stringLit true) rest ('\\' :: acc)
  | .stringLit false, '"' :: rest, acc =>
    stripCommentsLoop .normal rest ('"' :: acc)
  | .stringLit false, '\n' :: _, _ => none
  | .stringLit false, c :: rest, acc =>
    stripCommentsLoop (.stringLit false) rest (c :: acc)
  | .charLit true, c :: rest, acc =>
    stripCommentsLoop (.charLit false) rest (c :: acc)
  | .charLit false, '\\' :: rest, acc =>
    stripCommentsLoop (.charLit true) rest ('\\' :: acc)
  | .charLit false, '\'' :: rest, acc =>
    stripCommentsLoop .normal rest ('\'' :: acc)
  | .charLit false, '\n' :: _, _ => none
  | .charLit false, c :: rest, acc =>
    stripCommentsLoop (.charLit false) rest (c :: acc)

def stripCCommentsStrict (text : String) : Option String :=
  match stripCommentsLoop .normal text.toList [] with
  | none => none
  | some cs => some (String.ofList cs)

private def maskLiteralsLoop : LexMode → List Char → List Char → List Char
  | _, [], acc => acc.reverse
  | .normal, '"' :: rest, acc =>
    maskLiteralsLoop (.stringLit false) rest ('"' :: acc)
  | .normal, '\'' :: rest, acc =>
    maskLiteralsLoop (.charLit false) rest ('\'' :: acc)
  | .normal, c :: rest, acc =>
    maskLiteralsLoop .normal rest (c :: acc)
  | .stringLit true, c :: rest, acc =>
    let r := if c == '\n' then '\n' else ' '
    maskLiteralsLoop (.stringLit false) rest (r :: acc)
  | .stringLit false, '\\' :: rest, acc =>
    maskLiteralsLoop (.stringLit true) rest (' ' :: acc)
  | .stringLit false, '"' :: rest, acc =>
    maskLiteralsLoop .normal rest ('"' :: acc)
  | .stringLit false, c :: rest, acc =>
    let r := if c == '\n' then '\n' else ' '
    maskLiteralsLoop (.stringLit false) rest (r :: acc)
  | .charLit true, c :: rest, acc =>
    let r := if c == '\n' then '\n' else ' '
    maskLiteralsLoop (.charLit false) rest (r :: acc)
  | .charLit false, '\\' :: rest, acc =>
    maskLiteralsLoop (.charLit true) rest (' ' :: acc)
  | .charLit false, '\'' :: rest, acc =>
    maskLiteralsLoop .normal rest ('\'' :: acc)
  | .charLit false, c :: rest, acc =>
    let r := if c == '\n' then '\n' else ' '
    maskLiteralsLoop (.charLit false) rest (r :: acc)
  | .lineComment, c :: rest, acc => maskLiteralsLoop .normal rest (c :: acc)
  | .blockComment, c :: rest, acc => maskLiteralsLoop .normal rest (c :: acc)

def maskCLiterals (text : String) : String :=
  String.ofList (maskLiteralsLoop .normal text.toList [])

private def stripCppLinesLoop : List String → Nat → List String → Option (List String)
  | [], opened, acc =>
    if opened == 0 then some acc.reverse else none
  | l1 :: rest, opened, acc =>
    let s1 := trimStr (stripCr l1)
    if s1 == "#ifdef __cplusplus" then
      match rest with
      | l2 :: l3 :: tail =>
        let s2 := trimStr (stripCr l2)
        let s3 := trimStr (stripCr l3)
        if s2 == "extern \"C\" {" && s3 == "#endif" then
          stripCppLinesLoop tail (opened + 1) ("" :: "" :: "" :: acc)
        else if s2 == "}" && s3 == "#endif" then
          if opened == 0 then none
          else stripCppLinesLoop tail (opened - 1) ("" :: "" :: "" :: acc)
        else
          none
      | _ => none
    else
      stripCppLinesLoop rest opened (l1 :: acc)

def stripEmitCCplusplusWrapper (text : String) : Option String :=
  match stripCppLinesLoop (splitLines text) 0 [] with
  | none => none
  | some lines => some ("\n".intercalate lines)

private def computeBraceDepthsLoop : List Char → Nat → List Nat → Option (List Nat)
  | [], depth, acc =>
    if depth == 0 then some acc.reverse else none
  | '{' :: rest, depth, acc =>
    computeBraceDepthsLoop rest (depth + 1) (depth :: acc)
  | '}' :: rest, depth, acc =>
    if depth == 0 then none
    else computeBraceDepthsLoop rest (depth - 1) ((depth - 1) :: acc)
  | _ :: rest, depth, acc =>
    computeBraceDepthsLoop rest depth (depth :: acc)

def computeBraceDepths (masked : String) : Option (Array Nat) :=
  match computeBraceDepthsLoop masked.toList 0 [] with
  | none => none
  | some ds => some ds.toArray

/-! ## Forbidden TU Pattern Detection on Literal-Masked Source -/

private def scanIdentFrom (arr : Array Char) (start : Nat) (fuel : Nat) (acc : List Char) :
    String × Nat :=
  match fuel with
  | 0 => (String.ofList acc.reverse, start)
  | f + 1 =>
    if h : start < arr.size then
      let c := arr[start]
      if isCIdentContChar c then
        scanIdentFrom arr (start + 1) f (c :: acc)
      else
        (String.ofList acc.reverse, start)
    else
      (String.ofList acc.reverse, start)

private def skipSpacesFrom (arr : Array Char) (idx : Nat) (fuel : Nat) : Nat :=
  match fuel with
  | 0 => idx
  | f + 1 =>
    if h : idx < arr.size then
      if isSpaceChar arr[idx] then skipSpacesFrom arr (idx + 1) f
      else idx
    else idx

private def hasWordAt (arr : Array Char) (idx : Nat) (word : String) : Bool :=
  let prevOk :=
    if idx == 0 then true
    else
      match arr[idx - 1]? with
      | some pc => !isCIdentContChar pc
      | none => true
  if !prevOk then false
  else
    let wcs := word.toList
    let rec matchChars (i : Nat) : List Char → Bool
      | [] =>
        match arr[i]? with
        | some nc => !isCIdentContChar nc
        | none => true
      | c :: cs =>
        match arr[i]? with
        | some ac => if ac == c then matchChars (i + 1) cs else false
        | none => false
    matchChars idx wcs

private def findForbiddenTuPatternLoop (arr : Array Char) (idx : Nat) (fuel : Nat) : Option String :=
  match fuel with
  | 0 => none
  | f + 1 =>
    if h : idx < arr.size then
      let c := arr[idx]
      if c == '[' && arr[idx + 1]? == some '[' then
        some "c23_attribute_disallowed"
      else if c == '_' && hasWordAt arr idx "__attribute__" then
        let j := skipSpacesFrom arr (idx + 13) f
        if arr[j]? == some '(' && arr[j + 1]? == some '(' then
          some "gnu_attribute_disallowed"
        else
          findForbiddenTuPatternLoop arr (idx + 1) f
      else if c == '_' && hasWordAt arr idx "_Pragma" then
        let j := skipSpacesFrom arr (idx + 7) f
        if arr[j]? == some '(' then
          some "pragma_operator_disallowed"
        else
          findForbiddenTuPatternLoop arr (idx + 1) f
      else if (c == '_' && (hasWordAt arr idx "__asm__" || hasWordAt arr idx "__asm")) ||
              (c == 'a' && hasWordAt arr idx "asm") then
        some "inline_asm_disallowed"
      else if c == '.' && (hasWordAt arr (idx + 1) "init_array" ||
                           hasWordAt arr (idx + 1) "ctors" ||
                           hasWordAt arr (idx + 1) "preinit_array") then
        some "init_section_disallowed"
      else if c == '_' && hasWordAt arr idx "__mod_init_func" then
        some "init_section_disallowed"
      else
        findForbiddenTuPatternLoop arr (idx + 1) f
    else
      none

def findForbiddenTuPattern (masked : String) : Option String :=
  let arr := masked.toList.toArray
  findForbiddenTuPatternLoop arr 0 (arr.size + 1)

private def countWordOccurrencesLoop (arr : Array Char) (word : String) (wlen : Nat)
    (idx : Nat) (fuel : Nat) (count : Nat) : Nat :=
  match fuel with
  | 0 => count
  | f + 1 =>
    if idx < arr.size then
      if hasWordAt arr idx word then
        countWordOccurrencesLoop arr word wlen (idx + wlen) f (count + 1)
      else
        countWordOccurrencesLoop arr word wlen (idx + 1) f count
    else
      count

def countWordOccurrences (masked : String) (word : String) : Nat :=
  let arr := masked.toList.toArray
  let wlen := max 1 word.length
  countWordOccurrencesLoop arr word wlen 0 (arr.size + 1) 0

/-! ## Line-Based File-Scope Declaration & Function Body Extraction -/

private structure LineSpan where
  text       : String
  startChar  : Nat
  endChar    : Nat -- index of '\n' or arr.size
  startDepth : Nat

private def buildLineSpansLoop (arr : Array Char) (depths : Array Nat)
    (idx : Nat) (lineStart : Nat) (curChars : List Char) (fuel : Nat)
    (acc : List LineSpan) : List LineSpan :=
  match fuel with
  | 0 =>
    let s := String.ofList curChars.reverse
    let d := depths.getD lineStart 0
    ({ text := s, startChar := lineStart, endChar := idx, startDepth := d } :: acc).reverse
  | f + 1 =>
    if h : idx < arr.size then
      let c := arr[idx]
      if c == '\n' then
        let s := String.ofList curChars.reverse
        let d := depths.getD lineStart 0
        let span : LineSpan := { text := s, startChar := lineStart, endChar := idx, startDepth := d }
        buildLineSpansLoop arr depths (idx + 1) (idx + 1) [] f (span :: acc)
      else
        buildLineSpansLoop arr depths (idx + 1) lineStart (c :: curChars) f acc
    else
      let s := String.ofList curChars.reverse
      let d := depths.getD lineStart 0
      ({ text := s, startChar := lineStart, endChar := idx, startDepth := d } :: acc).reverse

private def buildLineSpans (masked : String) (depths : Array Nat) : List LineSpan :=
  let arr := masked.toList.toArray
  buildLineSpansLoop arr depths 0 0 [] (arr.size + 1) []

private def extractBalancedBracesLoop (unwrappedArr maskedArr : Array Char)
    (idx : Nat) (depth : Nat) (fuel : Nat) (acc : List Char) : Option (String × Nat) :=
  match fuel with
  | 0 => none
  | f + 1 =>
    if h : idx < maskedArr.size then
      let mc := maskedArr[idx]
      let uc := unwrappedArr.getD idx mc
      if mc == '{' then
        extractBalancedBracesLoop unwrappedArr maskedArr (idx + 1) (depth + 1) f (uc :: acc)
      else if mc == '}' then
        if depth == 1 then
          some (String.ofList acc.reverse, idx + 1)
        else if depth == 0 then
          none
        else
          extractBalancedBracesLoop unwrappedArr maskedArr (idx + 1) (depth - 1) f (uc :: acc)
      else
        extractBalancedBracesLoop unwrappedArr maskedArr (idx + 1) depth f (uc :: acc)
    else
      none

def extractBalancedBraces (unwrapped masked : String) (openBraceIdx : Nat) : Option (String × Nat) :=
  let uArr := unwrapped.toList.toArray
  let mArr := masked.toList.toArray
  if mArr[openBraceIdx]? != some '{' then
    none
  else
    extractBalancedBracesLoop uArr mArr (openBraceIdx + 1) 1 (mArr.size + 1) []

private def tokenizeWords (s : String) : List String :=
  let rec go (cs : List Char) (cur : List Char) (acc : List String) : List String :=
    match cs with
    | [] =>
      let acc' := if cur.isEmpty then acc else String.ofList cur.reverse :: acc
      acc'.reverse
    | c :: rest =>
      if isSpaceChar c then
        if cur.isEmpty then go rest [] acc
        else go rest [] (String.ofList cur.reverse :: acc)
      else
        go rest (c :: cur) acc
  go s.toList [] []

private def stripTrailingSemiOrEq (tok : String) : String :=
  if tok.endsWith ";" || tok.endsWith "=" then dropEndStr tok 1 else tok

private def parseGuardDeclLine (line : String) : Option String :=
  let s := trimStr (stripCr line)
  if !s.startsWith "static " || !s.endsWith ";" then none
  else
    let body := trimStr (dropEndStr s 1)
    match body.splitOn "=" with
    | [lhsRaw, rhsRaw] =>
      let rhs := trimStr rhsRaw
      if rhs != "false" && rhs != "0" then none
      else
        match tokenizeWords lhsRaw with
        | ["static", ty, gname] =>
          if (ty == "bool" || ty == "uint8_t") && isValidCIdent gname then some gname else none
        | _ => none
    | _ => none

private structure GlobalDeclHit where
  name          : String
  isStaticConst : Bool
  isStaticStr   : Bool
  isOnceCell    : Bool

private def parseGlobalDeclLine (line : String) : Option GlobalDeclHit :=
  let raw := stripCr line
  if !(raw.startsWith "LEAN_EXPORT " || raw.startsWith "static ") then none
  else
    let s := trimStr raw
    -- Must end with `;` or contain `=` (file-scope object declaration/definition, not function def ending with `{`)
    if (!hasSubstring s "=" && s.endsWith "{") || (!s.endsWith ";" && !hasSubstring s "=") then none
    else
      let lhs := match s.splitOn "=" with
        | first :: _ => trimStr first
        | [] => ""
      let lhsNoSemi := if lhs.endsWith ";" then trimStr (dropEndStr lhs 1) else lhs
      -- Exclude function prototypes containing `(`
      if hasSubstring lhsNoSemi "(" then none
      else
        let toks := tokenizeWords lhsNoSemi
        match toks with
        | storage :: rest =>
          if storage != "LEAN_EXPORT" && storage != "static" then none
          else
            let (isConst, rest2) :=
              match rest with
              | "const" :: tl => (true, tl)
              | _ => (false, rest)
            -- Parse `<ty> [*] <name>` or `<ty*> <name>` or `<ty> *<name>`
            match rest2 with
            | [tyTok, nameTok] =>
              let tyClean := if tyTok.endsWith "*" then dropEndStr tyTok 1 else tyTok
              let nameClean := if nameTok.startsWith "*" then dropStr nameTok 1 else nameTok
              if isValidCIdent tyClean && isValidCIdent nameClean then
                some {
                  name := nameClean
                  isStaticConst := storage == "static" && isConst
                  isStaticStr := storage == "static" && isConst && tyClean == "lean_string_object"
                  isOnceCell := storage == "static" && tyClean == "lean_once_cell_t"
                }
              else none
            | [tyTok, "*", nameTok] =>
              if isValidCIdent tyTok && isValidCIdent nameTok then
                some {
                  name := nameTok
                  isStaticConst := storage == "static" && isConst
                  isStaticStr := storage == "static" && isConst && tyTok == "lean_string_object"
                  isOnceCell := storage == "static" && tyTok == "lean_once_cell_t"
                }
              else none
            | _ => none
        | [] => none

private def findLastCharIdxLoop (arr : Array Char) (target : Char) (idx : Nat) : Option Nat :=
  match idx with
  | 0 => none
  | i + 1 =>
    if arr[i]? == some target then some i
    else findLastCharIdxLoop arr target i

private def findLastCharIdx (s : String) (target : Char) : Option Nat :=
  let arr := s.toList.toArray
  findLastCharIdxLoop arr target arr.size

private def findFirstCharIdxLoop (arr : Array Char) (target : Char) (idx : Nat) (fuel : Nat) : Option Nat :=
  match fuel with
  | 0 => none
  | f + 1 =>
    if h : idx < arr.size then
      if arr[idx] == target then some idx
      else findFirstCharIdxLoop arr target (idx + 1) f
    else none

private def findFirstCharIdx (s : String) (target : Char) : Option Nat :=
  let arr := s.toList.toArray
  findFirstCharIdxLoop arr target 0 (arr.size + 1)

private def parseTopLevelFnHeaderName (line : String) : Option String :=
  let s := trimStr (stripCr line)
  if !s.endsWith "{" then none
  else
    let beforeBrace := trimStr (dropEndStr s 1)
    if !beforeBrace.endsWith ")" then none
    else
      match findFirstCharIdx beforeBrace '(' with
      | none => none
      | some lparen =>
        let head := trimStr (takeStr beforeBrace lparen)
        let toks := tokenizeWords head
        match toks.reverse with
        | [] => none
        | lastTok :: _ =>
          let clean := String.ofList (lastTok.toList.dropWhile (· == '*'))
          if isValidCIdent clean then some clean else none

private def parseStaticInitHelperHeader (line : String) : Option String :=
  let s := trimStr (stripCr line)
  if !s.startsWith "static " || !s.endsWith "{" then none
  else
    let beforeBrace := trimStr (dropEndStr s 1)
    match findFirstCharIdx beforeBrace '(' with
    | none => none
    | some lparen =>
      let params := trimStr (dropStr beforeBrace (lparen + 1))
      if !params.endsWith ")" then none
      else
        let inner := trimStr (dropEndStr params 1)
        if inner != "void" then none
        else
          let head := trimStr (takeStr beforeBrace lparen)
          let toks := tokenizeWords head
          match toks with
          | "static" :: rest =>
            let rest2 := match rest with | "const" :: tl => tl | _ => rest
            match rest2 with
            | [tyTok, fnTok] =>
              let tyNorm := normalizeCType tyTok
              let fnClean := if fnTok.startsWith "*" then dropStr fnTok 1 else fnTok
              let tyFull := if fnTok.startsWith "*" then normalizeCType (tyTok ++ "*") else tyNorm
              if scalarOrObjTypes.contains tyFull && fnClean.startsWith "_init_" && isValidCIdent fnClean then
                some fnClean
              else none
            | [tyTok, "*", fnTok] =>
              let tyFull := normalizeCType (tyTok ++ "*")
              if scalarOrObjTypes.contains tyFull && fnTok.startsWith "_init_" && isValidCIdent fnTok then
                some fnTok
              else none
            | _ => none
          | _ => none

private def parseInitFnHeader (line : String) : Option (String × String) :=
  let s := trimStr (stripCr line)
  if !s.endsWith "{" then none
  else
    let beforeBrace := trimStr (dropEndStr s 1)
    match findFirstCharIdx beforeBrace '(' with
    | none => none
    | some lparen =>
      let params := trimStr (dropStr beforeBrace (lparen + 1))
      if !params.endsWith ")" then none
      else
        let inner := trimStr (dropEndStr params 1)
        match tokenizeWords inner with
        | ["uint8_t", argName] =>
          if !isValidCIdent argName then none
          else
            let head := trimStr (takeStr beforeBrace lparen)
            let toks := tokenizeWords head
            let rest := match toks with | "LEAN_EXPORT" :: tl => tl | _ => toks
            let sym? : Option String :=
              match rest with
              | ["lean_object*", sym] => some sym
              | ["lean_object", "*", sym] => some sym
              | ["lean_object", starSym] =>
                if starSym.startsWith "*" then some (dropStr starSym 1) else none
              | _ => none
            match sym? with
            | some sym =>
              if isModInitSym sym && isValidCIdent sym then some (sym, argName) else none
            | none => none
        | _ => none

/-! ## Pure Constant-Construction Helper Verifier (`_init_*(void)`) -/

private structure TuGlobalInfo where
  localGlobals       : List String
  staticConstGlobals : List String
  staticConstStrings : List String
  staticOnceCells    : List String

private def lookupAssoc {α : Type} (xs : List (String × α)) (k : String) : Option α :=
  (xs.find? (fun p => p.1 == k)).map Prod.snd

private def insertAssoc {α : Type} (xs : List (String × α)) (k : String) (v : α) : List (String × α) :=
  (k, v) :: xs.filter (fun p => p.1 != k)

private def removeAssoc {α : Type} (xs : List (String × α)) (k : String) : List (String × α) :=
  xs.filter (fun p => p.1 != k)

private def parseVarDeclPart (part : String) : Option (String × String) :=
  let p := trimStr part
  let toks := tokenizeWords p
  match toks with
  | [tyTok, nameTok] =>
    let (tyFull, vname) :=
      if nameTok.startsWith "*" then (normalizeCType (tyTok ++ "*"), dropStr nameTok 1)
      else (normalizeCType tyTok, nameTok)
    if scalarOrObjTypes.contains tyFull && isValidCIdent vname then some (vname, tyFull) else none
  | [tyTok, "*", nameTok] =>
    let tyFull := normalizeCType (tyTok ++ "*")
    if scalarOrObjTypes.contains tyFull && isValidCIdent nameTok then some (nameTok, tyFull) else none
  | _ => none

private def parseVarDeclLine (ln : String) (varTypes : List (String × String)) :
    Option (List (String × String)) :=
  if !ln.endsWith ";" then none
  else
    let parts := (ln.splitOn ";").map trimStr |>.filter (fun s => !s.isEmpty)
    if parts.isEmpty then none
    else
      let rec go (ps : List String) (acc : List (String × String)) : Option (List (String × String)) :=
        match ps with
        | [] => some acc
        | p :: rest =>
          match parseVarDeclPart p with
          | none => none
          | some (vn, vt) =>
            if (lookupAssoc acc vn).isSome then none
            else go rest ((vn, vt) :: acc)
      go parts varTypes

private def parseUnsignedNatLit (s : String) : Option Nat :=
  let t := trimStr s
  let core := if t.endsWith "u" then dropEndStr t 1 else t
  if core.isEmpty || !core.toList.all isDigitChar then none
  else core.toNat?

private def isScalarLiteral (rhs : String) : Bool :=
  let cs := rhs.toList
  let body := (cs.reverse.dropWhile (fun c => c == 'u' || c == 'U' || c == 'l' || c == 'L' || c == 'f' || c == 'F')).reverse
  match body with
  | [] => false
  | '0' :: 'x' :: hexDigits => !hexDigits.isEmpty && hexDigits.all isHexChar
  | _ =>
    let s := String.ofList body
    match s.splitOn "." with
    | [d] => !d.isEmpty && d.toList.all isDigitChar
    | [d1, d2] => !d1.isEmpty && !d2.isEmpty && d1.toList.all isDigitChar && d2.toList.all isDigitChar
    | _ => false

private def parseSingleCallExpr (rhs : String) : Option (String × List String) :=
  match findFirstCharIdx rhs '(' with
  | none => none
  | some lp =>
    if !rhs.endsWith ")" then none
    else
      let fnName := trimStr (takeStr rhs lp)
      if !isValidCIdent fnName then none
      else
        let argsStr := trimStr (dropEndStr (dropStr rhs (lp + 1)) 1)
        -- Disallow nested parentheses inside argument list
        if hasSubstring argsStr "(" || hasSubstring argsStr ")" then none
        else if argsStr.isEmpty then some (fnName, [])
        else some (fnName, (argsStr.splitOn ",").map trimStr)

private def parseObjCastExpr (rhs : String) : Option String :=
  -- Exact EmitC pattern: `((lean_object*)(gname))` or `((lean_object *)(gname))`
  let s := trimStr rhs
  if !(s.startsWith "((lean_object") || !s.endsWith "))" then none
  else
    let inner := dropEndStr (dropStr s 2) 2
    match inner.splitOn ")(" with
    | [tyPart, gPart] =>
      if normalizeCType tyPart == "lean_object*" && isValidCIdent (trimStr gPart) then
        some (trimStr gPart)
      else none
    | _ => none

private inductive RhsProvenance where
  | none
  | freshCtor (numObjs : Nat) (scalarSz : Nat)
  | freshArray (consumed : Option String)
  | smallBoxedScalar
  | stringPtr

private structure HelperState where
  varTypes          : List (String × String)
  initialized       : List String
  freshCtors        : List (String × (Nat × Nat))
  freshArrays       : List String
  smallBoxedScalars : List String
  stringPtrs        : List String
  mutatedGlobals    : List String
  sawReturn         : Bool

private def HelperState.empty : HelperState :=
  { varTypes := [], initialized := [], freshCtors := [], freshArrays := [],
    smallBoxedScalars := [], stringPtrs := [], mutatedGlobals := [], sawReturn := false }

private def verifyPureHelperLines
    (tuGlobals : TuGlobalInfo) (prevInitGlobals : List String) (fnName : String)
    (verifySub : String → Except String (List String))
    (rawLines : List String) : Except String HelperState :=
  let rec stepLines (lines : List String) (st : HelperState) : Except String HelperState :=
    match lines with
    | [] => .ok st
    | ln :: rest =>
      if st.sawReturn then
        if ln == "}" then stepLines rest st
        else .error s!"trailing_stmt_after_return:{fnName}:{takeStr ln 40}"
      else if ln == "_start:" || ln == "{" || ln == "}" then
        stepLines rest st
      else
        match parseVarDeclLine ln st.varTypes with
        | some vt' => stepLines rest { st with varTypes := vt' }
        | none =>
          -- Return initialized local variable: `return <var>;`
          if ln.startsWith "return " && ln.endsWith ";" then
            let rvar := trimStr (dropEndStr (dropStr ln 7) 1)
            if !isValidCIdent rvar then
              .error s!"unrecognized_init_helper_stmt:{fnName}:{takeStr ln 50}"
            else if (lookupAssoc st.varTypes rvar).isNone then
              .error s!"return_undeclared_var:{fnName}:{rvar}"
            else if !st.initialized.contains rvar then
              .error s!"return_uninitialized_var:{fnName}:{rvar}"
            else
              stepLines rest { st with sawReturn := true }
          -- Constructor setter: `lean_ctor_set*(obj, slot, val);`
          else if ln.startsWith "lean_ctor_set" && ln.endsWith ";" then
            match parseSingleCallExpr (dropEndStr ln 1) with
            | some (csetFn, [objV, slotStr, valV]) =>
              if !isValidCIdent objV then
                .error s!"ctor_set_invalid_obj:{fnName}:{objV}"
              else
                match lookupAssoc st.freshCtors objV, parseUnsignedNatLit slotStr with
                | none, _ => .error s!"ctor_set_non_fresh_or_aliased_obj:{fnName}:{objV}"
                | _, none => .error s!"ctor_set_invalid_slot:{fnName}:{slotStr}"
                | some (numObjs, scalarSz), some slot =>
                  if csetFn == "lean_ctor_set" then
                    if !(slot < numObjs) then
                      .error s!"ctor_set_slot_oob:{fnName}:{objV}:{slot}>={numObjs}"
                    else if !st.initialized.contains valV || lookupAssoc st.varTypes valV != some "lean_object*" then
                      .error s!"ctor_set_invalid_obj_val:{fnName}:{valV}"
                    else
                      stepLines rest st
                  else
                    match pureRuntimeCtorSetScalarSpec? csetFn with
                    | none => .error s!"disallowed_ctor_set:{fnName}:{csetFn}"
                    | some (reqTy, width) =>
                      if !(slot + width <= scalarSz) then
                        .error s!"ctor_set_scalar_oob:{fnName}:{objV}:{slot}+{width}>{scalarSz}"
                      else if (parseUnsignedNatLit valV).isSome then
                        if reqTy == "double" || reqTy == "float" then
                          .error s!"ctor_set_int_for_float:{fnName}:{valV}"
                        else
                          stepLines rest st
                      else if !st.initialized.contains valV || lookupAssoc st.varTypes valV != some reqTy then
                        .error s!"ctor_set_scalar_type_or_uninit:{fnName}:{valV}"
                      else
                        stepLines rest st
            | _ => .error s!"unrecognized_ctor_set:{fnName}:{takeStr ln 50}"
          -- Local variable assignment: `<lhs> = <rhs>;`
          else if ln.endsWith ";" then
            let stmt := dropEndStr ln 1
            match findFirstCharIdx stmt '=' with
            | none => .error s!"unrecognized_init_helper_stmt:{fnName}:{takeStr ln 50}"
            | some eqIdx =>
              let lhs := trimStr (takeStr stmt eqIdx)
              let rhs := trimStr (dropStr stmt (eqIdx + 1))
              if !isValidCIdent lhs then
                .error s!"unrecognized_init_helper_stmt:{fnName}:{takeStr ln 50}"
              else
                match lookupAssoc st.varTypes lhs with
                | none => .error s!"non_local_store_in_init_helper:{fnName}:{lhs}"
                | some lhsType =>
                  let stCleared : HelperState := {
                    st with
                    freshCtors := removeAssoc st.freshCtors lhs
                    freshArrays := st.freshArrays.filter (· != lhs)
                    smallBoxedScalars := st.smallBoxedScalars.filter (· != lhs)
                    stringPtrs := st.stringPtrs.filter (· != lhs)
                  }
                  -- Verify pure RHS
                  let rhsRes : Except String (RhsProvenance × List String) :=
                    if isScalarLiteral rhs then
                      if lhsType == "lean_object*" then
                        .error s!"scalar_lit_assigned_to_obj_ptr:{rhs}"
                      else .ok (.none, [])
                    else if (lookupAssoc stCleared.varTypes rhs).isSome then
                      if !stCleared.initialized.contains rhs then
                        .error s!"use_before_init:{rhs}"
                      else if lookupAssoc stCleared.varTypes rhs != some lhsType then
                        .error s!"local_var_type_mismatch:{rhs}"
                      else
                        let prov :=
                          if stCleared.smallBoxedScalars.contains rhs then .smallBoxedScalar
                          else if stCleared.stringPtrs.contains rhs then .stringPtr
                          else .none
                        .ok (prov, [])
                    else if tuGlobals.staticConstGlobals.contains rhs || prevInitGlobals.contains rhs then
                      .ok (.none, [])
                    else if tuGlobals.localGlobals.contains rhs then
                      .error s!"uninitialized_or_mutable_local_global_read:{rhs}"
                    else
                      match parseObjCastExpr rhs with
                      | some gname =>
                        if lhsType != "lean_object*" then
                          .error s!"obj_cast_to_non_obj:{lhsType}"
                        else if !tuGlobals.staticConstGlobals.contains gname then
                          .error s!"cast_non_static_const_global:{gname}"
                        else
                          let prov := if tuGlobals.staticConstStrings.contains gname then .stringPtr else .none
                          .ok (prov, [])
                      | none =>
                        match parseSingleCallExpr rhs with
                        | none => .error s!"unrecognized_rhs:{takeStr rhs 50}"
                        | some (cfn, args) =>
                          if pureRuntimeUnaryIntFns.contains cfn then
                            match args with
                            | [arg] =>
                              match parseUnsignedNatLit arg with
                              | none => .error s!"non_nat_arg_to_box:{cfn}:{arg}"
                              | some val =>
                                if lhsType != "lean_object*" then
                                  .error s!"box_fn_to_non_obj:{lhsType}"
                                else
                                  let prov := if val < smallBoxedScalarBound then .smallBoxedScalar else .none
                                  .ok (prov, [])
                            | _ => .error s!"bad_arity:{cfn}"
                          else if cfn == "lean_mk_empty_array_with_capacity" then
                            match args with
                            | [capV] =>
                              if lhsType != "lean_object*" then
                                .error s!"array_alloc_to_non_obj:{lhsType}"
                              else if !stCleared.initialized.contains capV || !stCleared.smallBoxedScalars.contains capV then
                                .error s!"array_capacity_not_verified_small_scalar:{capV}"
                              else
                                .ok (.freshArray none, [])
                            | _ => .error s!"bad_arity:{cfn}"
                          else if cfn == "lean_string_length" then
                            match args with
                            | [sv] =>
                              if lhsType != "lean_object*" then
                                .error s!"string_length_to_non_obj:{lhsType}"
                              else if !stCleared.initialized.contains sv || !stCleared.stringPtrs.contains sv then
                                .error s!"string_length_non_static_string:{sv}"
                              else
                                .ok (.smallBoxedScalar, [])
                            | _ => .error s!"bad_arity:{cfn}"
                          else if (pureRuntimeUnaryVarArgType? cfn).isSome then
                            match pureRuntimeUnaryVarArgType? cfn, args with
                            | some reqArgTy, [argV] =>
                              if lhsType != "lean_object*" then
                                .error s!"unary_box_to_non_obj:{lhsType}"
                              else if !stCleared.initialized.contains argV then
                                .error s!"use_before_init:{argV}"
                              else if lookupAssoc stCleared.varTypes argV != some reqArgTy then
                                .error s!"unary_arg_type_mismatch:{cfn}({argV})"
                              else
                                let prov :=
                                  if cfn == "lean_nat_to_int" && stCleared.smallBoxedScalars.contains argV then
                                    .smallBoxedScalar
                                  else .none
                                .ok (prov, [])
                            | _, _ => .error s!"bad_arity:{cfn}"
                          else if cfn == "lean_alloc_ctor" then
                            match args with
                            | [tStr, nStr, sStr] =>
                              if lhsType != "lean_object*" then
                                .error s!"alloc_ctor_to_non_obj:{lhsType}"
                              else
                                match parseUnsignedNatLit tStr, parseUnsignedNatLit nStr, parseUnsignedNatLit sStr with
                                | some tag, some numObjs, some scalarSz =>
                                  if tag > leanMaxCtorTag || numObjs >= leanMaxCtorFields || scalarSz >= leanMaxCtorScalarsSize then
                                    .error s!"alloc_ctor_bounds_violation:({tag},{numObjs},{scalarSz})"
                                  else
                                    .ok (.freshCtor numObjs scalarSz, [])
                                | _, _, _ => .error s!"alloc_ctor_non_const_args:{rhs}"
                            | _ => .error s!"bad_arity:{cfn}"
                          else if cfn == "lean_array_push" then
                            match args with
                            | [arrV, elemV] =>
                              if lhsType != "lean_object*" then
                                .error s!"array_push_to_non_obj:{lhsType}"
                              else if !stCleared.freshArrays.contains arrV then
                                .error s!"array_push_non_fresh_array:{arrV}"
                              else if !stCleared.initialized.contains elemV || lookupAssoc stCleared.varTypes elemV != some "lean_object*" then
                                .error s!"array_push_invalid_elem:{elemV}"
                              else
                                .ok (.freshArray (some arrV), [])
                            | _ => .error s!"bad_arity:{cfn}"
                          else if leanOnceFnNames.contains cfn then
                            match args with
                            | [gValRef, gOnceRef, calleeInit] =>
                              if !gValRef.startsWith "&" || !gOnceRef.startsWith "&" then
                                .error s!"lean_once_missing_addr_of:{rhs}"
                              else
                                let gVal := trimStr (dropStr gValRef 1)
                                let gOnce := trimStr (dropStr gOnceRef 1)
                                if !isValidCIdent gVal || !isValidCIdent gOnce || !calleeInit.startsWith "_init_" || !isValidCIdent calleeInit then
                                  .error s!"lean_once_invalid_ident:{rhs}"
                                else if !tuGlobals.localGlobals.contains gVal then
                                  .error s!"lean_obj_once_non_local_global:{gVal}"
                                else if !tuGlobals.staticOnceCells.contains gOnce then
                                  .error s!"lean_obj_once_non_local_once_cell:{gOnce}"
                                else
                                  match verifySub calleeInit with
                                  | .error err => .error err
                                  | .ok subMut => .ok (.none, gVal :: gOnce :: subMut)
                            | _ => .error s!"bad_arity:{cfn}"
                          else
                            .error s!"unrecognized_rhs:{takeStr rhs 50}"
                  match rhsRes with
                  | .error err => .error s!"impure_rhs_in_{fnName}:{err}"
                  | .ok (prov, rhsMut) =>
                    let init' := if stCleared.initialized.contains lhs then stCleared.initialized else lhs :: stCleared.initialized
                    let mut' := rhsMut ++ stCleared.mutatedGlobals
                    let stNext : HelperState :=
                      match prov with
                      | .none => { stCleared with initialized := init', mutatedGlobals := mut' }
                      | .freshCtor nObj scSz =>
                        { stCleared with
                          initialized := init', mutatedGlobals := mut',
                          freshCtors := insertAssoc stCleared.freshCtors lhs (nObj, scSz) }
                      | .freshArray consumed? =>
                        let arrs0 := match consumed? with
                          | some ca => stCleared.freshArrays.filter (· != ca)
                          | none => stCleared.freshArrays
                        { stCleared with
                          initialized := init', mutatedGlobals := mut',
                          freshArrays := lhs :: arrs0 }
                      | .smallBoxedScalar =>
                        { stCleared with
                          initialized := init', mutatedGlobals := mut',
                          smallBoxedScalars := lhs :: stCleared.smallBoxedScalars }
                      | .stringPtr =>
                        { stCleared with
                          initialized := init', mutatedGlobals := mut',
                          stringPtrs := lhs :: stCleared.stringPtrs }
                    stepLines rest stNext
          else
            .error s!"unrecognized_init_helper_stmt:{fnName}:{takeStr ln 50}"
  stepLines rawLines HelperState.empty

set_option maxHeartbeats 2000000 in
private def verifyPureHelperAux
    (helperBodies : List (String × String))
    (tuGlobals : TuGlobalInfo)
    (prevInitGlobals : List String)
    : Nat → String → List String → Except String (List String)
  | 0, fnName, _ => .error s!"helper_verification_depth_exceeded:{fnName}"
  | fuel + 1, fnName, visiting =>
    if visiting.contains fnName then
      .error s!"recursive_init_helper:{fnName}"
    else
      match lookupAssoc helperBodies fnName with
      | none => .error s!"missing_local_init_helper:{fnName}"
      | some body =>
        let visiting' := fnName :: visiting
        let rawLines := (splitLines body).map (fun l => trimStr (stripCr l)) |>.filter (fun l => !l.isEmpty)
        let result := verifyPureHelperLines tuGlobals prevInitGlobals fnName
          (fun calleeInit => verifyPureHelperAux helperBodies tuGlobals prevInitGlobals fuel calleeInit visiting') rawLines
        match result with
        | .error e => .error e
        | .ok stFinal =>
          if !stFinal.sawReturn then
            .error s!"missing_return_in_init_helper:{fnName}"
          else
            .ok (dedupSortStrings stFinal.mutatedGlobals)


/-! ## Single Initializer Function Parser (`parseSingleInitFn`) -/

private def isResDeclLine (ln : String) : Bool :=
  match tokenizeWords (if ln.endsWith ";" then dropEndStr ln 1 else "") with
  | ["lean_object*", "res"] => ln.endsWith ";"
  | ["lean_object", "*", "res"] => ln.endsWith ";"
  | ["lean_object", "*res"] => ln.endsWith ";"
  | _ => false

private def parseGuardCheckLine (ln : String) : Option String :=
  -- `if (<gname>) return lean_io_result_mk_ok(lean_box(0));`
  let s := trimStr ln
  if !s.startsWith "if" || !s.endsWith ";" then none
  else
    match findFirstCharIdx s '(', findFirstCharIdx s ')' with
    | some lp, some rp =>
      if !(lp < rp) then none
      else
        let prefixIf := trimStr (takeStr s lp)
        let gname := trimStr (takeStr (dropStr s (lp + 1)) (rp - lp - 1))
        let after := trimStr (dropStr s (rp + 1))
        if prefixIf != "if" || !isValidCIdent gname then none
        else
          -- Allow optional whitespace inside `lean_io_result_mk_ok(lean_box(0));`
          let compact := String.ofList (after.toList.filter (fun c => !isSpaceChar c))
          if compact == "returnlean_io_result_mk_ok(lean_box(0));" && after.startsWith "return " then
            some gname
          else none
    | _, _ => none

private def isGuardSetLine (ln gname : String) : Bool :=
  let s := trimStr ln
  if !s.endsWith ";" then false
  else
    match (dropEndStr s 1).splitOn "=" with
    | [lhs, rhs] =>
      trimStr lhs == gname && (trimStr rhs == "true" || trimStr rhs == "1")
    | _ => false

private def parseResCallLine (ln : String) : Option (String × String) :=
  -- `res = <callee>(<arg>);`
  let s := trimStr ln
  if !s.endsWith ";" then none
  else
    let body := dropEndStr s 1
    match findFirstCharIdx body '=' with
    | none => none
    | some eqIdx =>
      if trimStr (takeStr body eqIdx) != "res" then none
      else
        let rhs := trimStr (dropStr body (eqIdx + 1))
        match parseSingleCallExpr rhs with
        | some (callee, []) => some (callee, "")
        | some (callee, [arg]) => some (callee, arg)
        | _ => none

private def parseLocalConstInitLine (ln : String) : Option (String × String) :=
  -- `<gvar> = _init_<...>();`
  let s := trimStr ln
  if !s.endsWith ";" then none
  else
    let body := dropEndStr s 1
    match findFirstCharIdx body '=' with
    | none => none
    | some eqIdx =>
      let gvar := trimStr (takeStr body eqIdx)
      let rhs := trimStr (dropStr body (eqIdx + 1))
      if !isValidCIdent gvar then none
      else
        match parseSingleCallExpr rhs with
        | some (initFn, []) =>
          if initFn.startsWith "_init_" && isValidCIdent initFn then some (gvar, initFn) else none
        | _ => none

private def parseSingleInitFn
    (sym argName body : String)
    (tuGlobals : TuGlobalInfo)
    (helperBodies : List (String × String))
    (sourceSha256 : String) : InitDesc :=
  let phase := (initPhaseOfSymbol sym).getD .all
  let lines := (splitLines body).map (fun l => trimStr (stripCr l)) |>.filter (fun l => !l.isEmpty)
  let mkEffectful (guardVar : Option String) (boot : BootstrapKind)
      (callsRev : List String) (selfTail : Bool) (reason : String) : InitDesc :=
    { sym, phase, guardVar, bootstrap := boot, calls := callsRev.reverse,
      localEffect := .effectfulOrUnknown reason, selfTailReturn := selfTail, sourceSha256 }
  -- Optional `lean_object * res;`
  let lines1 := match lines with
    | ln :: rest => if isResDeclLine ln then rest else lines
    | [] => []
  -- Optional `(void)<arg>;`
  let lines2 := match lines1 with
    | ln :: rest => if ln == s!"(void){argName};" then rest else lines1
    | [] => []
  -- Optional guard pair
  let (guardVar?, lines3, guardErr?) :=
    match lines2 with
    | l1 :: l2 :: rest =>
      match parseGuardCheckLine l1 with
      | some gname =>
        if isGuardSetLine l2 gname then (some gname, rest, none)
        else (none, rest, some s!"malformed_guard_set:{takeStr l2 40}")
      | none => (none, lines2, none)
    | _ => (none, lines2, none)
  match guardErr? with
  | some err => mkEffectful none .none [] false err
  | none =>
    -- Optional runtime bootstrap call
    let (bootstrap, lines4) : BootstrapKind × List String :=
      match lines3 with
      | "lean_initialize_runtime_module();" :: rest => (.runtimeModule, rest)
      | "lean_initialize();" :: rest => (.fullLean, rest)
      | _ => (.none, lines3)
    let helperFuel := helperBodies.length + 32
    let rec loop (ls : List String) (sawReturn inLocalPhase selfTail : Bool)
        (callsRev localWritesRev mutatedAll : List String) : InitDesc :=
      match ls with
      | [] =>
        if !sawReturn then
          mkEffectful guardVar? bootstrap callsRev selfTail "missing_return"
        else if guardVar?.isNone then
          mkEffectful guardVar? bootstrap callsRev selfTail "unguarded_initializer"
        else if bootstrap == .fullLean then
          mkEffectful guardVar? bootstrap callsRev selfTail "full_lean_bootstrap"
        else
          let localWrites := localWritesRev.reverse
          let eff :=
            if localWrites.isEmpty then LocalEffect.pureNoLocal
            else
              let extra := (dedupSortStrings mutatedAll).filter (fun g => !localWrites.contains g)
              LocalEffect.pureLocalConsts (localWrites ++ extra)
          { sym, phase, guardVar := guardVar?, bootstrap, calls := callsRev.reverse,
            localEffect := eff, selfTailReturn := selfTail, sourceSha256 }
      | ln :: rest =>
        if sawReturn then
          mkEffectful guardVar? bootstrap callsRev selfTail s!"trailing_statement_after_return:{takeStr ln 40}"
        else if ln == "return lean_io_result_mk_ok(lean_box(0));" then
          loop rest true inLocalPhase selfTail callsRev localWritesRev mutatedAll
        else if ln == s!"return {sym}({argName});" then
          if guardVar?.isNone then
            mkEffectful guardVar? bootstrap callsRev selfTail "unguarded_self_tail_return"
          else
            loop rest true inLocalPhase true callsRev localWritesRev mutatedAll
        else
          match parseResCallLine ln with
          | some (callee, arg) =>
            if arg == argName then
              if inLocalPhase then
                mkEffectful guardVar? bootstrap callsRev selfTail s!"init_call_after_local_init:{callee}"
              else if !isModInitSym callee then
                mkEffectful guardVar? bootstrap callsRev selfTail s!"non_mod_init_call:{callee}"
              else
                match rest with
                | lErr :: lDec :: rest2 =>
                  if lErr != "if (lean_io_result_is_error(res)) return res;" then
                    mkEffectful guardVar? bootstrap callsRev selfTail s!"non_standard_err_check:{takeStr lErr 40}"
                  else if lDec != "lean_dec_ref(res);" then
                    mkEffectful guardVar? bootstrap callsRev selfTail s!"missing_lean_dec_ref:{takeStr lDec 40}"
                  else
                    loop rest2 false false selfTail (callee :: callsRev) localWritesRev mutatedAll
                | _ =>
                  mkEffectful guardVar? bootstrap callsRev selfTail s!"incomplete_call_triple:{callee}"
            else if arg.isEmpty then
              mkEffectful guardVar? bootstrap callsRev selfTail s!"user_or_builtin_io_init:{callee}"
            else
              mkEffectful guardVar? bootstrap callsRev selfTail s!"unrecognized_init_statement:{takeStr ln 50}"
          | none =>
            match parseLocalConstInitLine ln with
            | some (gvar, initFn) =>
              if !tuGlobals.localGlobals.contains gvar then
                mkEffectful guardVar? bootstrap callsRev selfTail s!"external_global_store:{gvar}"
              else
                match verifyPureHelperAux helperBodies tuGlobals localWritesRev helperFuel initFn [] with
                | .error hReason =>
                  mkEffectful guardVar? bootstrap callsRev selfTail s!"impure_local_const_init:{hReason}"
                | .ok subMut =>
                  let rest' := match rest with
                    | nextLn :: tail =>
                      if nextLn == s!"lean_mark_persistent({gvar});" then tail else rest
                    | [] => []
                  loop rest' false true selfTail callsRev (gvar :: localWritesRev) (gvar :: subMut ++ mutatedAll)
            | none =>
              mkEffectful guardVar? bootstrap callsRev selfTail s!"unrecognized_init_statement:{takeStr ln 50}"
    termination_by ls.length
    decreasing_by
      all_goals simp_wf
      all_goals first | omega | (split <;> (first | omega | (split <;> simp_all <;> omega)))
    loop lines4 false false false [] [] []

/-! ## Top-Level Translation Unit Parser (`lean435-init-c-parser/3`) -/

private def parseGeneratedCUnitCore (hashFn : String → String) (cText : String) (unitName : String) : ParsedCUnit :=
  let srcSha := hashFn cText
  let fail (reason : String) (locals : List String := []) : ParsedCUnit :=
    { unitName, sourceSha256 := srcSha, hasForbiddenCtorOrAsm := true,
      forbiddenReason := reason, inits := [], definedLocalGlobals := locals,
      parserVersion := currentParserVersion }
  if hasSubstring cText "\\\n" || hasSubstring cText "\\\r\n" then
    fail "line_splice_disallowed"
  else
    match stripCCommentsStrict cText with
    | none => fail "unterminated_comment_or_literal"
    | some stripped =>
      let badDirective? :=
        (splitLines stripped).findSome? fun rawLn =>
          let s := trimStr (stripCr rawLn)
          if s.startsWith "#" && !allowedEmitCDirectives.contains s then
            some s!"disallowed_preprocessor_directive:{takeStr s 50}"
          else none
      match badDirective? with
      | some bad => fail bad
      | none =>
        match stripEmitCCplusplusWrapper stripped with
        | none => fail "malformed_cplusplus_extern_guard"
        | some unwrapped =>
          let masked := maskCLiterals unwrapped
          match computeBraceDepths masked with
          | none => fail "unbalanced_braces_in_tu"
          | some depths =>
            match findForbiddenTuPattern masked with
            | some badPat => fail badPat
            | none =>
              let spans := buildLineSpans masked depths
              -- Reject any file-scope function definition shadowing a reserved runtime primitive
              let shadowHit? := spans.findSome? fun sp =>
                if sp.startDepth != 0 then none
                else
                  match parseTopLevelFnHeaderName sp.text with
                  | some fname =>
                    if reservedRuntimePrimitiveFns.contains fname then
                      some s!"shadowed_runtime_primitive:{fname}"
                    else none
                  | none => none
              match shadowHit? with
              | some sh => fail sh
              | none =>
                -- File-scope private zero-isolated guards (depth 0, exact 3 word-boundary occurrences)
                let privateZeroGuards := spans.foldl (init := []) fun acc sp =>
                  if sp.startDepth != 0 then acc
                  else
                    match parseGuardDeclLine sp.text with
                    | some gname =>
                      if countWordOccurrences masked gname == 3 && !acc.contains gname then gname :: acc
                      else acc
                    | none => acc
                -- File-scope TU-local globals, static consts, static const strings, static once cells
                let (locGlobs, scGlobs, scStrs, onceCells) :=
                  spans.foldl (init := ([], [], [], [])) fun (lg, sc, ss, oc) sp =>
                    if sp.startDepth != 0 then (lg, sc, ss, oc)
                    else
                      match parseGlobalDeclLine sp.text with
                      | none => (lg, sc, ss, oc)
                      | some hit =>
                        (hit.name :: lg,
                         if hit.isStaticConst then hit.name :: sc else sc,
                         if hit.isStaticStr then hit.name :: ss else ss,
                         if hit.isOnceCell then hit.name :: oc else oc)
                let localGlobalsSorted := dedupSortStrings locGlobs
                let tuGlobals : TuGlobalInfo := {
                  localGlobals := localGlobalsSorted
                  staticConstGlobals := dedupSortStrings scGlobs
                  staticConstStrings := dedupSortStrings scStrs
                  staticOnceCells := dedupSortStrings onceCells
                }
                -- Collect file-scope `static [const] <ty> _init_*(void) { ... }` bodies; reject duplicates
                let helperCollect : Except String (List (String × String)) :=
                  spans.foldlM (init := []) fun acc sp =>
                    if sp.startDepth != 0 then .ok acc
                    else
                      match parseStaticInitHelperHeader sp.text with
                      | none => .ok acc
                      | some fnName =>
                        if (lookupAssoc acc fnName).isSome then
                          .error s!"duplicate_init_helper_def:{fnName}"
                        else
                          match findLastCharIdx sp.text '{' with
                          | none => .error s!"unbalanced_helper_braces:{fnName}"
                          | some relBrace =>
                            match extractBalancedBraces unwrapped masked (sp.startChar + relBrace) with
                            | none => .error s!"unbalanced_helper_braces:{fnName}"
                            | some (body, _) => .ok ((fnName, body) :: acc)
                match helperCollect with
                | .error err => fail err localGlobalsSorted
                | .ok helperBodies =>
                  -- Parse all file-scope initializer functions; reject duplicate defs
                  let initCollect : Except String (List InitDesc) :=
                    spans.foldlM (init := []) fun acc sp =>
                      if sp.startDepth != 0 then .ok acc
                      else
                        match parseInitFnHeader sp.text with
                        | none => .ok acc
                        | some (sym, argName) =>
                          if acc.any (fun d => d.sym == sym) then
                            .error s!"duplicate_init_def_in_tu:{sym}"
                          else
                            match findLastCharIdx sp.text '{' with
                            | none => .error s!"unbalanced_braces:{sym}"
                            | some relBrace =>
                              match extractBalancedBraces unwrapped masked (sp.startChar + relBrace) with
                              | none => .error s!"unbalanced_braces:{sym}"
                              | some (body, _) =>
                                let desc0 := parseSingleInitFn sym argName body tuGlobals helperBodies srcSha
                                let desc :=
                                  match desc0.localEffect with
                                  | .effectfulOrUnknown _ => desc0
                                  | _ =>
                                    match desc0.guardVar with
                                    | some gv =>
                                      if privateZeroGuards.contains gv then desc0
                                      else { desc0 with localEffect := .effectfulOrUnknown "guard_not_private_zero_isolated" }
                                    | none =>
                                      { desc0 with localEffect := .effectfulOrUnknown "guard_not_private_zero_isolated" }
                                .ok (desc :: acc)
                  match initCollect with
                  | .error err => fail err localGlobalsSorted
                  | .ok initsRev =>
                    { unitName,
                      sourceSha256 := srcSha,
                      hasForbiddenCtorOrAsm := false,
                      forbiddenReason := "",
                      inits := initsRev.reverse,
                      definedLocalGlobals := localGlobalsSorted,
                      parserVersion := currentParserVersion }

/-- Stamp parser identity at the executed output boundary. Parsing decisions and
    descriptor payloads come directly from the strict core. -/
def parseGeneratedCUnit (hashFn : String → String) (cText unitName : String) : ParsedCUnit :=
  { parseGeneratedCUnitCore hashFn cText unitName with parserVersion := currentParserVersion }

/-! ## Pure Parser Fail-Closed Soundness Theorems -/

theorem parseGeneratedCUnit_rejects_lineSplice (hashFn : String → String) (cText unitName : String)
    (hSplice : hasSubstring cText "\\\n" = true ∨ hasSubstring cText "\\\r\n" = true) :
    (parseGeneratedCUnit hashFn cText unitName).hasForbiddenCtorOrAsm = true := by
  unfold parseGeneratedCUnit parseGeneratedCUnitCore
  rcases hSplice with h1 | h2
  · simp [h1]
  · simp [h2]

theorem parseGeneratedCUnit_stamps_parserVersion (hashFn : String → String) (cText unitName : String) :
    (parseGeneratedCUnit hashFn cText unitName).parserVersion = currentParserVersion := by
  rfl

end LakeportCli.InitCParser
