import_css RouterCss from "./Router.css"
/-!
# `LakeportRouter.UI` — platform-agnostic navigation primitives

Styled TSX components backed exclusively by `Router.css` local class tokens (zero global utility
dependencies, so any application stylesheet works unmodified on Web and Native Android).
-/
namespace LakeportRouter
open LakeportStyle

/-- One entry in `NavTabs` or `DrawerShell`. -/
structure TabItem (E : Type) where
  key : Nat
  label : String
  badge : Option String := none
  active : Bool
  onPress : E

/-- Root router wrapper with typed URL and document/window title reflection. Back affordances belong to the application. -/
def RouterShell {E F : Type} (url : String) (canBack : Bool := false)
    (title : Option String := none)
    (children : LakeportStyle.Slots E F := ⟨[]⟩) : LakeportStyle.StyledView E F :=
  LakeportStyle.element { className := ToClassList.toClassList RouterCss.shell }
    { content := .container .div, router := some { url, canGoBack := canBack, title } } children.slots

/-- Semantic navigation link emitting a real `<a href>` element with typed target/rel and optional SPA route interception. -/
def NavLink {E F : Type} (href : String) (onNavigate : Option E := none)
    (target : ViewApi.LinkTarget := .self) (rel : Option String := none)
    (active : Bool := false) (enabled : Bool := true)
    (attrs : LakeportStyle.Attrs := {})
    (children : LakeportStyle.Slots E F := ⟨[]⟩) : LakeportStyle.StyledView E F :=
  let bindings : ViewApi.ElementBindings E := match onNavigate with
    | some ev => .ofList [⟨.click, ev⟩]
    | none => .ofList []
  let linkAttrs : LakeportStyle.Attrs :=
    { attrs with
      a11y := ViewApi.A11yProps.merge attrs.a11y
        { ariaCurrent := if active then some .page else none } }
  LakeportStyle.link linkAttrs { href, target, rel } children.slots bindings "" enabled

/-- Keyed segmented tab bar for root routes. -/
def NavTabs {E F : Type} (tabs : List (TabItem E)) : LakeportStyle.StyledView E F :=
  <nav class={RouterCss.tabBar}>
    {tabs.map fun t =>
      <button key={t.key} class={RouterCss.tabBtn} data-active={t.active} onClick={t.onPress}>
        {match t.badge with | some b => t.label ++ " · " ++ b | none => t.label}
      </button>}
  </nav>

/-- Header bar for pushed stack screens with an optional back button and subtitle. -/
def StackHeader {E F : Type} (title : String) (subtitle : String := "") (canPop : Bool := false)
    (backLabel : String := "← Back") (onBack : E) : LakeportStyle.StyledView E F :=
  <header class={RouterCss.stackHeader}>
    {showIf canPop
      <button class={RouterCss.backBtn} onClick={onBack}>{backLabel}</button>}
    <div class={RouterCss.stackTitleBlock}>
      <h2 class={RouterCss.stackTitle}>{title}</h2>
      {showIf (subtitle != "")
        <p class={RouterCss.stackSubtitle}>{subtitle}</p>}
    </div>
  </header>

/-- Adaptive sheet: bottom sheet with grabber pill below `768px`, right `400px` panel at `>= 768px`. -/
def ResponsiveSheet {E F : Type} (title : String) (kicker : String := "") (tone : String := "neutral")
    (onClose : E) (footer : Option (LakeportStyle.StyledView E F) := none)
    (children : LakeportStyle.Slots E F := ⟨[]⟩) : LakeportStyle.StyledView E F :=
  <div class={RouterCss.sheetLayer} onKeyDown={onClose}>
    <button class={RouterCss.backdrop} onClick={onClose}>Close</button>
    <aside class={RouterCss.sheet} data-tone={tone}>
      <header class={RouterCss.sheetHead}>
        <div class={RouterCss.sheetHeadText}>
          {showIf (kicker != "")
            <span class={RouterCss.sheetKicker}>{kicker}</span>}
          <h2 class={RouterCss.sheetTitle}>{title}</h2>
        </div>
        <button class={RouterCss.closeBtn} onClick={onClose}>Close</button>
      </header>
      <div class={RouterCss.sheetBody}>
        {children}
      </div>
      {footer.map fun f => <footer class={RouterCss.sheetFoot}>{f}</footer>}
    </aside>
  </div>

/-- Slide-over left navigation drawer (`300px` panel + Escape-enabled backdrop). -/
def DrawerShell {E F : Type} (title : String) (subtitle : String := "") (onClose : E)
    (items : List (TabItem E)) (footerNote : String := "") : LakeportStyle.StyledView E F :=
  <div class={RouterCss.drawerLayer} onKeyDown={onClose}>
    <button class={RouterCss.backdrop} onClick={onClose}>Close</button>
    <aside class={RouterCss.drawer}>
      <header class={RouterCss.drawerHead}>
        <div class={RouterCss.drawerBrand}>
          <h2 class={RouterCss.drawerTitle}>{title}</h2>
          {showIf (subtitle != "")
            <p class={RouterCss.drawerSubtitle}>{subtitle}</p>}
        </div>
        <button class={RouterCss.closeBtn} onClick={onClose}>Close</button>
      </header>
      <nav class={RouterCss.drawerNav}>
        {items.map fun item =>
          <button key={item.key} class={RouterCss.drawerItem} data-active={item.active} onClick={item.onPress}>
            {match item.badge with | some b => item.label ++ " · " ++ b | none => item.label}
          </button>}
      </nav>
      {showIf (footerNote != "")
        <footer class={RouterCss.drawerFoot}>
          <p class={RouterCss.drawerFootNote}>{footerNote}</p>
        </footer>}
    </aside>
  </div>

end LakeportRouter
