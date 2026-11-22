import LakeportStyle
import LakeportPrimitives
import LakeportShadcn

/-!
# `examples/shadcn-showcase` — Interactive Lakeport Primitives & shadcn/ui v4 Gallery

Demonstrates `lakeport-primitives` (Radix UI equivalent) + `lakeport-shadcn` (shadcn/ui v4 mirror)
running natively in compiled Lean Wasm (and native desktop) with Tailwind CSS v4.3.5.
-/

namespace App
open LakeportStyle Lakeport.Signals LakeportPrimitives LakeportShadcn ViewApi

/-! ## Fields & Events -/

inductive Field where
  | displayName
  | bio
  | commandQuery
  | dialogName
  deriving Repr, DecidableEq, Inhabited

inductive Event where
  | toggleTheme
  | selectTab (tab : String)
  | toggleSwitch
  | cycleCheckbox
  | selectPlan (plan : String)
  | sliderDelta (delta : Int)
  | sliderKey
  | toggleSelect
  | pickFramework (val : String)
  | toggleFormat (fmt : String)
  | setDialog (isOpen : Bool)
  | dialogKey
  | setAlertDialog (isOpen : Bool)
  | confirmAlertDialog
  | setSheet (isOpen : Bool)
  | togglePopover
  | toggleHoverCard
  | toggleTooltip
  | toggleDropdown
  | toggleMenuStatusBar
  | setDensity (d : String)
  | menuAction (id : String)
  | toggleAccordion (id : String)
  | selectRow (idx : Nat)
  | setPage (p : Nat)
  | openCommand
  | closeCommand
  | commandKey
  | runCommand (id : String)
  | pushToast (title : String) (desc : String) (variant : ToastVariant)
  | dismissToast (id : Nat)
  deriving Repr, DecidableEq

/-! ## Application State -/

structure InvoiceRow where
  id : String
  customer : String
  status : String
  badge : BadgeVariant
  amount : String
  deriving Repr, DecidableEq

def sampleInvoices : List InvoiceRow := [
  { id := "INV-001", customer := "Acme Systems", status := "Paid", badge := .default, amount := "$2,400.00" },
  { id := "INV-002", customer := "Northstar Labs", status := "Pending", badge := .secondary, amount := "$1,150.00" },
  { id := "INV-003", customer := "Kestrel Cloud", status := "Paid", badge := .default, amount := "$4,820.00" },
  { id := "INV-004", customer := "Redwood Bio", status := "Overdue", badge := .destructive, amount := "$680.00" },
  { id := "INV-005", customer := "Harbor AI", status := "Draft", badge := .outline, amount := "$3,290.00" },
  { id := "INV-006", customer := "Summit Robotics", status := "Paid", badge := .default, amount := "$5,100.00" }
]

def frameworkOptions : List SelectOption := [
  { value := "lakeport", label := "Lakeport (Lean 4 Wasm)" },
  { value := "tailwind", label := "Tailwind CSS v4.3.5" },
  { value := "radix", label := "Lakeport Primitives (Radix)" },
  { value := "native", label := "Native Desktop & Mobile" }
]

def commandItems : List CommandItemSpec := [
  { id := "theme", label := "Toggle Dark / Light Theme", group := "Appearance", keywords := ["dark", "light", "mode"], shortcut := some "⌘D" },
  { id := "tab-dashboard", label := "Go to Dashboard", group := "Navigation", keywords := ["home", "kpi", "overview"], shortcut := some "G D" },
  { id := "tab-forms", label := "Go to Forms & Controls", group := "Navigation", keywords := ["input", "slider", "switch"], shortcut := some "G F" },
  { id := "tab-overlays", label := "Go to Overlays & Menus", group := "Navigation", keywords := ["dialog", "sheet", "popover"], shortcut := some "G O" },
  { id := "tab-data", label := "Go to Data Table & FAQ", group := "Navigation", keywords := ["table", "accordion"], shortcut := some "G T" },
  { id := "open-dialog", label := "Open Edit Profile Dialog", group := "Actions", keywords := ["modal", "profile"] },
  { id := "open-sheet", label := "Open Workspace Sheet", group := "Actions", keywords := ["drawer", "panel"] },
  { id := "toast-demo", label := "Trigger Success Toast", group := "Actions", keywords := ["notify", "sonner"] }
]

