import LakeportStyle.StyledView
import LakeportEffects.Plugin
import LakeportVirtual.Json
/-!
# `LakeportVirtual.Chrome` — System Chrome, Safe-Area Insets, Menu Bar & System Preferences

Provides typed, cross-platform system chrome controls:
* `StatusBarConfig`: status bar style (`.default`, `.lightContent`, `.darkContent`) & visibility
* `SafeAreaInsets` + `useSafeAreaInsets` + `safeAreaStyleVars`: propagates physical safe-area
  insets and CSS `env(safe-area-inset-top/right/bottom/left)` into views
* `WindowTitlebarConfig`: desktop window titlebar (title, subtitle, transparent, hidden-inset)
* `NativeMenuBar`: typed desktop menu bar hierarchy lowered to macOS `NSMenu`, Linux GTK `GMenu`,
  Windows `HMENU`, and Web keyboard-accessible fallback bar
* `SystemPreferences` + `useSystemTheme` + `useReducedMotion`: reactive system theme,
  reduced-motion accessibility flag, high-contrast mode, and display refresh rate
-/
namespace LakeportVirtual

/-- Mobile status bar foreground style. -/
inductive StatusBarStyle where
  | default
  | lightContent
  | darkContent
  deriving Repr, DecidableEq, Inhabited

def StatusBarStyle.asString : StatusBarStyle → String
  | .default => "default"
  | .lightContent => "light-content"
  | .darkContent => "dark-content"

structure StatusBarConfig where
  style    : StatusBarStyle := .default
  hidden   : Bool := false
  animated : Bool := true
  deriving Repr, DecidableEq, Inhabited

/-- Logical pixel safe-area insets (notch, Dynamic Island, status bar, home indicator, nav bar). -/
structure SafeAreaInsets where
  top    : Nat := 0
  right  : Nat := 0
  bottom : Nat := 0
  left   : Nat := 0
  deriving Repr, DecidableEq, Inhabited

namespace SafeAreaInsets

def zero : SafeAreaInsets := {}

/-- Typical modern iOS portrait insets (Dynamic Island + home indicator). -/
def iosPortrait : SafeAreaInsets := ⟨59, 0, 34, 0⟩

/-- Typical Android edge-to-edge gesture-nav insets. -/
def androidEdgeToEdge : SafeAreaInsets := ⟨28, 0, 24, 0⟩

/-- Emit CSS custom properties propagating both explicit Lean insets and `env(safe-area-inset-*)`. -/
def toStyleVars (s : SafeAreaInsets) : List (String × String) :=
  [ ("--safe-area-inset-top",    if s.top > 0    then s!"{s.top}px"    else "env(safe-area-inset-top, 0px)"),
    ("--safe-area-inset-right",  if s.right > 0  then s!"{s.right}px"  else "env(safe-area-inset-right, 0px)"),
    ("--safe-area-inset-bottom", if s.bottom > 0 then s!"{s.bottom}px" else "env(safe-area-inset-bottom, 0px)"),
    ("--safe-area-inset-left",   if s.left > 0   then s!"{s.left}px"   else "env(safe-area-inset-left, 0px)") ]

end SafeAreaInsets

/-- Desktop window titlebar appearance configuration. -/
structure WindowTitlebarConfig where
  title       : String := "Lakeport App"
  subtitle    : Option String := none
  transparent : Bool := false
  hiddenInset : Bool := false
  deriving Repr, DecidableEq, Inhabited

/-- Declarative native desktop menu item (macOS `NSMenuItem`, Linux `GMenu`, Windows `HMENU`). -/
structure NativeMenuItem where
  id          : String
  label       : String
  accelerator : Option String := none
  enabled     : Bool := true
  checked     : Bool := false
  isSeparator : Bool := false
  deriving Repr, DecidableEq, Inhabited

/-- One top-level menu column (e.g., File, Edit, View, Window). -/
structure NativeMenu where
  title : String
  items : List NativeMenuItem
  deriving Repr, DecidableEq, Inhabited

/-- Complete desktop native menu bar definition. -/
structure NativeMenuBar where
  menus : List NativeMenu
  deriving Repr, DecidableEq, Inhabited

namespace NativeMenuBar

/-- Compact portable serialization consumed by GTK `GMenu`, macOS `NSMenu`, and Win32 `HMENU` drivers. -/
def encodeCompact (bar : NativeMenuBar) : String :=
  let encodeMenu (m : NativeMenu) : String :=
    let labels := m.items.filterMap fun it => if it.isSeparator then none else some it.label
    m.title ++ ":" ++ ",".intercalate labels
  "|".intercalate (bar.menus.map encodeMenu)

end NativeMenuBar

/-- System color scheme preference. -/
inductive ColorScheme where
  | light
  | dark
  deriving Repr, DecidableEq, Inhabited

def ColorScheme.asString : ColorScheme → String
  | .light => "light"
  | .dark => "dark"

