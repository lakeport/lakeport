/-!
# `GenerateSuite` — Deterministic 1,040-Case CSS Layout & Cascade Conformance Generator (suite v2)

Pure Lean 4.35 CLI generator (zero `sorry`, zero Python) emitting:
1. `examples/css-conformance-gallery/oracle/cases.json`
2. Per-category combined stylesheets `oracle/sheets/<category>.css`
3. Per-case self-contained stylesheets `oracle/sheets/<category>/<case-id>.css`

Suite v2 keeps all 556 v1 cases byte-identical (same ids, same JSON payloads) and appends new
cases after each category's v1 indices, plus four new categories. 16 categories in total:
- `01-cascade-layers` (48 v1 + 24 v2 = 72)
- `02-custom-vars` (42 + 24 = 66)
- `03-specificity-selectors` (48 + 16 = 64)
- `04-css-math-units` (54 + 30 = 84)
- `05-flexbox` (68 + 40 = 108)
- `06-grid` (68 + 40 = 108)
- `07-box-aspect` (48 + 24 = 72)
- `08-position-zindex` (42 + 30 = 72, incl. position: sticky in-flow & scrolled)
- `09-typography-ahem` (42 + 24 = 66)
- `10-pseudo-visuals` (36 + 36 = 72, incl. gradient / border-radius decoration containers)
- `11-media-responsive` (32 + 8 = 40)
- `12-controls-reftests` (28 + 28 = 56; 40 internal reference-equality pairs in total)
- `13-visibility-display` (40)
- `14-keyframes-fill` (40)
- `15-svg-viewbox` (40; `data-lp-svg` nodes lower to real inline `<svg viewBox>`)
- `16-nested-scroll` (40; nodes may carry `scrollTop` / `scrollLeft` offsets)

A model of these layouts is not a runtime measurement: geometry evidence comes only from the
engine oracle runners (`chromium_oracle.mjs`, Android, Apple, optional Windows).
-/

structure ViewportSpec where
  width : Nat := 1280
  height : Nat := 800
  dark : Bool := false

structure NodeSpec where
  id : String
  tag : String := "div"
  className : String := ""
  attrs : List (String × String) := []
  vars : List (String × String) := []
  pseudo : List String := []
  text : Option String := none
  children : List NodeSpec := []
  scrollTop : Option Nat := none
  scrollLeft : Option Nat := none

structure CaseSpec where
  id : String
  category : String
  description : String
  viewport : ViewportSpec
  css : String
  cssFile : String
  root : NodeSpec
  reftestPairs : List (String × String) := []

def pad3 (n : Nat) : String :=
  if n < 10 then s!"00{n}"
  else if n < 100 then s!"0{n}"
  else s!"{n}"

def jsonEscapeChars : List Char → List Char
  | [] => []
  | '"' :: cs => '\\' :: '"' :: jsonEscapeChars cs
  | '\\' :: cs => '\\' :: '\\' :: jsonEscapeChars cs
  | '\n' :: cs => '\\' :: 'n' :: jsonEscapeChars cs
  | '\r' :: cs => '\\' :: 'r' :: jsonEscapeChars cs
  | '\t' :: cs => '\\' :: 't' :: jsonEscapeChars cs
  | c :: cs => c :: jsonEscapeChars cs

def jStr (s : String) : String :=
  "\"" ++ String.ofList (jsonEscapeChars s.toList) ++ "\""

def jBool (b : Bool) : String :=
  if b then "true" else "false"

def jKVMap (kvs : List (String × String)) : String :=
  "{" ++ ", ".intercalate (kvs.map fun (k, v) => s!"{jStr k}: {jStr v}") ++ "}"

def jStrList (xs : List String) : String :=
  "[" ++ ", ".intercalate (xs.map jStr) ++ "]"

partial def nodeToJson (n : NodeSpec) : String :=
  let textJson := match n.text with | some t => jStr t | none => "null"
  let kidsJson := "[" ++ ", ".intercalate (n.children.map nodeToJson) ++ "]"
  let hasHover := n.pseudo.contains "hover"
  let hasFocus := n.pseudo.contains "focus"
  let hasActive := n.pseudo.contains "active"
  let hasDisabled := n.pseudo.contains "disabled"
  "{" ++
    s!"\"id\": {jStr n.id}, " ++
    s!"\"tag\": {jStr n.tag}, " ++
    s!"\"className\": {jStr n.className}, " ++
    s!"\"attrs\": {jKVMap n.attrs}, " ++
    s!"\"vars\": {jKVMap n.vars}, " ++
    s!"\"styleVars\": {jKVMap n.vars}, " ++
    s!"\"pseudo\": {jStrList n.pseudo}, " ++
    s!"\"hover\": {jBool hasHover}, " ++
    s!"\"focus\": {jBool hasFocus}, " ++
    s!"\"active\": {jBool hasActive}, " ++
    s!"\"disabled\": {jBool hasDisabled}, " ++
    s!"\"text\": {textJson}, " ++
    s!"\"children\": {kidsJson}" ++
    (match n.scrollTop with | some t => s!", \"scrollTop\": {t}" | none => "") ++
    (match n.scrollLeft with | some l => s!", \"scrollLeft\": {l}" | none => "") ++
  "}"

def caseToJson (c : CaseSpec) : String :=
  let vp := s!"\{\"width\": {c.viewport.width}, \"height\": {c.viewport.height}, \"dark\": {jBool c.viewport.dark}}"
  let pairs := "[" ++ ", ".intercalate (c.reftestPairs.map fun (a, b) => s!"[{jStr a}, {jStr b}]") ++ "]"
  "  {\n" ++
    s!"    \"id\": {jStr c.id},\n" ++
    s!"    \"category\": {jStr c.category},\n" ++
    s!"    \"description\": {jStr c.description},\n" ++
    s!"    \"viewport\": {vp},\n" ++
    s!"    \"viewportWidth\": {c.viewport.width},\n" ++
    s!"    \"viewportHeight\": {c.viewport.height},\n" ++
    s!"    \"darkMode\": {jBool c.viewport.dark},\n" ++
    s!"    \"css\": {jStr c.css},\n" ++
    s!"    \"cssFile\": {jStr c.cssFile},\n" ++
    s!"    \"root\": {nodeToJson c.root},\n" ++
    s!"    \"reftestPairs\": {pairs}\n" ++
  "  }"

def baseReset : String :=
  "* { box-sizing: border-box; margin: 0; padding: 0; }\n" ++
  "html, body { margin: 0; padding: 0; font-size: 16px; line-height: 1; font-family: Ahem, sans-serif; }\n"

def mkCase (cat : String) (idx : Nat) (desc : String) (vp : ViewportSpec) (cssBody : String)
    (root : NodeSpec) (pairs : List (String × String) := []) : CaseSpec :=
  let cid := s!"{cat}-{pad3 idx}"
  let cssFile := s!"sheets/{cat}/{cid}.css"
  { id := cid
    category := cat
    description := desc
    viewport := vp
    css := baseReset ++ cssBody
    cssFile := cssFile
    root := root
    reftestPairs := pairs }

def range1 (count : Nat) : List Nat :=
  (List.range count).map (· + 1)

/-! ## Category 01: `01-cascade-layers` (48 cases) -/
def gen01CascadeLayers : List CaseSpec :=
  let cat := "01-cascade-layers"
  (range1 48).map fun i =>
    let mode := (i - 1) % 6
    let baseW := 120 + (i * 6)
    let winW := baseW + 40
    let h := 36 + (i % 5) * 8
    let (desc, css) :=
      match mode with
      | 0 =>
        (s!"Declared @layer order: utilities beats components despite lower specificity (case {i})",
         s!"@layer reset, base, components, utilities;\n" ++
         s!"@layer base \{ .stage \{ width: 640px; height: 160px; display: flex; } }\n" ++
         s!"@layer components \{ div.target.card \{ width: {baseW}px; height: {h + 12}px; background-color: #ef4444; } }\n" ++
         s!"@layer utilities \{ .target \{ width: {winW}px; height: {h}px; background-color: #16a34a; } }\n")
      | 1 =>
        (s!"Unlayered normal rule overrides all @layer normal declarations (case {i})",
         s!"@layer base, components, utilities;\n" ++
         s!"@layer utilities \{ div.target.card \{ width: {baseW}px; height: {h + 16}px; padding-left: 8px; } }\n" ++
         s!".stage \{ width: 640px; height: 160px; display: flex; }\n" ++
         s!".target \{ width: {winW}px; height: {h}px; padding-left: 20px; background-color: #2563eb; }\n")
      | 2 =>
        (s!"Cascade Level 5 !important layer inversion: earlier layer !important wins (case {i})",
         s!"@layer tokens, base, components, utilities;\n" ++
         s!"@layer tokens \{ .target \{ width: {winW}px !important; height: {h}px !important; background-color: #10b981; } }\n" ++
         s!"@layer utilities \{ div.target.card \{ width: {baseW}px !important; height: {h + 24}px !important; background-color: #f59e0b; } }\n" ++
         s!".stage \{ width: 640px; height: 160px; display: flex; }\n" ++
         s!".target \{ width: {baseW - 20}px !important; }\n")
      | 3 =>
        (s!"Nested sublayers post-order precedence: parent own rules beat sublayer rules (case {i})",
         s!"@layer design.tokens, design.components, overrides;\n" ++
         s!"@layer design.tokens \{ .target \{ width: {baseW - 10}px; height: {h}px; } }\n" ++
         s!"@layer design.components \{ .target \{ width: {baseW}px; height: {h + 8}px; } }\n" ++
         s!"@layer design \{ .target \{ width: {winW}px; height: {h}px; } }\n" ++
         s!".stage \{ width: 640px; height: 160px; display: flex; }\n")
      | 4 =>
        (s!"Re-opened @layer block appends to first-declared layer position (case {i})",
         s!"@layer alpha, beta;\n" ++
         s!"@layer beta \{ .target \{ width: {winW}px; height: {h}px; margin-left: {(i % 7) * 4}px; } }\n" ++
         s!"@layer alpha \{ .target \{ width: {baseW}px; height: {h + 20}px; margin-left: 0px; } }\n" ++
         s!".stage \{ width: 640px; height: 160px; display: flex; }\n")
      | _ =>
        (s!"Nested !important inversion between sublayer and outer layer (case {i})",
         s!"@layer suite.core, suite.skin, app;\n" ++
         s!"@layer suite.core \{ .target \{ width: {winW}px !important; height: {h}px; } }\n" ++
         s!"@layer suite.skin \{ .target \{ width: {baseW}px !important; height: {h + 10}px; } }\n" ++
         s!"@layer app \{ .target \{ width: {baseW + 10}px !important; height: {h}px; } }\n" ++
         s!".stage \{ width: 640px; height: 160px; display: flex; }\n")
    let root : NodeSpec :=
      { id := "root", className := "stage", children := [
        { id := "target", className := "target card" },
        { id := "sibling", className := "sibling" }
      ] }
    mkCase cat i desc {} css root

/-! ## Category 02: `02-custom-vars` (42 cases) -/
def gen02CustomVars : List CaseSpec :=
  let cat := "02-custom-vars"
  (range1 42).map fun i =>
    let mode := (i - 1) % 6
    let w := 140 + i * 5
    let h := 40 + (i % 6) * 6
    let pad := 8 + (i % 5) * 4
    let (desc, css, rootVars, childVars) :=
      match mode with
      | 0 =>
        (s!"Root :root custom property inheritance into child box dimensions (case {i})",
         s!":root \{ --box-w: {w}px; --box-h: {h}px; --box-pad: {pad}px; }\n" ++
         s!".stage \{ width: 640px; padding: var(--box-pad); display: flex; }\n" ++
         s!".probe \{ width: var(--box-w); height: var(--box-h); background-color: #3b82f6; }\n",
         [], [])
      | 1 =>
        (s!"Multi-level nested fallback var(--missing-1, var(--missing-2, fallback)) (case {i})",
         s!":root \{ --defined-h: {h}px; }\n" ++
         s!".stage \{ width: 640px; display: flex; gap: var(--gap-unset, 12px); }\n" ++
         s!".probe \{ width: var(--unset-a, var(--unset-b, {w}px)); height: var(--unset-h, var(--defined-h, 20px)); }\n",
         [], [])
      | 2 =>
        (s!"Inline element --* styleVars overriding stylesheet custom properties (case {i})",
         s!":root \{ --box-w: 90px; --box-h: 30px; }\n" ++
         s!".stage \{ width: 640px; display: flex; }\n" ++
         s!".probe \{ width: var(--box-w); height: var(--box-h); margin-left: var(--offset-x, 0px); }\n",
         [], [("--box-w", s!"{w}px"), ("--box-h", s!"{h}px"), ("--offset-x", s!"{pad}px")])
      | 3 =>
        (s!"Intermediate container custom property shadow & calc(var(...)) composition (case {i})",
         s!":root \{ --unit: 10px; --cols: 3; }\n" ++
         s!".stage \{ --unit: {12 + (i % 6) * 2}px; width: 640px; display: flex; }\n" ++
         s!".probe \{ width: calc(var(--unit) * 10 + 40px); height: {h}px; padding: var(--unit); }\n",
         [], [])
      | 4 =>
        (s!"Cyclic custom property rejection (--a <-> --b) falls back cleanly (case {i})",
         s!":root \{ --cyc-a: var(--cyc-b); --cyc-b: var(--cyc-a); --safe-h: {h}px; }\n" ++
         s!".stage \{ width: 640px; display: flex; }\n" ++
         s!".probe \{ width: var(--cyc-a, {w}px); height: var(--safe-h); }\n",
         [], [])
      | _ =>
        (s!"Self-referential custom property (--x: var(--x, ...)) guaranteed-invalid fallback (case {i})",
         s!":root \{ --x: {w - 30}px; }\n" ++
         s!".stage \{ --x: var(--x, 999px); width: 640px; display: flex; }\n" ++
         s!".probe \{ width: var(--x, {w}px); height: var(--inline-h, {h}px); }\n",
         [("--inline-h", s!"{h + 4}px")], [])
    let root : NodeSpec :=
      { id := "root", className := "stage", vars := rootVars, children := [
        { id := "probe", className := "probe", vars := childVars },
        { id := "marker", className := "marker", vars := [("--w", "40px")] }
      ] }
    mkCase cat i desc {} css root

