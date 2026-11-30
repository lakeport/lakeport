namespace LakeportCli.Init

structure InitOptions where
  dir : String := ""
  template : String := "default"
  targets : Array String := #["web"]
  targetsExplicit : Bool := false
  tailwind : Bool := true
  tailwindExplicit : Bool := false
  pkgName : Option String := none
  bundleId : Option String := none
  yes : Bool := false
  force : Bool := false
  noSetup : Bool := false
  listTemplates : Bool := false
  showHelp : Bool := false
  deriving Repr, Inhabited

def validTemplates : Array String := #["default", "tailwind", "shadcn", "mobile", "blank"]
def validTargets : Array String := #["web", "android", "ios", "desktop"]

def pinnedLeanToolchainFile : String := "leanprover/lean4:v4.35.0\n"

def usageText : String :=
  "Scaffold a new Lakeport application\n\n" ++
  "Usage:\n" ++
  "  lakeport init <dir> [options]\n\n" ++
  "Options:\n" ++
  "  --template <name>     Starter template: default | tailwind | mobile | blank (default: default)\n" ++
  "  --targets <list>      Comma-separated targets: web,android,ios,desktop\n" ++
  "  --tailwind            Enable Tailwind CSS v4.3.5 entry and utilities (default for default/tailwind/mobile)\n" ++
  "  --no-tailwind         Use plain CSS without Tailwind v4 source entry\n" ++
  "  --name <pkg-name>     Package name in lakefile.toml (default: derived from <dir>)\n" ++
  "  --bundle-id <id>      Reverse-DNS bundle/application ID (default: dev.lakeport.<name>)\n" ++
  "  --no-setup            Skip automatic `lakeport setup` for missing target toolchains\n" ++
  "  --yes, -y             Accept defaults without prompting\n" ++
  "  --force               Allow writing into a non-empty directory\n" ++
  "  --list-templates      List available starter templates and exit\n" ++
  "  --help, -h            Show this help message\n"

def templateListText : String :=
  "Available Lakeport starter templates:\n" ++
  "  default   .lp + Tailwind CSS v4 + LakeportRouter + Counter & Todo (optional starter laws)\n" ++
  "  tailwind  Tailwind CSS v4 + copy-owned semantic design tokens + light/dark theme (optional starter laws)\n" ++
  "  mobile    Tabbed mobile shell with safe-area insets, stack navigation & native plugin scaffold (optional starter laws)\n" ++
  "  blank     Minimal .lp Counter starter with proved HMR & state transition rules\n"

private def trimStr (s : String) : String :=
  s.trimAscii.toString

private def dropPrefix (s : String) (n : Nat) : String :=
  String.ofList (s.toList.drop n)

private def baseNameOf (path : String) : String :=
  let cleaned := String.ofList ((path.toList.reverse.dropWhile (fun c => c == '/' || c == '\\')).reverse)
  let parts := cleaned.splitOn "/"
  let last := parts.getLast? |>.getD "lakeport-app"
  let parts2 := last.splitOn "\\"
  let b := parts2.getLast? |>.getD "lakeport-app"
  if b.isEmpty || b == "." || b == ".." then "lakeport-app" else b

private def sanitizePkgName (raw : String) : String :=
  let chars := raw.toLower.toList.map fun c =>
    if c.isAlphanum || c == '-' || c == '_' then c else '-'
  let cleaned := String.ofList (chars.dropWhile (fun c => c == '-' || c == '_'))
  if cleaned.isEmpty then "lakeport-app" else cleaned

private def sanitizeBundleSeg (raw : String) : String :=
  let chars := raw.toLower.toList.filter fun c => c.isAlphanum
  let s := String.ofList chars
  if s.isEmpty then "app"
  else if (s.toList.head?.map Char.isDigit).getD false then "app" ++ s
  else s

private def toTitleCase (raw : String) : String :=
  let parts := (raw.replace "_" "-").splitOn "-"
  let words := parts.filterMap fun p =>
    match p.toList with
    | [] => none
    | c :: cs => some (String.ofList (c.toUpper :: cs))
  if words.isEmpty then "Lakeport App" else " ".intercalate words

private def parseTargetsList (raw : String) : Except String (Array String) := do
  let mut out : Array String := #[]
  for item in raw.splitOn "," do
    let t := (trimStr item).toLower
    if t.isEmpty then continue
    let norm := match t with
      | "linux" | "macos" | "windows" => "desktop"
      | other => other
    if !validTargets.contains norm then
      throw s!"unknown target '{t}' (expected web, android, ios, desktop)"
    if !out.contains norm then
      out := out.push norm
  if out.isEmpty then
    throw "at least one target must be specified for --targets"
  return out

def parseArgs (args : List String) : Except String InitOptions := do
  let mut opts : InitOptions := {}
  let mut rest := args
  while !rest.isEmpty do
    match rest with
    | "--help" :: _ | "-h" :: _ =>
      return { opts with showHelp := true }
    | "--list-templates" :: _ =>
      return { opts with listTemplates := true }
    | "--yes" :: tl | "-y" :: tl =>
      opts := { opts with yes := true }
      rest := tl
    | "--force" :: tl =>
      opts := { opts with force := true }
      rest := tl
    | "--no-setup" :: tl =>
      opts := { opts with noSetup := true }
      rest := tl
    | "--tailwind" :: tl =>
      opts := { opts with tailwind := true, tailwindExplicit := true }
      rest := tl
    | "--no-tailwind" :: tl =>
      opts := { opts with tailwind := false, tailwindExplicit := true }
      rest := tl
    | "--template" :: v :: tl | "-t" :: v :: tl =>
      opts := { opts with template := v.toLower }
      rest := tl
    | "--targets" :: v :: tl =>
      let ts ← parseTargetsList v
      opts := { opts with targets := ts, targetsExplicit := true }
      rest := tl
    | "--name" :: v :: tl =>
      opts := { opts with pkgName := some v }
      rest := tl
    | "--bundle-id" :: v :: tl =>
      opts := { opts with bundleId := some v }
      rest := tl
    | hd :: tl =>
      if hd.startsWith "--template=" then
        opts := { opts with template := (dropPrefix hd 11).toLower }
        rest := tl
      else if hd.startsWith "--targets=" then
        let ts ← parseTargetsList (dropPrefix hd 10)
        opts := { opts with targets := ts, targetsExplicit := true }
        rest := tl
      else if hd.startsWith "--name=" then
        opts := { opts with pkgName := some (dropPrefix hd 7) }
        rest := tl
      else if hd.startsWith "--bundle-id=" then
        opts := { opts with bundleId := some (dropPrefix hd 12) }
        rest := tl
      else if hd.startsWith "-" then
        throw s!"unknown option '{hd}'"
      else if opts.dir.isEmpty then
        opts := { opts with dir := hd }
        rest := tl
      else
        throw s!"unexpected argument '{hd}'"
    | [] => break

  if opts.showHelp || opts.listTemplates then
    return opts
  if !validTemplates.contains opts.template then
    throw s!"unknown template '{opts.template}' (expected default | tailwind | mobile | blank)"
  let finalTargets :=
    if opts.targetsExplicit then opts.targets
    else if opts.template == "mobile" then #["web", "android", "ios"]
    else #["web"]
  let finalTailwind :=
    if opts.tailwindExplicit then opts.tailwind
    else opts.template != "blank"
  return { opts with targets := finalTargets, tailwind := finalTailwind }