/-- Snapshot of platform system chrome & accessibility preferences. -/
structure SystemPreferences where
  colorScheme    : ColorScheme := .dark
  reducedMotion  : Bool := false
  highContrast   : Bool := false
  displayRefreshHz : Nat := 120
  safeArea       : SafeAreaInsets := .zero
  statusBar      : StatusBarConfig := {}
  titlebar       : WindowTitlebarConfig := {}
  deriving Repr, DecidableEq, Inhabited

/-- Idiomatic hook-style accessor for safe-area insets from `SystemPreferences`. -/
def useSafeAreaInsets (prefs : SystemPreferences) : SafeAreaInsets :=
  prefs.safeArea

/-- Idiomatic hook-style accessor for system color scheme. -/
def useSystemTheme (prefs : SystemPreferences) : ColorScheme :=
  prefs.colorScheme

/-- Idiomatic hook-style accessor for system reduced-motion preference. -/
def useReducedMotion (prefs : SystemPreferences) : Bool :=
  prefs.reducedMotion

/-- Wrap a root view with safe-area CSS variables and theme/reduced-motion data attributes. -/
def withSystemChrome {E F : Type}
    (prefs : SystemPreferences)
    (rootClass : LakeportStyle.ClassList)
    (children : List (List (LakeportStyle.Child E F))) : LakeportStyle.StyledView E F :=
  LakeportStyle.el .div {
    className := rootClass,
    styleVars := prefs.safeArea.toStyleVars,
    dataAttrs := [
      ("theme", prefs.colorScheme.asString),
      ("reduced-motion", if prefs.reducedMotion then "true" else "false"),
      ("status-bar-style", prefs.statusBar.style.asString),
      ("status-bar-hidden", if prefs.statusBar.hidden then "true" else "false"),
      ("refresh-hz", toString prefs.displayRefreshHz)
    ]
  } children

theorem useSafeAreaInsets_exact (prefs : SystemPreferences) :
    useSafeAreaInsets prefs = prefs.safeArea := rfl

theorem useReducedMotion_exact (prefs : SystemPreferences) :
    useReducedMotion prefs = prefs.reducedMotion := rfl

/-! ## `LakeportEffects.Plugin` Typed Descriptors (`dev.lakeport.chrome`) -/

def chromePluginId : String := "dev.lakeport.chrome"

def StatusBarStyle.fromString? : String → Option StatusBarStyle
  | "default" => some .default
  | "light-content" => some .lightContent
  | "dark-content" => some .darkContent
  | _ => none

def ColorScheme.fromString? : String → Option ColorScheme
  | "light" => some .light
  | "dark" => some .dark
  | _ => none

def StatusBarConfig.toJsonString (cfg : StatusBarConfig) : String :=
  "{\"style\":" ++ Json.quoteString cfg.style.asString ++
  ",\"hidden\":" ++ (if cfg.hidden then "true" else "false") ++
  ",\"animated\":" ++ (if cfg.animated then "true" else "false") ++ "}"

/-- Safely encode `WindowTitlebarConfig` to RFC 8259 JSON with full string escaping. -/
def WindowTitlebarConfig.toJsonString (cfg : WindowTitlebarConfig) : String :=
  let subField := match cfg.subtitle with
    | some s => ",\"subtitle\":" ++ Json.quoteString s
    | none => ""
  "{\"title\":" ++ Json.quoteString cfg.title ++ subField ++
  ",\"transparent\":" ++ (if cfg.transparent then "true" else "false") ++
  ",\"hiddenInset\":" ++ (if cfg.hiddenInset then "true" else "false") ++ "}"

/-- Safely encode a `NativeMenuItem` to RFC 8259 JSON with full string escaping. -/
def NativeMenuItem.toJsonString (it : NativeMenuItem) : String :=
  let accelField := match it.accelerator with
    | some a => ",\"accelerator\":" ++ Json.quoteString a
    | none => ""
  "{\"id\":" ++ Json.quoteString it.id ++
  ",\"label\":" ++ Json.quoteString it.label ++ accelField ++
  ",\"enabled\":" ++ (if it.enabled then "true" else "false") ++
  ",\"checked\":" ++ (if it.checked then "true" else "false") ++
  ",\"isSeparator\":" ++ (if it.isSeparator then "true" else "false") ++ "}"

/-- Safely encode a `NativeMenu` to RFC 8259 JSON with full string escaping. -/
def NativeMenu.toJsonString (m : NativeMenu) : String :=
  "{\"title\":" ++ Json.quoteString m.title ++
  ",\"items\":[" ++ ",".intercalate (m.items.map NativeMenuItem.toJsonString) ++ "]}"

/-- Safely encode a `NativeMenuBar` to RFC 8259 JSON with full string escaping. -/
def NativeMenuBar.toJsonString (bar : NativeMenuBar) : String :=
  "{\"menus\":[" ++ ",".intercalate (bar.menus.map NativeMenu.toJsonString) ++ "]}"