/-! ## Category 03: `03-specificity-selectors` (48 cases) -/
def gen03SpecificitySelectors : List CaseSpec :=
  let cat := "03-specificity-selectors"
  (range1 48).map fun i =>
    let mode := (i - 1) % 6
    let w := 130 + i * 4
    let h := 38 + (i % 5) * 6
    let (desc, css, tag, cls, attrs, pseudos) :=
      match mode with
      | 0 =>
        (s!"W3C specificity (0,2,1) div.item.featured beats (0,2,0) .item.card (case {i})",
         s!".stage \{ width: 640px; display: flex; }\n" ++
         s!"div.item.featured \{ width: {w}px; height: {h}px; }\n" ++
         s!".item.card \{ width: 90px; height: 24px; }\n" ++
         s!"div.item \{ width: 70px; height: 20px; }\n",
         "div", "item featured card", [], [])
      | 1 =>
        (s!"Forced :hover pseudo-state specificity (0,2,0) .item:hover override (case {i})",
         s!".stage \{ width: 640px; display: flex; }\n" ++
         s!".item \{ width: 100px; height: 32px; }\n" ++
         s!".item:hover \{ width: {w}px; height: {h}px; background-color: #4f46e5; }\n",
         "button", "item", [], ["hover"])
      | 2 =>
        (s!"Forced :focus and :active compound pseudo-state .item:focus:active (case {i})",
         s!".stage \{ width: 640px; display: flex; }\n" ++
         s!".item \{ width: 100px; height: 32px; padding-left: 4px; }\n" ++
         s!".item:focus \{ width: {w - 20}px; padding-left: 12px; }\n" ++
         s!".item:focus:active \{ width: {w}px; height: {h}px; padding-left: 20px; }\n",
         "button", "item", [], ["focus", "active"])
      | 3 =>
        (s!"Disabled control pseudo-class button:disabled + [data-variant] match (case {i})",
         s!".stage \{ width: 640px; display: flex; }\n" ++
         s!"button.item \{ width: 110px; height: 34px; }\n" ++
         s!"button.item[data-variant=\"ghost\"]:disabled \{ width: {w}px; height: {h}px; opacity: 0.5; }\n",
         "button", "item", [("data-variant", "ghost"), ("disabled", "true")], ["disabled"])
      | 4 =>
        (s!"Attribute existence [data-pinned] vs equality [data-size=\"lg\"] specificity (case {i})",
         s!".stage \{ width: 640px; display: flex; }\n" ++
         s!".item[data-pinned] \{ width: 110px; height: {h - 6}px; }\n" ++
         s!".item[data-pinned][data-size=\"lg\"] \{ width: {w}px; height: {h}px; }\n",
         "div", "item", [("data-pinned", "true"), ("data-size", "lg")], [])
      | _ =>
        (s!"Child combinator (.stage > .wrap > .item) vs descendant (.stage .item) (case {i})",
         s!".stage \{ width: 640px; display: flex; }\n" ++
         s!".stage .item \{ width: 96px; height: 28px; }\n" ++
         s!".stage > .wrap > .item \{ width: {w}px; height: {h}px; }\n",
         "div", "item", [("data-slot", "primary")], [])
    let root : NodeSpec :=
      { id := "root", className := "stage", children := [
        { id := "wrap", className := "wrap", children := [
          { id := "subject", tag := tag, className := cls, attrs := attrs, pseudo := pseudos }
        ] }
      ] }
    mkCase cat i desc {} css root

/-! ## Category 04: `04-css-math-units` (54 cases) -/
def gen04CssMathUnits : List CaseSpec :=
  let cat := "04-css-math-units"
  (range1 54).map fun i =>
    let mode := (i - 1) % 6
    let containerW := 400 + (i % 5) * 80
    let (desc, css) :=
      match mode with
      | 0 =>
        (s!"calc(% + px - rem) mixed relative & root-em width computation (case {i})",
         s!".stage \{ width: {containerW}px; height: 200px; display: flex; }\n" ++
         s!".box \{ width: calc(50% + {(i % 7) * 8}px - 1.5rem); height: calc(2rem + {(i % 4) * 6}px); }\n")
      | 1 =>
        (s!"calc(vw + vh) viewport-unit linear combination (case {i})",
         s!".stage \{ width: 800px; height: 300px; display: flex; }\n" ++
         s!".box \{ width: calc(20vw + {(i % 8) * 10}px); height: calc(10vh + 16px); }\n")
      | 2 =>
        (s!"em unit resolved against local font-size inside calc() (case {i})",
         let fs := 14 + (i % 5) * 2
         s!".stage \{ width: {containerW}px; height: 200px; display: flex; }\n" ++
         s!".box \{ font-size: {fs}px; width: calc(8em + 24px); height: calc(2em + 8px); padding: 0.5em; }\n")
      | 3 =>
        (s!"min() selecting tightest upper bound across px, %, and vw (case {i})",
         let capPx := 140 + (i % 6) * 35
         s!".stage \{ width: {containerW}px; height: 200px; display: flex; }\n" ++
         s!".box \{ width: min({capPx}px, 60%, 30vw); height: min(72px, 5rem); }\n")
      | 4 =>
        (s!"max() selecting largest lower bound across rem, %, and px (case {i})",
         let floorPx := 160 + (i % 6) * 30
         s!".stage \{ width: {containerW}px; height: 200px; display: flex; }\n" ++
         s!".box \{ width: max({floorPx}px, 35%, 12rem); height: max(44px, 3rem); }\n")
      | _ =>
        (s!"clamp(min, preferred, max) across fluid % and rem bounds (case {i})",
         let lo := 120 + (i % 4) * 20
         let hi := 240 + (i % 5) * 25
         let pct := 20 + (i % 7) * 10
         s!".stage \{ width: {containerW}px; height: 200px; display: flex; }\n" ++
         s!".box \{ width: clamp({lo}px, {pct}%, {hi}px); height: clamp(36px, 6vh, 64px); }\n")
    let root : NodeSpec :=
      { id := "root", className := "stage", children := [
        { id := "box", className := "box" }
      ] }
    mkCase cat i desc {} css root

/-! ## Category 05: `05-flexbox` (68 cases) -/
def gen05Flexbox : List CaseSpec :=
  let cat := "05-flexbox"
  (range1 68).map fun i =>
    let mode := (i - 1) % 8
    let gap := (i % 5) * 6
    let cw := 480 + (i % 4) * 60
    let (desc, css) :=
      match mode with
      | 0 =>
        let dir := match (i / 8) % 4 with
          | 0 => "row" | 1 => "row-reverse" | 2 => "column" | _ => "column-reverse"
        (s!"Flex direction {dir} with gap {gap}px and fixed item tracks (case {i})",
         s!".flex \{ display: flex; flex-direction: {dir}; gap: {gap}px; width: {cw}px; height: 240px; padding: 12px; }\n" ++
         s!".a \{ width: 80px; height: 40px; }\n" ++
         s!".b \{ width: 110px; height: 50px; }\n" ++
         s!".c \{ width: 90px; height: 44px; }\n")
      | 1 =>
        let g1 := 1 + (i % 2)
        let g2 := 2 + (i % 3)
        (s!"Proportional flex-grow ({g1} : {g2} : 1) free-space distribution (case {i})",
         s!".flex \{ display: flex; gap: {gap}px; width: {cw}px; height: 100px; padding: 10px; }\n" ++
         s!".a \{ flex: {g1} 1 60px; height: 48px; }\n" ++
         s!".b \{ flex: {g2} 1 80px; height: 48px; }\n" ++
         s!".c \{ flex: 1 1 60px; height: 48px; }\n")
      | 2 =>
        (s!"Weighted flex-shrink * basis overflow absorption (CSS Flexbox §9.7) (case {i})",
         s!".flex \{ display: flex; gap: 8px; width: 360px; height: 96px; }\n" ++
         s!".a \{ flex: 0 1 200px; min-width: 0; height: 44px; }\n" ++
         s!".b \{ flex: 0 2 240px; min-width: 0; height: 44px; }\n" ++
         s!".c \{ flex: 0 1 120px; min-width: 0; height: 44px; }\n")
      | 3 =>
        let jc := match (i / 8) % 6 with
          | 0 => "flex-start" | 1 => "center" | 2 => "flex-end"
          | 3 => "space-between" | 4 => "space-around" | _ => "space-evenly"
        (s!"Main-axis justify-content: {jc} distribution (case {i})",
         s!".flex \{ display: flex; justify-content: {jc}; align-items: center; width: {cw}px; height: 96px; padding: 0 16px; }\n" ++
         s!".a \{ width: 72px; height: 36px; }\n" ++
         s!".b \{ width: 96px; height: 44px; }\n" ++
         s!".c \{ width: 64px; height: 32px; }\n")
      | 4 =>
        (s!"Multi-line flex-wrap: wrap with row-gap and column-gap (case {i})",
         s!".flex \{ display: flex; flex-wrap: wrap; row-gap: 12px; column-gap: 16px; align-content: flex-start; width: 320px; padding: 8px; }\n" ++
         s!".a \{ width: 140px; height: 42px; }\n" ++
         s!".b \{ width: 140px; height: 48px; }\n" ++
         s!".c \{ width: 180px; height: 38px; }\n")
      | 5 =>
        let ai := match (i / 8) % 4 with
          | 0 => "stretch" | 1 => "flex-start" | 2 => "center" | _ => "flex-end"
        (s!"Cross-axis align-items: {ai} + per-item align-self override (case {i})",
         s!".flex \{ display: flex; align-items: {ai}; gap: 12px; width: {cw}px; height: 120px; padding: 10px; }\n" ++
         s!".a \{ width: 90px; min-height: 32px; }\n" ++
         s!".b \{ width: 110px; height: 48px; align-self: flex-end; }\n" ++
         s!".c \{ width: 84px; height: 36px; align-self: center; }\n")
      | 6 =>
        (s!"Flex auto-margin pushing (margin-left: auto / margin: auto) (case {i})",
         s!".flex \{ display: flex; align-items: center; width: {cw}px; height: 96px; padding: 8px 16px; }\n" ++
         s!".a \{ width: 84px; height: 40px; }\n" ++
         s!".b \{ width: 92px; height: 40px; margin-left: auto; }\n" ++
         s!".c \{ width: 76px; height: 40px; margin-left: 12px; }\n")
      | _ =>
        (s!"Flex min-width: 0 shrinkage vs explicit min-width clamping (case {i})",
         s!".flex \{ display: flex; gap: 10px; width: 340px; height: 88px; }\n" ++
         s!".a \{ flex: 0 2 220px; min-width: 150px; height: 44px; }\n" ++
         s!".b \{ flex: 0 1 200px; min-width: 0; height: 44px; }\n" ++
         s!".c \{ flex: 0 0 60px; height: 44px; }\n")
    let root : NodeSpec :=
      { id := "root", className := "flex", children := [
        { id := "item-a", className := "a" },
        { id := "item-b", className := "b" },
        { id := "item-c", className := "c" }
      ] }
    mkCase cat i desc {} css root

/-! ## Category 06: `06-grid` (68 cases) -/
def gen06Grid : List CaseSpec :=
  let cat := "06-grid"
  (range1 68).map fun i =>
    let mode := (i - 1) % 7
    let cw := 480 + (i % 5) * 60
    let gap := 8 + (i % 4) * 4
    let (desc, css) :=
      match mode with
      | 0 =>
        (s!"Fixed px + rem + % grid-template-columns with explicit gap (case {i})",
         s!".grid \{ display: grid; grid-template-columns: 120px 6rem 25%; gap: {gap}px; width: {cw}px; padding: 12px; }\n" ++
         s!".cell \{ height: 48px; }\n")
      | 1 =>
        let f2 := 1 + (i % 3)
        (s!"Flexible fr tracks (1fr {f2}fr 1fr) free-space partitioning (case {i})",
         s!".grid \{ display: grid; grid-template-columns: 1fr {f2}fr 1fr; column-gap: {gap}px; row-gap: 10px; width: {cw}px; padding: 8px; }\n" ++
         s!".cell \{ height: 44px; }\n")
      | 2 =>
        (s!"minmax(min, max) track sizing with fixed + fr tracks (case {i})",
         s!".grid \{ display: grid; grid-template-columns: minmax(100px, 160px) minmax(120px, 1fr) 90px; gap: {gap}px; width: {cw}px; }\n" ++
         s!".cell \{ height: 52px; }\n")
      | 3 =>
        let cols := 2 + (i % 3)
        (s!"repeat({cols}, minmax(0, 1fr)) equal responsive grid columns (case {i})",
         s!".grid \{ display: grid; grid-template-columns: repeat({cols}, minmax(0, 1fr)); gap: {gap}px; width: {cw}px; padding: 10px; }\n" ++
         s!".cell \{ height: 46px; }\n")
      | 4 =>
        (s!"Explicit grid-column: 1 / -1 banner + span 2 feature cell (case {i})",
         s!".grid \{ display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: {gap}px; width: {cw}px; }\n" ++
         s!".c1 \{ grid-column: 1 / -1; height: 40px; }\n" ++
         s!".c2 \{ grid-column: span 2; height: 60px; }\n" ++
         s!".c3 \{ height: 60px; }\n" ++
         s!".c4 \{ grid-column: 1 / 4; height: 36px; }\n")
      | 5 =>
        (s!"Two-dimensional grid-row: span 2 + grid-auto-flow: row dense packing (case {i})",
         s!".grid \{ display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); grid-auto-rows: 44px; grid-auto-flow: row dense; gap: {gap}px; width: {cw}px; }\n" ++
         s!".c1 \{ grid-column: 2 / 4; }\n" ++
         s!".c2 \{ grid-row: span 2; }\n" ++
         s!".c3 \{ }\n" ++
         s!".c4 \{ }\n")
      | _ =>
        (s!"Grid cell alignment (justify-items, align-items, justify-self, align-self) (case {i})",
         s!".grid \{ display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); grid-template-rows: 80px 80px; gap: {gap}px; justify-items: center; align-items: center; width: {cw}px; }\n" ++
         s!".c1 \{ width: 100px; height: 40px; }\n" ++
         s!".c2 \{ width: 120px; height: 44px; justify-self: end; align-self: start; }\n" ++
         s!".c3 \{ width: 90px; height: 36px; justify-self: start; align-self: end; }\n" ++
         s!".c4 \{ justify-self: stretch; align-self: stretch; }\n")
    let root : NodeSpec :=
      { id := "root", className := "grid", children := [
        { id := "cell-1", className := "cell c1" },
        { id := "cell-2", className := "cell c2" },
        { id := "cell-3", className := "cell c3" },
        { id := "cell-4", className := "cell c4" }
      ] }
    mkCase cat i desc {} css root

