import LakeportStyle.StyledView
import LakeportPrimitives.Compat

/-!
# `LakeportShadcn.Cn` — Tailwind-Aware `cn` & `cva` Class Variance Authority in Lean 4

Provides shadcn/ui's `cn` and `cva` ergonomics natively in Lean 4:
- `tailwindMerge`: splits utility tokens, tracks variant modifier prefixes (e.g. `hover:`, `dark:`,
  `data-[state=open]:`), and resolves conflicting utilities in the same Tailwind group (last wins)
  while preserving non-conflicting utilities (e.g., `text-sm` and `text-muted-foreground` coexist).
- `cn`: merges arbitrary lists of class strings/lists into a clean `LakeportStyle.ClassList`.
- `cva` / `VariantConfig` / `VariantProps`: type-safe multi-axis variant class composition with
  compound variants and default variants.
-/

namespace LakeportShadcn

open LakeportStyle

/-! ## Tailwind Conflict-Group Classifier -/

/-- Split a Tailwind token into `(variantPrefix, baseUtility)` respecting bracket expressions.
    E.g., `"dark:hover:bg-primary"` → `("dark:hover:", "bg-primary")`,
    `"data-[state=open]:bg-accent"` → `("data-[state=open]:", "bg-accent")`. -/
def splitVariants (tok : String) : String × String :=
  let cs := tok.toList.toArray
  let n := cs.size
  let rec scan (i : Nat) (depth : Nat) (lastColon : Option Nat) : Option Nat :=
    if h : i < cs.size then
      let c := cs[i]
      let nextDepth :=
        if c == '[' then depth + 1
        else if c == ']' && depth > 0 then depth - 1
        else depth
      let nextColon := if c == ':' && depth == 0 then some i else lastColon
      scan (i + 1) nextDepth nextColon
    else
      lastColon
  termination_by cs.size - i
  match scan 0 0 none with
  | some idx =>
    let pfx := String.ofList (cs.extract 0 (idx + 1)).toList
    let base := String.ofList (cs.extract (idx + 1) n).toList
    (pfx, base)
  | none => ("", tok)

private def isTextSize (u : String) : Bool :=
  u == "text-xs" || u == "text-sm" || u == "text-base" || u == "text-lg" ||
  u == "text-xl" || u == "text-2xl" || u == "text-3xl" || u == "text-4xl" ||
  u == "text-5xl" || u == "text-6xl" || u == "text-7xl" || u == "text-8xl" || u == "text-9xl"

private def isTextAlign (u : String) : Bool :=
  u == "text-left" || u == "text-center" || u == "text-right" || u == "text-justify" ||
  u == "text-start" || u == "text-end"

private def isFontWeight (u : String) : Bool :=
  u == "font-thin" || u == "font-extralight" || u == "font-light" || u == "font-normal" ||
  u == "font-medium" || u == "font-semibold" || u == "font-bold" || u == "font-extrabold" ||
  u == "font-black"

private def isDisplay (u : String) : Bool :=
  u == "block" || u == "inline-block" || u == "inline" || u == "flex" ||
  u == "inline-flex" || u == "grid" || u == "inline-grid" || u == "hidden" || u == "contents"

private def isPosition (u : String) : Bool :=
  u == "static" || u == "fixed" || u == "absolute" || u == "relative" || u == "sticky"

private def isBorderWidth (u : String) : Bool :=
  u == "border" || u == "border-0" || u == "border-2" || u == "border-4" || u == "border-8"

private def isShadowSize (u : String) : Bool :=
  u == "shadow" || u == "shadow-2xs" || u == "shadow-xs" || u == "shadow-sm" ||
  u == "shadow-md" || u == "shadow-lg" || u == "shadow-xl" || u == "shadow-2xl" || u == "shadow-none"

/-- Return the Tailwind conflict group key for a utility token, if any.
    Tokens with the same `(variantPrefix, groupKey)` conflict and the later token wins. -/
def conflictGroup? (tok : String) : Option String :=
  let (pfx, raw) := splitVariants tok
  let u := if raw.startsWith "!" then (raw.drop 1).toString else raw
  let grp : Option String :=
    if isDisplay u then some "display"
    else if isPosition u then some "position"
    else if isTextSize u then some "text-size"
    else if isTextAlign u then some "text-align"
    else if u.startsWith "text-" then some "text-color"
    else if isFontWeight u then some "font-weight"
    else if isBorderWidth u then some "border-w"
    else if u.startsWith "border-t-" then some "border-t"
    else if u.startsWith "border-b-" then some "border-b"
    else if u.startsWith "border-l-" then some "border-l"
    else if u.startsWith "border-r-" then some "border-r"
    else if u.startsWith "border-" then some "border-color"
    else if u.startsWith "bg-linear-" || u.startsWith "bg-gradient-" then some "bg-image"
    else if u.startsWith "bg-" then some "bg-color"
    else if u == "rounded" || u.startsWith "rounded-" then some "rounded"
    else if u.startsWith "p-" then some "p"
    else if u.startsWith "px-" then some "px"
    else if u.startsWith "py-" then some "py"
    else if u.startsWith "pt-" then some "pt"
    else if u.startsWith "pr-" then some "pr"
    else if u.startsWith "pb-" then some "pb"
    else if u.startsWith "pl-" then some "pl"
    else if u.startsWith "m-" then some "m"
    else if u.startsWith "mx-" then some "mx"
    else if u.startsWith "my-" then some "my"
    else if u.startsWith "mt-" then some "mt"
    else if u.startsWith "mr-" then some "mr"
    else if u.startsWith "mb-" then some "mb"
    else if u.startsWith "ml-" then some "ml"
    else if u.startsWith "w-" then some "w"
    else if u.startsWith "min-w-" then some "min-w"
    else if u.startsWith "max-w-" then some "max-w"
    else if u.startsWith "h-" then some "h"
    else if u.startsWith "min-h-" then some "min-h"
    else if u.startsWith "max-h-" then some "max-h"
    else if u.startsWith "size-" then some "size"
    else if u.startsWith "gap-x-" then some "gap-x"
    else if u.startsWith "gap-y-" then some "gap-y"
    else if u.startsWith "gap-" then some "gap"
    else if u.startsWith "justify-" then some "justify"
    else if u.startsWith "items-" then some "items"
    else if u.startsWith "z-" then some "z"
    else if u.startsWith "opacity-" then some "opacity"
    else if isShadowSize u then some "shadow"
    else if u.startsWith "cursor-" then some "cursor"
    else if u.startsWith "overflow-" then some "overflow"
    else none
  grp.map fun g => pfx ++ g

