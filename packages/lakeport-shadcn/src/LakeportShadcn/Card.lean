import LakeportShadcn.Cn
import LakeportPrimitives.Display

/-!
# `LakeportShadcn.Card` — `Card`, `Alert`, `Separator`, and `Skeleton` Components

Faithful shadcn/ui v4 structural & surface components:
- `Card`, `CardHeader`, `CardTitle`, `CardDescription`, `CardAction`, `CardContent`, `CardFooter`
- `Alert` (`default | destructive`), `AlertTitle`, `AlertDescription`
- `Separator` (wraps `LakeportPrimitives.Separator`, emitting semantic `<hr>`)
- `Skeleton` (animated loading placeholder)
-/

namespace LakeportShadcn

open LakeportStyle ViewApi LakeportPrimitives

/-! ## Card -/

def Card {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .div
    (withCn ["bg-card text-card-foreground flex flex-col gap-6 rounded-xl border border-border py-6 shadow-sm", className] attrs)
    {} [] true children

def CardHeader {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .div
    (withCn ["flex flex-col gap-1.5 px-6", className] attrs)
    {} [] true children

def CardTitle {E F : Type} (text : String) (className : String := "") (attrs : Attrs := {}) :
    StyledView E F :=
  containerEl .h3
    (withCn ["leading-none font-semibold tracking-tight text-card-foreground", className] attrs)
    {} [] true [textChild text]

def CardDescription {E F : Type} (text : String) (className : String := "") (attrs : Attrs := {}) :
    StyledView E F :=
  containerEl .p
    (withCn ["text-muted-foreground text-sm", className] attrs)
    {} [] true [textChild text]

def CardAction {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .div
    (withCn ["self-end justify-self-end", className] attrs)
    {} [] true children

def CardContent {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .div
    (withCn ["px-6", className] attrs)
    {} [] true children

def CardFooter {E F : Type} (className : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  containerEl .div
    (withCn ["flex items-center px-6", className] attrs)
    {} [] true children

/-! ## Alert -/

inductive AlertVariant where
  | default
  | destructive
  deriving Repr, DecidableEq, Inhabited

def AlertVariant.toString : AlertVariant → String
  | .default => "default"
  | .destructive => "destructive"

def alertVariantsConfig : VariantConfig where
  base := "relative w-full rounded-lg border px-4 py-3 text-sm flex flex-col gap-1"
  variants := [
    { name := "variant"
      options := [
        ("default", "bg-card text-card-foreground border-border"),
        ("destructive", "border-destructive/50 bg-destructive/10 text-destructive")
      ] }
  ]
  defaultVariants := [("variant", "default")]

def Alert {E F : Type} (variant : AlertVariant := .default) (className : String := "")
    (attrs : Attrs := {}) (children : List (List (Child E F))) : StyledView E F :=
  let cls := cnList (cva alertVariantsConfig [("variant", variant.toString)] className) [attrs.className.render]
  containerEl .div { attrs with className := cls } { role := some .alert } [] true children

def AlertTitle {E F : Type} (text : String) (className : String := "") (attrs : Attrs := {}) :
    StyledView E F :=
  containerEl .h3
    (withCn ["font-medium leading-none tracking-tight", className] attrs)
    {} [] true [textChild text]

def AlertDescription {E F : Type} (text : String) (className : String := "") (attrs : Attrs := {}) :
    StyledView E F :=
  containerEl .p
    (withCn ["text-sm text-muted-foreground leading-relaxed", className] attrs)
    {} [] true [textChild text]

/-! ## Separator -/

def Separator {E F : Type} (orientation : Orientation := .horizontal) (decorative : Bool := true)
    (className : String := "") (attrs : Attrs := {}) : StyledView E F :=
  let orientCls := match orientation with
    | .horizontal => "h-px w-full border-0"
    | .vertical => "h-full w-px border-0"
  LakeportPrimitives.Separator.root orientation decorative
    (withCn ["bg-border shrink-0", orientCls, className] attrs)

/-! ## Skeleton -/

def Skeleton {E F : Type} (className : String := "h-4 w-full") (attrs : Attrs := {}) :
    StyledView E F :=
  containerEl .div
    (withCn ["bg-accent animate-pulse rounded-md", className] attrs)
    { hidden := some true } [] true []

end LakeportShadcn