/-! ## Category 07: `07-box-aspect` (48 cases) -/
def gen07BoxAspect : List CaseSpec :=
  let cat := "07-box-aspect"
  (range1 48).map fun i =>
    let mode := (i - 1) % 6
    let w := 160 + (i % 7) * 32
    let (desc, css) :=
      match mode with
      | 0 =>
        (s!"box-sizing: border-box vs content-box side-by-side parity check (case {i})",
         s!".stage \{ display: flex; align-items: flex-start; gap: 16px; width: 720px; padding: 12px; }\n" ++
         s!".a \{ box-sizing: border-box; width: {w}px; height: 88px; padding: 12px 18px; border: 4px solid #334155; }\n" ++
         s!".b \{ box-sizing: content-box; width: {w}px; height: 88px; padding: 12px 18px; border: 4px solid #4f46e5; }\n")
      | 1 =>
        (s!"aspect-ratio: 16 / 9 derived height from explicit width {w}px (case {i})",
         let w16 := 160 + (i % 6) * 48
         s!".stage \{ display: flex; align-items: flex-start; gap: 16px; width: 720px; }\n" ++
         s!".a \{ width: {w16}px; aspect-ratio: 16 / 9; }\n" ++
         s!".b \{ width: 120px; aspect-ratio: 1 / 1; }\n")
      | 2 =>
        (s!"aspect-ratio: 4 / 3 derived width from explicit height (case {i})",
         let h3 := 90 + (i % 5) * 30
         s!".stage \{ display: flex; align-items: flex-start; gap: 16px; width: 720px; }\n" ++
         s!".a \{ height: {h3}px; aspect-ratio: 4 / 3; }\n" ++
         s!".b \{ height: {h3}px; aspect-ratio: 2 / 1; }\n")
      | 3 =>
        (s!"aspect-ratio clamped by max-height / min-height constraints (case {i})",
         s!".stage \{ display: flex; align-items: flex-start; gap: 16px; width: 720px; }\n" ++
         s!".a \{ width: 240px; aspect-ratio: 1 / 1; max-height: {120 + (i % 5) * 16}px; }\n" ++
         s!".b \{ width: 160px; aspect-ratio: 16 / 9; min-height: 120px; }\n")
      | 4 =>
        (s!"min-width / max-width precedence (min-width beats max-width beats width) (case {i})",
         s!".stage \{ display: flex; align-items: flex-start; gap: 16px; width: 720px; }\n" ++
         s!".a \{ width: 320px; max-width: {180 + (i % 4) * 20}px; height: 56px; }\n" ++
         s!".b \{ width: 100px; min-width: 190px; max-width: 150px; height: 56px; }\n")
      | _ =>
        (s!"overflow: hidden container clipping oversized child without box growth (case {i})",
         s!".stage \{ display: flex; align-items: flex-start; gap: 16px; width: 720px; }\n" ++
         s!".a \{ width: {w}px; height: 96px; overflow: hidden; padding: 8px; }\n" ++
         s!".b \{ width: 140px; height: 96px; padding: 8px; }\n")
    let root : NodeSpec :=
      { id := "root", className := "stage", children := [
        { id := "box-a", className := "a", children := [{ id := "inner-a", className := "inner" }] },
        { id := "box-b", className := "b" }
      ] }
    mkCase cat i desc {} css root

/-! ## Category 08: `08-position-zindex` (42 cases) -/
def gen08PositionZIndex : List CaseSpec :=
  let cat := "08-position-zindex"
  (range1 42).map fun i =>
    let mode := (i - 1) % 6
    let offX := 12 + (i % 6) * 8
    let offY := 8 + (i % 5) * 6
    let (desc, css) :=
      match mode with
      | 0 =>
        (s!"position: relative visual offset preserves normal-flow sibling geometry (case {i})",
         s!".stage \{ position: relative; width: 520px; height: 220px; display: flex; gap: 12px; padding: 16px; }\n" ++
         s!".rel \{ position: relative; left: {offX}px; top: {offY}px; width: 120px; height: 60px; z-index: 2; }\n" ++
         s!".flow \{ width: 140px; height: 60px; z-index: 1; }\n")
      | 1 =>
        (s!"position: absolute top/left pinning inside positioned container (case {i})",
         s!".stage \{ position: relative; width: 520px; height: 240px; }\n" ++
         s!".rel \{ position: absolute; left: {offX}px; top: {offY}px; width: 180px; height: 72px; z-index: 5; }\n" ++
         s!".flow \{ width: 200px; height: 80px; }\n")
      | 2 =>
        (s!"position: absolute right/bottom corner anchoring (case {i})",
         s!".stage \{ position: relative; width: 520px; height: 240px; }\n" ++
         s!".rel \{ position: absolute; right: {offX}px; bottom: {offY}px; width: 160px; height: 64px; z-index: 4; }\n" ++
         s!".flow \{ width: 120px; height: 48px; }\n")
      | 3 =>
        (s!"position: absolute 4-edge inset (top/right/bottom/left) auto-sizing (case {i})",
         s!".stage \{ position: relative; width: 500px; height: 220px; }\n" ++
         s!".rel \{ position: absolute; top: {offY}px; right: {offX}px; bottom: {offY}px; left: {offX}px; z-index: 3; }\n" ++
         s!".flow \{ width: 100px; height: 40px; }\n")
      | 4 =>
        (s!"position: fixed viewport-pinned banner & corner badge (case {i})",
         s!".stage \{ position: relative; width: 500px; height: 220px; margin-top: 24px; }\n" ++
         s!".rel \{ position: fixed; top: {offY}px; right: {offX}px; width: 200px; height: 52px; z-index: 50; }\n" ++
         s!".flow \{ width: 160px; height: 56px; }\n")
      | _ =>
        (s!"Nested positioned containing block + explicit z-index stacking order (case {i})",
         s!".stage \{ position: relative; width: 520px; height: 240px; padding: 20px; }\n" ++
         s!".rel \{ position: absolute; inset: {offY}px {offX}px auto auto; width: 172px; height: 68px; z-index: 10; }\n" ++
         s!".flow \{ position: relative; width: 220px; height: 90px; z-index: 1; }\n")
    let root : NodeSpec :=
      { id := "root", className := "stage", children := [
        { id := "positioned", className := "rel" },
        { id := "flow-sibling", className := "flow" }
      ] }
    mkCase cat i desc {} css root

/-! ## Category 09: `09-typography-ahem` (42 cases) -/
def gen09TypographyAhem : List CaseSpec :=
  let cat := "09-typography-ahem"
  (range1 42).map fun i =>
    let mode := (i - 1) % 6
    let fs := 16 + (i % 4) * 4
    let (desc, css, txt) :=
      match mode with
      | 0 =>
        let nChars := 4 + (i % 5)
        let word := String.ofList (List.replicate nChars 'X')
        (s!"Ahem exact 1em glyph width ({nChars} * {fs}px = {nChars * fs}px) at line-height: 1 (case {i})",
         s!".stage \{ display: flex; align-items: flex-start; width: 640px; }\n" ++
         s!".txt \{ font-family: Ahem; font-size: {fs}px; line-height: 1; }\n",
         word)
      | 1 =>
        let lh := fs + 8 + (i % 3) * 4
        (s!"Explicit length line-height ({lh}px) half-leading block height with Ahem (case {i})",
         s!".stage \{ display: flex; align-items: flex-start; width: 640px; }\n" ++
         s!".txt \{ font-family: Ahem; font-size: {fs}px; line-height: {lh}px; }\n",
         "XXXXXX")
      | 2 =>
        (s!"Unitless line-height: 1.5 with Ahem font-size {fs}px (case {i})",
         s!".stage \{ display: flex; align-items: flex-start; width: 640px; }\n" ++
         s!".txt \{ font-family: Ahem; font-size: {fs}px; line-height: 1.5; }\n",
         "XXXXpE")
      | 3 =>
        let ls := 2 + (i % 4) * 2
        (s!"Ahem letter-spacing: {ls}px width expansion across 5 glyphs (case {i})",
         s!".stage \{ display: flex; align-items: flex-start; width: 640px; }\n" ++
         s!".txt \{ font-family: Ahem; font-size: {fs}px; line-height: 1; letter-spacing: {ls}px; }\n",
         "XXXXX")
      | 4 =>
        let wrapW := fs * 5
        (s!"Multi-line Ahem word wrapping inside {wrapW}px container (3 lines) (case {i})",
         s!".stage \{ display: block; width: 640px; }\n" ++
         s!".txt \{ width: {wrapW}px; font-family: Ahem; font-size: {fs}px; line-height: 1.25; }\n",
         "XXXX XXXX XXXX")
      | _ =>
        let align := match (i / 6) % 3 with | 0 => "left" | 1 => "center" | _ => "right"
        (s!"Ahem text-align: {align} + text-transform: uppercase inside 320px block (case {i})",
         s!".stage \{ display: block; width: 640px; }\n" ++
         s!".txt \{ width: 320px; font-family: Ahem; font-size: {fs}px; line-height: 1.25; text-align: {align}; text-transform: uppercase; }\n",
         "xxxx xx")
    let root : NodeSpec :=
      { id := "root", className := "stage", children := [
        { id := "text-box", tag := "p", className := "txt", text := some txt }
      ] }
    mkCase cat i desc {} css root

/-! ## Category 10: `10-pseudo-visuals` (36 cases) -/
def gen10PseudoVisuals : List CaseSpec :=
  let cat := "10-pseudo-visuals"
  (range1 36).map fun i =>
    let mode := (i - 1) % 6
    let w := 200 + (i % 6) * 24
    let h := 56 + (i % 4) * 12
    let (desc, css, txt) :=
      match mode with
      | 0 =>
        (s!"::before absolute accent bar + card padding & border-radius (case {i})",
         s!".stage \{ display: flex; width: 640px; padding: 16px; }\n" ++
         s!".card \{ position: relative; width: {w}px; height: {h}px; padding-left: 16px; border-radius: 14px; background-color: #ffffff; border: 1px solid #cbd5e1; }\n" ++
         s!".card::before \{ content: \"\"; position: absolute; left: 0; top: 8px; bottom: 8px; width: 4px; background-color: #4f46e5; border-radius: 2px; }\n",
         none)
      | 1 =>
        (s!"Flex container with ::before and ::after generated pill badges (case {i})",
         s!".stage \{ display: flex; align-items: flex-start; width: 640px; }\n" ++
         s!".card \{ display: inline-flex; align-items: center; gap: 8px; padding: 8px 12px; font-family: Ahem; font-size: 16px; line-height: 1; border-radius: 9999px; background-color: #eef2ff; }\n" ++
         s!".card::before \{ content: \"\"; display: block; width: 12px; height: 12px; border-radius: 9999px; background-color: #4f46e5; }\n" ++
         s!".card::after \{ content: \"XX\"; font-family: Ahem; font-size: 16px; line-height: 1; }\n",
         some "XXXX")
      | 2 =>
        (s!"linear-gradient(135deg, ...) surface with border & shadow (case {i})",
         s!".stage \{ display: flex; width: 640px; padding: 12px; }\n" ++
         s!".card \{ width: {w}px; height: {h}px; border-radius: 16px; background-image: linear-gradient(135deg, #4f46e5 0%, #7c3aed 50%, #ec4899 100%); box-shadow: 0 10px 24px rgba(79, 70, 229, 0.25); }\n",
         none)
      | 3 =>
        (s!"radial-gradient() spotlight surface with asymmetric border-radius (case {i})",
         s!".stage \{ display: flex; width: 640px; padding: 12px; }\n" ++
         s!".card \{ width: {w}px; height: {h}px; border-radius: 20px 6px 20px 6px; background-image: radial-gradient(circle, #38bdf8 0%, #1e3a8a 100%); border: 2px solid #0ea5e9; }\n",
         none)
      | 4 =>
        (s!"Multi-layer outer + inset box-shadow preserves exact border-box geometry (case {i})",
         s!".stage \{ display: flex; width: 640px; padding: 20px; }\n" ++
         s!".card \{ width: {w}px; height: {h}px; padding: 12px; border: 1px solid #94a3b8; border-radius: 12px; box-shadow: 0 12px 28px rgba(15, 23, 42, 0.16), 0 2px 6px rgba(15, 23, 42, 0.08), inset 0 1px 0 rgba(255, 255, 255, 0.6); }\n",
         none)
      | _ =>
        (s!"::after full-inset decorative overlay inside relative card (case {i})",
         s!".stage \{ display: flex; width: 640px; padding: 12px; }\n" ++
         s!".card \{ position: relative; width: {w}px; height: {h}px; border-radius: 12px; overflow: hidden; background-color: #0f172a; }\n" ++
         s!".card::after \{ content: \"\"; position: absolute; inset: 4px; border: 1px solid rgba(255, 255, 255, 0.2); border-radius: 8px; }\n",
         none)
    let root : NodeSpec :=
      { id := "root", className := "stage", children := [
        { id := "card", className := "card", text := txt }
      ] }
    mkCase cat i desc {} css root

/-! ## Category 11: `11-media-responsive` (32 cases) -/
def gen11MediaResponsive : List CaseSpec :=
  let cat := "11-media-responsive"
  (range1 32).map fun i =>
    let vpMode := (i - 1) % 6
    let vp : ViewportSpec :=
      match vpMode with
      | 0 => { width := 375, height := 812, dark := false }
      | 1 => { width := 375, height := 812, dark := true }
      | 2 => { width := 768, height := 1024, dark := false }
      | 3 => { width := 768, height := 1024, dark := true }
      | 4 => { width := 1280, height := 800, dark := false }
      | _ => { width := 1280, height := 800, dark := true }
    let ruleMode := (i - 1) % 4
    let css :=
      match ruleMode with
      | 0 =>
        ".layout { display: grid; grid-template-columns: minmax(0, 1fr); gap: 12px; width: 100%; padding: 12px; }\n" ++
        ".panel { height: 56px; background-color: #ffffff; color: #0f172a; }\n" ++
        "@media (min-width: 768px) { .layout { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 16px; padding: 20px; } }\n" ++
        "@media (min-width: 1024px) { .layout { grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 20px; padding: 24px; } }\n" ++
        "@media (prefers-color-scheme: dark) { .panel { height: 64px; background-color: #111827; color: #f8fafc; } }\n"
      | 1 =>
        ".layout { display: flex; flex-direction: column; gap: 10px; width: 100%; padding: 10px; }\n" ++
        ".panel { flex: 1 1 auto; height: 48px; }\n" ++
        "@media (width >= 768px) { .layout { flex-direction: row; gap: 16px; padding: 18px; } .panel { height: 72px; } }\n" ++
        "@media (max-width: 500px) { .panel { height: 44px; } }\n"
      | 2 =>
        ":root { --card-h: 52px; --pad: 12px; }\n" ++
        "@media (prefers-color-scheme: dark) { :root { --card-h: 60px; } }\n" ++
        "@media (width >= 1024px) { :root { --pad: 28px; } }\n" ++
        ".layout { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; width: 100%; padding: var(--pad); }\n" ++
        "@media (width <= 600px) { .layout { grid-template-columns: minmax(0, 1fr); } }\n" ++
        ".panel { height: var(--card-h); }\n"
      | _ =>
        ".layout { display: flex; flex-wrap: wrap; gap: 12px; width: 100%; padding: 16px; }\n" ++
        ".panel { width: 100%; height: 50px; }\n" ++
        "@media (min-width: 768px) and (prefers-color-scheme: light) { .panel { width: calc(50% - 6px); height: 68px; } }\n" ++
        "@media (min-width: 768px) and (prefers-color-scheme: dark) { .panel { width: calc(50% - 6px); height: 76px; } }\n"
    let desc := s!"Responsive @media ({vp.width}x{vp.height}, dark={vp.dark}, pattern #{ruleMode + 1}) (case {i})"
    let root : NodeSpec :=
      { id := "root", className := "layout", children := [
        { id := "panel-1", className := "panel" },
        { id := "panel-2", className := "panel" },
        { id := "panel-3", className := "panel" }
      ] }
    mkCase cat i desc vp css root