private def renderTargetSections (title bundleId : String) (targets : Array String) (themeColor : String) : String :=
  let webSec :=
    if targets.contains "web" then
      s!"\n[lakeport.web]\ntitle = \"{title}\"\nthemeColor = \"{themeColor}\"\nmode = \"spa\"\n"
    else ""
  let androidSec :=
    if targets.contains "android" then
      s!"\n[lakeport.android]\napplicationId = \"{bundleId}\"\ntitle = \"{title}\"\nminSdk = 24\ntargetSdk = 35\n"
    else ""
  let iosSec :=
    if targets.contains "ios" then
      s!"\n[lakeport.ios]\nbundleId = \"{bundleId}\"\ntitle = \"{title}\"\nminIos = \"17.0\"\n"
    else ""
  let desktopSec :=
    if targets.contains "desktop" then
      s!"\n[lakeport.desktop]\nbundleId = \"{bundleId}\"\ntitle = \"{title}\"\nwidth = 1200\nheight = 780\n"
    else ""
  webSec ++ androidSec ++ iosSec ++ desktopSec

private def commonGitignore : String :=
  ".lake/\n.lakeport/\ndist/\nnode_modules/\n"

private def blankFiles (pkgName title bundleId : String) (targets : Array String) (tailwind : Bool) :
    Array (String × String) :=
  let lakefile :=
    s!"name = \"{pkgName}\"\nversion = \"0.1.0\"\ndefaultTargets = [\"App\"]\n\n[[lean_lib]]\nname = \"App\"\nsrcDir = \"src\"\nroots = [\"App\", \"CounterLaws\"]\n\n[lakeport]\nentry = \"App\"\napp = \"App.app\"\nhmrSave = \"Hmr.save\"\nhmrLoad = \"Hmr.load\"\nhmrLaw = \"Hmr.law\"\ncss = \"src/app.css\"\noutDir = \"dist\"\nbundleId = \"{bundleId}\"\n" ++
    renderTargetSections title bundleId targets "#0f766e"
  let hmr :=
    "namespace Hmr\n" ++
    "/-- Deliberately bounded by the runtime input capacity; unary encoding keeps the proof one line. -/\n" ++
    "def save (n : Nat) : ByteArray := \u27e8Array.replicate (n + 1) 0\u27e9\n" ++
    "def load (b : ByteArray) : Option Nat :=\n" ++
    "  if b.data == (save (b.size - 1)).data then some (b.size - 1) else none\n" ++
    "theorem law (n : Nat) : load (save n) = some n := by\n" ++
    "  simp [load, save, ByteArray.size]\n" ++
    "end Hmr\n"
  let counter :=
    "namespace Counter\n" ++
    "def increment (count : Nat) : Nat := count + 1\n" ++
    "end Counter\n"
  let laws :=
    "import Counter\n" ++
    "namespace Counter\n" ++
    "theorem increment_increases (count : Nat) : count < increment count :=\n" ++
    "  Nat.lt_succ_self count\n" ++
    "theorem increment_zero : increment 0 = 1 := rfl\n" ++
    "end Counter\n"
  let appLp :=
    "import CounterLaws\n" ++
    "import Hmr\n" ++
    "import LakeportStyle.App\n" ++
    "namespace App\n" ++
    "open Lakeport.Signals LakeportStyle\n" ++
    "abbrev V := StyledView Unit Unit\n" ++
    "def view (count : Nat) : V :=\n" ++
    "  <main class=\"lp-page\">\n" ++
    s!"    <h1 class=\"lp-title\">{title}</h1>\n" ++
    "    <p class=\"lp-count\">{toString count}</p>\n" ++
    "    <button class=\"lp-btn\" onClick={()}>Increment</button>\n" ++
    "  </main>\n" ++
    "def app : StyledApp Nat Empty Unit Unit Empty where\n" ++
    "  initial := fun _ => 0\n" ++
    "  view := view\n" ++
    "  handleEvent := fun count _ event => match event with\n" ++
    "    | \u27e8.click, _\u27e9 => some (Counter.increment count, [])\n" ++
    "    | _ => none\n" ++
    "  edit := fun _ _ _ => none\n" ++
    "  message := fun _ msg => nomatch msg\n" ++
    "  decodeNamed := fun _ _ => .error (.codec .badTag)\n" ++
    "  commandImage := fun _ cmd => nomatch cmd\n" ++
    "  appCommit := id\n" ++
    s!"  descriptor := \"{pkgName}/1\"\n" ++
    "end App\n"
  let appCss :=
    ".lp-page { padding: 32px; color: #18181b; background-color: #ffffff; font-family: system-ui, sans-serif; }\n" ++
    ".lp-title { font-size: 28px; font-weight: 700; margin-bottom: 16px; }\n" ++
    ".lp-count { font-size: 40px; font-weight: 700; color: #0f766e; margin-bottom: 20px; }\n" ++
    ".lp-btn { padding: 12px 20px; border-radius: 10px; background-color: #0f766e; color: #ffffff; font-weight: 600; }\n"
  let agentsMd :=
    s!"# {title} (Lakeport blank starter)\n\n" ++
    "Run `lakeport check .` to compile the app and verify all proofs.\n" ++
    "Run `lakeport build web .` to build compiled Lean Wasm.\n" ++
    "Run `lakeport dev .` for the live HMR development server.\n" ++
    "Run `lakeport docs` (`lakeport docs <slug>`, `lakeport docs api <Name>`, `lakeport docs search <query>`) for offline docs and API reference.\n" ++
    "Run `lakeport mcp --project .` for the agent MCP server.\n\n" ++
    "App code compiles and ships without proofs; `src/CounterLaws.lean` is included in the `blank` starter to demonstrate proof-gated HMR and can be removed if you do not need laws yet (`lakeport docs proofs-opt-in`).\n" ++
    "State transitions live in `src/Counter.lean`. Any `theorem` placed in `src/` is verified by `lakeport check` (no `sorry`, no axioms) and erased from the runtime bundle.\n"
  let base := #[
    ("lakefile.toml", lakefile),
    ("src/Hmr.lean", hmr),
    ("src/Counter.lean", counter),
    ("src/CounterLaws.lean", laws),
    ("src/App.lp", appLp),
    ("src/app.css", appCss),
    (".gitignore", commonGitignore),
    ("AGENTS.md", agentsMd)
  ]
  if tailwind then
    base.push ("src/tailwind.css", "@import \"tailwindcss\" source(none);\n@source \"./App.lp\";\n")
  else
    base