structure ShowcaseState where
  dark : Bool := false
  activeTab : String := "dashboard"
  displayName : String := "Russell"
  bio : String := "Building verified cross-platform apps with Lakeport & Lean 4."
  dialogName : String := "Russell"
  notifyEmail : Bool := true
  agreeTerms : CheckedState := .checked
  plan : String := "pro"
  volume : SliderState := Slider.init 68 0 100 4 16
  framework : SelectState := Select.init (some "lakeport")
  formatting : ToggleGroupState := ToggleGroup.init .multiple ["bold"]
  dialogOpen : Bool := false
  alertDialogOpen : Bool := false
  sheetOpen : Bool := false
  popoverOpen : Bool := false
  hoverCardOpen : Bool := false
  tooltipOpen : Bool := false
  dropdownOpen : Bool := false
  showStatusBar : CheckedState := .checked
  density : String := "comfortable"
  accordion : AccordionState := Accordion.init (.single true) ["faq-1"]
  selectedRow : Option Nat := some 0
  page : Nat := 1
  command : CommandState := {}
  toasts : ToastQueueState := (Toast.enqueue {} "Welcome to Lakeport shadcn/ui" (some "Compiled to Lean 4 Wasm + Tailwind CSS v4.3.5.") .default).1
  commitCount : Nat := 0

def initialState : ShowcaseState := {}

/-! ## Event Reducer -/

def runCommandAction (s : ShowcaseState) (id : String) : ShowcaseState :=
  let s0 := { s with command := Command.closePalette s.command }
  match id with
  | "theme" => { s0 with dark := !s0.dark }
  | "tab-dashboard" => { s0 with activeTab := "dashboard" }
  | "tab-forms" => { s0 with activeTab := "forms" }
  | "tab-overlays" => { s0 with activeTab := "overlays" }
  | "tab-data" => { s0 with activeTab := "data" }
  | "open-dialog" => { s0 with dialogOpen := true }
  | "open-sheet" => { s0 with sheetOpen := true }
  | "toast-demo" =>
    let (tq, _) := Toast.enqueue s0.toasts "Command executed" (some "Dispatched from Command Palette.") .success
    { s0 with toasts := tq }
  | _ => s0

def handleEvent (s : ShowcaseState) (ev : Event) (payload : ElementEvent) :
    Option (ShowcaseState × List Term) :=
  let next : ShowcaseState :=
    match ev with
    | .toggleTheme => { s with dark := !s.dark }
    | .selectTab tab => { s with activeTab := tab }
    | .toggleSwitch => { s with notifyEmail := !s.notifyEmail }
    | .cycleCheckbox =>
      let nextChk := match s.agreeTerms with
        | .unchecked => .indeterminate
        | .indeterminate => .checked
        | .checked => .unchecked
      { s with agreeTerms := nextChk }
    | .selectPlan p => { s with plan := p }
    | .sliderDelta d => { s with volume := (Slider.stepBy s.volume d).1 }
    | .sliderKey =>
      match payload with
      | ⟨.keyDown, kd⟩ => { s with volume := (Slider.handleKey s.volume kd).1 }
      | _ => s
    | .toggleSelect => { s with framework := Select.toggle s.framework frameworkOptions }
    | .pickFramework val => { s with framework := (Select.selectValue s.framework frameworkOptions val).1 }
    | .toggleFormat fmt => { s with formatting := ToggleGroup.toggle s.formatting fmt }
    | .setDialog isOpen => { s with dialogOpen := isOpen }
    | .dialogKey =>
      match payload with
      | ⟨.keyDown, kd⟩ => if kd.key == "Escape" then { s with dialogOpen := false, alertDialogOpen := false, sheetOpen := false } else s
      | _ => s
    | .setAlertDialog isOpen => { s with alertDialogOpen := isOpen }
    | .confirmAlertDialog =>
      let (tq, _) := Toast.enqueue s.toasts "Environment reset" (some "All preview preferences were confirmed.") .destructive
      { s with alertDialogOpen := false, toasts := tq }
    | .setSheet isOpen => { s with sheetOpen := isOpen }
    | .togglePopover => { s with popoverOpen := !s.popoverOpen }
    | .toggleHoverCard => { s with hoverCardOpen := !s.hoverCardOpen }
    | .toggleTooltip => { s with tooltipOpen := !s.tooltipOpen }
    | .toggleDropdown => { s with dropdownOpen := !s.dropdownOpen }
    | .toggleMenuStatusBar => { s with showStatusBar := s.showStatusBar.toggle }
    | .setDensity d => { s with density := d }
    | .menuAction id =>
      let (tq, _) := Toast.enqueue s.toasts s!"Action: {id}" (some "Selected from DropdownMenu.") .default
      { s with dropdownOpen := false, toasts := tq }
    | .toggleAccordion id => { s with accordion := Accordion.toggle s.accordion id }
    | .selectRow idx => { s with selectedRow := some idx }
    | .setPage p => { s with page := max 1 (min 3 p) }
    | .openCommand => { s with command := Command.openPalette s.command commandItems }
    | .closeCommand => { s with command := Command.closePalette s.command }
    | .commandKey =>
      match payload with
      | ⟨.keyDown, kd⟩ =>
        let (cmdNext, act) := Command.handleKey s.command commandItems kd
        match act with
        | .selectItem id => runCommandAction { s with command := cmdNext } id
        | .dismiss => { s with command := cmdNext }
        | .none => { s with command := cmdNext }
      | _ => s
    | .runCommand id => runCommandAction s id
    | .pushToast title desc variant =>
      let (tq, _) := Toast.enqueue s.toasts title (some desc) variant
      { s with toasts := tq }
    | .dismissToast id => { s with toasts := Toast.dismiss s.toasts id }
  some ({ next with commitCount := s.commitCount + 1 }, [])