/-! ## Category 12: `12-controls-reftests` (28 cases) -/
def gen12ControlsReftests : List CaseSpec :=
  let cat := "12-controls-reftests"
  (range1 28).map fun i =>
    let mode := (i - 1) % 7
    let baseW := 160 + (i % 6) * 24
    let baseH := 40 + (i % 4) * 8
    let offX := 16 + (i % 5) * 8
    let offY := 12 + (i % 4) * 6
    let (desc, css, subjNode, refNode) :=
      match mode with
      | 0 =>
        -- <button> appearance: none with border + padding + calc() width vs flat-px reference
        let totalW := baseW + 32
        (s!"<button> appearance: none border-box + calc() width vs flat-px reference (case {i})",
         s!".arena \{ position: relative; width: 600px; height: 200px; }\n" ++
         s!".layer \{ position: absolute; top: 0; left: 0; width: 600px; height: 200px; }\n" ++
         s!".subj \{ appearance: none; -webkit-appearance: none; display: block; box-sizing: border-box; margin-left: {offX}px; margin-top: {offY}px; width: calc({baseW}px + 2rem); height: {baseH}px; padding: 6px 14px; border: 2px solid #334155; background-color: #16a34a; font-family: Ahem; font-size: 16px; line-height: 1; }\n" ++
         s!".ref \{ position: absolute; left: {offX}px; top: {offY}px; width: {totalW}px; height: {baseH}px; background-color: #16a34a; }\n",
         { id := "subject", tag := "button", className := "subj", text := some "XXXX" : NodeSpec },
         { id := "reference", tag := "div", className := "ref" : NodeSpec })
      | 1 =>
        -- <input> appearance: none inside flex row with flex-grow vs flat-px reference
        let containerW := 440
        let prefixW := 100
        let gap := 12
        let expectedW := containerW - prefixW - gap
        (s!"<input> appearance: none flex: 1 1 0% inside flex row vs flat-px reference (case {i})",
         s!".arena \{ position: relative; width: 600px; height: 200px; }\n" ++
         s!".layer-flex \{ position: absolute; top: {offY}px; left: {offX}px; width: {containerW}px; height: {baseH}px; display: flex; gap: {gap}px; align-items: stretch; }\n" ++
         s!".prefix \{ width: {prefixW}px; flex: 0 0 {prefixW}px; }\n" ++
         s!".subj \{ appearance: none; -webkit-appearance: none; display: block; box-sizing: border-box; flex: 1 1 0%; min-width: 0; height: {baseH}px; padding: 8px 12px; border: 1px solid #64748b; font-family: Ahem; font-size: 16px; line-height: 1; }\n" ++
         s!".layer-ref \{ position: absolute; top: 0; left: 0; width: 600px; height: 200px; }\n" ++
         s!".ref \{ position: absolute; left: {offX + prefixW + gap}px; top: {offY}px; width: {expectedW}px; height: {baseH}px; }\n",
         { id := "subj-wrap", className := "layer-flex", children := [
             { id := "prefix", className := "prefix" },
             { id := "subject", tag := "input", className := "subj", attrs := [("data-field", "search")] }
           ] },
         { id := "ref-wrap", className := "layer-ref", children := [
             { id := "reference", tag := "div", className := "ref" }
           ] })
      | 2 =>
        -- <textarea> appearance: none block sizing with padding & border vs flat-px reference
        let taH := 96 + (i % 3) * 16
        (s!"<textarea> appearance: none border-box multiline geometry vs flat-px reference (case {i})",
         s!".arena \{ position: relative; width: 600px; height: 240px; }\n" ++
         s!".layer \{ position: absolute; top: 0; left: 0; width: 600px; height: 240px; }\n" ++
         s!".subj \{ appearance: none; -webkit-appearance: none; display: block; box-sizing: border-box; margin-left: {offX}px; margin-top: {offY}px; width: {baseW + 60}px; height: {taH}px; padding: 10px 12px; border: 2px solid #475569; font-family: Ahem; font-size: 16px; line-height: 1.25; }\n" ++
         s!".ref \{ position: absolute; left: {offX}px; top: {offY}px; width: {baseW + 60}px; height: {taH}px; }\n",
         { id := "subject", tag := "textarea", className := "subj", text := some "XXXX XXXX" },
         { id := "reference", tag := "div", className := "ref" })
      | 3 =>
        -- Grid span 2 <button> control vs flat-px reference
        -- 3 cols in 380px with 10px gap -> (380 - 20)/3 = 120px per col -> span 2 = 120*2 + 10 = 250px!
        (s!"Grid span-2 <button> control inside repeat(3, minmax(0, 1fr)) vs flat-px reference (case {i})",
         s!".arena \{ position: relative; width: 600px; height: 200px; }\n" ++
         s!".layer-grid \{ position: absolute; top: {offY}px; left: {offX}px; width: 380px; display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 10px; }\n" ++
         s!".c1 \{ height: {baseH}px; }\n" ++
         s!".subj \{ appearance: none; -webkit-appearance: none; display: block; box-sizing: border-box; grid-column: span 2; width: 100%; height: {baseH}px; padding: 0; border: 2px solid #0f172a; font-family: Ahem; font-size: 16px; line-height: 1; }\n" ++
         s!".layer-ref \{ position: absolute; top: 0; left: 0; width: 600px; height: 200px; }\n" ++
         s!".ref \{ position: absolute; left: {offX + 130}px; top: {offY}px; width: 250px; height: {baseH}px; }\n",
         { id := "subj-grid", className := "layer-grid", children := [
             { id := "col-1", className := "c1" },
             { id := "subject", tag := "button", className := "subj", text := some "XXXX" }
           ] },
         { id := "ref-layer", className := "layer-ref", children := [
             { id := "reference", className := "ref" }
           ] })
      | 4 =>
        -- aspect-ratio 16 / 9 reftest: width 320px -> exact height 180px!
        let arW := if i % 2 == 0 then 320 else 240
        let arH := (arW * 9) / 16
        (s!"aspect-ratio: 16 / 9 box ({arW}x{arH}) vs flat-px reference (case {i})",
         s!".arena \{ position: relative; width: 600px; height: 260px; }\n" ++
         s!".layer \{ position: absolute; top: 0; left: 0; width: 600px; height: 260px; }\n" ++
         s!".subj \{ margin-left: {offX}px; margin-top: {offY}px; width: {arW}px; aspect-ratio: 16 / 9; }\n" ++
         s!".ref \{ position: absolute; left: {offX}px; top: {offY}px; width: {arW}px; height: {arH}px; }\n",
         { id := "subject", className := "subj" },
         { id := "reference", className := "ref" })
      | 5 =>
        -- Ahem intrinsic text box ("XXXXXX" at 20px/1 = 120x20 + 8px padding = 136x36) vs flat-px reference
        let fs := 20
        let pad := 8
        let expW := 6 * fs + pad * 2
        let expH := fs + pad * 2
        (s!"Ahem intrinsic <button> 6-glyph box ({expW}x{expH}) vs flat-px reference (case {i})",
         s!".arena \{ position: relative; width: 600px; height: 200px; }\n" ++
         s!".layer \{ position: absolute; top: 0; left: 0; width: 600px; height: 200px; display: flex; align-items: flex-start; }\n" ++
         s!".subj \{ appearance: none; -webkit-appearance: none; display: inline-block; box-sizing: border-box; margin-left: {offX}px; margin-top: {offY}px; padding: {pad}px; border: 0; font-family: Ahem; font-size: {fs}px; line-height: 1; }\n" ++
         s!".ref \{ position: absolute; left: {offX}px; top: {offY}px; width: {expW}px; height: {expH}px; }\n",
         { id := "subj-layer", className := "layer", children := [
             { id := "subject", tag := "button", className := "subj", text := some "XXXXXX" }
           ] },
         { id := "ref-layer", className := "layer", children := [
             { id := "reference", className := "ref" }
           ] })
      | _ =>
        -- Absolute 4-edge inset pinning inside 400x180 container vs flat-px reference
        let insetX := 24
        let insetY := 20
        (s!"Absolute 4-edge inset control inside 400x180 stage vs flat-px reference (case {i})",
         s!".arena \{ position: relative; width: 400px; height: 180px; }\n" ++
         s!".subj \{ appearance: none; -webkit-appearance: none; position: absolute; top: {insetY}px; right: {insetX}px; bottom: {insetY}px; left: {insetX}px; width: auto; height: auto; border: 2px solid #16a34a; padding: 0; margin: 0; }\n" ++
         s!".ref \{ position: absolute; left: {insetX}px; top: {insetY}px; width: {400 - insetX * 2}px; height: {180 - insetY * 2}px; }\n",
         { id := "subject", tag := "input", className := "subj", attrs := [("data-pin", "inset")] },
         { id := "reference", className := "ref" })
    let root : NodeSpec :=
      if subjNode.id == "subject" then
        { id := "root", className := "arena", children := [
            { id := "subj-stage", className := "layer", children := [subjNode] },
            { id := "ref-stage", className := "layer", children := [refNode] }
          ] }
      else
        { id := "root", className := "arena", children := [subjNode, refNode] }
    mkCase cat i desc {} css root [("subject", "reference")]

/-! ## Suite v2 extensions (cases appended after the stable 556-case v1 baseline)

Every extension generator below appends new case indices *after* the v1 indices of its category,
so all 556 v1 case ids and their JSON payloads stay byte-identical. -/

def nd (nid cls : String) (kids : List NodeSpec := []) : NodeSpec :=
  { id := nid, className := cls, children := kids }

def ndT (nid tag cls : String) (txt : Option String := none) (kids : List NodeSpec := []) : NodeSpec :=
  { id := nid, tag := tag, className := cls, text := txt, children := kids }

def svgNd (nid cls viewBox : String) : NodeSpec :=
  { id := nid, className := cls, attrs := [("data-lp-svg", viewBox)] }

/-- Count of measured boxes (every node carries `data-oracle-id` in the oracle runner). -/
partial def nodeCount (n : NodeSpec) : Nat :=
  1 + (n.children.map nodeCount).foldl (· + ·) 0

def pick (xs : List String) (k : Nat) : String :=
  xs.getD (k % xs.length) ""

/-! ### 01-cascade-layers v2 (049–072): revert-layer, layered vs unlayered !important, anonymous
layers, `:where()`/`:is()` inside layers, nested-block vs dotted sublayer naming. -/
def gen01Ext : List CaseSpec :=
  let cat := "01-cascade-layers"
  (range1 24).map fun j =>
    let i := 48 + j
    let mode := (j - 1) % 6
    let w := 150 + j * 7
    let h := 30 + (j % 6) * 7
    let stage := ".stage { width: 640px; height: 160px; display: flex; }\n.sibling { width: 48px; height: 24px; }\n"
    let (desc, css) :=
      match mode with
      | 0 =>
        (s!"revert-layer rolls width/height back to the previous layer's declaration (case {i})",
         "@layer base, theme;\n" ++
         s!"@layer base \{ .target \{ width: {w}px; height: {h}px; } }\n" ++
         "@layer theme { .target { width: 999px; height: 99px; } .target { width: revert-layer; height: revert-layer; } }\n" ++ stage)
      | 1 =>
        (s!"Later layer with lower specificity beats higher-specificity earlier layer (case {i})",
         "@layer low, high;\n" ++
         "@layer low { div.target.card.hero { width: 900px; height: 120px; } }\n" ++
         s!"@layer high \{ .target \{ width: {w}px; height: {h}px; } }\n" ++ stage)
      | 2 =>
        (s!"Layered !important beats unlayered !important and unlayered normal (case {i})",
         s!"@layer guard \{ .target \{ width: {w}px !important; height: {h}px !important; } }\n" ++
         ".target { width: 900px !important; height: 120px !important; }\n" ++
         "div.target.card.hero { width: 800px; height: 110px; }\n" ++ stage)
      | 3 =>
        (s!"Anonymous @layer blocks order by appearance; unlayered beats both (case {i})",
         "@layer { .target { width: 900px; height: 100px; } }\n" ++
         s!"@layer \{ .target \{ width: {w + 40}px; height: {h}px; } }\n" ++
         s!".target \{ width: {w}px; }\n" ++ stage)
      | 4 =>
        (s!":where() zero-specificity rule in a later layer beats :is() rule in an earlier layer (case {i})",
         "@layer a, b;\n" ++
         s!"@layer b \{ :where(.stage) .target \{ width: {w}px; height: {h}px; } }\n" ++
         "@layer a { .stage > div.target.card:is(.hero) { width: 900px; height: 100px; } }\n" ++ stage)
      | _ =>
        (s!"Parent layer own rules beat nested-block sublayer and dotted re-open (case {i})",
         "@layer outer { @layer inner { .target { width: 900px; height: 100px; } } " ++
         s!".target \{ width: {w}px; height: {h}px; } }\n" ++
         "@layer outer.inner { .target { width: 800px; height: 90px; } }\n" ++ stage)
    let root : NodeSpec :=
      nd "root" "stage" [nd "target" "target card hero", nd "sibling" "sibling"]
    mkCase cat i desc {} css root

/-! ### 02-custom-vars v2 (043–066): inheritance chains, `@property` non-inheritance,
shorthand substitution, `initial`/`inherit` keywords, late em resolution. -/
def gen02Ext : List CaseSpec :=
  let cat := "02-custom-vars"
  (range1 24).map fun j =>
    let i := 42 + j
    let mode := (j - 1) % 6
    let w := 140 + j * 6
    let h := 28 + (j % 5) * 6
    let pad := 4 + (j % 4) * 4
    let base := ".stage { width: 640px; }\n.marker { width: 32px; height: 12px; }\n"
    let (desc, css) :=
      match mode with
      | 0 =>
        (s!"Three-level custom property chain with calc() at each level (case {i})",
         s!":root \{ --base: {w}px; }\n" ++
         ".stage { --mid: calc(var(--base) + 20px); }\n" ++
         ".mid { --leaf: calc(var(--mid) - 10px); }\n" ++
         s!".leaf \{ width: var(--leaf); height: {h}px; }\n" ++ base)
      | 1 =>
        (s!"@property inherits:false blocks inheritance; child sees initial-value (case {i})",
         s!"@property --lpw-{i} \{ syntax: '<length>'; inherits: false; initial-value: 50px; }\n" ++
         s!".stage \{ --lpw-{i}: 300px; }\n" ++
         s!".mid \{ height: var(--lpw-{i}); }\n" ++
         s!".leaf \{ width: calc(var(--lpw-{i}) + {w}px); height: {h}px; }\n" ++ base)
      | 2 =>
        (s!"Multi-value custom property substituted into padding shorthand (case {i})",
         s!".mid \{ --p: {pad}px {pad * 2}px; padding: var(--p); width: {w}px; }\n" ++
         s!".leaf \{ height: {h}px; }\n" ++ base)
      | 3 =>
        (s!"--x: initial is guaranteed-invalid so var() takes its fallback (case {i})",
         ":root { --x: 900px; }\n" ++
         ".mid { --x: initial; }\n" ++
         s!".leaf \{ width: var(--x, {w}px); height: {h}px; }\n" ++ base)
      | 4 =>
        (s!"--w: inherit takes the parent override, not the root value (case {i})",
         ":root { --w: 900px; }\n" ++
         s!".mid \{ --w: {w}px; }\n" ++
         s!".leaf \{ --w: inherit; width: var(--w); height: {h}px; }\n" ++ base)
      | _ =>
        let fs := 10 + (j % 4) * 2
        (s!"em tokens inside a custom property resolve against the using element ({fs}px) (case {i})",
         ":root { --s: 6em; }\n" ++
         ".mid { font-size: 20px; }\n" ++
         s!".leaf \{ font-size: {fs}px; width: var(--s); height: calc(var(--s) / 3); }\n" ++ base)
    let root : NodeSpec :=
      nd "root" "stage" [nd "mid" "mid" [nd "leaf" "leaf"], nd "marker" "marker"]
    mkCase cat i desc {} css root