private def defaultFiles (pkgName title bundleId : String) (targets : Array String) (tailwind : Bool) :
    Array (String × String) :=
  let lakefile :=
    s!"name = \"{pkgName}\"\nversion = \"0.1.0\"\ndefaultTargets = [\"App\"]\n\n[[lean_lib]]\nname = \"App\"\nsrcDir = \"src\"\nroots = [\"App\"]\n\n[lakeport]\nentry = \"App\"\napp = \"App.app\"\ncss = \"src/app.css\"\noutDir = \"dist\"\nbundleId = \"{bundleId}\"\n" ++
    renderTargetSections title bundleId targets "#0f766e"
  let modelLean :=
    "namespace Model\n\n" ++
    "inductive Route where\n" ++
    "  | counter\n" ++
    "  | todos\n" ++
    "  deriving DecidableEq, Inhabited\n\n" ++
    "structure TodoItem where\n" ++
    "  id : Nat\n" ++
    "  title : String\n" ++
    "  done : Bool := false\n" ++
    "  deriving DecidableEq, Inhabited\n\n" ++
    "structure State where\n" ++
    "  route : Route := .counter\n" ++
    "  count : Nat := 0\n" ++
    "  todos : List TodoItem := [\n" ++
    "    { id := 1, title := \"Verify Lean proofs with lakeport check\", done := true },\n" ++
    "    { id := 2, title := \"Build WebAssembly bundle with lakeport build web\", done := false }\n" ++
    "  ]\n" ++
    "  nextId : Nat := 3\n" ++
    "  draft : String := \"\"\n" ++
    "  commit : Nat := 0\n" ++
    "  deriving DecidableEq, Inhabited\n\n" ++
    "def initial : State := {}\n\n" ++
    "def increment (s : State) : State :=\n" ++
    "  { s with count := s.count + 1, commit := s.commit + 1 }\n\n" ++
    "def decrement (s : State) : State :=\n" ++
    "  { s with count := s.count - 1, commit := s.commit + 1 }\n\n" ++
    "def resetCount (s : State) : State :=\n" ++
    "  { s with count := 0, commit := s.commit + 1 }\n\n" ++
    "def switchRoute (s : State) (r : Route) : State :=\n" ++
    "  { s with route := r, commit := s.commit + 1 }\n\n" ++
    "def setDraft (s : State) (text : String) : State :=\n" ++
    "  { s with draft := text, commit := s.commit + 1 }\n\n" ++
    "def addTodo (s : State) : State :=\n" ++
    "  let t := s.draft.trimAscii.toString\n" ++
    "  if t.isEmpty then s\n" ++
    "  else\n" ++
    "    let item : TodoItem := { id := s.nextId, title := t, done := false }\n" ++
    "    { s with todos := s.todos ++ [item], nextId := s.nextId + 1, draft := \"\", commit := s.commit + 1 }\n\n" ++
    "def toggleTodo (s : State) (id : Nat) : State :=\n" ++
    "  let next := s.todos.map fun t => if t.id == id then { t with done := !t.done } else t\n" ++
    "  { s with todos := next, commit := s.commit + 1 }\n\n" ++
    "def removeTodo (s : State) (id : Nat) : State :=\n" ++
    "  let next := s.todos.filter fun t => t.id != id\n" ++
    "  { s with todos := next, commit := s.commit + 1 }\n\n" ++
    "def completedCount : List TodoItem → Nat\n" ++
    "  | [] => 0\n" ++
    "  | t :: ts => (if t.done then 1 else 0) + completedCount ts\n\n" ++
    "def routePath : Route → String\n" ++
    "  | .counter => \"/\"\n" ++
    "  | .todos => \"/todos\"\n\n" ++
    "end Model\n"
  let lawsLean :=
    "import Model\n" ++
    "namespace Model\n\n" ++
    "theorem increment_increases (s : State) : s.count < (increment s).count :=\n" ++
    "  Nat.lt_succ_self s.count\n\n" ++
    "theorem resetCount_zero (s : State) : (resetCount s).count = 0 :=\n" ++
    "  rfl\n\n" ++
    "theorem toggleTodo_preserves_length (s : State) (id : Nat) :\n" ++
    "    (toggleTodo s id).todos.length = s.todos.length := by\n" ++
    "  simp [toggleTodo]\n\n" ++
    "theorem completedCount_le_length : ∀ items : List TodoItem, completedCount items ≤ items.length\n" ++
    "  | [] => Nat.le_refl 0\n" ++
    "  | t :: ts => by\n" ++
    "    have ih := completedCount_le_length ts\n" ++
    "    cases h : t.done with\n" ++
    "    | false =>\n" ++
    "      simp [completedCount, h]\n" ++
    "      omega\n" ++
    "    | true =>\n" ++
    "      simp [completedCount, h]\n" ++
    "      omega\n\n" ++
    "end Model\n"
  let appLp :=
    "import Model\n" ++
    "import LakeportStyle.App\n" ++
    "import LakeportRouter\n" ++
    "namespace App\n" ++
    "open Lakeport.Signals LakeportStyle LakeportRouter Model\n\n" ++
    "inductive Event where\n" ++
    "  | go (r : Route)\n" ++
    "  | inc\n" ++
    "  | dec\n" ++
    "  | reset\n" ++
    "  | addTodo\n" ++
    "  | toggleTodo (id : Nat)\n" ++
    "  | removeTodo (id : Nat)\n\n" ++
    "inductive Field where\n" ++
    "  | todoDraft\n\n" ++
    "abbrev V := StyledView Event Field\n\n" ++
    "def tabs (s : State) : List (TabItem Event) := [\n" ++
    "  { key := 0, label := \"Counter\", badge := some (toString s.count), active := s.route == .counter, onPress := .go .counter },\n" ++
    "  { key := 1, label := \"Todos\", badge := some s!\"{completedCount s.todos}/{s.todos.length}\", active := s.route == .todos, onPress := .go .todos }\n" ++
    "]\n\n" ++
    "def counterView (s : State) : V :=\n" ++
    "  <section class=\"rounded-xl bg-white p-6 shadow-md flex flex-col gap-4\">\n" ++
    "    <p class=\"text-sm font-semibold text-teal-700\">Verified Counter</p>\n" ++
    "    <p class=\"text-4xl font-bold text-stone-900\">{toString s.count}</p>\n" ++
    "    <div class=\"flex gap-3\">\n" ++
    "      <button class=\"rounded-lg bg-teal-600 px-4 py-2 text-white font-semibold\" onClick={.inc}>+ Increment</button>\n" ++
    "      <button class=\"rounded-lg bg-stone-200 px-4 py-2 text-stone-900 font-semibold\" onClick={.dec}>- Decrement</button>\n" ++
    "      <button class=\"rounded-lg border border-stone-300 px-4 py-2 text-stone-700\" onClick={.reset}>Reset</button>\n" ++
    "    </div>\n" ++
    "  </section>\n\n" ++
    "def todoRow (t : TodoItem) : KeyedView Event Field :=\n" ++
    "  <div key={t.id} class=\"flex items-center justify-between gap-3 rounded-lg border border-stone-200 p-3\">\n" ++
    "    <button class=\"text-left font-medium text-stone-900\" data-done={t.done} onClick={.toggleTodo t.id}>\n" ++
    "      {(if t.done then \"[x] \" else \"[ ] \") ++ t.title}\n" ++
    "    </button>\n" ++
    "    <button class=\"rounded-md bg-stone-100 px-3 py-1 text-sm text-stone-600\" onClick={.removeTodo t.id}>Remove</button>\n" ++
    "  </div>\n\n" ++
    "def todosView (s : State) : V :=\n" ++
    "  <section class=\"rounded-xl bg-white p-6 shadow-md flex flex-col gap-4\">\n" ++
    "    <div class=\"flex gap-3\">\n" ++
    "      <input class=\"flex-1 rounded-lg border border-stone-300 px-3 py-2\" label=\"New todo\" placeholder=\"Add a verified task...\" value={s.draft} field={.todoDraft} />\n" ++
    "      <button class=\"rounded-lg bg-teal-600 px-4 py-2 text-white font-semibold\" onClick={.addTodo}>Add</button>\n" ++
    "    </div>\n" ++
    "    <div class=\"flex flex-col gap-2\">\n" ++
    "      {s.todos.map todoRow}\n" ++
    "      {showIf s.todos.isEmpty <p class=\"text-sm text-stone-500\">No tasks yet. Add one above.</p>}\n" ++
    "    </div>\n" ++
    "  </section>\n\n" ++
    "def view (s : State) : V :=\n" ++
    "  <RouterShell url={routePath s.route} canBack={false}>\n" ++
    "    <main class=\"min-h-screen bg-stone-100 p-8\">\n" ++
    "      <div class=\"mx-auto max-w-2xl flex flex-col gap-6\">\n" ++
    "        <header class=\"flex flex-col gap-2\">\n" ++
    s!"          <h1 class=\"text-2xl font-bold text-stone-900\">{title}</h1>\n" ++
    "          <p class=\"text-sm text-stone-600\">Compiled Lean 4.35 Wasm + LakeportRouter + Tailwind CSS v4</p>\n" ++
    "        </header>\n" ++
    "        {NavTabs (tabs s)}\n" ++
    "        {match s.route with\n" ++
    "         | .counter => counterView s\n" ++
    "         | .todos => todosView s}\n" ++
    "      </div>\n" ++
    "    </main>\n" ++
    "  </RouterShell>\n\n" ++
    "def app : StyledApp State Empty Event Field Empty where\n" ++
    "  initial := fun _ => Model.initial\n" ++
    "  view := view\n" ++
    "  handleEvent := fun s ev event => match event with\n" ++
    "    | \u27e8.click, _\u27e9 =>\n" ++
    "      match ev with\n" ++
    "      | .go r => some (switchRoute s r, [])\n" ++
    "      | .inc => some (increment s, [])\n" ++
    "      | .dec => some (decrement s, [])\n" ++
    "      | .reset => some (resetCount s, [])\n" ++
    "      | .addTodo => some (addTodo s, [])\n" ++
    "      | .toggleTodo id => some (toggleTodo s id, [])\n" ++
    "      | .removeTodo id => some (removeTodo s id, [])\n" ++
    "    | _ => none\n" ++
    "  edit := fun s field text => match field with\n" ++
    "    | .todoDraft => some (setDraft s text, [])\n" ++
    "  message := fun _ msg => nomatch msg\n" ++
    "  decodeNamed := fun _ _ => .error (.codec .badTag)\n" ++
    "  commandImage := fun _ cmd => nomatch cmd\n" ++
    "  appCommit := fun s => s.commit\n" ++
    s!"  descriptor := \"{pkgName}/1\"\n" ++
    "end App\n"
  let tailwindCss :=
    "@import \"tailwindcss\" source(none);\n" ++
    "@source \"./App.lp\";\n" ++
    "@custom-variant dark (&:where([data-theme=dark], [data-theme=dark] *));\n"
  let appCss :=
    "/* Compiled Tailwind v4 utility rules for starter classes (regenerate via tailwindcss -i src/tailwind.css -o src/app.css) */\n" ++
    "body { margin: 0; font-family: system-ui, -apple-system, sans-serif; }\n" ++
    ".min-h-screen { min-height: 100vh; }\n" ++
    ".mx-auto { margin-left: auto; margin-right: auto; }\n" ++
    ".max-w-2xl { max-width: 672px; }\n" ++
    ".flex { display: flex; }\n" ++
    ".flex-1 { flex: 1; }\n" ++
    ".flex-col { flex-direction: column; }\n" ++
    ".items-center { align-items: center; }\n" ++
    ".justify-between { justify-content: space-between; }\n" ++
    ".gap-2 { gap: 8px; }\n" ++
    ".gap-3 { gap: 12px; }\n" ++
    ".gap-4 { gap: 16px; }\n" ++
    ".gap-6 { gap: 24px; }\n" ++
    ".p-3 { padding: 12px; }\n" ++
    ".p-6 { padding: 24px; }\n" ++
    ".p-8 { padding: 32px; }\n" ++
    ".px-3 { padding-left: 12px; padding-right: 12px; }\n" ++
    ".px-4 { padding-left: 16px; padding-right: 16px; }\n" ++
    ".py-1 { padding-top: 4px; padding-bottom: 4px; }\n" ++
    ".py-2 { padding-top: 8px; padding-bottom: 8px; }\n" ++
    ".rounded-md { border-radius: 6px; }\n" ++
    ".rounded-lg { border-radius: 8px; }\n" ++
    ".rounded-xl { border-radius: 12px; }\n" ++
    ".border { border-width: 1px; border-style: solid; }\n" ++
    ".border-stone-200 { border-color: #e7e5e4; }\n" ++
    ".border-stone-300 { border-color: #d6d3d1; }\n" ++
    ".bg-white { background-color: #ffffff; }\n" ++
    ".bg-stone-100 { background-color: #f5f5f4; }\n" ++
    ".bg-stone-200 { background-color: #e7e5e4; }\n" ++
    ".bg-teal-600 { background-color: #0d9488; }\n" ++
    ".text-white { color: #ffffff; }\n" ++
    ".text-stone-500 { color: #78716c; }\n" ++
    ".text-stone-600 { color: #57534e; }\n" ++
    ".text-stone-700 { color: #44403c; }\n" ++
    ".text-stone-900 { color: #1c1917; }\n" ++
    ".text-teal-700 { color: #0f766e; }\n" ++
    ".text-left { text-align: left; }\n" ++
    ".text-sm { font-size: 14px; line-height: 20px; }\n" ++
    ".text-2xl { font-size: 24px; line-height: 32px; }\n" ++
    ".text-4xl { font-size: 36px; line-height: 40px; }\n" ++
    ".font-medium { font-weight: 500; }\n" ++
    ".font-semibold { font-weight: 600; }\n" ++
    ".font-bold { font-weight: 700; }\n" ++
    ".shadow-md { box-shadow: 0 4px 6px -1px rgba(0, 0, 0, 0.1), 0 2px 4px -2px rgba(0, 0, 0, 0.1); }\n" ++
    "[data-done=\"true\"] { text-decoration: line-through; color: #78716c; }\n"
  let agentsMd :=
    s!"# {title} (Lakeport default starter)\n\n" ++
    "## Commands\n" ++
    "- `lakeport check .`: compile `.lp` and `.lean` modules under `src/`\n" ++
    "- `lakeport build web .`: build compiled Lean WebAssembly bundle\n" ++
    "- `lakeport dev .`: run live HMR development server + MCP endpoint\n" ++
    "- `lakeport docs`: offline cookbook (`lakeport docs <slug>`), chapters, search, and Lean API reference (`lakeport docs api <Name>`)\n" ++
    "- `lakeport doctor`: verify toolchain and target readiness\n\n" ++
    "## Optional proofs\n" ++
    "App code compiles and ships without proofs; add laws later (`lakeport docs proofs-opt-in`).\n" ++
    "State transitions live in `src/Model.lean`. Optional starter proofs live outside `src/` in `laws/AppLaws.lean` (not compiled by default).\n" ++
    "To enable them, copy `laws/AppLaws.lean` into `src/AppLaws.lean` and run `lakeport check .` (no `sorry`, no extra axioms; proofs erase to 0 bytes at codegen).\n"
  let base := #[
    ("lakefile.toml", lakefile),
    ("src/Model.lean", modelLean),
    ("laws/AppLaws.lean", lawsLean),
    ("src/App.lp", appLp),
    ("src/app.css", appCss),
    (".gitignore", commonGitignore),
    ("AGENTS.md", agentsMd)
  ]
  if tailwind then base.push ("src/tailwind.css", tailwindCss) else base