def handleEdit (s : ShowcaseState) (f : Field) (txt : String) :
    Option (ShowcaseState × List Term) :=
  let next := match f with
    | .displayName => { s with displayName := txt }
    | .bio => { s with bio := txt }
    | .dialogName => { s with dialogName := txt }
    | .commandQuery => { s with command := Command.setQuery s.command commandItems txt }
  some ({ next with commitCount := s.commitCount + 1 }, [])

/-! ## Views -/

abbrev SV := StyledView Event Field

def metricCard (title value delta badgeText : String) (badgeVar : BadgeVariant) (pct : Nat) : SV :=
  Card "" {} [
    child (CardHeader "" {} [
      child (containerEl .div (withCn ["flex items-center justify-between gap-2"] {}) {} [] true [
        child (CardDescription title),
        child (Badge badgeText badgeVar)
      ]),
      child (containerEl .div (withCn ["text-2xl font-bold tracking-tight text-foreground mt-1"] {}) {} [] true [textChild value])
    ]),
    child (CardContent "" {} [
      child (containerEl .div (withCn ["flex flex-col gap-2"] {}) {} [] true [
        child (Progress (some pct) 100 title),
        child (containerEl .p (withCn ["text-xs text-muted-foreground"] {}) {} [] true [textChild delta])
      ])
    ])
  ]

def dashboardTab (s : ShowcaseState) : SV :=
  <div class="flex flex-col gap-6">
    <div class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
      {metricCard "Total Revenue" "$45,231.89" "+20.1% from last month" "+20.1%" .default 78}
      {metricCard "Active Workspaces" "2,350" "+180 new this week" "Live" .secondary 64}
      {metricCard "Wasm Cold Boot" "18 ms" "Zero JS fallback · Lean 4.35" "Fast" .outline 92}
      {metricCard "ARIA Coverage" "34 / 34" "Headless Radix + shadcn v4" "Verified" .default 100}
    </div>

    <div class="grid grid-cols-1 gap-6 lg:grid-cols-3">
      {Card "lg:col-span-2" {} [
        child (CardHeader "" {} [
          child (CardTitle "System Status & Alerts"),
          child (CardDescription "Live status indicators built with Alert, Avatar, Badge, and Skeleton.")
        ]),
        child (CardContent "" {} [
          child (containerEl .div (withCn ["flex flex-col gap-4"] {}) {} [] true [
            child (Alert .default "" {} [
              child (AlertTitle "Tailwind CSS v4.3.5 OKLCH Theme Active"),
              child (AlertDescription "All semantic tokens (--background, --card, --primary, --muted, --destructive) adapt dynamically across light and dark modes.")
            ]),
            child (Alert .destructive "" {} [
              child (AlertTitle "Destructive Alert Variant"),
              child (AlertDescription "Use AlertDialog for irreversible operations so outside pointer clicks never accidentally dismiss.")
            ]),
            child (Separator .horizontal true),
            child (containerEl .div (withCn ["flex flex-wrap items-center justify-between gap-4"] {}) {} [] true [
              child (containerEl .div (withCn ["flex items-center gap-3"] {}) {} [] true [
                child (Avatar "" "LP" .idle),
                child (Avatar "" "RX" .idle),
                child (Avatar "" "UI" .idle),
                child (containerEl .div (withCn ["flex flex-col"] {}) {} [] true [
                  child (containerEl .span (withCn ["text-sm font-medium text-foreground"] {}) {} [] true [textChild "Core UI Contributors"]),
                  child (containerEl .span (withCn ["text-xs text-muted-foreground"] {}) {} [] true [textChild "lakeport-primitives + lakeport-shadcn"])
                ])
              ]),
              child (containerEl .div (withCn ["flex items-center gap-2"] {}) {} [] true [
                child (Badge "Default" .default),
                child (Badge "Secondary" .secondary),
                child (Badge "Outline" .outline),
                child (Badge "Destructive" .destructive)
              ])
            ])
          ])
        ])
      ]}

      {Card "" {} [
        child (CardHeader "" {} [
          child (CardTitle "Quick Actions & Skeleton"),
          child (CardDescription "Trigger interactive overlays and loading placeholders.")
        ]),
        child (CardContent "" {} [
          child (containerEl .div (withCn ["flex flex-col gap-3"] {}) {} [] true [
            child (ButtonText "Open Command Palette (⌘K)" .openCommand .default .default false "w-full"),
            child (ButtonText "Open Profile Dialog" (.setDialog true) .outline .default false "w-full"),
            child (ButtonText "Open Side Sheet" (.setSheet true) .secondary .default false "w-full"),
            child (Separator .horizontal true),
            child (containerEl .div (withCn ["flex items-center gap-3"] {}) {} [] true [
              child (Skeleton "size-10 rounded-full"),
              child (containerEl .div (withCn ["flex flex-1 flex-col gap-2"] {}) {} [] true [
                child (Skeleton "h-3.5 w-3/4"),
                child (Skeleton "h-3 w-1/2")
              ])
            ])
          ])
        ])
      ]}
    </div>
  </div>