/-! ### 03-specificity-selectors v2 (049–064): `:is()`, `:where()`, `:not()` lists, `:has()`. -/
def gen03Ext : List CaseSpec :=
  let cat := "03-specificity-selectors"
  (range1 16).map fun j =>
    let i := 48 + j
    let mode := (j - 1) % 4
    let w := 140 + j * 9
    let h := 30 + (j % 5) * 7
    let stage := ".stage { width: 640px; display: flex; }\n"
    let (desc, css) :=
      match mode with
      | 0 =>
        (s!":is() takes its most specific argument (0,5,0) over (0,4,0) (case {i})",
         stage ++
         s!".stage :is(.item, .a.b.c.d) \{ width: {w}px; height: {h}px; }\n" ++
         ".wrap .item.featured.card { width: 90px; height: 24px; }\n")
      | 1 =>
        (s!":where() contributes zero specificity so an earlier .item rule wins (case {i})",
         stage ++
         s!".item \{ width: {w}px; height: {h}px; }\n" ++
         ":where(.stage .wrap .item.featured) { width: 90px; height: 24px; }\n")
      | 2 =>
        (s!":not() selector list takes max argument specificity (0,3,0) (case {i})",
         stage ++
         s!".item:not(.ghost, .x.y) \{ width: {w}px; height: {h}px; }\n" ++
         ".item.card { width: 90px; height: 24px; }\n")
      | _ =>
        (s!":has(> .item.featured) relational selector specificity + source order (case {i})",
         stage ++
         ".stage .wrap .item.card { width: 90px; height: 24px; }\n" ++
         s!".wrap:has(> .item.featured) .item \{ width: {w}px; height: {h}px; }\n")
    let root : NodeSpec :=
      nd "root" "stage" [nd "wrap" "wrap" [nd "subject" "item featured card"]]
    mkCase cat i desc {} css root

/-! ### 04-css-math-units v2 (055–084): nested calc, clamp() over vw/vh at 3 viewports,
% padding, min(max()), % heights, root font-size rem rebasing. -/
def gen04Ext : List CaseSpec :=
  let cat := "04-css-math-units"
  (range1 30).map fun j =>
    let i := 54 + j
    let mode := (j - 1) % 6
    let vp : ViewportSpec :=
      match j % 3 with
      | 0 => { width := 375, height := 812 }
      | 1 => { width := 768, height := 1024 }
      | _ => { width := 1280, height := 800 }
    let cw := 320 + (j % 5) * 40
    let fs := 12 + (j % 4) * 4
    let base := s!".stage \{ display: flex; align-items: flex-start; width: {cw}px; height: 300px; }\n" ++
      ".stage > * { flex-shrink: 0; }\n.box2 { width: 64px; height: 24px; }\n"
    let (desc, css) :=
      match mode with
      | 0 =>
        (s!"Nested calc(calc(10rem - 2em) * 2) with local font-size {fs}px (case {i})",
         base ++ s!".box \{ font-size: {fs}px; width: calc(calc(10rem - 2em) * 2); height: calc(1rem + 1em); }\n")
      | 1 =>
        (s!"clamp(200px, 50vw, 600px) and clamp(30px, 8vh, 72px) at {vp.width}x{vp.height} (case {i})",
         base ++ ".box { width: clamp(200px, 50vw, 600px); height: clamp(30px, 8vh, 72px); }\n")
      | 2 =>
        (s!"Percentage padding-top and margin-left resolve against containing-block width (case {i})",
         base ++ ".box { width: 50%; padding-top: 10%; }\n.box2 { width: 25%; margin-left: 5%; height: 40px; }\n")
      | 3 =>
        (s!"min(max(30%, 150px), 360px) and max(min(10vh, 80px), 40px) composition (case {i})",
         base ++ ".box { width: min(max(30%, 150px), 360px); height: max(min(10vh, 80px), 40px); }\n")
      | 4 =>
        (s!"Percentage height in a definite-height container with calc(50% - 1rem) (case {i})",
         base ++ ".box { width: calc(100% / 4); height: calc(50% - 1rem); }\n.box2 { height: 25%; }\n")
      | _ =>
        (s!"Root font-size {fs + 8}px rebases rem; calc(100% - 12rem) (case {i})",
         base ++ s!"html \{ font-size: {fs + 8}px; }\n" ++
         ".box { width: 8rem; height: 2.5rem; }\n.box2 { width: calc(100% - 12rem); height: 1rem; }\n")
    let root : NodeSpec := nd "root" "stage" [nd "box" "box", nd "box2" "box2"]
    mkCase cat i desc vp css root

/-! ### 05-flexbox v2 (069–108): order, align-content, column wrap, % basis, nested flex,
column grow, row-reverse packing, flex keywords. -/
def gen05Ext : List CaseSpec :=
  let cat := "05-flexbox"
  (range1 40).map fun j =>
    let i := 68 + j
    let mode := (j - 1) % 8
    let gap := (j % 4) * 6
    let cw := 420 + (j % 5) * 40
    let (desc, css, root) :=
      match mode with
      | 0 =>
        (s!"order property reorders items (-1, 3, 1, 2) with gap {gap}px (case {i})",
         s!".flex \{ display: flex; gap: {gap}px; width: {cw}px; height: 80px; }\n" ++
         ".a { order: 3; width: 60px; height: 40px; }\n.b { order: 1; width: 80px; height: 40px; }\n" ++
         ".c { order: 2; width: 70px; height: 40px; }\n.d { order: -1; width: 50px; height: 30px; }\n",
         none)
      | 1 =>
        let ac := pick ["flex-start", "center", "flex-end", "space-between", "space-around", "space-evenly", "stretch"] ((j - 1) / 8 + j)
        (s!"Multi-line align-content: {ac} with row-gap {gap}px (case {i})",
         s!".flex \{ display: flex; flex-wrap: wrap; align-content: {ac}; column-gap: 10px; row-gap: {gap}px; width: 300px; height: 260px; padding: 10px; }\n" ++
         ".a, .b, .c, .d { width: 130px; height: 50px; }\n",
         none)
      | 2 =>
        (s!"Column flex-wrap: wrap creates a second column at fixed height (case {i})",
         s!".flex \{ display: flex; flex-direction: column; flex-wrap: wrap; align-content: flex-start; gap: 8px; width: {cw}px; height: 200px; }\n" ++
         ".a { width: 100px; height: 90px; }\n.b { width: 120px; height: 80px; }\n" ++
         ".c { width: 90px; height: 70px; }\n.d { width: 110px; height: 60px; }\n",
         none)
      | 3 =>
        (s!"Percentage flex-basis resolves against content box of a padded container (case {i})",
         s!".flex \{ display: flex; width: {cw}px; height: 90px; padding: 0 20px; }\n" ++
         ".a { flex: 0 0 25%; padding: 0 8px; height: 40px; }\n.b { flex: 0 0 50%; height: 50px; }\n" ++
         ".c { flex: 0 0 10%; height: 30px; }\n.d { flex: 1 1 0; height: 20px; }\n",
         none)
      | 4 =>
        (s!"Nested flex container as a flex: 1 1 0 item with its own grow ratios (case {i})",
         s!".flex \{ display: flex; gap: {gap}px; width: {cw}px; height: 100px; padding: 8px; }\n" ++
         ".a { display: flex; flex: 1 1 0; gap: 6px; align-items: center; }\n" ++
         ".b { flex: 2 1 0; height: 40px; }\n.c { flex: 1 1 0; height: 30px; }\n.d { flex: 0 0 120px; height: 60px; }\n",
         some (nd "root" "flex" [nd "item-a" "a" [nd "item-b" "b", nd "item-c" "c"], nd "item-d" "d"]))
      | 5 =>
        let hh := 300 + (j % 3) * 30
        (s!"Column direction grow (1 : 2 : 0 : 1) distributes {hh}px height (case {i})",
         s!".flex \{ display: flex; flex-direction: column; gap: {gap}px; width: 240px; height: {hh}px; padding: 10px; }\n" ++
         ".a { flex: 1 1 0; }\n.b { flex: 2 1 0; }\n.c { flex: 0 0 40px; }\n.d { flex: 1 1 20px; }\n",
         none)
      | 6 =>
        (s!"row-reverse + justify-content: flex-end packs items at the left edge (case {i})",
         s!".flex \{ display: flex; flex-direction: row-reverse; justify-content: flex-end; gap: {gap}px; width: {cw}px; height: 70px; }\n" ++
         ".a { width: 60px; height: 30px; }\n.b { width: 80px; height: 40px; }\n" ++
         ".c { width: 70px; height: 50px; }\n.d { width: 50px; height: 20px; }\n",
         none)
      | _ =>
        (s!"flex keywords auto / none / 1 / 2 with min-width: 0 (case {i})",
         s!".flex \{ display: flex; gap: {gap}px; width: {cw}px; height: 60px; }\n" ++
         ".a { flex: auto; width: 50px; height: 40px; }\n.b { flex: none; width: 100px; height: 40px; }\n" ++
         ".c { flex: 1; height: 40px; }\n.d { flex: 2; min-width: 0; height: 40px; }\n",
         none)
    let r := root.getD (nd "root" "flex" [nd "item-a" "a", nd "item-b" "b", nd "item-c" "c", nd "item-d" "d"])
    mkCase cat i desc {} css r

/-! ### 06-grid v2 (069–108): auto-fill / auto-fit minmax, `1 / -1`, `span N`, areas,
minmax fr, % tracks, column auto-flow. -/
def gen06Ext : List CaseSpec :=
  let cat := "06-grid"
  (range1 40).map fun j =>
    let i := 68 + j
    let mode := (j - 1) % 8
    let cw := 460 + (j % 5) * 50
    let gap := 6 + (j % 4) * 4
    let mn := 90 + (j % 4) * 20
    let (desc, css) :=
      match mode with
      | 0 =>
        (s!"repeat(auto-fill, minmax({mn}px, 1fr)) track count and sizing (case {i})",
         s!".grid \{ display: grid; grid-template-columns: repeat(auto-fill, minmax({mn}px, 1fr)); gap: {gap}px; width: {cw}px; }\n" ++
         ".cell { height: 40px; }\n")
      | 1 =>
        let m2 := 50 + (j % 4) * 10
        (s!"repeat(auto-fit, minmax({m2}px, 1fr)) collapses empty tracks so 5 items expand (case {i})",
         s!".grid \{ display: grid; grid-template-columns: repeat(auto-fit, minmax({m2}px, 1fr)); gap: {gap}px; width: {cw + 120}px; }\n" ++
         ".cell { height: 36px; }\n")
      | 2 =>
        (s!"grid-column: 1 / -1 and 2 / -1 with explicit rows and grid-row: 2 / 4 (case {i})",
         s!".grid \{ display: grid; grid-template-columns: 100px 1fr 2fr; grid-template-rows: 50px 70px 30px; gap: {gap}px; width: {cw}px; }\n" ++
         ".c1 { grid-column: 1 / -1; }\n.c2 { grid-column: 2 / -1; }\n.c5 { grid-row: 2 / 4; grid-column: 1; }\n")
      | 3 =>
        (s!"span N placement (span 3, 2 / span 2, span 4) in a 4-column grid (case {i})",
         s!".grid \{ display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); grid-auto-rows: 40px; gap: {gap}px; width: {cw}px; }\n" ++
         ".c1 { grid-column: span 3; }\n.c3 { grid-column: 2 / span 2; }\n.c4 { grid-column: span 4; }\n")
      | 4 =>
        (s!"grid-template-areas head/side/main/foot with an implicit extra row (case {i})",
         s!".grid \{ display: grid; grid-template-areas: \"head head head\" \"side main main\" \"foot foot foot\"; grid-template-columns: 120px 1fr 1fr; grid-template-rows: 40px 100px 30px; gap: {gap}px; width: {cw}px; }\n" ++
         ".c1 { grid-area: head; }\n.c2 { grid-area: side; }\n.c3 { grid-area: main; }\n.c4 { grid-area: foot; }\n.c5 { height: 20px; }\n")
      | 5 =>
        (s!"minmax(80px, 2fr) minmax(120px, 1fr) minmax(0, 1fr) free-space sizing (case {i})",
         s!".grid \{ display: grid; grid-template-columns: minmax(80px, 2fr) minmax(120px, 1fr) minmax(0, 1fr); gap: {gap}px; width: {cw}px; }\n" ++
         ".cell { height: 44px; }\n")
      | 6 =>
        (s!"Percentage tracks (20% 30% 1fr) and percentage column-gap in padded grid (case {i})",
         s!".grid \{ display: grid; grid-template-columns: 20% 30% 1fr; column-gap: 4%; row-gap: {gap}px; width: {cw}px; padding: 10px; }\n" ++
         ".cell { height: 32px; }\n")
      | _ =>
        (s!"grid-auto-flow: column with grid-auto-columns: minmax(70px, 1fr) (case {i})",
         s!".grid \{ display: grid; grid-auto-flow: column; grid-template-rows: repeat(2, 50px); grid-auto-columns: minmax(70px, 1fr); gap: {gap}px; width: {cw}px; }\n")
    let root : NodeSpec :=
      nd "root" "grid" [nd "cell-1" "cell c1", nd "cell-2" "cell c2", nd "cell-3" "cell c3",
                        nd "cell-4" "cell c4", nd "cell-5" "cell c5"]
    mkCase cat i desc {} css root