private def shadcnFiles (pkgName title bundleId : String) (targets : Array String) (tailwind : Bool) :
    Array (String × String) :=
  let lakefile :=
    s!"name = \"{pkgName}\"\nversion = \"0.1.0\"\ndefaultTargets = [\"App\"]\n\n[[lean_lib]]\nname = \"App\"\nsrcDir = \"src\"\nroots = [\"App\"]\n\n[lakeport]\nentry = \"App\"\napp = \"App.app\"\nhmrSave = \"Hmr.save\"\nhmrLoad = \"Hmr.load\"\nhmrLaw = \"Hmr.law\"\ncss = \"src/app.css\"\noutDir = \"dist\"\nbundleId = \"{bundleId}\"\n" ++
    renderTargetSections title bundleId targets "#18181b"
  let themeLean :=
    "namespace Theme\n\n" ++
    "structure State where\n" ++
    "  dark : Bool := false\n" ++
    "  alertsEnabled : Bool := true\n" ++
    "  count : Nat := 0\n" ++
    "  deriving DecidableEq, Inhabited\n\n" ++
    "def toggleDark (s : State) : State := { s with dark := !s.dark }\n" ++
    "def toggleAlerts (s : State) : State := { s with alertsEnabled := !s.alertsEnabled }\n" ++
    "def increment (s : State) : State := { s with count := s.count + 1 }\n" ++
    "def reset (s : State) : State := { s with count := 0 }\n\n" ++
    "end Theme\n"
  let lawsLean :=
    "import Theme\n" ++
    "namespace Theme\n\n" ++
    "theorem toggleDark_involutive (s : State) : toggleDark (toggleDark s) = s := by\n" ++
    "  cases s with\n" ++
    "  | mk d a c =>\n" ++
    "    cases d <;> rfl\n\n" ++
    "theorem toggleAlerts_involutive (s : State) : toggleAlerts (toggleAlerts s) = s := by\n" ++
    "  cases s with\n" ++
    "  | mk d a c =>\n" ++
    "    cases a <;> rfl\n\n" ++
    "theorem increment_increases (s : State) : s.count < (increment s).count :=\n" ++
    "  Nat.lt_succ_self s.count\n\n" ++
    "end Theme\n"
  let hmrLean :=
    "import Theme\n" ++
    "namespace Hmr\n" ++
    "open Theme\n\n" ++
    "def save (s : State) : ByteArray :=\n" ++
    "  let flags : UInt8 := (if s.dark then 1 else 0) + (if s.alertsEnabled then 2 else 0)\n" ++
    "  \u27e8(flags :: List.replicate s.count 0).toArray\u27e9\n\n" ++
    "def load (b : ByteArray) : Option State :=\n" ++
    "  match b.data.toList with\n" ++
    "  | flags :: rest =>\n" ++
    "    let s : State := {\n" ++
    "      dark := (flags &&& 1) != 0\n" ++
    "      alertsEnabled := (flags &&& 2) != 0\n" ++
    "      count := rest.length\n" ++
    "    }\n" ++
    "    if b.data == (save s).data then some s else none\n" ++
    "  | [] => none\n\n" ++
    "theorem law (s : State) : load (save s) = some s := by\n" ++
    "  cases s with\n" ++
    "  | mk d a c =>\n" ++
    "    cases d <;> cases a <;> simp [load, save] <;> decide\n\n" ++
    "end Hmr\n"
  let appLp :=
    "import Theme\n" ++
    "import Hmr\n" ++
    "import LakeportStyle.App\n" ++
    "namespace App\n" ++
    "open Lakeport.Signals LakeportStyle Theme\n\n" ++
    "inductive Event where\n" ++
    "  | toggleDark\n" ++
    "  | toggleAlerts\n" ++
    "  | inc\n" ++
    "  | reset\n\n" ++
    "abbrev V := StyledView Event Unit\n\n" ++
    "def view (s : State) : V :=\n" ++
    "  <main class=\"min-h-screen bg-background text-foreground p-8\" data-theme={if s.dark then \"dark\" else \"light\"}>\n" ++
    "    <div class=\"mx-auto max-w-xl flex flex-col gap-6\">\n" ++
    "      <header class=\"flex items-center justify-between\">\n" ++
    "        <div>\n" ++
    s!"          <h1 class=\"text-2xl font-semibold\">{title}</h1>\n" ++
    "          <p class=\"text-sm text-muted-foreground\">Tailwind v4 with semantic design tokens</p>\n" ++
    "        </div>\n" ++
    "        <button class=\"btn btn-outline\" onClick={.toggleDark}>{if s.dark then \"Light mode\" else \"Dark mode\"}</button>\n" ++
    "      </header>\n" ++
    "      <section class=\"card flex flex-col gap-4\">\n" ++
    "        <div class=\"flex items-center justify-between\">\n" ++
    "          <span class=\"badge badge-secondary\">{\"Theme: \" ++ (if s.dark then \"dark\" else \"light\")}</span>\n" ++
    "          <span class=\"badge badge-primary\">{\"Alerts: \" ++ (if s.alertsEnabled then \"on\" else \"off\")}</span>\n" ++
    "        </div>\n" ++
    "        <p class=\"text-4xl font-bold\">{toString s.count}</p>\n" ++
    "        <div class=\"flex gap-3\">\n" ++
    "          <button class=\"btn btn-primary\" onClick={.inc}>Primary Action</button>\n" ++
    "          <button class=\"btn btn-secondary\" onClick={.toggleAlerts}>Toggle Alerts</button>\n" ++
    "          <button class=\"btn btn-destructive\" onClick={.reset}>Reset</button>\n" ++
    "        </div>\n" ++
    "      </section>\n" ++
    "    </div>\n" ++
    "  </main>\n\n" ++
    "def app : StyledApp State Empty Event Unit Empty where\n" ++
    "  initial := fun _ => {}\n" ++
    "  view := view\n" ++
    "  handleEvent := fun s ev event => match event with\n" ++
    "    | \u27e8.click, _\u27e9 =>\n" ++
    "      match ev with\n" ++
    "      | .toggleDark => some (toggleDark s, [])\n" ++
    "      | .toggleAlerts => some (toggleAlerts s, [])\n" ++
    "      | .inc => some (increment s, [])\n" ++
    "      | .reset => some (reset s, [])\n" ++
    "    | _ => none\n" ++
    "  edit := fun _ _ _ => none\n" ++
    "  message := fun _ msg => nomatch msg\n" ++
    "  decodeNamed := fun _ _ => .error (.codec .badTag)\n" ++
    "  commandImage := fun _ cmd => nomatch cmd\n" ++
    "  appCommit := fun s => s.count\n" ++
    s!"  descriptor := \"{pkgName}/1\"\n" ++
    "end App\n"
  let tailwindCss :=
    "@import \"tailwindcss\" source(none);\n" ++
    "@source \"./App.lp\";\n" ++
    "@custom-variant dark (&:where([data-theme=dark], [data-theme=dark] *));\n\n" ++
    "@theme inline {\n" ++
    "  --color-background: var(--background);\n" ++
    "  --color-foreground: var(--foreground);\n" ++
    "  --color-card: var(--card);\n" ++
    "  --color-card-foreground: var(--card-foreground);\n" ++
    "  --color-primary: var(--primary);\n" ++
    "  --color-primary-foreground: var(--primary-foreground);\n" ++
    "  --color-secondary: var(--secondary);\n" ++
    "  --color-secondary-foreground: var(--secondary-foreground);\n" ++
    "  --color-muted: var(--muted);\n" ++
    "  --color-muted-foreground: var(--muted-foreground);\n" ++
    "  --color-destructive: var(--destructive);\n" ++
    "  --color-border: var(--border);\n" ++
    "  --radius-lg: var(--radius);\n" ++
    "}\n"
  let appCss :=
    ":root {\n" ++
    "  --background: #ffffff;\n" ++
    "  --foreground: #09090b;\n" ++
    "  --card: #ffffff;\n" ++
    "  --card-foreground: #09090b;\n" ++
    "  --primary: #18181b;\n" ++
    "  --primary-foreground: #fafafa;\n" ++
    "  --secondary: #f4f4f5;\n" ++
    "  --secondary-foreground: #18181b;\n" ++
    "  --muted: #f4f4f5;\n" ++
    "  --muted-foreground: #71717a;\n" ++
    "  --destructive: #dc2626;\n" ++
    "  --destructive-foreground: #fafafa;\n" ++
    "  --border: #e4e4e7;\n" ++
    "  --radius: 10px;\n" ++
    "}\n" ++
    "[data-theme=\"dark\"] {\n" ++
    "  --background: #09090b;\n" ++
    "  --foreground: #fafafa;\n" ++
    "  --card: #18181b;\n" ++
    "  --card-foreground: #fafafa;\n" ++
    "  --primary: #fafafa;\n" ++
    "  --primary-foreground: #18181b;\n" ++
    "  --secondary: #27272a;\n" ++
    "  --secondary-foreground: #fafafa;\n" ++
    "  --muted: #27272a;\n" ++
    "  --muted-foreground: #a1a1aa;\n" ++
    "  --destructive: #ef4444;\n" ++
    "  --destructive-foreground: #fafafa;\n" ++
    "  --border: #27272a;\n" ++
    "}\n" ++
    "body { margin: 0; font-family: system-ui, -apple-system, sans-serif; }\n" ++
    ".min-h-screen { min-height: 100vh; }\n" ++
    ".mx-auto { margin-left: auto; margin-right: auto; }\n" ++
    ".max-w-xl { max-width: 576px; }\n" ++
    ".flex { display: flex; }\n" ++
    ".flex-col { flex-direction: column; }\n" ++
    ".items-center { align-items: center; }\n" ++
    ".justify-between { justify-content: space-between; }\n" ++
    ".gap-3 { gap: 12px; }\n" ++
    ".gap-4 { gap: 16px; }\n" ++
    ".gap-6 { gap: 24px; }\n" ++
    ".p-8 { padding: 32px; }\n" ++
    ".bg-background { background-color: var(--background); }\n" ++
    ".text-foreground { color: var(--foreground); }\n" ++
    ".text-muted-foreground { color: var(--muted-foreground); }\n" ++
    ".text-sm { font-size: 14px; line-height: 20px; }\n" ++
    ".text-2xl { font-size: 24px; line-height: 32px; }\n" ++
    ".text-4xl { font-size: 36px; line-height: 40px; }\n" ++
    ".font-semibold { font-weight: 600; }\n" ++
    ".font-bold { font-weight: 700; }\n" ++
    ".card { background-color: var(--card); color: var(--card-foreground); border: 1px solid var(--border); border-radius: var(--radius); padding: 24px; }\n" ++
    ".badge { padding: 4px 10px; border-radius: 9999px; font-size: 12px; font-weight: 600; }\n" ++
    ".badge-primary { background-color: var(--primary); color: var(--primary-foreground); }\n" ++
    ".badge-secondary { background-color: var(--secondary); color: var(--secondary-foreground); }\n" ++
    ".btn { padding: 10px 16px; border-radius: 8px; font-size: 14px; font-weight: 600; border: 1px solid transparent; }\n" ++
    ".btn-primary { background-color: var(--primary); color: var(--primary-foreground); }\n" ++
    ".btn-secondary { background-color: var(--secondary); color: var(--secondary-foreground); }\n" ++
    ".btn-outline { background-color: transparent; color: var(--foreground); border-color: var(--border); }\n" ++
    ".btn-destructive { background-color: var(--destructive); color: var(--destructive-foreground); }\n"
  let agentsMd :=
    s!"# {title} (Lakeport Tailwind starter)\n\n" ++
    "Prewired for Tailwind CSS v4 with semantic design tokens (`--background`, `--card`, `--primary`, `--secondary`, `--destructive`, `--border`).\n" ++
    "Run `lakeport check .`, `lakeport build web .`, `lakeport dev .`, or `lakeport docs <slug>` / `lakeport docs api <Name>` for offline docs.\n\n" ++
    "## Optional proofs\n" ++
    "App code compiles and ships without proofs; add laws later (`lakeport docs proofs-opt-in`).\n" ++
    "Optional starter proofs live in `laws/ThemeLaws.lean` (not compiled by default); copy into `src/ThemeLaws.lean` to enable them.\n"
  let base := #[
    ("lakefile.toml", lakefile),
    ("src/Theme.lean", themeLean),
    ("laws/ThemeLaws.lean", lawsLean),
    ("src/Hmr.lean", hmrLean),
    ("src/App.lp", appLp),
    ("src/app.css", appCss),
    (".gitignore", commonGitignore),
    ("AGENTS.md", agentsMd)
  ]
  if tailwind then base.push ("src/tailwind.css", tailwindCss) else base