def formsTab (s : ShowcaseState) : SV :=
  <div class="grid grid-cols-1 gap-6 lg:grid-cols-2">
    {Card "" {} [
      child (CardHeader "" {} [
        child (CardTitle "Profile & Inputs"),
        child (CardDescription "Input, Textarea, Label, Select, Switch, and tri-state Checkbox.")
      ]),
      child (CardContent "" {} [
        child (containerEl .div (withCn ["flex flex-col gap-4"] {}) {} [] true [
          child (containerEl .div (withCn ["flex flex-col gap-1.5"] {}) {} [] true [
            child (Label "Display Name"),
            child (Input s.displayName .displayName "Your name")
          ]),
          child (containerEl .div (withCn ["flex flex-col gap-1.5"] {}) {} [] true [
            child (Label "Bio"),
            child (Textarea s.bio .bio "Tell us about your workspace...")
          ]),
          child (containerEl .div (withCn ["flex flex-col gap-1.5"] {}) {} [] true [
            child (Label "Target Stack (Select)"),
            child (Select "framework-select" s.framework frameworkOptions .toggleSelect .pickFramework none)
          ]),
          child (Separator .horizontal true),
          child (containerEl .div (withCn ["flex items-center justify-between gap-4"] {}) {} [] true [
            child (containerEl .div (withCn ["flex flex-col gap-0.5"] {}) {} [] true [
              child (Label "Email Notifications"),
              child (containerEl .span (withCn ["text-xs text-muted-foreground"] {}) {} [] true [textChild (if s.notifyEmail then "Enabled" else "Muted")])
            ]),
            child (Switch s.notifyEmail .toggleSwitch none false "Toggle email notifications")
          ]),
          child (containerEl .div (withCn ["flex items-center gap-3"] {}) {} [] true [
            child (Checkbox s.agreeTerms .cycleCheckbox none false "Accept terms"),
            child (containerEl .span (withCn ["text-sm text-foreground"] {}) {} [] true [
              textChild ("Tri-state Checkbox: " ++ s.agreeTerms.toDataState)
            ])
          ])
        ])
      ])
    ]}

    {Card "" {} [
      child (CardHeader "" {} [
        child (CardTitle "Buttons, Slider, RadioGroup & Toggles"),
        child (CardDescription "Full cva variant matrix + interactive range and group controls.")
      ]),
      child (CardContent "" {} [
        child (containerEl .div (withCn ["flex flex-col gap-5"] {}) {} [] true [
          child (containerEl .div (withCn ["flex flex-wrap items-center gap-2"] {}) {} [] true [
            child (ButtonText "Default" (.pushToast "Default clicked" "Primary cva variant" .default) .default),
            child (ButtonText "Secondary" (.pushToast "Secondary clicked" "Secondary cva variant" .default) .secondary),
            child (ButtonText "Outline" (.pushToast "Outline clicked" "Outline cva variant" .default) .outline),
            child (ButtonText "Ghost" (.pushToast "Ghost clicked" "Ghost cva variant" .default) .ghost),
            child (ButtonText "Destructive" (.pushToast "Destructive clicked" "Destructive cva variant" .destructive) .destructive),
            child (ButtonText "Link" (.pushToast "Link clicked" "Link cva variant" .default) .link)
          ]),
          child (Separator .horizontal true),
          child (containerEl .div (withCn ["flex flex-col gap-2"] {}) {} [] true [
            child (containerEl .div (withCn ["flex items-center justify-between"] {}) {} [] true [
              child (Label "Output Volume (Slider)"),
              child (Badge (toString s.volume.currentValue ++ "%") .secondary)
            ]),
            child (Slider s.volume (some .sliderKey) (some (.sliderDelta (-4))) (some (.sliderDelta 4)) (label := "Output Volume"))
          ]),
          child (Separator .horizontal true),
          child (containerEl .div (withCn ["flex flex-col gap-2"] {}) {} [] true [
            child (Label "Subscription Plan (RadioGroup)"),
            child (RadioGroup .horizontal false none "Subscription Plan" "" {} [
              child (containerEl .div (withCn ["flex items-center gap-2"] {}) {} [] true [
                child (RadioGroupItem "starter" (s.plan == "starter") (.selectPlan "starter") false "Starter"),
                child (Label "Starter")
              ]),
              child (containerEl .div (withCn ["flex items-center gap-2"] {}) {} [] true [
                child (RadioGroupItem "pro" (s.plan == "pro") (.selectPlan "pro") false "Pro"),
                child (Label "Pro")
              ]),
              child (containerEl .div (withCn ["flex items-center gap-2"] {}) {} [] true [
                child (RadioGroupItem "enterprise" (s.plan == "enterprise") (.selectPlan "enterprise") false "Enterprise"),
                child (Label "Enterprise")
              ])
            ])
          ]),
          child (Separator .horizontal true),
          child (containerEl .div (withCn ["flex items-center justify-between gap-4"] {}) {} [] true [
            child (Label "Text Formatting (ToggleGroup)"),
            child (ToggleGroup .horizontal false none "" {} [
              child (ToggleGroupItem (s.formatting.isSelected "bold") (.toggleFormat "bold") .outline .sm false "Bold" "" {} [textChild "B"]),
              child (ToggleGroupItem (s.formatting.isSelected "italic") (.toggleFormat "italic") .outline .sm false "Italic" "" {} [textChild "I"]),
              child (ToggleGroupItem (s.formatting.isSelected "underline") (.toggleFormat "underline") .outline .sm false "Underline" "" {} [textChild "U"])
            ])
          ])
        ])
      ])
    ]}
  </div>