/-! ### 07-box-aspect v2 (049–072): negative margins, content-box min/max, border-box floors,
aspect-ratio vs box-sizing, margin collapsing, percentage margins. -/
def gen07Ext : List CaseSpec :=
  let cat := "07-box-aspect"
  (range1 24).map fun j =>
    let i := 48 + j
    let mode := (j - 1) % 6
    let k := j % 4
    let (desc, css) :=
      match mode with
      | 0 =>
        (s!"Negative margin-top/left pulls a block sibling into the previous box (case {i})",
         ".stage { width: 720px; padding: 12px; }\n.a { width: 200px; height: 60px; }\n" ++
         s!".b \{ width: 180px; height: 50px; margin-top: -{20 + k * 5}px; margin-left: -8px; }\n" ++
         s!".c \{ width: 160px; height: 40px; margin-left: {j * 3}px; }\n")
      | 1 =>
        (s!"content-box min-width / max-width constrain the content box, not the border box (case {i})",
         ".stage { width: 720px; padding: 12px; }\n" ++
         s!".a \{ box-sizing: content-box; width: 100px; min-width: {150 + k * 10}px; padding: 0 10px; border: 2px solid #000; height: 40px; }\n" ++
         ".b { box-sizing: content-box; width: 400px; max-width: 200px; padding: 8px; height: 30px; }\n" ++
         ".c { box-sizing: border-box; width: 50px; min-width: 120px; padding: 0 40px; height: 30px; }\n")
      | 2 =>
        (s!"border-box content floors at zero; min-height beats height; max-height clamps (case {i})",
         ".stage { width: 720px; padding: 12px; }\n" ++
         s!".a \{ box-sizing: border-box; height: 10px; padding: {20 + k}px 0; }\n" ++
         ".b { min-height: 80px; height: 20px; }\n.c { max-height: 30px; height: 100px; }\n")
      | 3 =>
        (s!"aspect-ratio applies to the box named by box-sizing (content-box vs border-box) (case {i})",
         ".stage { display: flex; align-items: flex-start; gap: 12px; width: 720px; padding: 12px; }\n" ++
         s!".a \{ box-sizing: content-box; width: {160 + k * 16}px; padding: 10px; aspect-ratio: 16 / 9; }\n" ++
         ".b { box-sizing: border-box; width: 200px; padding: 20px; aspect-ratio: 2 / 1; }\n" ++
         ".c { width: 96px; aspect-ratio: auto 3 / 1; }\n")
      | 4 =>
        (s!"Adjacent sibling vertical margin collapsing incl. a negative margin (case {i})",
         ".stage { width: 720px; padding: 12px; }\n" ++
         s!".a \{ height: 40px; margin-bottom: {20 + k * 4}px; }\n" ++
         ".b { height: 30px; margin-top: 30px; margin-bottom: 10px; }\n.c { height: 20px; margin-top: -5px; }\n")
      | _ =>
        (s!"Percentage margins (incl. margin-top) resolve against containing-block width (case {i})",
         ".stage { width: 720px; padding: 12px; }\n" ++
         s!".a \{ width: 50%; margin-left: {5 + k * 5}%; height: 40px; }\n" ++
         ".b { width: 25%; margin: 5% 0 0 20%; height: 30px; }\n.c { width: 10%; height: 10px; }\n")
    let root : NodeSpec := nd "root" "stage" [nd "box-a" "a", nd "box-b" "b", nd "box-c" "c"]
    mkCase cat i desc {} css root

/-! ### 08-position-zindex v2 (043–072): position: sticky in-flow & scrolled offsets,
containing-block limited sticky, sticky bottom/left, % insets, negative z-index. -/
def gen08Ext : List CaseSpec :=
  let cat := "08-position-zindex"
  (range1 30).map fun j =>
    let i := 42 + j
    let mode := (j - 1) % 6
    let off := 4 + (j % 5) * 6
    let scroller := ".scroller { position: relative; overflow-y: auto; scrollbar-width: none; width: 400px; height: 240px; }\n"
    let (desc, css, root) :=
      match mode with
      | 0 =>
        (s!"position: sticky (top: {off}px) unscrolled stays at its in-flow position (case {i})",
         scroller ++ ".spacer { height: 60px; }\n" ++
         s!".sticky \{ position: sticky; top: {off}px; height: 40px; z-index: 2; }\n.filler \{ height: 500px; }\n",
         nd "root" "scroller" [nd "spacer" "spacer", nd "sticky" "sticky", nd "filler" "filler"])
      | 1 =>
        let st := 100 + j * 4
        (s!"position: sticky (top: {off}px) after scrollTop={st} sticks to the scrollport (case {i})",
         scroller ++ ".spacer { height: 60px; }\n" ++
         s!".sticky \{ position: sticky; top: {off}px; height: 40px; z-index: 2; }\n.filler \{ height: 500px; }\n",
         { nd "root" "scroller" [nd "spacer" "spacer", nd "sticky" "sticky", nd "filler" "filler"] with scrollTop := some st })
      | 2 =>
        let st := 100 + (j % 5) * 25
        (s!"Sticky header limited by its section's containing block at scrollTop={st} (case {i})",
         scroller ++ ".section { height: 200px; }\n.head { position: sticky; top: 0; height: 40px; }\n" ++
         ".body { height: 100px; }\n.after { height: 600px; }\n",
         { nd "root" "scroller" [nd "section" "section" [nd "head" "head", nd "body" "body"], nd "after" "after"]
           with scrollTop := some st })
      | 3 =>
        (s!"position: sticky (bottom: {off}px) pinned to the scrollport bottom edge (case {i})",
         scroller ++ ".top-fill { height: 400px; }\n" ++
         s!".sticky \{ position: sticky; bottom: {off}px; height: 40px; }\n.filler \{ height: 200px; }\n",
         nd "root" "scroller" [nd "top-fill" "top-fill", nd "sticky" "sticky", nd "filler" "filler"])
      | 4 =>
        let sl := 160 + (j % 4) * 20
        (s!"Horizontal position: sticky (left: {off}px) in a flex scroller at scrollLeft={sl} (case {i})",
         ".scroller { display: flex; overflow-x: auto; scrollbar-width: none; width: 400px; height: 80px; }\n" ++
         ".lead { flex: 0 0 120px; }\n" ++
         s!".sticky \{ position: sticky; left: {off}px; flex: 0 0 80px; }\n.tail \{ flex: 0 0 900px; }\n",
         { nd "root" "scroller" [nd "lead" "lead", nd "sticky" "sticky", nd "tail" "tail"] with scrollLeft := some sl })
      | _ =>
        (s!"Percentage absolute insets, negative z-index and negative relative offsets (case {i})",
         ".stage { position: relative; width: 500px; height: 300px; }\n" ++
         ".a { position: absolute; left: 10%; top: 20%; width: 30%; height: 25%; z-index: -1; }\n" ++
         ".b { position: absolute; right: 5%; bottom: 10%; left: 50%; height: 40px; z-index: 3; }\n" ++
         s!".c \{ position: relative; left: -{off}px; top: -{off / 2}px; width: 100px; height: 50px; }\n",
         nd "root" "stage" [nd "abs-a" "a", nd "abs-b" "b", nd "rel-c" "c"])
    mkCase cat i desc {} css root

/-! ### 09-typography-ahem v2 (043–066): overflow-wrap, nowrap, mixed-size line boxes,
word-spacing, text-transform + letter-spacing, justify. Uses an inline `<span>` child. -/
def gen09Ext : List CaseSpec :=
  let cat := "09-typography-ahem"
  (range1 24).map fun j =>
    let i := 42 + j
    let mode := (j - 1) % 6
    let fs := 16 + (j % 4) * 4
    let base := ".stage { display: block; width: 640px; }\n"
    let (desc, css, txt, spanTxt) :=
      match mode with
      | 0 =>
        (s!"overflow-wrap: anywhere breaks a 14-glyph Ahem word across an inline span (case {i})",
         base ++ s!".txt \{ width: {fs * 5}px; font-family: Ahem; font-size: {fs}px; line-height: 1; overflow-wrap: anywhere; }\n",
         "XXXXXXXXXXXX", "XX")
      | 1 =>
        (s!"white-space: nowrap keeps one overflowing line in a {fs * 4}px box (case {i})",
         base ++ s!".txt \{ width: {fs * 4}px; font-family: Ahem; font-size: {fs}px; line-height: 1; white-space: nowrap; }\n",
         "XXX XXX XXX ", "XX")
      | 2 =>
        (s!"Mixed font-size line box: 20px strut + {fs * 2}px inline span on a shared baseline (case {i})",
         base ++ ".txt { font-family: Ahem; font-size: 20px; line-height: 1; }\n" ++
         s!".sp \{ font-size: {fs * 2}px; line-height: 1; }\n",
         "XX ", "XX")
      | 3 =>
        let ws := 4 + (j % 3) * 6
        (s!"word-spacing: {ws}px widens each Ahem space in a shrink-to-fit block (case {i})",
         base ++ s!".txt \{ display: inline-block; font-family: Ahem; font-size: {fs}px; line-height: 1; word-spacing: {ws}px; }\n",
         "XX XX XX ", "XX")
      | 4 =>
        let tt := pick ["uppercase", "lowercase", "capitalize"] j
        (s!"text-transform: {tt} + letter-spacing: 2px in a shrink-to-fit block (case {i})",
         base ++ s!".txt \{ display: inline-block; font-family: Ahem; font-size: {fs}px; line-height: 1; text-transform: {tt}; letter-spacing: 2px; }\n",
         "xxxx pppp ", "ab")
      | _ =>
        (s!"text-align: justify across 3 Ahem lines; last line (span) is not justified (case {i})",
         base ++ s!".txt \{ width: {fs * 7}px; font-family: Ahem; font-size: {fs}px; line-height: 1; text-align: justify; }\n",
         "XX XX XX XX ", "XXX")
    let root : NodeSpec :=
      nd "root" "stage" [ndT "text-box" "p" "txt" (some txt) [ndT "span" "span" "sp" (some spanTxt)]]
    mkCase cat i desc {} css root

/-! ### 10-pseudo-visuals v2 (037–072): ::before/::after as flex items, grid items and
absolute boxes; multi-stop gradient and border-radius decoration containers. -/
def gen10Ext : List CaseSpec :=
  let cat := "10-pseudo-visuals"
  (range1 36).map fun j =>
    let i := 36 + j
    let mode := (j - 1) % 6
    let w := 240 + (j % 6) * 30
    let h := 90 + (j % 4) * 12
    let gap := 4 + (j % 3) * 6
    let p := 8 + (j % 4) * 4
    let (desc, css) :=
      match mode with
      | 0 =>
        (s!"::before / ::after participate as flex items around a real child (case {i})",
         ".stage { display: flex; align-items: flex-start; width: 720px; }\n" ++
         s!".card \{ display: flex; gap: {gap}px; align-items: center; width: {w}px; height: 80px; padding: 8px; }\n" ++
         ".card::before { content: \"\"; flex: 0 0 40px; height: 40px; background-color: #4f46e5; }\n" ++
         ".card::after { content: \"\"; flex: 1 1 0; height: 20px; background-color: #a5b4fc; }\n" ++
         ".child { flex: 0 0 60px; height: 50px; }\n")
      | 1 =>
        (s!"::before / ::after auto-placed as grid items (cols 1 and 3) (case {i})",
         ".stage { display: flex; align-items: flex-start; width: 720px; }\n" ++
         s!".card \{ display: grid; grid-template-columns: 50px 1fr 70px; column-gap: {gap}px; width: {w}px; }\n" ++
         ".card::before { content: \"\"; height: 30px; background-color: #0ea5e9; }\n" ++
         ".card::after { content: \"\"; height: 30px; background-color: #f97316; }\n" ++
         ".child { height: 44px; }\n")
      | 2 =>
        (s!"Absolutely positioned ::before bar and ::after Ahem badge leave in-flow child untouched (case {i})",
         ".stage { display: flex; align-items: flex-start; width: 720px; }\n" ++
         s!".card \{ position: relative; width: {w}px; padding: 20px 12px; }\n" ++
         ".card::before { content: \"\"; position: absolute; inset: 0 auto 0 0; width: 6px; background-color: #16a34a; }\n" ++
         ".card::after { content: \"XX\"; position: absolute; right: 8px; top: 8px; font-family: Ahem; font-size: 16px; line-height: 1; }\n" ++
         ".child { height: 40px; }\n")
      | 3 =>
        (s!"5-stop linear-gradient + border-radius container keeps exact border-box geometry (case {i})",
         ".stage { display: flex; align-items: flex-start; width: 720px; padding: 12px; }\n" ++
         s!".card \{ width: {w}px; height: {h}px; padding: {p}px; border: 3px solid #0f172a; border-radius: {p + 6}px; background-image: linear-gradient(90deg, #ff0000 0%, #ffff00 25%, #00ff00 50%, #00ffff 75%, #0000ff 100%); }\n" ++
         ".child { height: 30px; }\n")
      | 4 =>
        (s!"repeating-linear + conic gradients, elliptical radius and outline-offset (case {i})",
         ".stage { display: flex; align-items: flex-start; width: 720px; padding: 12px; }\n" ++
         s!".card \{ width: {w}px; height: {h}px; padding: 16px; border-radius: 50% / 30%; outline: 4px solid #000000; outline-offset: 4px; background: repeating-linear-gradient(45deg, #111111 0 10px, #eeeeee 10px 20px), conic-gradient(from 90deg, red, yellow, lime, aqua, blue, magenta, red); }\n" ++
         ".child { width: 50%; height: 50%; }\n")
      | _ =>
        (s!"Multi-stop radial-gradient, per-corner radii, asymmetric borders and spread shadow (case {i})",
         ".stage { display: flex; align-items: flex-start; width: 720px; padding: 12px; }\n" ++
         s!".card \{ width: {w}px; height: {h}px; padding: 10px; border-style: solid; border-width: 2px 6px 10px 4px; border-color: #1e293b; border-radius: 4px 12px 24px 48px; box-shadow: 0 0 0 8px rgba(0, 0, 0, 0.2); background-image: radial-gradient(ellipse at 30% 40%, #ffffff 0%, #93c5fd 30%, #1d4ed8 60%, #0b1020 100%); }\n" ++
         ".child { height: 24px; }\n")
    let root : NodeSpec := nd "root" "stage" [nd "card" "card" [nd "child" "child"]]
    mkCase cat i desc {} css root

/-! ### 11-media-responsive v2 (033–040): orientation, aspect-ratio and range media queries. -/
def gen11Ext : List CaseSpec :=
  let cat := "11-media-responsive"
  (range1 8).map fun j =>
    let i := 32 + j
    let vp : ViewportSpec :=
      match j with
      | 1 => { width := 375, height := 812 }
      | 2 => { width := 812, height := 375 }
      | 3 => { width := 768, height := 1024 }
      | 4 => { width := 1024, height := 768 }
      | 5 => { width := 1280, height := 800 }
      | 6 => { width := 1440, height := 900 }
      | 7 => { width := 600, height := 600, dark := true }
      | _ => { width := 900, height := 1200, dark := true }
    let css :=
      ".layout { display: flex; flex-wrap: wrap; gap: 8px; width: 100%; padding: 8px; }\n" ++
      ".panel { width: 100px; height: 40px; }\n" ++
      "@media (orientation: portrait) { .panel { height: 60px; } }\n" ++
      "@media (orientation: landscape) and (min-aspect-ratio: 16/10) { .panel { width: 200px; } }\n" ++
      "@media (400px <= width <= 900px) { .layout { gap: 20px; } }\n" ++
      "@media (max-height: 700px) { .panel { height: 30px; } }\n" ++
      "@media (prefers-color-scheme: dark) and (min-width: 700px) { .panel { width: 150px; } }\n"
    let desc := s!"Orientation / aspect-ratio / range media queries at {vp.width}x{vp.height} dark={vp.dark} (case {i})"
    let root : NodeSpec :=
      nd "root" "layout" [nd "panel-1" "panel", nd "panel-2" "panel", nd "panel-3" "panel"]
    mkCase cat i desc vp css root