private def mobileFiles (pkgName title bundleId : String) (targets : Array String) (tailwind : Bool) :
    Array (String × String) :=
  let lakefile :=
    s!"name = \"{pkgName}\"\nversion = \"0.1.0\"\ndefaultTargets = [\"App\"]\n\n[[lean_lib]]\nname = \"App\"\nsrcDir = \"src\"\nroots = [\"App\"]\n\n# Uncomment to auto-link first-party native device plugins:\n# [[require]]\n# name = \"lakeport-plugin-media-device\"\n# path = \"../packages/lakeport-plugin-media-device\"\n\n[lakeport]\nentry = \"App\"\napp = \"App.app\"\ncss = \"src/app.css\"\noutDir = \"dist\"\nbundleId = \"{bundleId}\"\n" ++
    renderTargetSections title bundleId targets "#0f172a"
  let routesLean :=
    "import LakeportRouter\n" ++
    "namespace MobileRoutes\n" ++
    "open LakeportRouter\n\n" ++
    "inductive Route where\n" ++
    "  | home\n" ++
    "  | activity\n" ++
    "  | settings\n" ++
    "  | detail (itemId : Nat)\n" ++
    "  deriving DecidableEq, Inhabited\n\n" ++
    "def routeUrl : Route → String\n" ++
    "  | .home => \"/\"\n" ++
    "  | .activity => \"/activity\"\n" ++
    "  | .settings => \"/settings\"\n" ++
    "  | .detail id => s!\"/item/{id}\"\n\n" ++
    "structure NativeCapability where\n" ++
    "  id : Nat\n" ++
    "  name : String\n" ++
    "  plugin : String\n" ++
    "  status : String\n" ++
    "  deriving DecidableEq, Inhabited\n\n" ++
    "def defaultCapabilities : List NativeCapability := [\n" ++
    "  { id := 1, name := \"Camera & Media\", plugin := \"lakeport-plugin-media-device\", status := \"scaffolded\" },\n" ++
    "  { id := 2, name := \"HTTP & WebSocket Transport\", plugin := \"lakeport-plugin-transport\", status := \"scaffolded\" },\n" ++
    "  { id := 3, name := \"Safe Area & Back Navigation\", plugin := \"lakeport-router\", status := \"active\" }\n" ++
    "]\n\n" ++
    "structure State where\n" ++
    "  router : RouterState Route := RouterState.ofRoot .home\n" ++
    "  notifications : Nat := 2\n" ++
    "  hapticsEnabled : Bool := true\n" ++
    "  commit : Nat := 0\n" ++
    "  deriving DecidableEq, Inhabited\n\n" ++
    "def switchTab (s : State) (r : Route) : State :=\n" ++
    "  { s with router := s.router.switchTab r, commit := s.commit + 1 }\n\n" ++
    "def openDetail (s : State) (id : Nat) : State :=\n" ++
    "  { s with router := s.router.push (.detail id), commit := s.commit + 1 }\n\n" ++
    "def goBack (s : State) : State :=\n" ++
    "  { s with router := s.router.applyBack, commit := s.commit + 1 }\n\n" ++
    "def toggleHaptics (s : State) : State :=\n" ++
    "  { s with hapticsEnabled := !s.hapticsEnabled, commit := s.commit + 1 }\n\n" ++
    "end MobileRoutes\n"
  let lawsLean :=
    "import MobileRoutes\n" ++
    "namespace MobileRoutes\n" ++
    "open LakeportRouter\n\n" ++
    "theorem switchTab_clears_stack (s : State) (r : Route) :\n" ++
    "    (switchTab s r).router.pushed = [] :=\n" ++
    "  rfl\n\n" ++
    "theorem openDetail_enables_back (s : State) (id : Nat) :\n" ++
    "    (openDetail s id).router.canGoBack = true := by\n" ++
    "  simp [openDetail, RouterState.push, RouterState.canGoBack]\n\n" ++
    "theorem toggleHaptics_involutive (s : State) :\n" ++
    "    (toggleHaptics (toggleHaptics s)).hapticsEnabled = s.hapticsEnabled := by\n" ++
    "  cases h : s.hapticsEnabled <;> simp [toggleHaptics, h]\n\n" ++
    "end MobileRoutes\n"
  let appLp :=
    "import MobileRoutes\n" ++
    "import LakeportStyle.App\n" ++
    "import LakeportRouter\n" ++
    "namespace App\n" ++
    "open Lakeport.Signals LakeportStyle LakeportRouter MobileRoutes\n\n" ++
    "inductive Event where\n" ++
    "  | tab (r : Route)\n" ++
    "  | openDetail (id : Nat)\n" ++
    "  | back\n" ++
    "  | toggleHaptics\n\n" ++
    "abbrev V := StyledView Event Unit\n\n" ++
    "def bottomTabs (s : State) : List (TabItem Event) := [\n" ++
    "  { key := 0, label := \"Home\", badge := none, active := s.router.root.route == .home, onPress := .tab .home },\n" ++
    "  { key := 1, label := \"Activity\", badge := some (toString s.notifications), active := s.router.root.route == .activity, onPress := .tab .activity },\n" ++
    "  { key := 2, label := \"Settings\", badge := none, active := s.router.root.route == .settings, onPress := .tab .settings }\n" ++
    "]\n\n" ++
    "def capabilityCard (c : NativeCapability) : KeyedView Event Unit :=\n" ++
    "  <div key={c.id} id={s!\"mobile-capability-{c.id}\"} data-testid={s!\"mobile-capability-{c.id}\"} aria-label={s!\"mobile-capability-{c.id}\"} class=\"mobile-card flex items-center justify-between\">\n" ++
    "    <div class=\"flex flex-col gap-1\">\n" ++
    "      <span class=\"font-semibold text-slate-900\">{c.name}</span>\n" ++
    "      <span class=\"text-xs text-slate-500\">{c.plugin}</span>\n" ++
    "    </div>\n" ++
    "    <span class=\"pill\">{c.status}</span>\n" ++
    "  </div>\n\n" ++
    "def bodyView (s : State) : V :=\n" ++
    "  match s.router.activeRoute with\n" ++
    "  | .home =>\n" ++
    "    <section class=\"flex flex-col gap-4\">\n" ++
    "      <div class=\"mobile-card flex flex-col gap-3\">\n" ++
    s!"        <h2 id=\"mobile-home-title\" data-testid=\"mobile-home-title\" aria-label=\"mobile-home-title\" class=\"text-lg font-bold text-slate-900\">Welcome to {title}</h2>\n" ++
    "        <p class=\"text-sm text-slate-600\">Safe-area aware mobile shell with verified navigation stack and native plugin bridge scaffold.</p>\n" ++
    "        <button class=\"touch-btn\" onClick={.openDetail 1}>Open Detail Screen</button>\n" ++
    "      </div>\n" ++
    "      {defaultCapabilities.map capabilityCard}\n" ++
    "    </section>\n" ++
    "  | .activity =>\n" ++
    "    <section class=\"flex flex-col gap-3\">\n" ++
    "      <div class=\"mobile-card flex items-center justify-between\">\n" ++
    "        <span class=\"font-semibold text-slate-900\">Pending Alerts</span>\n" ++
    "        <span class=\"pill\">{toString s.notifications}</span>\n" ++
    "      </div>\n" ++
    "      <button class=\"touch-btn\" onClick={.openDetail 2}>Inspect Latest Event</button>\n" ++
    "    </section>\n" ++
    "  | .settings =>\n" ++
    "    <section class=\"mobile-card flex flex-col gap-4\">\n" ++
    "      <div class=\"flex items-center justify-between\">\n" ++
    "        <span class=\"font-semibold text-slate-900\">Haptic Feedback</span>\n" ++
    "        <span class=\"pill\">{if s.hapticsEnabled then \"Enabled\" else \"Muted\"}</span>\n" ++
    "      </div>\n" ++
    "      <button class=\"touch-btn\" onClick={.toggleHaptics}>Toggle Haptics</button>\n" ++
    "    </section>\n" ++
    "  | .detail id =>\n" ++
    "    <section class=\"mobile-card flex flex-col gap-3\">\n" ++
    "      <h2 class=\"text-lg font-bold text-slate-900\">{\"Detail #\" ++ toString id}</h2>\n" ++
    "      <p class=\"text-sm text-slate-600\">Pushed onto LakeportRouter stack. Back navigation pops cleanly.</p>\n" ++
    "      <button class=\"touch-btn\" onClick={.back}>Back</button>\n" ++
    "    </section>\n\n" ++
    "def view (s : State) : V :=\n" ++
    "  <RouterShell url={routeUrl s.router.activeRoute} canBack={s.router.canGoBack}>\n" ++
    "    <main class=\"mobile-shell\">\n" ++
    "      <div class=\"safe-top\">{StackHeader \"" ++ title ++ "\" (routeUrl s.router.activeRoute) s.router.canGoBack \"Back\" .back}</div>\n" ++
    "      <div class=\"mobile-content\">{bodyView s}</div>\n" ++
    "      <footer id=\"mobile-tab-bar\" data-testid=\"mobile-tab-bar\" role=\"navigation\" aria-label=\"mobile-tab-bar\" class=\"safe-bottom\">{NavTabs (bottomTabs s)}</footer>\n" ++
    "    </main>\n" ++
    "  </RouterShell>\n\n" ++
    "def app : StyledApp State Empty Event Unit Empty where\n" ++
    "  initial := fun _ => {}\n" ++
    "  view := view\n" ++
    "  handleEvent := fun s ev event => match event with\n" ++
    "    | \u27e8.click, _\u27e9 =>\n" ++
    "      match ev with\n" ++
    "      | .tab r => some (switchTab s r, [])\n" ++
    "      | .openDetail id => some (openDetail s id, [])\n" ++
    "      | .back => some (goBack s, [])\n" ++
    "      | .toggleHaptics => some (toggleHaptics s, [])\n" ++
    "    | _ => none\n" ++
    "  edit := fun _ _ _ => none\n" ++
    "  message := fun _ msg => nomatch msg\n" ++
    "  decodeNamed := fun _ _ => .error (.codec .badTag)\n" ++
    "  commandImage := fun _ cmd => nomatch cmd\n" ++
    "  appCommit := fun s => s.commit\n" ++
    s!"  descriptor := \"{pkgName}/1\"\n" ++
    "end App\n"
  let tailwindCss :=
    "@import \"tailwindcss\" source(none);\n" ++
    "@source \"./App.lp\";\n"
  let appCss :=
    "body { margin: 0; background-color: #f8fafc; font-family: system-ui, -apple-system, sans-serif; }\n" ++
    ".mobile-shell { min-height: 100vh; display: flex; flex-direction: column; max-width: 480px; margin-left: auto; margin-right: auto; background-color: #f8fafc; }\n" ++
    ".safe-top { padding-top: env(safe-area-inset-top, 16px); padding-left: 16px; padding-right: 16px; background-color: #ffffff; border-bottom: 1px solid #e2e8f0; }\n" ++
    ".mobile-content { flex: 1; padding: 16px; }\n" ++
    ".safe-bottom { padding-bottom: env(safe-area-inset-bottom, 16px); padding-left: 12px; padding-right: 12px; padding-top: 8px; background-color: #ffffff; border-top: 1px solid #e2e8f0; }\n" ++
    ".mobile-card { background-color: #ffffff; border: 1px solid #e2e8f0; border-radius: 14px; padding: 16px; }\n" ++
    ".touch-btn { min-height: 44px; padding: 12px 16px; border-radius: 12px; background-color: #0f172a; color: #ffffff; font-weight: 600; }\n" ++
    ".pill { padding: 4px 10px; border-radius: 9999px; background-color: #e2e8f0; color: #0f172a; font-size: 12px; font-weight: 600; }\n" ++
    ".flex { display: flex; }\n" ++
    ".flex-col { flex-direction: column; }\n" ++
    ".items-center { align-items: center; }\n" ++
    ".justify-between { justify-content: space-between; }\n" ++
    ".gap-1 { gap: 4px; }\n" ++
    ".gap-3 { gap: 12px; }\n" ++
    ".gap-4 { gap: 16px; }\n" ++
    ".text-xs { font-size: 12px; line-height: 16px; }\n" ++
    ".text-sm { font-size: 14px; line-height: 20px; }\n" ++
    ".text-lg { font-size: 18px; line-height: 24px; }\n" ++
    ".font-semibold { font-weight: 600; }\n" ++
    ".font-bold { font-weight: 700; }\n" ++
    ".text-slate-500 { color: #64748b; }\n" ++
    ".text-slate-600 { color: #475569; }\n" ++
    ".text-slate-900 { color: #0f172a; }\n"
  let agentsMd :=
    s!"# {title} (Lakeport mobile starter)\n\n" ++
    "Targets: Web, Android, iOS.\n" ++
    "- `lakeport check .`: compile `.lp` and `.lean` modules under `src/`\n" ++
    "- `lakeport build web .` / `lakeport build android .` / `lakeport build ios .`\n" ++
    "- `lakeport docs` / `lakeport docs <slug>` / `lakeport docs api <Name>`: offline cookbook & API reference\n" ++
    "- `lakeport doctor --target android` / `lakeport setup --android`\n\n" ++
    "## Optional proofs\n" ++
    "App code compiles and ships without proofs; add laws later (`lakeport docs proofs-opt-in`).\n" ++
    "Optional starter proofs live outside `src/` in `laws/RouteLaws.lean` (not compiled by default).\n" ++
    "To enable them, copy `laws/RouteLaws.lean` into `src/RouteLaws.lean` and run `lakeport check .`.\n"
  let base := #[
    ("lakefile.toml", lakefile),
    ("src/MobileRoutes.lean", routesLean),
    ("laws/RouteLaws.lean", lawsLean),
    ("src/App.lp", appLp),
    ("src/app.css", appCss),
    (".gitignore", commonGitignore),
    ("AGENTS.md", agentsMd)
  ]
  if tailwind then base.push ("src/tailwind.css", tailwindCss) else base