def overlaysTab (s : ShowcaseState) : SV :=
  <div class="grid grid-cols-1 gap-6 lg:grid-cols-2">
    {Card "" {} [
      child (CardHeader "" {} [
        child (CardTitle "Modals, Sheets & Toasts"),
        child (CardDescription "Portal-layered Dialog, AlertDialog, directional Sheet, and Toast/Sonner queue.")
      ]),
      child (CardContent "" {} [
        child (containerEl .div (withCn ["flex flex-wrap gap-3"] {}) {} [] true [
          child (ButtonText "Open Dialog" (.setDialog true) .default),
          child (ButtonText "Open AlertDialog" (.setAlertDialog true) .destructive),
          child (ButtonText "Open Sheet Drawer" (.setSheet true) .outline),
          child (ButtonText "Toast (Info)" (.pushToast "Deployment queued" "Build #412 started on Wasm target." .default) .secondary),
          child (ButtonText "Toast (Success)" (.pushToast "Published!" "lakeport-shadcn v0.1.0 is live." .success) .outline),
          child (ButtonText "Toast (Destructive)" (.pushToast "Connection lost" "Retrying WebSocket handshake…" .destructive) .destructive)
        ])
      ])
    ]}

    {Card "" {} [
      child (CardHeader "" {} [
        child (CardTitle "Floating Surfaces & Menus"),
        child (CardDescription "Popover, HoverCard, Tooltip, and DropdownMenu with checkbox & radio items.")
      ]),
      child (CardContent "" {} [
        child (containerEl .div (withCn ["flex flex-wrap items-start gap-4 pb-24"] {}) {} [] true [
          child (Popover s.popoverOpen "demo-popover"
            (ButtonText "Toggle Popover" .togglePopover .outline)
            none .bottom .start "" {} [
              child (containerEl .div (withCn ["flex flex-col gap-2"] {}) {} [] true [
                child (containerEl .h3 (withCn ["font-medium text-sm text-popover-foreground"] {}) {} [] true [textChild "Popover Dimensions"]),
                child (containerEl .p (withCn ["text-xs text-muted-foreground"] {}) {} [] true [textChild "Positioned with Popper collision clamping and DismissableLayer."]),
                child (ButtonText "Close" .togglePopover .secondary .sm)
              ])
            ]),

          child (DropdownMenu s.dropdownOpen "demo-menu"
            (ButtonText "Open Menu ▾" .toggleDropdown .secondary)
            none "" {} [
              child (DropdownMenuLabel "Workspace"),
              child (DropdownMenuSeparator),
              child (DropdownMenuItem "profile" "Profile" (.menuAction "Profile") (some "⇧⌘P")),
              child (DropdownMenuItem "billing" "Billing" (.menuAction "Billing") (some "⌘B")),
              child (DropdownMenuSeparator),
              child (DropdownMenuLabel "Appearance"),
              child (DropdownMenuCheckboxItem "status-bar" "Status Bar" s.showStatusBar .toggleMenuStatusBar),
              child (DropdownMenuRadioItem "comfortable" "Comfortable" (s.density == "comfortable") (.setDensity "comfortable")),
              child (DropdownMenuRadioItem "compact" "Compact" (s.density == "compact") (.setDensity "compact"))
            ]),

          child (HoverCard s.hoverCardOpen
            (ButtonText "@lakeport" .toggleHoverCard .link)
            .bottom "" {} [
              child (containerEl .div (withCn ["flex items-start gap-3"] {}) {} [] true [
                child (Avatar "" "LP" .idle),
                child (containerEl .div (withCn ["flex flex-col gap-1"] {}) {} [] true [
                  child (containerEl .span (withCn ["text-sm font-semibold"] {}) {} [] true [textChild "@lakeport"]),
                  child (containerEl .p (withCn ["text-xs text-muted-foreground"] {}) {} [] true [textChild "Formally verified Lean 4 UI framework with Tailwind CSS v4."])
                ])
              ])
            ]),

          child (Tooltip "demo-tooltip" s.tooltipOpen "Keyboard-accessible tooltip (click or focus)"
            (ButtonText "Tooltip" .toggleTooltip .ghost)
            .top (some .toggleTooltip) (some .toggleTooltip))
        ])
      ])
    ]}
  </div>