/-! ### 12-controls-reftests v2 (029–056): 16 appearance:none control layouts (029–044) plus
12 additional internal W3C-style reference-equality pairs (045–056), for 40 pairs in total. -/
def gen12ControlsExt : List CaseSpec :=
  let cat := "12-controls-reftests"
  (range1 16).map fun j =>
    let i := 28 + j
    let mode := (j - 1) % 4
    let fs := 12 + (j % 3) * 4
    let p := 4 + (j % 4) * 2
    let h := 28 + (j % 4) * 6
    let ctl := "appearance: none; -webkit-appearance: none; "
    let (desc, css, root) :=
      match mode with
      | 0 =>
        (s!"Intrinsic appearance:none <button> boxes (1/3/5 Ahem glyphs at {fs}px) in a flex row (case {i})",
         ".row { display: flex; gap: 8px; align-items: flex-start; width: 600px; }\n" ++
         s!".btn \{ {ctl}padding: {p}px {p * 2}px; border: 2px solid #000000; background-color: #eeeeee; font-family: Ahem; font-size: {fs}px; line-height: 1; }\n",
         nd "root" "row" [ndT "btn-1" "button" "btn" (some "X"), ndT "btn-2" "button" "btn" (some "XXX"),
                          ndT "btn-3" "button" "btn" (some "XXXXX")])
      | 1 =>
        (s!"appearance:none <input> controls with width: 100% inside a 120px 1fr grid (case {i})",
         ".row { display: grid; grid-template-columns: 120px 1fr; gap: 10px; align-items: start; width: 500px; }\n" ++
         ".lbl { height: 30px; }\n" ++
         s!".in \{ {ctl}display: block; width: 100%; min-width: 0; height: {h}px; padding: 4px 8px; border: 1px solid #000000; font-family: Ahem; font-size: 16px; line-height: 1; }\n",
         nd "root" "row" [nd "label" "lbl",
           { id := "input-1", tag := "input", className := "in", attrs := [("type", "text")] },
           nd "label-2" "lbl",
           { id := "input-2", tag := "input", className := "in", attrs := [("type", "search")] }])
      | 2 =>
        (s!"appearance:none <textarea>, <button> and <input> stacked in a flex column (case {i})",
         ".col { display: flex; flex-direction: column; align-items: flex-start; gap: 6px; width: 360px; }\n" ++
         s!".ta \{ {ctl}display: block; width: 100%; height: {h * 3}px; padding: 8px; border: 2px solid #000000; font-family: Ahem; font-size: 16px; line-height: 1.25; resize: none; }\n" ++
         s!".b \{ {ctl}display: block; width: 120px; height: 32px; padding: 0; border: 0; }\n" ++
         s!".in \{ {ctl}display: block; width: 200px; height: {h}px; padding: 2px 6px; border: 1px solid #000000; }\n",
         nd "root" "col" [ndT "textarea" "textarea" "ta" (some "XXXX XXXX"), ndT "button" "button" "b" (some "XX"),
                          { id := "input", tag := "input", className := "in" }])
      | _ =>
        (s!"Forced :hover and :disabled states resize appearance:none controls (case {i})",
         ".row { display: flex; gap: 10px; align-items: flex-start; width: 600px; }\n" ++
         s!".btn \{ {ctl}display: block; width: 120px; height: 36px; border: 0; padding: 0; }\n" ++
         ".btn:hover { width: 160px; }\n.btn:disabled { height: 28px; }\n" ++
         s!".in \{ {ctl}display: block; width: 140px; height: {h}px; border: 2px solid #000000; padding: 0 4px; }\n",
         nd "root" "row" [
           { id := "btn-hover", tag := "button", className := "btn", pseudo := ["hover"] },
           { id := "btn-disabled", tag := "button", className := "btn", attrs := [("disabled", "true")], pseudo := ["disabled"] },
           { id := "input", tag := "input", className := "in" }])
    mkCase cat i desc {} css root

/-- One reference-equality pair: the `subject` layout must land exactly on the flat
absolutely-positioned `reference` box (`rx, ry, rw, rh` in arena coordinates). -/
def mkReftest (i : Nat) (desc : String) (arenaH : Nat) (subjCss : String) (subjTree : NodeSpec)
    (rx ry rw rh : Nat) : CaseSpec :=
  let css :=
    s!".arena \{ position: relative; width: 600px; height: {arenaH}px; }\n" ++
    s!".layer \{ position: absolute; top: 0; left: 0; width: 600px; height: {arenaH}px; }\n" ++
    subjCss ++
    s!".ref \{ position: absolute; left: {rx}px; top: {ry}px; width: {rw}px; height: {rh}px; background-color: #16a34a; }\n"
  let root : NodeSpec :=
    nd "root" "arena" [nd "subj-stage" "layer" [subjTree], nd "ref-stage" "layer" [nd "reference" "ref"]]
  mkCase "12-controls-reftests" i desc {} css root [("subject", "reference")]

def gen12ReftestExt : List CaseSpec :=
  (range1 12).map fun j =>
    let i := 44 + j
    let ox := 12 + (j % 4) * 8
    let oy := 10 + (j % 3) * 6
    let mg := s!"margin-left: {ox}px; margin-top: {oy}px; "
    match j with
    | 1 =>
      mkReftest i s!"Flex grow 2:1 over 390px free space vs flat-px reference (case {i})" 200
        (s!".fx \{ display: flex; gap: 10px; width: 510px; height: 60px; {mg}}\n" ++
         ".f-a { flex: 0 0 100px; }\n.subj { flex: 2 1 0; height: 40px; }\n.f-c { flex: 1 1 0; }\n")
        (nd "fx" "fx" [nd "f-a" "f-a", nd "subject" "subj", nd "f-c" "f-c"]) (ox + 110) oy 260 40
    | 2 =>
      mkReftest i s!"Grid 1fr 2fr 1fr column 2 placement vs flat-px reference (case {i})" 200
        (s!".gd \{ display: grid; grid-template-columns: 1fr 2fr 1fr; column-gap: 10px; width: 420px; {mg}}\n" ++
         ".g-1 { height: 30px; }\n.subj { grid-column: 2; grid-row: 1; height: 50px; }\n")
        (nd "gd" "gd" [nd "g-1" "g-1", nd "subject" "subj"]) (ox + 110) oy 200 50
    | 3 =>
      -- Divisor 4 (not 3): 1/4 is exact in Chromium 1/64px LayoutUnits, so 0.000px equality is well-posed.
      mkReftest i s!"calc((100% - 40px) / 4) and calc(2rem + 8px) vs flat-px reference (case {i})" 200
        (".w340 { width: 440px; }\n" ++
         s!".subj \{ width: calc((100% - 40px) / 4); height: calc(2rem + 8px); margin-left: calc({ox}px + 1rem); margin-top: {oy}px; }\n")
        (nd "w340" "w340" [nd "subject" "subj"]) (ox + 16) oy 100 40
    | 4 =>
      mkReftest i s!"Custom-property chain var(--u) * 20 / * 5 vs flat-px reference (case {i})" 200
        (":root { --u: 8px; }\n.vwrap { --w: calc(var(--u) * 20); --h: calc(var(--u) * 5); }\n" ++
         s!".subj \{ width: var(--w); height: var(--h); margin-left: var(--ox, {ox}px); margin-top: {oy}px; }\n")
        (nd "vwrap" "vwrap" [nd "subject" "subj"]) ox oy 160 40
    | 5 =>
      mkReftest i s!"Cascade-layer winner (later layer, lower specificity) vs flat-px reference (case {i})" 200
        ("@layer a, b;\n@layer b { .subj { width: 180px; height: 44px; } }\n" ++
         "@layer a { .subj.big { width: 400px; height: 100px; } }\n" ++
         s!".subj \{ {mg}}\n")
        (nd "subject" "subj big") ox oy 180 44
    | 6 =>
      mkReftest i s!"position: sticky top: 12px after scrollTop=150 vs flat-px reference (case {i})" 260
        (s!".sc \{ position: absolute; left: {ox}px; top: {oy}px; width: 300px; height: 200px; overflow-y: auto; scrollbar-width: none; }\n" ++
         ".sp { height: 100px; }\n.subj { position: sticky; top: 12px; height: 40px; }\n.fill { height: 600px; }\n")
        { nd "sc" "sc" [nd "sp" "sp", nd "subject" "subj", nd "fill" "fill"] with scrollTop := some 150 }
        ox (oy + 12) 300 40
    | 7 =>
      mkReftest i s!"data-lp-svg viewBox 0 0 32 18 at width 160px derives 90px height vs reference (case {i})" 200
        (s!".subj \{ display: block; width: 160px; {mg}}\n")
        (svgNd "subject" "subj" "0 0 32 18") ox oy 160 90
    | 8 =>
      mkReftest i s!"Negative margins pull a block into its predecessor vs flat-px reference (case {i})" 220
        (s!".nm \{ width: 400px; padding: 30px; {mg}}\n.prev \{ height: 50px; }\n" ++
         ".subj { width: 200px; height: 40px; margin-top: -20px; margin-left: -10px; }\n")
        (nd "nm" "nm" [nd "prev" "prev", nd "subject" "subj"]) (ox + 20) (oy + 60) 200 40
    | 9 =>
      mkReftest i s!"content-box width + padding + border sums to the border box vs reference (case {i})" 200
        (s!".subj \{ box-sizing: content-box; width: 120px; height: 30px; padding: 10px 15px; border: 5px solid #000000; {mg}}\n")
        (nd "subject" "subj") ox oy 160 60
    | 10 =>
      mkReftest i s!"@keyframes animation-fill-mode: forwards resting width/height vs reference (case {i})" 200
        (s!"@keyframes lp-rt-{i} \{ from \{ width: 10px; height: 10px; } to \{ width: 220px; height: 48px; } }\n" ++
         s!".subj \{ width: 10px; height: 10px; animation: lp-rt-{i} 250ms linear -1s 1 forwards; {mg}}\n")
        (nd "subject" "subj") ox oy 220 48
    | 11 =>
      mkReftest i s!"repeat(auto-fit, minmax(100px, 1fr)) collapses to 2 x 220px vs reference (case {i})" 200
        (s!".af \{ display: grid; grid-template-columns: repeat(auto-fit, minmax(100px, 1fr)); gap: 10px; width: 450px; {mg}}\n" ++
         ".g-1 { height: 20px; }\n.subj { height: 40px; }\n")
        (nd "af" "af" [nd "g-1" "g-1", nd "subject" "subj"]) (ox + 230) oy 220 40
    | _ =>
      mkReftest i s!"::before flex item (64px + 12px gap) shifts the subject vs reference (case {i})" 200
        (s!".pf \{ display: flex; gap: 12px; width: 400px; {mg}}\n" ++
         ".pf::before { content: \"\"; flex: 0 0 64px; height: 20px; }\n.subj { flex: 0 0 120px; height: 36px; }\n")
        (nd "pf" "pf" [nd "subject" "subj"]) (ox + 76) oy 120 36

/-! ### 13-visibility-display (001–040): visibility:hidden keeps geometry, display:none
removes it, display:contents, opacity:0, grid auto-placement after display:none. -/
def gen13VisibilityDisplay : List CaseSpec :=
  let cat := "13-visibility-display"
  (range1 40).map fun j =>
    let mode := (j - 1) % 8
    let gap := 6 + (j % 4) * 4
    let w := 90 + (j % 5) * 20
    let items := s!".i1 \{ width: 100px; height: 40px; }\n.i2 \{ width: {w}px; height: 50px; }\n" ++
      ".i3 { width: 80px; height: 30px; }\n.k { width: 20px; height: 10px; }\n"
    let row := s!".row \{ display: flex; gap: {gap}px; width: 600px; height: 100px; align-items: flex-start; }\n"
    let (desc, css) :=
      match mode with
      | 0 => (s!"visibility: hidden flex item keeps its box and its siblings' positions (case {j})",
              row ++ items ++ ".i2 { visibility: hidden; }\n")
      | 1 => (s!"display: none flex item generates no box; following sibling shifts left (case {j})",
              row ++ items ++ ".i2 { display: none; }\n")
      | 2 => (s!"visibility: visible child inside a visibility: hidden parent keeps geometry (case {j})",
              row ++ items ++ ".i2 { visibility: hidden; }\n.k { visibility: visible; }\n")
      | 3 => (s!"display: contents box vanishes; its child becomes the flex item (case {j})",
              row ++ items ++ ".i2 { display: contents; }\n")
      | 4 => (s!"opacity: 0 is purely visual; geometry identical to opaque layout (case {j})",
              row ++ items ++ ".i2 { opacity: 0; }\n")
      | 5 => (s!"Grid auto-placement skips a display: none item (case {j})",
              s!".row \{ display: grid; grid-template-columns: repeat(3, 100px); gap: {gap}px; width: 600px; align-items: start; }\n" ++
              items ++ ".i2 { display: none; }\n")
      | 6 => (s!"visibility: hidden block keeps its margin-box in normal block flow (case {j})",
              s!".row \{ display: block; width: 600px; padding: 10px; }\n" ++ items ++
              s!".i2 \{ visibility: hidden; margin: {gap}px 0; }\n")
      | _ => (s!"Column flex mixing display: none (i1) and visibility: hidden (i3) (case {j})",
              s!".row \{ display: flex; flex-direction: column; gap: {gap}px; width: 600px; align-items: flex-start; }\n" ++
              items ++ ".i1 { display: none; }\n.i3 { visibility: hidden; }\n")
    let root : NodeSpec :=
      nd "root" "row" [nd "item-1" "i1", nd "item-2" "i2" [nd "kid" "k"], nd "item-3" "i3"]
    mkCase cat j desc {} css root

