import LakeportShadcn.Cn
import LakeportPrimitives.Compat

/-!
# `LakeportShadcn.Button` — `Button` and `Badge` Components

Faithful shadcn/ui v4 `Button` (6 variants × 4 sizes) and `Badge` (4 variants) powered by `cva`.
-/

namespace LakeportShadcn

open LakeportStyle ViewApi LakeportPrimitives

/-! ## Button -/

inductive ButtonVariant where
  | default
  | destructive
  | outline
  | secondary
  | ghost
  | link
  deriving Repr, DecidableEq, Inhabited

def ButtonVariant.toString : ButtonVariant → String
  | .default => "default"
  | .destructive => "destructive"
  | .outline => "outline"
  | .secondary => "secondary"
  | .ghost => "ghost"
  | .link => "link"

inductive ButtonSize where
  | default
  | sm
  | lg
  | icon
  deriving Repr, DecidableEq, Inhabited

def ButtonSize.toString : ButtonSize → String
  | .default => "default"
  | .sm => "sm"
  | .lg => "lg"
  | .icon => "icon"

def buttonVariantsConfig : VariantConfig where
  base := "inline-flex items-center justify-center gap-2 whitespace-nowrap rounded-md text-sm font-medium transition-all disabled:pointer-events-none disabled:opacity-50 outline-none focus-visible:border-ring focus-visible:ring-ring/50 focus-visible:ring-[3px] cursor-pointer"
  variants := [
    { name := "variant"
      options := [
        ("default", "bg-primary text-primary-foreground shadow-xs hover:bg-primary/90"),
        ("destructive", "bg-destructive text-destructive-foreground shadow-xs hover:bg-destructive/90 focus-visible:ring-destructive/20"),
        ("outline", "border border-border bg-background shadow-xs hover:bg-accent hover:text-accent-foreground"),
        ("secondary", "bg-secondary text-secondary-foreground shadow-xs hover:bg-secondary/80"),
        ("ghost", "hover:bg-accent hover:text-accent-foreground"),
        ("link", "text-primary underline-offset-4 hover:underline")
      ] },
    { name := "size"
      options := [
        ("default", "h-9 px-4 py-2"),
        ("sm", "h-8 rounded-md gap-1.5 px-3 text-xs"),
        ("lg", "h-10 rounded-md px-6"),
        ("icon", "size-9")
      ] }
  ]
  defaultVariants := [("variant", "default"), ("size", "default")]

def buttonClasses (variant : ButtonVariant := .default) (size : ButtonSize := .default)
    (extraClass : String := "") : ClassList :=
  cva buttonVariantsConfig [("variant", variant.toString), ("size", size.toString)] extraClass

/-- shadcn/ui `Button` component with slot children. -/
def Button {E F : Type} (onClick : E) (variant : ButtonVariant := .default)
    (size : ButtonSize := .default) (disabled : Bool := false) (className : String := "")
    (label : String := "") (attrs : Attrs := {})
    (children : List (List (Child E F))) : StyledView E F :=
  let cls := cnList (buttonClasses variant size className) [attrs.className.render]
  buttonEl { attrs with className := cls }
    { label := if label.isEmpty then none else some label
      disabled := some disabled }
    [⟨.click, onClick⟩] (!disabled) children

/-- Ergonomic text-label `Button` shorthand. -/
def ButtonText {E F : Type} (text : String) (onClick : E) (variant : ButtonVariant := .default)
    (size : ButtonSize := .default) (disabled : Bool := false) (className : String := "")
    (attrs : Attrs := {}) : StyledView E F :=
  Button onClick variant size disabled className "" attrs [textChild text]

/-! ## Badge -/

inductive BadgeVariant where
  | default
  | secondary
  | destructive
  | outline
  deriving Repr, DecidableEq, Inhabited

def BadgeVariant.toString : BadgeVariant → String
  | .default => "default"
  | .secondary => "secondary"
  | .destructive => "destructive"
  | .outline => "outline"

def badgeVariantsConfig : VariantConfig where
  base := "inline-flex items-center justify-center rounded-md border px-2 py-0.5 text-xs font-medium w-fit whitespace-nowrap shrink-0 gap-1 transition-colors"
  variants := [
    { name := "variant"
      options := [
        ("default", "border-transparent bg-primary text-primary-foreground"),
        ("secondary", "border-transparent bg-secondary text-secondary-foreground"),
        ("destructive", "border-transparent bg-destructive text-destructive-foreground"),
        ("outline", "border-border text-foreground")
      ] }
  ]
  defaultVariants := [("variant", "default")]

def badgeClasses (variant : BadgeVariant := .default) (extraClass : String := "") : ClassList :=
  cva badgeVariantsConfig [("variant", variant.toString)] extraClass

/-- shadcn/ui `Badge` component. -/
def Badge {E F : Type} (text : String) (variant : BadgeVariant := .default)
    (className : String := "") (attrs : Attrs := {}) : StyledView E F :=
  let cls := cnList (badgeClasses variant className) [attrs.className.render]
  containerEl .span { attrs with className := cls } {} [] true [textChild text]

end LakeportShadcn