def dataTab (s : ShowcaseState) : SV :=
  let startIdx := (s.page - 1) * 2
  let pageRows := (sampleInvoices.drop startIdx).take 2
  let rowViews : List (KeyedView Event Field) := pageRows.zipIdx.map fun (inv, idx) =>
    let absIdx := startIdx + idx
    let isSel := s.selectedRow == some absIdx
    keyed absIdx (
      TableRow isSel "grid-cols-4 cursor-pointer" {} [
        child (TableCell "" {} [child (ButtonText inv.id (.selectRow absIdx) .link .sm)]),
        child (TableCell "" {} [textChild inv.customer]),
        child (TableCell "" {} [child (Badge inv.status inv.badge)]),
        child (TableCell "justify-end font-medium" {} [textChild inv.amount])
      ])
  <div class="flex flex-col gap-6">
    {Card "" {} [
      child (CardHeader "" {} [
        child (CardTitle "Recent Invoices (Table + Pagination)"),
        child (CardDescription "Responsive CSS Grid Table with status badges, row selection, and Pagination.")
      ]),
      child (CardContent "" {} [
        child (containerEl .div (withCn ["flex flex-col gap-4"] {}) {} [] true [
          child (Table "" {} [
            child (TableHeader "" {} [
              child (TableRow false "grid-cols-4" {} [
                child (TableHead "Invoice"),
                child (TableHead "Customer"),
                child (TableHead "Status"),
                child (TableHead "Amount" "justify-end")
              ])
            ]),
            child (TableBody "" {} [ToChildren.toChildren rowViews])
          ]),
          child (Pagination "" {} [
            child (PaginationContent "" {} [
              child (PaginationItem "" {} [child (PaginationPrevious (.setPage (s.page - 1)) (s.page <= 1))]),
              child (PaginationItem "" {} [child (PaginationLink "1" (s.page == 1) (.setPage 1))]),
              child (PaginationItem "" {} [child (PaginationLink "2" (s.page == 2) (.setPage 2))]),
              child (PaginationItem "" {} [child (PaginationLink "3" (s.page == 3) (.setPage 3))]),
              child (PaginationItem "" {} [child (PaginationNext (.setPage (s.page + 1)) (s.page >= 3))])
            ])
          ])
        ])
      ])
    ]}

    <div class="grid grid-cols-1 gap-6 lg:grid-cols-2">
      {Card "" {} [
        child (CardHeader "" {} [
          child (CardTitle "Accordion (Single Collapsible)"),
          child (CardDescription "Backed by LakeportPrimitives.Accordion with proved at-most-one invariant.")
        ]),
        child (CardContent "" {} [
          child (Accordion "" {} [
            child (AccordionItem (s.accordion.isOpen "faq-1") false "" {} [
              child (AccordionTrigger (s.accordion.isOpen "faq-1") "faq-1-panel" (.toggleAccordion "faq-1") "Is lakeport-primitives headless and accessible?"),
              child (AccordionContent "faq-1-panel" (s.accordion.isOpen "faq-1") "" {} [
                textChild "Yes. Every primitive implements WAI-ARIA roles, roving keyboard focus, controllable state, and data-state attributes with zero styling assumptions."
              ])
            ]),
            child (AccordionItem (s.accordion.isOpen "faq-2") false "" {} [
              child (AccordionTrigger (s.accordion.isOpen "faq-2") "faq-2-panel" (.toggleAccordion "faq-2") "Does lakeport-shadcn compile to Lean Wasm?"),
              child (AccordionContent "faq-2-panel" (s.accordion.isOpen "faq-2") "" {} [
                textChild "Yes. This entire showcase runs directly in compiled Lean 4.35 WebAssembly with Tailwind CSS v4.3.5 OKLCH tokens."
              ])
            ]),
            child (AccordionItem (s.accordion.isOpen "faq-3") false "" {} [
              child (AccordionTrigger (s.accordion.isOpen "faq-3") "faq-3-panel" (.toggleAccordion "faq-3") "Can I copy components shadcn-style into my app?"),
              child (AccordionContent "faq-3-panel" (s.accordion.isOpen "faq-3") "" {} [
                textChild "Yes. Import LakeportShadcn directly or copy individual components via registry.json and cli/copy-component.mjs."
              ])
            ])
          ])
        ])
      ]}

      {Card "" {} [
        child (CardHeader "" {} [
          child (CardTitle "Inline Command & ScrollArea"),
          child (CardDescription "Filterable cmdk-style Command palette + scrollable changelog.")
        ]),
        child (CardContent "" {} [
          child (containerEl .div (withCn ["flex flex-col gap-4"] {}) {} [] true [
            child (Command s.command commandItems .commandQuery .runCommand (some .commandKey)),
            child (ScrollArea .hover none "h-28 w-full rounded-md border border-border" {} [
              child (containerEl .div (withCn ["flex flex-col gap-2 text-xs text-muted-foreground"] {}) {} [] true [
                child (containerEl .div {} {} [] true [textChild "v0.1.0 · Added 34 shadcn/ui components over lakeport-primitives"]),
                child (containerEl .div {} {} [] true [textChild "v0.1.0 · Proved Controllable, Presence, PortalStack, Slider, Accordion, Toast laws"]),
                child (containerEl .div {} {} [] true [textChild "v0.1.0 · Full Tailwind CSS v4.3.5 OKLCH light & dark tokens"]),
                child (containerEl .div {} {} [] true [textChild "v0.1.0 · Zero JS fallback — pure Lean 4 Wasm execution"])
              ])
            ])
          ])
        ])
      ]}
    </div>
  </div>