/-- Strictly parse an acknowledgement JSON response (`{"applied": bool}` or `{"ok": bool}`).
    Returns `none` on malformed JSON, non-object payloads, or missing boolean acknowledgement. -/
def decodeChromeAck (raw : String) : Option Bool :=
  match Json.parse raw with
  | some v@(.obj _) =>
    match v.getBool? "applied" with
    | some b => some b
    | none => v.getBool? "ok"
  | _ => none

/-- Strictly parse `SafeAreaInsets` from a JSON object (missing fields default to 0, non-Nat values fail). -/
def SafeAreaInsets.fromJsonValue? (v : Json.Value) : Option SafeAreaInsets :=
  match v with
  | .obj _ =>
    let readNat (key : String) : Option Nat :=
      match v.getField? key with
      | none => some 0
      | some f => f.asNat?
    do
      let top ← readNat "top"
      let right ← readNat "right"
      let bottom ← readNat "bottom"
      let left ← readNat "left"
      pure { top, right, bottom, left }
  | _ => none

/-- Strictly parse `SystemPreferences` from a JSON response string.
    Requires valid JSON object with valid `"colorScheme"` (`"light"`/`"dark"`) and `"reducedMotion"` (`Bool`). -/
def SystemPreferences.fromJson? (raw : String) : Option SystemPreferences := do
  let v ← Json.parse raw
  match v with
  | .obj _ =>
    let schemeStr ← v.getString? "colorScheme"
    let colorScheme ← ColorScheme.fromString? schemeStr
    let reducedMotion ← v.getBool? "reducedMotion"
    let highContrast ← match v.getField? "highContrast" with
      | none => some false
      | some f => f.asBool?
    let displayRefreshHz ← match v.getField? "displayRefreshHz" with
      | some f => f.asNat?
      | none =>
        match v.getField? "refreshHz" with
        | some f => f.asNat?
        | none => some 120
    let safeArea ← match v.getField? "safeArea" with
      | none => some SafeAreaInsets.zero
      | some sa => SafeAreaInsets.fromJsonValue? sa
    let statusBar ← match v.getField? "statusBar" with
      | none => some ({} : StatusBarConfig)
      | some sb@(.obj _) =>
        let style ← match sb.getField? "style" with
          | none => some StatusBarStyle.default
          | some f => f.asString?.bind StatusBarStyle.fromString?
        let hidden ← match sb.getField? "hidden" with
          | none => some false
          | some f => f.asBool?
        let animated ← match sb.getField? "animated" with
          | none => some true
          | some f => f.asBool?
        some { style, hidden, animated }
      | some _ => none
    let titlebar ← match v.getField? "titlebar" with
      | none => some ({} : WindowTitlebarConfig)
      | some tb@(.obj _) =>
        let title ← match tb.getField? "title" with
          | none => some "Lakeport App"
          | some f => f.asString?
        let subtitle ← match tb.getField? "subtitle" with
          | none | some .null => some none
          | some f => f.asString?.map some
        let transparent ← match tb.getField? "transparent" with
          | none => some false
          | some f => f.asBool?
        let hiddenInset ← match tb.getField? "hiddenInset" with
          | none => some false
          | some f => f.asBool?
        some { title, subtitle, transparent, hiddenInset }
      | some _ => none
    pure { colorScheme, reducedMotion, highContrast, displayRefreshHz, safeArea, statusBar, titlebar }
  | _ => none

def chromePreferencesMethod : LakeportEffects.PluginMethod Unit SystemPreferences where
  pluginId := chromePluginId
  method := "preferences.v1"
  encodeReq := fun () => "{}"
  decodeResp := SystemPreferences.fromJson?

def chromeSetStatusBarMethod : LakeportEffects.PluginMethod StatusBarConfig Bool where
  pluginId := chromePluginId
  method := "setStatusBar.v1"
  encodeReq := StatusBarConfig.toJsonString
  decodeResp := decodeChromeAck

def chromeSetTitlebarMethod : LakeportEffects.PluginMethod WindowTitlebarConfig Bool where
  pluginId := chromePluginId
  method := "setTitlebar.v1"
  encodeReq := WindowTitlebarConfig.toJsonString
  decodeResp := decodeChromeAck

def chromeSetMenuBarMethod : LakeportEffects.PluginMethod NativeMenuBar Bool where
  pluginId := chromePluginId
  method := "setMenuBar.v1"
  encodeReq := NativeMenuBar.toJsonString
  decodeResp := decodeChromeAck

def chromePreferencesStream : LakeportEffects.PluginStream Unit SystemPreferences where
  pluginId := chromePluginId
  event := "preferences.v1"
  encodeCfg := fun () => "{}"
  decodeEvent := SystemPreferences.fromJson?

end LakeportVirtual