/-! ### 14-keyframes-fill (001–040): resting geometry after @keyframes with
animation-fill-mode forwards/both/none. Every animation is already finished at mount time
(zero duration or a negative delay longer than the active duration), so the measured
geometry is the static resting state — not a timing sample. -/
def gen14KeyframesFill : List CaseSpec :=
  let cat := "14-keyframes-fill"
  (range1 40).map fun j =>
    let mode := (j - 1) % 8
    let k := s!"lp-kf-{j}"
    let w := 120 + (j % 6) * 30
    let pd := 6 + (j % 4) * 4
    let base := ".stage { display: flex; align-items: flex-start; gap: 10px; width: 640px; padding: 10px; }\n" ++
      ".box { width: 60px; height: 40px; }\n.inner { width: 20px; height: 10px; }\n.sib { width: 50px; height: 30px; }\n"
    let (desc, css) :=
      match mode with
      | 0 => (s!"Zero-duration width animation with fill-mode forwards rests at {w}px (case {j})",
              base ++ s!"@keyframes {k} \{ from \{ width: 60px; } to \{ width: {w}px; } }\n" ++
              s!".box \{ animation: {k} 0s linear forwards; }\n")
      | 1 => (s!"Padding animation (forwards, negative delay) offsets the inner child (case {j})",
              base ++ ".box { box-sizing: content-box; }\n" ++
              s!"@keyframes {k} \{ to \{ padding: {pd}px {pd * 2}px; } }\n" ++
              s!".box \{ animation: {k} 300ms ease-in -2s 1 forwards; }\n")
      | 2 => (s!"translate() resting transform moves the box rect but not the sibling (case {j})",
              base ++ s!"@keyframes {k} \{ to \{ transform: translate({pd * 2}px, {pd}px); } }\n" ++
              s!".box \{ animation: {k} 200ms linear -1s 1 forwards; }\n")
      | 3 => (s!"scale(2) resting transform (origin 0 0) doubles box and child rects (case {j})",
              base ++ ".box { transform-origin: 0 0; }\n" ++
              s!"@keyframes {k} \{ to \{ transform: scale(2); } }\n" ++
              s!".box \{ animation: {k} 200ms linear -1s 1 forwards; }\n")
      | 4 => (s!"fill-mode: none reverts to base geometry once the animation has ended (case {j})",
              base ++ s!"@keyframes {k} \{ to \{ width: 300px; height: 90px; } }\n" ++
              s!".box \{ animation: {k} 200ms linear -1s 1 none; }\n")
      | 5 => (s!"Multi-stop keyframes (0/40/70/100%) rest on the 100% stop (case {j})",
              base ++ s!"@keyframes {k} \{ 0% \{ width: 60px; } 40% \{ width: 400px; } 70% \{ width: 20px; } 100% \{ width: {w}px; height: 64px; } }\n" ++
              s!".box \{ animation: {k} 1s linear -5s 1 forwards; }\n")
      | 6 => (s!"2 alternate iterations + forwards rest on the from keyframe (case {j})",
              base ++ s!"@keyframes {k} \{ from \{ width: {w}px; margin-left: 12px; } to \{ width: 20px; margin-left: 0px; } }\n" ++
              s!".box \{ animation: {k} 100ms linear -1s 2 alternate forwards; }\n")
      | _ => (s!"steps(4, end) timing + fill-mode both rest on the final step (case {j})",
              base ++ s!"@keyframes {k} \{ to \{ width: {w}px; height: 64px; } }\n" ++
              s!".box \{ animation: {k} 400ms steps(4, end) -3s 1 both; }\n")
    let root : NodeSpec := nd "root" "stage" [nd "box" "box" [nd "inner" "inner"], nd "sibling" "sib"]
    mkCase cat j desc {} css root

/-! ### 15-svg-viewbox (001–040): `<div data-lp-svg="minX minY w h">` lowers to a real inline
`<svg viewBox>`; CSS box sizing vs intrinsic viewBox aspect ratio. -/
def gen15SvgViewBox : List CaseSpec :=
  let cat := "15-svg-viewbox"
  let vbs : List (Nat × Nat) := [(24, 24), (32, 16), (100, 50), (16, 9), (48, 64), (40, 30), (20, 10), (12, 18)]
  (range1 40).map fun j =>
    let mode := (j - 1) % 8
    let (vw, vh) := vbs.getD ((j + (j - 1) / 8) % 8) (24, 24)
    let m := if vw ≥ 100 then 2 + (j % 2) else 2 + (j % 4)
    let vb := s!"0 0 {vw} {vh}"
    let base := ".stage { width: 640px; }\n.icon { display: block; }\n.icon2 { display: block; width: 24px; height: 24px; }\n.label { width: 80px; height: 20px; }\n"
    let (desc, css) :=
      match mode with
      | 0 => (s!"Explicit CSS width+height override viewBox {vb} ratio (case {j})",
              base ++ s!".icon \{ width: {40 + j * 3}px; height: {30 + j * 2}px; }\n")
      | 1 => (s!"Width {vw * m}px only: height derived from viewBox {vb} ratio (case {j})",
              base ++ s!".icon \{ width: {vw * m}px; }\n")
      | 2 => (s!"Height {vh * m}px only: width derived from viewBox {vb} ratio (case {j})",
              base ++ s!".icon \{ height: {vh * m}px; }\n")
      | 3 => (s!"SVG flex item with flex-basis {vw * m}px; cross size from viewBox {vb} (case {j})",
              ".stage { display: flex; align-items: flex-start; gap: 8px; width: 640px; }\n" ++
              ".icon { display: block; }\n.icon2 { display: block; width: 24px; height: 24px; }\n.label { width: 80px; height: 20px; }\n" ++
              s!".icon \{ flex: 0 0 {vw * m}px; }\n")
      | 4 => (s!"SVG width: 100% of a {vw * m}px grid track; height from viewBox {vb} (case {j})",
              ".stage { display: grid; grid-template-columns: " ++ s!"{vw * m}px 1fr; gap: 8px; align-items: start; width: 640px; }\n" ++
              ".icon { display: block; width: 100%; }\n.icon2 { display: block; width: 24px; height: 24px; }\n.label { width: 80px; height: 20px; }\n")
      | 5 => (s!"max-width: {vw * m}px clamps width: 600px; height follows viewBox {vb} (case {j})",
              base ++ s!".icon \{ width: 600px; max-width: {vw * m}px; }\n")
      | 6 => (s!"border-box padding+border around viewBox {vb} content box (case {j})",
              base ++ s!".icon \{ width: {vw * m + 12}px; padding: 4px; border: 2px solid #000000; }\n")
      | _ => (s!"aspect-ratio: 2 / 1 overrides the viewBox {vb} intrinsic ratio (case {j})",
              base ++ s!".icon \{ width: {80 + j * 4}px; aspect-ratio: 2 / 1; }\n")
    let root : NodeSpec :=
      nd "root" "stage" [svgNd "icon" "icon" vb, nd "label" "label", svgNd "icon-2" "icon2" "0 0 24 24"]
    mkCase cat j desc {} css root

/-! ### 16-nested-scroll (001–040): overflow-y:auto clamping, programmatic scroll offsets,
nested scrollers, max-height clamping, flex/grid min-size scroll children. -/
def gen16NestedScroll : List CaseSpec :=
  let cat := "16-nested-scroll"
  (range1 40).map fun j =>
    let mode := (j - 1) % 8
    let s := 20 + (j % 5) * 30
    let sc := "overflow-y: auto; scrollbar-width: none; "
    let items := ".c1 { height: 120px; }\n.c2 { height: 200px; }\n.c3 { height: 300px; }\n"
    let (desc, css, root) :=
      match mode with
      | 0 =>
        let hh := 200 + (j % 4) * 40
        (s!"overflow-y: auto clamps a 620px content stack to {hh}px (unscrolled) (case {j})",
         s!".outer \{ {sc}width: 360px; height: {hh}px; }\n" ++ items,
         nd "root" "outer" [nd "c1" "c1", nd "c2" "c2", nd "c3" "c3"])
      | 1 =>
        (s!"overflow-y: auto scrolled to scrollTop={s} shifts content rects (case {j})",
         s!".outer \{ {sc}width: 360px; height: 240px; }\n" ++ items,
         { nd "root" "outer" [nd "c1" "c1", nd "c2" "c2", nd "c3" "c3"] with scrollTop := some s })
      | 2 =>
        let s2 := 10 + (j % 4) * 20
        (s!"Nested scrollers: outer scrollTop={s}, inner scrollTop={s2} compose offsets (case {j})",
         s!".outer \{ {sc}width: 360px; height: 300px; }\n.head \{ height: 80px; }\n" ++
         s!".inner \{ {sc}height: 160px; margin: 0 10px; }\n.tail \{ height: 400px; }\n" ++
         ".a { height: 100px; }\n.b { height: 150px; }\n.c { height: 200px; }\n",
         { nd "root" "outer" [nd "head" "head",
             { nd "inner" "inner" [nd "a" "a", nd "b" "b", nd "c" "c"] with scrollTop := some s2 },
             nd "tail" "tail"] with scrollTop := some s })
      | 3 =>
        let mh := if j % 2 == 0 then 260 else 700
        (s!"max-height: {mh}px with overflow-y: auto (content 620px) (case {j})",
         s!".outer \{ {sc}width: 360px; max-height: {mh}px; }\n" ++ items,
         nd "root" "outer" [nd "c1" "c1", nd "c2" "c2", nd "c3" "c3"])
      | 4 =>
        (s!"Column flex scroll child with min-height: 0 clamps to the free space, scrollTop={s} (case {j})",
         ".outer { display: flex; flex-direction: column; width: 360px; height: 300px; }\n" ++
         s!".head \{ flex: 0 0 50px; }\n.body \{ {sc}flex: 1 1 auto; min-height: 0; }\n.item \{ height: 120px; }\n",
         nd "root" "outer" [nd "head" "head",
           { nd "body" "body" [nd "item-1" "item", nd "item-2" "item", nd "item-3" "item", nd "item-4" "item"] with scrollTop := some s }])
      | 5 =>
        (s!"overflow: hidden container honours programmatic scrollTop={s} (case {j})",
         ".outer { overflow: hidden; width: 360px; height: 200px; }\n" ++ items,
         { nd "root" "outer" [nd "c1" "c1", nd "c2" "c2", nd "c3" "c3"] with scrollTop := some s })
      | 6 =>
        (s!"Grid row track 220px with an overflow-y: auto cell scrolled to {s} (case {j})",
         ".outer { display: grid; grid-template-rows: 60px 220px; width: 360px; }\n" ++
         s!".top \{ }\n.cell \{ {sc}min-height: 0; }\n.tall \{ height: 500px; }\n",
         nd "root" "outer" [nd "top" "top",
           { nd "cell" "cell" [nd "tall" "tall"] with scrollTop := some s }])
      | _ =>
        let sl := 40 + (j % 4) * 50
        (s!"Vertical scroller containing a horizontal flex scroller (scrollTop={s}, scrollLeft={sl}) (case {j})",
         s!".outer \{ {sc}width: 360px; height: 260px; }\n.head \{ height: 160px; }\n" ++
         ".strip { display: flex; overflow-x: auto; scrollbar-width: none; height: 100px; }\n" ++
         ".tile { flex: 0 0 200px; }\n.tail { height: 300px; }\n",
         { nd "root" "outer" [nd "head" "head",
             { nd "strip" "strip" [nd "tile-1" "tile", nd "tile-2" "tile", nd "tile-3" "tile"] with scrollLeft := some sl },
             nd "tail" "tail"] with scrollTop := some s })
    mkCase cat j desc {} css root

def allCategories : List (String × Nat × List CaseSpec) := [
  ("01-cascade-layers", 72, gen01CascadeLayers ++ gen01Ext),
  ("02-custom-vars", 66, gen02CustomVars ++ gen02Ext),
  ("03-specificity-selectors", 64, gen03SpecificitySelectors ++ gen03Ext),
  ("04-css-math-units", 84, gen04CssMathUnits ++ gen04Ext),
  ("05-flexbox", 108, gen05Flexbox ++ gen05Ext),
  ("06-grid", 108, gen06Grid ++ gen06Ext),
  ("07-box-aspect", 72, gen07BoxAspect ++ gen07Ext),
  ("08-position-zindex", 72, gen08PositionZIndex ++ gen08Ext),
  ("09-typography-ahem", 66, gen09TypographyAhem ++ gen09Ext),
  ("10-pseudo-visuals", 72, gen10PseudoVisuals ++ gen10Ext),
  ("11-media-responsive", 40, gen11MediaResponsive ++ gen11Ext),
  ("12-controls-reftests", 56, gen12ControlsReftests ++ gen12ControlsExt ++ gen12ReftestExt),
  ("13-visibility-display", 40, gen13VisibilityDisplay),
  ("14-keyframes-fill", 40, gen14KeyframesFill),
  ("15-svg-viewbox", 40, gen15SvgViewBox),
  ("16-nested-scroll", 40, gen16NestedScroll)
]

def requiredCaseCount : Nat := 1024
def requiredBoxCount : Nat := 3400
def requiredReftestPairs : Nat := 40
def v1CaseCount : Nat := 556

def parseOutDir : List String → String
  | "--out-dir" :: dir :: _ => dir
  | _ :: rest => parseOutDir rest
  | [] => "examples/css-conformance-gallery/oracle"

def main (args : List String) : IO UInt32 := do
  let outDir := System.FilePath.mk (parseOutDir args)
  let sheetsDir := outDir / "sheets"
  IO.FS.createDirAll sheetsDir

  let mut allCases : List CaseSpec := []
  let mut catSummaries : List String := []

  for (catName, minReq, cases) in allCategories do
    if cases.length < minReq then
      IO.eprintln s!"ERROR: {catName} has {cases.length} cases (< {minReq})"
      return 1
    let catDir := sheetsDir / catName
    IO.FS.createDirAll catDir

    let mut catCssParts : List String := [s!"/* Category sheet: {catName} ({cases.length} cases) */\n"]
    for c in cases do
      let perCasePath := outDir / c.cssFile
      IO.FS.writeFile perCasePath (s!"/* {c.id}: {c.description} */\n" ++ c.css)
      catCssParts := catCssParts ++ [s!"\n/* ---- {c.id}: {c.description} ---- */\n" ++ c.css]

    IO.FS.writeFile (sheetsDir / s!"{catName}.css") (String.join catCssParts)
    allCases := allCases ++ cases
    let catBoxes := (cases.map fun c => nodeCount c.root).foldl (· + ·) 0
    let catPairs := (cases.map fun c => c.reftestPairs.length).foldl (· + ·) 0
    catSummaries := catSummaries ++ [
      s!"    \{\"id\": {jStr catName}, \"minRequired\": {minReq}, \"count\": {cases.length}, \"boxCount\": {catBoxes}, \"reftestPairCount\": {catPairs}}"
    ]

  let total := allCases.length
  let boxTotal := (allCases.map fun c => nodeCount c.root).foldl (· + ·) 0
  let pairTotal := (allCases.map fun c => c.reftestPairs.length).foldl (· + ·) 0
  let ids := allCases.map (·.id)
  if ids.eraseDups.length != ids.length then
    IO.eprintln "ERROR: duplicate case ids"
    return 1
  if total < requiredCaseCount then
    IO.eprintln s!"ERROR: total cases {total} < {requiredCaseCount}"
    return 1
  if boxTotal < requiredBoxCount then
    IO.eprintln s!"ERROR: total measured boxes {boxTotal} < {requiredBoxCount}"
    return 1
  if pairTotal != requiredReftestPairs then
    IO.eprintln s!"ERROR: reftest pairs {pairTotal} != {requiredReftestPairs}"
    return 1

  let jsonDoc :=
    "{\n" ++
    "  \"schema\": \"lakeport-css-conformance-suite/1\",\n" ++
    s!"  \"caseCount\": {total},\n" ++
    s!"  \"boxCount\": {boxTotal},\n" ++
    s!"  \"reftestPairCount\": {pairTotal},\n" ++
    s!"  \"v1CaseCount\": {v1CaseCount},\n" ++
    "  \"categories\": [\n" ++
    ",\n".intercalate catSummaries ++ "\n" ++
    "  ],\n" ++
    "  \"cases\": [\n" ++
    ",\n".intercalate (allCases.map caseToJson) ++ "\n" ++
    "  ]\n" ++
    "}\n"

  let casesPath := outDir / "cases.json"
  IO.FS.writeFile casesPath jsonDoc
  IO.println s!"Generated {total} CSS conformance cases ({boxTotal} boxes, {pairTotal} reftest pairs) across {allCategories.length} categories -> {casesPath}"
  return 0