def view (s : ShowcaseState) : SV :=
  let rootCls := cn ["min-h-screen bg-background text-foreground transition-colors", if s.dark then "dark" else ""]
  let themeStr := if s.dark then "dark" else "light"
  let dialogOpt := DialogModal s.dialogOpen "profile-dialog" (.setDialog false) (some .dialogKey)
    (some "profile-dlg-title") (some "profile-dlg-desc") "" {} [
      child (DialogHeader "" {} [
        child (DialogTitle "profile-dlg-title" "Edit Profile"),
        child (DialogDescription "profile-dlg-desc" "Make changes to your workspace profile. Press Escape or click outside to dismiss.")
      ]),
      child (containerEl .div (withCn ["flex flex-col gap-3 py-2"] {}) {} [] true [
        child (Label "Display Name"),
        child (Input s.dialogName .dialogName "Display name")
      ]),
      child (DialogFooter "" {} [
        child (ButtonText "Cancel" (.setDialog false) .outline),
        child (ButtonText "Save changes" (.setDialog false) .default)
      ])
    ]
  let alertOpt := AlertDialogModal s.alertDialogOpen "confirm-alert-dialog" (some .dialogKey)
    (some "alert-dlg-title") (some "alert-dlg-desc") "" {} [
      child (DialogHeader "" {} [
        child (DialogTitle "alert-dlg-title" "Are you absolutely sure?"),
        child (DialogDescription "alert-dlg-desc" "This action cannot be undone. Outside clicks are disabled by AlertDialog so you must choose explicitly.")
      ]),
      child (DialogFooter "" {} [
        child (AlertDialogCancel "Cancel" (.setAlertDialog false)),
        child (AlertDialogAction "Continue" .confirmAlertDialog true)
      ])
    ]
  let sheetOpt := SheetModal s.sheetOpen "workspace-sheet" .right (.setSheet false) (some .dialogKey)
    (some "sheet-title") (some "sheet-desc") "" {} [
      child (SheetHeader "" {} [
        child (SheetTitle "sheet-title" "Workspace Inspector"),
        child (SheetDescription "sheet-desc" "Slide-over Sheet built on LakeportPrimitives.Sheet + Dialog focus trap.")
      ]),
      child (Separator .horizontal true),
      child (containerEl .div (withCn ["flex flex-col gap-3 text-sm text-muted-foreground"] {}) {} [] true [
        child (containerEl .p {} {} [] true [textChild ("Active theme: " ++ themeStr)]),
        child (containerEl .p {} {} [] true [textChild ("Active tab: " ++ s.activeTab)]),
        child (containerEl .p {} {} [] true [textChild ("Plan: " ++ s.plan)]),
        child (containerEl .p {} {} [] true [textChild ("Volume: " ++ toString s.volume.currentValue ++ "%")])
      ]),
      child (SheetFooter "" {} [
        child (ButtonText "Done" (.setSheet false) .default)
      ])
    ]
  let cmdOpt := CommandDialog s.command commandItems .commandQuery .runCommand .closeCommand (some .commandKey)
  <main class={rootCls} data-theme={themeStr}>
    <header class="sticky top-0 z-40 border-b border-border bg-background/95 backdrop-blur-xs">
      <div class="mx-auto flex max-w-6xl items-center justify-between gap-4 px-6 py-3.5">
        <div class="flex items-center gap-3">
          <div class="flex size-8 items-center justify-center rounded-lg bg-primary text-primary-foreground text-sm font-bold">L</div>
          <div class="flex flex-col">
            <span class="text-sm font-semibold tracking-tight text-foreground">Lakeport shadcn/ui</span>
            <span class="text-xs text-muted-foreground">Radix Primitives + Tailwind CSS v4</span>
          </div>
          {Badge "v0.1" .secondary}
        </div>
        <div class="flex items-center gap-2">
          {ButtonText "⌘K Search" .openCommand .outline .sm}
          {ButtonText "Notify" (.pushToast "Hello from Lean Wasm" "Toast queued via LakeportPrimitives.Toast." .default) .ghost .sm}
          {ButtonText (if s.dark then "☀ Light" else "☾ Dark") .toggleTheme .secondary .sm}
        </div>
      </div>
    </header>

    <section class="mx-auto flex max-w-6xl flex-col gap-6 px-6 py-8">
      <div class="flex flex-wrap items-center justify-between gap-4">
        <div class="flex flex-col gap-2">
          {Breadcrumb "" {} [
            child (BreadcrumbList "" {} [
              child (BreadcrumbItem "" {} [child (BreadcrumbLink "Lakeport" (.selectTab "dashboard"))]),
              child (BreadcrumbSeparator "/"),
              child (BreadcrumbItem "" {} [child (BreadcrumbLink "UI Showcase" (.selectTab "dashboard"))]),
              child (BreadcrumbSeparator "/"),
              child (BreadcrumbItem "" {} [child (BreadcrumbPage s.activeTab)])
            ])
          ]}
          <h1 class="text-3xl font-bold tracking-tight text-foreground">Component Gallery</h1>
          <p class="text-sm text-muted-foreground">Headless WAI-ARIA primitives paired with shadcn/ui OKLCH tokens across light and dark themes.</p>
        </div>

        {TabsList .horizontal none "" {} [
          child (TabsTrigger "dashboard" (s.activeTab == "dashboard") (.selectTab "dashboard") false "" {} [textChild "Dashboard"]),
          child (TabsTrigger "forms" (s.activeTab == "forms") (.selectTab "forms") false "" {} [textChild "Forms"]),
          child (TabsTrigger "overlays" (s.activeTab == "overlays") (.selectTab "overlays") false "" {} [textChild "Overlays"]),
          child (TabsTrigger "data" (s.activeTab == "data") (.selectTab "data") false "" {} [textChild "Data & FAQ"])
        ]}
      </div>

      {if s.activeTab == "dashboard" then dashboardTab s
       else if s.activeTab == "forms" then formsTab s
       else if s.activeTab == "overlays" then overlaysTab s
       else dataTab s}
    </section>

    {dialogOpt}
    {alertOpt}
    {sheetOpt}
    {cmdOpt}
    {Toaster s.toasts .dismissToast}
  </main>

def app : StyledApp ShowcaseState Unit Event Field Term where
  initial := fun _ => initialState
  view := view
  handleEvent := handleEvent
  edit := handleEdit
  message := fun s _ => (s, [])
  decodeNamed := fun _ _ => .error (.codec .badTag)
  commandImage := fun _ => Named.natCommandImage
  appCommit := fun s => s.commitCount
  descriptor := "shadcn-showcase/1"

end App