def generateFiles (opts : InitOptions) : Array (String × String) :=
  let pkgName := sanitizePkgName (opts.pkgName.getD (baseNameOf opts.dir))
  let title := toTitleCase pkgName
  let bundleId := opts.bundleId.getD ("dev.lakeport." ++ sanitizeBundleSeg pkgName)
  let base := match opts.template with
    | "blank" => blankFiles pkgName title bundleId opts.targets opts.tailwind
    | "tailwind" | "shadcn" => shadcnFiles pkgName title bundleId opts.targets opts.tailwind
    | "mobile" => mobileFiles pkgName title bundleId opts.targets opts.tailwind
    | _ => defaultFiles pkgName title bundleId opts.targets opts.tailwind
  base.push ("lean-toolchain", pinnedLeanToolchainFile)

def runWithSetup (args : List String) (onSetup : Array String → IO UInt32 := fun _ => pure 0) : IO UInt32 := do
  let opts ← match parseArgs args with
    | .ok o => pure o
    | .error e =>
      IO.eprintln s!"lakeport init: {e}"
      IO.eprintln usageText
      return 2
  if opts.showHelp then
    IO.println usageText
    return 0
  if opts.listTemplates then
    IO.println templateListText
    return 0
  if opts.dir.isEmpty then
    IO.eprintln "lakeport init: missing <dir>"
    IO.eprintln usageText
    return 2
  let root := System.FilePath.mk opts.dir
  try
    if ← root.pathExists then
      if !(← root.isDir) then
        IO.eprintln "lakeport init: destination is not a directory"
        return 2
      if !opts.force && !(← root.readDir).isEmpty then
        IO.eprintln "lakeport init: destination must be empty (pass --force to overwrite)"
        return 2
    let files := generateFiles opts
    IO.FS.createDirAll (root / "src")
    for (name, contents) in files do
      let dst := root / name
      if let some par := dst.parent then
        IO.FS.createDirAll par
      IO.FS.writeFile dst contents
    let targetList := ", ".intercalate opts.targets.toList
    IO.println s!"Created Lakeport app in {root} (template: {opts.template}, targets: {targetList}, tailwind: {opts.tailwind})"
    if !opts.noSetup then
      let rc ← onSetup opts.targets
      if rc != 0 then
        return rc
    IO.println ""
    IO.println "Next steps:"
    IO.println s!"  cd {root}"
    IO.println "  lakeport doctor"
    IO.println "  lakeport check ."
    IO.println "  lakeport dev ."
    IO.println "  lakeport docs          # offline cookbook (`lakeport docs <slug>`) & API (`lakeport docs api <Name>`)"
    return 0
  catch e =>
    IO.eprintln s!"lakeport init: {e}"
    return 2

def run (args : List String) : IO UInt32 :=
  runWithSetup args

end LakeportCli.Init