/-- Split a whitespace-delimited class string into non-empty tokens. -/
def tokenize (s : String) : List String :=
  (s.splitOn " ").foldr (fun part acc =>
    let trimmed := part.trimAscii.toString
    if trimmed.isEmpty then acc else trimmed :: acc) []

/-- Merge Tailwind class tokens with conflict resolution (last token per conflict group wins,
    exact duplicate tokens are deduplicated, preserving final order). -/
def tailwindMergeTokens (tokens : List String) : List String :=
  let rec go (revTokens : List String) (seenGroups : List String) (seenExact : List String)
      (acc : List String) : List String :=
    match revTokens with
    | [] => acc
    | tok :: rest =>
      if seenExact.contains tok then
        go rest seenGroups seenExact acc
      else
        match conflictGroup? tok with
        | some grp =>
          if seenGroups.contains grp then
            go rest seenGroups seenExact acc
          else
            go rest (grp :: seenGroups) (tok :: seenExact) (tok :: acc)
        | none =>
          go rest seenGroups (tok :: seenExact) (tok :: acc)
  go tokens.reverse [] [] []

/-- Merge raw class strings with Tailwind conflict resolution into a `LakeportStyle.ClassList`. -/
def cn (parts : List String) : ClassList :=
  ⟨tailwindMergeTokens (parts.flatMap tokenize)⟩

/-- Merge an existing `ClassList` with additional raw class strings. -/
def cnList (base : ClassList) (extra : List String) : ClassList :=
  ⟨tailwindMergeTokens (base.tokens ++ extra.flatMap tokenize)⟩

/-- Conditional class string helper for `cn [...]`. -/
def clsWhen (cond : Bool) (cls : String) : String :=
  if cond then cls else ""

/-- Merge class string into an `Attrs` record using `cn` conflict resolution. -/
def withCn (baseClasses : List String) (attrs : Attrs := {}) : Attrs :=
  { attrs with className := ⟨tailwindMergeTokens (baseClasses.flatMap tokenize ++ attrs.className.tokens)⟩ }

/-! ## `cva` — Class Variance Authority -/

/-- A single variant axis mapping variant names to class strings. -/
structure VariantAxis where
  name : String
  options : List (String × String)
  deriving Repr, DecidableEq, Inhabited

/-- A compound variant applying extra classes when every `(axis, value)` pair matches. -/
structure CompoundVariant where
  conditions : List (String × String)
  className : String
  deriving Repr, DecidableEq, Inhabited

/-- Configuration for a `cva` component style definition. -/
structure VariantConfig where
  base : String := ""
  variants : List VariantAxis := []
  compoundVariants : List CompoundVariant := []
  defaultVariants : List (String × String) := []
  deriving Repr, DecidableEq, Inhabited

/-- Concrete variant selections passed by a caller (analogous to `VariantProps<typeof ...>`). -/
abbrev VariantProps := List (String × String)

namespace VariantConfig

private def resolveAxisValue (cfg : VariantConfig) (props : VariantProps) (axis : String) :
    Option String :=
  (props.lookup axis).orElse fun _ => cfg.defaultVariants.lookup axis

/-- Resolve a `VariantConfig` + caller `VariantProps` + optional extra class string via `cn`. -/
def resolve (cfg : VariantConfig) (props : VariantProps := []) (extra : String := "") : ClassList :=
  let variantClasses := cfg.variants.filterMap fun axis =>
    match cfg.resolveAxisValue props axis.name with
    | some chosen => axis.options.lookup chosen
    | none => none
  let compoundClasses := cfg.compoundVariants.filterMap fun cv =>
    let matched := cv.conditions.all fun (axis, expected) =>
      cfg.resolveAxisValue props axis == some expected
    if matched then some cv.className else none
  cn ([cfg.base] ++ variantClasses ++ compoundClasses ++ [extra])

end VariantConfig

/-- Shorthand `cva` builder evaluating a `VariantConfig`. -/
def cva (cfg : VariantConfig) (props : VariantProps := []) (extra : String := "") : ClassList :=
  cfg.resolve props extra

end LakeportShadcn
